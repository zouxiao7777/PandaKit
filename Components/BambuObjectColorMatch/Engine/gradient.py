"""Bambu Studio's two-filament Z gradient and its optional Hermite curve."""
from bisect import bisect_left
from functools import lru_cache
from math import ceil, isfinite, sqrt
import json


def checked_positions(positions, count):
    if (not isinstance(positions, list) or len(positions) != count or not 3 <= count <= 65
            or not all(type(n) in (float, int) and 0 <= n <= 1 for n in positions)
            or positions[0] != 0 or positions[-1] != 1):
        raise ValueError("请按从底到顶的顺序设置色标高度。 / Invalid gradient stop heights.")
    positions = [round(n, 4) for n in positions]
    if any(a >= b for a, b in zip(positions, positions[1:])):
        raise ValueError("色标高度须严格递增。 / Gradient stop heights must increase.")
    return positions


# Studio rejects closed ranges. A fifth decimal distinguishes the interior
# recipe for a physical endpoint from every editable four-decimal mixed ratio.
_NATIVE_ENDS = {0.: .00005, 1.: .99995}
_PHYSICAL_ENDS = {v: k for k, v in _NATIVE_ENDS.items()}


def checked_curves(curves, count, *, direct=False, coverage=False):
    if curves == []:
        curves = [[] for _ in range(count)]
    error = "曲线须覆盖整个区间，高度严格递增，比例不下降。 / Invalid gradient control points."
    if not isinstance(curves, list) or len(curves) != count:
        raise ValueError(error)
    result = []
    for curve in curves:
        if not isinstance(curve, list):
            raise ValueError(error)
        points = []
        for p in curve:
            if (not isinstance(p, list) or len(p) != 2 or
                    any(type(n) not in (int, float) or not 0 <= n <= 1 for n in p)):
                raise ValueError(error)
            x, y = [round(n, 4) for n in p]
            if points and (x <= points[-1][0] or y < points[-1][1]):
                raise ValueError(error)
            points.append([x, y])
        if points and (points[0][0] != 0 or points[-1][0] != 1):
            raise ValueError(error)
        if direct or coverage:
            if direct and any(not .1 <= y <= .9 for _, y in points[1:-1]):
                raise ValueError(error)
            result.append([] if points == [[0, 0], [1, 1]] else points)
        else:
            if points and (points[0][1] != 0 or points[-1][1] != 1):
                raise ValueError(error)
            result.append(points if len(points) > 2 else [])
    return result


def _slopes(xs, ys, flat_ends):
    ds = [(b-a)/(xs[i+1]-xs[i]) for i, (a,b) in enumerate(zip(ys, ys[1:]))]
    m = [0. if flat_ends else ds[0], *((a+b)/2 for a,b in zip(ds, ds[1:])),
         0. if flat_ends else ds[-1]]
    # Apply the strictest adjacent monotonicity constraint to each original
    # tangent. This commutes with reversing the order and mirroring the points.
    scales = []
    for i, d in enumerate(ds):
        norm = sqrt(m[i]**2+m[i+1]**2)
        scales.append(0. if d == 0 else min(1., 3*abs(d)/norm) if norm else 1.)
    m = [v*min(left, right) for v,left,right in zip(m, [1.,*scales], [*scales,1.])]
    return m


def transition_sampler(curve):
    """Evaluate editor progress and its slope at one normalized segment height."""
    points = curve or ((0., 0.), (1., 1.))
    xs, ys = zip(*points)
    slopes = _slopes(xs, ys, flat_ends=True)

    def sample(x):
        i = min(len(xs)-2, max(0, bisect_left(xs, x)-1))
        h = xs[i+1]-xs[i]
        u = (x-xs[i])/h
        # Cubic Hermite polynomial and its derivative w.r.t. local stop height.
        delta = ys[i+1]-ys[i]
        a = h*(slopes[i]+slopes[i+1])-2*delta
        b = 3*delta-h*(2*slopes[i]+slopes[i+1])
        c = h*slopes[i]
        return ((a*u+b)*u+c)*u+ys[i], ((3*a*u+2*b)*u+c)/h

    return sample


def transition_average(sample, knots, left, right):
    """Mean dose through a physical layer, split at every authored Hermite knot."""
    # Simpson's rule is exact for a cubic. Never extrapolate either adjoining
    # pair across their common stop, including layers that straddle that stop.
    lo, hi = max(0., left), min(1., right)
    if hi <= lo:
        return float(left >= 1.)
    cuts = [lo, *(x for x, _ in knots if lo < x < hi), hi]
    area = sum((b-a)*(sample(a)[0]+4*sample((a+b)/2)[0]+sample(b)[0])/6
               for a, b in zip(cuts, cuts[1:]))
    return (area + max(0., right-1.)) / (right-left)


