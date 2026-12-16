"""Represent a sequential gradient with Studio's native facet paint subdivisions."""
from bisect import bisect_left, bisect_right
from functools import lru_cache
import hashlib
import re

import numpy as np


# The original Studio subtree is needed when a user edits the same local selection
# again. The digest binds the optional annotation to the actual printable paint.
SOURCE = re.compile(rb'\s+pkpaint:source="([0-9A-Fa-f]+)\.([0-9a-f]{16})"')
NS = b' xmlns:pkpaint="urn:pandakit:original-facet-paint:1"'


def annotation(source, printed):
    digest = hashlib.sha256(printed.encode()).hexdigest()[:16]
    return NS + f' pkpaint:source="{source}.{digest}"'.encode()


class PaintReader:
    def __init__(self, config):
        from gradient import chain_slot_ids, coverage_markers, paint_recipes
        chains = paint_recipes(config)
        self.markers = coverage_markers(chains)
        self.owners = {slot: owner for owner, chain in chains.items() for slot in chain_slot_ids(chain)}
        self.fold = lru_cache(maxsize=4096)(self._fold)

    def logical(self, printed, marker, default):
        printed = printed or "0"
        if not self.owners:
            return printed
        if marker:
            source, _, digest = marker.partition(".")
            if hashlib.sha256(printed.encode()).hexdigest()[:16] == digest:
                return source
        return self.fold(printed, default)

    def _fold(self, printed, default):
        from project import leaf_code, tokens
        # When Studio re-saves the project it drops private attributes. Recover
        # adjacent native segments as one editable recipe wherever the subtree
        # has a single owner. Retain boundaries against other paints.
        parsed = tokens(printed)
        if not self.markers and not any(count == 0 and value in self.owners for count, value in parsed):
            return printed
        events = iter(parsed)

        def visit():
            count, value = next(events)
            if not count:
                owner = self.owners.get(value or default)
                return leaf_code(owner if value and owner else value), owner
            kids = [visit() for _ in range(count + 1)]
            owner = kids[0][1]
            if owner and all(k[1] == owner for k in kids):
                return leaf_code(owner), owner
            code = "".join(k[0] for k in reversed(kids)) + format((value << 2) | count, "X")
            owner = self.markers.get(code)
            return (leaf_code(owner), owner) if owner else (code, None)

        return visit()[0]


