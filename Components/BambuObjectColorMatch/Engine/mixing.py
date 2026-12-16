"""Create fixed and gradual Bambu Studio mixed filaments in a working palette."""
from bisect import bisect_right
from collections import defaultdict
from functools import lru_cache
from itertools import combinations
from math import ceil
import json
from pathlib import Path
from studio_paths import default_studio, helper, resources, support_dir
import re
import subprocess
import numpy as np

from filament_names import color_catalog
from gradient import (COVERAGE_RATIOS, COVERAGE_STEPS, INTERIOR_STEPS, transition_sampler, chain_native_bands, chain_slot_ids, checked_curves, checked_gradient,
                      checked_positions, interval_gradient, read_chains, read_gradient, sample_ratios, smooth_chain,
                      write_chains, write_gradient)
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


def annotate(rows, cfg, studio=None):
    chains = read_chains(cfg)
    helpers = {s: owner for owner, chain in chains.items() for s in chain_slot_ids(chain)[1:]}
    for i, row in enumerate(rows):
        row.pop("gradientOwner", None)
        row["mixFamily"] = family(cfg, i)
        material = {"GFA20":"PLA Palette", "GFA00":"PLA Basic"}.get(slot_value(cfg,"filament_ids",i))
        if not material and not slot_value(cfg,"filament_ids",i):
            preset = slot_value(cfg,"filament_settings_id",i).split(" @")[0]
            material = {"Bambu PLA Palette":"PLA Palette","Bambu PLA Basic":"PLA Basic"}.get(preset)
        row["mixCatalogMaterial"] = material or ""
        if row["mixed"]:
            row["components"] = slot_value(cfg, "filament_mixed_components", i)
            row["ratios"] = slot_value(cfg, "filament_mixed_sublayer_ratios", i)
            gradient = read_gradient(cfg, i)
            if gradient is not None or i+1 in chains or i+1 in helpers:
                ids = row["components"].split(",")
                if i+1 in chains:
                    chain = chains[i+1]
                    _, _, first = next(chain_native_bands(chain))
                    gradient = dict(first, chain=chain, stops=chain_colors(chain, rows, catalog(studio or DEFAULT_STUDIO)))
                elif i+1 in helpers:
                    row["gradientOwner"] = helpers[i+1]
                    gradient = dict(gradient or {}, stops=[])
                else:
                    gradient["stops"] = []
                    if len(ids) == 2 and all(v.strip().isdigit() and 1 <= int(v) <= len(rows) for v in ids):
                        colors = [rows[int(v)-1]["hex"] for v in ids]
                        gradient["stops"] = gradient_colors(colors, sample_ratios(gradient), catalog(studio or DEFAULT_STUDIO))
                row["gradient"] = gradient
            else:
                row.pop("gradient", None)


@lru_cache(maxsize=4)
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
        span = xs[i+1] - xs[i]
        t = (ratios[0] - xs[i]) / span if span else 0.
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


def pigment_colors(lines):
    binary = helper("color-mixer")
    proc = subprocess.run([str(binary)], input="\n".join(lines)+"\n", text=True, capture_output=True, check=True)
    return proc.stdout.splitlines()


def gradient_colors(colors, fractions, table):
    """Studio's blend_color_multi uses RGB-keyed measurements, then its pigment model."""
    ordered = sorted(colors)
    anchors, exact = [], {}
    for (_, parts), (hex_color, source, measured_lab) in table.items():
        if (source in ("measured", "interpolated") and len(parts) == 2
                and parts[0][0] == ordered[0] and parts[1][0] == ordered[1]):
            key = tuple(w for _, w in parts)
            exact.setdefault(key, hex_color)
            anchors.append((key, np.array(measured_lab)))
    anchors.sort(key=lambda item: item[0])
    output, missing, lines = [], [], []
    for fraction in fractions:
        if fraction in (0, 1):
            output.append(colors[0 if fraction == 1 else 1][:7])
            continue
        # MixedFilamentDialog uses lround(fraction * 10000) for each component.
        weights = [int(fraction*10000 + .5), int((1-fraction)*10000 + .5)]
        parts = sorted(zip(colors, weights))
        percentages = [int(w*100 / sum(weights) + .5) for _, w in parts]
        largest = 0 if percentages[0] >= percentages[1] else 1
        percentages[largest] += 100 - sum(percentages)
        color = exact.get(tuple(percentages))
        if color is None and len(anchors) >= 2:
            color = interpolated_color(tuple(zip(ordered, percentages)), anchors)
        if color is None:
            missing.append(len(output))
            lines.append(f"{colors[0][1:]} {weights[0]} {colors[1][1:]} {weights[1]} 000000 0")
        output.append(color)
    if lines:
        for i, color in zip(missing, pigment_colors(lines), strict=True):
            output[i] = color
    return output


