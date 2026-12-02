"""Create fixed-ratio Bambu Studio mixed filaments in a private working palette."""
from bisect import bisect_right
from collections import defaultdict
from itertools import combinations
import json
from studio_paths import default_studio, helper, resources, support_dir
from pathlib import Path
import re
import subprocess
import numpy as np

from filament_names import color_catalog
from mix_config import MIX_DEFAULTS, expand, slot_value

DEFAULT_STUDIO = default_studio()


def family(cfg, i):
    material = slot_value(cfg, "filament_type", i)
    multi = str(slot_value(cfg, "filament_multi_colour", i))
    if (not material or len(re.findall(r"#[0-9a-fA-F]{6}", multi)) > 1
            or any(str(slot_value(cfg, k, i, "0")).lower() in ("true", "1")
                            for k in ("filament_is_mixed", "filament_is_support", "filament_soluble"))):
        return ""
    nozzle = slot_value(cfg, "filament_diameter_map", i, slot_value(cfg, "nozzle_diameter", 0))
    return "|".join(map(str, (material, nozzle, slot_value(cfg,"filament_diameter",i,"1.75"))))


def annotate(rows, cfg):
    for i, row in enumerate(rows):
        row["mixFamily"] = family(cfg, i)
        material = {"GFA20":"PLA Palette", "GFA00":"PLA Basic"}.get(slot_value(cfg,"filament_ids",i))
        if not material and not slot_value(cfg,"filament_ids",i):
            preset = slot_value(cfg,"filament_settings_id",i).split(" @")[0]
            material = {"Bambu PLA Palette":"PLA Palette","Bambu PLA Basic":"PLA Basic"}.get(preset)
        row["mixCatalogMaterial"] = material or ""
        if row["mixed"]:
            row["components"] = slot_value(cfg, "filament_mixed_components", i)
            row["ratios"] = slot_value(cfg, "filament_mixed_sublayer_ratios", i)


def catalog(studio):
    path = resources(studio) / "filament_mixing/standard_color_recipes.json"
    if not path.exists():
        return {}
    result = {}
    for row in json.loads(path.read_bytes())["entries"]:
        key = tuple(sorted((c["rgb"].upper(), w) for c,w in zip(row["components"],row["ratios"])))
        result[row["material"],key] = (row["measured_rgb"].upper(), row.get("source","interpolated"), row["measured_lab"])
    return result


def rgb(hexes):
    return np.array([[int(h[i:i+2],16) for i in (1,3,5)] for h in hexes], dtype=float)


def interpolated_color(parts, anchors):
    """Studio uses linear Lab interpolation for pairs and three nearest anchors for triples."""
    ratios = tuple(w for _, w in parts)
    if len(ratios) == 2:
        xs = [key[0] for key, _ in anchors]
        i = max(0, min(bisect_right(xs, ratios[0]) - 1, len(xs) - 2))
        t = (ratios[0] - xs[i]) / (xs[i+1] - xs[i])
        value = (1-t) * anchors[i][1] + t * anchors[i+1][1]
    else:
        near = sorted((((key[0]-ratios[0])**2 + (key[1]-ratios[1])**2, value)
                       for key, value in anchors), key=lambda pair: pair[0])[:3]
        value = np.average([v for _, v in near], axis=0, weights=[1/d for d, _ in near])
    light, a, b = value
    y = (light+16)/116
    xyz = np.array([y+a/500, y, y-b/200])
    xyz = np.where(xyz**3 > 216/24389, xyz**3, (116*xyz-16)/(24389/27)) * [.95047, 1, 1.08883]
    linear = np.clip(xyz @ [[3.2406,-.9689,.0557], [-1.5372,1.8758,-.2040], [-.4986,.0415,1.057]], 0, 1)
    srgb = np.where(linear <= .0031308, 12.92*linear, 1.055*linear**(1/2.4)-.055)
    return "#" + "".join(f"{int(c*255+.5):02X}" for c in srgb)


