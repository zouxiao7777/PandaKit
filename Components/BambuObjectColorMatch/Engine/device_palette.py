"""Translate the selected printer's fresh status report into a project palette."""
from functools import lru_cache
import json
from studio_paths import resources, support_dir
from pathlib import Path
import re



def loaded_slots(report):
    ams = report["ams"]
    mask = int(str(ams.get("tray_exist_bits", "0")), 16)
    slots = []

    def add(label, tray):
        color = tray.get("tray_color", "")
        if tray.get("tray_type") and re.fullmatch(r"[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?", color):
            slots.append((label, tray, "#" + color[:6].upper()))

    for unit in sorted(ams["ams"], key=lambda u: int(u["id"])):
        uid = int(unit["id"])
        for tray in sorted(unit.get("tray", []), key=lambda t: int(t["id"])):
            sid = int(tray["id"])
            kind = int(str(unit.get("info", "1")), 16) & 15
            if kind == 5 and 0 <= sid < 4:
                label, bit = f"Q{sid+1}", 24 + sid
            elif kind in (6, 7) and 0 <= sid < 9:
                label, bit = f"{sid+1}", (28 if kind == 6 else 37) + sid
            elif kind in (0, 1, 2, 3) and 0 <= uid <= 3 and 0 <= sid < 4:
                label, bit = f"{chr(65 + uid)}{sid+1}", uid * 4 + sid
            elif 128 <= uid <= 135 and sid == 0:
                label, bit = f"HT-{chr(65 + uid - 128)}", 16 + uid - 128
            else:
                continue
            if mask & (1 << bit):
                add(label, tray)
    external = report.get("virtual", [])
    for index, tray in enumerate(external if isinstance(external, list) else [external]):
        add(f"Ext {index+1}", tray)
    if not slots:
        raise ValueError("设备没有报告带颜色和材料的已装料槽位。 / No loaded slots with a registered material and color.")
    return slots


def device_palette(report_file, device_file, studio, out):
    from match import palette
    report = json.loads(report_file.read_bytes())
    device = json.loads(device_file.read_bytes())
    slots = loaded_slots(report)
    system = support_dir() / "system/BBL"
    bundled = resources(studio) / "profiles/BBL"
    roots = [system, bundled]

    @lru_cache(None)
    def read(kind, name):
        from session_presets import component
        filename = component(name.replace("/", " ")) + ".json"
        path = next((p for root in roots if (p := root / kind / filename).is_file()), None)
        return json.loads(path.read_bytes()) if path else {}

    manifest = next(p for root in roots if (p := root.with_suffix(".json")).exists())
    catalog = json.loads(manifest.read_bytes())
    model = device.get("model", "")
    models = [m["name"] for m in catalog["machine_model_list"]
              if model.casefold() in {m["name"].casefold(), m["name"].removeprefix("Bambu Lab ").casefold(),
                                      str(read("machine", m["name"]).get("model_id", "")).casefold()} and model]
    if len(models) != 1:
        raise ValueError("无法匹配设备的机型预设 / No matching printer profile: " + model)
    diameter = str(report.get("nozzle") or "0.4")
    machine = f"{models[0]} {diameter} nozzle"
    process = read("machine", machine).get("default_print_profile")
    if not process:
        raise ValueError("缺少设备喷嘴预设 / Missing nozzle profile: " + machine)

    def filament_id(profile):
        seen = set()
        while profile:
            if profile.get("filament_id"):
                return profile["filament_id"]
            parent = profile.get("inherits")
            if not parent or parent in seen:
                break
            seen.add(parent)
            profile = read("filament", parent)
        return ""

    candidates = []
    for entry in catalog["filament_list"]:
        name = entry["name"]
        data = read("filament", name)
        if machine in data.get("compatible_printers", []):
            candidates.append((name, filament_id(data)))
    names = []
    for label, tray, _ in slots:
        fid = tray.get("tray_info_idx")
        name = next((n for n, code in candidates if code and code == fid), None)
        if not name:
            name = next((n for n, _ in candidates if n.split(" @")[0].casefold() ==
                         ("Generic " + tray["tray_type"]).casefold()), None)
        if not name:
            raise ValueError(f"{label} · {tray['tray_type']} 缺少兼容耗材预设 / Missing compatible filament profile")
        names.append(name)
    snapshot = out / "printer.studio-presets"
    snapshot.write_text(json.dumps(dict(presets=dict(machine=machine, process=process, filaments=names,
                                       filament_colors=",".join(color for _, _, color in slots)))))
    palette(snapshot, out, studio)
    path = out / "palette.json"
    rows = json.loads(path.read_bytes())
    from filament_names import color_catalog, named_color, registered_name
    catalog_rows = color_catalog(studio)
    for row, (label, tray, _) in zip(rows, slots):
        explicit = named_color(tray.get("tray_color_name"))
        components = tray.get("cols")
        colors = components if isinstance(components, list) and len(components) > 1 else [tray["tray_color"]]
        name = explicit or registered_name(catalog_rows, tray.get("tray_info_idx"), row["name"], colors,
                                           tray.get("tray_id_name"))
        row.pop("colorName", None)
        if name:
            row["colorName"] = name
        row["name"] = label + " · " + (tray.get("tray_sub_brands") or tray["tray_type"])
        row["tray"] = label
    path.write_text(json.dumps(rows, ensure_ascii=False), encoding='utf-8')