def continuous_pair_colors(colors, fractions, table):
    """Interpolate calibrated samples including the two actual physical spools."""
    if colors[0] == colors[1]:
        return [colors[0]]*len(fractions)
    fractions = np.array(fractions)
    fractions = np.where(fractions <= .00010001, 0., np.where(fractions >= .99989999, 1., fractions))
    ordered = sorted(colors)
    anchors = {0.: colors[1], 1.: colors[0]}
    for (_, parts), (hex_color, source, _) in table.items():
        if source in ("measured", "interpolated") and [h for h, _ in parts] == ordered:
            fraction = parts[ordered.index(colors[0])][1]/100
            anchors.setdefault(fraction, hex_color)
    if len(anchors) == 2:
        # Studio's polynomial is fitted to mixed samples. At arbitrarily low
        # ratios its limit may differ from the actual unmixed spool by tens of
        # RGB levels. Keep its interior predictions and anchor both outer ramps.
        xs = [i/100 for i in range(10, 91)]
        anchors.update(zip(xs, gradient_colors(colors, xs, {})))
    xs = sorted(anchors)
    samples = lab([anchors[x] for x in xs])
    light, a, b = [np.interp(fractions, xs, channel) for channel in samples.T]
    y = (light+16)/116
    xyz = np.column_stack((y+a/500, y, y-b/200))
    xyz = np.where(xyz**3 > 216/24389, xyz**3, (116*xyz-16)/(24389/27)) * [.95047, 1., 1.08883]
    linear = np.clip(xyz @ [[3.2406,-.9689,.0557], [-1.5372,1.8758,-.2040], [-.4986,.0415,1.057]], 0, 1)
    srgb = np.where(linear <= .0031308, 12.92*linear, 1.055*linear**(1/2.4)-.055)
    return ["#"+"".join(f"{v:02X}" for v in row) for row in np.rint(255*srgb).astype(int)]


def chain_colors(chain, rows, table, *, ramps=None):
    positions = chain["positions"]
    narrowest = min(b-a for a,b in zip(positions, positions[1:]))
    intervals = min(2048, max(64, ceil(8/narrowest)))
    heights = [i/intervals for i in range(intervals+1)]
    # A narrow interval can occupy less than one sample of the full preview.
    # For the editor, also sample each pair independently by mixing ratio.
    ramp_ratios = [1-i/64 for i in range(65)] if ramps is not None else []
    slots = chain["slots"]
    pairs = {pair: [] for pair in zip(slots, slots[1:])}
    direct = chain.get("rampVersion") == 7
    curves = chain.get("curves", [])
    if direct:
        native = [interval_gradient(curve, chain["perPart"]) for curve in curves]
    else:
        samplers = [transition_sampler(curve) for curve in curves]
    for i, height in enumerate(heights):
        seg = min(len(positions)-2, bisect_right(positions,height)-1)
        start, end = positions[seg:seg+2]
        local = (height-start)/(end-start)
        if direct:
            ratio = sample_ratios(native[seg], heights=[local])[0]
        elif chain.get("rampVersion") == 3 and not chain["curves"][seg]:
            ratio = 1-local
        else:
            ratio = 1-samplers[seg](local)[0] if samplers else .9-.8*local
        pairs[slots[seg],slots[seg+1]].append((i,ratio))
    colors = [None] * len(heights)
    predict = continuous_pair_colors if "curves" in chain and not direct else gradient_colors
    for pair, items in pairs.items():
        if not items and ramps is None:
            continue
        if pair[0] == pair[1]:
            result = [rows[pair[0]-1]["hex"][:7]] * (len(items)+len(ramp_ratios))
        else:
            result = predict([rows[s-1]["hex"] for s in pair], [r for _, r in items] + ramp_ratios, table)
        for (index, _), color in zip(items, result):
            colors[index] = color
        if ramps is not None:
            ramps[",".join(map(str,pair))] = result[len(items):]
    return colors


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
        for i,h in zip(missing,pigment_colors(lines), strict=True):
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


