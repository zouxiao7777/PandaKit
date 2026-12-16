"""Group source faces, load a Studio palette, and write the chosen per-face paint."""

import base64
import json
import math
import os
from pathlib import Path
import re
import shutil
from xml.parsers import expat
import sys
import tempfile
from xml.etree import ElementTree as ET
from xml.sax.saxutils import escape, quoteattr
from zipfile import ZipFile, ZIP_DEFLATED

import numpy as np
from project import leaf_code as paint_code


def read_json(path):
    return json.loads(path.read_bytes())


def write_json(path, obj):
    path.write_text(json.dumps(obj, ensure_ascii=False), encoding="utf-8")


def oklab(rgb):
    rgb = rgb.astype(np.float64) / 255
    lin = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
    lms = lin @ np.array(
        [
            [0.4122214708, 0.2119034982, 0.0883024619],
            [0.5363325363, 0.6806995451, 0.2817188376],
            [0.0514459929, 0.1073969566, 0.6299787005],
        ]
    )
    return np.cbrt(lms) @ np.array(
        [
            [0.2104542553, 1.9779984951, 0.0259040371],
            [0.793617785, -2.428592205, 0.7827717662],
            [-0.0040720468, 0.4505937099, -0.808675766],
        ]
    )


def selection_topology(mesh, vertices, faces, areas=None):
    """Expose the same manifold-edge graph used by simplification to the picker."""
    from surface import neighbors
    path = mesh / "adjacent.bin"
    if not path.exists():
        adjacent, _ = neighbors(mesh, vertices, faces)
        adjacent.astype("<i4", copy=False).tofile(path)
    if not (mesh / "area.bin").exists():
        if areas is None:
            areas = triangle_areas(vertices, faces)
        (areas / areas.sum()).astype("<f4").tofile(mesh / "area.bin")


def triangle_areas(vertices, faces):
    areas = np.empty(len(faces), np.float64)
    for start in range(0, len(faces), 120000):
        v = vertices[faces[start:start + 120000]]
        areas[start:start + len(v)] = np.linalg.norm(
            np.cross(v[:, 1] - v[:, 0], v[:, 2] - v[:, 0]), axis=1
        )
    if areas.sum() <= 0:
        raise ValueError("The mesh has no surface area")
    return areas


def label_dtype(groups):
    return "u1" if len(groups) <= 256 else "<u4"


def base_owners(groups, labels):
    # Pre-editor projects stored the first parent color of each local object.
    parents = np.asarray([row.get("parent", i) for i, row in enumerate(groups)], dtype="<u4")
    return parents[labels]


def target_rgb(groups, base):
    colors = np.array([list(bytes.fromhex(row["hex"][1:])) for row in groups], dtype="u1")
    return colors[base]


def model_objects(meta, total):
    """The face stream and the object hit test use the same contiguous ranges."""
    objects = meta.get("modelObjects")
    if objects is None:
        objects = [dict(id="1", name=meta["name"], start=0, count=total)]
    if not isinstance(objects, list):
        raise ValueError("Invalid model object list")
    ids, end = set(), 0
    for obj in objects:
        if (not isinstance(obj, dict) or not isinstance(obj.get("id"), str) or not obj["id"] or obj["id"] in ids
                or not isinstance(obj.get("name"), str) or type(obj.get("start")) != int
                or obj["start"] != end or type(obj.get("count")) != int or obj["count"] < 1):
            raise ValueError("Invalid model object face ranges")
        ids.add(obj["id"])
        end += obj["count"]
    if end != total:
        raise ValueError("Incomplete model object face ranges")
    return objects


def model_underlay(groups, labels, base, objects):
    underlay = base.copy()
    for row, group in enumerate(groups):
        if "modelObject" not in group:
            continue
        obj = objects[group["modelObject"]]
        start, count = obj["start"], obj["count"]
        span = slice(start, start + count)
        owned = labels[span] == row
        if group.get("underLocal"):
            bits = base64.b64decode(group["underLocal"], validate=True)
            if len(bits) != (count + 7) // 8:
                raise ValueError("Invalid saved model surface")
            owned |= np.unpackbits(np.frombuffer(bits, "u1"), bitorder="little", count=count).astype(bool)
        underlay[span][owned] = row
    return underlay


def store_model_underlay(groups, labels, underlay, objects):
    for row, group in enumerate(groups):
        if "modelObject" not in group:
            continue
        obj = objects[group["modelObject"]]
        span = slice(obj["start"], obj["start"] + obj["count"])
        hidden = (underlay[span] == row) & (labels[span] != row)
        if hidden.any():
            group["underLocal"] = base64.b64encode(np.packbits(hidden, bitorder="little")).decode()
        else:
            group.pop("underLocal", None)


