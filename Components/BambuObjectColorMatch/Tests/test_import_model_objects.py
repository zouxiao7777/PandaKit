"""Exercise object spans through the import readers with real source files."""
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from zipfile import ZipFile

import numpy as np

ENGINE = Path(__file__).resolve().parents[1] / "Engine"
BLENDER = os.environ.get("PANDAKIT_BLENDER") or shutil.which("blender") or "/Applications/Blender.app/Contents/MacOS/Blender"
sys.dont_write_bytecode = True
sys.path.insert(0, str(ENGINE))
from container_model import extract


class ImportObjects(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.out = self.root / "out"
        self.out.mkdir()

    def blender_import(self, src):
        result = subprocess.run([BLENDER, "--background", "--factory-startup", "--disable-autoexec",
                                 "--python-exit-code", "1", "--python", str(ENGINE / "read_model.py"),
                                 "--", str(src), str(self.out)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def read_objects(self):
        meta = json.loads((self.out / "mesh.json").read_bytes())
        verts = np.fromfile(self.out / "vertices.bin", "<f4").reshape(-1, 3)
        faces = np.fromfile(self.out / "faces.bin", "<u4").reshape(-1, 3)
        self.assertEqual(len(faces), meta["faces"])
        self.assertEqual(len(faces) * 3, (self.out / "rgb.bin").stat().st_size)
        rows = meta["modelObjects"]
        self.assertEqual(len({r["id"] for r in rows}), len(rows))
        start = 0
        objects = []
        for row in rows:
            self.assertIsInstance(row["id"], str)
            self.assertEqual(row["start"], start)
            self.assertGreater(row["count"], 0)
            end = start + row["count"]
            objects.append((row["name"], row["count"], verts[faces[start:end], 0].min()))
            start = end
        self.assertEqual(start, len(faces))
        return objects

    def test_amf_multiple_volumes_and_duplicate_names(self):
        def object_xml(id, x, volume_count):
            vertices = "".join(f"<vertex><coordinates><x>{x+dx}</x><y>{y}</y><z>{z}</z></coordinates></vertex>"
                               for dx, y, z in [(0, 0, 0), (1, 0, 0), (0, 0, 1), (0, 1, 1)])
            volumes = "".join(f"<volume><triangle><v1>0</v1><v2>1</v2><v3>{i+2}</v3></triangle></volume>"
                              for i in range(volume_count))
            return (f'<object id="{id}"><metadata type="name">外壳</metadata><mesh>'
                    f'<vertices>{vertices}</vertices>{volumes}</mesh></object>')
        src = self.root / "two.amf"
        src.write_text("<amf>" + object_xml(42, 10, 2) + object_xml(5, 20, 1) + "</amf>")
        extract(src, self.out)
        self.assertEqual(self.read_objects(), [("外壳", 2, 10), ("外壳", 1, 20)])

    def test_3mf_component_instances_are_distinct_and_transformed(self):
        src = self.root / "instances.3mf"
        with ZipFile(src, "w") as archive:
            archive.writestr("_rels/.rels", '<Relationships><Relationship Type="test/3dmodel" Target="/3D/main.model"/></Relationships>')
            archive.writestr("3D/main.model", """<model unit="millimeter" xmlns="urn:test"><resources>
                <object id="3" name="轮"><mesh><vertices>
                <vertex x="0" y="0" z="0"/><vertex x="1" y="0" z="0"/><vertex x="0" y="0" z="1"/>
                </vertices><triangles><triangle v1="0" v2="1" v3="2"/></triangles></mesh></object>
                <object id="4"><components><component objectid="3"/>
                <component objectid="3" transform="1 0 0 0 1 0 0 0 1 15 0 0"/></components></object>
                </resources><build><item objectid="4" transform="1 0 0 0 1 0 0 0 1 7 0 0"/>
                <item objectid="3"/></build></model>""")
        extract(src, self.out)
        self.assertEqual(self.read_objects(), [("轮", 1, 7), ("轮", 1, 22), ("轮", 1, 0)])
        original = (self.out / "mesh.json").read_bytes()
        extract(src, self.out)
        self.assertEqual((self.out / "mesh.json").read_bytes(), original)

    @unittest.skipUnless(os.access(BLENDER, os.X_OK), "requires Blender")
    def test_obj_named_objects_groups_and_ngons(self):
        src = self.root / "two.obj"
        src.write_text("""o Body
v 0 0 0
v 1 0 0
v 1 1 1
v 0 1 1
v 3 0 0
v 4 0 0
v 3 1 1
g front
f 1 2 3 4
g back
f 5 6 7
o Wheel
v 10 0 0
v 11 0 0
v 10 1 1
f 8 9 10
""")
        self.blender_import(src)
        self.assertCountEqual(self.read_objects(), [("Body", 3, 0), ("Wheel", 1, 10)])
        original = (self.out / "mesh.json").read_bytes()
        self.blender_import(src)
        self.assertEqual((self.out / "mesh.json").read_bytes(), original)

    @unittest.skipUnless(os.access(BLENDER, os.X_OK), "requires Blender")
    def test_stl_ascii_solids_and_binary_header(self):
        src = self.root / "parts.stl"
        def solid(name, x):
            return (f"solid {name}\nfacet normal 0 1 0\nouter loop\nvertex {x} 0 0\n"
                    f"vertex {x+1} 0 0\nvertex {x} 0 1\nendloop\nendfacet\nendsolid {name}\n")
        src.write_text(solid("Top", 10) + solid("Top", 20))
        self.blender_import(src)
        self.assertCountEqual(self.read_objects(), [("Top", 1, 10), ("Top", 1, 20)])
        src.write_bytes(b"solid header".ljust(80, b"\x00") + struct.pack(
            "<I12fH", 1, 0,1,0, 0,0,0, 1,0,0, 0,0,1, 0))
        self.blender_import(src)
        self.assertEqual(self.read_objects(), [("parts", 1, 0)])

    @unittest.skipUnless(os.access(BLENDER, os.X_OK), "requires Blender")
    def test_glb_shared_mesh_named_nodes_and_baked_vertex_colors(self):
        # Both nodes share one mesh and material. Color baking subdivides the source triangle.
        binary = struct.pack("<18f", 0,0,0, 1,0,0, 0,1,0, 1,0,0, 0,1,0, 0,0,1)
        data = {
            "asset": {"version": "2.0"},
            "buffers": [{"byteLength": len(binary)}],
            "bufferViews": [{"buffer": 0, "byteOffset": i*36, "byteLength": 36} for i in range(2)],
            "accessors": [
                {"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3", "min": [0,0,0], "max": [1,1,0]},
                {"bufferView": 1, "componentType": 5126, "count": 3, "type": "VEC3"},
            ],
            "meshes": [{"name": "Shared", "primitives": [{"attributes": {"POSITION": 0, "COLOR_0": 1}}]}],
            "nodes": [{"name": "左", "mesh": 0}, {"name": "右", "mesh": 0, "translation": [10,0,0]}],
            "scenes": [{"nodes": [0,1]}], "scene": 0,
        }
        header = json.dumps(data).encode()
        header += b" " * (-len(header) % 4)
        payload = struct.pack("<I4s", len(header), b"JSON") + header
        payload += struct.pack("<I4s", len(binary), b"BIN\x00") + binary
        src = self.root / "two.glb"
        src.write_bytes(struct.pack("<4sII", b"glTF", 2, 12 + len(payload)) + payload)
        self.blender_import(src)
        objects = self.read_objects()
        self.assertCountEqual([(name, x) for name, _, x in objects], [("左", 0), ("右", 10)])
        self.assertGreater(objects[0][1], 1)
        self.assertEqual(objects[0][1], objects[1][1])


if __name__ == "__main__":
    unittest.main()
