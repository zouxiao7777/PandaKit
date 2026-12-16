"""Plan all color assignments against one immutable project palette."""
import shutil

import numpy as np

from match import palette, read_json, write_json
from mixing import RecipePlan, RecipeSearch, add_kit, catalog, delta_e, lab, manual_recipe, recipe_weights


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
    table = catalog(studio)
    scope = "palette" if req.get("scope") == "palette" else "all"
    search = RecipeSearch(rows, table, scope) if allowed and rematch else None
    targets = req["targets"]
    goals = lab([target["hex"] for target in targets])
    slots = [row["id"] for row in rows if not row["support"] and not row.get("gradient") and (allowed or not row["mixed"])]
    slots.sort(key=lambda s: rows[s-1]["mixed"])  # Physical wins equal distances.
    slot_labs = lab([rows[s-1]["hex"] for s in slots]) if slots else None
    plan = RecipePlan(rows, table)

    def keep_slot(old):
        row = current_rows[old-1]
        if row.get("gradientOwner"):
            return keep_slot(row["gradientOwner"])
        if old in remap:
            return remap[old]
        gradient = row.get("gradient")
        budget = None
        if gradient and "chain" in gradient:
            chain = gradient["chain"]
            if chain.get("layerCoverage") or chain.get("rampVersion") in (5, 6):
                from gradient import chain_slot_ids
                budget = len(chain_slot_ids(chain))
            parts = [remap[s] for s in chain["slots"]]
            gradient = dict(gradient, chain=dict(chain, slots=parts, segments=[]))
            weights = []
        else:
            parts = [remap[int(v)] for v in row["components"].split(",")]
            weights = recipe_weights(row["ratios"], len(parts))
        slot = plan.assign(parts, weights, row["hex"], gradient, budget=budget)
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
        if (not isinstance(manual["slots"], list)
                or any(type(s) is not int or s not in remap for s in manual["slots"])):
            raise ValueError("请选择项目中的基料。 / Choose existing base filaments.")
        parts = [remap[s] for s in manual["slots"]]
        weights = manual["ratios"]
        color, _, gradient = manual_recipe(manual, parts, rows, table)
        mapping[i] = plan.assign(parts, weights, color, gradient)
        old = manual.get("replaceChain")
        if (mapping[i] != old and not rematch and saved_base.is_file()
                and type(old) is int and size < old <= len(current_rows)
                and (current_rows[old-1].get("gradient") or {}).get("chain")):
            previous = current_rows[old-1]["gradient"]["chain"]
            from gradient import chain_slot_ids
            owned = set(chain_slot_ids(previous))
            in_use = any(target.get("pinned", target.get("keep")) in owned
                         for j,target in enumerate(targets) if j != i)
            if not in_use:
                # The source workspace remains an undo snapshot. Only replace a
                # chain explicitly edited here, created after the immutable
                # project palette, and no longer used by any other target.
                plan = RecipePlan(rows, table)
                for row in current_rows[size:]:
                    if row["id"] not in owned:
                        keep_slot(row["id"])
                mapping[i] = plan.assign(parts, weights, color, gradient)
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
            new = plan.assign(*recipe[:3])
            if new is None:
                deferred.append(i)
            else:
                mapping[i] = new
    # At the slot limit, already awarded recipes are still usable by smaller areas.
    fixed = [(len(rows)+i, v[2]) for i, v in enumerate(plan.virtual, 1) if v[3] is None]
    if deferred and fixed:
        pool = np.vstack([slot_labs, lab([color for _, color in fixed])])
        available = slots + [slot for slot, _ in fixed]
        for i in deferred:
            mapping[i] = available[int(np.argmin(delta_e(goals[i], pool)))]

    config = base
    if plan.virtual:
        config = plan.config(base)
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