def predictions(recipes, rows, table):
    lines, missing, output = [], [], []
    anchors = defaultdict(list)
    for (material, parts), (_, _, measured_lab) in table.items():
        anchors[material, tuple(h for h, _ in parts)].append((tuple(w for _, w in parts), np.array(measured_lab)))
    for values in anchors.values():
        values.sort(key=lambda v: v[0])
    for i,(slots, ratios) in enumerate(recipes):
        parts = [(rows[s-1]["hex"],w) for s,w in zip(slots,ratios)]
        materials = {rows[s-1]["mixCatalogMaterial"] for s in slots}
        material = next(iter(materials)) if len(materials) == 1 else ""
        ordered = tuple(sorted(parts))
        known = table.get((material, ordered))
        if known is None:
            nearby = anchors.get((material, tuple(h for h, _ in ordered)), ())
            if len(nearby) >= 2:
                known = interpolated_color(ordered, nearby), "interpolated"
        output.append(known[:2] if known else None)
        if known is None:
            if len(parts)==2:
                parts.append(("#000000",0))
            lines.append(" ".join(f"{h[1:]} {w}" for h,w in parts))
            missing.append(i)
    if lines:
        binary = helper("color-mixer")
        proc = subprocess.run([str(binary)],input="\n".join(lines)+"\n",text=True,capture_output=True,check=True)
        for i,h in zip(missing,proc.stdout.splitlines(), strict=True):
            output[i] = (h,"predicted")
    return output


def check(slots, ratios, rows):
    if (not isinstance(slots,list) or len(slots) not in (2,3) or any(type(s)!=int or not 1<=s<=len(rows) for s in slots)
            or len(set(slots))!=len(slots) or not isinstance(ratios,list) or len(ratios)!=len(slots)
            or any(type(w)!=int or w<10 for w in ratios) or sum(ratios)!=100):
        raise ValueError("请选择两或三种不同的基料，每种至少 10%，合计 100%。 / Choose 2–3 distinct filaments, each ≥10%, totaling 100%.")
    families = {rows[s-1]["mixFamily"] for s in slots}
    if "" in families or len(families)!=1:
        raise ValueError("基料须为相同材料类型和口径的非支撑实体耗材。 / Incompatible base filaments.")


def lab(hexes):
    """Studio's D65 sRGB to CIELAB conversion for recipe lookup."""
    srgb = rgb(hexes) / 255
    linear = np.where(srgb <= .04045, srgb / 12.92, ((srgb + .055) / 1.055) ** 2.4)
    xyz = linear @ np.array([[.4124564, .2126729, .0193339],
                             [.3575761, .7151522, .1191920],
                             [.1804375, .0721750, .9503041]]) / [.95047, 1., 1.08883]
    x, y, z = np.where(xyz > 216/24389, np.cbrt(xyz), (24389/27 * xyz + 16) / 116).T
    return np.column_stack((116*y - 16, 500*(x-y), 200*(y-z)))


class RecipeSearch:
    def __init__(self, rows, table, scope):
        self.rows, self.table, self.scope = rows, table, scope
        self.families = {}
        calibrated = {}
        for row in rows:
            family = row["mixFamily"]
            if not family:
                continue
            self.families.setdefault(family, {}).setdefault(row["hex"], row["id"])
            material = row["mixCatalogMaterial"]
            calibrated.setdefault((family, material), {}).setdefault(row["hex"], row["id"])
        self.swatches = {}
        for (_, material), colors in calibrated.items():
            if scope == "palette" and material != "PLA Palette":
                continue
            for (series, components), swatch in table.items():
                if series == material and all(h in colors for h, _ in components):
                    recipe = tuple(sorted((colors[h], w) for h, w in components))
                    self.swatches[recipe] = swatch
        self.labs = lab([r["hex"] for r in rows])
        self.cache = {}

    def closest(self, goal):
        distances = ((self.labs - goal)**2).sum(axis=1)
        pools = tuple(tuple(sorted(sorted(colors.values(), key=lambda i: distances[i-1])[:8]))
                      for colors in self.families.values()) if self.scope == "all" else ()
        if pools not in self.cache:
            candidates = set(self.swatches)
            for pool in pools:
                for a, b in combinations(pool, 2):
                    for w in range(20, 81, 5):
                        candidates.add(((a,w), (b,100-w)))
                for a, b, c in combinations(pool, 3):
                    for x in range(20, 61, 5):
                        for y in range(20, 81-x, 5):
                            candidates.add(((a,x), (b,y), (c,100-x-y)))
            keys = sorted(candidates, key=lambda k: (k not in self.swatches, len(k), k))
            recipes = [(list(s), list(w)) for s,w in (zip(*key) for key in keys)]
            if not keys:
                return None
            colors = predictions(recipes, self.rows, self.table)
            labs = lab([h for h, _ in colors])
            for i, key in enumerate(keys):
                if key in self.swatches:
                    labs[i] = self.swatches[key][2]
            self.cache[pools] = recipes, colors, labs
        recipes, colors, labs = self.cache[pools]
        errors = ((labs - goal)**2).sum(axis=1)
        i = int(errors.argmin())
        return (*recipes[i], *colors[i], float(errors[i]))