def delta_e(goal, samples):
    """CIEDE2000 with unit weighting. Compare preview sRGB colors on the same D65 basis."""
    l1, a1, b1 = goal
    l2, a2, b2 = np.asarray(samples).T
    mean_c = (np.hypot(a1, b1) + np.hypot(a2, b2)) / 2
    g = .5 * (1 - np.sqrt(mean_c**7 / (mean_c**7 + 25**7)))
    ap1, ap2 = (1+g)*a1, (1+g)*a2
    c1, c2 = np.hypot(ap1, b1), np.hypot(ap2, b2)
    h1 = np.degrees(np.arctan2(b1, ap1)) % 360
    h2 = np.degrees(np.arctan2(b2, ap2)) % 360
    neutral = c1*c2 == 0
    dh = h2-h1
    wrapped = np.where(dh > 180, dh-360, np.where(dh < -180, dh+360, dh))
    delta_h = 2*np.sqrt(c1*c2)*np.sin(np.radians(np.where(neutral, 0, wrapped))/2)
    mean_l, mean_c = (l1+l2)/2, (c1+c2)/2
    mean_h = np.where(neutral, h1+h2, np.where(abs(dh) <= 180, (h1+h2)/2,
                      ((h1+h2)/2 + 180) % 360))
    h = np.radians(mean_h)
    t = 1 - .17*np.cos(h-np.radians(30)) + .24*np.cos(2*h) + .32*np.cos(3*h+np.radians(6)) - .20*np.cos(4*h-np.radians(63))
    dl = (l2-l1) / (1 + .015*(mean_l-50)**2 / np.sqrt(20+(mean_l-50)**2))
    dc = (c2-c1) / (1 + .045*mean_c)
    d_h = delta_h / (1 + .015*mean_c*t)
    rotation = -2*np.sqrt(mean_c**7 / (mean_c**7 + 25**7)) * np.sin(np.radians(60*np.exp(-((mean_h-275)/25)**2)))
    return np.sqrt(np.maximum(0, dl*dl + dc*dc + d_h*d_h + rotation*dc*d_h))


def ratio_grid(count, step):
    if count == 2:
        return [(w, 100-w) for w in range(10, 91, step)]
    return [(x, y, 100-x-y) for x in range(10, 81, step) for y in range(10, 91-x, step)]