def apply_regions(mesh, groups, labels, regions, base=None):
    if not regions:
        return labels
    labels = labels.astype("<u4")
    if base is None:
        base = base_owners(groups, labels)
    needs_models = any("modelObject" in g for g in groups) or any("modelObject" in edit for edit in regions)
    objects = ({o["id"]: o for o in model_objects(read_json(mesh / "mesh.json"), len(labels))}
               if needs_models else {})
    underlay = model_underlay(groups, labels, base, objects)
    areas = np.memmap(mesh / "area.bin", "<f4", "r")
    raw_colors = None
    for edit in regions:
        if "renameRegion" in edit:
            row, name = edit["renameRegion"], edit.get("name")
            if (type(row) is not int or not 0 <= row < len(groups) or not groups[row].get("region")
                    or not isinstance(name, str)):
                raise ValueError("Invalid region name")
            if name.strip():
                groups[row]["regionName"] = name.strip()
            else:
                groups[row].pop("regionName", None)
            continue
        if "colorRow" in edit:
            row, color = edit["colorRow"], edit["hex"]
            if (type(row) != int or not 0 <= row < len(groups) or groups[row].get("locked")
                    or not isinstance(color, str) or not re.fullmatch(r"#[0-9A-F]{6}", color)):
                raise ValueError("Invalid target color")
            groups[row].update(hex=color, sourceColor=True)
            continue
        if "modelObject" in edit or "modelMaterial" in edit:
            create = "modelObject" in edit
            if create:
                obj = objects.get(edit["modelObject"])
                parent = edit.get("parent")
                if (obj is None or any(g.get("modelObject") == obj["id"] for g in groups)
                        or type(parent) != int or not 0 <= parent < len(groups)
                        or "region" in groups[parent] or "modelObject" in groups[parent]):
                    raise ValueError("Invalid model object definition")
                row = len(groups)
                groups.append(dict(modelObject=obj["id"], objectName=obj["name"], parent=parent, hex=groups[parent]["hex"]))
            else:
                row = edit["modelMaterial"]
                if (type(row) != int or not 0 <= row < len(groups) or "modelObject" not in groups[row]
                        or groups[row].get("locked")):
                    raise ValueError("Invalid model material assignment")
                obj = objects[groups[row]["modelObject"]]
            span = slice(obj["start"], obj["start"] + obj["count"])
            eligible = np.array([not (g.get("locked") or (create and (g.get("region") or g.get("explicitGlobal"))))
                                 for g in groups])
            mask = eligible[labels[span]]
            labels[span][mask] = row
            underlay[span][mask] = row
            continue
        if "globalMaterial" in edit:
            row = edit["globalMaterial"]
            if (type(row) != int or not 0 <= row < len(groups) or groups[row].get("locked")
                    or "modelObject" in groups[row] or "region" in groups[row]):
                raise ValueError("Invalid global material assignment")
            groups[row]["explicitGlobal"] = True
            if objects:
                unlocked = np.array([not g.get("locked") for g in groups])
                models = np.array(["modelObject" in g and not g.get("locked") for g in groups])
                mask = (base == row) & models[underlay] & unlocked[labels]
                labels[mask & (labels == underlay)] = row
                underlay[mask] = row
            continue
        if "lock" in edit:
            i = edit["lock"]
            if type(i) != int or not 0 <= i < len(groups):
                raise ValueError("Invalid locked object")
            if edit["locked"]:
                groups[i]["locked"] = True
                groups[i]["lockedMaterial"] = edit.get("material")
            else:
                groups[i].pop("locked", None)
                groups[i].pop("lockedMaterial", None)
            continue
        if "remove" in edit:
            i, target = edit["remove"], edit["target"]
            if (type(i) != int or type(target) != int or i == target or
                    not 0 <= min(i, target) <= max(i, target) < len(groups)
                    or groups[i].get("locked") or "modelObject" in groups[target]):
                raise ValueError("Invalid color object deletion")
            local = "region" in groups[i]
            if local:
                mask = labels == i
                labels[mask] = underlay[mask]
            elif "modelObject" in groups[i]:
                mask = labels == i
                labels[mask] = base[mask]
                mask = underlay == i
                underlay[mask] = base[mask]
            else:
                if groups[target].get("locked"):
                    raise ValueError("Locked replacement")
                labels[labels == i] = target
                base[base == i] = target
                underlay[underlay == i] = target
                if groups[target].get("region"):
                    base[labels == target] = target
                    underlay[labels == target] = target
                groups[target].pop("region", None)
                groups[target].pop("regionName", None)
                groups[target].pop("parent", None)
            del groups[i]
            labels[labels > i] -= 1
            base[base > i] -= 1
            underlay[underlay > i] -= 1
            for row in groups:
                if "parent" in row:
                    parent = row["parent"]
                    if parent == i:
                        parent = target
                    row["parent"] = parent - int(parent > i)
            continue
        if "merge" in edit:
            members, target = edit["merge"], edit["target"]
            if (not isinstance(members, list) or type(target) != int or target not in members
                    or any(type(i) != int or not 0 <= i < len(groups) for i in members)
                    or len(set(members)) != len(members) or len(members) < 2
                    or any(groups[i].get("locked") or "modelObject" in groups[i] for i in members)):
                raise ValueError("Invalid color object merge")
            members = set(members)
            keep = [i for i in range(len(groups)) if i == target or i not in members]
            remap = np.empty(len(groups), dtype="<u4")
            remap[keep] = np.arange(len(keep))
            remap[list(members)] = remap[target]
            global_target = any("region" not in groups[i] for i in members)
            if global_target:
                groups[target].pop("parent", None)
                groups[target].pop("region", None)
                groups[target].pop("regionName", None)
                groups[target]["explicitGlobal"] = True
            groups[:] = [groups[i] for i in keep]
            for row in groups:
                if "parent" in row:
                    row["parent"] = int(remap[row["parent"]])
            labels = remap[labels]
            base[:] = remap[base]
            underlay = remap[underlay]
            if global_target:
                base[labels == remap[target]] = remap[target]
                underlay[labels == remap[target]] = remap[target]
            continue
        faces = np.frombuffer(base64.b64decode(edit["faces"], validate=True), "<u4")
        if not len(faces) or faces.max() >= len(labels) or len(np.unique(faces)) != len(faces):
            raise ValueError("Invalid face indices")
        if any(groups[i].get("locked") for i in np.unique(labels[faces])):
            raise ValueError("Locked color object")
        if "assign" in edit:
            target = edit["assign"]
            if (type(target) != int or not 0 <= target < len(groups) or
                    (groups[target].get("locked") and not np.all(underlay[faces] == target))):
                raise ValueError("Invalid color object edit")
            if "modelObject" in groups[target] and not np.all(underlay[faces] == target):
                raise ValueError("Invalid model surface restoration")
            labels[faces] = target
            if "region" not in groups[target]:
                underlay[faces] = target
            continue
        parent = edit["parent"]
        if type(parent) != int or not 0 <= parent < len(groups) or not np.any(labels[faces] == parent):
            raise ValueError("Invalid local face selection")
        serial = 1 + max((row.get("region", 0) for row in groups), default=0)
        group = dict(hex=groups[parent]["hex"], parent=groups[parent].get("parent", parent), region=serial)
        if "sampleFace" in edit:
            seed = edit["sampleFace"]
            if type(seed) != int or not np.any(faces == seed):
                raise ValueError("Invalid sampled source face")
            if raw_colors is None:
                raw_colors = np.memmap(mesh / "rgb.bin", "u1", "r").reshape(-1, 3)
            group.update(hex="#" + bytes(raw_colors[seed]).hex().upper(), sourceColor=True)
        labels[faces] = len(groups)
        groups.append(group)
    counts = np.bincount(labels, minlength=len(groups))
    ratios = np.bincount(labels, weights=areas, minlength=len(groups))
    for i, row in enumerate(groups):
        row.update(faces=int(counts[i]), ratio=float(ratios[i]))
    store_model_underlay(groups, labels, underlay, objects)
    return labels.astype(label_dtype(groups), copy=False)