def recommend(target, rows, table, scope="all"):
    candidate = RecipeSearch(rows, table, scope).closest(lab([target])[0])
    if candidate is not None:
        return candidate[:4]
    if scope == "palette":
        raise ValueError("当前基料未组成官方 PLA Palette 色卡配方，请先引入五基色。 / Load the PLA Palette kit.")
    raise ValueError("请添加至少两种颜色不同的同类基料，或引入 PLA Palette 五基色。 / Add two compatible base colors or load the PLA Palette kit.")


def set_recipe(cfg, index, slots, ratios, color):
    for key, default in MIX_DEFAULTS.items():
        cfg[key][index] = default
    cfg["filament_is_mixed"][index] = "1"
    cfg["filament_mixed_components"][index] = ",".join(map(str, slots))
    cfg["filament_mixed_sublayer_ratios"][index] = ",".join(f"{w/100:.4f}" for w in ratios)
    cfg["filament_colour"][index] = color
    cfg.setdefault("filament_multi_colour", cfg["filament_colour"].copy())[index] = color
    for key in ("filament_colour_name", "filament_color_name"):
        if key in cfg:
            cfg[key][index] = ""
    cfg["enable_mixed_color_sublayer"] = "1"


def kit_template(cfg, studio, out):
    from session_presets import export_session
    roots = [support_dir() / "system/BBL",resources(studio) / "profiles/BBL"]
    machine = cfg.get("printer_settings_id","")
    diameter = slot_value(cfg,"nozzle_diameter",0,"0.4")
    fallback = f'{cfg.get("printer_model","")} {diameter} nozzle'
    for candidate in dict.fromkeys((machine,fallback)):
        if Path(candidate).name!=candidate:
            continue
        for root in roots:
            machine_file=root/"machine"/(candidate+".json")
            if not machine_file.is_file():
                continue
            process=json.loads(machine_file.read_bytes()).get("default_print_profile")
            for path in sorted((root/"filament").glob("Bambu PLA Palette @BBL *.json")):
                profile=json.loads(path.read_bytes())
                if process and candidate in profile.get("compatible_printers",[]):
                    snapshot=out/"kit.studio-presets"
                    snapshot.write_text(json.dumps({"presets":{"machine":candidate,"process":process,"filaments":[profile["name"]],"filament_colors":"#FFFFFF"}}))
                    return json.loads(export_session(snapshot,studio))
    raise ValueError("Studio 未安装与此机型、喷嘴匹配的 PLA Palette 预设。 / No compatible PLA Palette preset installed.")