def _curve_pieces(curve, ascending):
    xs = [p[0] for p in curve] if curve else (0., 1.)
    sample = transition_sampler(curve)

    def crossing(y):
        lo, hi = 0., 1.
        for _ in range(48):
            mid = (lo+hi)/2
            if sample(mid)[0] < y:
                lo = mid
            else:
                hi = mid
        return (lo+hi)/2

    # Native custom curves clamp at 10–90%. Native LINEAR ranges accept any
    # ratio strictly between 0 and 1. At project precision .0001 is the
    # closest legal approach to a pure stop, on both sides of the same spool.
    # Studio forces the last layer of a gradient run to pure if the
    # dominant spool has the lower physical ID. A descending pair's central
    # Hermite must end before that switch, or a 90% band can flash 100%.
    start, end = crossing(.1), crossing(.9 if ascending else .475)
    pieces = []

    def linear(lo, hi):
        y0, y1 = sample(lo)[0], sample(hi)[0]
        # For the cubic between adjacent knots these two control-polygon
        # distances bound its maximum deviation from the straight chord.
        h = hi-lo
        chord = y1-y0
        err = max(abs(h*sample(lo)[1]-chord), abs(h*sample(hi)[1]-chord))/3
        if err > .0125:
            mid = (lo+hi)/2
            linear(lo, mid)
            linear(mid, hi)
            return
        limits = [min(.9999, max(.0001, round(1-y, 4))) for y in (y0, y1)]
        pieces.append((hi, dict(range=limits, points=[])))

    def tail(lo, hi):
        knots = [lo, *(x for x in xs if lo < x < hi), hi]
        for left, right in zip(knots, knots[1:]):
            linear(left, right)

    def fixed(lo, hi, first_y, last_y):
        # Piecewise constant sublayers are independent of Studio's run-end
        # override. Nearest ratio levels retain exact joins and monotonically
        # approach the shared spool without a single-layer pure-colour flash.
        count = max(1, ceil(round(last_y-first_y, 8)/(.025 if ascending else .05)))
        step = (last_y-first_y)/count
        # On the lower-ID starting side keep the pure spool at the stop.
        # Between two native ramps centered bins need no extra endpoint slots.
        for i in range(count+1 if ascending else count):
            y = first_y + (i if ascending else i+.5)*step
            boundary = hi if i == (count if ascending else count-1) else crossing(y+step/2)
            ratio = min(.9999, max(.0001, round(1-y,4)))
            if boundary > lo:
                pieces.append((boundary, dict(range=[ratio, ratio], points=[], fixed=ratio)))
            lo = boundary

    if ascending:
        fixed(0., start, 0., .1)
    else:
        tail(0., start)
    knots = [start, *(x for x in xs if start < x < end), end]
    anchors = []
    for x in knots:
        progress, slope = sample(x)
        local = round((x-start)/(end-start), 4)
        ratio = min(.9, max(.1, round(1-progress, 4)))
        tangent = round(-slope*(end-start), 4)
        anchor = [local, ratio, tangent, tangent]
        if anchors and local == anchors[-1][0]:
            if local:
                anchors[-1] = anchor
        else:
            anchors.append(anchor)
    pieces.append((end, dict(range=[anchors[0][1], anchors[-1][1]], points=anchors)))
    if ascending:
        tail(end, 1.)
    else:
        # The final native linear ramp can safely end at the lower-ID spool.
        # Use the longest suffix that follows every authored Hermite span to
        # within two ratio points. The Bezier control polygon bounds a cubic
        # over its full interval, including bends between the sampled knots.
        def fits_suffix(lo):
            y0 = sample(lo)[0]
            chord = (1-y0)/(1-lo)
            knots = [lo, *(x for x in xs if lo < x < 1), 1.]
            for left, right in zip(knots, knots[1:]):
                h = (right-left)/4
                for j in range(4):
                    x = left+j*h
                    y, m = sample(x)
                    yy, mm = sample(x+h)
                    d = y-y0-chord*(x-lo)
                    dd = yy-y0-chord*(x+h-lo)
                    if max(abs(d), abs(d+h*(m-chord)/3), abs(dd-h*(mm-chord)/3), abs(dd)) > .02:
                        return False
            return True

        last_start = next(crossing(y/1000) for y in range(475, 1000, 10) if fits_suffix(crossing(y/1000)))
        last_ratio = sample(last_start)[0]
        if last_start > end:
            fixed(end, last_start, .475, last_ratio)
        pieces.append((1., dict(range=[max(.0001,round(1-last_ratio,4)),.0001], points=[])))
    return pieces


@lru_cache(maxsize=256)
def _compiled_curve(curve, ascending):
    return _curve_pieces(curve, ascending)


