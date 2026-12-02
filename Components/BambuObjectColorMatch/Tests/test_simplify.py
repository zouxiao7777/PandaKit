"""Run with Blender's Python after building the app."""
from pathlib import Path
import base64
import json
import os
import sys
import tempfile
import unittest

import numpy as np

engine = Path(os.environ.get("PANDAKIT_ENGINE_DIR",
                             Path(__file__).resolve().parents[3] / "build/PandaKit.app/Contents/Resources/Engine"))
sys.dont_write_bytecode = True
sys.path.insert(0, str(engine))
from match import group, retain_selections
from surface import smooth_labels


class Simplification(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.mesh = Path(self.tmp.name)
        n = 12
        points = [(x,y,1.) for y in range(n+1) for x in range(n+1)]
        faces = []
        for y in range(n):
            for x in range(n):
                a = x + y*(n+1)
                faces.extend(((a,a+1,a+n+1),(a+1,a+n+2,a+n+1)))
        np.array(points,"<f4").tofile(self.mesh/"vertices.bin")
        self.faces = np.array(faces,"<u4")
        self.faces.tofile(self.mesh/"faces.bin")
        self.rgb = np.full((len(faces),3), (230,180,110), dtype="u1")
        self.rgb[140] = (255,70,90)
        self.rgb.tofile(self.mesh/"rgb.bin")

    def reduce(self, count, smooth=0, gap=0):
        out = Path(tempfile.mkdtemp(dir=self.mesh))
        group(self.mesh, out, count, smooth, gap)
        rows = json.loads((out/"groups.json").read_bytes())
        labels = np.fromfile(out/"labels.bin","u1")
        self.assertEqual(len(labels), len(self.faces))
        self.assertAlmostEqual(sum(r["ratio"] for r in rows), 1.)
        return len(rows), labels

    def test_regroup_retains_edited_color_and_sampled_triangle(self):
        original = self.mesh / "original"
        revised = self.mesh / "revised"
        original.mkdir()
        revised.mkdir()
        group(self.mesh, original, 1, 0)
        group(self.mesh, revised, 2, 0)
        face = np.asarray([140], dtype="<u4")
        edits = [{"parent": 0, "faces": base64.b64encode(face.tobytes()).decode(), "sampleFace": 140},
                 {"colorRow": 0, "hex": "#FFC122"}]
        retain_selections(self.mesh, original, revised, edits)
        rows = json.loads((revised / "groups.json").read_bytes())
        labels = np.fromfile(revised / "labels.bin", "u1")
        self.assertEqual(rows[labels[140]]["hex"], "#FF465A")
        self.assertEqual(rows[labels[140]]["faces"], 1)
        self.assertEqual(rows[labels[0]]["hex"], "#FFC122")
        self.assertEqual(rows[labels[140]]["parent"], labels[0])
        self.assertAlmostEqual(sum(row["ratio"] for row in rows), 1.)

    def test_fragment_threshold_is_surface_percent(self):
        self.assertEqual(self.reduce(2,gap=.1)[0],2)
        self.assertEqual(self.reduce(2,gap=1)[0],1)

    def test_count_including_auto_and_endpoints(self):
        gradient = np.arange(len(self.faces),dtype="u2") % 64 * 4
        self.rgb[:] = np.column_stack([gradient, 255-gradient, (gradient*3)%255])
        self.rgb.tofile(self.mesh/"rgb.bin")
        for n in (1,4,8,16,32):
            self.assertEqual(self.reduce(n)[0],n)
        self.assertIn(self.reduce(0)[0], range(1,33))

    def test_boundary_smoothing_keeps_clear_source_and_moves_ambiguous_face(self):
        ids = np.array([0,1,1,1], "u1")
        neighbors = np.array([[1,2,3],[0,-1,-1],[0,-1,-1],[0,-1,-1]])
        lengths = np.ones_like(neighbors, dtype="f4")
        centers = np.array([[0,0,0],[25,0,0]])
        rgb = np.array([[12,0,0],[25,0,0],[25,0,0],[25,0,0]])
        convert = lambda a: a.astype("f4") / 255
        self.assertEqual(smooth_labels(ids.copy(),rgb,centers,neighbors,lengths,0,convert)[0],0)
        self.assertEqual(smooth_labels(ids.copy(),rgb,centers,neighbors,lengths,10,convert).tolist(),[1,1,1,1])


if __name__ == "__main__":
    unittest.main()