def group(mesh, output, limit, smooth=5, gap=0.):
    if not 0 <= limit <= 32 or not 0 <= smooth <= 10 or not 0 <= gap <= 5:
        raise ValueError("Invalid simplification parameters")
    rgb = np.fromfile(mesh / "rgb.bin", np.uint8).reshape(-1, 3)
    verts = np.memmap(mesh / "vertices.bin", "<f4", "r").reshape(-1, 3)
    faces = np.memmap(mesh / "faces.bin", "<u4", "r").reshape(-1, 3)
    areas = triangle_areas(verts, faces)
    selection_topology(mesh, verts, faces, areas)
    col = rgb.astype(np.int32)
    key = (col[:, 0] << 16) | (col[:, 1] << 8) | col[:, 2]
    values, inv = np.unique(key, return_inverse=True)
    raw_count = len(values)
    if limit == 0 and len(values) <= 4:
        limit = len(values)
    if len(values) <= limit:
        centers = np.column_stack([values >> 16, (values >> 8) & 255, values & 255])
        labels = inv.ravel()
    else:
        # Bin sRGB for speed; weight rare but spatially meaningful colours gently.
        bins = ((col[:, 0] >> 3) << 10) | ((col[:, 1] >> 3) << 5) | (col[:, 2] >> 3)
        counts = np.bincount(bins, weights=areas, minlength=32768)
        used = np.flatnonzero(counts > 0)
        mean = np.column_stack(
            [
                np.bincount(bins, weights=areas * x, minlength=32768)[used]
                / counts[used]
                for x in rgb.T
            ]
        )
        lab = oklab(mean)
        weight = np.sqrt(counts[used])
        n = min(len(used), limit or 32)
        seeds = [lab[np.argmax(weight)]]
        distance = np.full(len(lab), np.inf)
        for _ in range(1, n):
            distance = np.minimum(distance, ((lab - seeds[-1]) ** 2).sum(1))
            if limit == 0 and np.average(distance, weights=counts[used]) < .032**2 and np.quantile(distance, .96) < .085**2:
                break
            seeds.append(lab[np.argmax(distance * weight**0.45)])
        seeds = np.array(seeds)
        for _ in range(32):
            cost = ((lab[:, None, :] - seeds[None, :, :]) ** 2).sum(2)
            bucket = cost.argmin(1)
            updated = np.array(
                [
                    np.average(lab[bucket == i], axis=0, weights=weight[bucket == i])
                    if np.any(bucket == i)
                    else s
                    for i, s in enumerate(seeds)
                ]
            )
            if np.max(abs(updated - seeds)) < 1e-5:
                break
            seeds = updated
        bucket = ((lab[:, None, :] - seeds[None, :, :]) ** 2).sum(2).argmin(1)
        present, bucket = np.unique(bucket, return_inverse=True)
        centers = np.array(
            [
                np.average(mean[bucket == i], axis=0, weights=counts[used][bucket == i])
                for i in range(len(present))
            ]
        )
        lookup = np.zeros(32768, np.uint8)
        lookup[used] = bucket.astype(np.uint8)
        labels = lookup[bins]
    if len(centers) > 1 and (smooth or gap):
        from surface import neighbors, smooth_labels, merge_fragments
        adj, length = neighbors(mesh, verts, faces)
        labels = labels.astype("u1")
        if smooth:
            labels = smooth_labels(labels, rgb, centers, adj, length, smooth, oklab)
        if gap:
            labels = merge_fragments(mesh, output, labels, areas, adj, length, oklab(centers), gap)
    present, labels = np.unique(labels, return_inverse=True)
    labels = labels.ravel()
    centers = centers[present]
    write_json(output / "stats.json", {"source": raw_count, "colors": len(centers), "smooth": smooth, "gap": gap})
    surfaces = np.bincount(labels, weights=areas, minlength=len(centers))
    order = np.argsort(-surfaces, kind="stable")
    labels = np.argsort(order)[labels].astype("u1")
    labels.tofile(output / "labels.bin")
    (output / "target.bin").unlink(missing_ok=True)
    used_faces = np.bincount(labels, minlength=len(order))
    info = [
        dict(
            hex="#%02X%02X%02X" % tuple(np.rint(centers[i]).astype(int)),
            ratio=float(surfaces[i] / areas.sum()),
            faces=int(used_faces[j]),
        )
        for j, i in enumerate(order)
    ]
    write_json(output / "groups.json", info)


