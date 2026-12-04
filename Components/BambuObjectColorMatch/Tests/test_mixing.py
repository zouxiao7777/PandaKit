"""Exercise Studio kit identity, slot remapping and compatible mixed-filament recipes."""
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

engine = Path(os.environ.get("PANDAKIT_ENGINE_DIR", Path(__file__).resolve().parents[1]/"Engine"))
sys.path.insert(0, str(engine))
import mixing
from match import palette, check_target
from session_presets import restore_nozzle_rack


class MixedFilaments(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.root = Path(d.name)
        self.initial = self.root / "initial"
        self.initial.mkdir()
        palette(engine / "default.config", self.initial)

    def perform(self, source, **request):
        dest = Path(tempfile.mkdtemp(dir=self.root))
        r = dest/"request.json"
        r.write_text(json.dumps(request))
        mixing.run(source,r,dest)
        return dest,json.loads((dest/"mix.json").read_text())

    def test_manual_ratios_and_kit_after_virtual_slots(self):
        mixed, first = self.perform(self.initial, op="create",slots=[1,2],ratios=[35,65])
        self.assertEqual(first["method"], "predicted")
        self.assertEqual(first["slot"], 9)
        _, duplicate = self.perform(mixed, op="create",slots=[1,2],ratios=[35,65])
        self.assertEqual(duplicate["slot"], 9)
        self.assertNotIn("changed", duplicate)
        kit, reply = self.perform(mixed,op="kit")
        self.assertEqual(reply["remap"]["9"], 14)
        before=json.loads((mixed/"project.config").read_text())
        cfg=json.loads((kit/"project.config").read_text())
        self.assertEqual(cfg["printable_area"],before["printable_area"])
        self.assertEqual(cfg["filament_colour"][:8],before["filament_colour"][:8])
        self.assertEqual(cfg["filament_mixed_components"][13],"1,2")
        self.assertEqual(cfg["filament_mixed_sublayer_ratios"][13],"0.3500,0.6500")
        self.assertEqual(len(cfg["flush_volumes_matrix"]),14*14)
        self.assertEqual(cfg["filament_ids"][8:13],["GFA20"]*5)
        _, duplicate_kit=self.perform(kit,op="kit")
        self.assertFalse(duplicate_kit["changed"])
        _, recipe=self.perform(kit,op="auto",target="#B1932F")
        _, official=self.perform(kit,op="auto",scope="palette",target="#FBBD86")
        self.assertEqual(official["method"],"measured")
        self.assertTrue(all(9<=i<=13 for i in official["slots"]))
        self.assertEqual(recipe["method"],"measured")
        self.assertEqual(recipe["hex"],"#B1932F")
        self.assertEqual(dict(zip(recipe["slots"],recipe["ratios"])),{9:15,10:15,11:70})

    def test_reject_invalid_inputs_and_changed_physical_component(self):
        for slots,ratios in [([1,1],[50,50]),([1,2],[55,50]),([1,2,3],[5,45,50])]:
            with self.assertRaises(ValueError):
                self.perform(self.initial,op="create",slots=slots,ratios=ratios)
        mixed, reply=self.perform(self.initial,op="create",slots=[1,2],ratios=[40,60])
        cfg=json.loads((mixed/"project.config").read_text())
        destination=self.root/"target.config"
        cfg["filament_colour"][1]="#FEDCBA"
        destination.write_text(json.dumps(cfg))
        mapping=self.root/"mapping.json"
        mapping.write_text(json.dumps(dict(mapping=[reply["slot"]])))
        with self.assertRaises(ValueError):
            check_target(mixed,destination,mapping)

    def test_add_catalog_filament_before_an_existing_mixed_slot(self):
        source, recipe = self.perform(self.initial, op="create", slots=[1, 2], ratios=[35, 65])
        _, catalog = self.perform(source, op="catalog")
        preset = next(p for p in catalog["presets"] if p["id"] == "GFA00" and not p["user"])
        orange = next(c for c in catalog["colors"][preset["id"]] if c["code"] == "10300")
        goals = [dict(hex="#F75C02"), dict(hex=recipe["hex"], keep=recipe["slot"])]
        physical = dict(index=0, preset=preset["name"], hex=orange["colors"][0][:7], code=orange["code"])
        dest, result = self.perform(source, op="batch", enabled=True, targets=goals, physical=physical)
        new, kept = result["mapping"]
        cfg = json.loads((dest / "project.config").read_text())
        self.assertEqual((new, kept), (recipe["slot"], recipe["slot"] + 1))
        self.assertEqual(result["pinned"], [True, False])
        self.assertEqual(cfg["filament_ids"][new - 1], preset["id"])
        self.assertEqual(cfg["filament_colour_type"][new - 1], "2")
        self.assertEqual(cfg["filament_mixed_components"][kept - 1], "1,2")
        self.assertEqual(cfg["filament_mixed_sublayer_ratios"][kept - 1], "0.3500,0.6500")

    def test_nozzle_slots_keep_holes_and_extruder_boundaries(self):
        cfg=dict(printer_model="test",extruder_max_nozzle_count=["2","2"])
        restore_nozzle_rack(cfg,{"test":"0.4 Standard|,|0.6 High Flow"})
        self.assertEqual(cfg["extruder_nozzle_count"],["1","1"])
        self.assertEqual(cfg["extruder_nozzle_slot"],["0","3"])
        self.assertEqual(cfg["extruder_nozzle_diameter"],["0.4","0.6"])

    def test_color_difference_and_automatic_base_count(self):
        # Sharma, Wu & Dalal's reference pair, also exercised in reverse.
        for first, second in [([50, 2.6772, -79.7751], [50, 0, -82.7485]),
                              ([50, 0, -82.7485], [50, 2.6772, -79.7751])]:
            self.assertAlmostEqual(mixing.delta_e(first, second), 2.0425, places=4)
        # The tiger project includes the entire Palette kit plus other PLA.
        colors = ["#ECC3B2", "#FFFFFF", "#792B36", "#F55A74", "#FCE300", "#FF6A13",
                  "#000000", "#FFFFFF", "#FF6A13", "#0090DA", "#E24585"]
        kit = {5, 7, 8, 10, 11}
        rows = [dict(id=i, hex=h, mixFamily="" if i == 2 else "PLA",
                     mixCatalogMaterial="PLA Palette" if i in kit else "PLA Basic" if i in (4,6,9) else "")
                for i, h in enumerate(colors, 1)]
        table = mixing.catalog(mixing.DEFAULT_STUDIO)
        pink = mixing.recommendation("#F85CC2", rows, table, "all")
        self.assertEqual(pink["slots"], [3, 8, 11])
        self.assertEqual(pink["ratios"], [10, 32, 58])
        self.assertEqual(pink["hex"], "#E46CA1")
        self.assertLess(pink["byCount"][3], pink["byCount"][2])
        pair = mixing.recommendation("#D15981", rows, table, "all")
        self.assertEqual((pair["slots"], pair["ratios"]), ([8, 11], [40, 60]))
        self.assertAlmostEqual(pair["deltaE"], 0)
        limited = mixing.recommendation("#F85CC2", rows, table, "palette")
        self.assertEqual(len(limited["slots"]), 2)
        self.assertEqual(limited["method"], "measured")

    def test_bulk_switch_kit_manual_and_restoration(self):
        all_filaments, _ = self.perform(self.initial, op="kit")
        from mix_config import expand
        cfg = json.loads((all_filaments / "project.config").read_text())
        only_kit = self.root / "five.config"
        only_kit.write_text(json.dumps(expand(cfg, [(cfg,i,i) for i in range(8,13)])))
        kit = self.root / "five"
        kit.mkdir()
        palette(only_kit, kit)
        base = json.loads((kit/"project.config").read_text())
        rows = json.loads((kit/"palette.json").read_text())
        ids = {r["hex"]:r["id"] for r in rows if r["mixCatalogMaterial"]=="PLA Palette"}
        # Same dark brown shown in the Studio texture import dialog.
        targets = [{"hex":base["filament_colour"][0]}, {"hex":"#6F240E"}, {"hex":"#6F240E"}]
        active, result = self.perform(kit, op="batch", enabled=True, targets=targets)
        a, b, c = result["mapping"]
        self.assertEqual(a, 1)
        self.assertEqual(b, c)
        self.assertEqual(result["scope"], "all")
        mix = result["items"][b-1]
        self.assertTrue(mix["automaticMix"])
        self.assertEqual(mix["hex"], "#794F47")
        recipe = dict(zip(map(int, mix["components"].split(",")), map(float, mix["ratios"].split(","))))
        self.assertEqual(recipe, {ids["#E24585"]:.33, ids["#FCE300"]:.15, ids["#000000"]:.52})
        _, repeat = self.perform(active, op="batch", enabled=True, targets=targets)
        self.assertFalse(repeat["changed"])
        targets[0]["pinned"] = 2
        targets[2]["pinned"] = b
        manual, result = self.perform(active, op="batch", enabled=True, targets=targets,
                                      manual={"index":1, "slots":[1,3], "ratios":[30,70]})
        self.assertTrue(all(result["pinned"]))
        self.assertEqual(result["mapping"][0], 2)
        _, protected = self.perform(manual, op="batch", enabled=False, targets=[
            {"hex": targets[0]["hex"], "pinned": 2}, targets[1],
            {"hex": targets[2]["hex"], "pinned": result["mapping"][2], "protect": True}])
        self.assertEqual(protected["items"][protected["mapping"][2]-1]["hex"], mix["hex"])
        self.assertFalse(protected["items"][protected["mapping"][1]-1]["mixed"])
        off, physical = self.perform(manual, op="batch", enabled=False, targets=targets)
        self.assertTrue(all(slot <= len(rows) for slot in physical["mapping"]))
        self.assertEqual(json.loads((off/"project.config").read_text()), base)
        self.assertFalse(physical["derived"])

    def test_kit_and_manual_edits_only_touch_requested_assignments(self):
        targets = [dict(hex="#FF0000", keep=4), dict(hex="#00FF00", pinned=2), dict(hex="#0000FF", keep=0)]
        with patch("auto_mix.RecipeSearch", side_effect=AssertionError("unexpected recipe search")):
            first, created = self.perform(self.initial, op="batch", enabled=True, rematch=False, targets=targets,
                                          manual=dict(index=0, slots=[1, 2], ratios=[40, 60]))
            mixed_slot = created["mapping"][0]
            self.assertEqual(created["mapping"], [mixed_slot, 2, 0])
            self.assertTrue(created["items"][mixed_slot-1]["mixed"])
            self.assertEqual(created["pinned"], [True, True, False])
            # The first recipe is no longer assigned. Adding the kit still retains it in the picker.
            kit, loaded = self.perform(first, op="batch", enabled=True, kit=True, rematch=False,
                                       targets=targets, scope="all")
            self.assertEqual(loaded["mapping"], [4, 2, 0])
            self.assertEqual(loaded["pinned"], [False, True, False])
            self.assertEqual(loaded["scope"], "all")
            self.assertEqual(len(loaded["items"]), len(created["items"]) + 5)
            self.assertEqual(loaded["items"][mixed_slot+4]["hex"], created["items"][mixed_slot-1]["hex"])
            _, repeated = self.perform(kit, op="batch", enabled=True, kit=True, targets=targets)
            self.assertEqual(repeated["mapping"], [4, 2, 0])
            self.assertFalse(repeated["changed"])
            targets[0] = dict(hex="#FF0000", pinned=mixed_slot+5)
            _, chosen = self.perform(kit, op="batch", enabled=True, rematch=False, targets=targets)
            self.assertEqual(chosen["mapping"], [mixed_slot+5, 2, 0])
            targets.append(dict(hex="#FF0000", pinned=mixed_slot+5, protect=True))
            _, off = self.perform(kit, op="batch", enabled=False, rematch=False, targets=targets)
            self.assertFalse(loaded["items"][off["mapping"][0]-1]["mixed"])
            self.assertEqual(off["mapping"][1:], [2, 0, mixed_slot+5])
            self.assertEqual(off["pinned"], [False, True, False, True])

    def test_auto_without_kit_and_single_base(self):
        _, recommendation = self.perform(self.initial, op="auto", target="#6F240E")
        targets = [{"hex": recommendation["hex"]}, {"hex": "#FAFAF8"}]
        active, result = self.perform(self.initial, op="batch", enabled=True, targets=targets)
        self.assertEqual(result["scope"], "all")
        slot = result["mapping"][0]
        self.assertTrue(result["items"][slot-1]["mixed"])
        self.assertEqual(result["items"][slot-1]["hex"], recommendation["hex"])
        _, kit = self.perform(active, op="batch", enabled=True, kit=True,
                                    targets=[dict(targets[0], pinned=slot), targets[1]])
        self.assertTrue(kit["kitAdded"])
        self.assertEqual(kit["scope"], "all")
        self.assertEqual(kit["items"][kit["mapping"][0]-1]["hex"], recommendation["hex"])
        cfg = json.loads((self.initial / "project.config").read_text())
        single = self.root/"single.config"
        from mix_config import expand
        single.write_text(json.dumps(expand(cfg, [(cfg,0,0)])))
        singleton = self.root/"single"
        singleton.mkdir()
        palette(single, singleton)
        _, single_result = self.perform(singleton, op="batch", enabled=True, targets=targets)
        self.assertEqual(single_result["mapping"], [1,1])
        self.assertFalse(single_result["changed"])