class RecipeSearch:
    def __init__(self, rows, table, scope):
        self.rows, self.table, self.scope = rows, table, scope
        self.coarse = None
        self.refined = {}

    def candidates(self):
        families = defaultdict(dict)
        calibrated = defaultdict(dict)
        options = defaultdict(set)
        for row in self.rows:
            family, material = row["mixFamily"], row["mixCatalogMaterial"]
            if family:
                # Identical RGB in different series can have different calibrated recipes.
                families[family].setdefault((row["hex"], material), row["id"])
                calibrated[family, material].setdefault(row["hex"], row["id"])
        for (_, material), slots in calibrated.items():
            if self.scope == "palette" and material != "PLA Palette":
                continue
            for series, parts in self.table:
                if series == material and all(h in slots for h, _ in parts):
                    ids, weights = zip(*sorted((slots[h], w) for h, w in parts))
                    options[ids].add(weights)
        if self.scope == "all":
            for bases in families.values():
                step = 5 if len(bases) <= 10 else 10
                for count in (2, 3):
                    grid = ratio_grid(count, step)
                    for ids in combinations(sorted(bases.values()), count):
                        if len({self.rows[i-1]["hex"] for i in ids}) == count:
                            options[ids].update(grid)
        return [(ids, weights) for ids in sorted(options) for weights in sorted(options[ids])]

    def samples(self, recipes):
        output = predictions(recipes, self.rows, self.table)
        return recipes, output, lab([h for h, _ in output])

    def by_count(self, goal):
        if self.coarse is None:
            recipes = self.candidates()
            if not recipes:
                return {}
            self.coarse = self.samples(recipes)
        recipes, colors, labs = self.coarse
        errors = delta_e(goal, labs)
        best, finalists = {}, {2: set(), 3: set()}
        for i in np.argsort(errors, kind="stable"):
            ids, weights = recipes[i]
            count = len(ids)
            if count not in best:
                best[count] = (ids, weights, *colors[i], float(errors[i]))
            if len(finalists[count]) < 4:
                finalists[count].add(ids)
            if len(finalists[2]) == len(finalists[3]) == 4:
                break
        # Refine the most promising sets of bases of each size at every valid
        # whole-percent ratio. Cache their colors for other objects in this batch.
        if self.scope == "all":
            for count, combos in finalists.items():
                for ids in sorted(combos):
                    if best[count][-1] == 0:
                        break
                    if ids not in self.refined:
                        self.refined[ids] = self.samples([(ids, w) for w in ratio_grid(count, 1)])
                    fine, colors, labs = self.refined[ids]
                    fine_errors = delta_e(goal, labs)
                    i = int(fine_errors.argmin())
                    if fine_errors[i] < best[count][-1]:
                        best[count] = (*fine[i], *colors[i], float(fine_errors[i]))
        return best

    def closest(self, goal):
        return min(self.by_count(goal).values(), key=lambda r: (r[-1], len(r[0])), default=None)


def recommendation(target, rows, table, scope):
    best = RecipeSearch(rows, table, scope).by_count(lab([target])[0])
    if best:
        slots, ratios, h, method, error = min(best.values(), key=lambda r: (r[-1], len(r[0])))
        return dict(slots=list(slots), ratios=list(ratios), hex=h, method=method, deltaE=error,
                    byCount={n: result[-1] for n, result in best.items()})
    if scope == "palette":
        raise ValueError("当前基料未组成官方 PLA Palette 色卡配方，请先引入五基色。 / Load the PLA Palette kit.")
    raise ValueError("请添加至少两种颜色不同的同类基料，或引入 PLA Palette 五基色。 / Add two compatible base colors or load the PLA Palette kit.")


def recipe_identity(slots, ratios, gradient=None):
    if gradient is None:
        return tuple(sorted(zip(slots, ratios)))
    if "chain" in gradient:
        chain = gradient["chain"]
        key = ("chain", tuple(chain["slots"]), tuple(chain["positions"]), gradient["perPart"])
        if "curves" in chain:
            key += (tuple(tuple(map(tuple, curve)) for curve in chain["curves"]),)
        if chain.get("rampVersion") == 3:
            return key + ("native",)
        if chain.get("rampVersion") == 4:
            return key + ("smooth",)
        if chain.get("rampVersion") in (5, 6):
            return key + ("joined",)
        if chain.get("rampVersion") == 7:
            return key + ("direct",)
        return key + (("layerCoverage",) if chain.get("layerCoverage") else ())
    return (tuple(slots), tuple(ratios), tuple(gradient["range"]),
            tuple(tuple(p) for p in gradient["points"]), gradient["perPart"])


def recipe_weights(encoded, count):
    if not encoded:
        return [100/count] * count
    values = [float(v) for v in encoded.split(",")]
    if len(values) != count or any(not np.isfinite(v) or v <= 0 for v in values):
        raise ValueError("Invalid mixed filament ratios")
    total = sum(values)
    return [round(100*v/total, 4) for v in values]