def retain_selections(mesh, previous, output, edits):
    """Keep manually defined rows on the same triangles when recalculating the automatic colors."""
    old = read_json(previous / "groups.json")
    owners = np.fromfile(previous / "labels.bin", label_dtype(old))
    base_file = previous / "base.bin"
    original = np.fromfile(base_file, "<u4") if base_file.exists() else base_owners(old, owners)
    owners = apply_regions(mesh, old, owners, edits, original)
    keep = [i for i, g in enumerate(old) if g.get("sourceColor") or g.get("explicitGlobal")
            or "region" in g or "modelObject" in g or g.get("locked")]
    if not keep:
        return
    automatic = read_json(output / "groups.json")
    new_base = np.fromfile(output / "labels.bin", label_dtype(automatic))
    if len(new_base) != len(owners):
        raise ValueError("The source mesh changed")
    pinned = np.isin(original, keep)
    remaining = np.unique(new_base[~pinned])
    groups = [automatic[i] for i in remaining]
    auto_ids = np.zeros(len(automatic), "<u4")
    auto_ids[remaining] = np.arange(len(groups))
    new_base = auto_ids[new_base]
    retained = [(len(groups) + n, i) for n, i in enumerate(keep)]
    remap = np.full(len(old), -1, np.int64)
    for dest, src in retained:
        remap[src] = dest
        groups.append(dict(old[src]))
    new_base[pinned] = remap[original[pinned]]
    labels = np.where(remap[owners] >= 0, remap[owners], new_base)
    areas = np.fromfile(mesh / "area.bin", "<f4")
    for dest, src in retained:
        row = groups[dest]
        if "parent" in row:
            mask = owners == src
            if not mask.any():
                mask = original == row["parent"]
            row["parent"] = int(np.bincount(new_base[mask]).argmax()) if mask.any() else int(new_base[0])
    counts = np.bincount(labels, minlength=len(groups))
    ratios = np.bincount(labels, weights=areas, minlength=len(groups))
    for i, row in enumerate(groups):
        row.update(faces=int(counts[i]), ratio=float(ratios[i]))
    new_base.tofile(output / "base.bin")
    labels.astype(label_dtype(groups)).tofile(output / "labels.bin")
    write_json(output / "groups.json", groups)
    write_json(output / "retained.json", retained)


def config_bytes(src, studio=None):
    if studio is not None and src.suffix == ".studio-presets":
        from session_presets import export_session
        return export_session(src, studio)
    if src.suffix.lower() == ".3mf" or src.name == ".3mf":
        with ZipFile(src) as z:
            data = z.read("Metadata/project_settings.config")
    else:
        data = src.read_bytes()
    return data


def palette(src, out, studio=None):
    data = config_bytes(src, studio)
    cfg = json.loads(data)
    colors = cfg.get("filament_colour", [])
    if not 1 <= len(colors) <= 128 or any(
        not re.fullmatch(r"#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?", s) for s in colors
    ):
        raise ValueError("No project filament colors in this file")

    def option(name, i, default):
        a = cfg.get(name, [])
        return a[i] if isinstance(a, list) and i < len(a) else default

    rows = [
        dict(
            id=i + 1,
            hex=c[:7].upper(),
            name=option("filament_settings_id", i, option("filament_type", i, "")),
            mixed=str(option("filament_is_mixed", i, "0")).lower() in ("1", "true"),
            support=str(option("filament_is_support", i, "0")).lower() in ("1", "true"),
        )
        for i, c in enumerate(colors)
    ]
    from filament_names import add_project_names
    add_project_names(rows, cfg, studio)
    from mixing import annotate
    annotate(rows, cfg, studio)
    (out / "project.config").write_bytes(data)
    write_json(out / "palette.json", rows)


