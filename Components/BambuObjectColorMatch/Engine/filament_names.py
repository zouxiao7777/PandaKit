"""Look up a spool in Studio's installed material color catalog."""
import json
from pathlib import Path
import re


def color_catalog(studio=None):
    relative = Path("BBL/filament/filaments_color_codes.json")
    locations = (Path.home() / "Library/Application Support/BambuStudio/system",
                 (studio or Path("/Applications/BambuStudio.app")) / "Contents/Resources/profiles")
    for root in locations:
        try:
            entries = json.loads((root / relative).read_bytes())["data"]
            if isinstance(entries, list):
                return [row for row in entries if isinstance(row, dict)]
        except (OSError, ValueError, KeyError, TypeError):
            continue
    return []


def registered_name(entries, filament_id, preset, colors, product_code=None):
    def rgba(value):
        value = value.upper().lstrip("#") if isinstance(value, str) else ""
        if re.fullmatch(r"[A-F0-9]{6}", value):
            return value + "FF"
        return value if re.fullmatch(r"[A-F0-9]{8}", value) else None

    colors = [rgba(c) for c in colors]
    if not colors or None in colors:
        return {}
    material = preset.partition(" @")[0].removeprefix("Bambu ").casefold()
    matches = []
    for row in entries:
        if filament_id:
            if row.get("fila_id") != filament_id:
                continue
        elif not preset.startswith("Bambu ") or str(row.get("fila_type", "")).casefold() != material:
            continue
        if [rgba(c) for c in row.get("fila_color", [])] == colors:
            matches.append(row)
    if product_code:
        specific = [r for r in matches if product_code in (r.get("fila_color_code"), r.get("color_code"))]
        if specific:
            matches = specific
    names = [r.get("fila_color_name") for r in matches]
    if names and isinstance(names[0], dict) and all(n == names[0] for n in names):
        return {k: v for k, v in names[0].items() if k in ("en", "zh") and isinstance(v, str) and v}
    return {}


def named_color(value):
    if isinstance(value, str):
        return value.strip()
    if isinstance(value, dict):
        return {k: v.strip() for k, v in value.items() if k in ("en", "zh") and isinstance(v, str) and v.strip()}
    return ""

def add_project_names(rows, cfg, studio=None):
    def slot(key, i, default=None):
        values = cfg.get(key)
        return values[i] if isinstance(values, list) and i < len(values) else default

    catalog = color_catalog(studio)
    for i, row in enumerate(rows):
        name = (named_color(slot("filament_colour_name", i)) or
                named_color(slot("filament_color_name", i)))
        if not name and not row["mixed"]:
            multi = slot("filament_multi_colour", i)
            components = multi.split() if isinstance(multi, str) else []
            colors = components if len(components) > 1 else [cfg["filament_colour"][i]]
            name = registered_name(catalog, slot("filament_ids", i), row["name"], colors)
        if name:
            row["colorName"] = name
