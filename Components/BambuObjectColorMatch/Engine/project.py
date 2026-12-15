"""Read and edit Bambu's saved face paint in its original mesh and project."""

from array import array
from collections import defaultdict
from functools import lru_cache
from itertools import count
from studio_paths import helper
from pathlib import Path, PurePosixPath
from tempfile import NamedTemporaryFile
from xml.etree import ElementTree as ET
from xml.parsers import expat
from zipfile import ZipFile, ZIP_DEFLATED
import copy
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import uuid

import numpy as np

MAIN = "3D/3dmodel.model"
SETTINGS = "Metadata/model_settings.config"
IDENTITY = "1 0 0 0 1 0 0 0 1 0 0 0"
OBJECT = re.compile(rb"<object\b([^>]*)>(.*?)</object\s*>", re.S)
TRIANGLE = re.compile(rb"<triangle\s[^>]*>")
PAINT = re.compile(rb'\spaint_color="([0-9A-Fa-f]*)"')
ID = re.compile(rb'(?:^|\s)id="(\d+)"')


def dump(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False), encoding="utf-8")


def load(path):
    return json.loads(path.read_bytes())


def fail(zh, en):
    raise ValueError(zh + " / " + en)


def metadata(node):
    return {m.get("key"): m.get("value") for m in node.findall("metadata")}


def fingerprint(file):
    with file.open("rb") as data:
        return hashlib.file_digest(data, "sha256").hexdigest()


def member(component):
    path = next(
        (v for k, v in component.attrib.items() if k.endswith("}path")), MAIN
    ).lstrip("/")
    if ".." in PurePosixPath(path).parts or not path.startswith("3D/"):
        raise ValueError("Invalid model path")
    return path


def catalog(z):
    if len(z.namelist()) != len(set(z.namelist())):
        raise ValueError("Duplicate archive entries")
    if any(n.lower().endswith((".gcode", ".bgcode")) for n in z.namelist()):
        fail(
            "请在 Studio 保存可编辑项目 3MF 后打开",
            "Open an editable project saved by Studio before slicing",
        )
    cfg = json.loads(z.read("Metadata/project_settings.config"))
    colors = cfg.get("filament_colour", [])
    if not 1 <= len(colors) <= 128 or any(
        not re.fullmatch("#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?", c) for c in colors
    ):
        raise ValueError("Invalid filament palette")
    presets = cfg.get("filament_settings_id", [])

    def flag(key, index):
        values = cfg.get(key, [])
        return index < len(values) and str(values[index]).lower() in ("1", "true")

    palette = [
        dict(
            id=i + 1,
            hex=c[:7].upper(),
            name=presets[i].split(" @")[0] if i < len(presets) else "",
            support=flag("filament_is_support", i),
            mixed=flag("filament_is_mixed", i),
        )
        for i, c in enumerate(colors)
    ]
    from filament_names import add_project_names
    add_project_names(palette, cfg)
    config = ET.fromstring(z.read(SETTINGS))
    by_id = {n.get("id"): n for n in config.findall("object")}
    main = ET.fromstring(z.read(MAIN))
    nodes = {n.get("id"): n for n in main.findall("./{*}resources/{*}object")}
    items = main.findall("./{*}build/{*}item")
    result = []
    for id_ in dict.fromkeys(n.get("objectid") for n in items):
        node = nodes[id_]
        cfg = by_id.get(id_)
        if cfg is None:
            raise ValueError("Missing Studio object metadata")
        md = metadata(cfg)
        parts = {p.get("id"): p for p in cfg.findall("part")}
        components = node.findall("./{*}components/{*}component")
        if not components and node.find("{*}mesh") is not None:
            components = [ET.Element("component", objectid=id_)]
        keep = []
        for index, c in enumerate(components):
            i = c.get("objectid")
            part = parts.get(i)
            if part is None and len(components) == len(parts) == 1:
                part = next(iter(parts.values()))
            if part is not None and part.get("subtype", "normal_part") != "normal_part":
                continue
            if part is None and parts:
                raise ValueError("Unknown component in Studio object")
            info = metadata(part) if part is not None else {}
            slot = (
                int(info.get("extruder", 0) or 0)
                or int(md.get("extruder", 1) or 1)
                or 1
            )
            keep.append(
                dict(
                    path=member(c),
                    id=i,
                    component=index if node.find("{*}components") is not None else None,
                    slot=slot,
                    metadataId=part.get("id") if part is not None else None,
                    transform=c.get("transform", IDENTITY),
                    name=info.get("name", ""),
                )
            )
        if keep:
            instances = [i for i in items if i.get("objectid") == id_]
            result.append(
                dict(
                    id=id_,
                    name=md.get("name") or node.get("name") or "Object " + id_,
                    instances=len(instances),
                    defaultSlot=int(md.get("extruder", 1) or 1) or 1,
                    extruderValues=dict(object=md.get("extruder"),
                                        parts={i: metadata(p).get("extruder") for i, p in parts.items()}),
                    transform=instances[0].get("transform", IDENTITY),
                    parts=keep,
                )
            )
    if not result:
        fail("项目没有可编辑实体", "No editable objects in this project")
    return result, palette