@lru_cache(maxsize=512)
def _ramp_pieces(curve, ascending, count, version=1, first=False, last=False, guarded=False):
    """Native runs and their support in one authored interval, before layer snapping."""
    sample = transition_sampler(curve)

    def crossing(y):
        lo, hi = 0., 1.
        for _ in range(40):
            mid = (lo+hi)/2
            if sample(mid)[0] < y:
                lo = mid
            else:
                hi = mid
        return (lo+hi)/2

    def hermite(start, end):
        # Reparameterize the editor's cubic over the native curve's 10–90% domain.
        points = []
        for x in [start, *(x for x, _ in curve if start < x < end), end]:
            y, slope = sample(x)
            t = round((x-start)/(end-start), 4)
            m = round(-slope*(end-start), 4)
            point = [t, max(.1, min(.9, round(1-y, 4))), m, m]
            if points and points[-1][0] == t:
                if t:
                    points[-1] = point
            else:
                points.append(point)
        return dict(range=[points[0][1], points[-1][1]], points=points)

    if version in (5, 6) and count == 5:
        # A shared stop needs two reusable doses per side. Only interrupt
        # fixed mixes: Studio restarts a native Z curve after a gap.
        def mix(a):
            return dict(range=[a, a], points=[], fixed=a)

        def line(a, b):
            return dict(range=[a, b], points=[])

        left, start, end, right = map(crossing, (.01, .1, .9, .99))
        # With a lower-numbered destination Studio drops the other spool
        # on the final layer once the destination dominates. End just on
        # the safe side of 50%, before that forced solid perimeter.
        if guarded:
            end = crossing(.4975)
        # At the very bottom and top there is no neighbouring pair. Use
        # uninterrupted gradients unless the author drew a low-dose bend.
        bottom = first and not any(y <= .1 for _, y in curve[1:-1])
        top = last and not any(y >= .9 for _, y in curve[1:-1])
        return [(0., left, line(.9975, .99) if bottom else mix(.99)),
                (left, start, line(.99, .9) if bottom else mix(.9)),
                (start, end, hermite(start, end)),
                (end, right, line(.1, .01) if top else mix(.1)),
                (right, 1., line(.01, .0025) if top else mix(.01))]

    if version in (4, 5):
        # Studio's native cubic is bounded to 10..90%. Keep its complete
        # usable domain continuous. Outside it, even vanishingly thin minority
        # sublayers still draw a full-width perimeter along sloped walls.
        start, end = crossing(.1), crossing(.9)
        center = (start, end, hermite(start, end))
        if count == 1:
            return [center]
        if count == 5:
            # A short, uninterrupted native linear gradient on either side
            # halves the dose of the last visible line. Never pulse a native
            # gradient: Studio restarts the range after a gap.
            left, right = crossing(.05), crossing(.95)
            return [(0., left, dict(range=[.95, .95], points=[], fixed=.95)),
                    (left, start, dict(range=[.95, .9], points=[])),
                    center,
                    (end, right, dict(range=[.1, .05], points=[])),
                    (right, 1., dict(range=[.05, .05], points=[], fixed=.05))]
        return [(0., start, dict(range=[.9, .9], points=[], fixed=.9)),
                center,
                (end, 1., dict(range=[.1, .1], points=[], fixed=.1))]

    if version == 3:
        # Keep one uninterrupted Studio run per ordinary interval. The range
        # parser requires open endpoints. Both sides of a stop approach the
        # same spool, leaving 0.25% headroom for sublayer Z rounding.
        def line(a, b):
            return dict(range=[a, b], points=[])

        if not curve:
            return [(0., 1., line(.9975, .0025))]

        # Studio clips Hermite values to [0.1, 0.9], even with explicit
        # tangents. Use its linear gradient outside those crossings, matching
        # the exact endpoint ratios of the rescaled interior curve.
        start, end = crossing(.1), crossing(.9)
        return [(0., start, line(.9975, .9)),
                (start, end, hermite(start, end)),
                (end, 1., line(.1, .0025))]

    if version == 2:
        if count == 1:
            # With only one slot there is no independently addressable edge
            # mix. Keep a single continuous run instead of wide pure caps.
            if not curve:
                return [(0., 1., dict(range=[.975, .025], points=[]))]
            return [(0., 1., hermite(0., 1.))]

        start, end = crossing(.1), crossing(.9)
        center = hermite(start, end)
        if curve:
            # The two tails use the actual authored curve, including holds.
            minority = .1
        else:
            if not ascending:
                # Studio forces the final layer of a descending run to pure.
                # End nearer the stop than the 10% Hermite limit permits.
                # For a symmetric line between (x,q) and (1-x,1-q) this
                # cutoff equalizes the peak chord error and the endpoint
                # error against smoothstep (both about 0.0204).
                start = .155554
                end = 1. - start
            # Density increases linearly from 0 to 1 over the edge. Match
            # its total minority dose to the editor's smoothstep integral:
            # q*x/2 = integral(3t^2 - 2t^3, t=0..x).
            minority = round(start*start*(2-start), 4)
        major = round(1-minority, 4)
        if not curve and not ascending:
            center = dict(range=[major, minority], points=[])
        return [(0., start, dict(range=[major, major], points=[], fixed=major)),
                (start, end, center),
                (end, 1., dict(range=[minority, minority], points=[], fixed=minority))]

    # Version 1 must still reproduce the recipes in existing Studio projects
    # exactly so read_chains can validate ownership before migrating a bank.
    # Keep a 2.5% floor on minority sublayers. Below it a thin layer can
    # round to zero at G-code precision. The extremes use the pure spool.
    if count == 1:
        if curve:
            start, end = crossing(.1), crossing(.9)
            return [(start, end, hermite(start, end))]
        # Trim the flat ends of the default S curve when only one slot fits.
        return [(.115, .885, dict(range=[.975, .025], points=[]))]

    # Studio can force the LAST layer of a gradient run to the pure lower-ID
    # spool. End interior runs with the higher-ID spool dominant. At the other
    # end use a constant small step or a ramp ending at the actual pure cap.
    start = crossing(.1)
    if ascending:
        end = crossing(.9)
        return [(crossing(.025), start, dict(range=[.95,.95], points=[], fixed=.95)),
                (start, end, hermite(start, end)),
                (end, crossing(.9875), dict(range=[.1,.025], points=[]))]

    middle = crossing(.475)
    # Fit a terminal straight range to the remaining cubic, retaining a pure
    # cap. Include authored knots in the error test even on very short spans.
    xs = [middle+(1-middle)*i/64 for i in range(65)] + [x for x, _ in curve if x > middle]
    samples = [(x,sample(x)[0]) for x in xs]
    def error(end):
        slope = .5/(end-middle)
        return max(abs((.475+slope*(x-middle) if x < end else 1.)-y) for x, y in samples)
    end = min((middle+(1-middle)*i/128 for i in range(1,129)), key=error)
    if error(end) > .06:
        # A late bend or a plateau cannot be fitted by a single line. Keep
        # the custom curve through 90% and terminate on the shared pure color.
        end = crossing(.9)
        split = crossing(.05)
        return [(crossing(.0125), split, dict(range=[.975,.95], points=[])),
                (split, start, dict(range=[.95,.9], points=[])),
                (start, end, hermite(start, end))]
    return [(crossing(.0125), start, dict(range=[.975,.9], points=[])),
            (start, middle, hermite(start, middle)),
            (middle, end, dict(range=[.525,.025], points=[]))]


def transition_count(slots):
    return sum(a != b for a, b in zip(slots, slots[1:]))


def interval_gradient(curve, per_part):
    """Convert the upper color's share to Studio's first-component ratio."""
    points = [[x, round(1-y, 4)] for x, y in curve]
    limits = [points[0][1], points[-1][1]] if points else [1., 0.]
    return dict(range=limits, points=points if len(points) > 2 else [], perPart=per_part)


def ramp_runs(chain, *, include_holds=False):
    positions = chain["positions"]
    for i, pair in enumerate(zip(chain["slots"], chain["slots"][1:])):
        z, dz = positions[i], positions[i+1]-positions[i]
        if chain.get("rampVersion") == 7:
            # Each non-solid interval owns one independent Studio gradient.
            # The same pair can occur again at a different height.
            if pair[0] != pair[1]:
                yield z, positions[i+1], pair, interval_gradient(chain["curves"][i], chain["perPart"])
            elif include_holds:
                yield z, positions[i+1], pair, None
            continue
        if pair[0] == pair[1]:
            # Only the painter needs these positions. Keep the same number of
            # entries per interval for its shared-boundary and shoulder indices.
            if include_holds:
                bands = chain["rampBands"]
                for j in range(bands):
                    yield z+dz*j/bands, z+dz*(j+1)/bands, pair, None
            continue
        curve = tuple(map(tuple, chain["curves"][i]))
        for lo, hi, recipe in _ramp_pieces(curve, pair[0] < pair[1], chain["rampBands"],
                                           chain.get("rampVersion", 1), first=i == 0, last=i+2 == len(positions),
                                           guarded=i in chain.get("guardedSegments", ())):
            yield z+lo*dz, z+hi*dz, pair, dict(recipe, perPart=chain["perPart"])


