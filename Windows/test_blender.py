"""Exercise Blender installation, dependency prompts and file routing without network access."""
import hashlib
from io import BytesIO
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import time
import unittest
from unittest.mock import patch
from zipfile import ZipFile

from PySide6.QtCore import QSettings, QTimer
from PySide6.QtTest import QTest
from PySide6.QtWidgets import QApplication

import blender_dialog
import blender_runtime as runtime
import main
import workspace


class Response(BytesIO):
    @property
    def headers(self):
        return {"Content-Length": str(len(self.getvalue()))}


class DownloadTests(unittest.TestCase):
    def setUp(self):
        tmp = self.enterContext(TemporaryDirectory())
        self.root = Path(tmp)
        self.enterContext(patch.object(runtime, "user_directory", return_value=self.root))
        self.find = self.enterContext(patch.object(runtime, "find_blender", return_value=None))
        self.enterContext(patch.object(runtime, "probe", side_effect=lambda flag, path: path if path.is_file() else None))
        data = BytesIO()
        with ZipFile(data, "w") as package:
            package.writestr(runtime.PACKAGE + "/blender.exe", b"test executable")
            package.writestr(runtime.PACKAGE + "/scripts/test.py", b"test")
        self.data = data.getvalue()
        self.enterContext(patch.object(runtime, "SHA256", hashlib.sha256(self.data).hexdigest()))
        self.download = self.enterContext(patch.object(runtime, "urlopen", side_effect=lambda *a, **k: Response(self.data)))

    def test_existing_skips_network(self):
        self.find.return_value = self.root / "existing"
        self.assertEqual(runtime.ensure_blender(), self.find.return_value)
        self.download.assert_not_called()

    def test_verified_install_keeps_existing_directory(self):
        old = self.root / "Blender 5.0.1"
        old.mkdir()
        (old / "user-file").touch()
        events = []
        path = runtime.ensure_blender(progress=lambda *event: events.append(event))
        self.assertEqual(path.read_bytes(), b"test executable")
        self.assertTrue((old / "user-file").exists())
        self.assertIn(("download", 100), events)
        self.assertIn(("extract", 100), events)
        self.assertFalse(list(self.root.glob(".pandakit-*")))

    def test_bad_hash_or_cancel_does_not_install(self):
        with patch.object(runtime, "SHA256", "incorrect"), self.assertRaisesRegex(ValueError, "SHA-256"):
            runtime.ensure_blender()
        events = []
        with self.assertRaises(runtime.InstallCancelled):
            runtime.ensure_blender(progress=lambda *event: events.append(event),
                                   cancelled=lambda: ("extract", 0) in events)
        self.assertEqual(list(self.root.iterdir()), [])


class DialogTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.app = QApplication.instance() or QApplication(sys.argv[:1])

    def setUp(self):
        self.root = Path(self.enterContext(TemporaryDirectory()))
        prefs = QSettings(str(self.root / "prefs.ini"), QSettings.IniFormat)
        prefs.setValue("language", "en")
        prefs.setValue("engine", "blender")
        self.enterContext(patch.object(main, "QSettings", return_value=prefs))
        self.found = None
        self.enterContext(patch.object(main, "find_blender", side_effect=lambda _: self.found))
        self.enterContext(patch.object(blender_dialog, "find_blender", side_effect=lambda _: self.found))
        self.enterContext(patch.object(main.studio, "targets", return_value=[]))
        self.editor = self.enterContext(patch.object(main, "Editor"))
        self.download = self.enterContext(patch.object(blender_dialog, "ensure_blender"))
        self.home = main.Home()
        self.addCleanup(self.home.close)
        self.model = self.root / "pending.OBJ"
        self.model.touch()

    def test_startup_footer_and_cancelled_import_never_download(self):
        self.assertEqual(self.home.engine_picker.currentText(), "3D rendering engine · Blender")
        self.assertIn("color:", self.home.dependency_button.styleSheet())
        opened = []
        def cancel():
            dlg = self.app.activeModalWidget()
            opened.append(dlg.windowTitle())
            dlg.reject()
        QTimer.singleShot(0, cancel)
        self.home.dependency_button.click()
        QTimer.singleShot(0, cancel)
        self.assertIsNone(self.home.open_file(self.model))
        self.assertEqual(opened, ["3D rendering engine"] * 2)
        self.download.assert_not_called()
        self.editor.assert_not_called()
        self.assertEqual(self.home.recent, [])

    def test_switch_persists_and_cancel_keeps_builtin(self):
        picker = self.home.engine_picker
        picker.setCurrentIndex(picker.findData("builtin"))
        picker.activated.emit(picker.currentIndex())
        self.assertEqual(self.home.setting("engine"), "builtin")
        with patch.object(self.home, "blender_dialog", return_value=False) as dialog:
            self.assertIsNotNone(self.home.open_file(self.model))
            dialog.assert_not_called()
            picker.setCurrentIndex(picker.findData("blender"))
            picker.activated.emit(picker.currentIndex())
            dialog.assert_called_once()
        self.assertEqual(picker.currentData(), "builtin")
        self.assertEqual(picker.currentText(), "3D rendering engine · Built-in")
        reopened = main.Home()
        self.addCleanup(reopened.close)
        self.assertEqual(reopened.engine, "builtin")

    def test_direct_formats_and_autosave_bypass_prompt(self):
        with patch.object(self.home, "blender_dialog", side_effect=AssertionError("unexpected prompt")):
            for suffix, kind in [("amf", "import"), ("3mf", "import"), ("gcode", "plate")]:
                path = self.root / ("test." + suffix)
                if suffix == "3mf":
                    with ZipFile(path, "w"):
                        pass
                else:
                    path.touch()
                self.assertIsNotNone(self.home.open_file(path))
                self.assertEqual(self.editor.call_args.args[2], kind)
            self.assertIsNotNone(self.home.open_file(self.root / "test.3mf", "object"))
            with patch.object(main.QDialog, "exec", return_value=0):
                self.home.autosave()
        for suffix in (".obj", ".stl", ".gltf", ".glb", ".ply", ".svg", ".fbx", ".step", ".stp"):
            self.assertTrue(workspace.requires_blender(Path("A" + suffix.upper()), "import"))
        self.download.assert_not_called()

    def test_failed_install_then_retry_resumes_original_file(self):
        def install(configured, progress, cancelled):
            if self.download.call_count == 1:
                raise OSError("offline")
            progress("extract", 90)
            self.found = self.root / "Blender" / "blender.exe"
            return self.found
        self.download.side_effect = install
        errors = []
        def click():
            dlg = self.app.activeModalWidget()
            dlg.install.click()
            until = time.monotonic() + 3
            while dlg.worker and time.monotonic() < until:
                QTest.qWait(10)
            if dlg.install.text() == "Retry":
                errors.append(dlg.message.text())
                dlg.install.click()
            else:
                dlg.reject()
        QTimer.singleShot(0, click)
        timer = QTimer()
        timer.setSingleShot(True)
        timer.timeout.connect(lambda:self.app.activeModalWidget() and self.app.activeModalWidget().reject())
        timer.start(5000)
        result = self.home.open_file(self.model)
        timer.stop()
        self.assertIs(result, self.editor.return_value)
        self.assertEqual(self.editor.call_args.args[1], self.model.resolve())
        self.assertEqual(self.download.call_count, 2)
        self.assertIn("offline", errors[0])
        self.assertEqual(self.home.engine_picker.currentText(), "3D rendering engine · Blender")
        self.assertEqual(self.home.dependency_button.styleSheet(), "")

    def test_cancel_during_install_closes_after_worker_stops(self):
        def install(configured, progress, cancelled):
            until = time.monotonic() + 3
            while not cancelled() and time.monotonic() < until:
                time.sleep(.01)
            raise runtime.InstallCancelled()
        self.download.side_effect = install
        def begin_then_cancel():
            dlg = self.app.activeModalWidget()
            dlg.install.click()
            dlg.reject()
        QTimer.singleShot(0, begin_then_cancel)
        self.assertIsNone(self.home.open_file(self.model))
        self.download.assert_called_once()
        self.editor.assert_not_called()
        self.assertEqual(self.home.engine_picker.currentText(), "3D rendering engine · Blender")


if __name__ == "__main__":
    unittest.main(verbosity=2)
