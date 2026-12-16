"""Adapt selected Studio objects to the common color workspace and back."""
import json
import shutil
from pathlib import Path
import sys
import uuid
from zipfile import ZipFile
from xml.etree import ElementTree as ET

import numpy as np

import match
import project
from mix_config import MIX_DEFAULTS, expand, slot_value


def record_paths(archive, obj, object_count, root_record):
    prefix = f'Metadata/PandaKit/objects/{obj["id"]}/'
    legacy_import = (obj["id"] == "2" and len(obj["parts"]) == 1 and obj["parts"][0]["id"] == "1"
                     and obj["parts"][0]["path"] == "3D/Objects/object_1.model")
    imported = root_record and (root_record.get("studioObjectId") == obj["id"]
                                or ("studioObjectId" not in root_record and legacy_import))
    if imported and prefix + "color_match.json" not in archive.NameToInfo:
        return "Metadata/", "Metadata/" if object_count == 1 else prefix
    return prefix, prefix


def part_identity(obj, index):
    if len(obj["parts"]) == 1:
        return obj["id"], obj["name"]
    part = obj["parts"][index]
    return f'{obj["id"]}:part:{part["component"]}', part["name"] or f'{obj["name"]} · {index + 1}'


def model_ranges(obj, record):
    if record is not None and "modelObjects" in record:
        try:
            return match.model_objects(record, obj["count"])
        except ValueError:
            return None
    ranges = []
    start = 0
    for index, part in enumerate(obj["parts"]):
        ident, name = part_identity(obj, index)
        ranges.append(dict(id=ident, name=name, start=start, count=part["leaves"]))
        start += part["leaves"]
    return ranges


def read_record(archive, prefix, record, obj, slots):
    if not record:
        return None
    groups, choices = record.get("groups"), record.get("mapping")
    if record.get("version") not in (1, 2) or not groups or len(groups) != len(choices or []):
        return None
    if record.get("geometry") and record["geometry"] != obj["geometry"]:
        return None
    ranges = model_ranges(obj, record)
    if not ranges:
        return None
    owners = {item["id"] for item in ranges}
    if any(("modelObject" in row and row["modelObject"] not in owners) or
           ("parent" in row and not 0 <= row["parent"] < len(groups)) for row in groups):
        return None
    try:
        labels = np.frombuffer(archive.read(prefix + "source_labels.bin"), match.label_dtype(groups))
        rgb = np.frombuffer(archive.read(prefix + "source_rgb.bin"), "u1").reshape(-1, 3)
        if (len(labels) != len(slots) or len(rgb) != len(slots) or labels.max() >= len(groups)
                or not np.array_equal(np.asarray(choices)[labels], slots)):
            return None
        key = prefix + "source_base.bin"
        if key in archive.NameToInfo:
            base = np.frombuffer(archive.read(key), "<u4")
            if len(base) != len(labels) or base.max() >= len(groups):
                return None
        else:
            base = match.base_owners(groups, labels)
        key = prefix + "target_rgb.bin"
        if key in archive.NameToInfo:
            target = np.frombuffer(archive.read(key), "u1").reshape(len(labels), 3)
        else:
            target = match.target_rgb(groups, base)
    except (ValueError, KeyError):
        return None
    if not record.get("assignmentTracking"):
        for row in groups:
            if "region" not in row and "modelObject" not in row:
                row["explicitGlobal"] = True
    return record, rgb, labels, base, target