def smooth_chain(chain, budget):
    """Allocate native runs without replacing an authored bend with a straight chord."""
    record = {k: chain[k] for k in ("slots", "positions", "curves", "perPart")}
    transitions = transition_count(record["slots"])
    if not transitions:
        raise ValueError("全程同色时请直接选择该耗材。 / Assign the single filament directly.")
    available = budget // transitions
    count = 5 if available >= 5 else 3 if available >= 3 else 1
    if count < 5:
        return dict(record, rampBands=count, rampVersion=5)
    # Studio prints sublayers in physical slot order. A low and a high
    # neighbour can occupy opposite faces of the same shared-colour layer.
    # Keep the stop indices with the recipe so renumbering a palette cannot
    # change which native slots belong to this chain.
    slots = record["slots"]
    bridges = [i for i, (a, b, c) in enumerate(zip(slots, slots[1:], slots[2:]), 1)
               if min(a, c) < b < max(a, c)]
    spare = budget - count*transitions
    if bridges and spare < len(bridges):
        return dict(record, rampBands=count, rampVersion=5)
    if bridges:
        record["bridgeStops"] = bridges
    # Give junction spacing priority. Only descending runs with a shared
    # upper endpoint need additional doses, never the final exterior tip.
    guards = [i for i, (a, b) in enumerate(zip(slots, slots[1:-1])) if a > b]
    if guards and spare-len(bridges) >= len(guards)*len(GUARD_RATIOS):
        record["guardedSegments"] = guards
    return dict(record, rampBands=count, rampVersion=6)


def upgrade_ramps(config, owner):
    """Rewrite only this recipe's private helper slots in a standalone export."""
    from mixing import DEFAULT_STUDIO, catalog, compact_chain_recipes, set_recipe
    chains = read_chains(config)
    chain = chains[owner]
    if not chain.get("rampBands") or chain.get("copies"):
        return config
    from mix_config import expand
    available = chain_slot_ids(chain)
    size = len(config["filament_colour"])
    mixed = sum(str(v).lower() in ("true", "1") for v in config["filament_is_mixed"])
    free = min(64-mixed, 96-size)
    # Build the coverage bank in a temporary ID range. Reuse the private
    # slots in order, preserving the owner even in a noncontiguous palette.
    record, recipes = compact_chain_recipes(chain, size+1, lambda s: config["filament_colour"][s-1],
                                             catalog(DEFAULT_STUDIO), len(available)+free)
    missing = len(recipes)-len(available)
    if missing > 0:
        if missing > free:
            return config
        donors = [(config, i, i) for i in range(size)]
        donors.extend((config, pair[0]-1, None) for pair, *_ in recipes[len(available):])
        result = expand(config, donors)
        available.extend(range(size+1, size+missing+1))
    else:
        result = {key: value.copy() if isinstance(value, list) else value for key,value in config.items()}
    ids = {s:s for s in chain["slots"]}
    for i, recipe in enumerate(recipes):
        ids[size+1+i] = available[i]
        set_recipe(result, available[i]-1, *recipe)
    chains[owner] = remap_chain(record, ids)
    write_chains(result, chains)
    # Only remove obsolete trailing helpers. Renumbering later materials can
    # invalidate saved paint, locked mappings or an existing project's slots.
    spare = set(available[len(recipes):])
    while size in spare:
        size -= 1
    if size < len(config["filament_colour"]):
        result = expand(result, [(result, i, i) for i in range(size)])
    return result


GUARD_RATIOS = (.2, .3, .4, .5)


def guard_slots(chain):
    """The 10% level is already in the adjacent pair's ordinary support."""
    start = transition_count(chain["slots"])*chain.get("rampBands", 0) + len(chain.get("bridgeStops", []))
    count = len(GUARD_RATIOS)
    for i in chain.get("guardedSegments", []):
        offset = transition_count(chain["slots"][:i+1])*5
        yield i, [chain["segments"][offset+3], *chain["segments"][start:start+count]]
        start += count


def bridge_slots(chain):
    """Fixed three-spool helpers follow the ordinary runs, outside the height map."""
    start = transition_count(chain["slots"])*chain["rampBands"]
    return dict(zip(chain.get("bridgeStops", []), chain["segments"][start:]))


def chain_native_bands(chain):
    """Yield native recipes in slot order. Only the height runs have an end."""
    if chain.get("rampBands"):
        for _, end, pair, recipe in ramp_runs(chain):
            yield end, pair, recipe
        for i in chain.get("bridgeStops", []):
            yield None, tuple(chain["slots"][i-1:i+2]), dict(fixed=(.01, .98, .01))
        for i in chain.get("guardedSegments", []):
            for dose in GUARD_RATIOS:
                yield None, tuple(chain["slots"][i:i+2]), dict(range=[dose, dose], points=[], fixed=dose)
        return
    positions = chain["positions"]
    for i, pair in enumerate(zip(chain["slots"], chain["slots"][1:])):
        start, end = positions[i:i+2]
        if chain.get("layerCoverage"):
            if pair[0] == pair[1]:
                continue
            yield end, pair, dict(range=[.5, .5], points=[], fixed=.5, perPart=chain["perPart"])
            continue
        if "curves" not in chain:
            yield end, pair, dict(range=[.9, .1], points=[], perPart=False)
            continue
        curve = tuple(map(tuple, chain["curves"][i]))
        for local_end, recipe in _compiled_curve(curve, pair[0] < pair[1]):
            yield start+(end-start)*local_end, pair, dict(recipe, perPart=chain["perPart"])


def native_print_bands(chain, bank=0):
    slots = chain["segments"] if bank == 0 or chain.get("layerCoverage") else chain["copies"][bank-1]
    ends = [end for end, _, _ in chain_native_bands(chain) if end is not None]
    return ends[:-1], slots[:len(ends)]


