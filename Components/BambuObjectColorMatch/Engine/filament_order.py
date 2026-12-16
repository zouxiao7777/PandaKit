"""Keep Studio's physical slots before mixed slots when an object imports new bases."""
from functools import lru_cache
import json
from xml.etree import ElementTree as ET

from mix_config import expand

FILAMENT_OPTIONS = {"extruder", "support_filament", "support_interface_filament",
                    "wall_filament", "solid_infill_filament", "sparse_infill_filament"}
RANGES = "Metadata/layer_config_ranges.xml"
CUSTOM_GCODE = "Metadata/custom_gcode_per_layer.xml"
SETTINGS = "Metadata/model_settings.config"


class FilamentOrder:
    def __init__(self, config):
        flags = config.get("filament_is_mixed", []) if config else []
        self.order = sorted(range(len(flags)), key=lambda i: str(flags[i]).lower() in ("1", "true"))
        self.ids = {old+1: new for new, old in enumerate(self.order, 1) if old+1 != new}
        self.config = config
        self.coverage_replacements = {}
        if self.ids:
            from gradient import coverage_leaf, paint_recipes
            for owner, chain in paint_recipes(config).items():
                for base in set(chain["slots"]):
                    self.coverage_replacements[coverage_leaf(base, owner)] = coverage_leaf(self.slot(base), self.slot(owner))
            self.config = expand(config, [(config, i, i) for i in self.order])
            parts = self.config["filament_mixed_components"]
            for i, value in enumerate(parts):
                if value:
                    parts[i] = ",".join(self.slot(v) for v in value.split(","))
            for key in FILAMENT_OPTIONS.intersection(self.config):
                self.config[key] = self.slot(self.config[key])
            for key in ("first_layer_print_sequence", "other_layers_print_sequence"):
                if key in self.config:
                    self.config[key] = self.sequence(key, self.config[key], self.config)
        self.paint = lru_cache(maxsize=16384)(self.remap_paint)

    def slot(self, value):
        if type(value) is not int and not (isinstance(value, str) and value.strip().isdigit()):
            return value
        new = self.ids.get(int(value))
        return type(value)(new) if new is not None else value

    def sequence(self, key, values, settings):
        if key == "first_layer_print_sequence":
            return [self.slot(v) for v in values]
        count = int(settings.get("other_layers_print_sequence_nums", 0))
        if count and len(values) % count == 0 and len(values) // count > 2:
            stride = len(values) // count
            return [self.slot(v) if i % stride >= 2 else v for i, v in enumerate(values)]
        return values

    def needs(self, path):
        return bool(self.ids) and (path.endswith((".model", "/color_match.json")) or path in (SETTINGS, RANGES, CUSTOM_GCODE))

    def remap_paint(self, raw):
        import project
        if not raw:
            return raw
        source = raw.decode()
        events = project.tokens(source)
        if self.coverage_replacements and any(marker in source for marker in self.coverage_replacements):
            # Check complete subtrees so adjacent ordinary paints never form a
            # false ownership marker across their serialized boundary.
            cursor = len(source)
            tokens = iter(events)
            def visit():
                nonlocal cursor
                end = cursor
                count, value = next(tokens)
                if not count:
                    cursor -= len(project.leaf_code(value))
                    return project.leaf_code(self.slot(value))
                cursor -= 1
                children = [visit() for _ in range(count + 1)]
                marker = self.coverage_replacements.get(source[cursor:end])
                return marker or "".join(reversed(children)) + source[end-1]
            return visit().encode()
        if not any(count == 0 and value in self.ids for count, value in events):
            return raw
        return "".join(format((value << 2) | count, "X") if count else project.leaf_code(self.slot(value))
                       for count, value in reversed(events)).encode()

    def member(self, path, data):
        if not self.needs(path):
            return data
        if path.endswith(".model"):
            import project
            import gradient_paint
            def remap(line):
                raw = line[0]
                paint = project.PAINT.search(raw)
                if not paint:
                    return raw
                new = self.paint(paint[1])
                marker = gradient_paint.SOURCE.search(raw)
                if marker:
                    stored = gradient_paint.annotation(self.paint(marker[1]).decode(), new.decode())
                    raw = raw.replace(gradient_paint.NS, b"")
                    raw = gradient_paint.SOURCE.sub(lambda _: stored, raw)
                return project.PAINT.sub(lambda _: b' paint_color="' + new + b'"', raw)
            return project.TRIANGLE.sub(remap, data)
        if path.endswith("/color_match.json"):
            record = json.loads(data)
            record["mapping"] = [self.slot(v) for v in record["mapping"]]
            defaults = record.get("studioDefaults")
            if defaults:
                defaults["object"] = self.slot(defaults["object"])
                defaults["parts"] = [self.slot(v) for v in defaults["parts"]]
                if "values" in defaults:
                    values = defaults["values"]
                    values["object"] = self.slot(values["object"])
                    values["parts"] = {k: self.slot(v) for k, v in values["parts"].items()}
            for group in record.get("groups", []):
                locked = group.get("lockedMaterial")
                if locked and "id" in locked:
                    locked["id"] = self.slot(locked["id"])
                    if locked.get("components"):
                        locked["components"] = ",".join(self.slot(v) for v in locked["components"].split(","))
                    chain = (locked.get("gradient") or {}).get("chain")
                    if chain:
                        from gradient import chain_slot_ids, remap_chain
                        ids = {s: self.slot(s) for s in chain["slots"] + chain_slot_ids(chain)}
                        locked["gradient"]["chain"] = remap_chain(chain, ids)
            return json.dumps(record, ensure_ascii=False)
        tree = ET.fromstring(data)
        changed = False
        for node in tree.iter():
            if node.tag == "metadata" and node.get("key") in FILAMENT_OPTIONS:
                key = "value"
            elif path == CUSTOM_GCODE and node.tag == "layer" and (node.get("type") == "2" or node.get("gcode") == "tool_change"):
                key = "extruder"
            elif path == RANGES and node.tag == "option" and node.get("opt_key") in FILAMENT_OPTIONS:
                value = self.slot(node.text)
                if value != node.text:
                    node.text, changed = value, True
                continue
            else:
                continue
            value = self.slot(node.get(key))
            if value != node.get(key):
                node.set(key, value)
                changed = True
        for plate in tree.findall("plate"):
            fields = {n.get("key"): n.get("value") for n in plate.findall("metadata")}
            for n in plate.findall("metadata"):
                key = n.get("key")
                if key in ("first_layer_print_sequence", "other_layers_print_sequence"):
                    value = " ".join(self.sequence(key, fields[key].split(), fields))
                elif key in ("filament_map", "filament_volume_map") and isinstance(self.config.get(key), list):
                    old = fields[key].split()
                    if not old:
                        continue
                    # Each plate may override its existing spool settings. New slots inherit
                    # the donor's project setting; all old plate overrides travel with the spool.
                    value = " ".join(old[i] if i < len(old) else str(self.config[key][new])
                                     for new, i in enumerate(self.order))
                else:
                    continue
                if value != fields[key]:
                    n.set("value", value)
                    changed = True
        return ET.tostring(tree, encoding="utf-8", xml_declaration=True) if changed else data