def restore(project, mesh, grouping):
    """Read the mesh already in the 3MF and reattach its original surface colors."""
    with ZipFile(project) as archive:
        record = json.loads(archive.read("Metadata/color_match.json"))
        if record.get("version") not in (1, 2):
            raise ValueError("Unsupported color matching project version")
        root = ET.fromstring(archive.read("3D/3dmodel.model"))
        objects = root.findall("{*}resources/{*}object")
        parts = root.findall(".//{*}component")
        items = root.findall("{*}build/{*}item")
        if not (len(objects) == len(items) == 1 and parts
                and items[0].get("objectid") == objects[0].get("id")
                and objects[0].get("id") == record.get("studioObjectId", "2")):
            raise ValueError("Project structure has changed in Studio")
        from project import member, metadata
        settings = ET.fromstring(archive.read("Metadata/model_settings.config"))
        cfg = next(o for o in settings.findall("object") if o.get("id") == objects[0].get("id"))
        default_slot = int(metadata(cfg).get("extruder", 1))
        part_slots = {p.get("id"): int(metadata(p).get("extruder", 0)) or default_slot for p in cfg.findall("part")}
        identity = [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0]
        for node in [*parts, items[0]]:
            length = 9 if node is items[0] else 12
            if "transform" in node.attrib and list(map(float, node.get("transform").split()))[:length] != identity[:length]:
                raise ValueError("Object transform has changed in Studio")
        for filename, target in [
            ("source_rgb.bin", mesh / "rgb.bin"),
            ("source_labels.bin", grouping / "labels.bin"),
        ]:
            with archive.open("Metadata/" + filename) as src, target.open("wb") as out:
                shutil.copyfileobj(src, out)
        labels = np.memmap(grouping / "labels.bin", label_dtype(record["groups"]), "r")
        if "Metadata/source_base.bin" in archive.namelist():
            data = archive.read("Metadata/source_base.bin")
            if len(data) != len(labels) * 4:
                raise ValueError("Invalid original face colors")
            base = np.frombuffer(data, "<u4")
            if base.max() >= len(record["groups"]) or any("parent" in record["groups"][i] for i in np.unique(base)):
                raise ValueError("Invalid original face color group")
            (grouping / "base.bin").write_bytes(data)
        if "Metadata/target_rgb.bin" in archive.NameToInfo:
            data = archive.read("Metadata/target_rgb.bin")
            if len(data) != len(labels) * 3:
                raise ValueError("Invalid target face colors")
            (grouping / "target.bin").write_bytes(data)
        else:
            (grouping / "target.bin").unlink(missing_ok=True)
        from gradient_paint import PaintReader
        reader = PaintReader(json.loads(archive.read("Metadata/project_settings.config")))
        codes = [paint_code(i) for i in record["mapping"]]
        total = len(labels)
        ranges = model_objects(record, total)
        if len(parts) > 1 and len(parts) != len(ranges):
            raise ValueError("Project components have changed in Studio")
        if total < 1 or (mesh / "rgb.bin").stat().st_size != total * 3:
            raise ValueError("Incomplete source colors in 3MF")
        # The external mesh uses mm and has its origin at the base. Keep triangle
        # order identical to both the embedded source IDs and the Studio paint.
        points, faces = [], []
        bounds_min = np.full(3, np.inf)
        bounds_max = np.full(3, -np.inf)
        count = [0, 0]
        with (
            (mesh / "vertices.bin").open("wb") as vertices,
            (mesh / "faces.bin").open("wb") as indices,
        ):

            def flush_points():
                if points:
                    data = np.asarray(points, dtype="<f4")
                    np.minimum(bounds_min, data.min(axis=0), out=bounds_min)
                    np.maximum(bounds_max, data.max(axis=0), out=bounds_max)
                    data.tofile(vertices)
                    points.clear()

            def flush_faces():
                if faces:
                    np.asarray(faces, dtype="<u4").tofile(indices)
                    faces.clear()

            def element(tag, a):
                nonlocal active
                if tag == "object":
                    active = a.get("id") == part_id
                elif active and tag == "vertex":
                    points.append((a["x"], a["y"], a["z"]))
                    count[0] += 1
                    if len(points) == 16384:
                        flush_points()
                elif active and tag == "triangle":
                    paint = reader.logical(a.get("paint_color"), a.get("pkpaint:source"), part_slots[part_id])
                    if paint in (None, "", "0"):
                        paint = default_paint
                    if count[1] >= total or paint != codes[labels[count[1]]]:
                        raise ValueError("Paint has changed in Studio")
                    corners = [int(a[k]) + vertex_offset for k in ("v1", "v2", "v3")]
                    if min(corners) < vertex_offset or max(corners) >= count[0]:
                        raise ValueError("Invalid part vertex index")
                    faces.append(corners)
                    count[1] += 1
                    if len(faces) == 16384:
                        flush_faces()

            for index, part in enumerate(parts):
                part_id = part.get("objectid")
                if part_id != str(index + 1) or part_id not in part_slots:
                    raise ValueError("Project components have changed in Studio")
                default_paint = paint_code(part_slots[part_id])
                vertex_offset, face_offset = count
                active = False
                parser = expat.ParserCreate()
                parser.StartElementHandler = element
                with archive.open(member(part)) as component:
                    parser.ParseFile(component)
                expected = ranges[index]["count"] if len(parts) > 1 else total
                if count[1] - face_offset != expected:
                    raise ValueError("Project component faces have changed in Studio")
            flush_points()
            flush_faces()
    height = float(bounds_max[2] - bounds_min[2])
    if count[1] != total or count[0] < 3 or not math.isfinite(height) or height <= 0:
        raise ValueError("Source colors and stored geometry do not match")
    indices = np.memmap(mesh / "faces.bin", "<u4", "r")
    labels = np.memmap(grouping / "labels.bin", label_dtype(record["groups"]), "r")
    groups = record["groups"]
    mapping = record["mapping"]
    if not record.get("assignmentTracking"):
        for row in groups:
            if "region" not in row and "modelObject" not in row:
                row["explicitGlobal"] = True
    if (
        indices.max() >= count[0]
        or labels.max() >= len(groups)
        or len(groups) != len(mapping)
    ):
        raise ValueError("Invalid color mapping in 3MF")
    write_json(
        mesh / "mesh.json",
        dict(
            name=record["name"],
            modelObjects=model_objects(record, total),
            faces=count[1],
            vertices=count[0],
            bounds=[*bounds_min.tolist(), *bounds_max.tolist()],
            height=round(height, 4),
            unitless=False,
            rawHeight=height,
        ),
    )
    selection_topology(mesh, np.memmap(mesh / "vertices.bin", "<f4", "r").reshape(-1, 3), indices.reshape(-1, 3))
    write_json(grouping / "groups.json", groups)
    stats = record.get("stats")
    if not stats:
        rgb = np.memmap(mesh / "rgb.bin", "u1", "r").reshape(-1, 3)
        present = np.zeros(1 << 24, dtype=bool)
        for start in range(0, len(rgb), 120000):
            r, g, b = rgb[start:start + 120000].astype(np.uint32).T
            present[(r << 16) | (g << 8) | b] = True
        stats = dict(source=int(present.sum()), colors=len(groups))
    write_json(grouping / "stats.json", stats)
    write_json(grouping / "restore.json", dict(mapping=mapping, limit=record["limit"], stats=stats, hasBase=(grouping / "base.bin").is_file(),
                                                 hasTarget=(grouping / "target.bin").is_file()))