def add_kit(cfg, rows, studio, out):
    palette_colors = {r["fila_color_name"]["en"]:r["fila_color"][0][:7].upper() for r in color_catalog(studio)
                      if r.get("fila_id")=="GFA20" and r.get("fila_color")}
    keys=("Cyan","Magenta","Yellow","Key","White")
    if not all(k in palette_colors for k in keys):
        raise ValueError("Studio 缺少 PLA Palette 五基色色卡。 / Missing PLA Palette catalog.")
    supplied={r["hex"] for i,r in enumerate(rows) if not r["mixed"] and slot_value(cfg,"filament_ids",i)=="GFA20"}
    missing=[palette_colors[k] for k in keys if palette_colors[k] not in supplied]
    size=len(rows)
    first_mix=next((i for i,r in enumerate(rows) if r["mixed"]),size)
    remap={i+1:i+1+(len(missing) if i>=first_mix else 0) for i in range(size)}
    if not missing:
        return cfg,remap,False
    if first_mix+len(missing)>32 or size+len(missing)>96:
        raise ValueError("工程已达 Studio 基料数量上限。 / Physical filament limit reached.")
    template=kit_template(cfg,studio,out)
    slots=[(cfg,i,i) for i in range(size)]
    slots[first_mix:first_mix]=[(template,0,None)]*len(missing)
    result=expand(cfg,slots)
    result.setdefault("filament_multi_colour",result["filament_colour"].copy())
    for i,h in enumerate(missing,first_mix):
        result["filament_colour"][i]=h
        result["filament_multi_colour"][i]=h
        for key in ("filament_colour_name","filament_color_name"):
            if key in result: result[key][i]=""
    return result,remap,True


def run(source, request, out, studio=DEFAULT_STUDIO):
    from match import palette
    req=json.loads(request.read_bytes())
    cfg=json.loads((source/"project.config").read_bytes())
    rows=json.loads((source/"palette.json").read_bytes())
    annotate(rows,cfg)
    op=req["op"]
    if op == "batch":
        from auto_mix import match_objects
        match_objects(source, out, studio, cfg, rows, req)
        return
    remap={i+1:i+1 for i in range(len(rows))}
    if op=="kit":
        cfg,remap,changed=add_kit(cfg,rows,studio,out)
        reply=dict(changed=changed,remap=remap)
    else:
        table=catalog(studio)
        if op=="auto":
            slots,ratios,h,method=recommend(req["target"],rows,table,req.get("scope","all"))
        else:
            slots,ratios=req["slots"],req["ratios"]
            check(slots,ratios,rows)
            (h,method),=predictions([(slots,ratios)],rows,table)
        reply=dict(slots=slots,ratios=ratios,hex=h,method=method)
        if op=="create":
            comp=",".join(map(str,slots))
            for i,r in enumerate(rows):
                if r["mixed"] and r["components"]==comp and str(slot_value(cfg,"filament_mixed_gradient",i,"0")) in ("0","False"):
                    weights=[float(v) for v in r["ratios"].split(",") if v]
                    if len(weights)==len(ratios) and all(abs(a-b/100)<1e-5 for a,b in zip(weights,ratios)):
                        reply["slot"]=i+1
                        break
            if "slot" not in reply:
                if sum(r["mixed"] for r in rows)>=64 or len(rows)>=96:
                    raise ValueError("工程已达 Studio 混色数量上限。 / Mixed filament limit reached.")
                cfg=expand(cfg,[(cfg,i,i) for i in range(len(rows))]+[(cfg,slots[0]-1,None)])
                set_recipe(cfg, -1, slots, ratios, h)
                reply.update(slot=len(rows)+1, changed=True, remap=remap)
            elif str(cfg.get("enable_mixed_color_sublayer","0")).lower() not in ("1","true"):
                cfg["enable_mixed_color_sublayer"]="1"
                reply.update(changed=True, remap=remap)
        elif op not in ("preview","auto"):
            raise ValueError("Unknown mix operation")
    if reply.get("changed"):
        config=out/"project.config"
        config.write_text(json.dumps(cfg,ensure_ascii=False), encoding='utf-8')
        palette(config,out,studio)
        updated=json.loads((out/"palette.json").read_bytes())
        for old,row in enumerate(rows,1):
            updated[remap[old]-1].update({k:v for k,v in row.items() if k in ("tray","name","colorName")})
        (out/"palette.json").write_text(json.dumps(updated,ensure_ascii=False), encoding='utf-8')
        reply["items"]=updated
    (out/"mix.json").write_text(json.dumps(reply,ensure_ascii=False), encoding='utf-8')
