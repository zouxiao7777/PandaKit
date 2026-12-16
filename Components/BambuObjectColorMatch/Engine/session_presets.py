"""Expand the initiating Studio session's published selections with its installed presets."""
import json
import csv
from pathlib import Path
import re
import subprocess
import tempfile
from collections import Counter


def restore_nozzle_rack(config, racks):
    record = racks.get(config.get("printer_model")) if isinstance(racks, dict) else None
    if not isinstance(record, str) or not record:
        return
    capacities = [int(v) for v in config.get("extruder_max_nozzle_count", [])]
    extruders = [ext.split("|") for ext in record.split(",")]
    if [len(ext) for ext in extruders] != capacities:
        return
    diameters, flows, positions, counts, stats, types = [], [], [], [], [], []
    offset = 0
    for ext in extruders:
        inventory = Counter()
        for index, token in enumerate(ext):
            if not token.strip():
                continue
            match = re.fullmatch(r"(\d+(?:\.\d+)?) (Standard|High Flow|TPU285|TPU High Flow|E3D High Flow)", token.strip())
            if not match:
                return
            diameter, flow = match.groups()
            diameters.append(diameter)
            flows.append(flow)
            positions.append(str(offset+index))
            inventory[flow] += 1
        offset += len(ext)
        counts.append(str(sum(inventory.values())))
        stats.append("|".join(f"{name}#{qty}" for name,qty in inventory.items()))
        types.append(next(iter(inventory)) if len(inventory)==1 else "Hybrid")
    config.update(extruder_nozzle_count=counts, extruder_nozzle_diameter=diameters,
                  extruder_nozzle_volume_type=flows, extruder_nozzle_slot=positions,
                  extruder_nozzle_stats_new=stats, nozzle_volume_type=types)


def component(value):
    if not isinstance(value, str) or not value or value in (".", "..") or Path(value).name != value:
        raise ValueError("Invalid Studio preset name")
    return value


def profile_roots(studio, folder):
    support = Path.home() / "Library/Application Support/BambuStudio"
    return [support / "user" / component(folder), *sorted((support / "system").glob("*/")),
            *sorted((studio / "Contents/Resources/profiles").glob("*/"))]


def profile_reader(catalogs):
    resolved = {}

    def profile(kind, name, chain=()):
        filename = component(name.replace("/", " ")) + ".json"
        key = kind, name
        if key in resolved:
            return resolved[key]
        if key in chain:
            raise ValueError(f"Circular Studio preset inheritance: {name}")
        file = next((p for root in catalogs if (p := root / kind / filename).is_file()), None)
        if not file:
            raise ValueError(f"找不到 Studio 预设 / Missing Studio preset: {name}")
        data = json.loads(file.read_bytes())
        parents = ([data["inherits"]] if data.get("inherits") else []) + data.get("include", [])
        settings = {}
        for parent in parents:
            settings.update(profile(kind, parent, (*chain, key)))
        settings.update(data)
        for field in ("inherits", "include"):
            settings.pop(field, None)
        resolved[key] = settings
        return settings

    return profile


def export_session(source, studio):
    snapshot = json.loads(source.read_bytes())
    presets = snapshot["presets"]
    names = presets["filaments"]
    colors = presets["filament_colors"].split(",")
    if not isinstance(names, list) or not 1 <= len(names) == len(colors) <= 128 or any(
        not re.fullmatch(r"#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?", color) for color in colors
    ):
        raise ValueError("Studio 耗材列表尚未就绪 / Incomplete Studio filament list")
    support = Path.home() / "Library/Application Support/BambuStudio"
    profile = profile_reader(profile_roots(studio, snapshot.get("folder") or "default"))

    # Let Studio assemble the printer, process and multi-extruder filament vectors
    # exactly as for its CLI export. Keep CLI side files inside this private folder.
    with tempfile.TemporaryDirectory() as scratch:
        root = Path(scratch)
        def write(kind, name, index):
            data = dict(profile(kind, name), type=kind, instantiation="true")
            path = root / f"{index}.json"
            path.write_text(json.dumps(data))
            return str(path)
        settings = [write(kind, presets[field], kind) for kind, field in (("machine", "machine"), ("process", "process"))]
        filaments = [write("filament", name, i) for i, name in enumerate(names)]
        output = root / "project.config"
        command = [str(studio / "Contents/MacOS/BambuStudio"), "--datadir", str(root / "data"),
                   "--load-settings", ";".join(settings),
                   "--load-filaments", ";".join(filaments), "--export-settings", str(output)]
        subprocess.run(command, cwd=root, check=True, stdout=subprocess.DEVNULL, timeout=30)
        config = json.loads(output.read_bytes())
    if config.get("filament_settings_id") != names or not config.get("printable_area"):
        raise ValueError("Studio 返回的预设与项目不符 / Studio preset selections changed")
    config["filament_colour"] = colors
    racks = snapshot.get("nozzle_slots")
    if racks is None and not config.get("extruder_nozzle_slot"):
        # Older session snapshots predate capture of Studio's per-machine nozzle inventory.
        try:
            racks = json.loads((support / "BambuStudio.conf").read_bytes()).get("nozzle_slots")
        except (ValueError, OSError):
            pass
    restore_nozzle_rack(config, racks)
    for key in ("filament_color_names", "filament_colour_names"):
        stored = presets.get(key)
        values = stored.split(",") if isinstance(stored, str) else stored
        if isinstance(values, list) and len(values) == len(colors):
            config["filament_colour_name"] = values
            break
    for stored, field in (("filament_multi_colors", "filament_multi_colour"),
                          ("filament_color_types", "filament_colour_type")):
        if stored in presets:
            config[field] = presets[stored].split(",")
    for key, separator in (("filament_is_mixed", ","), ("filament_mixed_components", "|"),
                           ("filament_mixed_gradient", ","),
                           ("filament_mixed_gradient_per_part", ","), ("filament_mixed_gradient_range", "|"),
                           ("filament_mixed_sublayer_ratios", "|"), ("flush_volumes_matrix", "|"),
                           ("flush_volumes_vector", "|")):
        if key in presets:
            config[key] = presets[key].split(separator)
    if "filament_mixed_gradient_curve" in presets:
        raw = presets["filament_mixed_gradient_curve"]
        curves = next(csv.reader([raw], delimiter=";", escapechar="\\"), [])
        if len(curves) != len(colors):
            # Older Studio snapshots joined slots and anchors using the same pipe.
            # PresetBundle clears single-anchor remnants and uses the saved linear range.
            curves = raw.split("|")
        config["filament_mixed_gradient_curve"] = [
            curve if "|" in curve else "" for curve in (curves + [""] * len(colors))[:len(colors)]]
    return json.dumps(config).encode()
