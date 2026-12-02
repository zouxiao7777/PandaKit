"""Read installed Studio presets and add a physical slot to the matching palette."""
import json
from pathlib import Path
import re

from filament_names import color_catalog
from mix_config import expand, slot_value
from session_presets import export_session, profile_reader, profile_roots


def studio_catalog(cfg, studio):
    settings = Path.home() / "Library/Application Support/BambuStudio/BambuStudio.conf"
    try:
        folder = json.loads(settings.read_bytes())["app"].get("preset_folder") or "default"
    except (OSError, ValueError, KeyError):
        folder = "default"
    roots = profile_roots(studio, folder)
    profile = profile_reader(roots)
    fallback = f'{cfg.get("printer_model", "")} {slot_value(cfg, "nozzle_diameter", 0, "0.4")} nozzle'
    machines = [cfg.get("printer_settings_id") or fallback, fallback]
    for machine in dict.fromkeys(machines):
        try:
            printer = profile("machine", machine)
            break
        except ValueError:
            continue
    else:
        raise ValueError("找不到当前打印机预设 / Current printer preset unavailable")
    presets = {}
    for index, root in enumerate(roots):
        for path in sorted((root / "filament").glob("*.json")):
            if path.stem in presets:
                continue
            try:
                data = json.loads(path.read_bytes())
                if not data.get("name") or (index and data.get("instantiation") != "true"):
                    continue
                compatible = data.get("compatible_printers")
                if compatible and not any(m in compatible for m in machines):
                    continue
                full = profile("filament", data["name"])
                compatible = full.get("compatible_printers")
                if compatible and not any(m in compatible for m in machines):
                    continue
                if not compatible and full.get("compatible_printers_condition"):
                    continue
            except (OSError, ValueError, AttributeError):
                continue
            presets[data["name"]] = dict(name=data["name"], user=index == 0,
                vendor=slot_value(full, "filament_vendor", 0, "Generic"),
                material=slot_value(full, "filament_type", 0), id=full.get("filament_id", ""),
                default=slot_value(full, "default_filament_colour", 0, "#FFFFFF")[:7])
    colors = {}
    for entry in color_catalog(studio):
        values = entry.get("fila_color") or []
        if values and all(re.fullmatch(r"#[a-fA-F0-9]{6}(?:[a-fA-F0-9]{2})?", value) for value in values):
            colors.setdefault(entry.get("fila_id"), []).append(dict(
                name=entry.get("fila_color_name", {}), code=entry.get("fila_color_code", ""),
                colors=values, kind=entry.get("fila_color_type", "")))
    return dict(machine=machine, presets=list(presets.values()), colors=colors), folder, printer


def add_physical(cfg, rows, studio, out, request):
    catalog, folder, printer = studio_catalog(cfg, studio)
    preset = next((p for p in catalog["presets"] if p["name"] == request["preset"]), None)
    if not preset:
        raise ValueError("耗材预设已变化，请重新选择 / Select an available filament preset")
    colors = [request["hex"].upper()]
    if not re.fullmatch(r"#[0-9A-F]{6}", colors[0]):
        raise ValueError("Invalid filament color")
    chosen = None
    if request.get("code"):
        chosen = next((c for c in catalog["colors"].get(preset["id"], [])
                       if c["code"] == request["code"] and c["colors"][0][:7].upper() == colors[0]), None)
        if not chosen:
            raise ValueError("耗材色卡已变化 / Filament swatch is no longer available")
        colors = [color.upper() for color in chosen["colors"]]
    position = next((i for i, r in enumerate(rows) if r["mixed"]), len(rows))
    if sum(not r["mixed"] for r in rows) >= 32 or len(rows) >= 96:
        raise ValueError("工程已达耗材数量上限 / Project filament limit reached")
    snapshot = out / "add.studio-presets"
    snapshot.write_text(json.dumps(dict(folder=folder, presets=dict(machine=catalog["machine"],
        process=printer["default_print_profile"], filaments=[preset["name"]], filament_colors=colors[0]))))
    template = json.loads(export_session(snapshot, studio))
    slots = [(cfg, i, i) for i in range(len(rows))]
    slots.insert(position, (template, 0, None))
    result = expand(cfg, slots)
    result.setdefault("filament_multi_colour", result["filament_colour"].copy())[position] = " ".join(colors)
    color_types = result.setdefault("filament_colour_type", ["2"] * len(slots))
    color_types[position] = {"渐变色": "0", "多拼色": "1"}.get(chosen["kind"] if chosen else "", "2")
    for key in ("filament_color_name", "filament_colour_name"):
        if key in result:
            result[key][position] = ""
    remap = {r["id"]: r["id"] + (r["id"] > position) for r in rows}
    # Source recipes reference physical slots, including imported interleaved palettes.
    for row in rows:
        if row["mixed"] and row.get("components"):
            result["filament_mixed_components"][remap[row["id"]] - 1] = ",".join(
                str(remap[int(part)]) for part in row["components"].split(","))
    return result, remap, position + 1
