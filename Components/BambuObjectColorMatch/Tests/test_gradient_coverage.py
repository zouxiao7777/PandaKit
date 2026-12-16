"""Check native pure-tool and midpoint ownership independently of model tessellation."""
from pathlib import Path
import copy
import os
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(os.environ.get("PANDAKIT_ENGINE_DIR", Path(__file__).resolve().parents[1] / "Engine"))))
import gradient
from gradient_paint import PaintReader
import mixing
import project
from filament_order import FilamentOrder
from mix_config import expand


def project_config(compact):
    base = {"filament_colour": ["#001122", "#FFAA33", "#885522", "#5566CC"]}
    chain = dict(slots=[1, 2, 1, 3], positions=[0, .2, .6, 1])
    if compact:
        chain.update(curves=[[], [], []], perPart=True, layerCoverage=True, segments=[5, 5, 6])
        pairs = [(1, 2), (1, 3)]
    else:
        chain["segments"] = [5, 6, 7]
        pairs = [(1, 2), (2, 1), (1, 3)]
    cfg = expand(base, [(base, i, i) for i in range(4)] + [(base, a-1, None) for a, _ in pairs])
    for index, pair in enumerate(pairs, 4):
        native = None if compact else dict(range=[.9, .1], points=[], perPart=False)
        mixing.set_recipe(cfg, index, pair, [50, 50], "#886644", native)
    gradient.write_chains(cfg, {5: chain})
    return cfg, chain


