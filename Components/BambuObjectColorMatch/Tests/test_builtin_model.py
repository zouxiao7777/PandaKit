"""Portable model reader and textured Studio project round trip."""
import os
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import numpy as np
from PIL import Image
import trimesh

ENGINE = Path(os.environ.get("PANDAKIT_ENGINE_DIR", Path(__file__).resolve().parents[1] / "Engine"))
sys.path.insert(0, str(ENGINE))
import builtin_model


class PortableReader(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.mesh = self.root / "mesh"

    def test_dense_vertex_obj_matches_general_reader(self):
        source = self.root / "colored.obj"
        source.write_text("o Tiger\nv 0 0 0 1 0 0\nv 1 0 0 0 1 0\nv 0 2 0 0 0 1\n"
                          "v 9 9 9 1 1 1\nvn 0 0 1\nvn 0 1 0\ns 1\nf 1//2 2//1 3//2\n")
        reference = self.root / "general"
        builtin_model.extract(source, reference)
        with patch.object(builtin_model, "DENSE_OBJ_BYTES", 0), patch.object(trimesh, "load_scene",
                                                                           side_effect=AssertionError):
            builtin_model.extract(source, self.mesh)
        for file in reference.iterdir():
            self.assertEqual(file.read_bytes(), (self.mesh / file.name).read_bytes(), file.name)

    def test_dense_reader_defers_obj_features_it_cannot_preserve(self):
        source = self.root / "model.obj"
        vertices = "v 0 0 0 1 0 0\nv 1 0 0 0 1 0\nv 0 1 0 0 0 1\n"
        for extra in ("vt 0 0\nf 1/1 2/1 3/1", "f -3 -2 -1", "f 1 2 3 1",
                      "f 1 2 3\no second\nf 3 2 1", "mtllib paint.mtl\nf 1 2 3"):
            source.write_text(vertices + extra + "\n")
            self.assertIsNone(builtin_model.vertex_color_obj(source), extra)

    def test_texture_round_trip(self):
        import match
        import project

        image = Image.new("RGB", (1, 2))
        image.putdata([(255, 0, 0), (0, 0, 255)])
        image.save(self.root / "stripe.png")
        (self.root / "stripe.mtl").write_text("newmtl ink\nmap_Kd stripe.png\n")
        source = self.root / "tile.obj"
        source.write_text("mtllib stripe.mtl\no Tile\nv 0 0 0\nv 1 0 0\nv 0 1 0\n"
                          "vt 0 0\nvt 1 0\nvt 0 1\nusemtl ink\nf 1/1 2/2 3/3\n")
        subprocess.run([sys.executable, str(ENGINE / "builtin_model.py"), source.name, "mesh"],
                       cwd=self.root, check=True)
        meta = json.loads((self.mesh / "mesh.json").read_bytes())
        v = np.fromfile(self.mesh / "vertices.bin", "<f4").reshape(-1, 3)
        f = np.fromfile(self.mesh / "faces.bin", "<u4").reshape(-1, 3)
        rgb = np.fromfile(self.mesh / "rgb.bin", "u1").reshape(-1, 3)
        top = v[f, 2].mean(axis=1) >= .5
        self.assertTrue(top.any() and (~top).any())
        expected = np.where(top[:, None], [255, 0, 0], [0, 0, 255])
        np.testing.assert_array_equal(rgb, expected)
        self.assertEqual(meta["modelObjects"], [dict(id="mesh-0", name="Tile", start=0, count=len(f))])
        self.assertEqual(meta["height"], 100)
        groups, slots, restored = [self.root / n for n in ("groups", "palette", "restored")]
        for directory in (groups, slots, restored):
            directory.mkdir()
        match.group(self.mesh, groups, 2, 0, 0)
        config = self.root / "source.config"
        match.write_json(config, dict(filament_colour=["#0000FF", "#FF0000"], printable_area=["0x0", "100x100"]))
        match.palette(config, slots)
        rows = match.read_json(groups / "groups.json")
        request = self.root / "request.json"
        match.write_json(request, dict(mapping=[2 if row["hex"].upper() == "#FF0000" else 1 for row in rows],
                                       height=100, limit=2))
        archive = self.root / "tile.3mf"
        match.export(self.mesh, groups, slots, request, archive)
        project.inspect(archive, restored)
        catalog = match.read_json(restored / "catalog.json")
        project.extract(archive, catalog["objects"][0]["id"], restored, regions=False)
        np.testing.assert_array_equal(np.fromfile(restored / "slots.bin", "u1"), np.where(top, 2, 1))

    def test_gltf_texture_and_linear_material_factor(self):
        image = Image.new("RGB", (1, 2))
        image.putdata([(128, 0, 0), (0, 0, 255)])
        mat = trimesh.visual.material.PBRMaterial(baseColorTexture=image,
                                                  baseColorFactor=[1., 1., .5, 1.])
        visual = trimesh.visual.TextureVisuals(uv=[[0, 0], [1, 0], [0, 1]], material=mat)
        triangle = trimesh.Trimesh(vertices=[[0, 0, 0], [1, 0, 0], [0, 1, 0]],
                                   faces=[[0, 1, 2]], visual=visual, process=False)
        for ext in ("gltf", "glb"):
            source = self.root / ("painted." + ext)
            trimesh.Scene(triangle).export(source)
            builtin_model.extract(source, self.mesh)
            v = np.fromfile(self.mesh / "vertices.bin", "<f4").reshape(-1, 3)
            f = np.fromfile(self.mesh / "faces.bin", "<u4").reshape(-1, 3)
            rgb = np.fromfile(self.mesh / "rgb.bin", "u1").reshape(-1, 3)
            expected = np.where(v[f, 2].mean(axis=1)[:, None] >= .5, [128, 0, 0], [0, 0, 188])
            np.testing.assert_array_equal(rgb, expected)

    def test_gltf_instances(self):
        scene = trimesh.Scene()
        box = trimesh.creation.box()
        scene.add_geometry(box, node_name="left", geom_name="shared")
        matrix = np.diag([-1., 1., 1., 1.])
        matrix[:3, 3] = [10, 2, 3]
        scene.graph.update(frame_to="right", geometry="shared", matrix=matrix)
        for ext in ("glb", "gltf"):
            source = self.root / ("boxes." + ext)
            scene.export(source)
            builtin_model.extract(source, self.mesh)
            meta = json.loads((self.mesh / "mesh.json").read_bytes())
            self.assertEqual(meta["bounds"], [-.5, -3.5, -.5, 10.5, .5, 2.5])
            self.assertEqual(meta["height"], 3000)
            self.assertCountEqual([row["name"] for row in meta["modelObjects"]], ["left", "right"])
            self.assertEqual([(r["start"], r["count"]) for r in meta["modelObjects"]], [(0, 12), (12, 12)])
            v = np.fromfile(self.mesh / "vertices.bin", "<f4").reshape(-1, 3)
            f = np.fromfile(self.mesh / "faces.bin", "<u4").reshape(-1, 3)
            for part in np.split(v[f], 2):
                a, b, c = part.transpose(1, 0, 2)
                self.assertGreater(np.sum(a * np.cross(b, c)), 0)

    def test_gltf_sampler_is_per_material_and_axis(self):
        from trimesh.exchange import gltf
        image = Image.new("RGB", (2, 2))
        image.putdata([(255, 0, 0), (0, 255, 0), (0, 0, 255), (255, 255, 0)])
        scene = trimesh.Scene()
        for index in range(2):
            material = trimesh.visual.material.PBRMaterial(baseColorTexture=image, roughnessFactor=index)
            visual = trimesh.visual.TextureVisuals(uv=[[1.25, 1.25]] * 3, material=material)
            tri = trimesh.Trimesh(vertices=[[index, 0, 0], [index + 1, 0, 0], [index, 1, 0]],
                                  faces=[[0, 1, 2]], visual=visual, process=False)
            scene.add_geometry(tri, node_name=f"sample{index}")

        def set_samplers(header):
            # Both materials share an image; only the first clamps U and mirrors V.
            header["samplers"] = [dict(wrapS=33071, wrapT=33648)]
            for mat in header["materials"]:
                mat.pop("name", None)
                pbr = mat["pbrMetallicRoughness"]
                if pbr["roughnessFactor"] == 0:
                    color = pbr["baseColorTexture"]
                    tex = dict(header["textures"][color["index"]], sampler=0)
                    color["index"] = len(header["textures"])
                    header["textures"].append(tex)

        for filename, data in gltf.export_gltf(scene, tree_postprocessor=set_samplers).items():
            (self.root / filename).write_bytes(data)
        (self.root / "model.glb").write_bytes(gltf.export_glb(scene, tree_postprocessor=set_samplers))
        for ext in ("gltf", "glb"):
            builtin_model.extract(self.root / ("model." + ext), self.mesh)
            rgb = np.fromfile(self.mesh / "rgb.bin", "u1").reshape(-1, 3)
            for row in json.loads((self.mesh / "mesh.json").read_bytes())["modelObjects"]:
                part = rgb[row["start"]:row["start"] + row["count"]]
                expected = [0, 255, 0] if row["name"] == "sample0" else [0, 0, 255]
                self.assertTrue(np.all(part == expected), (ext, row["name"], part[0]))

    def test_stl_and_ply_native_axes(self):
        for ext in ("stl", "ply"):
            source = self.root / ("box." + ext)
            trimesh.creation.box(extents=[2, 3, 4]).export(source)
            builtin_model.extract(source, self.mesh)
            meta = json.loads((self.mesh / "mesh.json").read_bytes())
            self.assertEqual(meta["bounds"], [-1, -1.5, -2, 1, 1.5, 2])
            self.assertEqual(meta["height"], 4)
            self.assertEqual(meta["unitless"], ext == "ply")
            self.assertEqual((self.mesh / "rgb.bin").read_bytes(), b"\xff" * 36)


if __name__ == "__main__":
    unittest.main()