def check_target(palette_dir, target, request, studio=None):
    source = read_json(palette_dir / "project.config")
    current = json.loads(config_bytes(target, studio))
    def signature(cfg, slot):
        colors = cfg.get("filament_colour", [])
        if type(slot) != int or not 1 <= slot <= len(colors):
            return None
        def at(key, default=""):
            items = cfg.get(key, [])
            return items[slot-1] if isinstance(items, list) and len(items) >= slot else default
        support = str(at("filament_is_support")).lower() in ("1", "true")
        mixed = str(at("filament_is_mixed")).lower() in ("1", "true")
        recipe = tuple((k, at(k)) for k in sorted(cfg) if k.startswith("filament_mixed_")) if mixed else ()
        return (colors[slot-1].upper(), at("filament_settings_id"), at("filament_type"), support, mixed, recipe)

    from gradient import chain_slot_ids, read_chains
    source_chains, target_chains = read_chains(source), read_chains(current)
    pending = set(read_json(request)["mapping"])
    checked = set()
    while pending:
        slot = pending.pop()
        checked.add(slot)
        if source_chains.get(slot) != target_chains.get(slot):
            raise ValueError(f"目标项目中的 {slot} 号多色渐变与预览不同。 / Sequential gradient {slot} differs in the destination project.")
        if slot in source_chains:
            pending.update(i for i in chain_slot_ids(source_chains[slot]) if i not in checked)
        expected = signature(source, slot)
        if expected is None or signature(current, slot) != expected:
            raise ValueError(f"当前项目的 {slot} 号耗材与预览不同，请在耗材来源中选择目标项目并重新核对。 / Filament {slot} differs. Choose the destination project’s palette and review the mapping.")
        if expected[4]:
            components = source["filament_mixed_components"][slot-1].split(",")
            pending.update(int(value) for value in components if int(value) not in checked)


def edited_colors(mesh, grouping, setting, palette_size):
    groups = read_json(grouping / "groups.json")
    choices = setting["mapping"]
    labels = np.memmap(grouping / "labels.bin", label_dtype(groups), "r")
    saved_base = grouping / "base.bin"
    base = np.fromfile(saved_base, "<u4") if saved_base.exists() else base_owners(groups, labels)
    target_file = grouping / "target.bin"
    target = (np.memmap(target_file, "u1", "r", shape=(len(labels), 3)) if target_file.exists()
              else target_rgb(groups, base))
    labels = apply_regions(mesh, groups, labels, setting.get("regions", []), base)
    if len(choices) != len(groups) or any(
        type(i) != int or not 1 <= i <= palette_size for i in choices
    ):
        raise ValueError("Every source color needs a valid project filament")
    if len(labels) * 12 != (mesh / "faces.bin").stat().st_size or labels.max() >= len(choices):
        raise ValueError("Face mapping does not match this mesh")
    return groups, labels, base, choices, target


def write_part(xml, part_id, obj, vertices, faces, owners, paint, center, scale, material="", gradients=None):
    start = obj["start"]
    end = start + obj["count"]
    if len(faces) != obj["count"]:
        used, local_indices = np.unique(faces[start:end].reshape(-1), return_inverse=True)
        points = vertices[used]
        triangles = local_indices.reshape(-1, 3)
    else:
        points, triangles = vertices, faces
    xml.write((f'<object id="{part_id}" type="model" name=' + quoteattr(obj["name"]) + material +
               '><mesh><vertices>\n').encode())
    for offset in range(0, len(points), 16000):
        batch = (points[offset:offset + 16000].astype(np.float64) - center) * scale
        xml.write("".join('<vertex x="%.9g" y="%.9g" z="%.9g"/>\n' % tuple(v) for v in batch.tolist()).encode())
    xml.write(b"</vertices><triangles>\n")
    for offset in range(0, len(triangles), 16000):
        rows = triangles[offset:offset + 16000].tolist()
        ids = owners[start + offset:start + offset + len(rows)].tolist()
        attributes = [paint[col] for col in ids]
        if gradients is not None:
            from gradient_paint import annotation
            for i, code in enumerate(gradients[start+offset:start+offset+len(rows)]):
                if code is not None:
                    old = attributes[i].split('"')[1] if attributes[i] else "0"
                    attributes[i] = f' paint_color="{code}"' + annotation(old, code).decode()
        xml.write("".join(f'<triangle v1="{a}" v2="{b}" v3="{c}"{attr}/>\n'
                          for (a, b, c), attr in zip(rows, attributes)).encode())
    xml.write(b"</triangles></mesh></object>")