def chain_slot_ids(chain):
    banks = [chain["segments"], *chain.get("copies", [])]
    slots = [s for bank in banks for s in bank]
    slots.extend(s for _, s in chain.get("coverage", []))
    slots.extend(s for _, _, s in chain.get("midpoints", []))
    slots.extend(s for _, _, _, s in chain.get("levels", []))
    return list(dict.fromkeys(slots))


# Studio accepts a mixed recipe with the same physical tool twice. Its emitter
# visits that tool once and uses the first component's height. Keep the first
# weight exactly one at double precision and the required second weight positive.
COVERAGE_RATIOS = "1,0.000000000000000001"
COVERAGE_STEPS = (1, 7, 2, 6, 3, 5)
# Steps are eighths of the second filament. Half steps are exact in binary.
# Keep the minimum mixed dose at 1/8 even with a large palette.
INTERIOR_STEPS = (1.5, 6.5, 2.5, 5.5, 3.5, 4.5)


@lru_cache(maxsize=4096)
def coverage_leaf(physical, owner):
    """Encode ownership in a native uniform-color subdivision when no mixed slot is free."""
    from project import leaf_code
    leaf = leaf_code(physical)
    # The two bounding subdivisions distinguish this form from ordinary band
    # cuts. Five ternary edge choices carry the owner (Studio has <=96 slots).
    tree = leaf * 4 + "3"
    for _ in range(5):
        owner, edge = divmod(owner, 3)
        tree += leaf + "159"[edge]
    return tree + leaf * 2 + "A"


def coverage_markers(chains):
    return {coverage_leaf(base, owner): owner for owner, chain in chains.items() for base in set(chain["slots"])}


def _fixed_coverage(chain):
    """Map the fraction of the second spool to each certified fixed recipe, in both directions."""
    result = {}
    def add(a, b, fraction, slot):
        result.setdefault((a,b), {})[round(fraction, 4)] = slot
        result.setdefault((b,a), {})[round(1-fraction, 4)] = slot
    for s, (_, pair, native) in zip(chain["segments"], chain_native_bands(chain)):
        first = native.get("fixed")
        if len(pair) == 2 and first is not None and .1 <= first <= .9:
            add(*pair, 1-first, s)
    for a, b, s in chain.get("midpoints", []):
        add(a, b, .5, s)
    for a, b, step, s in chain.get("levels", []):
        add(a, b, step/8, s)
    return result


def coverage_levels(cfg, owner, a, b, pure, middle):
    """Return printable (second spool fraction, native slot) levels, using -base for a pure marker."""
    if a == b:
        return [(0., pure.get(a, -a)), (1., pure.get(a, -a))]
    levels = _fixed_coverage(read_chains(cfg)[owner]).get((a,b), {}).copy()
    if (a,b) in middle:
        levels[.5] = middle[a,b]
    levels[0.] = pure.get(a, -a)
    levels[1.] = pure.get(b, -b)
    return sorted(levels.items())


def ensure_coverage_slots(cfg, owner, expand_palette=True, *, refine=False):
    """Return owner-specific pure and mixed slots, allocating finer weights as capacity allows."""
    from mix_config import expand
    from mixing import DEFAULT_STUDIO, catalog, continuous_pair_colors, set_recipe
    chains = read_chains(cfg)
    chain = chains[owner]
    aliases = dict(chain.get("coverage", []))
    fixed = _fixed_coverage(chain)
    middle = {pair: weights[.5] for pair, weights in fixed.items() if .5 in weights}
    if not expand_palette:
        return cfg, aliases, middle
    stops = chain["slots"]
    pure = [(s, s, 0) for s in dict.fromkeys(stops) if s not in aliases]
    pairs = list(dict.fromkeys(tuple(sorted(pair)) for pair in zip(stops, stops[1:]) if pair[0] != pair[1]))
    mids = [(a,b,4) for a,b in pairs if (a,b) not in middle]
    finer = [(a,b,step) for step in COVERAGE_STEPS for a,b in pairs
             if not any(abs(step/8-f) <= .0125 for f in fixed.get((a,b), {}))]
    size = len(cfg["filament_colour"])
    mixed = sum(str(v).lower() in ("true", "1") for v in cfg["filament_is_mixed"])
    capacity = max(0, min(64-mixed, 96-size))
    missing = (pure + mids + finer)[:capacity]
    if refine and chain.get("layerCoverage") and len(missing) < capacity:
        # Refine only a complete bank. A partial one biases one direction or
        # color pair, and must never displace an ordinary level or pure alias.
        interior = [(a,b,step) for step in INTERIOR_STEPS for a,b in pairs
                    if step/8 not in fixed.get((a,b), {})]
        if len(missing) + len(interior) <= capacity:
            missing.extend(interior)
    if not missing:
        return cfg, aliases, middle
    donors = [(cfg, i, i) for i in range(size)] + [(cfg, a-1, None) for a, _, _ in missing]
    result = expand(cfg, donors)
    extra = list(chain.get("midpoints", []))
    levels = list(chain.get("levels", []))
    # Predict all distinct weights of a given pair together. Loading calibration
    # and launching the pigment engine per weight dominates large project exports.
    palette = cfg["filament_colour"]
    colors = {}
    for a, b in pairs:
        steps = [step for x,y,step in missing if (x,y) == (a,b)]
        if steps:
            shades = continuous_pair_colors([palette[a-1], palette[b-1]], [1-step/8 for step in steps], catalog(DEFAULT_STUDIO))
            colors.update({(a,b,step): shade for step,shade in zip(steps, shades, strict=True)})
    for index, (a, b, step) in enumerate(missing, size):
        color = cfg["filament_colour"][a-1]
        if a == b:
            aliases[a] = index + 1
            set_recipe(result, index, (a, a), [100, 0], color)
            result["filament_mixed_sublayer_ratios"][index] = COVERAGE_RATIOS
        else:
            set_recipe(result, index, (a, b), [100-12.5*step, 12.5*step], colors[a,b,step])
            if step == 4:
                middle[a,b] = middle[b,a] = index + 1
                extra.append([a, b, index + 1])
            else:
                levels.append([a,b,step,index+1])
    chains[owner] = dict(chain, coverage=[[a,s] for a,s in aliases.items()])
    if extra:
        chains[owner]["midpoints"] = extra
    if levels:
        chains[owner]["levels"] = levels
    write_chains(result, chains)
    return result, aliases, middle


