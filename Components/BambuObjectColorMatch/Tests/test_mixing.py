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

    def test_studio_gradient_curve_preview_and_project_round_trip(self):
        from object_workspace import project_filaments
        curve = dict(range=[.9, .1], points=[[0, .9, None, -2], [.5, .25], [1, .2, 1.2, None]], perPart=True)
        recipe = dict(slots=[1, 2], ratios=[50, 50], gradient=curve)
        _, preview = self.perform(self.initial, op="preview", **recipe)
        # Reference compiled from FilamentMixer.cpp and FilamentMixerModel.hpp, Studio 02.09.02.62.
        samples = ["#D5E2E3", "#9DACBC", "#718196", "#526376", "#425264",
                   "#364655", "#2A3944", "#273540", "#384857"]
        self.assertEqual(preview["gradient"]["stops"][::8], samples)
        mixed, result = self.perform(self.initial, op="create", **recipe)
        slot = result["slot"]
        self.assertEqual(result["items"][slot-1]["gradient"], preview["gradient"])
        config = json.loads((mixed / "project.config").read_bytes())
        self.assertEqual(config["filament_mixed_gradient_range"][-1], "0.9000,0.1000")
        self.assertEqual(config["filament_mixed_gradient_curve"][-1],
                         "0.0000,0.9000,,-2.0000|0.5000,0.2500|1.0000,0.2000,1.2000,")
        self.assertEqual(config["filament_mixed_gradient_per_part"][-1], "1")
        self.assertEqual(config["filament_mixed_sublayer_ratios"][-1], "0.5000,0.5000")
        self.assertEqual(config["enable_mixed_color_sublayer"], "1")
        _, duplicate = self.perform(mixed, op="create", **recipe)
        self.assertEqual(duplicate["slot"], slot)
        self.assertNotIn("changed", duplicate)
        # Opening an existing Studio palette and writing the assignment to an existing object
        # must retain asymmetric tangents, component order and the per-part flag.
        imported = self.root / "reopened"
        imported.mkdir()
        palette(mixed / "project.config", imported)
        self.assertEqual(json.loads((imported / "palette.json").read_bytes())[-1]["gradient"], preview["gradient"])
        original = json.loads((self.initial / "project.config").read_bytes())
        mapping, saved = project_filaments(original, config, [slot])
        self.assertEqual(mapping, [slot])
        self.assertEqual(saved["filament_mixed_gradient_curve"], config["filament_mixed_gradient_curve"])
        self.assertEqual(saved["filament_mixed_gradient_per_part"], config["filament_mixed_gradient_per_part"])
        self.assertEqual(project_filaments(saved, config, [slot]), ([slot], None))
        # The same nominal 50/50 shade, reversed bases, a different curve and per-part scope
        # identify different Studio slots.
        for fields in [dict(gradient=None), dict(slots=[2, 1]),
                       dict(gradient=dict(curve, points=[])), dict(gradient=dict(curve, perPart=False))]:
            _, different = self.perform(mixed, op="create", **(recipe | fields))
            self.assertNotEqual(different["slot"], slot)

    def test_multicolor_gradient_preview_native_segments_and_reopen(self):
        from gradient import read_chains
        from object_workspace import project_filaments
        from device_palette import remap_to_project
        cfg_path = self.initial / "project.config"
        original = json.loads(cfg_path.read_bytes())
        original["process_notes"] = "工艺备注\nline two\n"
        cfg_path.write_text(json.dumps(original))
        recipe = dict(slots=[2, 3, 4, 2], ratios=[], gradient=dict(positions=[0, .25, .75, 1], perPart=False))
        _, preview = self.perform(self.initial, op="preview", **recipe)
        mixed, created = self.perform(self.initial, op="create", **recipe)
        slot = created["slot"]
        from gradient import chain_native_bands, chain_slot_ids, ensure_coverage_slots
        cfg = json.loads((mixed/"project.config").read_bytes())
        self.assertTrue(cfg["process_notes"].startswith(original["process_notes"] + "\n"))
        chain = read_chains(cfg)[slot]
        ids = chain["segments"]
        self.assertEqual(chain["slots"], recipe["slots"])
        self.assertEqual(chain["positions"], [0,.25,.75,1])
        self.assertEqual(chain["curves"], [[],[],[]])
        self.assertFalse(chain["perPart"])
        bands = list(chain_native_bands(chain))
        self.assertEqual(len(ids), len(bands))
        self.assertEqual([cfg["filament_mixed_components"][s-1] for s in ids],
                         [",".join(map(str,pair)) for _,pair,_ in bands])
        self.assertTrue(chain["layerCoverage"])
        self.assertTrue(all(grad["fixed"] == .5 for _,_,grad in bands))
        ensured, pure, mids = ensure_coverage_slots(cfg,slot)
        self.assertIs(ensured,cfg)
        self.assertEqual(set(pure),{2,3,4})
        self.assertEqual([mids[a,b] for a,b in zip(chain["slots"],chain["slots"][1:])],ids)
        stops = preview["gradient"]["stops"]
        self.assertEqual(len(stops), 65)
        # A 0.01% interval may fall entirely between two full-height samples.
        _, narrow = self.perform(self.initial, op="preview", **dict(recipe, gradient=dict(positions=[0,.2501,.2502,1],perPart=False)))
        self.assertGreater(len(narrow["gradient"]["stops"]), 65)
        colors = original["filament_colour"]
        for a, b in zip(recipe["slots"], recipe["slots"][1:]):
            key = f"{a},{b}"
            ramp = narrow["gradient"]["ramps"][key]
            self.assertEqual(len(ramp), 65)
            self.assertEqual(ramp, mixing.continuous_pair_colors([colors[a-1],colors[b-1]], [1-i/64 for i in range(65)], mixing.catalog(mixing.DEFAULT_STUDIO)))
            self.assertEqual(ramp, preview["gradient"]["ramps"][key])
        self.assertNotIn("ramps", created["items"][slot-1]["gradient"])
        for i, base in zip((0,16,48,64),recipe["slots"]):
            self.assertEqual(stops[i], colors[base-1])
        edited = json.loads(json.dumps(cfg))
        edited["filament_mixed_sublayer_ratios"][ids[-1]-1] = "0.8000,0.2000"
        self.assertNotIn(slot, read_chains(edited))
        rows = created["items"]
        self.assertEqual(rows[slot-1]["gradient"]["stops"], stops)
        self.assertTrue(all(rows[s-1]["gradientOwner"] == slot for s in ids[1:]))
        reopened = self.root/"reopen"
        reopened.mkdir()
        palette(mixed/"project.config", reopened)
        _, dup = self.perform(reopened, op="create", **recipe)
        self.assertEqual((dup["slot"], dup.get("changed")), (slot, None))
        # A plain native gradient matching the first pair must remain a separate recipe.
        pair = dict(slots=[2,3], ratios=[50,50], gradient=dict(range=[1,0],points=[],perPart=False))
        pair_dir, pair_reply = self.perform(self.initial, op="create", **pair)
        mapping, merged = project_filaments(json.loads((pair_dir/"project.config").read_bytes()), cfg, [slot,slot])
        self.assertEqual(mapping, [slot+1,slot+1])
        self.assertEqual(read_chains(merged)[slot+1]["segments"], [s+1 for s in ids])
        self.assertEqual(project_filaments(merged, cfg, [slot]), ([slot+1], None))
        self.assertEqual(project_filaments(cfg, json.loads((pair_dir/"project.config").read_bytes()),
                                          [pair_reply["slot"]])[0], [slot+len(chain_slot_ids(chain))])
        request = self.root/"mapping.json"
        request.write_text(json.dumps(dict(mapping=[slot])))
        with self.assertRaisesRegex(ValueError, "Sync the selected filaments"):
            remap_to_project(mixed, pair_dir, request)
        remap_to_project(mixed, reopened, request)

    def test_multicolor_batch_edit_keep_disable_remap_and_atomic_capacity(self):
        from gradient import chain_slot_ids, read_chains
        targets = [dict(hex="#F45F93"), dict(hex="#008844")]
        recipe = dict(index=0, slots=[1,2,3], ratios=[], gradient=dict(positions=[0,.3,1],perPart=False))
        active, result = self.perform(self.initial, op="batch", enabled=True, targets=targets, manual=recipe)
        slot = result["mapping"][0]
        self.assertTrue(result["pinned"][0])
        targets = [dict(targets[0], pinned=slot), dict(targets[1], keep=slot)]
        changed = dict(recipe, gradient=dict(positions=[0,.7,1],perPart=False))
        edited, result = self.perform(active, op="batch", enabled=True, targets=targets, manual=changed)
        old_chain = result["items"][slot-1]["gradient"]["chain"]
        count = len(chain_slot_ids(old_chain))
        self.assertEqual(result["mapping"], [slot+count,slot])
        cfg = json.loads((edited/"project.config").read_bytes())
        self.assertEqual(list(read_chains(cfg)), [slot,slot+count])
        _, duplicate = self.perform(edited, op="batch", enabled=True, targets=targets, manual=changed)
        self.assertFalse(duplicate["changed"])
        _, shifted = self.perform(active, op="batch", enabled=True, targets=targets, kit=True)
        new = shifted["mapping"][0]
        self.assertEqual(new, slot+5)
        self.assertEqual(shifted["items"][new-1]["gradient"]["chain"]["segments"], [s+5 for s in old_chain["segments"]])
        off, disabled = self.perform(active, op="batch", enabled=False, targets=targets)
        self.assertFalse(disabled["derived"])
        self.assertEqual(json.loads((off/"project.config").read_bytes()),
                         json.loads((self.initial/"project.config").read_bytes()))
        _, protected = self.perform(active, op="batch", enabled=False, targets=[dict(targets[0],protect=True), targets[1]])
        self.assertEqual(protected["mapping"][0], slot)
        # Only one mixed slot remains. A two-segment chain cannot partially consume it.
        rows = result["items"].copy()
        while sum(r["mixed"] for r in rows) < 63:
            rows.append(dict(id=len(rows)+1, mixed=True, components="1,2", ratios="0.4,0.6"))
        plan = mixing.RecipePlan(rows, {})
        color, _, grad = mixing.manual_recipe(dict(recipe, slots=[2,3,4]), [2,3,4], rows, {})
        self.assertIsNone(plan.assign([2,3,4], [], color, grad))
        self.assertEqual(plan.virtual, [])

    def test_equal_stops_print_physical_spool_and_keep_editable_heights(self):
        import gradient
        import gradient_paint
        import numpy as np
        from object_workspace import project_filaments
        original = json.loads((self.initial/"project.config").read_bytes())
        slots = [1,1,3,2,2,2,4,4]
        heights = [0,.1,.3,.4,.5,.6,.8,1]
        recipe = dict(slots=slots, ratios=[], gradient=dict(positions=heights,perPart=True))
        active, result = self.perform(self.initial, op="create", **recipe)
        cfg = json.loads((active/"project.config").read_bytes())
        owner = result["slot"]
        chain = gradient.read_chains(cfg)[owner]
        self.assertEqual(chain["slots"],slots)
        self.assertEqual(chain["positions"],heights)
        self.assertEqual(len([b for b in gradient.chain_native_bands(chain) if b[0] is not None]),3)
        for _,pair,_ in gradient.chain_native_bands(chain):
            self.assertEqual(len(set(pair)),len(pair))
        preview = result["gradient"]["stops"]
        for i, color in enumerate(preview):
            x = i/(len(preview)-1)
            if x<=.1 or .4<=x<=.6 or x>=.8:
                self.assertEqual(color, cfg["filament_colour"][0 if x<=.1 else 1 if x<=.6 else 3][:7])
        self.assertEqual(gradient.read_chains(gradient.ensure_chain_banks(cfg,owner,2))[owner]["slots"], slots)
        mapping, updated = project_filaments(original,cfg,[owner])
        self.assertEqual(gradient.read_chains(updated)[mapping[0]],chain)
        _, pure, mids = gradient.ensure_coverage_slots(cfg,owner)
        levels = [gradient.coverage_levels(cfg,owner,a,b,pure,mids) for a,b in zip(slots,slots[1:])]
        cuts, ids = gradient_paint.coverage_bands(chain,levels,0,100,0,.2,.2)
        painted = np.array(ids)[np.searchsorted(cuts, np.arange(.1,100,.2))]
        for start, end, base in [(0,50,1),(200,300,2),(400,500,4)]:
            self.assertEqual(set(painted[start:end]),{pure[base]})
        self.assertIs(gradient.upgrade_ramps(cfg,owner),cfg)
        for budget in (3,9,64):
            layout = gradient.smooth_chain(chain,budget)
            layout["segments"] = list(range(11,11+len(list(gradient.chain_native_bands(layout)))))
            self.assertLessEqual(len(layout["segments"]), budget)
            cuts, ids = gradient_paint.ramp_bands(layout, 0,100,0,.2,.2)
            painted = np.array(ids)[np.searchsorted(cuts, np.arange(.1,100,.2))]
            for start, end, base in [(0,50,1),(200,300,2),(400,500,4)]:
                self.assertEqual(set(painted[start:end]),{-base})
            self.assertTrue(any(s>0 for s in painted[300:400]))

    def test_v7_native_intervals_reopen_then_migrate_to_coverage_without_touching_source(self):
        import gradient
        from gradient_paint import ramp_bands
        rows = json.loads((self.initial/"palette.json").read_bytes())
        base = json.loads((self.initial/"project.config").read_bytes())
        old = dict(slots=[3,2,2,1], positions=[0,.3848,.5657,1], curves=[[],[],[]], perPart=False,
                   rampVersion=7, rampBands=1)
        plan = mixing.RecipePlan(rows, {})
        owner = plan.assign(old["slots"], [], "#775533", dict(chain=old,perPart=False))
        cfg = plan.config(base)
        record = gradient.read_chains(cfg)[owner]
        self.assertEqual(record["segments"],[owner,owner+1])
        self.assertEqual(cfg["filament_mixed_gradient_range"][-2:],["0.99995,0.00005"]*2)
        legacy = json.loads(json.dumps(cfg))
        legacy["filament_mixed_gradient_range"][-2:] = ["0.9975,0.0025"]*2
        self.assertEqual(gradient.read_chains(legacy)[owner],record)
        migrated = gradient.read_chains(gradient.upgrade_ramps(cfg,owner))[owner]
        self.assertTrue(migrated["layerCoverage"])
        self.assertEqual(migrated["segments"], [owner,owner+1])
        self.assertEqual(migrated["positions"],old["positions"])
        self.assertEqual(gradient.read_chains(cfg)[owner],record)
        for layer in (.1,.2,.28):
            cuts,slots = ramp_bands(record,0,100,0,.2,layer)
            self.assertEqual(slots,(-3,owner,-2,owner+1,-1))
            self.assertAlmostEqual(cuts[0],.2)
            for actual,target in zip(cuts[1:3],(38.48-layer,56.57+layer)):
                self.assertAlmostEqual(actual,target,delta=layer/2+1e-8)

    def test_mixed_endpoints_survive_preview_create_and_project_transfer(self):
        import gradient
        import gradient_paint
        from object_workspace import project_filaments
        original = json.loads((self.initial/"project.config").read_bytes())
        curves = [[],[[0,.2015],[1,.7482]]]
        request = dict(slots=[1,2,3], ratios=[], gradient=dict(positions=[0,.5,1], curves=curves, perPart=False))
        _, preview = self.perform(self.initial, op="preview", **request)
        active, result = self.perform(self.initial, op="create", **request)
        cfg = json.loads((active/"project.config").read_bytes())
        chain = gradient.read_chains(cfg)[result["slot"]]
        self.assertEqual(chain["curves"], curves)
        self.assertEqual(preview["gradient"]["stops"], result["gradient"]["stops"])
        self.assertNotEqual(result["gradient"]["stops"][-1], cfg["filament_colour"][2][:7])
        owner = result["slot"]
        _, pure, mids = gradient.ensure_coverage_slots(cfg,owner)
        levels = [gradient.coverage_levels(cfg,owner,a,b,pure,mids) for a,b in ((1,2),(2,3))]
        cuts, slots = gradient_paint.coverage_bands(chain,levels,0,100,0,.2,.2)
        self.assertNotEqual(slots[-1],pure[3])
        self.assertAlmostEqual(dict((s,w) for w,s in levels[1])[slots[-1]],.7482,delta=.125)
        mapped, transferred = project_filaments(original,cfg,[result["slot"]])
        self.assertEqual(gradient.read_chains(transferred)[mapped[0]]["curves"],curves)

    def test_multicolor_rejects_nonphysical_or_disordered_stops(self):
        paths = dict(slots=[1,2,3],ratios=[],gradient=dict(positions=[0,.5,1],perPart=False))
        cfg = json.loads((self.initial/"project.config").read_bytes())
        cfg["filament_type"][3] = "ABS"
        saved = self.root/"scope.config"
        saved.write_text(json.dumps(cfg))
        palette(saved,self.initial)
        for fields in [dict(slots=[1,1,1]),dict(slots=[1,2,4]),dict(slots=[1,2,True]),
                       dict(slots=[1,2,333]),dict(ratios=[30,30,40]),
                       dict(gradient=dict(positions=[0,.5,1],perPart=1)),
                       *(dict(gradient=dict(positions=[0,.5,1],perPart=False,curves=c)) for c in
                         (None, [[]], [[], [[0,0],[.6,.9],[.7,.3],[1,1]]], [[], [[0,0],[.5,.1],[.5,.2],[1,1]]],
                          [[],[[.1,.2],[1,1]]], [[],[[0,0],[.2,.3]]], [[],[[0,0],[.5,True],[1,1]]])),
                       *(dict(gradient=dict(positions=p,perPart=False)) for p in
                         ([0,0,1],[.1,.5,1],[0,.5,.9],[0,.5,.5,1],[0,1], [0,float("nan"),1]))]:
            with self.assertRaises(ValueError):
                self.perform(self.initial, op="preview", **(paths | fields))

    def test_chain_continuity_curves_independent_banks_and_legacy_edit(self):
        from gradient import (chain_native_bands, chain_slot_ids, ensure_chain_banks,
                              native_print_bands, read_chains, sample_ratios, write_chains)
        from mix_config import expand
        cfg = json.loads((self.initial/"project.config").read_bytes())
        cfg["filament_colour"][:3] = ["#0A2655", "#FFD21B", "#F8B591"]
        path = self.root/"high-contrast.config"
        path.write_text(json.dumps(cfg))
        palette(path,self.initial)
        positions = [0,.5,1]
        curves = [[[0,0],[.4,.12],[.75,.8],[1,1]], []]
        recipe = dict(slots=[1,2,3], ratios=[], gradient=dict(positions=positions, curves=curves, perPart=True))
        active, result = self.perform(self.initial, op="create", **recipe)
        owner = result["slot"]
        cfg = json.loads((active/"project.config").read_bytes())
        chain = read_chains(cfg)[owner]
        self.assertEqual(chain["curves"], curves)
        self.assertTrue(chain["perPart"])
        self.assertTrue(chain["layerCoverage"])
        stops = result["gradient"]["stops"]
        self.assertEqual([stops[i] for i in (0,32,64)],cfg["filament_colour"][:3])
        for color in stops[31:34]:
            self.assertLess(float(mixing.delta_e(mixing.lab([stops[32]])[0],mixing.lab([color]))[0]),2)
        # Recreate a native .87 recipe with its original curve and copies.
        archived = {k:chain[k] for k in ("slots","positions","curves","perPart")}
        rows = json.loads((self.initial/"palette.json").read_bytes())
        plan = mixing.RecipePlan(rows,mixing.catalog(mixing.DEFAULT_STUDIO))
        legacy_grad = dict(perPart=True,chain=archived)
        owner = plan.assign(recipe["slots"],[],result["hex"],legacy_grad)
        cfg = plan.config(json.loads((self.initial/"project.config").read_bytes()))
        chain = read_chains(cfg)[owner]
        bands = list(chain_native_bands(chain))
        def printed_progress(z):
            start = 0
            for end, _, native in bands:
                if z <= end:
                    return 1-sample_ratios(native, heights=[(z-start)/(end-start)])[0]
                start = end
        for x,y in curves[0]:
            self.assertAlmostEqual(printed_progress(x*.5), y, delta=.013)
        for i in range(1,101):
            x=i/100
            self.assertAlmostEqual(printed_progress(.5+x*.5), x*x*(3-2*x), delta=.013)
        cloned = ensure_chain_banks(cfg,owner,2)
        self.assertIs(ensure_chain_banks(cloned,owner,2),cloned)
        copy = read_chains(cloned)[owner]
        cuts, original_slots = native_print_bands(copy)
        other_cuts, other_slots = native_print_bands(copy,1)
        self.assertEqual(cuts,other_cuts)
        for s, other in zip(original_slots,other_slots):
            if cfg["filament_mixed_gradient"][s-1] == "1":
                self.assertNotEqual(s,other)
            else:
                self.assertEqual(s,other)
        self.assertEqual(chain_slot_ids(copy),list(dict.fromkeys(original_slots+other_slots)))
        for s, ss in zip(original_slots,other_slots):
            for key in ("filament_mixed_components","filament_mixed_gradient_range","filament_mixed_gradient_curve"):
                self.assertEqual(cloned[key][s-1],cloned[key][ss-1])
        with self.assertRaisesRegex(ValueError,"limit"):
            ensure_chain_banks(cfg,owner,100)
        self.assertEqual(read_chains(cfg)[owner],chain)
        from object_workspace import project_filaments
        original = json.loads((self.initial/"project.config").read_bytes())
        imported, fresh = project_filaments(original,cfg,[owner])
        compact = read_chains(fresh)[imported[0]]
        self.assertTrue(compact["layerCoverage"])
        self.assertEqual((compact["curves"],compact["perPart"]),(curves,True))
        self.assertEqual(len(compact["segments"])+len(compact["coverage"]),5)
        self.assertEqual(len(compact["levels"]),12)
        self.assertEqual(project_filaments(fresh,cfg,[owner]),(imported,None))
        for change in [dict(perPart=False),dict(curves=[[],[]])]:
            distinct = dict(recipe,gradient=dict(recipe["gradient"],**change))
            _, edited = self.perform(active,op="create",**distinct)
            self.assertNotEqual(owner,edited["slot"])
        # Genuine .86 notes have no curves/perPart and reserve just A→B, B→C.
        legacy = dict(slots=[1,2,3],positions=positions,segments=[9,10])
        old = expand(cfg, [(cfg,i,i) for i in range(8)] + [(cfg,0,None),(cfg,1,None)])
        for i, pair in enumerate(([1,2],[2,3]),8):
            mixing.set_recipe(old,i,pair,[50,50],"#556677",dict(range=[.9,.1],points=[],perPart=False))
        write_chains(old,{9:legacy})
        self.assertEqual(read_chains(old),{9:legacy})
        path.write_text(json.dumps(old))
        palette(path,self.initial)
        migrated, edit = self.perform(self.initial,op="create",**recipe)
        reloaded = json.loads((migrated/"project.config").read_bytes())
        self.assertEqual(read_chains(reloaded)[9],legacy)
        self.assertEqual(read_chains(reloaded)[edit["slot"]]["curves"],curves)
        self.assertNotEqual(edit["slot"],9)
        broken = dict(cloned,filament_mixed_gradient_range=cloned["filament_mixed_gradient_range"].copy())
        broken["filament_mixed_gradient_range"][other_slots[-1]-1] = "0.9,0.1"
        self.assertNotIn(owner,read_chains(broken))

    def test_five_colors_and_edit_reclaim_respect_saved_palette_and_shared_assignments(self):
        from gradient import read_chains
        from mix_config import expand
        base = json.loads((self.initial/"project.config").read_bytes())
        n = len(base["filament_colour"])
        existing = 60
        cfg = expand(base, [(base,i,i) for i in range(n)] + [(base,0,None)]*existing)
        for i in range(existing):
            mixing.set_recipe(cfg,n+i,[1,2],[20+i,80-i],"#445566")
        path = self.root/"nearly-full.config"
        path.write_text(json.dumps(cfg))
        palette(path,self.initial)
        targets = [dict(hex="#245588"),dict(hex="#445566",pinned=n+1,protect=True)]
        recipe = dict(index=0,slots=[5,4,3,2,1],ratios=[],
                      gradient=dict(positions=[0,.25,.5,.75,1],curves=[],perPart=False))
        first, made = self.perform(self.initial,op="batch",enabled=True,targets=targets,manual=recipe)
        owner = made["mapping"][0]
        self.assertEqual(owner,n+existing+1)
        snapshot = (first/"project.config").read_bytes()
        before = json.loads(snapshot)
        self.assertEqual(sum(v=="1" for v in before["filament_is_mixed"]),64)
        edit = dict(recipe,replaceChain=owner,gradient=dict(recipe["gradient"],positions=[0,.2,.5,.75,1]))
        targets[0]["pinned"] = owner
        second, result = self.perform(first,op="batch",enabled=True,targets=targets,manual=edit)
        self.assertEqual(result["mapping"], [owner,n+1])
        self.assertEqual((first/"project.config").read_bytes(),snapshot)
        after = json.loads((second/"project.config").read_bytes())
        self.assertEqual(read_chains(after)[owner]["positions"],edit["gradient"]["positions"])
        for key in ("filament_colour","filament_mixed_components","filament_mixed_sublayer_ratios"):
            self.assertEqual(after[key][:n+existing],cfg[key][:n+existing])
        self.assertEqual(result["pinned"],[True,True])
        # The other group's use, including a locked assignment, protects all
        # native helpers of the old recipe. Imported projects have no session
        # baseline that permits reclaim, even if the front end sends an old ID.
        with self.assertRaisesRegex(ValueError,"limit"):
            self.perform(first,op="batch",enabled=True,targets=[targets[0],dict(targets[1],pinned=owner)],manual=edit)
        reopened = self.root/"readonly-baseline"
        reopened.mkdir()
        palette(first/"project.config",reopened)
        with self.assertRaisesRegex(ValueError,"limit"):
            self.perform(reopened,op="batch",enabled=True,targets=targets,manual=edit)

    def test_legacy_ramps_migrate_only_in_an_independent_export(self):
        import gradient
        import gradient_paint
        import numpy as np
        from mix_config import expand
        base = json.loads((self.initial/"project.config").read_bytes())
        owner = len(base["filament_colour"])+1
        legacy = dict(slots=[3,1,2], positions=[0,.4,1], segments=list(range(owner,owner+6)),
                      curves=[[], [[0,0],[.3,.6],[1,1]]], perPart=False, rampBands=3)
        bands = list(gradient.chain_native_bands(legacy))
        cfg = expand(base, [(base,i,i) for i in range(owner-1)] +
                     [(base,a-1,None) for _,(a,_),_ in bands])
        for i,(_,pair,recipe) in enumerate(bands,owner-1):
            first = 50*sum(recipe["range"])
            mixing.set_recipe(cfg,i,pair,[first,100-first],"#445566",recipe)
        gradient.write_chains(cfg,{owner:legacy})
        self.assertEqual(gradient.read_chains(cfg)[owner],legacy)
        before = json.dumps(cfg)
        def compile_wall(**kwargs):
            return gradient_paint.compile_paint(cfg,np.array([[0,0,0],[1,0,2],[0,1,4]]),
                np.array([[0,1,2]]),np.array([owner]),[dict(start=0,count=1)],**kwargs)[0]
        self.assertIs(compile_wall(protected_slots=owner),cfg)
        self.assertIs(compile_wall(expand_palette=False),cfg)
        new = compile_wall()
        self.assertEqual(json.dumps(cfg),before)
        restored = gradient.read_chains(new)[owner]
        self.assertTrue(restored["layerCoverage"])
        self.assertEqual(restored["curves"], legacy["curves"])
        self.assertEqual(new["filament_mixed_gradient"][owner-1:], ["0"]*29)
        self.assertIs(gradient.upgrade_ramps(new,owner),new)
        new["filament_mixed_sublayer_ratios"][owner]="0.4,0.6"
        self.assertNotIn(owner,gradient.read_chains(new))

    def test_v3_linear_owner_upgrades_only_its_private_slots_on_full_export(self):
        import gradient
        import gradient_paint
        import numpy as np
        base = json.loads((self.initial/"project.config").read_bytes())
        rows = json.loads((self.initial/"palette.json").read_bytes())
        old = dict(slots=[4,2,3,1,2], positions=[0,.25,.5,.75,1], perPart=False,
                   curves=[[],[],[],[]], rampVersion=3, rampBands=1)
        plan = mixing.RecipePlan(rows, {})
        owner = plan.assign(old["slots"], [], "#778899", dict(chain=old, perPart=False))
        unrelated = plan.assign([1,2], [40,60], "#445566")
        source = plan.config(base)
        before = json.dumps(source)
        def export(**options):
            return gradient_paint.compile_paint(source, np.array([[0,0,0],[1,0,4],[0,1,8]]),
                np.array([[0,1,2]]),np.array([owner]),[dict(start=0,count=1)],**options)[0]
        self.assertIs(export(expand_palette=False),source)
        self.assertIs(export(protected_slots=owner),source)
        upgraded = export()
        self.assertEqual(json.dumps(source),before)
        new = gradient.read_chains(upgraded)[owner]
        self.assertTrue(new["layerCoverage"])
        for key in ("slots","positions","curves","perPart"):
            self.assertEqual(new[key],old[key])
        self.assertEqual(len(new["segments"]),4)
        self.assertNotIn(unrelated,gradient.chain_slot_ids(new))
        for key in ("filament_mixed_sublayer_ratios","filament_mixed_components","filament_colour"):
            self.assertEqual(source[key][unrelated-1],upgraded[key][unrelated-1])

    def test_v5_export_adds_only_available_shared_helpers_and_preserves_source(self):
        import gradient
        import gradient_paint
        import numpy as np
        base = json.loads((self.initial/"project.config").read_bytes())
        rows = json.loads((self.initial/"palette.json").read_bytes())
        source = dict(slots=[3,2,1], positions=[0,.4,1], perPart=False, curves=[[],[]])
        plan = mixing.RecipePlan(rows,{})
        legacy = gradient.smooth_chain(source,10)
        self.assertEqual(legacy["rampVersion"],5)
        owner = plan.assign(source["slots"], [], "#775533", dict(chain=legacy,perPart=False),budget=10)
        cfg = plan.config(base)
        pinned = json.dumps(cfg)
        def export(**options):
            return gradient_paint.compile_paint(cfg,np.array([[0,0,0],[1,0,12],[0,1,24]]),
                np.array([[0,1,2]]),np.array([owner]),[dict(start=0,count=1)],**options)[0]
        self.assertIs(export(protected_slots=owner),cfg)
        self.assertIs(export(expand_palette=False),cfg)
        upgraded = export()
        self.assertEqual(json.dumps(cfg),pinned)
        self.assertEqual(gradient.read_chains(cfg)[owner]["rampVersion"],5)
        current = gradient.read_chains(upgraded)[owner]
        self.assertTrue(current["layerCoverage"])
        self.assertEqual(len(current["segments"]),2)
        self.assertEqual(len(current["levels"]),24)
        self.assertEqual(gradient.native_print_bands(current)[0],[.4])
        self.assertEqual(gradient.smooth_chain(source,11)["bridgeStops"],[1])
        self.assertNotIn("guardedSegments",gradient.smooth_chain(source,14))
        self.assertIs(gradient.upgrade_ramps(upgraded,owner),upgraded)

    def test_v4_private_helpers_upgrade_without_rewriting_the_source(self):
        import gradient
        import gradient_paint
        import numpy as np
        base = json.loads((self.initial/"project.config").read_bytes())
        rows = json.loads((self.initial/"palette.json").read_bytes())
        old = dict(slots=[4,2,3], positions=[0,.4,1], perPart=False,
                   curves=[[],[]], rampVersion=4, rampBands=5)
        plan = mixing.RecipePlan(rows,{})
        owner = plan.assign(old["slots"], [], "#778899", dict(chain=old,perPart=False))
        cfg = plan.config(base)
        before = json.dumps(cfg)
        original = gradient.read_chains(cfg)[owner]
        self.assertEqual(original["rampVersion"],4)
        def export(**options):
            return gradient_paint.compile_paint(cfg, np.array([[0,0,0],[1,0,4],[0,1,8]]),
                np.array([[0,1,2]]),np.array([owner]),[dict(start=0,count=1)],**options)[0]
        self.assertIs(export(expand_palette=False), cfg)
        self.assertIs(export(protected_slots=owner), cfg)
        updated = export()
        migrated = gradient.read_chains(updated)[owner]
        self.assertTrue(migrated["layerCoverage"])
        self.assertEqual(migrated["positions"], original["positions"])
        self.assertEqual(updated["filament_mixed_gradient"][owner-1:],["0"]*29)
        self.assertEqual(json.dumps(cfg),before)

    def test_native_gradient_migrates_v2_and_survives_reordered_project(self):
        import gradient
        from mix_config import expand
        from object_workspace import project_filaments
        cfg = json.loads((self.initial/"project.config").read_bytes())
        n = len(cfg["filament_colour"])
        record = dict(slots=[1,2,1,3],positions=[0,.25,.6,1],perPart=True,curves=[[],[],[]],
                      rampBands=3,rampVersion=2,segments=list(range(n+1,n+10)))
        bands = list(gradient.chain_native_bands(record))
        old = expand(cfg,[(cfg,i,i) for i in range(n)]+[(cfg,a-1,None) for _,(a,_),_ in bands])
        for i,(_,pair,recipe) in enumerate(bands,n):
            first = 50*sum(recipe["range"])
            mixing.set_recipe(old,i,pair,[first,100-first],"#445566",recipe)
        gradient.write_chains(old,{n+1:record})
        original = json.dumps(old)
        native = gradient.upgrade_ramps(old,n+1)
        self.assertEqual(original,json.dumps(old))
        self.assertEqual(native["filament_mixed_gradient"][n:],["0"]*17)
        self.assertEqual(native["filament_mixed_components"][n:n+2],["1,2","1,3"])
        self.assertEqual(len(native["flush_volumes_matrix"]),(n+17)**2*len(native["flush_multiplier"]))
        dest = expand(cfg,[(cfg,i,i) for i in reversed(range(n))])
        selected,merged = project_filaments(dest,native,[n+1])
        imported = gradient.read_chains(merged)[selected[0]]
        self.assertEqual(imported["slots"],[n,n-1,n,n-2])
        self.assertTrue(imported["layerCoverage"])
        self.assertTrue(imported["perPart"])
        self.assertEqual(project_filaments(merged,native,[n+1]),(selected,None))

    def test_compact_reversed_pair_transfer_device_and_object_only(self):
        from device_palette import remap_to_project
        from gradient import chain_slot_ids, read_chains
        from match import export
        from mix_config import expand
        from object_workspace import project_filaments
        import numpy as np
        from zipfile import ZipFile
        # Reconstruct a .92 file without relying on the current editor to create fixed mixes.
        source = self.root/"legacy"
        source.mkdir()
        base = json.loads((self.initial/"project.config").read_bytes())
        rows = json.loads((self.initial/"palette.json").read_bytes())
        plan = mixing.RecipePlan(rows, mixing.catalog(mixing.DEFAULT_STUDIO))
        slots = [1,2,1,3]
        record = dict(slots=slots,positions=[0,.25,.6,1],perPart=True,curves=[[],[],[]],layerCoverage=True)
        owner = plan.assign(slots,[],"#555555",dict(chain=record,perPart=True))
        path = source/"project.config"
        path.write_text(json.dumps(plan.config(base)))
        palette(path,source)
        cfg = json.loads((source/"project.config").read_bytes())
        chain = read_chains(cfg)[owner]
        self.assertEqual(chain["segments"][0],chain["segments"][1])
        self.assertEqual(len(chain_slot_ids(chain)),17)
        base = json.loads((self.initial/"project.config").read_bytes())
        reordered = expand(base,[(base,i,i) for i in reversed(range(len(base["filament_colour"])))])
        choices = [owner,*dict(chain["coverage"]).values(),chain["segments"][-1],chain["levels"][0][-1]]
        mapped, dest = project_filaments(reordered,cfg,choices)
        other = read_chains(dest)[mapped[0]]
        self.assertEqual(other["slots"],[8,7,8,6])
        self.assertEqual([dict(other["coverage"])[s] for s in [8,7,6]],mapped[1:4])
        self.assertEqual(other["segments"][-1],mapped[-2])
        self.assertEqual(other["levels"][0][-1],mapped[-1])
        self.assertEqual(project_filaments(dest,cfg,choices),(mapped,None))
        target = self.root/"target"
        target.mkdir()
        path = target/"project.config"
        path.write_text(json.dumps(dest))
        palette(path,target)
        mapping = self.root/"device.json"
        mapping.write_text(json.dumps(dict(mapping=choices)))
        remap_to_project(source,target,mapping)
        self.assertEqual(json.loads(mapping.read_bytes())["mapping"],mapped)
        # A full project compiles its own private ramp bank. Adding just
        # geometry to that exported palette must reproduce the same paint.
        mesh, grouping = self.root/"mesh",self.root/"grouping"
        mesh.mkdir()
        grouping.mkdir()
        np.array([[0,0,0],[4,0,0],[0,4,0],[0,0,4]],"<f4").tofile(mesh/"vertices.bin")
        np.array([[0,2,1],[0,1,3],[0,3,2],[1,2,3]],"<u4").tofile(mesh/"faces.bin")
        np.zeros((4,3),"u1").tofile(mesh/"rgb.bin")
        (mesh/"mesh.json").write_text(json.dumps(dict(name="tower",bounds=[0,0,0,4,4,4])))
        (grouping/"groups.json").write_text(json.dumps([dict(hex="#000000",ratio=1)]))
        (grouping/"labels.bin").write_bytes(bytes(4))
        req = self.root/"object.json"
        req.write_text(json.dumps(dict(mapping=[owner],height=4,limit=1)))
        models = []
        exported = self.root/"compiled"
        exported.mkdir()
        for model_only in (False,True):
            project = self.root/f"handoff-{model_only}.3mf"
            export(mesh,grouping,exported if model_only else source,req,project,model_only=model_only)
            if not model_only:
                palette(project,exported)
                compiled = json.loads((exported/"project.config").read_bytes())
                reopened = read_chains(compiled)[owner]
                self.assertEqual(dict(reopened, levels=reopened["levels"][:12]),chain)
                self.assertEqual(len(reopened["levels"]),24)
                self.assertEqual(compiled["filament_mixed_gradient"][owner-1:],["0"]*29)
                self.assertEqual(reopened["slots"],chain["slots"])
                self.assertEqual(reopened["positions"],chain["positions"])
                self.assertTrue(reopened["perPart"])
                self.assertEqual(json.loads((source/"project.config").read_bytes()), cfg)
            with ZipFile(project) as archive:
                model = b"".join(archive.read(n) for n in archive.namelist() if n.endswith(".model"))
                import re
                models.append(re.findall(rb'paint_color="([^"]+)"',model))
                self.assertEqual("Metadata/project_settings.config" in archive.namelist(),not model_only)
        self.assertTrue(models[0])
        self.assertEqual(models[0],models[1])
        # At the mixed-slot limit reserve both midpoints atomically.
        crowded = expand(base,[(base,i,i) for i in range(8)]+[(base,0,None)]*62)
        for i in range(8,70):
            mixing.set_recipe(crowded,i,[1,2],[50,50],"#555555")
        path.write_text(json.dumps(crowded))
        palette(path,target)
        full, made = self.perform(target,op="create",slots=[3,2,1],ratios=[],
                                gradient=dict(positions=[0,.5,1],perPart=False))
        packed = json.loads((full/"project.config").read_bytes())
        self.assertEqual(packed["filament_mixed_gradient"][-2:],["0","0"])
        self.assertEqual(read_chains(packed)[made["slot"]]["segments"],[71,72])
        with self.assertRaisesRegex(ValueError,"limit"):
            self.perform(full,op="create",slots=[3,2,1],ratios=[],gradient=dict(positions=[0,.6,1],perPart=False))

    def test_import_reserves_two_chains_before_optional_levels(self):
        from gradient import read_chains
        from mix_config import expand
        from object_workspace import project_filaments
        base = json.loads((self.initial/"project.config").read_bytes())
        first, one = self.perform(self.initial,op="create",slots=[1,2,3],ratios=[],
                                  gradient=dict(positions=[0,.5,1],perPart=False))
        both, two = self.perform(first,op="create",slots=[2,3,4],ratios=[],
                                 gradient=dict(positions=[0,.4,1],perPart=True))
        src = json.loads((both/"project.config").read_bytes())
        requested = [two["slot"],one["slot"]]
        def fill(cfg, count):
            size = len(cfg["filament_colour"])
            cfg = expand(cfg,[(cfg,i,i) for i in range(size)]+[(cfg,0,None)]*count)
            for i in range(size,size+count):
                mixing.set_recipe(cfg,i,[1,4],[40,60],"#445566")
            return cfg
        dst = fill(base,60)
        selected, merged = project_filaments(dst,src,requested)
        self.assertEqual(selected,[69,71])
        for owner in selected:
            self.assertEqual(len(read_chains(merged)[owner]["segments"]),2)
            self.assertNotIn("coverage",read_chains(merged)[owner])
        self.assertEqual(project_filaments(merged,src,requested),(selected,None))
        # A previously imported owner costs zero even when listed after the
        # new one. The new chain takes the two remaining slots.
        first_only = json.loads((first/"project.config").read_bytes())
        count = sum(v=="1" for v in first_only["filament_is_mixed"])
        dst = fill(first_only,62-count)
        selected, merged = project_filaments(dst,src,requested)
        self.assertEqual(selected,[71,one["slot"]])
        self.assertEqual(sum(v=="1" for v in merged["filament_is_mixed"]),64)

    def test_gradient_switch_remap_and_explicit_assignment(self):
        gradient = dict(range=[.9, .1], points=[[0, .9], [1, .1]], perPart=False)
        recipe = dict(slots=[1, 2], ratios=[50, 50], gradient=gradient)
        _, preview = self.perform(self.initial, op="preview", **recipe)
        goals = [dict(hex=preview["hex"]), dict(hex=preview["hex"])]
        active, reply = self.perform(self.initial, op="batch", enabled=True, targets=goals,
                                     manual=dict(index=0, **recipe))
        slot = reply["mapping"][0]
        self.assertTrue(reply["pinned"][0])
        self.assertEqual(reply["items"][slot-1]["gradient"]["points"], [])
        self.assertEqual(json.loads((active / "project.config").read_bytes())["filament_mixed_gradient_curve"][-1], "")
        goals[0]["pinned"] = slot
        _, matched = self.perform(active, op="batch", enabled=True, targets=goals)
        self.assertEqual(matched["mapping"][0], slot)
        self.assertNotEqual(matched["mapping"][1], slot)
        kit, shifted = self.perform(active, op="batch", enabled=True, kit=True, targets=goals)
        self.assertEqual(shifted["mapping"][0], slot+5)
        self.assertEqual(shifted["items"][slot+4]["gradient"], reply["items"][slot-1]["gradient"])
        off, result = self.perform(active, op="batch", enabled=False, targets=goals)
        self.assertFalse(result["derived"])
        self.assertEqual(json.loads((off / "project.config").read_bytes()),
                         json.loads((self.initial / "project.config").read_bytes()))
        _, protected = self.perform(active, op="batch", enabled=False,
                                    targets=[dict(goals[0], protect=True), goals[1]])
        self.assertEqual(protected["mapping"][0], slot)
        # An imported gradient is part of the immutable baseline, yet can never win
        # an automatic flat-color assignment (even when its nominal shade is exact).
        imported, created = self.perform(self.initial, op="create", **recipe)
        _, automatic = self.perform(imported, op="batch", enabled=True, targets=[goals[1]])
        self.assertNotIn(created["slot"], automatic["mapping"])

    def test_object_writeback_inserts_external_bases_before_old_mixed_slots(self):
        from zipfile import ZipFile
        from test_studio_objects import StudioObjects, RESOURCE
        import project
        fixture = StudioObjects()
        fixture.root, fixture.src = self.root, self.root / "source.3mf"
        fixture.fixture()
        original = self.root / "oldmix.3mf"
        curve = "0.0000,0.9000|0.5000,0.7500|1.0000,0.1000"
        with ZipFile(fixture.src) as before, ZipFile(original, "w") as after:
            for name in before.namelist():
                data = before.read(name)
                if name == "Metadata/project_settings.config":
                    cfg = json.loads(data)
                    cfg.update(filament_is_mixed=["0", "0", "1"], filament_mixed_components=["", "", "1,2"],
                               filament_mixed_sublayer_ratios=["", "", "0.5,0.5"], support_interface_filament="3")
                    data = json.dumps(cfg)
                elif name == RESOURCE:
                    data = data.replace(b'paint_color="4"', b'paint_color="0C"')
                elif name == project.SETTINGS:
                    data = data.replace(b'<object id="6">', b'<object id="6"><metadata key="extruder" value="3"/>')
                after.writestr(name, data)
            after.writestr("Metadata/layer_config_ranges.xml",
                           '<objects><object id="1"><range><option opt_key="extruder">3</option></range></object></objects>')
        dirs = fixture.open(original, "7")
        foreign = dict(filament_colour=["#FF0000", "#775599", "#A06565"], filament_is_mixed=["0", "0", "1"],
                       filament_mixed_components=["", "", "1,2"], filament_mixed_sublayer_ratios=["", "", "0.5,0.5"],
                       filament_mixed_gradient=["0", "0", "1"], filament_mixed_gradient_range=["", "", "0.9000,0.1000"],
                       filament_mixed_gradient_curve=["", "", curve], filament_mixed_gradient_per_part=["0", "0", "1"])
        project.dump(dirs[2] / "project.config", foreign)
        dest = self.root / "imported-gradient.3mf"
        fixture.save(original, dirs, dest, [1, 3, 3], [dict(modelObject="7", parent=0)])
        with ZipFile(dest) as archive:
            cfg = json.loads(archive.read("Metadata/project_settings.config"))
            self.assertEqual(cfg["filament_is_mixed"], ["0", "0", "0", "1", "1"])
            self.assertEqual(cfg["filament_mixed_components"][-2:], ["1,2", "1,3"])
            self.assertEqual(cfg["filament_mixed_gradient_curve"][-1], curve)
            self.assertEqual(cfg["filament_mixed_gradient_per_part"][-1], "1")
            self.assertEqual(cfg["support_interface_filament"], "4")
            self.assertIn(b'>4</option>', archive.read("Metadata/layer_config_ranges.xml"))
            self.assertEqual(archive.read("Metadata/unrelated.bin"), b"unchanged")
        # Unselected object and its shared painted face still use the same original recipe.
        before, _, _ = fixture.open(original, "6")
        after, _, _ = fixture.open(dest, "6")
        self.assertEqual(list((before / "slots.bin").read_bytes()), [3, 3, 3])
        self.assertEqual(list((after / "slots.bin").read_bytes()), [4, 4, 4])
        edited, groups, _ = fixture.open(dest, "7")
        self.assertEqual(list((edited / "slots.bin").read_bytes()), [5, 5, 5])
        self.assertIn(5, project.load(groups / "restore.json")["mapping"])

    def test_gradient_palette_measurements_validation_and_device_identity(self):
        from device_palette import remap_to_project
        gradient = dict(range=[.1, .9], points=[], perPart=False)
        recipe = dict(slots=[1, 2], ratios=[50, 50], gradient=gradient)
        for invalid in [dict(slots=[1, 2, 3], ratios=[30, 30, 40]),
                        dict(gradient=dict(gradient, range=[0, 1.01])),
                        dict(gradient=dict(gradient, points=[[0, .1], [.3, 1]])),
                        dict(gradient=dict(gradient, points=[[0, .1], [0, .9]])),
                        dict(gradient=dict(gradient, points=[[0, .5]])),
                        dict(gradient=dict(gradient, perPart="1"))]:
            with self.assertRaises(ValueError):
                self.perform(self.initial, op="create", **(recipe | invalid))
        # Studio looks up measured RGB pairs even on generic spools.
        cfg = json.loads((self.initial / "project.config").read_bytes())
        cfg["filament_colour"][:2] = ["#0086D6", "#EC008C"]
        path = self.root / "measured.config"
        path.write_text(json.dumps(cfg))
        palette(path, self.initial)
        _, measured = self.perform(self.initial, op="preview", **recipe)
        self.assertEqual(measured["gradient"]["stops"][8], "#965E9E")  # A20/B80
        fixed, flat = self.perform(self.initial, op="create", slots=[1, 2], ratios=[50, 50])
        mixed, applied = self.perform(fixed, op="create", **recipe)
        request = self.root / "mapping.json"
        request.write_text(json.dumps(dict(mapping=[applied["slot"]])))
        with self.assertRaisesRegex(ValueError, "Sync the selected filaments"):
            remap_to_project(mixed, fixed, request)
        remap_to_project(mixed, mixed, request)
        self.assertEqual(json.loads(request.read_bytes())["mapping"], [applied["slot"]])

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