def row_identity(row):
    if row.get("gradientOwner"):
        return None
    try:
        parts = [int(v) for v in row["components"].split(",")]
        return recipe_identity(parts, recipe_weights(row["ratios"], len(parts)), row.get("gradient"))
    except (KeyError, ValueError):
        return None


def manual_recipe(request, slots, rows, table, preview=False):
    ratios = request["ratios"]
    value = request.get("gradient")
    if isinstance(value, dict) and "positions" in value:
        if (not isinstance(slots, list) or ratios != [] or type(value.get("perPart")) != bool
                or any(type(s) != int or not 1 <= s <= len(rows) for s in slots)):
            raise ValueError("请选择多段渐变基料。 / Invalid gradient chain.")
        positions = checked_positions(value["positions"], len(slots))
        for a, b in zip(slots, slots[1:]):
            if a != b:
                check([a, b], [50, 50], rows)
        if len(set(slots)) == 1:
            raise ValueError("全程同色时请直接选择该耗材。 / Assign the single filament directly.")
        curves = checked_curves(value.get("curves", []), len(slots)-1, coverage=True)
        curves = [curve if a != b else [] for curve, a, b in zip(curves, slots, slots[1:])]
        chain = dict(slots=slots, positions=positions, segments=[], curves=curves,
                     perPart=value["perPart"], layerCoverage=True)
        _, first_pair, native = next(chain_native_bands(chain))
        gradient = dict(native, chain=chain)
        if preview:
            gradient["ramps"] = {}
            gradient["stops"] = chain_colors(chain, rows, table, ramps=gradient["ramps"])
        color, = gradient_colors([rows[s-1]["hex"] for s in first_pair], [sum(native["range"])/2], table)
        return color, "gradient", gradient
    check(slots, ratios, rows)
    gradient = checked_gradient(request.get("gradient"), slots)
    if gradient is not None:
        fractions = sample_ratios(gradient) if preview else []
        colors = gradient_colors([rows[s-1]["hex"] for s in slots], [ratios[0]/100, *fractions], table)
        if preview:
            gradient["stops"] = colors[1:]
        return colors[0], "gradient", gradient
    (color, method), = predictions([(slots, ratios)], rows, table)
    return color, method, None


def compact_chain_recipes(chain, first, color_for, table, capacity):
    """Reserve required midpoints, then pure spools, then balanced coverage levels."""
    slots = chain["slots"]
    record = {k:chain[k] for k in ("slots","positions","curves","perPart")}
    record.update(layerCoverage=True, segments=[])
    recipes, midpoints, shades = [], {}, {}
    steps = COVERAGE_STEPS
    if any(step in INTERIOR_STEPS for _,_,step,_ in chain.get("levels", [])):
        steps += INTERIOR_STEPS
    pairs = []
    def mix(a, b, step):
        if (a,b) not in shades:
            indices = (4, *steps)
            colors = continuous_pair_colors([color_for(a),color_for(b)], [1-i/8 for i in indices],table)
            shades[a,b] = dict(zip(indices, colors, strict=True))
        weight = step*12.5
        native = first+len(recipes)
        recipes.append(([a,b],[100-weight,weight],shades[a,b][step],{"fixed":1-step/8}))
        return native

    for a,b in zip(slots,slots[1:]):
        if a == b:
            continue
        if (a,b) not in midpoints:
            if len(recipes) >= capacity:
                raise ValueError("项目缺少相邻基料的混色槽。 / Mixed filament limit reached.")
            midpoints[a,b] = midpoints[b,a] = mix(a,b,4)
            pairs.append((a,b))
        record["segments"].append(midpoints[a,b])
    coverage = []
    for s in list(dict.fromkeys(slots))[:capacity-len(recipes)]:
        coverage.append([s, first+len(recipes)])
        recipes.append(([s,s],[100,0],color_for(s),{"pure":True}))
    if coverage:
        record["coverage"] = coverage
    levels = []
    for step in steps:
        if step == INTERIOR_STEPS[0] and len(recipes)+len(pairs)*len(INTERIOR_STEPS) > capacity:
            break
        for a,b in pairs:
            if len(recipes) < capacity:
                levels.append([a,b,step,mix(a,b,step)])
    if levels:
        record["levels"] = levels
    return record, recipes