def ensure_chain_banks(cfg, owner, count):
    """Append whole banks for independently painted parts before export."""
    from mix_config import expand
    chains = read_chains(cfg)
    chain = chains[owner]
    if chain.get("layerCoverage"):
        return cfg
    banks = chain.get("copies", [])
    missing = count-1-len(banks)
    if missing <= 0:
        return cfg
    slots = chain["segments"]
    size = len(cfg["filament_colour"])
    mixed = sum(str(v).lower() in ("true", "1") for v in cfg["filament_is_mixed"])
    varying = {s for s, (_, _, g) in zip(slots, chain_native_bands(chain)) if "fixed" not in g}
    if missing*len(varying) > min(64-mixed, 96-size):
        raise ValueError("逐零件渐变需要独立混色槽，项目耗材数量已达上限。 / Per-part gradients exceed the project's mixed filament limit.")
    donors = [(cfg, i, i) for i in range(size)]
    copies = list(banks)
    for _ in range(missing):
        bank = []
        for s in slots:
            if s in varying:
                donors.append((cfg, s-1, None))
                bank.append(len(donors))
            else:
                bank.append(s)
        copies.append(bank)
    result = expand(cfg, donors)
    chains[owner] = dict(chain, copies=copies)
    write_chains(result, chains)
    return result


# Studio retains its native process notes when it resaves a project and drops
# unrecognised JSON fields. Keep the recipe index alongside any user-written notes.
CHAIN_PREFIX = "[PandaKit gradient chains v1] "


def _read_coverage(cfg, record, chain):
    """Only fold helpers whose current Studio components and fixed weights still match."""
    base_slots = set(chain["slots"])
    neighbors = {tuple(sorted(pair)) for pair in zip(chain["slots"], chain["slots"][1:]) if pair[0] != pair[1]}
    owned = set(chain_slot_ids(chain))
    seen = set()
    for field, width in (("coverage", 2), ("midpoints", 3), ("levels", 4)):
        records = record.get(field, [])
        if not isinstance(records, list):
            raise ValueError("Invalid coverage index")
        for entry in records:
            if not isinstance(entry, list) or len(entry) != width:
                raise ValueError("Invalid coverage record")
            # All slot IDs stay integers. Only the mix step may be a half step.
            ids = (entry[0], entry[1], entry[3]) if field == "levels" else entry
            if any(type(v) != int for v in ids):
                raise ValueError("Invalid coverage record")
            a, slot = entry[0], entry[-1]
            if field == "coverage":
                b, step = a, 0
                if a not in base_slots:
                    raise ValueError("Invalid pure gradient base")
            else:
                b = entry[1]
                step = 4 if field == "midpoints" else entry[2]
                if tuple(sorted((a, b))) not in neighbors:
                    raise ValueError("Invalid gradient coverage pair")
                if field == "levels" and not ((type(step) == int and step in COVERAGE_STEPS) or
                                              (type(step) == float and step in INTERIOR_STEPS)):
                    raise ValueError("Invalid gradient coverage step")
            identity = (a, b, step) if a <= b else (b, a, 8-step)
            if (identity in seen or slot in owned or not 1 <= slot <= len(cfg["filament_is_mixed"])
                    or tuple(map(int, cfg["filament_mixed_components"][slot-1].split(","))) != (a, b)
                    or read_gradient(cfg, slot-1) is not None):
                raise ValueError("Invalid native coverage slot")
            weights = [float(v) for v in cfg["filament_mixed_sublayer_ratios"][slot-1].split(",")]
            if len(weights) != 2 or any(not isfinite(w) or w <= 0 for w in weights):
                raise ValueError("Invalid coverage weights")
            if field == "coverage":
                matches = weights == [1., 1e-18]
            elif field == "midpoints":
                matches = weights[0] == weights[1]
            else:
                matches = abs(weights[1]/sum(weights)-step/8) <= .000001
            if not matches:
                raise ValueError("Changed native coverage weights")
            owned.add(slot)
            seen.add(identity)
        if records:
            chain[field] = records