def studio_color_group(palette):
    # Studio numbers distinct color strings, even for physically different
    # project spools with the same RGB. Use opaque encodings first, then
    # distinct alpha values if more than five spools share that exact RGB.
    occurrences = {}
    colors = []
    opaque = ("", "FF", "ff", "fF", "Ff")
    for row in palette:
        rgb = row["hex"][:7].upper()
        duplicate = occurrences.get(rgb, 0)
        alpha = opaque[duplicate] if duplicate < len(opaque) else f"{254 + len(opaque) - duplicate:02X}"
        colors.append(f'<m:color color="{rgb}{alpha}"/>')
        occurrences[rgb] = duplicate + 1
    return "".join(colors)


def gradient_print_config(config, setting, choices, model_only):
    """Only a standalone, explicitly selected fine export may change the layer grid."""
    if model_only or "gradientLayerHeight" not in setting:
        return config
    from gradient import paint_recipes
    if not set(choices).intersection(paint_recipes(config)):
        return config
    height = setting["gradientLayerHeight"]
    minima = config.get("min_layer_height", [])
    if (type(height) not in (int, float) or not isinstance(minima, list) or not minima
            or not 0 < height < float(config["layer_height"])
            or not all(0 < float(limit) <= height for limit in minima)):
        raise ValueError("精细渐变层高与当前打印配置不匹配。 / Invalid fine gradient layer height.")
    return dict(config, layer_height=str(height))


