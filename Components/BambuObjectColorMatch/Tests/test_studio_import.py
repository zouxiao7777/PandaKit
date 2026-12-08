"""Round-trip filament IDs and source colors across the two Studio handoffs."""
import base64
import json
from pathlib import Path
import sys
import tempfile
import unittest
from xml.etree import ElementTree as ET
from zipfile import ZipFile

import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Engine"))
from object_workspace import prepare, project_filaments, save
from match import check_target, export, group, palette, restore, write_json


class StudioImport(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.mesh, self.groups, self.slots = [self.root / n for n in ("mesh", "groups", "slots")]
        for d in (self.mesh, self.groups, self.slots):
            d.mkdir()
        np.array([(0,0,0), (1,0,0), (0,1,0), (0,0,1)], "<f4").tofile(self.mesh / "vertices.bin")
        np.array([(0,1,2), (0,1,3), (0,2,3), (1,2,3)], "<u4").tofile(self.mesh / "faces.bin")
        np.array([(255,0,0), (5,0,255)] * 2, "u1").tofile(self.mesh / "rgb.bin")
        write_json(self.mesh / "mesh.json", dict(name='Tiger & "cub"', bounds=[0,0,0,1,1,1]))
        group(self.mesh, self.groups, 2, 0, 0)
        self.config = self.root / "source.config"
        self.cfg = dict(filament_colour=["#FF0000","#808080","#0000FF"], printable_area=["0x0","100x100"])
        write_json(self.config, self.cfg)
        palette(self.config, self.slots)
        self.request = self.root / "request.json"
        write_json(self.request, dict(mapping=[3,1], height=100, limit=2))

    def open_object(self, project, id, suffix):
        folders = [self.root / (name + suffix) for name in ("object", "grouping", "filaments")]
        for folder in folders:
            folder.mkdir()
        prepare(project, id, *folders)
        return folders

    def test_import_and_object_editor_share_local_colors_and_saved_mapping(self):
        archive = self.root / "imported.3mf"
        export(self.mesh, self.groups, self.slots, self.request, archive)
        mesh, grouping, palette_dir = self.open_object(archive, "2", "first")
        self.assertEqual((mesh / "rgb.bin").read_bytes(), (self.mesh / "rgb.bin").read_bytes())
        self.assertEqual(json.loads((grouping / "restore.json").read_text())["mapping"], [3, 1])
        parent = (grouping / "labels.bin").read_bytes()[0]
        region = dict(parent=parent, faces=base64.b64encode(np.array([0], "<u4").tobytes()).decode())
        write_json(self.request, dict(mapping=[3, 1, 2], regions=[
            region, dict(renameRegion=2, name="  兔耳缝隙  "), dict(lock=2, locked=True)], limit=2))
        before = archive.read_bytes()
        save(archive, mesh, grouping, palette_dir, self.request, archive)
        backup = Path(json.loads((mesh / "saved.json").read_bytes())["backup"])
        self.assertEqual(backup.read_bytes(), before)
        with self.assertRaisesRegex(ValueError, "Project changed"):
            save(archive, mesh, grouping, palette_dir, self.request, archive)
        second, g, _ = self.open_object(archive, "2", "again")
        self.assertTrue(json.loads((g / "groups.json").read_bytes())[2]["locked"])
        self.assertEqual(json.loads((g / "groups.json").read_bytes())[2]["regionName"], "兔耳缝隙")
        self.assertEqual((second / "slots.bin").read_bytes()[0], 2)
        (self.root / "reimport").mkdir()
        (self.root / "relabels").mkdir()
        restore(archive, self.root / "reimport", self.root / "relabels")
        self.assertEqual(json.loads((self.root / "relabels/groups.json").read_bytes())[2]["regionName"], "兔耳缝隙")
        self.assertEqual((g / "labels.bin").read_bytes(), (self.root / "relabels/labels.bin").read_bytes())

    def test_project_copy_preserves_other_objects_shared_mesh_and_subtriangle_paint(self):
        template, src, dest = [self.root / (n + ".3mf") for n in ("template", "multi", "copy")]
        export(self.mesh, self.groups, self.slots, self.request, template)
        with ZipFile(template) as source, ZipFile(src, "w") as target:
            for entry in source.infolist():
                name = entry.filename
                if name == "Metadata/color_match.json" or name.startswith("Metadata/source_"):
                    continue
                data = source.read(entry)
                if name == "3D/3dmodel.model":
                    start = data.index(b'<object id="2"')
                    obj = data[start:data.index(b"</object>", start) + len(b"</object>")]
                    data = data.replace(b"</resources>", obj.replace(b'id="2"', b'id="3"', 1) + b"</resources>")
                    data = data.replace(b"</build>", b'<item objectid="3"/></build>')
                if name == "Metadata/model_settings.config":
                    data = data.replace(b"</config>", b'<object id="3"><part id="1"/></object></config>')
                if name == "3D/Objects/object_1.model":
                    import re
                    data = re.sub(b'paint_color="[^"]+"', b'paint_color="841"', data, count=1)
                target.writestr(entry, data)
        mesh, g, p = self.open_object(src, "2", "multi")
        prior = (mesh / "slots.bin").read_bytes()
        self.assertEqual(len(prior), 5)
        self.assertTrue(json.loads((mesh / "mesh.json").read_bytes())["splitNeighbors"])
        mapping = json.loads((g / "restore.json").read_bytes())["mapping"]
        region = dict(parent=(g / "labels.bin").read_bytes()[0],
                      faces=base64.b64encode(np.array([0], "<u4").tobytes()).decode())
        write_json(self.request, dict(mapping=mapping+[3], regions=[region], limit=2))
        before = src.read_bytes()
        save(src, mesh, g, p, self.request, dest)
        self.assertEqual(before, src.read_bytes())
        with ZipFile(src) as a, ZipFile(dest) as b:
            self.assertEqual(a.read("3D/Objects/object_1.model"), b.read("3D/Objects/object_1.model"))
            self.assertEqual(a.read("Metadata/model_settings.config"), b.read("Metadata/model_settings.config"))
        updated, _, _ = self.open_object(dest, "2", "modified")
        untouched, _, _ = self.open_object(dest, "3", "original")
        self.assertEqual((updated / "slots.bin").read_bytes(), bytes([3]) + prior[1:])
        self.assertEqual((untouched / "slots.bin").read_bytes(), prior)

    def test_foreign_mix_resolves_base_ids_and_keeps_duplicate_project_slots(self):
        original = dict(filament_colour=["#002244", "#FFAA00", "#FFAA00"])
        self.assertEqual(project_filaments(original, original, [3]), ([3], None))
        foreign = dict(filament_colour=["#FFAA00", "#123456", "#555555"], filament_is_mixed=["0","0","1"],
                       filament_mixed_components=["","","1,2"], filament_mixed_sublayer_ratios=["","","0.5,0.5"])
        mapping, merged = project_filaments(original, foreign, [3])
        self.assertEqual(mapping, [5])
        self.assertEqual(merged["filament_colour"][:3], original["filament_colour"])
        self.assertEqual(merged["filament_mixed_components"][4], "2,4")

    def test_display_targets_survive_multicolor_local_save_merge_and_both_reopen_paths(self):
        labels = (self.groups / "labels.bin").read_bytes()
        rows = json.loads((self.groups / "groups.json").read_bytes())
        expected = b"".join(bytes.fromhex(rows[i]["hex"][1:]) for i in labels)
        region = dict(parent=labels[0], faces=base64.b64encode(np.array([0,1], "<u4").tobytes()).decode())
        self.assertNotEqual(labels[0], labels[1])
        write_json(self.request, dict(mapping=[1,2,3], height=100, regions=[region]))
        dest = self.root / "local.3mf"
        export(self.mesh, self.groups, self.slots, self.request, dest)
        mesh, grouping, slots = self.open_object(dest, "2", "local")
        self.assertEqual((grouping / "target.bin").read_bytes(), expected)
        self.assertEqual((mesh / "slots.bin").read_bytes()[:2], bytes([3,3]))

        merged = self.root / "merged.3mf"
        write_json(self.request, dict(mapping=[2], height=100, regions=[dict(merge=[0,1,2], target=1)]))
        save(dest, mesh, grouping, slots, self.request, merged)
        mesh, grouping, _ = self.open_object(merged, "2", "merged")
        self.assertEqual((grouping / "target.bin").read_bytes(), expected)
        self.assertEqual((mesh / "slots.bin").read_bytes(), bytes([2]*4))

        reopened = [self.root / "import-mesh", self.root / "import-groups"]
        for directory in reopened:
            directory.mkdir()
        restore(merged, *reopened)
        self.assertEqual((reopened[1] / "target.bin").read_bytes(), expected)

    def test_model_only_handoff(self):
        dest = self.root / "Tiger.3MF"
        export(self.mesh, self.groups, self.slots, self.request, dest, model_only=True)
        with ZipFile(dest) as archive:
            self.assertFalse(any(n.startswith("Metadata/") for n in archive.namelist()))
            root = ET.fromstring(archive.read("3D/3dmodel.model"))
            self.assertEqual(root.find("{*}build/{*}item").get("objectid"), "1")
            self.assertEqual(root.find(".//{*}object").get("name"), 'Tiger & "cub"')
            labels = (self.groups / "labels.bin").read_bytes()
            self.assertEqual([t.get("paint_color") for t in root.findall(".//{*}triangle")],
                             [["0C", "4"][i] for i in labels])
            self.assertEqual(max(float(v.get("z")) for v in root.findall(".//{*}vertex")), 100)

    def test_model_definitions_assignments_and_local_underlay_round_trip(self):
        objects = [dict(id="a", name="Bolt", start=0, count=3), dict(id="b", name="Bolt", start=3, count=1)]
        info = json.loads((self.mesh / "mesh.json").read_bytes())
        write_json(self.mesh / "mesh.json", dict(info, modelObjects=objects))
        labels = (self.groups / "labels.bin").read_bytes()
        first, second = labels[:2]
        def selection(parent, face):
            return dict(parent=parent, faces=base64.b64encode(np.array([face], "<u4").tobytes()).decode())
        edits = [dict(globalMaterial=second), selection(first, 2), dict(lock=2, locked=True),
                 dict(modelObject="a", parent=first), dict(modelObject="b", parent=second)]
        write_json(self.request, dict(mapping=[1, 2, 3, 2, 1], height=100, regions=edits))
        project = self.root / "model.3mf"
        export(self.mesh, self.groups, self.slots, self.request, project)
        with ZipFile(project) as archive:
            self.assertEqual(list(archive.read("Metadata/source_labels.bin")), [3, second, 2, second])
        edits.extend([dict(modelMaterial=3), dict(globalMaterial=first)])
        write_json(self.request, dict(mapping=[1, 2, 3, 2, 1], height=100, regions=edits))
        export(self.mesh, self.groups, self.slots, self.request, project)
        with ZipFile(project) as archive:
            self.assertEqual(list(archive.read("Metadata/source_labels.bin")), [first, 3, 2, second])
        edits.extend([dict(lock=2, locked=False), dict(modelMaterial=3), selection(3, 0)])
        write_json(self.request, dict(mapping=[1, 2, 3, 2, 1, 3], height=100, regions=edits))
        export(self.mesh, self.groups, self.slots, self.request, project)
        def parsed(archive, path):
            return ET.fromstring(archive.read(path))
        with ZipFile(project) as archive:
            root = parsed(archive, "3D/3dmodel.model")
            parts = root.findall(".//{*}component")
            self.assertEqual([p.get("objectid") for p in parts], ["1","2"])
            self.assertEqual(root.find("{*}build/{*}item").get("objectid"), "3")
            cfg = parsed(archive, "Metadata/model_settings.config")
            metadata = [{m.get("key"): m.get("value") for m in p.findall("metadata")} for p in cfg.findall("object/part")]
            self.assertEqual([(p["name"],p["extruder"]) for p in metadata], [("Bolt","2"),("Bolt","1")])
            first_part = parsed(archive, "3D/Objects/object_1.model")
            self.assertEqual([t.get("paint_color") for t in first_part.findall(".//{*}triangle")], ["0C",None,None])
        geometry = self.root / "insert.3MF"
        export(self.mesh, self.groups, self.slots, self.request, geometry, model_only=True)
        with ZipFile(geometry) as archive:
            root = parsed(archive, "3D/3dmodel.model")
            resources = root.find("{*}resources")
            slots = resources.find("{*}colorgroup")
            self.assertEqual([v.get("color") for v in slots], self.cfg["filament_colour"])
            self.assertEqual([p.get("objectid") for p in root.findall("{*}build/{*}item")], ["1","2"])
            parts = resources.findall("{*}object")
            self.assertEqual([(p.get("name"),p.get("pid"),p.get("pindex")) for p in parts],
                             [("Bolt",slots.get("id"),"1"),("Bolt",slots.get("id"),"0")])
            self.assertEqual([t.get("paint_color") for t in parts[0].findall(".//{*}triangle")], ["0C",None,None])
            self.assertNotIn("Metadata/model_settings.config", archive.namelist())
        mesh, grouping = self.root / "reopened-mesh", self.root / "reopened-groups"
        mesh.mkdir()
        grouping.mkdir()
        restore(project, mesh, grouping)
        self.assertEqual(json.loads((mesh / "mesh.json").read_bytes())["modelObjects"], objects)
        self.assertEqual(list((grouping / "labels.bin").read_bytes()), [5, 3, 3, second])
        self.assertEqual(np.fromfile(grouping / "base.bin", "<u4").tolist(), list(labels))
        rows = json.loads((grouping / "groups.json").read_bytes())
        self.assertTrue(rows[first]["explicitGlobal"] and rows[second]["explicitGlobal"])
        self.assertEqual(base64.b64decode(rows[3]["underLocal"]), b"\x01")
        self.assertEqual(rows[4]["modelObject"], "b")
        # Removing a local row after reopening recovers the model surface.
        # Applying a global material while the local row covers it changes
        # which surface reappears, without replacing the local paint itself.
        for edits, mapping, expected in [
                ([dict(remove=5,target=first)], [1,2,3,2,1], [3,3,3,second]),
                ([dict(globalMaterial=first), dict(remove=5,target=first)], [1,2,3,2,1], [first,3,first,second]),
                ([dict(remove=3,target=first), dict(remove=4,target=first)], [1,2,3,1], list(labels))]:
            write_json(self.request, dict(mapping=mapping, height=100, regions=edits))
            export(mesh, grouping, self.slots, self.request, project)
            with ZipFile(project) as archive:
                self.assertEqual(list(archive.read("Metadata/source_labels.bin")), expected)

    def test_identical_spools_keep_distinct_standard_material_slots(self):
        from match import studio_color_group
        colors = [{"hex": "#112233"}] * 6 + [{"hex": "#778899"}]
        resources = ET.fromstring('<group xmlns:m="test">' + studio_color_group(colors) + '</group>')
        values = [item.get("color") for item in resources]
        self.assertEqual(len(set(values)), len(colors))
        self.assertEqual([value[:7] for value in values], [row["hex"] for row in colors])

    def test_restore_legacy_export(self):
        dest = self.root / "Match.3mf"
        (self.groups / "stats.json").unlink()
        export(self.mesh, self.groups, self.slots, self.request, dest)
        m, g = self.root / "restored", self.root / "labels"
        m.mkdir()
        g.mkdir()
        restore(dest, m, g)
        self.assertEqual((m / "rgb.bin").read_bytes(), (self.mesh / "rgb.bin").read_bytes())
        self.assertEqual((g / "labels.bin").read_bytes(), (self.groups / "labels.bin").read_bytes())
        result = json.loads((g / "restore.json").read_bytes())
        self.assertEqual(result["mapping"], [3,1])
        self.assertEqual(result["stats"], dict(source=2, colors=2))

    def test_local_region_uses_identical_faces_in_both_outputs_and_on_reopen(self):
        before = np.fromfile(self.groups / "labels.bin", "u1")
        faces = np.array([0, 1], dtype="<u4")
        self.assertNotEqual(before[0], before[1])
        region = dict(parent=int(before[0]), faces=base64.b64encode(faces.tobytes()).decode())
        write_json(self.request, dict(mapping=[3, 1, 2], height=100, limit=2, regions=[region]))
        expected = [("0C", "4")[i] for i in before]
        for index in faces:
            expected[index] = "8"
        for model_only in (True, False):
            dest = self.root / ("object.3mf" if model_only else "project.3mf")
            export(self.mesh, self.groups, self.slots, self.request, dest, model_only)
            with ZipFile(dest) as archive:
                member = "3D/3dmodel.model" if model_only else "3D/Objects/object_1.model"
                xml = ET.fromstring(archive.read(member))
                self.assertEqual([t.get("paint_color") for t in xml.findall(".//{*}triangle")], expected)
        mesh, grouping = self.root / "restored-mesh", self.root / "restored-groups"
        mesh.mkdir()
        grouping.mkdir()
        restore(dest, mesh, grouping)
        rows = json.loads((grouping / "groups.json").read_text())
        self.assertEqual((rows[2]["region"], rows[2]["faces"]), (1, 2))
        self.assertAlmostEqual(sum(row["ratio"] for row in rows), 1.)
        self.assertEqual(np.fromfile(grouping / "labels.bin", "u1").tolist(), [2, 2, *before[2:]])

    def test_union_then_merge_preserves_adopted_color_in_both_handoffs(self):
        before = np.fromfile(self.groups / "labels.bin", "u1")
        parent = int(before[0])
        other = 1 - parent
        colors = json.loads((self.groups / "groups.json").read_text())
        region = dict(parent=parent, faces=base64.b64encode(np.array([0, 1], "<u4").tobytes()).decode())
        write_json(self.request, dict(mapping=[1, 3], height=100, limit=2,
                                      regions=[region, dict(merge=[other, 2], target=2)]))
        expected = [1, 1, *(int(i == other) for i in before[2:])]
        for model_only in (True, False):
            dest = self.root / ("object.3mf" if model_only else "project.3mf")
            export(self.mesh, self.groups, self.slots, self.request, dest, model_only)
            with ZipFile(dest) as archive:
                member = "3D/3dmodel.model" if model_only else "3D/Objects/object_1.model"
                xml = ET.fromstring(archive.read(member))
                self.assertEqual([t.get("paint_color") for t in xml.findall(".//{*}triangle")],
                                 [["4", "0C"][i] for i in expected])
        mesh, grouping = self.root / "restored-mesh", self.root / "restored-groups"
        mesh.mkdir()
        grouping.mkdir()
        restore(dest, mesh, grouping)
        rows = json.loads((grouping / "groups.json").read_text())
        self.assertEqual(len(rows), 2)
        self.assertEqual(rows[1]["hex"], colors[parent]["hex"])
        self.assertEqual(rows[1]["faces"], expected.count(1))
        self.assertAlmostEqual(sum(row["ratio"] for row in rows), 1.)
        self.assertEqual(list((grouping / "labels.bin").read_bytes()), expected)

    def test_edit_lock_and_delete_survive_export_restore(self):
        before = np.fromfile(self.groups / "labels.bin", "u1")
        def encoded(faces):
            return base64.b64encode(np.array(faces, "<u4").tobytes()).decode()
        edits = [dict(parent=int(before[0]), faces=encoded([0, 1])),
                 dict(assign=int(before[1]), faces=encoded([1])),
                 dict(lock=2, locked=True, material={"hex": "#808080"})]
        write_json(self.request, dict(mapping=[1, 3, 2], height=100, regions=edits))
        dest = self.root / "edit.3mf"
        export(self.mesh, self.groups, self.slots, self.request, dest)
        m, g = self.root / "reload", self.root / "grouping"
        m.mkdir()
        g.mkdir()
        restore(dest, m, g)
        self.assertEqual(np.fromfile(g / "labels.bin", "u1").tolist(), [2, *before[1:]])
        self.assertEqual(np.fromfile(g / "base.bin", "<u4").tolist(), before.tolist())
        self.assertTrue(json.loads((g / "groups.json").read_text())[2]["locked"])
        write_json(self.request, dict(mapping=[1, 3, 2], height=100, regions=[dict(assign=1, faces=encoded([0]))]))
        with self.assertRaisesRegex(ValueError, "Locked"):
            export(m, g, self.slots, self.request, self.root / "invalid.3mf")
        write_json(self.request, dict(mapping=[1, 3], height=100, regions=[
            dict(lock=2, locked=False), dict(remove=2, target=0)]))
        final = self.root / "deleted.3mf"
        export(m, g, self.slots, self.request, final)
        with ZipFile(final) as z:
            self.assertEqual(z.read("Metadata/source_labels.bin"), before.tobytes())

    def test_named_spools_use_catalog_identity_or_the_explicit_source_name(self):
        from filament_names import registered_name
        entries = [dict(fila_id=code, fila_color=["ECC3B2FF"], fila_color_name={"zh": name})
                   for code, name in [("a","浅肤色"), ("b","自定义粉")]]
        self.assertEqual(registered_name(entries, "a", "", ["#ECC3B2"]), {"zh": "浅肤色"})
        self.assertFalse(registered_name(entries, "a", "", ["#ECC3B3"]))
        self.assertFalse(registered_name(entries, "", "Generic PLA", ["#ECC3B2"]))
        self.cfg["filament_color_name"] = ["我的红色"]
        write_json(self.config, self.cfg)
        palette(self.config, self.slots)
        rows = json.loads((self.slots / "palette.json").read_text())
        self.assertEqual(rows[0]["colorName"], "我的红色")
        self.assertNotIn("colorName", rows[1])

    def test_live_palette_checks_only_used_slots(self):
        self.cfg["filament_colour"][1] = "#FFFFFF"
        write_json(self.config, self.cfg)
        check_target(self.slots, self.config, self.request)
        self.cfg["filament_colour"][2] = "#00FFFF"
        write_json(self.config, self.cfg)
        with self.assertRaisesRegex(ValueError, "Filament 3"):
            check_target(self.slots, self.config, self.request)


if __name__ == "__main__":
    unittest.main()