def band_triangle(z, cuts, slots, tolerance):
    """Encode Studio midpoint subdivisions, refining only faces crossed by a stop."""
    low, high = min(z), max(z)
    band = bisect_right(cuts, low)
    if band == len(cuts) or high <= cuts[band]:
        return slots[band]
    first = bisect_right(cuts, low + tolerance)
    last = bisect_left(cuts, high - tolerance)
    if first == last:
        return slots[first]
    if first > last:
        return slots[bisect_right(cuts, sum(z) / 3)]
    # Split both edges from the isolated vertex. For a horizontal base the
    # shared midpoint edge is exactly horizontal (including on coarse cubes).
    middle = cuts[(first + last - 1) // 2]
    upper = [i for i, v in enumerate(z) if v >= middle]
    side = upper[0] if len(upper) == 1 else next(i for i in range(3) if i not in upper)
    a, b, c = z[side:] + z[:side]
    ab, ca = (a+b)*0.5, (c+a)*0.5
    kids = [band_triangle(child, cuts, slots, tolerance)
            for child in ((a, ab, ca), (ab, b, ca), (b, c, ca))]
    if kids[0] == kids[1] == kids[2] and kids[0] in slots:
        return kids[0]
    return "".join(kids) + format((side << 2) | 2, "X")


def part_ranges(obj):
    start = obj["start"]
    for part in obj.get("parts") or [obj]:
        count = part["leaves"] if "leaves" in part else part["count"]
        yield start, start + count, part.get("reflected", False)
        start += count


def _layer_edges(low, high, bed_z, first_layer, layer):
    from math import floor
    first_top = bed_z + first_layer
    first_cut = first_top + max(0, floor((low - first_top) / layer) + 1) * layer
    return np.r_[low, np.arange(first_cut, high - 1e-9 * layer, layer), high]


def _space_perimeters(chain, stop, indices, z, picks, segments):
    """Choose a neighbour for each gap between shared-colour outer walls.

    Studio puts the lower-numbered spool below the higher one. Assigning
    AB and BC to alternate *layers* can therefore put two thin lines in one
    gap and none in the next. A gap at edge j can use either the top of
    layer j-1 or the bottom of layer j. Two requests on one layer need a
    three-spool mix, and a layer with no requests uses just the centre spool.
    """
    from gradient import bridge_slots, transition_average, transition_sampler
    pivot = stop * chain["rampBands"]
    left, center, right = indices[pivot-2:pivot+3:2]
    before, base, after = chain["slots"][stop-1:stop+2]
    bridge = bridge_slots(chain).get(stop)
    if min(before, after) < base < max(before, after) and bridge is None:
        return False
    heavy_a, light_a, light_c, heavy_c = segments[pivot-2:pivot+2]
    light, heavy = (light_a, light_c), (heavy_a, heavy_c)
    picks[left:right] = -base
    # With A < B < C the exposed line moves from the bottom of a wall to
    # its top. In sliced overhangs this makes even a 1% line conspicuous.
    # These are spacing parameters, not material percentages. Keep three
    # gaps in five populated there and narrow the crossover. In reverse
    # order an empty gap would instead expose a stripe of the base colour.
    density, span = (.60, .37) if before < base < after else (1., 1.)
    line_error = cross_error = 0.
    # Use a single phase for the two intervals. Diffuse the total number of
    # lines separately from their colour. Restarting at the stop can put
    # two or three incoming rings together exactly at the join.
    shoulders = []
    for side, gaps in enumerate((range(left, center+1), range(center+1, right+1))):
        seg = stop-1+side
        lo, hi = chain["positions"][seg:seg+2]
        curve = chain["curves"][seg]
        sample = transition_sampler(curve)
        shoulders.append((lo, hi, curve, sample))
        limit = (curve[1][0] if side else curve[-2][0]) if curve else side
        boundary = lo + (hi-lo)*limit
        for j in gaps:
            t = (z[j]-lo)/(hi-lo)
            progress = sample(min(1., max(0., t)))[0]
            # The editor's smooth endpoints approach zero quadratically.
            # Move the line spacing with the authored curve, including bends.
            x = min(1., (max(0., progress if side else 1.-progress)/.1)**.5)
            # A line may sit on the opposite face of the nominal layer.
            # Keep both faces inside the last authored span before a hold.
            far_edge = z[min(j+1, right) if side else max(j-1, left)]
            shared = far_edge <= boundary if side else far_edge >= boundary
            coverage = density + (1.-density)*x*x*(3.-2.*x) if shared else 1.
            cross = .5*max(0., 1.-x/span)
            # Do not carry isolated rings beyond the overlap onto a new surface.
            if not shared or cross < .10:
                cross = 0.
            line_error += coverage
            cross_error += coverage*(1.-cross if side else cross)
            if line_error < .5:
                continue
            line_error -= 1.
            source = int(cross_error >= .5) if cross else side
            cross_error -= source
            layer = j-int((before, after)[source] > base)
            if left <= layer < right:
                picks[layer] = light[source] if picks[layer] == -base else bridge

    # Spend the actual thickness budget. A blank consumes no minority
    # dose, a pair consumes one 1% dose, a bridge consumes two. Accumulate
    # from the stop outwards to avoid heavy lines right at a join.
    for side, layers in enumerate((range(center-1, left-1, -1), range(center, right))):
        lo, hi, curve, sample = shoulders[side]
        debt = 0.
        for j in layers:
            a, b = (z[j]-lo)/(hi-lo), (z[j+1]-lo)/(hi-lo)
            y = transition_average(sample, curve, a, b)
            dz = z[j+1]-z[j]
            cost = 0. if picks[j] == -base else (.02 if picks[j] == bridge else .01)
            debt += (min(.1, y if side else 1.-y) - cost)*dz
            if picks[j] == light[side] and debt >= .045*dz:
                picks[j] = heavy[side]
                debt -= .09*dz
    return True


def _join_stops(chain, runs, indices, z, picks, segments):
    """Blend the two neighbouring pairs over both shoulders of a stop."""
    from gradient import transition_average, transition_sampler
    positions, slots = chain["positions"], chain["slots"]
    for stop, base in enumerate(slots):
        pivot = chain["rampBands"]*stop
        center = indices[pivot]
        bottom, top = stop == 0, stop == len(slots)-1
        # A deliberate pure plateau or an unresolved neighbour must never
        # receive a filament from across the stop.
        overlap = (not bottom and not top
                   and slots[stop-1] != base != slots[stop+1]
                   and min(center-indices[pivot-2], indices[pivot+2]-center) >= 2
                   and all(y < 1 for _, y in chain["curves"][stop-1][1:-1])
                   and all(y > 0 for _, y in chain["curves"][stop][1:-1]))
        if overlap and chain["rampVersion"] == 6 and _space_perimeters(chain, stop, indices, z, picks, segments):
            continue
        for side in (-1, 1):
            if (bottom and side < 0) or (top and side > 0):
                continue
            outgoing = side < 0
            segment = stop-1 if outgoing else stop
            if slots[segment] == slots[segment+1]:
                continue
            first = center-1 if outgoing else center
            end = indices[pivot+2*side]
            layers = range(first, end-1 if outgoing else end, side)
            near = pivot-1 if outgoing else pivot
            far = pivot if outgoing else pivot-1
            linear = "fixed" not in runs[near][3]
            lo, hi = positions[segment:segment+2]
            curve = chain["curves"][segment]
            sample = transition_sampler(curve)
            # Start at the joint and work outwards in opposite directions.
            # The same phase gives ...AB,BC | AB,BC... at the join. Allocate
            # appearance frequency separately from sublayer thickness: even
            # a 1% sublayer spans the full extrusion width on a sloping wall.
            cross, strong, weak = .25, 0., 0.
            # Do not carry the other colour through an authored control
            # point (for example a long hold at 2%).
            limit = (curve[-2][0] if outgoing else curve[1][0]) if curve else None
            for j in layers:
                a, b = (z[j]-lo)/(hi-lo), (z[j+1]-lo)/(hi-lo)
                y = transition_average(sample, curve, a, b)
                dose = 1.-y if outgoing else y
                if linear:
                    # Clip only the unprintable tip of the exterior ramps.
                    if dose < .0025 or j == first:
                        picks[j] = -base
                    continue
                shared = overlap and (limit is None or (a >= limit if outgoing else b <= limit))
                if not shared and dose < .01:
                    weak += max(0., dose)/.01
                    if weak < .5:
                        picks[j] = -base
                        continue
                    weak -= 1.
                    picks[j] = segments[near]
                    continue
                if shared:
                    # A cubic taper with zero slope into the native curve.
                    # Distance follows the actual curve, also on uneven spans.
                    d = min(1., max(0., dose/.1)**.5)
                    fraction = .5*(1.-d)**2*(1.+2.*d)
                    # A sparse residual would draw an isolated foreign ring
                    # far from the joint, even on a newly starting overhang.
                    if fraction >= .125:
                        cross += fraction
                strong += min(1., max(0., (dose-.01)/.09))
                if cross >= .5:
                    cross -= 1.
                    picks[j] = segments[far]
                elif strong >= .5:
                    strong -= 1.
                    picks[j] = segments[near+side]
                else:
                    picks[j] = segments[near]


def _finish_descending_runs(chain, indices, z, picks):
    """Follow the rest of the Hermite curve without Studio's solid end cap."""
    from gradient import guard_slots, transition_average, transition_sampler
    for i, slots in guard_slots(chain):
        boundary = i*5+3
        lo, hi = chain["positions"][i:i+2]
        curve = chain["curves"][i]
        sample = transition_sampler(curve)
        # Stop when the ordinary 10% shoulder begins. Carry the integrated
        # residual along this run only, in units of physical layer height.
        debt = 0.
        for j in range(indices[boundary], indices[boundary+1]):
            a, b = (z[j]-lo)/(hi-lo), (z[j+1]-lo)/(hi-lo)
            if sample((a+b)*.5)[0] >= .9:
                break
            dose = 1.-transition_average(sample, curve, a, b)
            debt += dose*(b-a)
            level = min(len(slots), max(1, round(10*debt/(b-a))))
            picks[j] = slots[level-1]
            debt -= .1*level*(b-a)
            indices[boundary] = j+1


def _print_runs(chain):
    """A repeated stop consumes no mixed slot. Negative IDs paint its physical spool."""
    from gradient import ramp_runs
    native = iter(chain["segments"])
    for run in ramp_runs(chain, include_holds=True):
        yield run, -run[2][0] if run[3] is None else next(native)


def _blended_bands(chain, low, high, bed_z, first_layer, layer):
    """Keep each native curve continuous. Round only the two low-dose tails."""
    from gradient import transition_average, transition_sampler
    edges = _layer_edges(low, high, bed_z, first_layer, layer)
    heights = ((edges[1:] + edges[:-1]) * .5 - low) / (high - low)
    pure = dict(chain.get("coverage", []))
    runs, segments = zip(*_print_runs(chain))
    # Compute shared boundaries once, including narrow spans shorter than
    # a print layer. Each height belongs to exactly one run and one spool pair.
    indices = np.searchsorted(heights, [r[0] for r in runs] + [1.])
    indices[-1] = len(heights)
    picks = np.empty(len(heights), dtype=int)
    joined = chain["rampVersion"] in (5, 6) and chain["rampBands"] == 5
    for k, (start, end, pair, recipe) in enumerate(runs):
        first, last = indices[k:k+2]
        slot = segments[k]
        picks[first:last] = slot
        if joined or recipe is None or "fixed" not in recipe or first == last:
            continue
        segment, side = divmod(k, chain["rampBands"])
        lo, hi = chain["positions"][segment:segment+2]
        curve = chain["curves"][segment]
        smooth = chain["rampVersion"] in (4, 5)
        sample = transition_sampler(curve) if smooth or curve else None
        base = pair[0] if side == 0 else pair[1]
        strength = min(recipe["fixed"], 1.-recipe["fixed"])
        # Walk outwards from the shared color on BOTH sides. Keep rounding
        # local to this pair. Preserve version 2's quarter-layer phase.
        balance = 0. if smooth else .25
        layers = range(first, last) if side == 0 else reversed(range(first, last))
        for distance, i in enumerate(layers):
            t = heights[i]
            if smooth:
                left = ((edges[i]-low)/(high-low)-lo)/(hi-lo)
                right = ((edges[i+1]-low)/(high-low)-lo)/(hi-lo)
                y = transition_average(sample, curve, left, right)
                density = (y if side == 0 else 1.-y) / strength
            elif sample:
                y = sample((t-lo)/(hi-lo))[0]
                density = (y if side == 0 else 1.-y) / strength
            else:
                density = (t-start if side == 0 else end-t)/(end-start)
            balance += max(0., min(1., density))
            # Advance the first dose towards the stop to avoid a wide pure
            # band. Fade the bias to zero before the continuous ramp. Carry
            # no rounding error into a different pair of filaments.
            bias = .4*(1.-(distance/max(1, last-first-1))**3) if smooth else 0.
            if balance + bias >= .5 and last-first > 1:
                balance -= 1.
            else:
                picks[i] = pure.get(base, -base)
    if joined:
        z = (edges-low)/(high-low)
        _finish_descending_runs(chain, indices, z, picks)
        _join_stops(chain, runs, indices, z, picks, segments)
    changed = np.flatnonzero(np.diff(picks)) + 1
    return tuple(edges[changed].tolist()), tuple(picks[np.r_[0, changed]].tolist())


def _direct_bands(chain, low, high, bed_z, first_layer, layer):
    """Reserve the actual endpoint layers for their spools, with one native interior."""
    from math import floor

    def edge(z):
        # Snap stops once, including the bed and the (possibly taller) first layer.
        if z < bed_z + first_layer / 2:
            return 0
        return 1 + max(0, floor((z-bed_z-first_layer)/layer + .5 + 1e-8))

    cuts, slots = [], []

    def emit(start, slot):
        if slots and slots[-1] == slot:
            return
        if slots:
            cuts.append(bed_z + first_layer + (start-1)*layer)
        slots.append(slot)

    start = edge(low)
    for (_, hi, pair, recipe), slot in _print_runs(chain):
        end = edge(low+hi*(high-low))
        if end <= start:
            continue
        if recipe is None:
            emit(start, slot)
        else:
            # A one-layer interval has room for only one endpoint. Prefer
            # its start when both are solid. Never emit a zero-width band.
            left, right = recipe["range"]
            if left in (0, 1):
                emit(start, -pair[0 if left == 1 else 1])
                start += 1
            if start < end - int(right in (0, 1)):
                emit(start, slot)
            if right in (0, 1) and start < end:
                emit(end-1, -pair[0 if right == 1 else 1])
        start = end
    return tuple(cuts), tuple(slots) or (-chain["slots"][0],)


def ramp_bands(chain, low, high, bed_z, first_layer, layer):
    """Snap each native run to the print grid, preserving legacy projects."""
    if chain.get("rampVersion") == 7:
        return _direct_bands(chain, low, high, bed_z, first_layer, layer)
    pure = dict(chain.get("coverage", []))
    first_top = bed_z+first_layer
    if high <= low:
        base = chain["slots"][0]
        return (), (pure.get(base, -base),)
    if chain.get("rampVersion") in (2, 4, 5, 6) and chain["rampBands"] > 1:
        return _blended_bands(chain, low, high, bed_z, first_layer, layer)
    boundaries = {}

    def add(start, slot):
        boundary = low+start*(high-low)
        z = first_top+max(0, round((boundary-first_top)/layer))*layer
        # Several narrow intervals can snap to one layer. Keep the last
        # change there, so no zero-width native runs reach the facet encoder.
        if start == 0 or boundary <= bed_z+first_layer/2:
            z = low
        if z < high:
            boundaries[max(z, low)] = slot

    end = 0.
    for (lo, hi, (a,b), _), slot in _print_runs(chain):
        if lo > end+1e-10:
            add(end, pure.get(a, -a))
        add(lo, slot)
        end = hi
    if end < 1.-1e-10:
        add(end, pure.get(b, -b))
    cuts, slots = [], []
    for z, slot in boundaries.items():
        if not slots or slots[-1] != slot:
            if slots:
                cuts.append(z)
            slots.append(slot)
    return tuple(cuts), tuple(slots)


def coverage_bands(chain, levels, low, high, bed_z, first_layer, layer):
    """Assign one native ratio at each height, carrying the rounding error to the next layer."""
    from gradient import transition_sampler
    positions = chain["positions"]
    if high <= low:
        return (), (levels[0][0][1],)
    curves = chain.get("curves")
    samples = [transition_sampler(c) for c in curves] if curves is not None else None
    edges = _layer_edges(low, high, bed_z, first_layer, layer)
    slots, cuts = [], []
    error = 0.
    previous_segment = -1
    # Preserve manually mixed ends. The default recipe pins the first
    # and last physical layers just as in the original coverage algorithm.
    pure_start = not curves or not curves[0] or curves[0][0][1] == 0.
    pure_end = not curves or not curves[-1] or curves[-1][-1][1] == 1.
    for i, (lower, upper) in enumerate(zip(edges, edges[1:])):
        t = ((lower + upper) * .5 - low) / (high - low)
        segment = min(len(levels) - 1, bisect_right(positions, t) - 1)
        u = (t - positions[segment]) / (positions[segment+1] - positions[segment])
        progress = samples[segment](u)[0] if samples is not None else u
        if segment != previous_segment:
            error = 0.
            previous_segment = segment
        entries = levels[segment]
        k = max(0, bisect_left(entries, (progress, -10000)) - 1)
        k = min(k, len(entries) - 2)
        a, a_slot = entries[k]
        b, b_slot = entries[k+1]
        height = upper - lower
        wanted = progress * height + error
        ratio, slot = (b, b_slot) if wanted >= (a + b) * .5 * height else (a, a_slot)
        if progress == 0. or (i == 0 and len(edges) > 2 and pure_start):
            ratio, slot = entries[0]
        elif progress == 1. or (i == len(edges) - 2 and len(edges) > 2 and pure_end):
            ratio, slot = entries[-1]
        error = wanted - ratio * height
        if not slots or slot != slots[-1]:
            if slots:
                cuts.append(lower)
            slots.append(slot)
    return tuple(cuts), tuple(slots)


def paint_run(result, vertices, faces, indices, z, lows, highs, cuts, slots, owner, reflected, layer, tolerance):
    from project import leaf_code
    from gradient import coverage_leaf
    codes = tuple(coverage_leaf(-s, owner) if s < 0 else leaf_code(s) for s in slots)
    owner_code = leaf_code(owner)
    first = np.searchsorted(cuts, lows, side="right")
    last = np.maximum(first, np.searchsorted(cuts, highs, side="left"))
    # Caps inherit the band just inside the solid. Otherwise Studio can spread
    # the next material down several layers through a shorter part's top shell.
    flat = np.flatnonzero(highs == lows)
    if len(flat):
        xy = vertices[faces[indices[flat]], :2]
        ab, ac = xy[:, 1] - xy[:, 0], xy[:, 2] - xy[:, 0]
        normal_z = ab[:, 0]*ac[:, 1] - ab[:, 1]*ac[:, 0]
        if reflected is not None:
            normal_z[reflected[indices[flat]]] *= -1
        inside = lows[flat] - np.sign(normal_z) * (0.5 * layer)
        first[flat] = last[flat] = np.searchsorted(cuts, inside, side="right")
    uniform = (first == last) & (np.asarray(slots)[first] != owner)
    result[indices[uniform]] = np.asarray(codes, dtype=object)[first[uniform]]
    cached = lru_cache(maxsize=2048)(lambda a: band_triangle(a, cuts, codes, tolerance))
    for i in np.flatnonzero(first != last):
        code = cached(tuple(z[i]))
        if code != owner_code:
            result[indices[i]] = code


def compile_paint(config, vertices, faces, paint, objects, *, scale=1.0, bed_z=0., expand_palette=True, protected_slots=0):
    """Return the printable palette and the facet trees that address its native slots."""
    from gradient import chain_slot_ids, coverage_levels, ensure_coverage_slots, paint_recipes, read_chains, upgrade_ramps
    chains = paint_recipes(config)
    assigned = set(np.unique(paint)) if chains else set()
    used = sorted(assigned.intersection(chains))
    if not used:
        return config, None
    result = np.full(len(faces), None, dtype=object)
    layer = float(config.get("layer_height", 0.2)) / scale
    first_layer = float(config.get("initial_layer_print_height", layer * scale)) / scale
    if not np.isfinite([first_layer, layer]).all() or min(first_layer, layer) <= 0:
        raise ValueError("无效打印层高 / Invalid print layer height")
    coverage = {}
    for owner in used:
        chain = chains[owner]
        private = chain_slot_ids(chain)
        if (expand_palette and chain.get("rampBands") and len(chain["slots"]) > 2
                and min(private) > protected_slots
                and not assigned.intersection(private[1:])):
            config = upgrade_ramps(config, owner)
            chains[owner] = read_chains(config)[owner]
        if chains[owner].get("rampBands"):
            continue
        config, pure, midpoints = ensure_coverage_slots(
            config, owner, expand_palette=expand_palette, refine=owner > protected_slots)
        bases = chains[owner]["slots"]
        coverage[owner] = []
        for a, b in zip(bases, bases[1:]):
            entries = coverage_levels(config, owner, a, b, pure, midpoints)
            # Use substantial fixed ratios and vary their frequency near a pure stop.
            coverage[owner].append([(w, s) for w, s in entries if w in (0., 1.) or .12 <= w <= .88])
    tolerance = max(0.0001 / scale, min(0.02 / scale, layer / 8))
    reflected = None
    for obj in objects:
        parts = list(part_ranges(obj))
        for start, end, mirror in parts:
            if mirror:
                if reflected is None:
                    reflected = np.zeros(len(faces), dtype=bool)
                reflected[start:end] = True
        for owner in used:
            per_part = chains[owner].get("perPart", False)
            spans = parts if per_part else [(obj["start"], obj["start"] + obj["count"], False)]
            for start, end, _ in spans:
                indices = np.flatnonzero(paint[start:end] == owner) + start
                if not len(indices):
                    continue
                if obj.get("differentInstanceZ"):
                    raise ValueError("同一对象的实例具有不同打印方向，请先在 Studio 拆分为独立对象。 / Separate differently tilted instances in Studio before applying a sequential gradient.")
                z = vertices[faces[indices], 2].astype(float)
                lows, highs = z.min(axis=1), z.max(axis=1)
                sort = np.argsort(lows)
                ends = np.maximum.accumulate(highs[sort])
                runs = np.split(sort, np.flatnonzero(lows[sort[1:]] > ends[:-1] + tolerance) + 1)
                for run in runs:
                    low, high = lows[run[0]], highs[run].max()
                    if chains[owner].get("rampBands"):
                        cuts, slots = ramp_bands(chains[owner], low, high, bed_z, first_layer, layer)
                    else:
                        cuts, slots = coverage_bands(chains[owner], coverage[owner], low, high,
                                                     bed_z, first_layer, layer)
                    paint_run(result, vertices, faces, indices[run], z[run], lows[run], highs[run],
                              cuts, slots, owner, reflected, layer, tolerance)
    return config, result


def overrides(config, vertices, faces, paint, objects, *, scale=1.0):
    return compile_paint(config, vertices, faces, paint, objects, scale=scale)[1]