class GradientCoverage(unittest.TestCase):
    def test_refinement_is_symmetric_and_requires_space_for_every_pair(self):
        cfg, _ = project_config(True)
        with patch.object(mixing, "continuous_pair_colors", side_effect=lambda c, ratios, t: ["#886644"]*len(ratios)):
            coarse, _, _ = gradient.ensure_coverage_slots(cfg, 5)
            self.assertIs(gradient.ensure_coverage_slots(coarse, 5, False, refine=True)[0], coarse)
            # Two distinct pairs need twelve additional slots. Eleven must not
            # skew the mix toward one spool or only refine one of the pairs.
            size = len(coarse["filament_colour"])
            crowded = expand(coarse, [(coarse, i, i) for i in range(size)] +
                             [(coarse, 0, None)] * (64 - (size - 4) - 11))
            for i in range(size, len(crowded["filament_colour"])):
                mixing.set_recipe(crowded, i, [2, 4], [50, 50], "#665544")
            self.assertIs(gradient.ensure_coverage_slots(crowded, 5, refine=True)[0], crowded)
            fine, pure, mids = gradient.ensure_coverage_slots(coarse, 5, refine=True)
            self.assertIs(gradient.ensure_coverage_slots(fine, 5, refine=True)[0], fine)
        self.assertEqual(len(gradient.read_chains(coarse)[5]["levels"]), 12)
        for pair in [(1,2), (1,3)]:
            forward = gradient.coverage_levels(fine, 5, *pair, pure, mids)
            reverse = gradient.coverage_levels(fine, 5, *pair[::-1], pure, mids)
            self.assertEqual([w for w, _ in forward], [0., *(i/16 for i in range(2,15)), 1.])
            self.assertEqual(forward, [(1-w, s) for w, s in reversed(reverse)])

    def test_owned_aliases_and_bidirectional_midpoints_survive_reopen(self):
        for compact in (False, True):
            with self.subTest(compact=compact):
                cfg, initial = project_config(compact)
                self.assertEqual(gradient.read_chains(cfg), {5: initial})
                self.assertIs(gradient.ensure_coverage_slots(cfg, 5, expand_palette=False)[0], cfg)
                with patch.object(mixing, "continuous_pair_colors", side_effect=lambda c, ratios, t: ["#886644"]*len(ratios)):
                    expanded, pure, mids = gradient.ensure_coverage_slots(cfg, 5)
                saved = gradient.read_chains(expanded)[5]
                self.assertEqual(set(pure), {1, 2, 3})
                self.assertEqual(mids[1, 2], mids[2, 1])
                self.assertEqual(mids[3, 1], mids[1, 3])
                self.assertEqual(len(set(mids.values())), 2)
                intermediate = {s for _, _, _, s in saved["levels"]}
                self.assertEqual(set(gradient.chain_slot_ids(saved)),
                                 set(saved["segments"]) | set(pure.values()) | set(mids.values()) | intermediate)
                forward = gradient.coverage_levels(expanded, 5, 1, 2, pure, mids)
                reverse = gradient.coverage_levels(expanded, 5, 2, 1, pure, mids)
                self.assertEqual([w for w, _ in forward], [i/8 for i in range(9)])
                self.assertEqual(reverse, [(1-w, s) for w, s in reversed(forward)])
                self.assertIs(gradient.ensure_coverage_slots(expanded, 5)[0], expanded)
                self.assertEqual(gradient.read_chains(cfg), {5: initial})
                self.assertEqual(gradient.native_print_bands(saved), (initial["positions"][1:-1], initial["segments"]))
                if compact:
                    self.assertIs(gradient.ensure_chain_banks(expanded, 5, 10), expanded)
                    self.assertEqual(mids[1, 2], 5)
                for base, slot in pure.items():
                    self.assertEqual(expanded["filament_colour"][slot-1], cfg["filament_colour"][base-1])
                    self.assertEqual(expanded["filament_mixed_components"][slot-1], f"{base},{base}")
                    self.assertEqual(expanded["filament_mixed_sublayer_ratios"][slot-1], gradient.COVERAGE_RATIOS)
                for slot, replacement in [(pure[1], "0.5,0.5"), (mids[1, 2], "0.49,0.51"),
                                          (forward[1][1], "0.75,0.25")]:
                    edited = copy.deepcopy(expanded)
                    edited["filament_mixed_sublayer_ratios"][slot-1] = replacement
                    self.assertNotIn(5, gradient.read_chains(edited))

    def test_full_project_preserves_physical_layer_ownership_without_extra_slots(self):
        cfg, chain = project_config(False)
        size = len(cfg["filament_colour"])
        for capacity in (0, 1, 3):
            with self.subTest(capacity=capacity):
                occupied = expand(cfg, [(cfg, i, i) for i in range(size)] +
                                  [(cfg, 0, None)] * (64 - len(chain["segments"]) - capacity))
                for i in range(size, len(occupied["filament_colour"])):
                    mixing.set_recipe(occupied, i, [2, 4], [50, 50], "#665544")
                result, pure, mids = gradient.ensure_coverage_slots(occupied, 5)
                self.assertEqual(len(pure), capacity)
                self.assertEqual(mids, {})
                if not capacity:
                    self.assertIs(result, occupied)
                markers = gradient.coverage_markers({5: chain, 11: chain})
                reader = PaintReader(result)
                for base in (1, 2, 3):
                    self.assertNotIn(project.leaf_code(base), markers)
                    for owner in (5, 11):
                        code = gradient.coverage_leaf(base, owner)
                        self.assertEqual(markers[code], owner)
                        leaves = [v for n, v in project.tokens(code) if not n]
                        self.assertEqual(leaves, [base] * 11)
                    marked = gradient.coverage_leaf(base, 5)
                    plain = project.leaf_code(base)
                    self.assertEqual(reader.logical(marked, None, 4), project.leaf_code(5))
                    self.assertEqual(reader.logical(marked + plain + "1", None, 4), project.leaf_code(5) + plain + "1")

    def test_reorder_updates_embedded_owner_when_physical_slot_does_not_move(self):
        cfg, _ = project_config(True)
        size = len(cfg["filament_colour"])
        cfg = expand(cfg, [(cfg, i, i) for i in range(size)] + [(cfg, 1, None)])
        order = FilamentOrder(cfg)
        self.assertIn(6, gradient.read_chains(order.config))
        old = gradient.coverage_leaf(1, 5)
        new = gradient.coverage_leaf(1, 6)
        adjacent = project.leaf_code(1)
        self.assertEqual(order.paint((old + adjacent + "5").encode()).decode(), new + adjacent + "5")
        self.assertEqual(order.paint(adjacent.encode()).decode(), adjacent)


if __name__ == "__main__":
    unittest.main()