def remap_to_project(source, target, request):
    """Paint IDs refer to project positions, which can differ from physical tray order."""
    src, dst = (json.loads((d / "project.config").read_bytes()) for d in (source, target))
    def slots(cfg):
        from gradient import read_chains, read_gradient
        from mixing import recipe_identity, recipe_weights
        def at(key, i, default=""):
            values = cfg.get(key, [])
            return values[i] if i < len(values) else default
        physical = [(color[:7].upper(), at("filament_settings_id", i),
                     str(at("filament_is_support", i, "0")).lower() in ("1", "true"))
                    for i, color in enumerate(cfg["filament_colour"])]
        chains = read_chains(cfg)
        segments = {}
        for owner, chain in chains.items():
            bases = [physical[s-1] for s in chain["slots"]]
            key = recipe_identity(bases, [], dict(chain=dict(chain, slots=bases, layerCoverage=False), perPart=chain.get("perPart", False)))
            if chain.get("layerCoverage"):
                pairs = zip(chain["slots"], chain["slots"][1:])
                for (a,b),s in zip((p for p in pairs if p[0] != p[1]), chain["segments"]):
                    segments[s] = (key,"half",tuple(sorted((physical[a-1],physical[b-1]))))
            else:
                for bank in [chain["segments"], *chain.get("copies", [])]:
                    segments.update({s:(key,"band",i) for i,s in enumerate(bank)})
            for base,alias in chain.get("coverage",[]):
                segments[alias] = (key,"pure",physical[base-1])
            for a,b,s in chain.get("midpoints",[]):
                segments[s] = (key,"half",tuple(sorted((physical[a-1],physical[b-1]))))
            for a,b,step,s in chain.get("levels",[]):
                parts = tuple(sorted(((physical[a-1],8-step),(physical[b-1],step))))
                segments[s] = (key,"level",parts)
            segments[owner] = (key,"owner")
        result = []
        for i, identity in enumerate(physical):
            if i+1 in segments:
                result.append(segments[i+1])
                continue
            if str(at("filament_is_mixed", i, "0")).lower() not in ("1", "true"):
                result.append(identity)
                continue
            try:
                ids = [int(v) for v in at("filament_mixed_components", i).split(",")]
                ratios = recipe_weights(at("filament_mixed_sublayer_ratios", i), len(ids))
                if not all(1 <= s <= len(physical) for s in ids):
                    raise ValueError
                bases = [physical[s-1] for s in ids]
                result.append((identity, recipe_identity(bases, ratios, read_gradient(cfg, i))))
            except ValueError:
                result.append(None)
        return result
    origin, destination = slots(src), slots(dst)
    settings = json.loads(request.read_bytes())
    mapped = []
    for slot in settings["mapping"]:
        if not 1 <= slot <= len(origin) or origin[slot-1] is None or origin[slot-1] not in destination:
            raise ValueError("目标项目缺少所选设备耗材。请在 Studio 同步耗材后刷新。 / Sync the selected filaments to the project in Studio and refresh.")
        mapped.append(slot if slot <= len(destination) and destination[slot-1] == origin[slot-1]
                      else destination.index(origin[slot-1]) + 1)
    settings["mapping"] = mapped
    request.write_text(json.dumps(settings))
