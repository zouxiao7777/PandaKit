"""Plan all color assignments against one immutable project palette."""
import shutil

import numpy as np

from match import palette, read_json, write_json
from mix_config import expand, slot_value
from mixing import RecipeSearch, add_kit, catalog, check, delta_e, lab, predictions, set_recipe


def palette_items(config, out, studio, old_rows, remap):
    path = out / "project.config"
    write_json(path, config)
    palette(path, out, studio)
    items = read_json(out / "palette.json")
    for old in old_rows:
        new = items[remap[old["id"]] - 1]
        for key in ("tray", "name", "colorName"):
            if key in old:
                new[key] = old[key]
    return items


def recipe_identity(slots, ratios):
    return tuple(sorted(zip(slots, ratios)))


def match_objects(source, out, studio, current, current_rows, req):
    # Automatic slots are appended to the baseline. Rebuild from that exact config
    # on every pass, so disabling mixing also restores the original slicer settings.
    saved_base = source / "auto-base.config"
    base = read_json(saved_base) if saved_base.exists() else current
    size = len(base["filament_colour"])
    baseline_rows = current_rows[:size]
    remap = {r["id"]: r["id"] for r in baseline_rows}
    kit_added = False
    if req.get("kit"):
        base, remap, kit_added = add_kit(base, baseline_rows, studio, out)
    physical = req.get("physical")
    if physical:
        from filament_catalog import add_physical
        base, remap, new_slot = add_physical(base, baseline_rows, studio, out, physical)
    expanded = kit_added or bool(physical)
    rows = palette_items(base, out, studio, baseline_rows, remap) if expanded else baseline_rows
    allowed = req["enabled"]
    rematch = req.get("rematch", not (req.get("kit") or req.get("manual") or physical))
    table = catalog(studio) if allowed and (rematch or req.get("manual")) else {}
    scope = "palette" if req.get("scope") == "palette" else "all"
    search = RecipeSearch(rows, table, scope) if allowed and rematch else None
    targets = req["targets"]
    goals = lab([target["hex"] for target in targets])
    slots = [row["id"] for row in rows if not row["support"] and (allowed or not row["mixed"])]
    slots.sort(key=lambda s: rows[s-1]["mixed"])  # Physical wins equal distances.
    slot_labs = lab([rows[s-1]["hex"] for s in slots]) if slots else None
    capacity = min(64 - sum(r["mixed"] for r in rows), 96 - len(rows))
    virtual = []
    known = {}
    for row in rows:
        if not row["mixed"] or str(slot_value(base, "filament_mixed_gradient", row["id"]-1, "0")).lower() in ("1", "true"):
            continue
        try:
            parts = [int(v) for v in row["components"].split(",")]
            weights = [round(100*float(v), 4) for v in row["ratios"].split(",")]
        except (KeyError, ValueError):
            continue
        known.setdefault(recipe_identity(parts, weights), row["id"])

    def assign_recipe(parts, weights, color):
        key = recipe_identity(parts, weights)
        if key not in known:
            if len(virtual) >= capacity:
                return None
            virtual.append((parts, weights, color))
            known[key] = len(rows) + len(virtual)
        return known[key]

    def keep_slot(old):
        if old in remap:
            return remap[old]
        row = current_rows[old-1]
        parts = [remap[int(v)] for v in row["components"].split(",")]
        weights = [round(100*float(v)) for v in row["ratios"].split(",")]
        slot = assign_recipe(parts, weights, row["hex"])
        if slot is None:
            raise ValueError("项目已达混色数量上限。 / Mixed filament limit reached.")
        return slot

    # Adding bases, choosing a slot or editing one recipe keeps the other recipes
    # available in the picker, even if currently unassigned.
    if allowed and not rematch:
        for row in current_rows[size:]:
            keep_slot(row["id"])

    mapping = [0] * len(targets)
    locked = [False] * len(targets)
    manual = req.get("manual")
    if physical:
        mapping[physical["index"]] = new_slot
        locked[physical["index"]] = True
    if manual and allowed:
        i = manual["index"]
        parts = [remap[s] for s in manual["slots"]]
        weights = manual["ratios"]
        check(parts, weights, rows)
        (color, _), = predictions([(parts, weights)], rows, table)
        mapping[i] = assign_recipe(parts, weights, color)
        if mapping[i] is None:
            raise ValueError("项目已达混色数量上限。 / Mixed filament limit reached.")
        locked[i] = True
    for i, target in enumerate(targets):
        if locked[i] or ("pinned" not in target and "keep" not in target):
            continue
        old = target.get("pinned", target.get("keep"))
        if old == 0:  # Explicitly cleared row.
            locked[i] = True
        elif 1 <= old <= len(current_rows) and (allowed or target.get("protect") or not current_rows[old-1]["mixed"]):
            mapping[i] = keep_slot(old)
            locked[i] = True

    deferred = []
    for i in sorted(range(len(targets)), key=lambda n: -targets[n].get("area", 0)):
        if locked[i] or not slots or (allowed and not rematch):
            continue
        distances = delta_e(goals[i], slot_labs)
        best = int(np.argmin(distances))
        mapping[i] = slots[best]
        if search is None or distances[best] < 1e-10 or targets[i].get("area", 1) == 0:
            continue
        recipe = search.closest(goals[i])
        if recipe and recipe[4] < distances[best] - 1e-10:
            new = assign_recipe(*recipe[:3])
            if new is None:
                deferred.append(i)
            else:
                mapping[i] = new
    # At the slot limit, already awarded recipes are still usable by smaller areas.
    if deferred and virtual:
        pool = np.vstack([slot_labs, lab([v[2] for v in virtual])])
        available = slots + list(range(len(rows)+1, len(rows)+len(virtual)+1))
        for i in deferred:
            mapping[i] = available[int(np.argmin(delta_e(goals[i], pool)))]

    config = base
    if virtual:
        donors = [(base, i, i) for i in range(len(rows))]
        donors.extend((base, parts[0]-1, None) for parts, _, _ in virtual)
        config = expand(base, donors)
        for i, (parts, weights, color) in enumerate(virtual, len(rows)):
            set_recipe(config, i, parts, weights, color)
    elif any(s and rows[s-1]["mixed"] for s in mapping):
        config = dict(base, enable_mixed_color_sublayer="1")
    derived = config != base
    edited_index = (manual or physical or {}).get("index")
    pinned = [hold and (i == edited_index or "pinned" in target)
              for i, (hold, target) in enumerate(zip(locked, targets))]
    reply = dict(mapping=mapping, pinned=pinned, scope=scope, derived=derived, kitAdded=kit_added,
                 filamentAdded=bool(physical), changed=config != current or expanded or (derived != saved_base.exists()))
    if reply["changed"]:
        updated = palette_items(config, out, studio, rows, {r["id"]: r["id"] for r in rows})
        for r in updated[len(rows):]:
            r["automaticMix"] = True
        write_json(out / "palette.json", updated)
        if derived:
            write_json(out / "auto-base.config", base)
        snapshot = source / "printer.studio-presets"
        if snapshot.is_file():
            shutil.copyfile(snapshot, out / snapshot.name)
        reply["items"] = updated
    write_json(out / "mix.json", reply)