def affine(points, matrix):
    m = np.asarray(matrix.split(), float).reshape(4, 3)
    return points @ m[:3] + m[3]


@lru_cache(maxsize=16384)
def tokens(code):
    """Decode leaf slots in serialized traversal order; retain every split."""
    digits = iter(reversed(code or "0"))
    events = []

    def visit(depth):
        if depth > 64:
            raise ValueError("Excessive paint depth")
        n = int(next(digits), 16)
        count = n & 3
        if count:
            side = n >> 2
            if side > 2 or (count == 3 and side):
                raise ValueError("Invalid split orientation")
            events.append((count, side))
            [visit(depth + 1) for _ in range(count + 1)]
        else:
            slot = n >> 2
            if slot == 3:
                while True:
                    e = int(next(digits), 16)
                    slot += e
                    if e < 15:
                        break
            if slot > 128:
                raise ValueError("Invalid filament ID")
            events.append((0, slot))

    try:
        visit(0)
    except StopIteration:
        raise ValueError("Truncated face paint") from None
    if next(digits, None) is not None:
        raise ValueError("Trailing face paint")
    return events


def leaf_code(slot):
    if slot < 3:
        return "048"[slot]
    n = slot - 3
    return format(n % 15, "X") + "F" * (n // 15) + "C"


def split_mesh(xml, part, offset):
    vertices = array("f")
    faces = array("I")
    slots = array("B")
    explicit = array("B")
    mids = {}
    mid_records = array("I")
    target = False
    seen = False
    source_count = 0
    original_vertices = None

    def midpoint(i, j):
        key = (min(i, j), max(i, j))
        if key not in mids:
            k = len(vertices) // 3
            mids[key] = k
            vertices.extend(
                (vertices[3 * i + a] + vertices[3 * j + a]) * 0.5 for a in range(3)
            )
            mid_records.extend((i + offset, j + offset, k + offset))
        return mids[key]

    def leaf(t, s):
        faces.extend((t[0] + offset, t[1] + offset, t[2] + offset))
        slots.append(s or part["slot"])
        explicit.append(bool(s))

    def descend(t, stream):
        count, side = next(stream)
        if count == 0:
            leaf(t, side)
            return
        a, b, c = t[side:] + t[:side]
        if count == 1:
            bc = midpoint(b, c)
            kids = ((a, b, bc), (bc, c, a))
        elif count == 2:
            ab, ca = midpoint(a, b), midpoint(c, a)
            kids = ((a, ab, ca), (ab, b, ca), (b, c, ca))
        else:
            ab, bc, ca = midpoint(a, b), midpoint(b, c), midpoint(c, a)
            kids = ((a, ab, ca), (ab, b, bc), (bc, c, ca), (ab, bc, ca))
        for kid in reversed(kids):
            descend(kid, stream)

    def start(tag, attrs):
        nonlocal target, seen, source_count, original_vertices
        if tag == "object":
            target = attrs.get("id") == part["id"]
            seen |= target
        if not target:
            return
        if tag == "vertex":
            vertices.extend((float(attrs["x"]), float(attrs["y"]), float(attrs["z"])))
        elif tag == "triangles":
            original_vertices = len(vertices) // 3
        elif tag == "triangle":
            t = (int(attrs["v1"]), int(attrs["v2"]), int(attrs["v3"]))
            source_count += 1
            if min(t) < 0 or max(t) >= original_vertices:
                raise ValueError("Invalid vertex index")
            info = tokens(attrs.get("paint_color", ""))
            if len(info) == 1:
                leaf(t, info[0][1])
            else:
                descend(t, iter(info))

    def end(tag):
        nonlocal target
        if tag == "object":
            target = False

    parser = expat.ParserCreate()
    parser.StartElementHandler = start
    parser.EndElementHandler = end
    parser.ParseFile(xml)
    if not seen or not slots:
        fail(
            "暂不支持嵌套组件或空网格",
            "Nested components and empty meshes are unsupported",
        )
    return (
        np.frombuffer(vertices, "f").reshape(-1, 3),
        faces,
        slots,
        mid_records,
        source_count,
        explicit,
    )


def chooser_catalog(archive):
    from object_thumbnails import add_thumbnails
    objects, palette = catalog(archive)
    add_thumbnails(archive, objects, affine)
    return objects, palette


def inspect(src, out):
    with ZipFile(src) as z:
        objects, palette = chooser_catalog(z)
    dump(out / "catalog.json", dict(objects=objects, palette=palette))


def extract(src, object_id, out, *, regions=True):
    stamp = fingerprint(src)
    with ZipFile(src) as z:
        objects, palette = catalog(z)
        ids = json.loads(object_id) if isinstance(object_id, str) and object_id.lstrip().startswith("[") else object_id
        if not isinstance(ids, list):
            ids = [ids]
        if not ids or any(not isinstance(i, str) for i in ids):
            raise ValueError("Invalid Studio object selection")
        wanted = set(ids)
        selected = [obj for obj in objects if obj["id"] in wanted]
        if len(selected) != len(wanted):
            raise ValueError("Unknown Studio object")
        offset = 0
        start = 0
        with (
            (out / "faces.bin").open("wb") as f,
            (out / "vertices.bin").open("wb") as v,
            (out / "slots.bin").open("wb") as s,
            (out / "explicit.bin").open("wb") as es,
            (out / "midpoints.bin").open("wb") as ms,
        ):
            for obj in selected:
                first_vertex = offset
                obj["start"] = start
                face_hash, vertex_hash = hashlib.sha256(), hashlib.sha256()
                for part in obj["parts"]:
                    with z.open(part["path"]) as xml:
                        verts, faces, slots, mids, total, explicit = split_mesh(xml, part, offset)
                    if max(slots) > len(palette):
                        raise ValueError("Paint refers to missing project filament")
                    verts = affine(affine(verts, part["transform"]), obj["transform"]).astype("<f4")
                    if not np.isfinite(verts).all():
                        raise ValueError("Invalid mesh transform")
                    verts.tofile(v)
                    faces.tofile(f)
                    slots.tofile(s)
                    explicit.tofile(es)
                    mids.tofile(ms)
                    local_faces = np.frombuffer(faces, "<u4")
                    face_hash.update(local_faces - first_vertex if first_vertex else local_faces)
                    vertex_hash.update(verts)
                    offset += len(verts)
                    start += len(slots)
                    part.update(triangles=total, leaves=len(slots))
                obj.update(count=start - obj["start"], geometry=[face_hash.hexdigest(), vertex_hash.hexdigest()])
    slots = np.memmap(out / "slots.bin", "u1", "r")
    n = 0
    if regions:
        binary = helper("regions")
        subprocess.run([str(binary), str(out)], check=True)
        labels = np.memmap(out / "regions.bin", "<u4", "r")
        n = int(labels.max()) + 1
        if n >= 16777215:
            raise ValueError("Too many disconnected regions")
        original = np.zeros(n, np.uint8)
        original[labels] = slots
        original.tofile(out / "region-slots.bin")
    verts = np.memmap(out / "vertices.bin", "<f4", "r").reshape(-1, 3)
    dump(
        out / "mesh.json",
        dict(
            bounds=[*verts.min(0).tolist(), *verts.max(0).tolist()],
            regions=n,
            faces=len(slots),
            palette=palette,
        ),
    )
    if fingerprint(src) != stamp:
        fail(
            "项目在读取时发生更改，请重新打开",
            "The project changed while loading. Reopen it",
        )
    session = dict(hash=stamp, objects=selected)
    if len(selected) == 1:
        session["object"] = selected[0]
    dump(out / "session.json", session)


def rewrite_object(body, part, desired, original):
    leaf = 0
    parents = 0

    def replace(mt):
        nonlocal leaf, parents
        line = mt[0]
        a = PAINT.search(line)
        old = a[1].decode() if a else ""
        events = tokens(old)
        n = 1 if len(events) == 1 else sum(count == 0 for count, _ in events)
        start = leaf
        leaf += n
        parents += 1
        if n == 1:
            idx = start
            if desired[idx] == original[idx]:
                return line
            code = leaf_code(int(desired[idx]))
        else:
            if np.array_equal(desired[start:leaf], original[start:leaf]):
                return line
            pieces = []
            i = start
            for count, value in events:
                if count:
                    pieces.append(format((value << 2) | count, "X"))
                else:
                    region = i
                    i += 1
                    pieces.append(
                        leaf_code(
                            value
                            if desired[region] == original[region]
                            else int(desired[region])
                        )
                    )
            code = "".join(reversed(pieces))
        attr = b' paint_color="' + code.encode() + b'"'
        if a:
            return line[: a.start()] + attr + line[a.end() :]
        return (
            line.replace(b"/>", attr + b"/>")
            if line.endswith(b"/>")
            else line[:-1] + attr + b">"
        )

    updated = TRIANGLE.sub(replace, body)
    if parents != part["triangles"] or leaf != part["leaves"]:
        raise ValueError("Geometry no longer matches selected object")
    return updated


def map_objects(xml, callback):
    def transform(m):
        ident = ID.search(m[1])
        body = callback(ident[1].decode(), m[2]) if ident else None
        return (
            m[0]
            if body is None
            else xml[m.start() : m.start(2)] + body + xml[m.end(2) : m.end()]
        )

    return OBJECT.sub(transform, xml)


def paint_members(archive, objects, paint, original, entries):
    """Isolate edits to individual component references before patching their mesh."""
    root = archive.read(MAIN)
    tree = ET.fromstring(root)
    built = {node.get("objectid") for node in tree.findall("./{*}build/{*}item")}
    refs = defaultdict(set)
    for node in tree.findall("./{*}resources/{*}object"):
        ident = node.get("id")
        if ident in built and node.find("{*}mesh") is not None:
            refs[(MAIN, ident)].add((ident, None))
        for index, comp in enumerate(node.findall("./{*}components/{*}component")):
            refs[(member(comp), comp.get("objectid"))].add((ident, index))

    edited = defaultdict(dict)
    offset = 0
    for obj in objects:
        for part in obj["parts"]:
            span = slice(offset, offset + part["leaves"])
            offset = span.stop
            if np.any(paint[span] != original[span]):
                ref = (obj["id"], part["component"])
                edited[(part["path"], part["id"])][ref] = (part, span)

    changes = defaultdict(dict)
    clones = defaultdict(list)
    redirects = defaultdict(dict)
    for (path, ident), edits in edited.items():
        consumers = refs[(path, ident)]
        if not edits.keys() <= consumers:
            raise ValueError("Missing project component")
        direct = (ident, None)
        if len(consumers) == 1:
            changes[path][ident] = next(iter(edits.values()))
            continue
        # A mesh built directly from the root must keep its ID. If its paint
        # changes, move the other references (including unedited ones) to copies.
        if direct in edits:
            changes[path][ident] = edits[direct]
        original_clone = None
        for owner, index in consumers:
            if index is None:
                continue
            edit = edits.get((owner, index))
            if edit is None and direct not in edits:
                continue
            if edit is not None or original_clone is None:
                clone = str(PurePosixPath(path).with_name("matched_" + uuid.uuid4().hex + ".model"))
                clones[path].append((clone, ident, edit))
                if edit is None:
                    original_clone = clone
            else:
                clone = original_clone
            redirects[owner][index] = clone

    if redirects:
        prod = b"http://schemas.microsoft.com/3dmanufacturing/production/2015/06"
        match = re.search(rb'xmlns:([\w.-]+)="' + re.escape(prod) + rb'"', root)
        prefix = match[1] if match else b"pkprod"
        if not match:
            root = re.sub(rb"<model\b", b'<model xmlns:' + prefix + b'="' + prod + b'"', root, count=1)

        def redirect(ident, body):
            paths = redirects.get(ident)
            if not paths:
                return None
            components = count()  # XML order, including non-printable parts

            def component(m):
                target = paths.get(next(components))
                if target is None:
                    return m[0]
                tag = re.sub(rb'\s+[\w.-]+:path="[^"]*"', b"", m[0])
                return b'<component ' + prefix + b':path="/' + target.encode() + b'"' + tag[len(b"<component"):]

            return re.sub(rb"<component\s[^>]*>", component, body)
        root = map_objects(root, redirect)
        rels = "3D/_rels/3dmodel.model.rels"
        ns = "http://schemas.openxmlformats.org/package/2006/relationships"
        rel_tree = (ET.fromstring(archive.read(rels)) if rels in archive.namelist()
                    else ET.Element("{%s}Relationships" % ns))
        for copies in clones.values():
            for clone, _, _ in copies:
                ET.SubElement(rel_tree, "{%s}Relationship" % ns, Target="/" + clone, Id="match" + uuid.uuid4().hex,
                              Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel")
        # Studio skips external models when OPC Relationship tags have a prefix.
        ET.register_namespace("", ns)
        entries[rels] = ET.tostring(rel_tree, encoding="utf-8", xml_declaration=True)

    def recolor(data, updates):
        pending = dict(updates)
        def patch(ident, body):
            if ident in pending:
                part, span = pending.pop(ident)
                return rewrite_object(body, part, paint[span], original[span])
        data = map_objects(data, patch)
        if pending:
            raise ValueError("Missing project part")
        return data

    for path in changes.keys() | clones.keys():
        data = archive.read(path)
        for clone, ident, edit in clones.get(path, ()):
            copy_data = recolor(data, {ident: edit}) if edit else data
            if path == MAIN:
                # The new part model only needs this mesh and the non-mesh resources.
                copy_data = OBJECT.sub(lambda m: m[0] if ID.search(m[1])[1].decode() == ident else b"", copy_data)
                copy_data = re.sub(rb"<build\b[^>]*>.*?</build>", b"<build/>", copy_data, flags=re.S)
            yield clone, copy_data
            path_obj, clone_obj = PurePosixPath(path), PurePosixPath(clone)
            rels = path_obj.parent / "_rels" / (path_obj.name + ".rels")
            if str(rels) in archive.namelist():
                yield str(rels.with_name(clone_obj.name + ".rels")), archive.read(str(rels))
        if path in changes:
            yield path, recolor(root if path == MAIN else data, changes[path])
    if redirects and MAIN not in changes:
        yield MAIN, root


def apply_extruders(archive, objects, extruders, original, explicit, entries):
    """Use the new inherited slot when deciding which existing faces need paint."""
    expected = original.copy()
    patches = {}
    config = archive.read(SETTINGS)
    tree = ET.fromstring(config)
    nodes = {node.get("id"): node for node in tree.findall("object")}

    def set_slot(node, slot):
        md = node.find("metadata[@key='extruder']")
        if slot is None:
            if md is None:
                return False
            node.remove(md)
            return True
        if md is None:
            md = ET.Element("metadata", key="extruder")
            node.insert(0, md)
        elif md.get("value") == str(slot):
            return False
        md.set("value", str(slot))
        return True

    for obj in objects:
        update = extruders[obj["id"]]
        node = nodes[obj["id"]]
        parts = {part.get("id"): part for part in node.findall("part")}
        default = update["object"]
        defaults = update["defaults"]
        values = defaults["values"]
        changed = set_slot(node, default if update["allActive"] else values["object"])
        start = obj["start"]
        for part, desired, active in zip(obj["parts"], update["parts"], update["active"]):
            span = slice(start, start + part["leaves"])
            start = span.stop
            if desired != part["slot"]:
                expected[span][explicit[span] == 0] = desired
            key = part["metadataId"] or part["id"]
            target = parts.get(key)
            value = desired if active else values["parts"].get(key)
            if target is None and value is None:
                continue
            if target is None:
                target = ET.SubElement(node, "part", id=key, subtype="normal_part")
                parts[key] = target
            changed |= set_slot(target, value)
        for ident, part in parts.items():
            if part.get("subtype", "normal_part") != "normal_part":
                value = values["parts"].get(ident)
                if default != defaults["object"] and not int(value or 0):
                    value = defaults["object"]
                changed |= set_slot(part, value)
        if changed:
            patches[obj["id"]] = ET.tostring(node, encoding="utf-8")
    if patches:
        def replace(m):
            ident = ID.search(m[0])
            return patches.pop(ident[1].decode(), m[0]) if ident else m[0]
        settings = re.sub(rb"<object\b[^>]*?(?:/>|>.*?</object\s*>)", replace, config, flags=re.S)
        if patches:
            raise ValueError("Missing Studio object settings")
        entries[SETTINGS] = settings
    return expected


def write_edited(src, dest, out, edits=None, *, paint=None, entries=None, extruders=None):
    session = load(out / "session.json")
    objects = session["objects"]
    original = np.fromfile(out / "slots.bin", "u1")
    entries = entries or {}
    with ZipFile(src) as z:
        _, palette = catalog(z)
        if paint is None:
            per_region = np.fromfile(out / "region-slots.bin", "u1")
            for key, slot in edits.items():
                index = int(key)
                if not 0 <= index < len(per_region) or type(slot) != int or not 1 <= slot <= len(palette):
                    raise ValueError("Invalid recoloring")
                per_region[index] = slot
            paint = per_region[np.memmap(out / "regions.bin", "<u4", "r")]
            if np.array_equal(paint, original):
                fail("没有改动", "No changes to apply")
        if paint.shape != original.shape:
            raise ValueError("Paint does not match selected object")
        if extruders:
            explicit = np.memmap(out / "explicit.bin", "u1", "r")
            original = apply_extruders(z, objects, extruders, original, explicit, entries)
        with ZipFile(dest, "w", allowZip64=True) as target:
            target.comment = z.comment
            rewritten = set()
            for path, data in paint_members(z, objects, paint, original, entries):
                target.writestr(path, data, compress_type=ZIP_DEFLATED)
                rewritten.add(path)
            for entry in z.infolist():
                if entry.filename not in entries and entry.filename not in rewritten:
                    with z.open(entry) as source, target.open(copy.copy(entry), "w") as writer:
                        shutil.copyfileobj(source, writer, 1024 * 1024)
            for path, value in entries.items():
                if value is None:
                    continue
                if isinstance(value, Path):
                    target.write(value, path, compress_type=ZIP_DEFLATED)
                else:
                    target.writestr(path, value, compress_type=ZIP_DEFLATED)


def apply(src, out, request, destination=None, writer=None, *, staged=None):
    src = src.resolve(strict=True)
    destination = destination.resolve() if destination else src
    # All assistant windows for a project share the lock. Recheck the actual archive
    # immediately before replacing it to catch edits saved by Studio in the meantime.
    import tempfile

    lock = Path(tempfile.gettempdir()) / (
        "bambu-model-colors-" + hashlib.sha256(os.fsencode(src)).hexdigest() + ".lock"
    )
    with lock.open("a+b") as handle:
        if os.name == "nt":
            import msvcrt
            handle.seek(0)
            msvcrt.locking(handle.fileno(), msvcrt.LK_LOCK, 1)
        else:
            import fcntl
            fcntl.flock(handle, fcntl.LOCK_EX)
        stamp = load(out / "session.json")["hash"]

        def check():
            if fingerprint(src) != stamp:
                fail(
                    "项目已被改写，请重新载入后再调色",
                    "Project changed on disk. Reopen it before editing",
                )

        check()
        if staged is None:
            with NamedTemporaryFile(prefix=".bambu-color-", suffix=".3mf", dir=destination.parent, delete=False) as f:
                tmp = Path(f.name)
        else:
            # The editor already generated and verified this archive using apply().
            tmp = staged.resolve(strict=True)
            if tmp == src or tmp.parent != src.parent or destination != src or not tmp.name.startswith(".pandakit-"):
                raise ValueError("Invalid staged project")
        try:
            if staged is None:
                if writer:
                    writer(src, tmp)
                else:
                    write_edited(src, tmp, out, load(request))
                with ZipFile(tmp) as z:
                    if z.testzip():
                        raise ValueError("Archive verification failed")
                shutil.copystat(src, tmp)
            with tmp.open("r+b") as f:
                os.fsync(f.fileno())
            backup = None
            if destination == src:
                backup = src.with_name(src.stem + "-调色前-" + uuid.uuid4().hex[:8] + src.suffix)
                shutil.copy2(src, backup)
                if fingerprint(backup) != stamp:
                    fail("保存时项目发生更改", "Project changed during save")
            check()
            os.replace(tmp, destination)
            dump(out / "saved.json", dict(backup=str(backup) if backup else None))
        finally:
            tmp.unlink(missing_ok=True)


def verify_reload(src, receipt):
    expected = load(receipt)
    with ZipFile(src) as archive:
        try:
            actual = json.loads(archive.read(expected["path"]))
        except KeyError:
            actual = {}
    if actual.get("batch") != expected["batch"]:
        fail("项目已被改写，请重新载入。", "The saved project changed. Reload it in the editor.")


if __name__ == "__main__":
    cmd, *args = sys.argv[1:]
    if cmd == "list":
        inspect(*map(Path, args))
    elif cmd == "extract":
        extract(Path(args[0]), args[1], Path(args[2]))
    elif cmd == "verify-reload":
        verify_reload(*map(Path, args))
    elif cmd == "commit-staged":
        src, out, staged = map(Path, args)
        apply(src, out, None, staged=staged)
    elif cmd == "apply":
        apply(*map(Path, args))
    else:
        raise ValueError("Unknown command")