class RecipePlan:
    """Reserve all native slots of a logical assignment before writing its config."""
    def __init__(self, rows, table):
        self.rows, self.table = rows, table
        self.capacity = min(64 - sum(r["mixed"] for r in rows), 96 - len(rows))
        self.virtual = []
        self.chains = {}
        self.known = {}
        for row in rows:
            if row["mixed"] and (key := row_identity(row)) is not None:
                self.known.setdefault(key, row["id"])

    def assign(self, parts, weights, color, gradient=None, *, budget=None):
        key = recipe_identity(parts, weights, gradient)
        if key in self.known:
            return self.known[key]
        chain = gradient.get("chain") if gradient else None
        owner = len(self.rows) + len(self.virtual) + 1
        if chain and chain.get("layerCoverage"):
            pairs = {tuple(sorted(pair)) for pair in zip(parts,parts[1:]) if pair[0] != pair[1]}
            remaining = self.capacity-len(self.virtual)
            if budget is not None:
                remaining = min(remaining,budget)
            if len(pairs) > remaining:
                return None
            record, recipes = compact_chain_recipes(chain,owner,lambda s:self.rows[s-1]["hex"],self.table,remaining)
            self.chains[owner] = record
            self.virtual.extend(recipes)
        elif chain:
            if chain.get("rampVersion") in (5, 6):
                remaining = self.capacity-len(self.virtual)
                chain = smooth_chain(chain, remaining if budget is None else min(remaining, budget))
            bands = list(chain_native_bands(chain))
            if len(self.virtual) + len(bands) > self.capacity:
                return None
            self.chains[owner] = dict(chain, segments=list(range(owner,owner+len(bands))))
            for key_to_drop in ("copies","coverage","midpoints","levels"):
                self.chains[owner].pop(key_to_drop, None)
            self.virtual.extend(chain_band_recipes(bands, lambda s: self.rows[s-1]["hex"],
                                                  self.table, "curves" in chain and chain.get("rampVersion") != 7))
        else:
            if len(self.virtual) >= self.capacity:
                return None
            self.virtual.append((parts, weights, color, gradient))
        self.known[key] = owner
        return owner

    def config(self, base):
        donors = [(base, i, i) for i in range(len(self.rows))]
        donors.extend((base, parts[0]-1, None) for parts, _, _, _ in self.virtual)
        cfg = expand(base, donors)
        for i, recipe in enumerate(self.virtual, len(self.rows)):
            set_recipe(cfg, i, *recipe)
        if self.chains:
            write_chains(cfg, read_chains(base) | self.chains)
        return cfg


def chain_band_recipes(bands, color_for, table, calibrated):
    pair_colors = defaultdict(list)
    for i, (_, pair, native) in enumerate(bands):
        if len(pair) == 2:
            pair_colors[pair].append((i, sum(native["range"])/2))
    colors = [None]*len(bands)
    predict = continuous_pair_colors if calibrated else gradient_colors
    for pair, items in pair_colors.items():
        predicted = predict(list(map(color_for, pair)), [r for _, r in items], table)
        for (index, _), value in zip(items, predicted):
            colors[index] = value
    for (_, pair, native), value in zip(bands, colors):
        if len(pair) == 3:
            yield list(pair), [100*w for w in native["fixed"]], color_for(pair[1]), None
            continue
        # Studio's Prepare view and the palette both need the midpoint of
        # this specific range, including the narrow linear transitions.
        first = min(99.99, max(.01, 50*sum(native["range"])))
        yield (list(pair), [first, 100-first], value, native)


