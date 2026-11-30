"""Exercise the official CLI handoff for an unsaved Studio project."""
from pathlib import Path
import json
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Engine"))
from match import palette, check_target


class SessionPalette(unittest.TestCase):
    studio = Path("/Applications/BambuStudio.app")

    @unittest.skipUnless((studio / "Contents/Resources/profiles/BBL/machine/Bambu Lab H3C 0.4 nozzle.json").exists(),
                         "requires installed Bambu Studio H3C profiles")
    def test_unsaved_slots_and_recheck(self):
        names = ["Bambu PLA Lite", "Bambu Support For PLA", "Bambu PLA Basic", "Bambu PLA Basic",
                 "Bambu PLA Palette", "Bambu PETG Basic", "Bambu PLA Palette", "Bambu PLA Palette"]
        colors = "#ECC3B2,#FFFFFF,#FF6A13,#F55A74,#FCE300,#000000,#000000,#FFFFFF"
        presets = dict(machine="Bambu Lab H3C 0.4 nozzle", process="0.20mm Standard @BBL H3C",
                       filaments=[n + " @BBL H3C" for n in names], filament_colors=colors)
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            selected = root / "session.studio-presets"
            selected.write_text(json.dumps(dict(presets=presets)))
            palette(selected, root, self.studio)
            rows = json.loads((root / "palette.json").read_bytes())
            self.assertEqual([r["hex"] for r in rows], colors.split(","))
            self.assertEqual([r["name"] for r in rows], presets["filaments"])
            self.assertEqual([r["id"] for r in rows if r["support"]], [2])
            settings = root / "request.json"
            settings.write_text('{"mapping":[3,4]}')
            check_target(root, selected, settings, self.studio)
            presets["filament_colors"] = colors.replace("#F55A74", "#FFFFFF")
            selected.write_text(json.dumps(dict(presets=presets)))
            with self.assertRaisesRegex(ValueError, "Filament 4"):
                check_target(root, selected, settings, self.studio)
