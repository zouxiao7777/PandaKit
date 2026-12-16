"""Native facet subdivision, inherited paint and editable Studio subfaces."""
from bisect import bisect_right
from io import BytesIO
from pathlib import Path
import json
import os
import sys
import unittest
from unittest.mock import patch
from xml.etree import ElementTree as ET

import numpy as np

sys.path.insert(0, str(os.environ.get("PANDAKIT_ENGINE_DIR", Path(__file__).resolve().parents[1] / "Engine")))
import gradient
import gradient_paint
import project


def config():
    cfg = {
        "filament_is_mixed": ["0", "0", "0", "0", "1", "1", "1"],
        "filament_mixed_components": ["", "", "", "", "1,2", "2,3", "3,4"],
        "filament_mixed_gradient": ["0", "0", "0", "0", "1", "1", "1"],
        "filament_mixed_gradient_per_part": ["0"] * 7,
        "filament_mixed_gradient_range": [""] * 4 + ["0.9,0.1"] * 3,
    }
    gradient.write_chains(cfg, {5: dict(slots=[1, 2, 3, 4], positions=[0, .25, .7, 1], segments=[5, 6, 7])})
    return cfg


def model(paint):
    return (b'<object id="1"><mesh><vertices><vertex x="0" y="0" z="0"/>'
            b'<vertex x="4" y="0" z="2.8"/><vertex x="0" y="4" z="8"/>'
            b'</vertices><triangles><triangle v1="0" v2="1" v3="2" paint_color="' +
            paint.encode() + b'"/></triangles></mesh></object>')


