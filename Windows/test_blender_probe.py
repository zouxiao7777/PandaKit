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
            machine, user, portable = root / "machine", root / "user", root / "便携"
            stale = root / "stale" / "blender.exe"
            stale.parent.mkdir()
            shutil.copyfile(Path(os.environ["SystemRoot"]) / "System32/cmd.exe", stale)
            self.assertIsNone(probe("--candidate", stale))
            ignored = str(root / "missing.exe")
            with patch.dict(os.environ, {"ProgramFiles":str(machine), "LOCALAPPDATA":str(user), "PATH":str(stale.parent)}):
                self.assertIsNone(find_blender(ignored))
                selected = portable / "blender.exe"
                portable.mkdir()
                shutil.copyfile(source, selected)
                self.assertEqual(find_blender(str(selected)), selected)
                prefs = QSettings("PandaKit", "PandaKit Windows")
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
                with patch.dict(os.environ, {"PATH":str(stale.parent) + ';"' + str(portable) + '"'}):
                    self.assertEqual(find_blender(ignored), selected)
                for parent in (machine, user / "Programs"):
                    dest = parent / "Blender Foundation/Blender 5.0/blender.exe"
                    dest.parent.mkdir(parents=True)
                    selected.rename(dest)
                    self.assertEqual(find_blender(ignored), dest)
                    dest.rename(selected)


if __name__ == "__main__":
    unittest.main(verbosity=2)