def studio_colors(slots, explicit, palette):
    # Distinguish intentional Studio face paint from the object's inherited spool,
    # even when both currently render in exactly the same color.
    keys, labels = np.unique(slots.astype("u2") * 2 + explicit, return_inverse=True)
    mapping = (keys // 2).tolist()
    rows = [dict(hex=palette[slot - 1]["hex"]) for slot in mapping]
    for row, key in zip(rows, keys.tolist()):
        if key % 2:
            row["explicitGlobal"] = True
    colors = np.array([list(bytes.fromhex(row["hex"][1:])) for row in palette], dtype="u1")
    distinct = len({r["hex"] for r in rows})
    record = dict(groups=rows, mapping=mapping, limit=min(32, distinct), stats=dict(source=distinct, colors=distinct))
    rgb = colors[slots - 1]
    return record, rgb, labels.ravel(), labels.ravel(), rgb


def project_model_ids(objects, records):
    """Resolve colliding source IDs using the entire project, including unselected objects."""
    candidates = []
    for obj in objects:
        ranges = (records[obj["id"]] or {}).get("modelObjects", [])
        parts = [(part_identity(obj, i)[0], False) for i in range(len(obj["parts"]))]
        native = {ident for ident, _ in parts}
        embedded = [(r["id"], r["id"] not in native) for r in ranges if isinstance(r.get("id"), str)]
        candidates.extend((obj["id"], ident, external) for ident, external in embedded + parts)
    owners = {}
    for obj_id, ident, _ in candidates:
        owners.setdefault(ident, set()).add(obj_id)
    reserved = set(owners)
    result = {}
    for obj_id, ident, external in candidates:
        key = (obj_id, ident)
        if key in result:
            continue
        resolved = ident
        if external and len(owners[ident]) > 1:
            resolved = f'{obj_id}:source:{ident}'
            while resolved in reserved:
                resolved = "_" + resolved
            reserved.add(resolved)
        result[key] = resolved
    return result


def split_edge_neighbors(mesh, faces):
    """A painted subtriangle can meet an unsplit neighbor across half of an edge."""
    midpoints = np.fromfile(mesh / "midpoints.bin", "<u4").reshape(-1, 3)
    if not len(midpoints):
        return False
    mids = {(min(int(a), int(b)), max(int(a), int(b))): int(c) for a, b, c in midpoints}
    adjacent = np.memmap(mesh / "adjacent.bin", "<i4", "r")
    segments = {}
    for edge in np.flatnonzero(adjacent < 0).tolist():
        face, side = divmod(edge, 3)
        a, b = int(faces[face, side]), int(faces[face, (side + 1) % 3])
        pending = [(min(a, b), max(a, b))]
        while pending:
            lo, hi = pending.pop()
            mid = mids.get((lo, hi))
            if mid is None:
                segments.setdefault((lo, hi), []).append(edge)
            else:
                pending.extend([(min(lo, mid), max(lo, mid)), (min(mid, hi), max(mid, hi))])
    peers = set()
    for edges in segments.values():
        if len(edges) == 2:
            a, b = edges
            if a // 3 != b // 3:
                peers.update(((a, b // 3), (b, a // 3)))
    if peers:
        np.asarray(sorted(peers), dtype="<u4").tofile(mesh / "split-neighbors.bin")
    return bool(peers)


class WorkspaceRows:
    def __init__(self):
        self.groups = []
        self.mapping = []
        self.keys = {}
        self.order = []
        self.batches = set()

    def join(self, obj, record, ids):
        remap = []
        seen = {}
        rows = record["groups"]
        self.batches.add(record.get("batch"))
        for index, (row, slot) in enumerate(zip(rows, record["mapping"])):
            row = dict(row)
            if "modelObject" in row:
                row["modelObject"] = ids[row["modelObject"]]
            if "region" in row:
                # An arbitrary local selection may span several Studio objects.
                # Its persistent key rejoins the slices after a multi-object save.
                identity = row.get("studioRowKey", (obj["id"], index))
            else:
                identity = None
            attrs = {k: v for k, v in row.items() if k not in ("faces", "ratio", "parent", "region")}
            parent_signature = None
            if "parent" in row:
                parent = row["parent"]
                parent_attrs = {k: v for k, v in rows[parent].items() if k not in ("faces", "ratio")}
                parent_signature = (record["mapping"][parent], json.dumps(parent_attrs, sort_keys=True))
            key = (identity, slot, json.dumps(attrs, sort_keys=True), parent_signature)
            occurrence = seen.get(key, 0)
            seen[key] = occurrence + 1
            key = (key, occurrence)
            if key not in self.keys:
                self.keys[key] = len(self.groups)
                self.groups.append(row)
                self.mapping.append(slot)
                self.order.append(record["rowOrder"][index] if record.get("rowOrder") else index)
            remap.append(self.keys[key])
        for index, row in enumerate(rows):
            if "parent" in row:
                self.groups[remap[index]]["parent"] = remap[row["parent"]]
        return np.asarray(remap, dtype="<u4")

    def restore_order(self, labels, base):
        if len(self.batches) != 1 or None in self.batches:
            return labels, base
        order = sorted(range(len(self.groups)), key=self.order.__getitem__)
        remap = np.empty(len(order), "<u4")
        remap[order] = np.arange(len(order))
        self.groups = [self.groups[i] for i in order]
        self.mapping = [self.mapping[i] for i in order]
        for row in self.groups:
            if "parent" in row:
                row["parent"] = int(remap[row["parent"]])
        return remap[labels], remap[base]


def measure_groups(rows, labels, areas):
    counts = np.bincount(labels, minlength=len(rows))
    weights = np.bincount(labels, weights=areas, minlength=len(rows))
    total = weights.sum()
    for row, count, weight in zip(rows, counts, weights):
        row.update(faces=int(count), ratio=float(weight / total) if total else 0.)


def color_stats(rgb, groups):
    colors = rgb[:, 0].astype("u4") << 16 | rgb[:, 1].astype("u4") << 8 | rgb[:, 2]
    return dict(source=len(np.unique(colors)), colors=len({r["hex"] for r in groups if "parent" not in r}))


def prepare(source, object_id, mesh, grouping, palette):
    # Face labels belong to this exact archive, including the unselected objects.
    src = mesh / "source.3mf"
    shutil.copyfile(source, src)
    project.extract(src, object_id, mesh, regions=False)
    match.palette(src, palette)
    session = project.load(mesh / "session.json")
    selected = session["objects"]
    slots = np.memmap(mesh / "slots.bin", "u1", "r")
    explicit = np.memmap(mesh / "explicit.bin", "u1", "r")
    vertices = np.memmap(mesh / "vertices.bin", "<f4", "r").reshape(-1, 3)
    faces = np.memmap(mesh / "faces.bin", "<u4", "r").reshape(-1, 3)
    areas = match.triangle_areas(vertices, faces)
    match.selection_topology(mesh, vertices, faces, areas)
    rgb = np.memmap(mesh / "rgb.bin", "u1", "w+", shape=(len(slots), 3))
    labels, base = np.empty(len(slots), "<u4"), np.empty(len(slots), "<u4")
    palette_rows = project.load(palette / "palette.json")
    target = np.memmap(grouping / "target.bin", "u1", "w+", shape=(len(slots), 3))
    combined = WorkspaceRows()
    model_objects = []
    limits = []
    with ZipFile(src) as archive:
        objects, _ = project.catalog(archive)
        records = {}
        prefixes = {}
        root_key = "Metadata/color_match.json"
        root_record = json.loads(archive.read(root_key)) if root_key in archive.NameToInfo else None
        for obj in objects:
            ident = obj["id"]
            prefix, write_prefix = record_paths(archive, obj, len(objects), root_record)
            key = prefix + "color_match.json"
            if key == root_key:
                records[ident] = root_record
            else:
                records[ident] = json.loads(archive.read(key)) if key in archive.NameToInfo else None
            prefixes[ident] = prefix, write_prefix
        project_ids = project_model_ids(objects, records)
        for obj in selected:
            ident = obj["id"]
            span = slice(obj["start"], obj["start"] + obj["count"])
            prefix, obj["prefix"] = prefixes[ident]
            saved_record = records[ident]
            payload = read_record(archive, prefix, saved_record, obj, slots[span])
            record, pixels, local, original, target_pixels = payload or studio_colors(slots[span], explicit[span], palette_rows)
            if (payload is None and saved_record and "modelObjects" in saved_record
                    and saved_record.get("geometry", obj["geometry"]) == obj["geometry"]):
                # Studio may have repainted the geometry since the PandaKit save.
                # Valid source object boundaries still identify the same faces.
                ranges = model_ranges(obj, saved_record)
                if ranges:
                    record["modelObjects"] = ranges
            current = dict(object=obj["defaultSlot"], parts=[p["slot"] for p in obj["parts"]],
                           values=obj["extruderValues"])
            defaults = record.get("studioDefaults", current)
            if (len(defaults["parts"]) != len(current["parts"])
                    or any(type(slot) != int or not 1 <= slot <= len(palette_rows)
                           for slot in [defaults["object"], *defaults["parts"]])):
                defaults = current
            defaults.setdefault("values", current["values"])
            obj["studioDefaults"] = defaults
            ranges = model_ranges(obj, record)
            ids = {item["id"]: project_ids[(ident, item["id"])] for item in ranges}
            obj["ranges"] = [dict(item, publicId=ids[item["id"]]) for item in ranges]
            model_objects.extend(dict(item, id=ids[item["id"]], start=item["start"] + obj["start"]) for item in ranges)
            remap = combined.join(obj, record, ids)
            labels[span], base[span], rgb[span] = remap[local], remap[original], pixels
            target[span] = target_pixels
            limits.append(record.get("limit", 0))
    rgb.flush()
    target.flush()
    labels, base = combined.restore_order(labels, base)
    groups = combined.groups
    measure_groups(groups, labels, areas)
    labels.astype(match.label_dtype(groups)).tofile(grouping / "labels.bin")
    has_base = any("region" in row or "modelObject" in row for row in groups)
    if has_base:
        base.tofile(grouping / "base.bin")
    else:
        (grouping / "base.bin").unlink(missing_ok=True)
    info = project.load(mesh / "mesh.json")
    height = info["bounds"][5] - info["bounds"][2]
    name = "、".join(obj["name"] for obj in selected)
    print_parts = []
    for obj in selected:
        start = obj["start"]
        for part in obj["parts"]:
            print_parts.append(dict(object=obj["id"], start=start, count=part["leaves"]))
            start += part["leaves"]
    info.update(name=name, height=height, rawHeight=height, unitless=False, modelObjects=model_objects, printParts=print_parts,
                splitNeighbors=split_edge_neighbors(mesh, faces))
    project.dump(mesh / "mesh.json", info)
    stats = record.get("stats") if len(selected) == 1 else None
    stats = stats or color_stats(rgb, groups)
    project.dump(grouping / "stats.json", stats)
    project.dump(grouping / "groups.json", groups)
    project.dump(grouping / "restore.json", dict(mapping=combined.mapping, limit=max(limits), stats=stats, hasBase=has_base, hasTarget=True))
    if len(selected) == 1:
        session.update(object=selected[0], prefix=selected[0]["prefix"], geometry=selected[0]["geometry"])
    project.dump(mesh / "session.json", session)
    if project.fingerprint(source) != session["hash"]:
        project.fail("读取期间项目发生变化，请重新打开", "Project changed while loading. Reopen it")


def project_filaments(original, source, choices):
    """Resolve chosen slots and recipe dependencies without renumbering existing paint."""
    from gradient import (bridge_slots, chain_native_bands, chain_slot_ids, guard_slots, native_print_bands, read_chains, transition_count,
                          remap_chain, smooth_chain, write_chains)
    from mixing import (DEFAULT_STUDIO, catalog, chain_band_recipes, compact_chain_recipes,
                        recipe_identity, set_recipe)
    slots = [(original, i, i) for i in range(len(original["filament_colour"]))]
    resolved, visiting = {}, set()
    source_chains = read_chains(source)
    owners = {s: owner for owner, chain in source_chains.items() for s in chain_slot_ids(chain)}
    target_chains = read_chains(original)
    reserved = {s for chain in target_chains.values() for s in chain_slot_ids(chain)}
    def signature(cfg, i):
        color = slot_value(cfg, "filament_colour", i).upper()
        # Adding the first mixed slot materializes filament_multi_colour for every spool.
        # An ordinary physical spool still represents its original single color.
        colors = slot_value(cfg, "filament_multi_colour", i) or color
        return (color, slot_value(cfg, "filament_settings_id", i),
                slot_value(cfg, "filament_type", i), slot_value(cfg, "filament_ids", i),
                slot_value(cfg, "filament_is_support", i, "0"), colors.upper(),
                tuple(slot_value(cfg, key, i, default) for key, default in MIX_DEFAULTS.items()))
    donors = dict(source)
    donors["filament_mixed_components"] = list(source.get("filament_mixed_components", []))

    def count_mixed():
        return sum(str(slot_value(cfg, "filament_is_mixed", i, "0")).lower() in ("true", "1")
                   for cfg,i,_ in slots)

    def append(index, mixed, donor=donors):
        mixed_count = count_mixed()
        if (mixed and mixed_count >= 64) or (not mixed and len(slots) - mixed_count >= 32):
            raise ValueError("项目耗材数量已达上限 / Project filament limit reached")
        slots.append((donor, index, None))
        return len(slots)

    owner_requests = {owners[s] for s in choices if s in owners}
    def minimum_slots(chain):
        if chain.get("rampVersion") in (5, 6, 7):
            return transition_count(chain["slots"])
        if "curves" not in chain or chain.get("rampVersion") in (3, 4):
            return len(chain_slot_ids(dict(chain,copies=[])))
        return len({tuple(sorted(pair)) for pair in zip(chain["slots"],chain["slots"][1:]) if pair[0] != pair[1]})

    def matching_chain(owner,bases):
        chain = source_chains[owner]
        def identity(record, physical):
            return recipe_identity(physical, [], dict(chain=dict(record, slots=physical, layerCoverage=False),
                                                      perPart=record.get("perPart", False)))
        key = identity(chain,bases)
        extra_ids = {s for _,s in chain.get("coverage",[])} | {s for _,_,s in chain.get("midpoints",[])}
        extra_ids.update(s for _,_,_,s in chain.get("levels",[]))
        candidates = [record for record in target_chains.values() if identity(record,record["slots"]) == key]
        if chain.get("layerCoverage") or extra_ids.intersection(choices):
            candidates = [r for r in candidates if r.get("layerCoverage") or
                          (not chain.get("layerCoverage") and r == chain)]
        return next((r for r in candidates if r.get("layerCoverage") == chain.get("layerCoverage")),
                    next(iter(candidates),None))

    def resolve_chain(owner):
        chain = source_chains[owner]
        bases = [resolve(s) for s in chain["slots"]]
        owner_requests.discard(owner)
        candidate = matching_chain(owner,bases)
        if candidate is None and "curves" in chain and chain.get("rampVersion") not in (3, 4, 7):
            # Rebuild the representation for the destination's available slots.
            old_by_target = dict(zip(bases,chain["slots"]))
            color_for = lambda s: source["filament_colour"][old_by_target[s]-1]
            # Reserve the minimum for all other requested gradients first.
            free = 64-count_mixed()
            pending = sum(minimum_slots(source_chains[k]) for k in owner_requests)
            budget = min(free-pending,max(minimum_slots(chain),free//(len(owner_requests)+1)))
            if chain.get("rampVersion") in (5, 6):
                candidate = smooth_chain(dict(chain, slots=bases), budget)
                bands = list(chain_native_bands(candidate))
                recipes = list(chain_band_recipes(bands, color_for, catalog(DEFAULT_STUDIO), True))
                candidate["segments"] = list(range(len(slots)+1, len(slots)+1+len(recipes)))
            else:
                candidate, recipes = compact_chain_recipes(dict(chain,slots=bases),len(slots)+1,color_for,
                                                            catalog(DEFAULT_STUDIO),budget)
            base_rows = [(source,old_by_target[parts[0]]-1,None) for parts,_,_,_ in recipes]
            portable = expand(source,base_rows)
            for index,recipe in enumerate(recipes):
                set_recipe(portable,index,*recipe)
                append(index,True,portable)
        elif candidate is None:
            # Portable native recipes depend on pair order, not on the
            # destination's physical IDs. Keep their ranges and tangents.
            subset = dict(chain)
            subset.pop("copies",None)
            ids = dict(zip(chain["slots"],bases))
            for s in chain_slot_ids(subset):
                component_ids = map(int,source["filament_mixed_components"][s-1].split(","))
                donors["filament_mixed_components"][s-1] = ",".join(str(ids[v]) for v in component_ids)
                ids[s] = append(s-1,True)
            candidate = remap_chain(subset,ids)
        reserved.update(chain_slot_ids(candidate))
        target_chains[candidate["segments"][0]] = candidate
        # Restore a saved helper reference by position when the target's native
        # decomposition differs. Public paint and assignment rows use the owner.
        cuts, _ = native_print_bands(chain)
        target_cuts, target_ids = native_print_bands(candidate)
        midpoints = (np.array([0., *cuts]) + np.array([*cuts, 1.])) / 2
        indices = np.searchsorted(target_cuts, midpoints)
        for bank in [chain["segments"], *chain.get("copies", [])]:
            resolved.update((slot, target_ids[i]) for slot, i in zip(bank, indices))
        if chain.get("bridgeStops"):
            bridges = bridge_slots(candidate)
            for stop, slot in bridge_slots(chain).items():
                resolved[slot] = bridges.get(stop, bases[stop])
        if chain.get("guardedSegments"):
            guards = dict(guard_slots(candidate))
            for i, helpers in guard_slots(chain):
                target = guards.get(i)
                for k, slot in enumerate(helpers[1:], 1):
                    resolved[slot] = target[k] if target else resolved[helpers[0]]
        target_pure = dict(candidate.get("coverage",[]))
        for base,alias in chain.get("coverage",[]):
            resolved[alias] = target_pure.get(resolved[base], resolved[base])
        target_mid = {tuple(sorted((a,b))):s for a,b,s in candidate.get("midpoints",[])}
        if candidate.get("layerCoverage"):
            target_mid.update({tuple(sorted((a,b))):s for (a,b),s in
                               zip(((a,b) for a,b in zip(bases,bases[1:]) if a != b),candidate["segments"])})
        for a,b,s in chain.get("midpoints",[]):
            pair = tuple(sorted((resolved[a],resolved[b])))
            if pair in target_mid:
                resolved[s] = target_mid[pair]
        target_levels = {}
        for a,b,step,s in candidate.get("levels",[]):
            target_levels[a,b,step] = target_levels[b,a,8-step] = s
        for a,b,step,s in chain.get("levels",[]):
            level = target_levels.get((resolved[a],resolved[b],step))
            if level is not None:
                resolved[s] = level
            elif s in choices:
                raise ValueError("目标项目没有此渐变档位的可用混色槽。 / Mixed filament limit reached.")
        resolved[owner] = target_ids[0]

    def resolve(slot):
        if slot in resolved:
            return resolved[slot]
        if not 1 <= slot <= len(source["filament_colour"]) or slot in visiting:
            raise ValueError("Invalid mixed filament components")
        if slot in owners:
            resolve_chain(owners[slot])
            return resolved[slot]
        visiting.add(slot)
        index = slot - 1
        mixed = str(slot_value(source, "filament_is_mixed", index, "0")).lower() in ("true", "1")
        if mixed:
            parts = [resolve(int(value)) for value in source["filament_mixed_components"][index].split(",")]
            donors["filament_mixed_components"][index] = ",".join(map(str, parts))
        key = signature(donors, index)
        # Prefer the identical slot for projects with visually identical spools.
        if slot not in reserved and index < len(slots) and signature(slots[index][0], slots[index][1]) == key:
            chosen = slot
        else:
            chosen = next((n for n, (cfg, i, _) in enumerate(slots, 1)
                           if n not in reserved and signature(cfg, i) == key), None)
        if chosen is None:
            chosen = append(index, mixed)
        resolved[slot] = chosen
        visiting.remove(slot)
        return chosen
    if owner_requests:
        for slot in choices:
            if slot not in owners:
                resolve(slot)
        # Recipes already present in the open project cost no new slots.
        for owner in sorted(owner_requests):
            bases = [resolve(s) for s in source_chains[owner]["slots"]]
            if matching_chain(owner,bases) is not None:
                resolve_chain(owner)
    mapping = [resolve(slot) for slot in choices]
    mixed_used = any(str(slot_value(source, "filament_is_mixed", n-1, "0")).lower() in ("true", "1") for n in choices)
    if len(slots) == len(original["filament_colour"]):
        if mixed_used and str(original.get("enable_mixed_color_sublayer", "0")).lower() not in ("true", "1"):
            return mapping, dict(original, enable_mixed_color_sublayer="1")
        return mapping, None
    cfg = expand(original, slots)
    if target_chains:
        write_chains(cfg, target_chains)
    if mixed_used:
        cfg["enable_mixed_color_sublayer"] = "1"
    return mapping, cfg


def record_entries(objects, mesh, grouping, groups, mapping, labels, base, target, settings):
    """Store self-contained local labels and source layers for each Studio object."""
    entries = {}
    rgb = np.memmap(mesh / "rgb.bin", "u1", "r").reshape(-1, 3)
    areas = np.memmap(mesh / "area.bin", "<f4", "r")
    stats = project.load(grouping / "stats.json")
    batch = uuid.uuid4().hex
    for row in groups:
        if "region" in row and len(objects) > 1:
            row.setdefault("studioRowKey", uuid.uuid4().hex)
    for obj in objects:
        span = slice(obj["start"], obj["start"] + obj["count"])
        ids = {item["publicId"]: item["id"] for item in obj["ranges"]}
        ranges = [{k: item[k] for k in ("id", "name", "start", "count")} for item in obj["ranges"]]
        if len(objects) == 1:
            indices = list(range(len(groups)))
        else:
            needed = set(np.unique(labels[span]).tolist()) | set(np.unique(base[span]).tolist())
            needed.update(i for i, row in enumerate(groups) if row.get("modelObject") in ids)
            needed.update(groups[i]["parent"] for i in tuple(needed) if "parent" in groups[i])
            indices = sorted(needed)
        remap = np.full(len(groups), -1, np.int64)
        remap[indices] = np.arange(len(indices))
        rows = [dict(groups[i]) for i in indices]
        for row in rows:
            if "modelObject" in row:
                row["modelObject"] = ids[row["modelObject"]]
            if "parent" in row:
                row["parent"] = int(remap[row["parent"]])
        local = remap[labels[span]].astype(match.label_dtype(rows))
        local_base = remap[base[span]].astype("<u4")
        measure_groups(rows, local, areas[span])
        record = dict(version=2, assignmentTracking=1, geometry=obj["geometry"], name=obj["name"],
                      studioDefaults=obj["studioDefaults"], modelObjects=ranges, groups=rows, mapping=[mapping[i] for i in indices],
                      limit=settings.get("limit", 0), stats=stats if len(objects) == 1 else color_stats(rgb[span], rows),
                      batch=batch, rowOrder=indices)
        prefix = obj["prefix"]
        if prefix == "Metadata/":
            record["studioObjectId"] = obj["id"]
        entries[prefix + "color_match.json"] = json.dumps(record, ensure_ascii=False)
        entries[prefix + "source_rgb.bin"] = rgb[span].tobytes()
        entries[prefix + "target_rgb.bin"] = target[span].tobytes()
        entries[prefix + "source_labels.bin"] = local.tobytes()
        has_base = any("region" in row or "modelObject" in row for row in rows)
        entries[prefix + "source_base.bin"] = local_base.tobytes() if has_base else None
    return entries


def model_extruders(objects, groups, mapping):
    """Resolve model rows to Studio extruders where a complete physical part agrees."""
    models = {row["modelObject"]: slot for row, slot in zip(groups, mapping) if "modelObject" in row}
    updates = {}
    for obj in objects:
        defaults = obj["studioDefaults"]
        end = 0
        range_index = 0
        ranges = obj["ranges"]
        slots = []
        active = []
        for index, part in enumerate(obj["parts"]):
            start, end = end, end + part["leaves"]
            while ranges[range_index]["start"] + ranges[range_index]["count"] <= start:
                range_index += 1
            owners = set()
            index_in_part = range_index
            while index_in_part < len(ranges) and ranges[index_in_part]["start"] < end:
                owners.add(models.get(ranges[index_in_part]["publicId"]))
                index_in_part += 1
            slot = next(iter(owners)) if len(owners) == 1 else None
            active.append(slot is not None)
            slots.append(slot or defaults["parts"][index])
        # Studio may use the same settings entry for repeated references to a part.
        # Divergent material choices must remain in the independent face paint.
        by_part = {}
        for part, slot in zip(obj["parts"], slots):
            by_part.setdefault(part["metadataId"] or part["id"], set()).add(slot)
        for i, part in enumerate(obj["parts"]):
            if len(by_part[part["metadataId"] or part["id"]]) > 1:
                slots[i], active[i] = defaults["parts"][i], False
        whole = all(active) and len(set(slots)) == 1
        default = slots[0] if whole else defaults["object"]
        updates[obj["id"]] = dict(object=default, parts=slots, active=active, allActive=whole, defaults=defaults)
    return updates


def save(src, mesh, grouping, palette, request, destination, *, copy=False):
    if copy:
        if destination.resolve() == src.resolve() or (destination.exists() and src.exists() and destination.samefile(src)):
            project.fail("请给项目副本选择新的文件名", "Choose a new filename for the copy")
        src = mesh / "source.3mf"
    receipt = {}

    def write(checked, temp):
        session = project.load(mesh / "session.json")
        settings = project.load(request)
        source = project.load(palette / "project.config")
        groups, labels, base, choices, target = match.edited_colors(mesh, grouping, settings, len(source["filament_colour"]))
        original = json.loads(match.config_bytes(checked))
        mapping, config = project_filaments(original, source, choices)
        paint = np.array(mapping, dtype="u1")[labels]
        entries = record_entries(session["objects"], mesh, grouping, groups, mapping, labels, base, target, settings)
        record_path = session["objects"][0]["prefix"] + "color_match.json"
        receipt.update(path=record_path, batch=json.loads(entries[record_path])["batch"])
        # Studio projects often declare only model, rels and png in their OPC manifest.
        # Declare the newly embedded editor records without changing existing overrides.
        with ZipFile(checked) as archive:
            types = ET.fromstring(archive.read("[Content_Types].xml"))
        present = {node.get("Extension", "").lower() for node in types.findall("{*}Default")}
        ns = "http://schemas.openxmlformats.org/package/2006/content-types"
        for ext, mime in (("json", "application/json"), ("bin", "application/octet-stream")):
            if ext not in present:
                ET.SubElement(types, "{%s}Default" % ns, Extension=ext, ContentType=mime)
        if not {"json", "bin"} <= present:
            entries["[Content_Types].xml"] = ET.tostring(types, encoding="utf-8", xml_declaration=True)
        extruders = model_extruders(session["objects"], groups, mapping)
        project.write_edited(checked, temp, mesh, paint=paint, entries=entries, extruders=extruders, paint_config=config)
    project.apply(src, mesh, request, destination, writer=write)
    project.dump(mesh / "reload.json", receipt)


if __name__ == "__main__":
    command, source, *args = sys.argv[1:]
    if command == "prepare":
        prepare(Path(source), args[0], *map(Path, args[1:]))
    elif command in ("save", "save-copy"):
        save(Path(source), *map(Path, args), copy=command == "save-copy")
    else:
        raise ValueError("Unknown object workspace command")
