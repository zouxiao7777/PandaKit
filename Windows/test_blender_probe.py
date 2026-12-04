"""Verify the shared installer/app probe with the official Windows executable in CI."""
import os
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from PySide6.QtCore import QSettings
from blender_runtime import find_blender, probe


@unittest.skipUnless(os.name == "nt" and os.environ.get("PANDAKIT_BLENDER"), "Needs the Windows Blender integration fixture")
class ProbeTests(unittest.TestCase):
    def test_system_user_configured_and_path(self):
        source = Path(os.environ["PANDAKIT_BLENDER"])
        self.assertEqual(probe("--candidate", source), source)
        with TemporaryDirectory() as temp:
            root = Path(temp)
            user, portable = root / "user", root / "便携"
            stale = root / "stale" / "blender.exe"
            stale.parent.mkdir()
            shutil.copyfile(Path(os.environ["SystemRoot"]) / "System32/cmd.exe", stale)
            self.assertIsNone(probe("--candidate", stale))
            ignored = str(root / "missing.exe")
            with patch.dict(os.environ, {"LOCALAPPDATA":str(user), "PATH":str(stale.parent)}):
                self.assertIsNone(probe("--candidate", ignored))
                selected = portable / "blender.exe"
                portable.mkdir()
                shutil.copyfile(source, selected)
                self.assertEqual(find_blender(str(selected)), selected)
                prefs = QSettings("PandaKit", "PandaKit Windows Preview")
                previous = prefs.value("blender")
                try:
                    prefs.setValue("blender", str(selected))
                    prefs.sync()
                    self.assertEqual(find_blender(), selected)
                finally:
                    if previous is None:
                        prefs.remove("blender")
                    else:
                        prefs.setValue("blender", previous)
                    prefs.sync()
                os.environ["PATH"] = str(stale.parent) + ';"' + str(portable) + '"'
                self.assertEqual(find_blender(ignored), selected)
                os.environ["PATH"] = str(stale.parent)
                # Inspect the real machine directory seen by the Windows executable.
                # Current-user and PATH fixtures stay in the temporary directory.
                machine = Path(os.environ["ProgramFiles"]) / "Blender Foundation"
                existing = find_blender(ignored)
                if existing:
                    self.assertTrue(existing.is_relative_to(machine), existing)
                else:
                    dest = user / "Programs/Blender Foundation/Blender 5.0/blender.exe"
                    dest.parent.mkdir(parents=True)
                    selected.rename(dest)
                    self.assertEqual(find_blender(ignored), dest, f"Per-user probe failed at {dest}")
                    dest.rename(selected)
                    if not machine.exists():
                        machine.mkdir()
                        self.addCleanup(machine.rmdir)
                    with TemporaryDirectory(prefix="PandaKit CI ", dir=machine) as version:
                        dest = Path(version) / "blender.exe"
                        shutil.copyfile(selected, dest)
                        self.assertEqual(find_blender(ignored), dest, f"Machine probe failed at {dest}")


if __name__ == "__main__":
    unittest.main(verbosity=2)
