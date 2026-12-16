"""Object ranges, shared meshes and independent color layers in a full Studio project."""
import base64
import json
from pathlib import Path
import sys
import tempfile
import unittest
from xml.dom.minidom import parseString
from xml.etree import ElementTree as ET
from zipfile import ZipFile

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Engine"))
import object_workspace
import project

CORE = "http://schemas.microsoft.com/3dmanufacturing/core/2015/02"
PROD = "http://schemas.microsoft.com/3dmanufacturing/production/2015/06"
RESOURCE = "3D/Objects/object_1.model"
MESH = ('<mesh><vertices><vertex x="0" y="0" z="0"/><vertex x="1" y="0" z="0"/>'
        '<vertex x="0" y="1" z="0"/><vertex x="0" y="0" z="1"/></vertices><triangles>'
        '<triangle v1="0" v2="1" v3="2"/><triangle v1="0" v2="1" v3="3"/>'
        '<triangle v1="0" v2="2" v3="3" paint_color="4"/></triangles></mesh>')


def model(objects, items):
    return (f'<model xmlns="{CORE}" xmlns:p="{PROD}"><resources>{objects}</resources>'
            f'<build>{items}</build></model>')


def faces64(*faces):
    return base64.b64encode(np.array(faces, "<u4").tobytes()).decode()