def export(mesh, grouping, palette_dir, request, dest, model_only=False):
    meta = read_json(mesh / "mesh.json")
    setting = read_json(request)
    config = read_json(palette_dir / "project.config")
    palette_rows = read_json(palette_dir / "palette.json")
    groups, labels, base, choices, target = edited_colors(mesh, grouping, setting, len(palette_rows))
    height = float(setting["height"])
    if not math.isfinite(height) or height <= 0 or height > 10000:
        raise ValueError("Invalid model height")
    v = np.memmap(mesh / "vertices.bin", "<f4", "r").reshape(-1, 3)
    f = np.memmap(mesh / "faces.bin", "<u4", "r").reshape(-1, 3)
    low, high = np.array(meta["bounds"]).reshape(2, 3)
    scale = height / (high[2] - low[2])
    center = (low + high) * 0.5
    center[2] = low[2]
    bed = np.array([[float(v) for v in p.split("x")] for p in config["printable_area"]])
    bed_mid = (bed.min(0) + bed.max(0)) * 0.5
    name = meta["name"]
    objects = model_objects(meta, len(f))
    from gradient_paint import compile_paint
    print_config = gradient_print_config(config, setting, choices, model_only)
    compiled, gradients = compile_paint(print_config, v, f, np.asarray(choices, dtype="u1")[labels],
                                        [dict(start=0, count=len(f), parts=objects)], scale=scale, bed_z=low[2],
                                        expand_palette=not model_only)
    if model_only and compiled is not config:
        raise ValueError("目标项目缺少逐层渐变所需的耗材配方。请导出完整 3MF 并在 Studio 打开。 / The target lacks the filaments required by this gradient. Export the full project 3MF and open it in Studio.")
    model_rows = {g["modelObject"]: row for row, g in enumerate(groups) if "modelObject" in g}
    def part_slot(obj):
        if obj["id"] in model_rows:
            return choices[model_rows[obj["id"]]]
        if len(objects) == 1:
            return choices[0]
        span = slice(obj["start"], obj["start"] + obj["count"])
        return choices[np.bincount(labels[span]).argmax()]

    def part_paint(obj):
        attributes = [f' paint_color="{paint_code(slot)}"' for slot in choices]
        if obj["id"] in model_rows:
            attributes[model_rows[obj["id"]]] = ""
        return attributes
    assembly_id = str(len(objects) + 1)
    core = "http://schemas.microsoft.com/3dmanufacturing/core/2015/02"
    bbl = "http://schemas.bambulab.com/package/2021"
    pro = "http://schemas.microsoft.com/3dmanufacturing/production/2015/06"
    transform = f"1 0 0 0 1 0 0 0 1 {bed_mid[0]:.8g} {bed_mid[1]:.8g} 0"
    settings = ET.Element("config")
    obj = ET.SubElement(settings, "object", id=assembly_id)

    def md(parent, key, value):
        ET.SubElement(parent, "metadata", key=key, value=str(value))

    md(obj, "name", name)
    md(obj, "extruder", part_slot(objects[0]))
    ET.SubElement(obj, "metadata", face_count=str(len(f)))
    for number, source in enumerate(objects, 1):
        part = ET.SubElement(obj, "part", id=str(number), subtype="normal_part")
        md(part, "name", source["name"])
        md(part, "extruder", part_slot(source))
    # Geometry is baked into model units; do not advertise an original source
    # re-load transform that would undo the scale or paint.
    plate = ET.SubElement(settings, "plate")
    md(plate, "plater_id", 1)
    md(plate, "plater_name", name)
    inst = ET.SubElement(plate, "model_instance")
    md(inst, "object_id", assembly_id)
    md(inst, "instance_id", 0)
    md(inst, "identify_id", 1)
    meta_xml = (
        '<metadata name="Application">BambuStudio-'
        + escape(str(config.get("version", "02.09.01.70")))
        + '</metadata><metadata name="BambuStudio:3mfVersion">1</metadata>'
    )
    materials = "http://schemas.microsoft.com/3dmanufacturing/material/2015/02"
    prefix = f'<?xml version="1.0" encoding="UTF-8"?><model unit="millimeter" xml:lang="en-US" xmlns="{core}" xmlns:BambuStudio="{bbl}" xmlns:p="{pro}" xmlns:m="{materials}">'
    parts = [f"3D/Objects/object_{n}.model" for n in range(1, len(objects) + 1)]
    components = "".join(f'<component p:path="/{path}" objectid="{n}"/>' for n, path in enumerate(parts, 1))
    model = (
        prefix
        + meta_xml
        + f'<resources><object id="{assembly_id}" type="model"><components>{components}</components></object></resources><build><item objectid="{assembly_id}" transform="'
        + transform
        + '" printable="1"/></build></model>'
    )
    rel = "http://schemas.openxmlformats.org/package/2006/relationships"

    def relations(paths):
        links = "".join(f'<Relationship Target="/{path}" Id="rel-{i}" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/>'
                        for i, path in enumerate(paths, 1))
        return f'<Relationships xmlns="{rel}">{links}</Relationships>'

    fd, tmp = tempfile.mkstemp(prefix=".color-match-", suffix=".3mf", dir=dest.parent)
    os.close(fd)
    try:
        with ZipFile(tmp, "w", ZIP_DEFLATED, compresslevel=3, allowZip64=True) as z:
            z.writestr(
                "[Content_Types].xml",
                '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/><Default Extension="config" ContentType="application/octet-stream"/><Default Extension="json" ContentType="application/json"/><Default Extension="bin" ContentType="application/octet-stream"/></Types>',
            )
            z.writestr("_rels/.rels", relations(["3D/3dmodel.model"]))
            if model_only:
                # Keep this a geometry import. Studio treats either settings config
                # as a project and would open a new workspace instead of adding it.
                with z.open("3D/3dmodel.model", "w", force_zip64=True) as xml:
                    colors = studio_color_group(palette_rows)
                    xml.write((prefix + f'<resources><m:colorgroup id="{assembly_id}">{colors}</m:colorgroup>').encode())
                    for n, source in enumerate(objects, 1):
                        material = f' pid="{assembly_id}" pindex="{part_slot(source) - 1}"'
                        write_part(xml, n, source, v, f, labels, part_paint(source), center, scale, material, gradients)
                    items = "".join(f'<item objectid="{n}"/>' for n in range(1, len(objects) + 1))
                    xml.write(f'</resources><build>{items}</build></model>'.encode())
            else:
                z.writestr("3D/_rels/3dmodel.model.rels", relations(parts))
                z.writestr("3D/3dmodel.model", model)
                for n, (source, path) in enumerate(zip(objects, parts), 1):
                    with z.open(path, "w", force_zip64=True) as xml:
                        xml.write((prefix + meta_xml + '<resources>').encode())
                        write_part(xml, n, source, v, f, labels, part_paint(source), center, scale, gradients=gradients)
                        xml.write(b"</resources><build/></model>")
            if not model_only:
                z.writestr(
                    "Metadata/model_settings.config",
                    ET.tostring(settings, encoding="utf-8", xml_declaration=True),
                )
                z.writestr(
                    "Metadata/project_settings.config",
                    (palette_dir / "project.config").read_bytes() if compiled is config
                    else json.dumps(compiled, ensure_ascii=False),
                )
                z.writestr(
                    "Metadata/color_match.json",
                    json.dumps(
                        dict(
                            version=2,
                            assignmentTracking=1,
                            studioObjectId=assembly_id,
                            modelObjects=objects,
                            name=name,
                            groups=groups,
                            limit=setting.get("limit", max(2, len(groups))),
                            mapping=choices,
                            stats=read_json(grouping / "stats.json") if (grouping / "stats.json").exists() else None,
                        ),
                        ensure_ascii=False,
                    ),
                )
                z.write(mesh / "rgb.bin", "Metadata/source_rgb.bin")
                z.writestr("Metadata/source_labels.bin", labels.tobytes())
                z.writestr("Metadata/target_rgb.bin", target.tobytes())
                if any("region" in row or "modelObject" in row for row in groups):
                    z.writestr("Metadata/source_base.bin", base.tobytes())
        with ZipFile(tmp) as z:
            if z.testzip():
                raise ValueError("3MF archive verification failed")
        os.replace(tmp, dest)
    finally:
        Path(tmp).unlink(missing_ok=True)


if __name__ == "__main__":
    action, *args = sys.argv[1:]
    if action == "group":
        group(Path(args[0]), Path(args[1]), int(args[2]), int(args[3]), float(args[4]))
        if len(args) == 7:
            retain_selections(Path(args[0]), Path(args[5]), Path(args[1]), read_json(Path(args[6])))
    elif action == "palette":
        palette(*map(Path, args))
    elif action == "mix":
        from mixing import run
        run(*map(Path, args))
    elif action == "device-palette":
        from device_palette import device_palette
        device_palette(*map(Path, args))
    elif action == "device-target":
        from device_palette import remap_to_project
        remap_to_project(*map(Path, args))
    elif action == "restore":
        restore(*map(Path, args))
    elif action == "check-target":
        check_target(*map(Path, args))
    elif action in ("export", "object"):
        export(*map(Path, args), model_only=action == "object")
    else:
        raise ValueError("Unknown operation")