class SequentialGradientPaint(unittest.TestCase):
    def test_consecutive_pairs_share_physical_layers_without_splitting_native_interiors(self):
        chain = dict(slots=[3,2,1], positions=[0,.5,1], curves=[[],[]],
                     segments=[5,6], rampBands=1, rampVersion=7, perPart=False)
        cuts, slots = gradient_paint.ramp_bands(chain,0,93.025,0,.2,.2)
        np.testing.assert_allclose(cuts,[.2,46.4,46.8,92.8])
        self.assertEqual(slots,(-3,5,-2,6,-1))
        # A user-specified hold narrower than a layer collapses to the same join.
        hold = dict(chain,slots=[3,2,2,1],positions=[0,.5014,.5015,1],curves=[[],[],[]])
        self.assertEqual(gradient_paint.ramp_bands(hold,0,93.025,0,.2,.2),(cuts,slots))
        # Only two printable layers per interval, including a taller first layer.
        cuts, slots = gradient_paint.ramp_bands(chain,2,2.9,2,.3,.2)
        self.assertEqual(slots,(-3,-2,-1))
        np.testing.assert_allclose(cuts,[2.3,2.7])

    def test_standalone_pure_ends_are_editable_after_the_source_marker_is_stripped(self):
        cfg = dict(config(),filament_mixed_gradient_curve=[""]*7)
        gradient.write_chains(cfg,{})
        for ends, expected in (([1,0],(-1,5,-2)),([0,1],(-2,5,-1)),
                               ([1,.25],(-1,5)),([.75,0],(5,-2))):
            grad = dict(range=ends,points=[],perPart=True)
            gradient.write_gradient(cfg,4,grad)
            self.assertEqual(gradient.read_gradient(cfg,4),grad)
            self.assertFalse(gradient.read_chains(cfg))
            chain = gradient.paint_recipes(cfg)[5]
            self.assertTrue(chain["perPart"])
            cuts, slots = gradient_paint.ramp_bands(chain,1.1,3.1,0,.3,.2)
            self.assertEqual(slots,expected)
            self.assertTrue(all(1.1 < z < 3.1 for z in cuts))
            reader = gradient_paint.PaintReader(cfg)
            for s in expected:
                code = gradient.coverage_leaf(-s,5) if s < 0 else project.leaf_code(s)
                self.assertEqual(reader.logical(code,None,1), project.leaf_code(5))
            self.assertEqual(reader.logical(project.leaf_code(1),None,1),project.leaf_code(1))
        gradient.write_gradient(cfg,4,dict(range=[.9999,.0001],points=[],perPart=False))
        self.assertFalse(gradient.paint_recipes(cfg))

    def test_fine_grid_is_opt_in_only_for_standalone_multistop_exports(self):
        from match import gradient_print_config
        cfg = dict(config(), min_layer_height=["0.08"], layer_height="0.2", initial_layer_print_height="0.2")
        fine = dict(gradientLayerHeight=.08)
        self.assertIs(gradient_print_config(cfg, {}, [5], False), cfg)
        self.assertIs(gradient_print_config(cfg, fine, [5], True), cfg)
        self.assertIs(gradient_print_config(cfg, fine, [1], False), cfg)
        result = gradient_print_config(cfg, fine, [5], False)
        self.assertEqual(result, dict(cfg, layer_height="0.08"))
        self.assertEqual(cfg["layer_height"], "0.2")
        with self.assertRaises(ValueError):
            gradient_print_config(dict(cfg, min_layer_height=["0.08", "0.12"]), fine, [5], False)

    def test_shoulder_dose_counts_actual_blanks_and_three_spool_layers(self):
        # Sum the real helper thicknesses across each junction of the unicorn.
        # Two independently rounded sides have one 10%-1% step of tolerance.
        height = 93.02533
        for bases, positions in (([9,6,3,4,6], [0,.25,.5,.75,1]),
                                 ([6,9,3,6,9], [0,.3149,.581,.8531,1])):
            chain = gradient.smooth_chain(dict(slots=bases, positions=positions,
                perPart=False, curves=[[]]*4), 64)
            native = list(gradient.chain_native_bands(chain))
            chain["segments"] = list(range(11,11+len(native)))
            for step in (.2,.08):
                cuts, ids = gradient_paint.ramp_bands(chain, 0, height, 0, .2, step)
                edges = gradient_paint._layer_edges(0, height, 0, .2, step)
                mid = (edges[:-1]+edges[1:])*.5
                layers = np.array(ids)[np.searchsorted(cuts, mid)]
                sample = gradient.transition_sampler([])
                for i, base in enumerate(bases[1:-1], 1):
                    target = actual = 0.
                    for seg in (i-1,i):
                        lo, hi = np.array(positions[seg:seg+2])*height
                        start, end = np.searchsorted(mid, [lo, hi])
                        for j in range(start, end):
                            y = sample((mid[j]-lo)/(hi-lo))[0]
                            if (1-y if seg < i else y) > .1:
                                continue
                            a, b = (edges[j:j+2]-lo)/(hi-lo)
                            mean = gradient.transition_average(sample, [], a, b)
                            target += min(.1, 1-mean if seg < i else mean)
                            slot = layers[j]
                            if slot == -base:
                                continue
                            _, pair, recipe = native[slot-11]
                            dose = recipe["fixed"]
                            ratios = (dose, 1-dose) if len(pair) == 2 else dose
                            actual += 1-ratios[pair.index(base)]
                    self.assertAlmostEqual(target, actual, delta=.09001)

    def test_every_subface_is_in_its_studio_height_band(self):
        cfg = config()
        code = gradient_paint.band_triangle((0, 2.8, 8), (2, 5.6), tuple(map(project.leaf_code, (5, 6, 7))), .02)
        part = dict(id="1", slot=1)
        mesh = model(code)
        xyz, indices, slots, *_ = project.split_mesh(BytesIO(mesh), part, 0)
        self.assertEqual(set(slots), {5, 6, 7})
        z = xyz[np.array(indices).reshape(-1, 3), 2]
        for slot, (lo, hi) in zip((5, 6, 7), ((0, 2), (2, 5.6), (5.6, 8))):
            sample = z[np.array(slots) == slot]
            self.assertGreaterEqual(sample.min(), lo - .02001)
            self.assertLessEqual(sample.max(), hi + .02001)
        # A Studio resave that removed private annotations still opens this as
        # one original triangle assigned to the user's four-stop recipe.
        _, indices, restored, *_ = project.split_mesh(BytesIO(mesh), part, 0, gradient_paint.PaintReader(cfg))
        self.assertEqual(list(indices), [0, 1, 2])
        self.assertEqual(list(restored), [5])

    def test_equal_gradient_on_preexisting_subfaces_preserves_original_subdivision(self):
        cfg = config()
        reader = gradient_paint.PaintReader(cfg)
        owners = gradient.read_chains(cfg)
        part = dict(id="1", slot=1, triangles=1, leaves=3)
        before = model("4442")
        desired = np.full(3, 5, dtype="u1")
        updated = project.rewrite_object(before, part, desired, np.ones(3), gradient_paint.PaintReader({}), None, owners)
        _, indices, slots, *_ = project.split_mesh(BytesIO(updated), part, 0, reader)
        self.assertEqual(len(indices), 9)
        self.assertEqual(list(slots), [5, 5, 5])
        # Recolor only the second of the preserved source subfaces.
        next_paint = np.array([5, 3, 5])
        updated = project.rewrite_object(updated, part, next_paint, desired, reader,
                                         [project.leaf_code(6), None, None], owners)
        _, _, slots, *_ = project.split_mesh(BytesIO(updated), part, 0, reader)
        self.assertEqual(list(slots), [5, 3, 5])
        self.assertEqual(ET.fromstring(updated).find(".//triangle").get("v1"), "0")

    def test_per_part_coverage_folds_back_to_one_local_selection(self):
        from mixing import RecipePlan
        engine = Path(project.__file__).parent
        base = json.loads((engine / "default.config").read_bytes())
        rows = [dict(id=i+1, hex=c, mixed=False) for i, c in enumerate(base["filament_colour"])]
        plan = RecipePlan(rows, {})
        chain = dict(slots=[1, 2, 3], positions=[0, .3, 1], curves=[[], []], perPart=True)
        with patch("mixing.continuous_pair_colors", side_effect=lambda colors, ratios, table: [colors[0]] * len(ratios)):
            owner = plan.assign(chain["slots"], [], rows[0]["hex"], dict(chain=chain, perPart=True))
        cfg = plan.config(base)
        # Identical local face indices on unequal parts belong to independent
        # native ranges, even though both actual part defaults are physical.
        v = np.array([[0, 0, 0], [1, 0, 10], [0, 1, 10],
                      [2, 0, 0], [3, 0, 5], [2, 1, 5]], dtype="f4")
        f = np.array([[0, 1, 2], [0, 2, 1], [3, 4, 5], [3, 5, 4]])
        obj = dict(start=0, count=4, parts=[dict(leaves=2), dict(leaves=2)])
        paint = np.array([owner, 4, owner, 4])
        compiled, codes = gradient_paint.compile_paint(cfg, v, f, paint, [obj])
        result = gradient.read_chains(compiled)[owner]
        aliases = dict(result["coverage"])
        self.assertEqual(set(aliases), {1, 2, 3})
        self.assertFalse(result.get("copies"))
        # Taller and shorter parts reach the red stop at their own heights,
        # while both use the same native, printable slots.
        native = gradient.chain_slot_ids(result)
        for tree in (codes[0], codes[2]):
            used = {v for count, v in project.tokens(tree) if not count}
            self.assertTrue(used.issubset(native))
            self.assertTrue(set(aliases.values()).issubset(used))
        self.assertNotEqual(codes[0], codes[2])
        self.assertIsNone(codes[1])
        self.assertIsNone(codes[3])
        reader = gradient_paint.PaintReader(compiled)
        for code in (codes[0], codes[2]):
            self.assertEqual(reader.logical(code, None, 4), project.leaf_code(owner))
        # Writing the object again uses the same banks and stable native trees.
        again, repeated = gradient_paint.compile_paint(compiled, v, f, paint, [obj])
        self.assertIs(again, compiled)
        self.assertEqual(list(repeated), list(codes))
        v[4:, 2] = 10
        same, _ = gradient_paint.compile_paint(cfg, v, f, np.full(4, owner), [obj])
        self.assertEqual(gradient.read_chains(same)[owner]["coverage"], result["coverage"])

    def test_boundary_caps_and_unselected_neighbours(self):
        cfg = config()
        # At 25% an upward top face belongs to the lower band. A downward
        # bottom face at the same Z belongs to the next band.
        v = np.array([[0, 0, 0], [2, 0, 8], [2, 1, 8], [0, 0, 2], [1, 0, 2], [0, 1, 2]], dtype="f4")
        f = np.array([[0, 1, 2], [3, 4, 5], [3, 5, 4], [0, 1, 2]])
        obj = dict(start=0, count=4)
        codes = np.full(4, None, dtype=object)
        z = v[f[:3], 2]
        gradient_paint.paint_run(codes, v, f, np.arange(3), z, z.min(1), z.max(1),
                                 (2, 5.6), (5, 6, 7), 5, None, .2, .02)
        self.assertIsNotNone(codes[0])
        self.assertEqual(list(codes[1:]), [None, project.leaf_code(6), None])

    def test_full_palette_recovers_pure_subtrees_inside_mixed_facets(self):
        cfg = config()
        reader = gradient_paint.PaintReader(cfg)
        marked = gradient.coverage_leaf(2, 5)
        ordinary = project.leaf_code(2)
        other = project.leaf_code(4)
        self.assertEqual(reader.logical(marked, None, 1), project.leaf_code(5))
        self.assertEqual(reader.logical(ordinary, None, 1), ordinary)
        self.assertEqual(reader.logical(marked + other + "1", None, 1),
                         project.leaf_code(5) + other + "1")

    def test_curve_controls_real_wall_coverage_at_each_stop(self):
        chain = dict(slots=[3, 9, 6], positions=[0, .5, 1],
                     curves=[[], [[0, 0], [.5, .16], [1, 1]]])
        levels = [[(0.,42), (.125,47), (.5,45), (.875,48), (1.,43)],
                  [(0.,43), (.125,49), (.5,46), (.875,50), (1.,44)]]
        low, high = 3.6, 96.8
        heights = np.arange(3.7, 96.8, .2)
        cuts, slots = gradient_paint.coverage_bands(chain, levels, low, high, 0, .2, .2)
        samples = [slots[bisect_right(cuts, z)] for z in heights]
        self.assertEqual((samples[0], samples[-1]), (42, 44))
        self.assertTrue(all(slot == 43 for slot in samples[229:237]))
        for i, entries in enumerate(levels):
            ratios = {slot: ratio for ratio, slot in entries}
            chosen = np.array([ratios[s] for s in samples[i*233:(i+1)*233]])
            desired = gradient.transition_sampler(chain["curves"][i])
            for start in range(0, len(chosen) - 20, 10):
                window = slice(start, start + 20)
                expected = [desired((index + .5) / 233)[0] for index in range(start, start+20)]
                self.assertAlmostEqual(chosen[window].mean(), np.mean(expected), delta=.025)

    def test_integrated_layer_dose_splits_at_control_points_and_stops(self):
        curve = [[0,0],[.17,.4],[.52,.4],[1,1]]
        sample = gradient.transition_sampler(curve)
        mean = lambda a,b: gradient.transition_average(sample,curve,a,b)
        self.assertAlmostEqual(mean(.2,.5),.4)
        self.assertAlmostEqual(mean(-.03,.17),.17*.2/.2)
        self.assertAlmostEqual(mean(0,1),.17*.2+.35*.4+.48*.7)
        self.assertAlmostEqual(mean(.52,1.12),(.48*.7+.12)/.6)

    def test_smooth_runs_follow_knots_and_keep_low_ratio_holds(self):
        curve = [[0,0],[.12,0],[.22,.05],[.42,.05],[.57,.61],[.8,.92],[1,1]]
        chain = gradient.smooth_chain(dict(slots=[6,3,6], positions=[0,.4,1], curves=[curve,[]],
                                          perPart=True), 64)
        self.assertEqual(chain["rampBands"],5)
        chain["segments"] = list(range(11,25))
        runs = list(gradient.ramp_runs(chain))
        lo, hi, pair, native = runs[2]
        self.assertEqual(pair, (6,3))
        self.assertTrue(native["perPart"])
        self.assertEqual(native["range"], [.9,.5025])
        self.assertTrue(native["points"])
        sample = gradient.transition_sampler(curve)
        for t, ratio in zip(np.linspace(0,1,65), gradient.sample_ratios(native)):
            self.assertAlmostEqual(1-ratio, sample((lo+t*(hi-lo))/.4)[0], delta=.0002)
        cuts, ids = gradient_paint.ramp_bands(chain,0,100,0,.2,.2)
        layers = np.array([ids[bisect_right(cuts,(i+.5)*.2)] for i in range(500)])
        self.assertTrue(np.all(layers[:24] == -6))
        self.assertTrue(np.all(np.isin(layers[44:84], [11,12])))
        self.assertAlmostEqual(np.mean(np.where(layers[44:84] == 11,.01,.1)),.05,delta=.003)
        for owner in (13,18):
            self.assertEqual(ids.count(owner),1)

    def test_solid_intervals_do_not_shift_native_helper_slots(self):
        chain = gradient.smooth_chain(dict(slots=[1,1,4,3,2,2], positions=[0,.1,.3,.6,.9,1],
                                           curves=[[] for _ in range(5)], perPart=False), 64)
        native = list(gradient.chain_native_bands(chain))
        chain["segments"] = list(range(11,11+len(native)))
        self.assertEqual(gradient.bridge_slots(chain), {3:26})
        self.assertEqual(dict(gradient.guard_slots(chain)), {2:[19,27,28,29,30],3:[24,31,32,33,34]})
        cuts, ids = gradient_paint.ramp_bands(chain,0,100,0,.2,.2)
        layers = np.array(ids)[np.searchsorted(cuts,np.arange(.1,100,.2))]
        self.assertTrue(np.all(layers[:50] == -1))
        self.assertTrue(np.all(layers[-50:] == -2))
        for i, slot in enumerate(layers[50:-50],50):
            spools = native[slot-11][1] if slot > 0 else (-slot,)
            if i < 100:
                self.assertTrue(set(spools) <= {1,4})
            if i >= 390:
                self.assertTrue(set(spools) <= {3,2})

    def test_descending_tail_preserves_integrated_dose_up_to_the_shared_shoulder(self):
        curve = [[0,0],[.39,.4],[.58,.65],[.7,.65],[1,1]]
        chain = gradient.smooth_chain(dict(slots=[9,6,3],positions=[0,.6,1],
            curves=[curve,[]],perPart=False), 64)
        native = list(gradient.chain_native_bands(chain))
        chain["segments"] = list(range(11,11+len(native)))
        self.assertEqual(chain["guardedSegments"],[0])
        self.assertEqual(gradient.bridge_slots(chain),{1:21})
        self.assertEqual(dict(gradient.guard_slots(chain)),{0:[14,22,23,24,25]})
        sample = gradient.transition_sampler(curve)
        self.assertGreater(native[2][2]["range"][1], .5)
        cuts, slots = gradient_paint.ramp_bands(chain,0,100,0,.2,.2)
        self.assertEqual(slots.count(13),1)
        residual = 0.
        for j in range(300):
            t = (j+.5)/300
            if not .4975 <= sample(t)[0] < .9:
                continue
            slot = slots[bisect_right(cuts,(j+.5)*.2)]
            self.assertIn(slot,[14,22,23,24,25])
            target = 1-gradient.transition_average(sample,curve,j/300,(j+1)/300)
            residual += target - native[slot-11][2]["fixed"]
            self.assertLessEqual(abs(residual),.05001)

    def test_gaps_between_actual_outer_walls_match_in_both_tool_orders(self):
        # Studio prints a lower ID below the shared colour and a higher ID
        # above it. Check the exposed lines between walls, not mixes/layer.
        for bases in ([9,6,3,4,6], [6,9,3,6,9], [1,2,3,2,1]):
            for positions in ([0,.25,.5,.75,1], [0,.3149,.581,.8531,1]):
                chain = gradient.smooth_chain(dict(slots=bases, positions=positions,
                    perPart=False, curves=[[]]*4), 64)
                native = list(gradient.chain_native_bands(chain))
                chain["segments"] = list(range(11,11+len(native)))
                components = {k: pair for k, (_,pair,_) in zip(chain["segments"], native)}
                self.assertEqual(chain["rampVersion"],6)
                for step in (.1,.2,.28):
                    cuts, ids = gradient_paint.ramp_bands(chain,0,93.025,0,.2,step)
                    edges = gradient_paint._layer_edges(0,93.025,0,.2,step)
                    centers = (edges[:-1]+edges[1:])*.5
                    layers = [components.get(s, (-s,)) for s in np.array(ids)[np.searchsorted(cuts,centers)]]
                    self.assertTrue(np.all(np.diff(cuts)>0))
                    for slot, (_, _, g) in zip(chain["segments"], native):
                        if "fixed" not in g:
                            self.assertEqual(ids.count(slot),1)
                    for i, base in enumerate(bases[1:-1], 1):
                        j = np.searchsorted(centers,positions[i]*93.025)
                        self.assertTrue(all(base in row for row in layers[j-10:j+10]))
                        def between(k):
                            return [s for s in layers[k-1] if s>base]+[s for s in layers[k] if s<base]
                        gaps = [between(k) for k in range(j-8,j+9)]
                        if bases[i-1] < base < bases[i+1]:
                            # Fade both colours through the shared material.
                            # Stacked lines or an extended blank run make a ring.
                            self.assertTrue(all(len(g) <= 1 for g in gaps))
                            self.assertTrue(all(any(gaps[k:k+3]) for k in range(15)))
                            self.assertTrue(8 <= sum(map(len, gaps)) <= 13)
                            lower, upper = bases[i-1], bases[i+1]
                            self.assertGreater(gaps[:8].count([lower]), gaps[:8].count([upper]))
                            self.assertGreater(gaps[-8:].count([upper]), gaps[-8:].count([lower]))
                            self.assertTrue([upper] in gaps[:8] or [lower] in gaps[-8:])
                        else:
                            self.assertEqual([len(g) for g in gaps], [1]*17, (bases, positions, step, j, gaps))
                            if bases[i-1] != bases[i+1]:
                                expected = {bases[i-1], bases[i+1]}
                                for half in (gaps[:8], gaps[-8:]):
                                    self.assertEqual({g[0] for g in half}, expected)

    def test_v5_limited_palette_retains_two_layer_recipe_across_every_stop(self):
        for positions in ([0,.25,.5,.75,1],[0,.3149,.581,.8531,1]):
            chain = gradient.smooth_chain(dict(slots=[9,6,3,4,6], positions=positions,
                                               perPart=False, curves=[[]]*4), 20)
            self.assertEqual(chain["rampVersion"], 5)
            chain["segments"] = list(range(11,31))
            for step in (.1,.2,.28):
                cuts, ids = gradient_paint.ramp_bands(chain,0,93.025,0,step,step)
                centers = np.arange(step/2,93.025,step)
                layers = np.array(ids)[np.searchsorted(cuts, centers)]
                self.assertTrue(np.all(np.diff(cuts)>0))
                self.assertEqual((layers[0],layers[-1]),(-9,-6))
                for i,x in enumerate(positions[1:-1]):
                    j = np.searchsorted(centers, x*93.025)
                    # Ordered AB,BC on both sides, with 99% from B in each layer.
                    left = 15 + i*5
                    np.testing.assert_array_equal(layers[j-2:j+2],[left,left+1]*2)
                    self.assertTrue(np.all(layers[j-6:j+6]>0))
                for slot, (_,_,_,recipe) in zip(chain["segments"],gradient.ramp_runs(chain)):
                    if "fixed" not in recipe:
                        self.assertEqual(ids.count(slot),1)

    def test_foreign_filament_stays_near_stop_and_out_of_drawn_plateau(self):
        curve = [[0,0],[.08,.02],[.45,.02],[1,1]]
        chain = gradient.smooth_chain(dict(slots=[6,3,4],positions=[0,.5,1],
                                          curves=[[],curve],perPart=False),64)
        chain["segments"] = list(range(11,25))
        cuts, ids = gradient_paint.ramp_bands(chain,0,100,0,.2,.2)
        layers = np.array(ids)[np.searchsorted(cuts, np.arange(.1,100,.2))]
        # No isolated 3/4 perimeter out in the 6/3 interval. A manually
        # specified 2% hold in the second pair uses only the selected pair.
        components = {s: pair for s, (_,pair,_) in zip(chain["segments"],gradient.chain_native_bands(chain),strict=True)}
        for slot in layers[:215]:
            self.assertNotIn(4, components.get(slot, (-slot,)))
        self.assertTrue(np.all(np.isin(layers[270:362],[16,17])))
        self.assertAlmostEqual(np.mean(np.where(layers[270:362] == 16,.01,.1)),.02,delta=.002)

    def test_joint_respects_pure_holds_and_sub_layer_intervals(self):
        chain = gradient.smooth_chain(dict(slots=[3,1,2,4],positions=[0,.5,.5001,1],
            curves=[[[0,0],[.8,1],[1,1]],[],[[0,0],[.2,0],[1,1]]], perPart=True),64)
        chain["segments"] = list(range(5, 5+len(list(gradient.chain_native_bands(chain)))))
        cuts, ids = gradient_paint.ramp_bands(chain,0,100,0,.2,.2)
        self.assertFalse(set(range(10,15)).intersection(ids))
        layers = np.array(ids)[np.searchsorted(cuts, np.arange(.1,100,.2))]
        self.assertTrue(np.all(layers[200:250] == -1))
        self.assertTrue(np.all(layers[250:300] == -2))
        cuts2, ids2 = gradient_paint.ramp_bands(chain,21,121,21,.2,.2)
        self.assertEqual(ids,ids2)
        np.testing.assert_allclose(np.array(cuts)+21,cuts2)

    def test_smooth_seams_fade_actual_perimeters_on_both_sides(self):
        # Five stops on the painted part of the 100 mm test model. Even a
        # 0.001 mm minority sublayer still makes a visible full-width line.
        bases = [9,6,3,4,6]
        chain = dict(slots=bases, positions=[0,.25,.5,.75,1], curves=[[]]*4,
                     segments=list(range(11,31)), perPart=False, rampBands=5, rampVersion=4)
        cuts, ids = gradient_paint.ramp_bands(chain,0,93.025,0,.2,.2)
        self.assertTrue(np.allclose(np.array(cuts)/.2,np.round(np.array(cuts)/.2)))
        self.assertTrue(np.all(np.diff(cuts)>0))
        layers = np.array([ids[bisect_right(cuts,(i+.5)*.2)] for i in range(465)])
        for i, (a,b) in enumerate(zip(bases,bases[1:])):
            runs = chain["segments"][5*i:5*i+5]
            for continuous in runs[1:4]:
                self.assertEqual(ids.count(continuous),1)
            section = layers[round(93.025*i/.8):round(93.025*(i+1)/.8)]
            self.assertTrue(np.all(np.isin(section,[-a,*runs,-b])))
            for values, spool in ((section,-a),(section[::-1],-b)):
                self.assertEqual(values[0],spool)
                counts = [np.count_nonzero(values[j:j+10]!=spool) for j in (0,10,20)]
                self.assertTrue(0 < counts[0] < counts[1] < counts[2],counts)

    def test_smooth_narrow_intervals_offset_and_initial_layer(self):
        chain = dict(slots=[3,1,2,4], positions=[0,.15,.1501,1], rampBands=3, rampVersion=4,
                     curves=[[],[],[]], perPart=True, segments=list(range(5,14)))
        cuts, ids = gradient_paint.ramp_bands(chain,.02,10.02,0,.32,.2)
        moved, slots = gradient_paint.ramp_bands(chain,21.02,31.02,21,.32,.2)
        self.assertEqual(ids,slots)
        np.testing.assert_allclose(np.array(cuts)+21,moved)
        self.assertTrue(np.all(np.diff(cuts)>0))
        self.assertFalse({8,9,10}.intersection(ids))
        self.assertEqual(gradient_paint.ramp_bands(chain,4.,4.,0,.2,.2),((),(-3,)))

    def test_native_repeated_pairs_use_one_continuous_run_per_interval(self):
        chain = dict(slots=[6,9,3,6,9], positions=[0,.3149,.581,.8531,1], curves=[[]]*4,
                     segments=[11,12,13,14], perPart=False, rampBands=1, rampVersion=3)
        cuts, slots = gradient_paint.ramp_bands(chain,0,93.025,0,.2,.2)
        np.testing.assert_allclose(cuts,[29.2,54.,79.4])
        self.assertEqual(slots,tuple(chain["segments"]))
        runs = list(gradient.ramp_runs(chain))
        self.assertEqual(len(runs),4)
        previous = None
        for (lo,hi,pair,native), a,b in zip(runs,chain["positions"][:-1],chain["positions"][1:],strict=True):
            self.assertAlmostEqual(lo,a)
            self.assertAlmostEqual(hi,b)
            self.assertNotIn("fixed",native)
            ratios = gradient.sample_ratios(native)
            self.assertTrue(np.all(np.diff(ratios)<0))
            self.assertLess(ratios[-1],.005)
            if previous:
                self.assertEqual(previous[0],pair[0])
                self.assertAlmostEqual(previous[1],ratios[0])
            previous = pair[1],1-ratios[-1]

    def test_native_custom_curve_and_linear_ends_share_ratios(self):
        curve = [[0,0],[.15,.25],[.65,.8],[1,1]]
        chain = dict(slots=[3,1,2],positions=[0,.6,1],curves=[curve,[]],perPart=True,
                     segments=[4,5,6,7],rampBands=1,rampVersion=3)
        runs = list(gradient.ramp_runs(chain))
        self.assertEqual(len(runs),4)
        self.assertTrue(all(r["perPart"] and "fixed" not in r for _,_,_,r in runs))
        self.assertTrue(all(r["range"][0]>r["range"][1] for _,_,_,r in runs))
        for left,right in zip(runs[:2],runs[1:3]):
            self.assertAlmostEqual(left[1],right[0])
            self.assertEqual(left[2],right[2])
            self.assertEqual(left[3]["range"][1],right[3]["range"][0])
        lo,hi,_,recipe = runs[1]
        self.assertTrue(recipe["points"])
        for x,y in curve[1:-1]:
            t = (.6*x-lo)/(hi-lo)
            self.assertAlmostEqual(gradient.sample_ratios(recipe,heights=[t])[0],1-y,delta=.0002)
        self.assertAlmostEqual(runs[3][0],.6)

    def test_legacy_five_stops_have_no_reverse_steps_in_studio_runs(self):
        # Reproduce a 100 mm, 500-layer print with 93.025 mm of painted wall.
        # Both spool orders occur and the second spool reappears at the top.
        stops = [9, 6, 3, 4, 6]
        chain = dict(slots=stops, positions=[0, .1, .25, .6, 1], curves=[[]]*4, perPart=False,
                     segments=list(range(59, 71)), rampBands=3, coverage=[[9,71],[6,72],[3,73],[4,74]])
        cuts, slots = gradient_paint.ramp_bands(chain, 0, 93.025, 0, .2, .2)
        self.assertEqual(tuple(sorted(set(cuts))), cuts)
        self.assertTrue(all(np.isclose(z/.2, round(z/.2)) for z in cuts))
        self.assertEqual(len(slots), len(cuts)+1)
        layers = np.array([slots[bisect_right(cuts, (i+.5)*.2)] for i in range(465)])
        actual = np.zeros((465, 10))
        for base, slot in chain["coverage"]:
            actual[layers == slot, base] = 1
        for slot, (_, (a,b), recipe) in zip(chain["segments"], gradient.chain_native_bands(chain), strict=True):
            indices = np.flatnonzero(layers == slot)
            self.assertTrue(len(indices))
            t = (np.arange(len(indices))+.5)/len(indices)
            weights = gradient.sample_ratios(recipe, heights=t)
            if "fixed" not in recipe and (a if weights[-1] >= .5 else b) == min(a,b):
                weights[-1] = float(a < b)
            actual[indices,a] = weights
            actual[indices,b] = 1-np.asarray(weights)
        z = (np.arange(len(actual))+.5)*.2/93.025
        for i,(a,b) in enumerate(zip(stops,stops[1:])):
            lo, hi = chain["positions"][i:i+2]
            mask = (z >= lo) & (z < hi)
            u = (z[mask]-lo)/(hi-lo)
            np.testing.assert_allclose(actual[mask,a]+actual[mask,b],1)
            self.assertTrue(np.all(np.diff(actual[mask,b]) >= -1e-6))
            self.assertLess(np.max(abs(actual[mask,b]-u*u*(3-2*u))),.065)
        self.assertLess(np.max(abs(np.diff(actual,axis=0))),.08)

    def test_five_stop_wall_blends_both_edges_and_preserves_each_segment_dose(self):
        stops = [9, 6, 3, 4, 6]
        chain = dict(slots=stops, positions=[0, .1, .25, .6, 1], curves=[[]]*4, perPart=False,
                     segments=list(range(59, 71)), rampBands=3, rampVersion=2)
        cuts, slots = gradient_paint.ramp_bands(chain, 0, 93.025, 0, .2, .2)
        z = (np.arange(465)+.5)*.2
        layers = np.array(slots)[np.searchsorted(cuts, z)]
        actual = np.zeros((len(z), 10))
        for base in set(stops):
            actual[layers == -base, base] = 1.
        for slot, (_, (a,b), recipe) in zip(chain["segments"], gradient.chain_native_bands(chain), strict=True):
            indices = np.flatnonzero(layers == slot)
            self.assertGreater(len(indices), 0)
            if "fixed" not in recipe:
                # A gap here makes Studio restart the curve.
                self.assertTrue(np.all(np.diff(indices) == 1))
            weights = np.array(gradient.sample_ratios(recipe, heights=(np.arange(len(indices))+.5)/len(indices)))
            if "fixed" not in recipe and b < a:
                weights[-1] = 0.
            actual[indices,a], actual[indices,b] = weights, 1.-weights
        t = z / 93.025
        for i,(a,b) in enumerate(zip(stops, stops[1:])):
            lo, hi = chain["positions"][i:i+2]
            mask = (t >= lo) & (t < hi)
            u = (t[mask]-lo)/(hi-lo)
            np.testing.assert_allclose(actual[mask,a]+actual[mask,b], 1.)
            weight = actual[mask,b]
            target = u*u*(3.-2.*u)
            self.assertGreater(len(np.unique(weight)), .55*len(u))
            self.assertLess(abs(np.mean(weight-target)), .01)
            self.assertLess(np.max(abs(np.convolve(weight-target, np.ones(7)/7., 'valid'))), .04)
        # The old export stayed pure pink for 29 layers then held 95:5
        # for 19 more. Count both pure and fixed plateaus across the joins.
        changes = np.flatnonzero(np.any(np.diff(actual,axis=0),axis=1))+1
        self.assertLessEqual(max(np.diff(np.r_[0,changes,len(z)])), 9)

    def test_custom_blend_follows_knots_and_never_leaks_across_a_hold(self):
        curve = [[0,0],[.2,0],[.5,.3],[.75,.95],[1,1]]
        chain = dict(slots=[1,2,3], positions=[0,.8,1], curves=[curve,[]], perPart=True,
                     segments=list(range(4,10)), rampBands=3, rampVersion=2)
        runs = list(gradient.ramp_runs(chain))
        lo, hi, _, recipe = runs[1]
        self.assertTrue(recipe["perPart"])
        self.assertAlmostEqual(gradient.sample_ratios(recipe, heights=[(.4-lo)/(hi-lo)])[0],.7,places=3)
        cuts, slots = gradient_paint.ramp_bands(chain, 0, 100, 0, .2, .2)
        layers = np.array(slots)[np.searchsorted(cuts, (np.arange(500)+.5)*.2)]
        self.assertTrue(np.all(layers[:80] == -1))
        # The last quarter of this segment has almost no first color.
        # Check its cumulative dose, not a minimum frequency of dark lines.
        sample = gradient.transition_sampler(curve)
        target = sum(1.-sample((i+.5)/400)[0] for i in range(300,400))
        self.assertEqual(set(layers[300:400]), {-2,6})
        self.assertLess(abs(.1*np.count_nonzero(layers[300:400]==6)-target), .1)
        shifted = gradient_paint.ramp_bands(chain, 20, 120, 20, .2, .2)
        self.assertEqual(slots, shifted[1])
        np.testing.assert_allclose(np.array(cuts)+20, shifted[0])
        chain["positions"][1] = .0001
        cuts, slots = gradient_paint.ramp_bands(chain, 4., 14., 4., .32, .2)
        self.assertTrue(np.all(np.diff(cuts)>0))
        self.assertFalse(set(slots).intersection({4,5,6,-1}))

    def test_narrow_intervals_offset_and_per_part_curve(self):
        chain = dict(slots=[3,1,2,4], positions=[0,.15,.1501,1], rampBands=3,
                     curves=[[[0,0],[.3,.75],[.85,.75],[1,1]], [], []],
                     perPart=True, segments=list(range(5,14)))
        runs = list(gradient.ramp_runs(chain))
        self.assertTrue(all(r[-1]["perPart"] for r in runs))
        self.assertTrue(any(len(r[-1]["points"]) > 2 for r in runs))
        expected = gradient_paint.ramp_bands(chain, .02, 10.02, 0, .32, .2)
        shifted = gradient_paint.ramp_bands(chain, 21.02, 31.02, 21, .32, .2)
        self.assertEqual(expected[1],shifted[1])
        np.testing.assert_allclose(np.array(expected[0])+21,shifted[0])
        self.assertTrue(np.all(np.diff(expected[0])>0))
        self.assertEqual(gradient_paint.ramp_bands(chain, 4.,4.,0,.2,.2),((),(-3,)))

    def test_translated_wall_facets_receive_identical_printable_bands(self):
        # Different wall lengths, orientations and XY coordinates at the same
        # heights use the same paint tree, including the tails of a transition.
        cfg = config()
        v = np.array([[0, 0, 0], [0, 8, 4], [0, 8, 8],
                      [5, 20, 0], [35, 20, 4], [35, 20, 8]], dtype='f4')
        faces = np.array([[0, 1, 2], [3, 4, 5], [3, 5, 4]])
        _, codes = gradient_paint.compile_paint(cfg, v, faces, np.array([5, 5, 2]),
                                                [dict(start=0, count=3)], expand_palette=False)
        self.assertIsNotNone(codes[0])
        self.assertEqual(codes[0], codes[1])
        self.assertIsNone(codes[2])

    def test_coverage_grid_survives_height_offset_and_slot_limit(self):
        chain = dict(slots=[4, 1, 4], positions=[0, .3, 1], curves=[[], []])
        settings = (chain, [[(0., -4), (1., -1)], [(0., -1), (1., -4)]])
        cuts, slots = gradient_paint.coverage_bands(*settings, 1.02, 11.02, 1., .32, .2)
        moved, again = gradient_paint.coverage_bands(*settings, 11.02, 21.02, 11., .32, .2)
        self.assertEqual(slots, again)
        np.testing.assert_allclose(np.asarray(cuts) + 10, moved)
        for cut in cuts:
            self.assertAlmostEqual((cut-1.32)/.2, round((cut-1.32)/.2))
        self.assertEqual(set(slots), {-1, -4})
        self.assertEqual(gradient_paint.coverage_bands(*settings, 3., 3., 1., .32, .2),
                         ((), (-4,)))



if __name__ == "__main__":
    unittest.main()