def set_recipe(cfg, index, slots, ratios, color, gradient=None):
    for key, default in MIX_DEFAULTS.items():
        cfg[key][index] = default
    cfg["filament_is_mixed"][index] = "1"
    cfg["filament_mixed_components"][index] = ",".join(map(str, slots))
    cfg["filament_mixed_sublayer_ratios"][index] = ",".join(f"{w/100:.4f}" for w in ratios)
    if gradient and gradient.get("pure"):
        cfg["filament_mixed_sublayer_ratios"][index] = COVERAGE_RATIOS
    elif gradient is not None and "fixed" not in gradient:
        write_gradient(cfg, index, gradient)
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
    supplied={r["hex"] for r in rows if r["mixFamily"] and r["mixCatalogMaterial"]=="PLA Palette"}
    missing=[palette_colors[k] for k in keys if palette_colors[k] not in supplied]
    size=len(rows)
    first_mix=next((i for i,r in enumerate(rows) if r["mixed"]),size)
    remap={i+1:i+1+(len(missing) if i>=first_mix else 0) for i in range(size)}
    if not missing:
        return cfg,remap,False
    if sum(not r["mixed"] for r in rows)+len(missing)>32 or size+len(missing)>96:
        raise ValueError("项目已达 Studio 基料数量上限。 / Physical filament limit reached.")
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
    for row in rows:
        if row["mixed"] and row.get("components"):
            result["filament_mixed_components"][remap[row["id"]] - 1] = ",".join(
                str(remap[int(part)]) for part in row["components"].split(","))
    return result,remap,True


def run(source, request, out, studio=DEFAULT_STUDIO):
    from match import palette
    req=json.loads(request.read_bytes())
    cfg=json.loads((source/"project.config").read_bytes())
    rows=json.loads((source/"palette.json").read_bytes())
    annotate(rows,cfg,studio)
    op=req["op"]
    if op == "catalog":
        from filament_catalog import studio_catalog
        options, _, _ = studio_catalog(cfg, studio)
        (out/"mix.json").write_text(json.dumps(options, ensure_ascii=False))
        return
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
            reply = recommendation(req["target"], rows, table, req.get("scope", "all"))
        else:
            slots,ratios=req["slots"],req["ratios"]
            h, method, gradient = manual_recipe(req, slots, rows, table, preview=True)
            reply=dict(slots=slots,ratios=ratios,hex=h,method=method)
            if gradient is not None:
                reply["gradient"] = gradient
            elif req.get("target"):
                reply["deltaE"] = float(delta_e(lab([req["target"]])[0], lab([h]))[0])
        if op=="create":
            plan = RecipePlan(rows, table)
            slot = plan.assign(slots, ratios, h, gradient)
            if slot is None:
                raise ValueError("项目已达 Studio 混色数量上限。 / Mixed filament limit reached.")
            reply["slot"] = slot
            if gradient and "chain" in gradient:
                gradient["chain"] = plan.chains.get(slot) or rows[slot-1]["gradient"]["chain"]
            if plan.virtual:
                cfg = plan.config(cfg)
                reply.update(changed=True, remap=remap)
            elif str(cfg.get("enable_mixed_color_sublayer","0")).lower() not in ("1","true"):
                cfg["enable_mixed_color_sublayer"]="1"
                reply.update(changed=True, remap=remap)
        elif op not in ("preview","auto"):
            raise ValueError("Unknown mix operation")
    if reply.get("changed"):
        config=out/"project.config"
        config.write_text(json.dumps(cfg,ensure_ascii=False), encoding="utf-8")
        palette(config,out,studio)
        updated=json.loads((out/"palette.json").read_bytes())
        for old,row in enumerate(rows,1):
            updated[remap[old]-1].update({k:v for k,v in row.items() if k in ("tray","name","colorName")})
        (out/"palette.json").write_text(json.dumps(updated,ensure_ascii=False), encoding="utf-8")
        reply["items"]=updated
    (out/"mix.json").write_text(json.dumps(reply,ensure_ascii=False), encoding="utf-8")
