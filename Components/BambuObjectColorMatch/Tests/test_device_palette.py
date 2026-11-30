import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Engine"))
from device_palette import device_palette, loaded_slots, remap_to_project


class DevicePalette(unittest.TestCase):
    def setUp(self):
        self.report = {"ams": {"tray_exist_bits": "5", "ams": [{"id": "0", "tray": [
            {"id": "0", "tray_type": "PLA", "tray_color": "FF6A13FF", "tray_info_idx": "GFA00"},
            {"id": "1", "tray_type": "PLA", "tray_color": "DEAD00FF"},
            {"id": "2", "tray_type": "PLA", "tray_color": "F55A74FF", "tray_info_idx": "GFA00"},
        ]}]}}

    def test_reports_only_loaded_slots(self):
        self.assertEqual([(label, color) for label, _, color in loaded_slots(self.report)],
                         [("A1", "#FF6A13"), ("A3", "#F55A74")])
        self.report["ams"]["tray_exist_bits"] = "0"
        with self.assertRaisesRegex(ValueError, "No loaded"):
            loaded_slots(self.report)

    @unittest.skipUnless(os.environ.get("PANDAKIT_LIVE_DEVICE_READER"), "requires a signed-in Studio and an online, loaded printer")
    def test_live_discovery_then_read(self):
        reader = os.environ["PANDAKIT_LIVE_DEVICE_READER"]
        studio = Path("/Applications/BambuStudio.app")
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            request, response = root / "request.json", root / "response.json"
            def read(selection):
                request.write_text(json.dumps(selection))
                subprocess.run([reader, studio / "Contents/Resources", request, response], check=True, timeout=30)
                return json.loads(response.read_bytes())
            directory = read({})
            self.assertTrue(directory.get("devices"), directory.get("status", "empty directory"))
            report = read(directory["devices"][0])
            self.assertIn("ams", report, report.get("error", "no AMS report"))
            device_palette(response, request, studio, root)
            self.assertEqual(len(json.loads((root / "palette.json").read_bytes())), len(loaded_slots(report)))

    def test_internal_ninth_slot(self):
        self.report["ams"] = {"tray_exist_bits": format(1 << 36, "x"), "ams": [
            {"id": "240", "info": "0006", "tray": [{"id": "8", "tray_type": "PLA", "tray_color": "112233FF"}]}]}
        self.assertEqual(loaded_slots(self.report)[0][0], "9")

    @unittest.skipUnless(Path("/Applications/BambuStudio.app").is_dir(), "requires installed Studio")
    def test_device_palette_to_reordered_project(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            report, device = root / "report.json", root / "printer.json"
            report.write_text(json.dumps(self.report))
            device.write_text(json.dumps({"model": "N10"}))
            device_palette(report, device, Path("/Applications/BambuStudio.app"), root)
            rows = json.loads((root / "palette.json").read_bytes())
            self.assertEqual([r["tray"] for r in rows], ["A1", "A3"])
            cfg = json.loads((root / "project.config").read_bytes())
            target = root / "target"
            target.mkdir()
            cfg["filament_colour"].reverse()
            (target / "project.config").write_text(json.dumps(cfg))
            request = root / "request.json"
            request.write_text(json.dumps({"mapping": [1, 2]}))
            remap_to_project(root, target, request)
            self.assertEqual(json.loads(request.read_bytes())["mapping"], [2, 1])
            cfg["filament_colour"] = ["#AAAAAA", "#EEEEEE"]
            (target / "project.config").write_text(json.dumps(cfg))
            with self.assertRaisesRegex(ValueError, "Sync the selected filaments"):
                remap_to_project(root, target, request)