class StudioObjects(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.src = self.root / "work.3mf"

    def fixture(self, multipart=False, inline=False, duplicate_ids=False):
        ids = ["1", "6", "7"] if inline else ["2", "6", "7"]
        shared = '<object id="1">' + MESH + '</object>'
        objs, items, cfg = [], [], []
        for index, ident in enumerate(ids):
            name = ("Cup", "Base", "Spare")[index]
            move = project.IDENTITY[:-5] + f"{index * 3} 0 0"
            refs = '<component objectid="1"/>' if inline else f'<component p:path="/{RESOURCE}" objectid="1"/>'
            parts = '<part id="1"><metadata key="name" value="Body"/></part>'
            if index == 0 and multipart:
                refs += f'<component p:path="/{RESOURCE}" objectid="4" transform="1 0 0 0 1 0 0 0 1 0 0 5"/>'
                parts += '<part id="4"><metadata key="name" value="Lid"/></part>'
            objs.append(shared if inline and index == 0 else f'<object id="{ident}"><components>{refs}</components></object>')
            items.append(f'<item objectid="{ident}" transform="{move}"/>')
            cfg.append(f'<object id="{ident}"><metadata key="name" value="{name}"/>{parts}</object>')
        items.append(f'<item objectid="{ids[0]}" transform="1 0 0 0 1 0 0 0 1 9 8 7"/>')
        with ZipFile(self.src, "w") as archive:
            archive.writestr(project.MAIN, model("".join(objs), "".join(items)))
            if not inline:
                archive.writestr(RESOURCE, model(shared + ('<object id="4">'+MESH+'</object>' if multipart else ''), ''))
            archive.writestr(project.SETTINGS, "<config>" + "".join(cfg) + "</config>")
            archive.writestr("Metadata/project_settings.config", json.dumps(dict(filament_colour=["#FF0000","#00FF00","#0000FF"])))
            archive.writestr("[Content_Types].xml", '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>')
            archive.writestr("Metadata/unrelated.bin", b"unchanged")
            if duplicate_ids:
                for ident in ids[:2]:
                    prefix = f'Metadata/PandaKit/objects/{ident}/'
                    record = dict(version=2, assignmentTracking=1, modelObjects=[
                        dict(id="shared", name=f"Shell {ident}", start=0, count=2),
                        dict(id="rim", name=f"Rim {ident}", start=2, count=1)],
                        groups=[dict(hex="#116633")], limit=1, mapping=[1])
                    archive.writestr(prefix + "color_match.json", json.dumps(record))
                    archive.writestr(prefix + "source_labels.bin", bytes(3))
                    archive.writestr(prefix + "source_rgb.bin", bytes.fromhex("116633") * 3)

    def open(self, src, selection):
        dirs = tuple(Path(tempfile.mkdtemp(dir=self.root)) for _ in range(3))
        object_workspace.prepare(src, selection, *dirs)
        return dirs

    def save(self, src, dirs, dest, mapping, edits):
        request = self.root / "edits.json"
        project.dump(request, dict(mapping=mapping, regions=edits, limit=2))
        object_workspace.save(src, *dirs, request, dest)

    def test_copy_uses_loaded_archive_after_an_external_edit_or_move(self):
        self.fixture()
        dirs = self.open(self.src, "2")
        request = self.root / "edits.json"
        project.dump(request, dict(mapping=[1, 2, 3], regions=[
            dict(parent=0, faces=faces64(0)), dict(renameRegion=2, name="蹄")], limit=2))
        staged = self.root / ".pandakit-staged.3mf"
        object_workspace.save(self.src, *dirs, request, staged)
        with ZipFile(self.src, "a") as archive:
            archive.writestr("Metadata/external.bin", b"later edit")
        external = self.src.read_bytes()
        with self.assertRaises(project.ProjectChangedError):
            project.apply(self.src, dirs[0], None, staged=staged)
        with self.assertRaises(project.ProjectChangedError):
            object_workspace.save(self.src, *dirs, request, self.src)
        with self.assertRaises(ValueError):
            object_workspace.save(self.src, *dirs, request, self.src, copy=True)
        self.assertEqual(self.src.read_bytes(), external)
        for moved in (False, True):
            with self.subTest(moved=moved):
                if moved:
                    self.src.rename(self.root / "moved.3mf")
                copy = self.root / f"copy-{moved}.3mf"
                object_workspace.save(self.src, *dirs, request, copy, copy=True)
                with ZipFile(copy) as archive:
                    self.assertIsNone(archive.testzip())
                    self.assertNotIn("Metadata/external.bin", archive.namelist())
                    self.assertEqual(archive.read("Metadata/unrelated.bin"), b"unchanged")
                mesh, grouping, _ = self.open(copy, "2")
                self.assertEqual(project.load(grouping / "groups.json")[2]["regionName"], "蹄")
                self.assertEqual(project.load(grouping / "restore.json")["mapping"], [1, 2, 3])
                self.assertEqual((mesh / "slots.bin").read_bytes()[0], 3)
        self.assertFalse(self.src.exists())
        self.assertEqual((self.root / "moved.3mf").read_bytes(), external)

    def test_shared_mesh_edits_roundtrip_as_a_set_and_subset(self):
        self.fixture()
        rels = "3D/_rels/3dmodel.model.rels"
        namespace = "http://schemas.openxmlformats.org/package/2006/relationships"
        with ZipFile(self.src, "a") as archive:
            archive.writestr(rels, f'<Relationships xmlns="{namespace}">'
                             f'<Relationship Id="r1" Target="/{RESOURCE}" '
                             'Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/>'
                             '</Relationships>')
        dirs = self.open(self.src, '["6","2","6"]')
        mesh, grouping, _ = dirs
        self.assertEqual(project.load(mesh / "mesh.json")["modelObjects"], [
            dict(id="2", name="Cup", start=0, count=3), dict(id="6", name="Base", start=3, count=3)])
        vertices = np.fromfile(mesh / "vertices.bin", "<f4").reshape(-1,3)
        np.testing.assert_array_equal(vertices[4] - vertices[0], [3,0,0])
        rows = project.load(grouping / "groups.json")
        self.assertEqual([bool(r.get("explicitGlobal")) for r in rows], [False, True])
        dest = self.root / "copy.3mf"
        before = self.src.read_bytes()
        self.save(self.src, dirs, dest, [1,1,2,3,1], [
            dict(modelObject="2", parent=0), dict(modelObject="6", parent=0),
            dict(parent=2, faces=faces64(0)), dict(lock=4, locked=True)])
        self.assertEqual(self.src.read_bytes(), before)
        with ZipFile(self.src) as source, ZipFile(dest) as saved:
            self.assertEqual(source.read(RESOURCE), saved.read(RESOURCE))
            settings = ET.fromstring(saved.read(project.SETTINGS))
            for ident, slot in [("2","2"), ("6","3")]:
                node = settings.find(f"object[@id='{ident}']")
                self.assertEqual(project.metadata(node)["extruder"], slot)
                self.assertEqual(project.metadata(node.find("part"))["extruder"], slot)
            spare = b'<object id="7"><metadata key="name" value="Spare"/><part id="1"><metadata key="name" value="Body"/></part></object>'
            self.assertIn(spare, saved.read(project.SETTINGS))
            self.assertEqual(source.read("Metadata/unrelated.bin"), saved.read("Metadata/unrelated.bin"))
            a, b = (ET.fromstring(z.read(project.MAIN)) for z in (source, saved))
            self.assertEqual([i.attrib for i in a.findall(".//{*}item")], [i.attrib for i in b.findall(".//{*}item")])
            paths = [project.member(c) for c in b.findall(".//{*}component")]
            self.assertNotEqual(paths[0], RESOURCE)
            self.assertEqual(paths[1:], [RESOURCE, RESOURCE])
            # Studio skips prefixed OPC tags even when the namespace URI is correct.
            with parseString(saved.read(rels)) as document:
                root = document.documentElement
                self.assertEqual((root.tagName, root.namespaceURI), ("Relationships", namespace))
                targets = [node.getAttribute("Target") for node in root.getElementsByTagName("Relationship")]
                self.assertCountEqual(targets, ["/" + RESOURCE, "/" + paths[0]])
            edited = ET.fromstring(saved.read(paths[0]))
            self.assertEqual([t.get("paint_color") for t in edited.findall(".//{*}triangle")],
                             ["4",None,"4"])
            base_record = saved.read("Metadata/PandaKit/objects/6/color_match.json")
        whole, g, _ = self.open(dest, ["2","6"])
        self.assertEqual(list((whole / "slots.bin").read_bytes()), [1,2,1,3,3,1])
        self.assertEqual(list((g / "labels.bin").read_bytes()), [4,2,1,3,3,1])
        rows = project.load(g / "groups.json")
        self.assertEqual([r.get("modelObject") for r in rows], [None,None,"2","6",None])
        self.assertTrue(rows[4]["locked"])
        self.assertEqual(rows[2]["underLocal"], "AQ==")
        subset = self.open(dest, "2")
        rows = project.load(subset[1] / "groups.json")
        self.assertEqual([r.get("modelObject") for r in rows], [None,None,"2",None])
        self.assertEqual((subset[1] / "base.bin").read_bytes(), np.array([0,0,1], "<u4").tobytes())
        original_copy = dest.read_bytes()
        self.save(dest, subset, dest, [1,1,3], [dict(lock=3, locked=False), dict(remove=3,target=0)])
        self.assertEqual(Path(project.load(subset[0] / "saved.json")["backup"]).read_bytes(), original_copy)
        with self.assertRaisesRegex(ValueError, "Project changed"):
            self.save(dest, subset, dest, [1,1,3], [])
        with ZipFile(dest) as saved:
            self.assertEqual(saved.read("Metadata/PandaKit/objects/6/color_match.json"), base_record)
        whole, _, _ = self.open(dest, ["2","6","7"])
        self.assertEqual(list((whole / "slots.bin").read_bytes()), [3,3,1,3,3,1,1,1,1])

    def test_chooser_thumbnails_follow_object_geometry_and_component_transforms(self):
        self.fixture(multipart=True)
        project.inspect(self.src, self.root)
        rows = project.load(self.root / "catalog.json")["objects"]
        self.assertEqual([(r["id"], r["name"]) for r in rows],
                         [("2", "Cup"), ("6", "Base"), ("7", "Spare")])
        for row in rows:
            prefix, data = row["thumbnail"].split(",")
            self.assertEqual(prefix, "data:image/png;base64")
            self.assertTrue(base64.b64decode(data).startswith(b"\x89PNG\r\n\x1a\n"))
        # Cup has a raised second part. Base and Spare use the same mesh at different bed positions.
        self.assertNotEqual(rows[0]["thumbnail"], rows[1]["thumbnail"])
        self.assertEqual(rows[1]["thumbnail"], rows[2]["thumbnail"])
        self.fixture(inline=True)
        project.inspect(self.src, self.root)
        inline_rows = project.load(self.root / "catalog.json")["objects"]
        self.assertEqual(inline_rows[0]["thumbnail"], rows[1]["thumbnail"])

    def test_named_parts_and_inline_mesh_consumers(self):
        self.fixture(multipart=True)
        mesh, _, _ = self.open(self.src, "2")
        ranges = project.load(mesh / "mesh.json")["modelObjects"]
        self.assertEqual([(r["name"], r["start"], r["count"]) for r in ranges], [("Body",0,3),("Lid",3,3)])
        self.assertNotEqual(ranges[0]["id"], ranges[1]["id"])
        dirs = self.open(self.src, "2")
        cap = self.root / "cap.3mf"
        self.save(self.src, dirs, cap, [1,1,3], [dict(modelObject=ranges[1]["id"],parent=0)])
        with ZipFile(cap) as archive:
            node = ET.fromstring(archive.read(project.SETTINGS)).find("object[@id='2']")
            self.assertIsNone(project.metadata(node).get("extruder"))
            self.assertIsNone(project.metadata(node.find("part[@id='1']")).get("extruder"))
            self.assertEqual(project.metadata(node.find("part[@id='4']"))["extruder"], "3")
        reopened = self.open(cap, "2")
        self.assertEqual(list((reopened[0] / "slots.bin").read_bytes()), [1,1,1,3,3,1])
        self.save(cap, reopened, cap, [1,1], [dict(remove=2,target=0)])
        reverted = self.open(cap, "2")
        with ZipFile(cap) as archive:
            node = ET.fromstring(archive.read(project.SETTINGS)).find("object[@id='2']")
            self.assertNotIn("extruder", project.metadata(node.find("part[@id='4']")))
        self.assertEqual(list((reverted[0] / "slots.bin").read_bytes()), [1] * 6)
        self.fixture(inline=True)
        dirs = self.open(self.src, ["1","6"])
        dest = self.root / "inline.3mf"
        self.save(self.src, dirs, dest, [1,1,2,3], [dict(modelObject="1",parent=0), dict(modelObject="6",parent=0),
                                                     dict(modelMaterial=2), dict(modelMaterial=3)])
        whole, _, _ = self.open(dest, ["1","6","7"])
        self.assertEqual(list((whole / "slots.bin").read_bytes()), [2,2,2,3,3,3,1,1,1])

    def test_mixed_material_is_the_native_part_slot_with_its_recipe(self):
        self.fixture()
        dirs = self.open(self.src, ["2", "7"])
        foreign = dict(filament_colour=["#FF0000", "#00FF00", "#888800"],
                       filament_is_mixed=["0", "0", "1"], filament_mixed_components=["", "", "1,2"],
                       filament_mixed_sublayer_ratios=["", "", "0.5,0.5"])
        project.dump(dirs[2] / "project.config", foreign)
        dest = self.root / "mixed.3mf"
        self.save(self.src, dirs, dest, [1,1,3], [dict(modelObject="7", parent=0)])
        with ZipFile(dest) as archive:
            objs, palette = project.catalog(archive)
            recipe = json.loads(archive.read("Metadata/project_settings.config"))
            self.assertEqual(objs[0]["instances"], 2)
            self.assertEqual([o["parts"][0]["slot"] for o in objs], [1,1,4])
            self.assertTrue(palette[3]["mixed"])
            self.assertEqual(recipe["filament_mixed_components"][3], "1,2")
        reopened = self.open(dest, "7")
        self.assertEqual(list((reopened[0] / "slots.bin").read_bytes()), [4,4,1])

    def test_embedded_ranges_with_colliding_ids_keep_ownership_after_save(self):
        self.fixture(duplicate_ids=True)
        dirs = self.open(self.src, ["2","6"])
        ranges = project.load(dirs[0] / "mesh.json")["modelObjects"]
        self.assertEqual(len({r["id"] for r in ranges}), 4)
        self.assertEqual([r["name"] for r in ranges], ["Shell 2","Rim 2","Shell 6","Rim 6"])
        dest = self.root / "embedded.3mf"
        self.save(self.src, dirs, dest, [1,3], [dict(modelObject=ranges[2]["id"], parent=0)])
        mesh, grouping, _ = self.open(dest, "6")
        self.assertEqual([r["id"] for r in project.load(mesh / "mesh.json")["modelObjects"]], [r["id"] for r in ranges[2:]])
        self.assertEqual(project.load(grouping / "groups.json")[1]["modelObject"], ranges[2]["id"])
        self.assertEqual((mesh / "rgb.bin").read_bytes(), bytes.fromhex("116633") * 3)
        self.assertEqual(list((mesh / "slots.bin").read_bytes()), [3,3,1])

        repainted = self.root / "studio-repaint.3mf"
        with ZipFile(dest) as source, ZipFile(repainted, "w") as target:
            obj = next(o for o in project.catalog(source)[0] if o["id"] == "6")
            resource = obj["parts"][0]["path"]
            for entry in source.infolist():
                data = source.read(entry)
                if entry.filename == resource:
                    data = data.replace(b'paint_color="0C"', b'paint_color="8"', 1)
                target.writestr(entry, data)
        mesh, grouping, _ = self.open(repainted, "6")
        self.assertEqual([r["id"] for r in project.load(mesh / "mesh.json")["modelObjects"]],
                         [r["id"] for r in ranges[2:]])
        self.assertNotIn("modelObject", project.load(grouping / "groups.json")[0])
        self.assertEqual(list((mesh / "slots.bin").read_bytes()), [2,3,1])

    def test_staged_save_verifies_generation_and_rejects_intervening_disk_edit(self):
        self.fixture()
        dirs = self.open(self.src, '["2"]')
        mesh, grouping, _ = dirs
        staged = self.root / ".pandakit-generation.3mf"
        mapping = [2] * len(project.load(grouping / "groups.json"))
        self.save(self.src, dirs, staged, mapping, [])
        receipt = mesh / "reload.json"
        project.verify_reload(staged, receipt)
        before = self.src.read_bytes()
        project.apply(self.src, mesh, None, staged=staged)
        project.verify_reload(self.src, receipt)
        self.assertEqual(next(self.root.glob("*-调色前-*.3mf")).read_bytes(), before)
        self.assertFalse(staged.exists())

        dirs = self.open(self.src, '["2"]')
        mesh = dirs[0]
        self.save(self.src, dirs, staged, mapping, [])
        with ZipFile(self.src, "a") as archive:
            archive.writestr("Metadata/new-edit.txt", "later Studio edit")
        intervening = self.src.read_bytes()
        with self.assertRaises(ValueError):
            project.apply(self.src, mesh, None, staged=staged)
        self.assertEqual(self.src.read_bytes(), intervening)
        with self.assertRaises(ValueError):
            project.verify_reload(self.src, mesh / "reload.json")


if __name__ == "__main__":
    unittest.main()