def read_chains(cfg):
    """Only claim native slots whose complete, ordered segment recipe still matches."""
    notes = cfg.get("process_notes", "")
    tail = notes.rsplit("\n", 1)[-1] if isinstance(notes, str) else ""
    if not tail.startswith(CHAIN_PREFIX):
        return {}
    try:
        records = json.loads(tail[len(CHAIN_PREFIX):])
    except ValueError:
        return {}
    if not isinstance(records, list):
        return {}
    result, taken = {}, set()
    flags = cfg.get("filament_is_mixed", [])
    components = cfg.get("filament_mixed_components", [])
    for record in records:
        try:
            slots, segments = record["slots"], record["segments"]
            if not isinstance(slots, list) or not isinstance(segments, list):
                continue
            chain = dict(slots=slots, positions=checked_positions(record["positions"], len(slots)), segments=segments)
            if "curves" in record:
                chain["curves"] = checked_curves(record["curves"], len(slots)-1, direct=record.get("rampVersion") == 7,
                                                   coverage=record.get("layerCoverage") is True)
                if type(record.get("perPart")) is not bool:
                    continue
                chain["perPart"] = record["perPart"]
            if "layerCoverage" in record:
                if record["layerCoverage"] is not True or "curves" not in chain:
                    continue
                chain["layerCoverage"] = True
            if "rampBands" in record:
                count = record["rampBands"]
                allowed = (1, 3, 5) if record.get("rampVersion") in (4, 5, 6) else (1, 3)
                if type(count) != int or count not in allowed or "curves" not in chain or chain.get("layerCoverage"):
                    continue
                chain["rampBands"] = count
            if "rampVersion" in record:
                version = record["rampVersion"]
                if "rampBands" not in chain or type(version) != int or version not in (2, 3, 4, 5, 6, 7):
                    continue
                if version in (3, 7) and chain["rampBands"] != 1:
                    continue
                if version >= 3 and any(k in record for k in ("levels", "coverage", "midpoints")):
                    continue
                if version == 6 and chain["rampBands"] != 5:
                    continue
                chain["rampVersion"] = version
            if "bridgeStops" in record:
                stops = record["bridgeStops"]
                if (chain.get("rampVersion") != 6 or not isinstance(stops, list)
                        or any(type(i) != int or not 0 < i < len(slots)-1 or len(set(slots[i-1:i+2])) < 3
                               for i in stops) or sorted(set(stops)) != stops):
                    continue
                chain["bridgeStops"] = stops
            if "guardedSegments" in record:
                guards = record["guardedSegments"]
                if (chain.get("rampVersion") != 6 or not isinstance(guards, list)
                        or any(type(i) != int or not 0 <= i < len(slots)-2 or slots[i] == slots[i+1] for i in guards)
                        or sorted(set(guards)) != guards):
                    continue
                chain["guardedSegments"] = guards
            copies = record.get("copies", [])
            if not isinstance(copies, list) or any(not isinstance(bank, list) for bank in copies):
                continue
            if copies:
                if not chain.get("perPart") or chain.get("layerCoverage"):
                    continue
                chain["copies"] = copies
            _read_coverage(cfg, record, chain)
            native_ids = chain_slot_ids(chain)
            if (any(type(s) != int or not 1 <= s <= len(flags) for s in slots + native_ids)
                    or any(str(flags[s-1]).lower() in ("true", "1") for s in slots)
                    or any(str(flags[s-1]).lower() not in ("true", "1") for s in native_ids)
                    or not chain.get("layerCoverage") and len(set(segments)) != len(segments)
                    or taken.intersection(native_ids)
                    or not transition_count(slots)
                    or not chain.get("layerCoverage") and chain.get("rampVersion") not in (5, 6, 7)
                    and transition_count(slots) < len(slots)-1):
                continue
            expected = list(chain_native_bands(chain))
            if any(len(bank) != len(expected) for bank in [segments, *copies]):
                continue
            distinct = set()
            valid = True
            for bank in [segments, *copies]:
                for primary, s, (_, pair, grad) in zip(segments, bank, expected):
                    actual = tuple(int(v) for v in components[s-1].split(","))
                    if actual != pair and not (chain.get("layerCoverage") and actual == pair[::-1]):
                        valid = False
                        break
                    if "fixed" in grad:
                        weights = [float(v) for v in cfg["filament_mixed_sublayer_ratios"][s-1].split(",")]
                        fixed = grad["fixed"]
                        target = fixed if len(pair) == 3 else (fixed, 1.-fixed)
                        if (s != primary or read_gradient(cfg, s-1) is not None or len(weights) != len(target)
                                or chain.get("layerCoverage") and weights[0] != weights[1]
                                or not all(isfinite(w) and w > 0 for w in weights)
                                or any(abs(w/sum(weights)-t) >= .000051 for w,t in zip(weights,target))):
                            valid = False
                            break
                    else:
                        saved = read_gradient(cfg, s-1)
                        # 0.8.101 used near-pure defaults for the same empty curve.
                        if (chain.get("rampVersion") == 7 and grad["range"] == [1, 0]
                                and not grad["points"] and saved == dict(grad, range=[.9975, .0025])):
                            saved = grad
                        if s in distinct or s in set(segments) and s != primary or saved != grad:
                            valid = False
                            break
                    distinct.add(s)
            if not valid:
                continue
            result[segments[0]] = chain
            taken.update(native_ids)
        except (TypeError, ValueError, IndexError, KeyError, AttributeError):
            continue
    return result


def paint_recipes(cfg):
    """Include standalone two-color slots in the painter only, never in chain metadata."""
    recipes = read_chains(cfg)
    owned = {s for chain in recipes.values() for s in chain_slot_ids(chain)}
    flags = cfg.get("filament_is_mixed", [])
    for slot, components in enumerate(cfg.get("filament_mixed_components", []), 1):
        if slot in owned or slot > len(flags) or str(flags[slot-1]).lower() not in ("1", "true"):
            continue
        grad = read_gradient(cfg, slot-1)
        if not grad:
            continue
        ends = grad["range"] if not grad["points"] else [grad["points"][0][1], grad["points"][-1][1]]
        if not any(y in (0, 1) for y in ends):
            continue
        try:
            a, b = map(int, components.split(","))
        except (AttributeError, ValueError):
            continue
        if a == b or any(not 1 <= s <= len(flags) or str(flags[s-1]).lower() in ("1","true") for s in (a,b)):
            continue
        # Only the ends affect paint. Leave the original native curve, tangents
        # and component order intact, even when the first spool is at the top.
        curve = [[i, round(1-y, 4)] for i, y in enumerate(ends)]
        recipes[slot] = dict(slots=[a,b], positions=[0,1], segments=[slot], curves=[curve],
                             perPart=grad["perPart"], rampBands=1, rampVersion=7)
    return recipes


def write_chains(cfg, chains):
    notes = cfg.get("process_notes", "")
    head, _, tail = notes.rpartition("\n")
    if tail.startswith(CHAIN_PREFIX):
        notes = head
    if chains:
        line = CHAIN_PREFIX + json.dumps(list(chains.values()), separators=(",", ":"))
        notes = notes + "\n" + line if notes else line
    cfg["process_notes"] = notes


def remap_chain(chain, ids):
    result = dict(chain, slots=[ids[s] for s in chain["slots"]], segments=[ids[s] for s in chain["segments"]])
    if "copies" in chain:
        result["copies"] = [[ids[s] for s in bank] for bank in chain["copies"]]
    if "coverage" in chain:
        result["coverage"] = [[ids[base], ids[alias]] for base, alias in chain["coverage"]]
    if "midpoints" in chain:
        result["midpoints"] = [[ids[a], ids[b], ids[s]] for a, b, s in chain["midpoints"]]
    if "levels" in chain:
        result["levels"] = [[ids[a], ids[b], step, ids[s]] for a, b, step, s in chain["levels"]]
    return result


def checked_gradient(value, slots):
    """Validate editor input at the four-decimal precision stored by Studio."""
    if value is None:
        return None
    error = "请选择两种基料，并检查渐变范围和曲线点。 / Invalid two-filament gradient."
    if not isinstance(value, dict) or len(slots) != 2:
        raise ValueError(error)
    limits, points = value.get("range"), value.get("points")
    def number(n):
        return type(n) in (float, int) and isfinite(n)
    if (not isinstance(limits, list) or len(limits) != 2
            or not all(number(n) and 0 <= n <= 1 for n in limits)
            or not isinstance(points, list) or len(points) == 1
            or type(value.get("perPart")) is not bool):
        raise ValueError(error)
    anchors = []
    for p in points:
        if (not isinstance(p, list) or len(p) not in (2, 4)
                or not all(number(n) for n in p[:2])
                or not 0 <= p[0] <= 1 or not 0 <= p[1] <= 1
                or p[0] not in (0, 1) and not .1 <= p[1] <= .9
                or any(n is not None and not number(n) for n in p[2:])):
            raise ValueError(error)
        anchor = [round(n, 4) if n is not None else None for n in p]
        if anchors and anchor[0] <= anchors[-1][0]:
            raise ValueError(error)
        anchors.append(anchor[:2] if anchor[2:] == [None, None] else anchor)
    limits = [round(n, 4) for n in limits]
    if anchors:
        for i, point in enumerate((anchors[0], anchors[-1])):
            h, y = point[:2]
            if h == i and (limits[i] in (0, 1) or not .1 <= y <= .9):
                limits[i] = y
    if anchors == [[0, limits[0]], [1, limits[1]]]:
        anchors = []
    return dict(range=limits, points=anchors, perPart=value["perPart"])


def read_gradient(cfg, index):
    def field(key, default=""):
        values = cfg.get(key, [])
        return values[index] if isinstance(values, list) and index < len(values) else default
    if str(field("filament_mixed_gradient", "0")).lower() not in ("1", "true"):
        return None
    # ToolOrdering uses this range for an older project without a stored direction.
    limits = [.1, .9]
    try:
        pair = [float(v) for v in field("filament_mixed_gradient_range").split(",")]
        if len(pair) == 2 and all(0 < n < 1 for n in pair):
            limits = [_PHYSICAL_ENDS.get(n, n) for n in pair]
    except ValueError:
        pass
    points = []
    for segment in field("filament_mixed_gradient_curve").split("|"):
        fields = segment.split(",")
        if len(fields) not in (2, 4):
            continue
        try:
            x, y = map(float, fields[:2])
            if not (isfinite(x) and isfinite(y)):
                continue
            point = [min(1., max(0., x)), min(.9, max(.1, y))]
            tangents = []
            for token in fields[2:]:
                try:
                    tangent = float(token)
                except ValueError:
                    tangent = None
                tangents.append(tangent if tangent is not None and isfinite(tangent) else None)
            if any(n is not None for n in tangents):
                point.extend(tangents)
            points.append(point)
        except ValueError:
            continue
    points.sort(key=lambda p: p[0])
    if points:
        for i, p in enumerate((points[0], points[-1])):
            if p[0] == i and p[1] == min(.9, max(.1, limits[i])):
                p[1] = limits[i]
    if len(points) < 2 or points == [[0, limits[0]], [1, limits[1]]]:
        points = []
    per_part = str(field("filament_mixed_gradient_per_part", "0")).lower() in ("1", "true")
    return dict(range=limits, points=points, perPart=per_part)


def write_gradient(cfg, index, gradient):
    cfg["filament_mixed_gradient"][index] = "1"
    cfg["filament_mixed_gradient_range"][index] = ",".join(
        f"{_NATIVE_ENDS[n]:.5f}" if n in _NATIVE_ENDS else f"{n:.4f}" for n in gradient["range"])
    # Studio constrains the native Hermite interior to 10–90%. The original
    # endpoint ratios remain in the range and drive the physical facet paint.
    cfg["filament_mixed_gradient_curve"][index] = "|".join(
        ",".join("" if n is None else f"{n:.4f}" for n in [x, min(.9, max(.1, y)), *tangents])
        for x, y, *tangents in gradient["points"])
    cfg["filament_mixed_gradient_per_part"][index] = "1" if gradient["perPart"] else "0"


def sample_ratios(gradient, count=65, *, heights=None):
    """Sample component 0 at uniformly spaced Z positions, from bottom to top."""
    if heights is None:
        heights = [i/(count-1) for i in range(count)]
    points = gradient["points"]
    if not points:
        start, end = gradient["range"]
        return [start + (end - start)*t for t in heights]
    x = [p[0] for p in points]
    y = [min(.9, max(.1, p[1])) for p in points]
    secants = [(b - a) / max(1e-12, x[i+1] - x[i]) for i, (a, b) in enumerate(zip(y, y[1:]))]
    # Studio's Fritsch-Carlson limiter uses the arithmetic mean of adjacent slopes.
    slopes = [secants[0], *((a + b)/2 for a, b in zip(secants, secants[1:])), secants[-1]]
    for i, d in enumerate(secants):
        if d == 0:
            slopes[i] = slopes[i+1] = 0.
        else:
            scale = (slopes[i] / d) ** 2 + (slopes[i+1] / d) ** 2
            if scale > 9:
                slopes[i] *= 3 / sqrt(scale)
                slopes[i+1] *= 3 / sqrt(scale)
    result = []
    for t in heights:
        if t <= 0 or t >= 1:
            result.append(points[0 if t <= 0 else -1][1])
            continue
        if t <= x[0] or t >= x[-1]:
            result.append(y[0] if t <= x[0] else y[-1])
            continue
        i = bisect_left(x, t) - 1
        h = max(1e-12, x[i+1] - x[i])
        u = (t - x[i]) / h
        left = points[i][3] if len(points[i]) == 4 and points[i][3] is not None else slopes[i]
        right = points[i+1][2] if len(points[i+1]) == 4 and points[i+1][2] is not None else slopes[i+1]
        ratio = ((2*u**3 - 3*u*u + 1)*y[i] + (u**3 - 2*u*u + u)*h*left
                 + (-2*u**3 + 3*u*u)*y[i+1] + (u**3 - u*u)*h*right)
        result.append(min(.9, max(.1, ratio)))
    return result
