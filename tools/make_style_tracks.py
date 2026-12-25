"""make_style_tracks - the mod's own tracks: five per gate style, 1 Beginner .. 5 Advanced (owner 2026-12-18: "make some
ones yourself. there should be at least 5 tracks for each type of gates (color not included) going from beginner to
advanced. mentioned in their name. Sort them by the track style. mck style tracks should be all advanced and fit inside
2 tennis courts or a basket ball court. use his videos for his home turf for how the tracks should be").

  python tools/make_style_tracks.py [style ...]     -> godot/racemod/tracks/style_<style>_<n>.json (+ index.json entries)
                                                        and plan sheets in work/style_tracks/<style>.png

Each track is laid along a closed course plan (a star loop, a snake of lanes with hairpins, or a figure eight) drawn
inside its venue; gates stand on the straights facing the way they are flown, flags mark the turns (the pole inside
the corner so the line round it runs along both straights) and the style's own pieces (stacks, towers, ladders, dive
gates, hurdles, slaloms, arch rows ...) sit on the longer straights. Every candidate is checked (inside the venue, no
pieces cutting into each other, the path clear of other pieces, gate spacing, flag turns, gates met square) and the
first seed that passes is kept, so the output is fixed for a given script.

MCK style (his home field in fmc1URVdyUs / qEo9h_6dXRs): padded ladders flown low then high, cube towers, rows of low
padded arches, slalom poles, hoops between poles, tight 180s round poles, all inside the tennis pair (36.6 x 36.6 m with
run-off); every one Advanced. (The basketball court, 28 x 15 m, is too tight for a 5 inch layout of this kind.)
"""
import json, math, os, random, sys, zlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import track_shape

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
OUT = ROOT + '/godot/racemod/tracks'
CATALOG = ROOT + '/godot/racemod/gates/catalog.json'
SHEETS = ROOT + '/work/style_tracks'
LEVELS = ['Beginner', 'Easy', 'Intermediate', 'Hard', 'Advanced']

# Venues in zone-relative plan metres (east, north from the zone centre). Medium zone centre: (118.29, -9.04) world.
VENUES = {
    # the field (182.9 x 98.5 m turf), clear of the edges
    'field': {'zone': 'large', 'box': (-82.0, -42.0, 82.0, 42.0), 'posts': [], 'clear': 0.8},
    # tennis pair inside its fence (world x 100..136.58, z -40.58..-4.0), 1.7 m off the fence; net posts kept clear
    'tennis': {'zone': 'medium', 'box': (-16.6, -3.3, 16.6, 29.8),
               'posts': [(-15.545, 13.25), (-2.745, 13.25), (2.745, 13.25), (15.545, 13.25)]},
    # basketball court (28 x 15 m inside 32 x 19 m run-off), the hoop ends kept clear
    'basket': {'zone': 'medium', 'box': (-12.0, -30.6, 12.0, -14.4), 'posts': []},
    # whoop room interior (6 x 6 m, 3 m ceiling)
    'room': {'zone': 'small', 'box': (-2.65, -2.65, 2.65, 2.65), 'posts': [], 'ceiling': 2.9, 'clear': 0.75},
}

# ------------------------------------------------------------------------------------------------- geometry helpers


def yaw_for(h):
    """Item yaw (deg) whose opening normal (local -Z) points along plan heading h (deg, CCW from east)."""
    return round(math.degrees(math.atan2(-math.cos(math.radians(h)), math.sin(math.radians(h)))), 2)


def local_to_plan(pos_e, pos_n, yaw, lx, lz):
    """Local item point (x, z) -> plan (east, north)."""
    a = math.radians(yaw)
    wx = lx * math.cos(a) + lz * math.sin(a)
    wz = -lx * math.sin(a) + lz * math.cos(a)
    return pos_e + wx, pos_n - wz


def heading(a, b):
    return math.degrees(math.atan2(b[1] - a[1], b[0] - a[0]))


def wrap(d):
    return (d + 180.0) % 360.0 - 180.0


def dist(a, b):
    return math.hypot(b[0] - a[0], b[1] - a[1])


def lerp(a, b, t):
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)


def seg_point_dist(p, a, b):
    ax, ay = b[0] - a[0], b[1] - a[1]
    l2 = ax * ax + ay * ay
    t = 0.0 if l2 < 1e-9 else max(0.0, min(1.0, ((p[0] - a[0]) * ax + (p[1] - a[1]) * ay) / l2))
    return dist(p, (a[0] + ax * t, a[1] + ay * t))


def segs_cross(a, b, c, d):
    def cr(o, p, q):
        return (p[0] - o[0]) * (q[1] - o[1]) - (p[1] - o[1]) * (q[0] - o[0])
    d1, d2, d3, d4 = cr(c, d, a), cr(c, d, b), cr(a, b, c), cr(a, b, d)
    return (d1 > 0) != (d2 > 0) and (d3 > 0) != (d4 > 0)


def footprint(cat, gid, e, n, yaw, pad=0.0):
    """The item's plan rectangle corners (from its catalogue box)."""
    a = cat[gid]['aabb']
    x0, x1, z0, z1 = a[0] - pad, a[3] + pad, a[2] - pad, a[5] + pad
    return [local_to_plan(e, n, yaw, x, z) for x, z in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))]


def poly_overlap(p, q):
    """Separating-axis test for two convex quads."""
    for poly in (p, q):
        for i in range(len(poly)):
            a, b = poly[i], poly[(i + 1) % len(poly)]
            ax, ay = b[1] - a[1], a[0] - b[0]
            pa = [ax * v[0] + ay * v[1] for v in p]
            qa = [ax * v[0] + ay * v[1] for v in q]
            if max(pa) < min(qa) or max(qa) < min(pa):
                return False
    return True


def poly_seg_dist(poly, a, b):
    if any(segs_cross(a, b, poly[i], poly[(i + 1) % 4]) for i in range(4)):
        return 0.0
    d = min(seg_point_dist(v, a, b) for v in poly)
    return min(d, min(seg_point_dist(a, poly[i], poly[(i + 1) % 4]) for i in range(4)),
               min(seg_point_dist(b, poly[i], poly[(i + 1) % 4]) for i in range(4)))


# ------------------------------------------------------------------------------------------------- course plans
# A plan is a closed list of nodes {'p': (e, n), 'kind': ...}:
#   'bend' a corner the gates alone turn through (a flag goes in when the turn is sharp for the level),
#   'flag' a corner always rounded with a flag inside it,
#   'tip'  a lane end next to a hairpin (no gate close to it),
#   'hair' the pole a 180 goes round, between two lane ends.


def plan_star(rng, box, k, rmin, jitter=0.22):
    cx, cy = (box[0] + box[2]) / 2.0, (box[1] + box[3]) / 2.0
    rx, ry = (box[2] - box[0]) / 2.0, (box[3] - box[1]) / 2.0
    a0 = rng.uniform(0, 2 * math.pi)
    pts = []
    for i in range(k):
        a = a0 + 2 * math.pi * (i + rng.uniform(-jitter, jitter)) / k
        r = rng.uniform(rmin, 1.0)
        c, s = math.cos(a), math.sin(a)
        m = 1.0 / max(abs(c), abs(s))          # reach towards the box corners, not only the inscribed ellipse
        r = min(r * (1.0 + (m - 1.0) * 0.6), m)
        pts.append((cx + rx * r * c, cy + ry * r * s))
    return [{'p': p, 'kind': 'bend'} for p in pts]


def plan_snake(rng, box, lanes, gap, unit):
    """Lanes along the box's long side joined at alternate ends; the last lane ends at the home edge, which leads back
    to the first. A narrow join (lanes about two line radii apart) is a 180 round one pole at the tip; a wide one is a
    U of two flagged corners with room for a gate across it."""
    horizontal = (box[2] - box[0]) >= (box[3] - box[1])
    x0, y0, x1, y1 = box if horizontal else (box[1], box[0], box[3], box[2])
    span = y1 - y0
    gaps = []
    for i in range(lanes - 1):
        gaps.append(gap if rng.random() < 0.5 else rng.uniform(gap * 1.6, gap * 2.6))
    if sum(gaps) > span:
        if span / (lanes - 1) < gap:
            return None
        extra = (span - gap * (lanes - 1)) / max(sum(g - gap for g in gaps), 1e-6)
        gaps = [gap + (g - gap) * extra for g in gaps]
    ys = [y0 + (span - sum(gaps)) * rng.uniform(0.2, 0.8)]
    for g in gaps:
        ys.append(ys[-1] + g)
    home = x0
    length = x1 - x0
    pts = [('bend', (home, ys[0]))]
    for i in range(lanes - 1):
        tight = gaps[i] <= gap * 1.05
        if i % 2 == 0:      # east-going lane i, joined at the east end to lane i+1
            tip = x1 - (gaps[i] * 0.5 if tight else 0.0) - rng.uniform(0.0, 0.2) * length
        else:               # west-going lane i, joined at the west end, clear of the home edge
            tip = home + (gaps[i] * 0.5 if tight else 0.0) + 2.4 * unit + rng.uniform(0.0, 0.16) * length
        if tight:
            pts += [('tip', (tip, ys[i])), ('hair', (tip, (ys[i] + ys[i + 1]) / 2.0)), ('tip', (tip, ys[i + 1]))]
        else:
            pts += [('bend', (tip, ys[i])), ('bend', (tip, ys[i + 1]))]
    pts.append(('bend', (home, ys[-1])))
    nodes = [{'p': p, 'kind': k} for k, p in pts]
    if not horizontal:
        for nd in nodes:
            nd['p'] = (nd['p'][1], nd['p'][0])
    cx, cy = (box[0] + box[2]) / 2.0, (box[1] + box[3]) / 2.0
    if rng.random() < 0.5:
        for nd in nodes:
            nd['p'] = (2 * cx - nd['p'][0], nd['p'][1])
    if rng.random() < 0.5:
        for nd in nodes:
            nd['p'] = (nd['p'][0], 2 * cy - nd['p'][1])
    return nodes


def plan_eight(rng, box, k=4):
    """Two loops, one turning left and one right, crossing in the middle."""
    cx, cy = (box[0] + box[2]) / 2.0, (box[1] + box[3]) / 2.0
    w, h = box[2] - box[0], box[3] - box[1]
    horizontal = w >= h
    L, H = (w, h) if horizontal else (h, w)
    pts = []
    for side in (1, -1):
        for i in range(k):
            a = -math.pi * 0.62 + (math.pi * 1.24) * (i + 0.5) / k
            r = rng.uniform(0.86, 1.0)
            pts.append((side * (L * 0.27 + L * 0.215 * r * math.cos(a)), H * 0.46 * r * math.sin(a)))
    return [{'p': (cx + x, cy + y) if horizontal else (cx + y, cy + x), 'kind': 'bend'} for x, y in pts]


def transform_plan(rng, nodes, box):
    """Random direction of travel (the plan read backwards) for variety."""
    if rng.random() < 0.5:
        nodes = list(reversed(nodes))
    return nodes


def turn_at(nodes, i):
    a, b, c = nodes[i - 1]['p'], nodes[i]['p'], nodes[(i + 1) % len(nodes)]['p']
    return wrap(heading(b, c) - heading(a, b))

# ------------------------------------------------------------------------------------------------- track builder


class Track:
    def __init__(self, cat, kit, unit, rng):
        self.cat, self.kit, self.u, self.rng = cat, kit, unit, rng
        self.items = []
        self.links = []          # pairs of items that touch on purpose (stacked, side by side)

    def add(self, gid, e, n, yaw, y=0.0, on=-1, **extra):
        if gid not in self.cat:
            raise KeyError('no catalogue piece ' + gid)
        it = {'gate': gid, 'pos': [round(e, 3), round(y, 3), round(-n, 3)], 'yaw': round(yaw, 2), 'on': on}
        it.update(extra)
        self.items.append(it)
        i = len(self.items) - 1
        if on >= 0:
            self.links.append((on, i))
        if 'beside' in extra:
            self.links.append((extra['beside'], i))
        return i

    def plan(self, i):
        p = self.items[i]['pos']
        return (p[0], -p[2])

    def opening_plan(self, i, k):
        it = self.items[i]
        o = self.cat[it['gate']]['openings'][k]
        e, n = self.plan(i)
        return local_to_plan(e, n, it['yaw'], o['center'][0], o['center'][2])

    def opening_height(self, i, k):
        return self.items[i]['pos'][1] + self.cat[self.items[i]['gate']]['openings'][k]['center'][1]


def flag_piece(cat, base, standalone, side):
    """Tall twin for a flag standing on its own, inverted colours for one passed on its right (owner 2026-12-17)."""
    gid = base
    if standalone and base + 'T' in cat:
        gid = base + 'T'
    if side == 'right' and gid + 'I' in cat:
        gid = gid + 'I'
    return gid


def gate_entry(i, k=0, flip=False, **extra):
    e = {'item': i, 'opening': k, 'flip': flip}
    e.update(extra)
    return e

# Features: f(t, e, n, h) -> route entries, the piece(s) built at plan point (e, n) facing heading h.
# 'len' = straight length the feature needs, in units, besides the room before and after it.


def f_gate(gid_key='gate'):
    def f(t, e, n, h):
        return [gate_entry(t.add(t.kit[gid_key], e, n, yaw_for(h)))]
    return {'fn': f, 'len': 0.0}


def f_model(gid, opening=0, y=0.0, extra_len=0.0, **kw):
    def f(t, e, n, h):
        return [gate_entry(t.add(gid, e, n, yaw_for(h), y=y, **kw), opening)]
    return {'fn': f, 'len': extra_len}


def f_stack(levels, fly, module_key='module', gate_key='gate'):
    """levels pieces stacked (modules then the gate on top); fly = the levels passed, bottom = 0, in order. Two passes
    the same way = the sideways loop beside the stack."""
    def f(t, e, n, h):
        mod_id, gate_id = t.kit.get(module_key, module_key), t.kit.get(gate_key, gate_key)
        top = t.cat[mod_id]['stack']['top']
        idx, y = [], 0.0
        for lv in range(levels):
            gid = gate_id if lv == levels - 1 else mod_id
            idx.append(t.add(gid, e, n, yaw_for(h), y=y, on=idx[-1] if idx else -1))
            y += top
        return [gate_entry(idx[lv]) for lv in fly]
    return {'fn': f, 'len': 0.8 * (len(fly) - 1), 'loop': len(fly) > 1}


def f_multi(gid, fly, extra_len=0.0):
    """One piece with several openings (ladder, double, cube tower); fly = the openings passed, in order."""
    def f(t, e, n, h):
        i = t.add(gid, e, n, yaw_for(h))
        return [gate_entry(i, k) for k in fly]
    return {'fn': f, 'len': extra_len + 0.8 * (len(fly) - 1), 'loop': len(fly) > 1}


def f_tower(lift):
    def f(t, e, n, h):
        return [gate_entry(t.add(t.kit['tower'], e, n, yaw_for(h), y=lift, lift=lift))]
    return {'fn': f, 'len': 0.6}


def f_side2(gid_key='gate'):
    def f(t, e, n, h):
        gid = t.kit[gid_key]
        a = t.cat[gid]['aabb']
        w = a[3] - a[0] + 0.02
        yaw = yaw_for(h)
        k = t.rng.choice((-1, 1))
        i0 = t.add(gid, *local_to_plan(e, n, yaw, -w / 2.0, 0.0), yaw)
        i1 = t.add(gid, *local_to_plan(e, n, yaw, w / 2.0, 0.0), yaw, beside=i0)
        return [gate_entry(i0 if k < 0 else i1)]
    return {'fn': f, 'len': 0.0}


def f_row(gid, count, pitch_u):
    """count pieces in a row, each flown (MCK's row of low padded arches, an arch lane)."""
    def f(t, e, n, h):
        out = []
        d = pitch_u * t.u
        for j in range(count):
            off = (j - (count - 1) / 2.0) * d
            out.append(gate_entry(t.add(gid, e + off * math.cos(math.radians(h)), n + off * math.sin(math.radians(h)), yaw_for(h))))
        return out
    return {'fn': f, 'len': pitch_u * (count - 1)}


def f_slalom(count, pitch_u=2.2, piece_key='flag'):
    """count flags (or poles) in a line, gone round on alternate sides."""
    def f(t, e, n, h):
        out = []
        d = pitch_u * t.u
        first = t.rng.choice(('left', 'right'))
        hr = math.radians(h)
        for j in range(count):
            off = (j - (count - 1) / 2.0) * d
            side = first if j % 2 == 0 else ('right' if first == 'left' else 'left')
            pe, pn = e + off * math.cos(hr), n + off * math.sin(hr)
            # the cloth points to the side the line passes: right of travel for a flag on the left
            # (Builder r6 2026-12-22: the sign was the other way round, against this comment - every slalom cloth pointed
            # away from the line; the shipped tracks got their slalom marks turned to the cloth's side instead.)
            s = 1.0 if side == 'left' else -1.0
            ce, cn = math.sin(hr) * s, -math.cos(hr) * s
            gid = t.kit[piece_key]
            if t.cat[gid]['kind'] == 'flag':
                gid = flag_piece(t.cat, gid, True, side)
            i = t.add(gid, pe, pn, round(math.degrees(math.atan2(cn, ce)), 1))
            out.append({'item': i, 'mark': side})
        return out
    return {'fn': f, 'len': pitch_u * (count - 1), 'slalom': True}


def f_tower_dive(lift):
    """A tower gate, then the dive gate down the other side (MultiGP's climb-and-dive)."""
    def f(t, e, n, h):
        hr = math.radians(h)
        d = 2.2 * t.u
        a = t.add(t.kit['tower'], e - d * math.cos(hr), n - d * math.sin(hr), yaw_for(h), y=lift, lift=lift)
        b = t.add(t.kit['dive'], e + d * math.cos(hr), n + d * math.sin(hr), yaw_for(h))
        return [gate_entry(a), gate_entry(b)]
    return {'fn': f, 'len': 4.4}


def f_zig(count, width):
    """count gates side by side along the straight, flown alternately one way and back (the gate slalom of The Zone's
    own Racing Plains races, e.g. B 3): the line turns square into the first, 180s between them and out of the last."""
    def f(t, e, n, h):
        gid = t.kit['gate']
        s = t.rng.choice((1.0, -1.0))
        first, out = None, []
        hr = math.radians(h)
        for j in range(count):
            off = (j - (count - 1) / 2.0) * width
            extra = {'beside': first} if first is not None else {}
            i = t.add(gid, e + off * math.cos(hr), n + off * math.sin(hr), yaw_for(h + 90.0 * s), **extra)
            first = i if first is None else first
            out.append(gate_entry(i, 0, flip=(j % 2 == 1), _zig=True))
        return out
    return {'fn': f, 'len': (count - 1) * width / 3.0 + 1.4, 'loop': True, 'passes': count}


# Corner features: built at a bend that turns about a quarter (the cube flown in one face and out of a side face).
# Not used: a cube's openings all sit at its centre, so the turn is a point the racing line cannot fly (MISS in
# line_audit, 2026-12-18); cubes are flown straight through instead.
def c_cube_turn(gid, level=0):
    def f(t, e, n, h_in, turn):
        i = t.add(gid, e, n, yaw_for(h_in))
        # faces per level: front (-Z) then -X, +Z, +X; level 0 = openings 0, 3, 4, 5 on the cube tower, 0..3 on a cube
        ops = t.cat[gid]['openings']
        want = (-1.0, 0.0, 0.0) if turn > 0 else (1.0, 0.0, 0.0)
        front = None
        side = None
        y0 = ops[0]['center'][1] if level == 0 else None
        for k, o in enumerate(ops):
            same_level = abs(o['center'][1] - ops[level]['center'][1]) < 0.2
            if not same_level:
                continue
            if front is None and o['normal'][2] < -0.9:
                front = k
            if side is None and abs(o['normal'][0] - want[0]) < 0.1 and abs(o['normal'][2]) < 0.1:
                side = k
        return [gate_entry(i, front), gate_entry(i, side)]
    return f

# ------------------------------------------------------------------------------------------------- feature strings


def make_feature(spec, kit, u=3.0):
    """'gate' | 'kit:<key>' | 'model:<id>[:<opening>]' | 'multi:<id>:<k,k>' | 'stack:<levels>:<k,k>[:<module>:<gate>]' |
    'tower:<lift>' | 'tower_dive' | 'side2' | 'row:<id or kit key>:<count>:<pitch u>' | 'slalom:<count>[:<piece key>]'"""
    p = spec.split(':')
    k = p[0]
    if k == 'gate':
        return f_gate()
    if k == 'kit':
        return f_model(kit[p[1]])
    if k == 'model':
        return f_model(p[1], int(p[2]) if len(p) > 2 else 0)
    if k == 'multi':
        return f_multi(p[1], [int(v) for v in p[2].split(',')])
    if k == 'kit_double':
        return f_multi(kit['double'], [int(v) for v in p[1].split(',')])
    if k == 'stack':
        if len(p) > 3:
            return f_stack(int(p[1]), [int(v) for v in p[2].split(',')], p[3], p[4])
        return f_stack(int(p[1]), [int(v) for v in p[2].split(',')])
    if k == 'tower':
        return f_tower(float(p[1]))
    if k == 'tower_dive':
        return f_tower_dive(4.942)
    if k == 'side2':
        return f_side2()
    if k == 'zig':
        a = CAT[kit['gate']]['aabb']
        f = f_zig(int(p[1]), a[3] - a[0] + 0.02)
        f['len'] = (int(p[1]) - 1) * (a[3] - a[0] + 0.02) / u + 1.4
        return f
    if k == 'row':
        return f_row(kit.get(p[1], p[1]), int(p[2]), float(p[3]))
    if k == 'slalom':
        return f_slalom(int(p[1]), float(p[3]) if len(p) > 3 else 2.2,
                        piece_key=p[2] if len(p) > 2 else 'slalom' if 'slalom' in kit else 'flag')
    raise ValueError(spec)


CAT = {g['id']: g for g in json.load(open(CATALOG, encoding='utf8'))['gates']}


def gate_passes(entries):
    return sum(1 for e in entries if 'mark' not in e)

# ------------------------------------------------------------------------------------------------- layout


def guide_r(hint, dp, dn):
    """The racing line's radius round a flag (guide.gd _arc: FLAG_R 0.5, FLAG_SPREAD 0.2 and its caps)."""
    d = min(dp, dn)
    r = max(hint * 0.5, 0.2 * d)
    r = min(r, max(hint * 0.35, 0.45 * d))
    return max(r, max(hint * 0.25, 0.12))


def layout(style, level, seed, cat, geo, attempt=0):
    rng = random.Random(seed)
    u = style['unit']
    kit = style['kit'](style['schemes'][level])
    venue = VENUES[geo['venue']]
    ga = cat[kit['gate']]['aabb']
    ins = (ga[3] - ga[0]) / 2.0 + 0.1          # gates on the plan's outer edge stay inside the venue
    vb = venue['box']
    vb = (vb[0] + ins, vb[1] + ins, vb[2] - ins, vb[3] - ins)
    vw, vh = vb[2] - vb[0], vb[3] - vb[1]
    fw, fh = geo['size']
    w, h = vw * fw, vh * fh
    cx = rng.uniform(vb[0] + w / 2.0, vb[2] - w / 2.0) if vw > w else (vb[0] + vb[2]) / 2.0
    cy = rng.uniform(vb[1] + h / 2.0, vb[3] - h / 2.0) if vh > h else (vb[1] + vb[3]) / 2.0
    box = (cx - w / 2.0, cy - h / 2.0, cx + w / 2.0, cy + h / 2.0)
    shapes = geo['shapes']
    shape = shapes[(geo.get('pick', 0) + attempt // 60) % len(shapes)]
    if shape[0] == 'star':
        nodes = plan_star(rng, box, shape[1], shape[2])
    elif shape[0] == 'snake':
        nodes = plan_snake(rng, box, shape[1], max(geo.get('gap', 2.7) * u, 1.45 * (ga[3] - ga[0])), u)
        if nodes is None:
            return None, 'snake lanes do not fit'
    else:
        nodes = plan_eight(rng, box, shape[1])
    nodes = transform_plan(rng, nodes, box)
    N = len(nodes)
    turns = [turn_at(nodes, i) for i in range(N)]
    # node roles
    corner_feats = list(geo.get('corner', []))
    rng.shuffle(corner_feats)
    for i, nd in enumerate(nodes):
        t = abs(turns[i])
        if nd['kind'] in ('bend', 'flag') and corner_feats and 70.0 <= t <= 110.0 and rng.random() < 0.6:
            nd['kind'] = 'cube'
            nd['feat'] = corner_feats.pop()
        elif nd['kind'] == 'bend':
            # a sharp corner gets a flag (not every one: The Zone's own races turn at gates alone)
            if t > 125.0 or (t >= geo['flag_turn'] and rng.random() < geo.get('flag_p', 0.6)):
                nd['kind'] = 'flag'
    if corner_feats:
        return None, 'no corner for ' + ', '.join(corner_feats)
    # The Zone's own races turn 180 between two gates, no flag: the gate at one lane's end, the next lane's first gate
    # right beside it flown back.
    for i, nd in enumerate(nodes):
        if nd['kind'] == 'hair' and rng.random() < geo.get('gate_hair', 0.0):
            nd['kind'] = 'ghair'
            nodes[i - 1]['kind'] = 'gtip'
            nodes[(i + 1) % N]['kind'] = 'gtip'
    cs = venue.get('clear', 1.0) * geo.get('clear', 1.0)
    CLEAR = {'tip': 1.9 * cs, 'flag': 2.0 * cs, 'cube': 2.1, 'bend': 1.3 * cs, 'hair': 99.0, 'ghair': 99.0, 'gtip': 0.8}
    legs = []
    for i in range(N):
        a, b = nodes[i], nodes[(i + 1) % N]
        L = dist(a['p'], b['p'])
        if a['kind'] in ('hair', 'ghair') or b['kind'] in ('hair', 'ghair'):
            legs.append({'i': i, 'L': L, 'use': -1.0, 'objs': []})
            continue
        use = L - (CLEAR[a['kind']] + CLEAR[b['kind']]) * u
        legs.append({'i': i, 'L': L, 'use': use, 'objs': []})
    feats = [(s, make_feature(s, kit, u)) for s in geo['features']]
    feats.sort(key=lambda f: -f[1]['len'])
    gmin = 1.6 * u

    def need(leg, extra):
        objs = leg['objs'] + [extra]
        return sum(o[1]['len'] * u for o in objs) + gmin * (len(objs) - 1)
    for f in feats:
        best = None
        for leg in legs:
            if leg['use'] < 0:
                continue
            spare = leg['use'] - need(leg, f)
            # prefer the leg with the most spare room, legs without a feature first
            score = spare - (0 if not leg['objs'] else 4.0 * u)
            if spare >= 0 and (best is None or score > best[0]):
                best = (score, leg)
        if best is None:
            return None, 'no straight long enough for ' + f[0]
        best[1]['objs'].append(f)
    plain = make_feature('gate', kit, u)
    target = rng.randint(*geo['gates'])
    # gate passes of the features (from their fly lists)
    est = 0
    for leg in legs:
        for s, f in leg['objs']:
            est += f['passes'] if 'passes' in f else 0 if s.startswith('slalom') else (2 if f.get('loop') or s == 'tower_dive' else (int(s.split(':')[2]) if s.startswith('row') else 1))
    S = geo['spacing'] * u
    while est < target:
        best = None
        for leg in legs:
            if leg['use'] < 0:
                continue
            spare = leg['use'] - need(leg, ('gate', plain))
            if spare < 0:
                continue
            per = (leg['use'] - sum(o[1]['len'] * u for o in leg['objs'])) / (len(leg['objs']) + 1)
            if best is None or per > best[0]:
                best = (per, leg)
        if best is None or best[0] < S * 0.55:
            break
        best[1]['objs'].append(('gate', plain))
        est += 1
    if est < geo['gates'][0]:
        return None, 'only %d gates fit (want %d+)' % (est, geo['gates'][0])
    # build
    t = Track(cat, kit, u, rng)
    route = []          # entries in flying order, with '_leg' / '_kind' for the checks
    marks = []          # (route index, node index) of corner flags / hairpin poles, placed after the gates
    turnback = []       # route positions where a gate-to-gate 180 begins (no pole)
    for i, nd in enumerate(nodes):
        if nd['kind'] == 'ghair':
            turnback.append(len(route))
        if nd['kind'] in ('flag', 'hair'):
            marks.append((len(route), i))
            route.append({'_mark_node': i})
        elif nd['kind'] == 'cube':
            h_in = heading(nodes[i - 1]['p'], nd['p'])
            fn = c_cube_turn(nd['feat'].split(':')[1])
            for e in fn(t, nd['p'][0], nd['p'][1], h_in, turns[i]):
                e['_corner'] = True
                route.append(e)
        leg = legs[i]
        if not leg['objs']:
            continue
        a, b = nd['p'], nodes[(i + 1) % N]['p']
        hd = heading(a, b)
        c0 = CLEAR[nd['kind']] * u
        objs = leg['objs'][:]
        rng.shuffle(objs)
        lens = [o[1]['len'] * u for o in objs]
        free = leg['use'] - sum(lens)
        gapn = len(objs) + 1
        pos = c0 + free / gapn
        for (s, f), ln in zip(objs, lens):
            mid = pos + ln / 2.0
            pe, pn = lerp(a, b, mid / leg['L'])
            ents = f['fn'](t, pe, pn, hd)
            grp = len(route)
            for e in ents:
                e['_grp'] = grp
                e['_leg'] = i
                e['_feat'] = s
                e['_loop'] = bool(f.get('loop'))
            route.extend(ents)
            pos += ln + free / gapn
    for k in turnback:
        route[k - 1]['_noleave'] = True
        route[k % len(route)]['_noapproach'] = True
    # place the flags / poles now that their neighbours are known
    pts = [None] * len(route)

    def pass_point(k):
        e = route[k]
        if '_mark_node' in e:
            return nodes[e['_mark_node']]['p']
        if 'mark' in e:
            return t.plan(e['item'])
        return t.opening_plan(e['item'], e['opening'])
    for k in range(len(route)):
        if '_mark_node' not in route[k]:
            pts[k] = pass_point(k)
    hint = style['hint']
    for k, ni in marks:
        nd = nodes[ni]
        prv = next(pts[(k - j) % len(route)] for j in range(1, len(route)) if pts[(k - j) % len(route)] is not None)
        nxt = next(pts[(k + j) % len(route)] for j in range(1, len(route)) if pts[(k + j) % len(route)] is not None)
        v = nd['p']
        dp, dn = dist(prv, v), dist(v, nxt)
        if nd['kind'] == 'hair':
            # the 180's sense from the lane end before it
            tt = turns[(ni - 1) % N]
            side = 'left' if tt > 0 else 'right'
            pole = v
            out_dir = heading(v, lerp(nodes[(ni - 1) % N]['p'], nodes[(ni + 1) % N]['p'], 0.5))
            cloth = (math.cos(math.radians(out_dir + 180.0)), math.sin(math.radians(out_dir + 180.0)))
            piece = kit.get('hair', kit['flag'])
        else:
            tt = turns[ni]
            side = 'left' if tt > 0 else 'right'
            r = guide_r(hint, dp, dn)
            th = min(abs(tt), 140.0)
            din = (math.cos(math.radians(heading(nodes[ni - 1]['p'], v))), math.sin(math.radians(heading(nodes[ni - 1]['p'], v))))
            dout = (math.cos(math.radians(heading(v, nodes[(ni + 1) % N]['p']))), math.sin(math.radians(heading(v, nodes[(ni + 1) % N]['p']))))
            bx, by = dout[0] - din[0], dout[1] - din[1]
            bl = math.hypot(bx, by) or 1.0
            bx, by = bx / bl, by / bl
            inset = r / math.cos(math.radians(th / 2.0))
            pole = (v[0] + bx * inset, v[1] + by * inset)
            cloth = (-bx, -by)
            piece = kit.get('corner', kit['flag'])
        gid = flag_piece(cat, piece, True, side) if cat[piece]['kind'] == 'flag' else piece
        idx = t.add(gid, pole[0], pole[1], round(math.degrees(math.atan2(cloth[1], cloth[0])), 1))
        route[k] = {'item': idx, 'mark': side, '_corner_flag': nd['kind'] == 'flag', '_hair': nd['kind'] == 'hair'}
        pts[k] = pole
    # the start: a plain gate with a clear run-up before it (room for the spawn), on the longest straight
    runup = style['spawn_back'] + 0.4 * u
    cands = [k for k, e in enumerate(route) if e.get('_feat') == 'gate' and dist(pts[k - 1], pts[k]) >= runup]
    plain_start = bool(cands)
    if not cands:
        # MCK: any ground gate flown level, without a pass of the same piece just before it
        cands = [k for k, e in enumerate(route) if 'mark' not in e and not e.get('_corner')
                 and t.items[e['item']]['pos'][1] < 0.01 and t.items[e['item']].get('on', -1) < 0
                 and abs(cat[t.items[e['item']]['gate']]['openings'][e['opening']]['normal'][1]) < 0.5
                 and route[k - 1].get('item') != e['item'] and dist(pts[k - 1], pts[k]) >= runup]
    if not cands:
        return None, 'no gate with room for the start'
    first_on_leg = max(cands, key=lambda k: (legs[route[k]['_leg']]['L'], -k))
    route = route[first_on_leg:] + route[:first_on_leg]
    pts = pts[first_on_leg:] + pts[:first_on_leg]
    s_item = route[0]['item']
    if kit.get('start') and plain_start:
        t.items[s_item]['gate'] = kit['start']
    se, sn = t.plan(s_item)
    sh = t.items[s_item]['yaw'] + 90.0          # the start gate's heading (yaw_for inverted)
    back = style['spawn_back']
    spawn = (se - back * math.cos(math.radians(sh)), sn - back * math.sin(math.radians(sh)))
    return {'items': t.items, 'route': route, 'pts': pts, 'nodes': nodes, 'spawn': spawn, 'spawn_h': sh, 'box': box,
            'shape': shape, 'links': t.links, 'track': t}, None

# ------------------------------------------------------------------------------------------------- checks


def check(lay, style, geo, cat):
    u = style['unit']
    venue = VENUES[geo['venue']]
    vb = venue['box']
    items, route, pts = lay['items'], lay['route'], lay['pts']
    t = lay['track']
    linked = set()
    for a, b in lay['links']:
        linked.add((a, b))
        linked.add((b, a))
    # stacked / side-by-side groups count as one piece
    group = list(range(len(items)))

    def root(i):
        while group[i] != i:
            i = group[i]
        return i
    for a, b in lay['links']:
        group[root(b)] = root(a)
    errs = []
    fps = []
    for i, it in enumerate(items):
        e, n = t.plan(i)
        fp = footprint(cat, it['gate'], e, n, it['yaw'])
        fps.append(fp)
        for q in fp:
            if not (vb[0] - 0.01 <= q[0] <= vb[2] + 0.01 and vb[1] - 0.01 <= q[1] <= vb[3] + 0.01):
                errs.append('item %d %s outside the venue' % (i, it['gate']))
                break
        for pe, pn in venue['posts']:
            if min(dist(q, (pe, pn)) for q in fp + [(e, n)]) < 0.6:
                errs.append('item %d at a net post' % i)
        top = it['pos'][1] + cat[it['gate']]['aabb'][4]
        if venue.get('ceiling') and top > venue['ceiling']:
            errs.append('item %d too tall for the room' % i)
    pad = 0.12 * u
    for i in range(len(items)):
        for j in range(i + 1, len(items)):
            if root(i) == root(j):
                continue
            if poly_overlap(footprint(cat, items[i]['gate'], *t.plan(i), items[i]['yaw'], pad),
                            footprint(cat, items[j]['gate'], *t.plan(j), items[j]['yaw'], pad)):
                errs.append('items %d %s and %d %s cut into each other' % (i, items[i]['gate'], j, items[j]['gate']))
    # the flown path: gate openings, and the point the line passes each flag at
    R = len(route)
    pp = []
    for k, e in enumerate(route):
        if 'mark' in e:
            prv, nxt = pts[k - 1], pts[(k + 1) % R]
            d = (nxt[0] - prv[0], nxt[1] - prv[1])
            dl = math.hypot(*d) or 1.0
            right = (d[1] / dl, -d[0] / dl)
            r = guide_r(style['hint'], dist(prv, pts[k]), dist(pts[k], nxt))
            s = 1.0 if e['mark'] == 'left' else -1.0
            pp.append((pts[k][0] + right[0] * r * s, pts[k][1] + right[1] * r * s))
        else:
            pp.append(pts[k])
    # the line itself stays inside the venue (off the fence / walls)
    for k, q in enumerate(pp):
        if not (vb[0] - 0.3 <= q[0] <= vb[2] + 0.3 and vb[1] - 0.3 <= q[1] <= vb[3] + 0.3):
            errs.append('the line leaves the venue at pass %d' % k)
    # spawn
    sp = lay['spawn']
    if not (vb[0] <= sp[0] <= vb[2] and vb[1] <= sp[1] <= vb[3]):
        errs.append('spawn outside the venue')
    for i, fp in enumerate(fps):
        if i != route[0]['item'] and root(i) != root(route[0]['item']) and poly_seg_dist(fp, sp, pts[0]) < 0.5 * u:
            errs.append('item %d between the spawn and the start gate' % i)
    for k in range(1, R):
        if 'mark' not in route[k] and dist(pp[k], sp) < 1.5 * u:
            errs.append('spawn on the path at pass %d' % k)
    gates = 0
    for k in range(R):
        a, b = route[k], route[(k + 1) % R]
        pa, pb = pp[k], pp[(k + 1) % R]
        same = 'item' in a and 'item' in b and root(a['item']) == root(b['item'])
        row = a.get('_grp') is not None and a.get('_grp') == b.get('_grp') and str(a.get('_feat', '')).startswith('row')
        dd = dist(pts[k], pts[(k + 1) % R])
        if 'mark' not in a:
            gates += 1
        if not same:
            lo = (1.0 if ('mark' in a or 'mark' in b) else 1.5) * u * geo.get('clear', 1.0)
            if a.get('_corner') and b.get('_corner'):
                lo = 0.0
            if dd < lo and not row:
                errs.append('passes %d and %d only %.1f m apart' % (k, (k + 1) % R, dd))
            if 'mark' not in a and 'mark' not in b and dd > 16.0 * u:
                errs.append('passes %d and %d %.0f m apart' % (k, (k + 1) % R, dd))
            # nothing else in the way
            for i, fp in enumerate(fps):
                ends = {root(a['item']), root(b['item'])}
                if root(i) in ends:
                    continue
                kind = cat[items[i]['gate']]['kind']
                need = (0.25 if kind in ('flag', 'pole', 'pylon') else 0.4) * u
                if poly_seg_dist(fp, pa, pb) < need:
                    errs.append('item %d %s in the way of %d->%d' % (i, items[i]['gate'], k, (k + 1) % R))
    # gates met square, flags turned into
    for k, e in enumerate(route):
        prv, nxt = pp[k - 1], pp[(k + 1) % R]
        if 'mark' in e:
            tt = abs(wrap(heading(pp[k], nxt) - heading(prv, pp[k])))
            if tt < 20.0:
                errs.append('flag pass %d turns only %.0f deg' % (k, tt))
            continue
        it = items[e['item']]
        o = cat[it['gate']]['openings'][e['opening']]
        if abs(o['normal'][1]) > 0.5:
            continue            # dive / launch: flown up or down
        nrm = local_to_plan(0.0, 0.0, it['yaw'], o['normal'][0], o['normal'][2])
        gh = math.degrees(math.atan2(nrm[1], nrm[0])) + (180.0 if e['flip'] else 0.0)
        pi, ni_ = route[k - 1], route[(k + 1) % R]
        if e.get('_zig'):
            continue
        if not (pi.get('item') is not None and 'mark' not in pi and root(pi['item']) == root(e['item'])) and not e.get('_corner') \
                and not e.get('_noapproach'):
            if abs(wrap(heading(prv, pp[k]) - gh)) > 60.0:
                errs.append('gate pass %d met %.0f deg off square' % (k, abs(wrap(heading(prv, pp[k]) - gh))))
        if not (ni_.get('item') is not None and 'mark' not in ni_ and root(ni_['item']) == root(e['item'])) and not e.get('_corner') \
                and not e.get('_noleave'):
            if abs(wrap(heading(pp[k], nxt) - gh)) > 60.0:
                errs.append('gate pass %d left %.0f deg off square' % (k, abs(wrap(heading(pp[k], nxt) - gh))))
    # crossings of the flown path
    cross = 0
    for k in range(R):
        for m in range(k + 2, R):
            if (m + 1) % R == k:
                continue
            if segs_cross(pp[k], pp[(k + 1) % R], pp[m], pp[(m + 1) % R]):
                cross += 1
                a, b = pp[k], pp[(k + 1) % R]
                c, d = pp[m], pp[(m + 1) % R]
                den = (a[0] - b[0]) * (c[1] - d[1]) - (a[1] - b[1]) * (c[0] - d[0])
                tt = ((a[0] - c[0]) * (c[1] - d[1]) - (a[1] - c[1]) * (c[0] - d[0])) / den
                x = (a[0] + tt * (b[0] - a[0]), a[1] + tt * (b[1] - a[1]))
                for i, fp in enumerate(fps):
                    if min(dist(q, x) for q in fp) < 2.0 * u:
                        errs.append('item %d at the crossing' % i)
                if dist(sp, x) < 2.5 * u:
                    errs.append('spawn at the crossing')
                if lay['shape'][0] != 'eight':
                    errs.append('path crosses itself (%d->%d and %d->%d)' % (k, k + 1, m, m + 1))
    if lay['shape'][0] == 'eight' and cross > 2:
        errs.append('figure eight crosses %d times' % cross)
    # loops beside stacks need room
    for k, e in enumerate(route):
        if e.get('_loop') and k + 1 < R and route[k + 1].get('item') is not None and 'mark' not in route[k + 1] \
                and root(route[k + 1]['item']) == root(e['item']):
            c = t.plan(e['item'])
            for i, fp in enumerate(fps):
                if root(i) == root(e['item']):
                    continue
                if min(dist(q, c) for q in fp) < 2.4 * u * geo.get('clear', 1.0):
                    errs.append('item %d too close to the loop at %d' % (i, e['item']))
    return errs, gates, pp

# ------------------------------------------------------------------------------------------------- styles

# Difficulty (owner 2026-12-18: "in a scale of 1-10 the beginner level i want is 6 advanced is a 10"): the five levels are
# 6, 7, 8, 9 and 10 out of 10. Even Beginner has flag turns, a slalom or a height change and a full gate count; each
# level adds gates, tighter spacing, sharper turns (flags from a smaller turn on), more and harder pieces (loops beside
# stacks and through ladders, towers and dives, tight 180s round poles).
# The Zone's own Racing Plains races (A 1 .. B 3) span 21 x 25 to 50 x 85 m, most about 45 x 50 m: the field tracks
# are laid in boxes of that size (49 x 47 m at Beginner up to 74 x 67 m at Advanced).
FIELD = {'venue': 'field', 'sizes': [(0.30, 0.56), (0.33, 0.62), (0.37, 0.68), (0.41, 0.74), (0.45, 0.80)]}
SMALL = {"sizes": [(0.80, 0.80), (0.85, 0.85), (0.90, 0.90), (0.94, 0.94), (0.97, 0.97)]}
SHAPES = [[('star', 6, 0.55), ('snake', 2), ('star', 7, 0.6)], [('snake', 2), ('star', 7, 0.45), ('eight', 3)],
          [('snake', 4), ('eight', 4), ('star', 8, 0.4)], [('snake', 4), ('eight', 4), ('snake', 6)],
          [('snake', 6), ('eight', 4), ('snake', 4)]]
GATES = [(9, 10), (10, 12), (12, 14), (13, 16), (15, 18)]
SPACING = [3.6, 3.4, 3.2, 3.0, 2.8]
GATES_COURT = [(8, 9), (9, 11), (10, 12), (11, 13), (12, 15)]
ROOM_SIZES = [(0.92, 0.92), (0.95, 0.95), (0.97, 0.97), (1.0, 1.0), (1.0, 1.0)]
GATES_ROOM = [(6, 7), (6, 8), (7, 9), (8, 10), (9, 12)]
FLAG_TURN = [60.0, 55.0, 50.0, 45.0, 40.0]
HAIRPIN = [2.8, 2.7, 2.6, 2.5, 2.4]      # lane spacing of a 180 round one pole, in units


def set_kit(**pieces):
    return lambda s: {k: (v % s if '%s' in v else v) for k, v in pieces.items()}


CLASS = {'5inch': ('5in_racer', 3.048, 8.0), 'micro': ('2.5in_freestyle', 1.524, 3.0), 'whoop': ('65mm_freestyle', 0.3048, 0.8)}

STYLES = [
    {'key': 'sprint', 'series': 'Sprint Gates', 'venue': 'field', 'class': '5inch', 'unit': 3.0, 'schemes': 'PCWRN',
     'about': 'MultiGP 5 x 5 ft pipe-and-banner gates of one colour set, their stack modules, hurdle and launch gate',
     'kit': set_kit(start='Z%sQS', gate='Z%sQ', module='Z%sQM', flag='Z%sF', hurdle='Z%sH', launch='Z%sL'),
     'features': [['stack:2:1', 'slalom:3', 'kit:hurdle'],
                  ['stack:2:1', 'zig:3', 'kit:hurdle', 'side2'],
                  ['stack:2:0,1', 'zig:3', 'slalom:4', 'kit:hurdle', 'stack:2:1,0'],
                  ['kit:launch', 'stack:2:0,1', 'zig:3', 'slalom:4', 'kit:hurdle', 'stack:3:2,0'],
                  ['kit:launch', 'stack:3:0,2', 'zig:3', 'slalom:5', 'kit:hurdle', 'stack:2:1,0', 'side2']]},
    {'key': 'raceset', 'series': 'Race Gate Sets', 'venue': 'field', 'class': '5inch', 'unit': 3.0, 'schemes': 'CWRKY',
     'about': 'the 7 x 6 ft championship set of one colour: start gate, gates, stack modules, tower gates, dive gate, arch, feather flags',
     'kit': set_kit(start='Z%sS', gate='Z%sG', module='Z%sM', flag='Z%sX', dive='Z%sD', arch='Z%sA', tower='Z%sT'),
     'features': [['stack:2:1', 'kit:arch', 'slalom:3'],
                  ['tower:2.471', 'zig:3', 'side2', 'kit:arch'],
                  ['tower_dive', 'stack:2:1,0', 'slalom:4', 'zig:3'],
                  ['tower_dive', 'stack:3:0,2', 'zig:3', 'side2', 'tower:4.942', 'stack:2:1,0'],
                  ['tower_dive', 'stack:3:0,2', 'slalom:4', 'zig:3', 'tower:4.942', 'kit:arch', 'stack:2:1,0']]},
    {'key': 'towers', 'series': 'Towers and Ladders', 'venue': 'field', 'class': '5inch', 'unit': 3.0, 'schemes': 'PPPPP',
     'about': '7 x 6 ft towers, double gates and ladders, flown low, high and looped',
     'kit': set_kit(start='C26', gate='C02', module='C02S', flag='ZPX', tower='ZPT'),
     # Level 3 is the tower gate showcase (owner 2026-12-19: "a track showcasing the variable height tower gate
     # (replace one of the existing ones to keep the number same)"): the editor's tower gate (item "lift", 0 = the
     # plain gate .. 2 stack pitches = top at three gates high) at five heights, low to high.
     'titles': {2: 'Tower Gate Heights'},
     'features': [['multi:C05b:1', 'model:C04b', 'slalom:3'],
                  ['model:C04b', 'multi:C06b:1', 'multi:C05b:1,0', 'zig:3'],
                  ['tower:0.8', 'tower:1.6', 'tower:2.471', 'tower:3.7', 'tower:4.942', 'slalom:3'],
                  ['multi:C06b:0,2', 'model:C04b', 'multi:C06c:0,1', 'multi:C05b:0,1', 'slalom:4'],
                  ['multi:C06b:0,2', 'model:C04b', 'multi:C06c:0,1', 'multi:C05b:0,1', 'multi:C06b:1', 'slalom:5']]},
    {'key': 'dive', 'series': 'Dive and Hurdle', 'venue': 'field', 'class': '5inch', 'unit': 3.0, 'schemes': 'PPPPP',
     'about': 'hurdles, super hurdles, dive and launch gates between 7 x 6 ft gates',
     'kit': set_kit(start='C26', gate='C02', module='C02S', flag='ZPX', tower='ZPT', dive='C07'),
     'features': [['model:C09', 'model:C10', 'slalom:3'],
                  ['model:C11', 'model:C10', 'tower_dive'],
                  ['tower_dive', 'model:C09', 'model:C10', 'model:C08', 'slalom:3'],
                  ['tower_dive', 'model:C08', 'model:C11', 'model:C10', 'model:C17:1', 'stack:2:1,0'],
                  ['tower_dive', 'model:C08', 'model:C11', 'model:C10', 'model:C17:1', 'slalom:5', 'model:C09']]},
    {'key': 'arches', 'series': 'Arch Gates', 'venue': 'field', 'class': '5inch', 'unit': 3.0,
     'schemes': ['C20e', 'C20a', 'C20f', 'C20h', 'C20b'],
     'about': 'rod arch gates of one make per track, arch lanes and the arch tunnel',
     'kit': lambda a: {'gate': a, 'flag': 'C13a', 'corner': 'C13b'},
     'features': [['row:gate:2:1.6', 'slalom:3'],
                  ['model:C12', 'row:gate:3:1.4', 'slalom:3'],
                  ['model:C12', 'row:gate:3:1.3', 'side2', 'slalom:4'],
                  ['model:C12', 'row:gate:4:1.2', 'side2', 'slalom:5', 'model:C21a'],
                  ['model:C12', 'row:gate:4:1.1', 'side2', 'slalom:5', 'model:C21a', 'row:gate:2:1.2']]},
    {'key': 'rings', 'series': 'Ring Gates', 'venue': 'field', 'class': '5inch', 'unit': 3.0,
     'schemes': ['C30b', 'C30c', 'C30b', 'C30c', 'C30b'],
     'about': 'fabric ring gates on poles, the twin ring and the keyhole gate',
     'kit': lambda a: {'gate': a, 'flag': 'C13e', 'corner': 'C13e'},
     'features': [['model:C19', 'slalom:3'],
                  ['multi:C30a:0', 'model:C19', 'slalom:3'],
                  ['multi:C30a:1', 'model:C19', 'row:gate:2:1.6', 'slalom:4'],
                  ['multi:C30a:0', 'model:C19', 'row:gate:3:1.5', 'slalom:5'],
                  ['multi:C30a:0', 'model:C19', 'row:gate:3:1.4', 'slalom:5', 'model:C19', 'multi:C30a:1']]},
    {'key': 'truss', 'series': 'Truss Gates', 'venue': 'field', 'class': '5inch', 'unit': 3.0,
     'schemes': ['C28a', 'C24a', 'C28a', 'C28a', 'C22a'],
     'about': 'tournament truss and box-frame gates (square, double, pyramid, portal, show gates)',
     'kit': lambda a: {'gate': a, 'flag': 'C13d', 'corner': 'C13d'},
     'features': [['multi:C28b:1', 'slalom:3'],
                  ['model:C24b', 'model:C24d', 'slalom:3', 'model:C24c'],
                  ['multi:C28b:0,1', 'model:C28c', 'model:C24c', 'slalom:4'],
                  ['multi:C28b:0,1', 'model:C28c', 'model:C24c', 'slalom:4', 'multi:C28b:1'],
                  ['model:C22b', 'model:C22c', 'model:C24c', 'multi:C28b:0,1', 'model:C28c', 'slalom:5']]},
    {'key': 'panel', 'series': 'Panel Gates', 'venue': 'field', 'class': '5inch', 'unit': 3.0,
     'schemes': ['C29a', 'C29a', 'C29a', 'C29a', 'C29a'],
     'about': 'A2RL style panel gates with 1.5 m openings: raised, double, framed',
     'kit': lambda a: {'gate': a, 'flag': 'C13g', 'corner': 'C13g', 'module': 'C29a'},
     'features': [['model:C29b', 'slalom:3'],
                  ['model:C29b', 'multi:C29c:1', 'slalom:3'],
                  ['multi:C29c:0,1', 'model:C29b', 'model:C29d', 'slalom:4'],
                  ['multi:C29c:0,1', 'model:C29b', 'model:C29d', 'multi:C29c:1', 'slalom:4'],
                  ['multi:C29c:0,1', 'model:C29b', 'model:C29d', 'multi:C29c:0,1', 'slalom:5', 'model:C29b']]},
    {'key': 'inflatable', 'series': 'Inflatable Gates', 'venue': 'field', 'class': '5inch', 'unit': 3.0,
     'schemes': ['C23d', 'C23f', 'C23d', 'C23f', 'C23c'],
     'about': 'inflatable gates, arches and frames, inflatable pylons as the turn markers',
     'kit': lambda a: {'gate': a, 'flag': 'C23b', 'corner': 'C23b'},
     'features': [['model:C23a', 'multi:C23e:1', 'slalom:3'],
                  ['multi:C23e:1', 'model:C23a', 'slalom:3', 'model:C23h'],
                  ['multi:C23e:0,1', 'model:C23a', 'slalom:4', 'model:C23g'],
                  ['multi:C23e:0,1', 'model:C23a', 'slalom:4', 'model:C23c', 'multi:C23e:1'],
                  ['multi:C23e:0,1', 'model:C23a', 'slalom:5', 'model:C23c', 'multi:C23e:1', 'model:C23h']]},
    {'key': 'micro', 'series': 'Micro Gates', 'venue': 'tennis', 'class': 'micro', 'unit': 1.5, 'schemes': 'OLCNY',
     'about': '40 x 48 in micro gates of one colour set, micro arch and hoop, mini flags; on the tennis courts',
     'kit': set_kit(start='Z%sBS', gate='Z%sB', flag='Z%sN'),
     'features': [['model:B02', 'slalom:3'],
                  ['model:B02', 'model:B03', 'slalom:3', 'side2'],
                  ['model:B02', 'model:B03', 'slalom:4', 'zig:3', 'row:gate:2:1.4'],
                  ['model:B02', 'model:B03', 'slalom:5', 'zig:3', 'row:gate:3:1.3'],
                  ['model:B02', 'model:B03', 'slalom:5', 'side2', 'row:gate:3:1.2', 'model:B03']]},
    {'key': 'diy', 'series': 'DIY Gates', 'venue': 'tennis', 'class': 'micro', 'unit': 1.5,
     'schemes': ['D02a', 'D03c', 'D02a', 'D02a', 'D02a'],
     'about': 'home-made gates: PVC frames and cubes, pool noodle arches, hula hoops; on the tennis courts',
     'kit': lambda a: {'gate': a, 'flag': 'A13', 'module': 'D02a'},
     'features': [['model:D01', 'slalom:3'],
                  ['model:D02c', 'model:D03a', 'slalom:3'],
                  ['multi:D02b:0,1', 'multi:D03b:1', 'row:D01:2:1.4', 'slalom:3'],
                  ['multi:D02b:0,1', 'multi:D03b:1', 'row:D01:3:1.3', 'model:D02c', 'slalom:4'],
                  ['multi:D02b:0,1', 'multi:D03b:0,1', 'row:D01:3:1.2', 'model:D02c', 'model:D03c', 'slalom:5']]},
    {'key': 'whoop', 'series': 'Whoop Gates', 'venue': 'room', 'class': 'whoop', 'unit': 0.3, 'schemes': 'CRWYK',
     'about': '25 in whoop PVC gates of one colour set and their doubles; in the whoop room',
     'kit': set_kit(start='Z%sWS', gate='Z%sW', flag='Z%sN', double='Z%sWE'),
     'features': [['kit_double:1', 'slalom:3'], ['kit_double:0,1', 'slalom:3'], ['kit_double:1,0', 'zig:3', 'side2'],
                  ['kit_double:0,1', 'slalom:4', 'zig:3', 'kit_double:1'],
                  ['kit_double:0,1', 'slalom:4', 'zig:3', 'kit_double:1,0']]},
    # On the basketball court like a gym race (2026-12-18): in the 5.3 m room the 1 m pop-ups only fit as a one-way oval.
    {'key': 'popup', 'series': 'Pop-up Gates', 'venue': 'basket', 'class': 'whoop', 'unit': 0.3, 'schemes': 'PNOLC',
     'shapes': {3: [('snake', 2), ('star', 7, 0.5), ('star', 8, 0.45)], 4: [('star', 8, 0.45), ('snake', 2), ('star', 7, 0.5)]},
     'about': 'pop-up squares and rounds, stacked pop-ups and whoop cubes; on the basketball court',
     'kit': set_kit(gate='Z%sP', module='Z%sP', flag='Z%sN'),
     'features': [['model:A01a', 'stack:2:1', 'slalom:3'],
                  ['model:A01a', 'stack:2:1', 'model:A03b'],
                  ['stack:2:0,1', 'model:A03b', 'model:A01a'],
                  ['stack:2:0,1', 'model:A03a', 'model:A01a', 'slalom:4', 'stack:2:1'],
                  ['stack:2:0,1', 'model:A03a', 'model:A01a', 'slalom:3', 'stack:2:1,0', 'model:A03b']]},
    {'key': 'led', 'series': 'LED and Soft Gates', 'venue': 'room', 'class': 'whoop', 'unit': 0.3,
     'schemes': ['A03c', 'A05', 'A05', 'A02', 'A04'],
     'about': 'LED hoops and tube cubes, printed and inflatable rings, a cardboard gate; in the whoop room',
     'kit': lambda a: {'gate': a, 'flag': 'A13', 'module': a},
     'features': [['model:A05', 'model:A06', 'slalom:3'],
                  ['model:A04', 'model:A06', 'model:A03c', 'slalom:3'],
                  ['stack:2:1:A02:A02', 'model:A04', 'model:A06', 'slalom:3'],
                  ['stack:2:0,1:A02:A02', 'model:A05', 'model:A06', 'model:A03c', 'slalom:4'],
                  ['stack:2:0,1:A02:A02', 'model:A05', 'model:A06', 'model:A03c', 'slalom:4', 'model:A04']]},
]

# MCK style: all Advanced, on the tennis pair or the basketball court (owner 2026-12-18).
MCK = {'key': 'mck', 'series': 'MCK Style', 'class': '5inch', 'unit': 3.0, 'schemes': 'xxxxx', 'spawn_back': 5.0,
       'about': "MCK's home practice field: padded ladders and cube towers, rows of low padded arches, slalom poles, hoops between poles",
       'kit': lambda s: {'gate': 'C27a', 'flag': 'C13a', 'corner': 'C13a', 'hair': 'C27d', 'slalom': 'C27d',
                         'cube': 'C27h', 'cubetop': 'C27i'},
       'tracks': [
           {'venue': 'tennis', 'shapes': [('snake', 4)], 'gap': 2.4,
            'features': ['row:C27c:3:1.0', 'multi:C27f:0,2', 'slalom:4:slalom:1.5', 'model:C27e', 'multi:C27b:1']},
           {'venue': 'tennis', 'shapes': [('star', 6, 0.55), ('snake', 2)],
            'features': ['row:C27c:4:0.9', 'multi:C27f:1', 'slalom:3:slalom:1.5', 'stack:2:1:cube:cubetop', 'model:C27g']},
           {'venue': 'tennis', 'shapes': [('star', 5, 0.75), ('snake', 2)],
            'features': ['row:C27c:3:1.0', 'multi:C27f:0,2', 'model:C27e', 'multi:C27b:0,1', 'slalom:3:slalom:1.5', 'kit:cube']},
           {'venue': 'tennis', 'shapes': [('star', 6, 0.7), ('eight', 3)], 'gates': (9, 13),
            'features': ['row:C27c:3:1.0', 'multi:C27f:0,2', 'slalom:3:slalom:1.4', 'model:C27e', 'multi:C27b:1']},
           {'venue': 'tennis', 'shapes': [('snake', 4), ('eight', 4)], 'gap': 2.4,
            'features': ['row:C27c:4:0.9', 'multi:C27f:0,2', 'multi:C27b:1', 'slalom:5:slalom:1.5', 'model:C27e', 'stack:2:0,1:cube:cubetop', 'model:C27g']},
       ]}

# ------------------------------------------------------------------------------------------------- output


def geometry(style, level, mck=None):
    if mck is not None:
        g = {'venue': mck['venue'], 'size': (1.0, 1.0), 'shapes': two_way(mck['shapes']), 'gates': mck.get('gates', (10, 14)), 'spacing': 2.4,
             'flag_turn': 45.0, 'features': mck['features'], 'corner': mck.get('corner', []), 'gap': mck.get('gap', 2.5),
             'clear': 0.65, 'gate_hair': 0.3}
        return g
    venue = style['venue']
    size = {'field': FIELD['sizes'], 'room': ROOM_SIZES}.get(venue, SMALL['sizes'])[level]
    gates = {'field': GATES, 'room': GATES_ROOM}.get(venue, GATES_COURT)[level]
    return {'pick': [x['key'] for x in STYLES].index(style['key']), 'venue': venue, 'size': size,
            'shapes': two_way(style.get('shapes', {}).get(level, SHAPES[level])),
            'gates': gates, 'spacing': SPACING[level] * (1.0 if venue == 'field' else 0.6),
            'flag_turn': FLAG_TURN[level], 'features': style['features'][level], 'corner': [], 'gap': HAIRPIN[level],
            'gate_hair': style.get('gate_hair', 0.5)}


def two_way(shapes):
    """Owner 2026-12-18: "no near circle loop tracks", "every track must have some left right + 180 and 360 turns".
    A star loop and a two-lane snake turn one way only; the snakes of 4+ lanes (180s both ways) and the figure eight
    (a left and a right loop) are always tried too. Whether a layout passes is judged by fun_problems()."""
    out = list(shapes)
    for extra in (('snake', 4), ('eight', 3)):
        if extra not in out:
            out.append(extra)
    return out


def add_orbit(lay, style, geo, cat, pp):
    """One flag of the lap flown as a full 360 (route "orbit": true; guide.gd circles it once more): a corner flag
    with room round it for the circle (other pieces and the venue edge), else a lone pole. Returns the route index."""
    u, hint = style['unit'], style['hint']
    route, pts, items, t = lay['route'], lay['pts'], lay['items'], lay['track']
    vb = VENUES[geo['venue']]['box']
    R = len(route)
    best = None
    for k, e in enumerate(route):
        if 'mark' not in e or k == 0:
            continue
        kind = 2 if e.get('_corner_flag') else (1 if not e.get('_hair') else 0)
        if not e.get('_corner_flag') and not e.get('_hair'):
            continue      # slalom poles stand too close together for a circle
        pole = pts[k]
        r = guide_r(hint, dist(pts[k - 1], pole), dist(pole, pts[(k + 1) % R]))
        room = r + 0.45 * u
        if not (vb[0] + room <= pole[0] <= vb[2] - room and vb[1] + room <= pole[1] <= vb[3] - room):
            continue
        clear = 99.0
        for i, it in enumerate(items):
            if i == e['item']:
                continue
            fp = footprint(cat, it['gate'], *t.plan(i), it['yaw'])
            clear = min(clear, min(seg_point_dist(pole, fp[j], fp[(j + 1) % len(fp)]) for j in range(len(fp))))
        if clear < room:
            continue
        score = (kind, clear)
        if best is None or score > best[0]:
            best = (score, k, r)
    if best is None:
        return None
    route[best[1]]['orbit'] = True
    route[best[1]]['_orbit_r'] = best[2]
    return best[1]


def fun_problems(lay, style, pp):
    """The lap as the line would roughly fly it (a smooth curve through the passes, the orbit's circle added) run
    through track_shape.fun: left and right turns, a 180, a 360, not a near-circle loop."""
    route, pts = lay['route'], lay['pts']
    R = len(pp)
    line = []
    for k in range(R):
        p0, p1, p2, p3 = pp[k - 1], pp[k], pp[(k + 1) % R], pp[(k + 2) % R]
        e = route[k]
        if e.get('orbit'):
            pole, r = pts[k], e['_orbit_r']
            a0 = math.atan2(p1[1] - pole[1], p1[0] - pole[0])
            s = 1.0 if e['mark'] == 'left' else -1.0
            for j in range(24):
                a = a0 + s * 2 * math.pi * j / 24
                line.append((pole[0] + r * math.cos(a), pole[1] + r * math.sin(a)))
        for j in range(12):
            tt = j / 12.0
            t2, t3 = tt * tt, tt * tt * tt
            line.append(tuple(0.5 * ((2 * p1[c]) + (-p0[c] + p2[c]) * tt + (2 * p0[c] - 5 * p1[c] + 4 * p2[c] - p3[c]) * t2
                                     + (-p0[c] + 3 * p1[c] - 3 * p2[c] + p3[c]) * t3) for c in range(2)))
    # stricter than the real-line check (60 deg): the rough curve through the passes wiggles where the line does not
    return track_shape.fun([[q[0], 0.0, -q[1]] for q in line], style['hint'], lr=90.0)


def clean_route(route):
    out = []
    for e in route:
        out.append({k: v for k, v in e.items() if not k.startswith('_')})
    return out


REJECTS = ROOT + '/tools/style_rejects.json'


def build_one(style, n, cat, mck=None, tries=1500):
    """n = 0..4. Returns (track dict, layout, seed, gates) or raises. Variants the racing-line audit rejected
    (tools/style_audit_loop.py -> style_rejects.json) are skipped."""
    level = 4 if mck is not None else n
    geo = geometry(style, level, mck)
    last = {}
    rejected = set((json.load(open(REJECTS)) if os.path.exists(REJECTS) else {}).get('style_%s_%d' % (style['key'], n + 1), []))
    for k in range(tries):
        if k in rejected:
            continue
        seed = zlib.crc32(('%s-%d-%d' % (style['key'], n, k)).encode())
        lay, why = layout(style, n, seed, cat, geo, k)
        if lay is None:
            last[why] = last.get(why, 0) + 1
            continue
        errs, gates, pp = check(lay, style, geo, cat)
        if errs:
            for e in errs[:2]:
                key = e.split(' (')[0]
                last[key] = last.get(key, 0) + 1
            continue
        if add_orbit(lay, style, geo, cat, pp) is None:
            last['no flag with room for a 360'] = last.get('no flag with room for a 360', 0) + 1
            continue
        miss = fun_problems(lay, style, pp)
        if miss:
            for m in miss[:2]:
                key = m.split(' (')[0]
                last[key] = last.get(key, 0) + 1
            continue
        lay['pp'] = pp
        vehicle = CLASS[style['class']][0]
        track = {
            'version': 2, 'id': 'builtin_style_%s_%d' % (style['key'], n + 1),
            'name': '%s %d - %s' % (style['series'], n + 1, ('%s (%s)' % (style['titles'][level], LEVELS[level])
                                                            if level in style.get('titles', {}) else LEVELS[level])),
            'zone': VENUES[geo['venue']]['zone'], 'class': style['class'], 'laps': 3,
            # owner 2026-12-18: "put all the tracks you create under AI no need to separate them"
            'author': 'The Zone race mod', 'series': 'AI', 'style': style['key'], 'level': level + 1,
            'source': 'Original track for the race mod: %s.' % style['about'], 'variant': k,
            'drone': {'vehicle': vehicle},
            'items': lay['items'], 'route': clean_route(lay['route']),
            'spawn': {'pos': [round(lay['spawn'][0], 3), 0.3, round(-lay['spawn'][1], 3)], 'yaw': yaw_for(lay['spawn_h']), 'auto': False},
        }
        return track, lay, k, gates
    raise SystemExit('%s %d: no layout passed in %d tries: %s' % (style['key'], n + 1, tries,
                     ', '.join('%s x%d' % kv for kv in sorted(last.items(), key=lambda kv: -kv[1])[:6])))


def draw(panels, path, cat):
    import cv2
    import numpy as np
    tiles = []
    for track, lay, style, geo_venue in panels:
        W, H = 640, 400
        img = np.full((H, W, 3), 245, np.uint8)
        vb = VENUES[geo_venue]['box']
        sc = min((W - 40) / (vb[2] - vb[0]), (H - 60) / (vb[3] - vb[1]))

        def P(e, n):
            return (int(20 + (e - vb[0]) * sc), int(H - 20 - (n - vb[1]) * sc))
        cv2.rectangle(img, P(vb[0], vb[1]), P(vb[2], vb[3]), (180, 180, 180), 1)
        for pe, pn in VENUES[geo_venue]['posts']:
            cv2.circle(img, P(pe, pn), 3, (120, 120, 120), -1)
        t = lay['track']
        for i, it in enumerate(lay['items']):
            kind = cat[it['gate']]['kind']
            e, n = t.plan(i)
            if kind in ('flag', 'pole', 'pylon'):
                cv2.circle(img, P(e, n), 4, (0, 120, 255), -1)
                continue
            fp = footprint(cat, it['gate'], e, n, it['yaw'])
            col = (60, 60, 200) if it['pos'][1] > 0.1 else (40, 40, 40)
            cv2.polylines(img, [np.array([P(*q) for q in fp], np.int32)], True, col, 2)
        pp = lay['pp']
        for k in range(len(pp)):
            cv2.line(img, P(*pp[k]), P(*pp[(k + 1) % len(pp)]), (200, 120, 0), 1, cv2.LINE_AA)
        for k, q in enumerate(pp):
            cv2.putText(img, str(k), (P(*q)[0] + 3, P(*q)[1] - 3), cv2.FONT_HERSHEY_SIMPLEX, 0.33, (0, 0, 160), 1, cv2.LINE_AA)
        cv2.circle(img, P(*lay['spawn']), 5, (0, 170, 0), -1)
        cv2.putText(img, track['name'], (8, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 0, 0), 1, cv2.LINE_AA)
        tiles.append(img)
    while len(tiles) % 2:
        tiles.append(np.full_like(tiles[0], 255))
    rows = [np.hstack(tiles[i:i + 2]) for i in range(0, len(tiles), 2)]
    cv2.imwrite(path, np.vstack(rows))


def main():
    cat = {g['id']: g for g in json.load(open(CATALOG, encoding='utf8'))['gates']}
    only = sys.argv[1:]
    os.makedirs(SHEETS, exist_ok=True)
    written = []
    for style in STYLES + [MCK]:
        if only and style['key'] not in only:
            continue
        style = dict(style)
        style['hint'] = CLASS[style['class']][1]
        style['spawn_back'] = style.get('spawn_back', CLASS[style['class']][2])
        panels = []
        for n in range(5):
            mck = MCK['tracks'][n] if style['key'] == 'mck' else None
            track, lay, k, gates = build_one(style, n, cat, mck)
            venue = mck['venue'] if mck else style['venue']
            name = 'style_%s_%d.json' % (style['key'], n + 1)
            apply_flag_fixes(track, name)
            json.dump(track, open(OUT + '/' + name, 'w', encoding='utf8'), indent='\t')
            written.append(name)
            panels.append((track, lay, style, venue))
            marks = sum(1 for e in track['route'] if 'mark' in e)
            print('%-34s %-7s %-12s seed #%-3d %2d items %2d gate passes %2d flag turns' % (
                track['name'], venue, lay['shape'][0] + str(lay['shape'][1]), k, len(track['items']), gates, marks))
        draw(panels, '%s/%s.png' % (SHEETS, style['key']), cat)
    n = merge_index(written)
    print('wrote %d tracks; index now %d' % (len(written), n))


# Builder r7 2026-12-22 (line QA r7, owner: "for the slalom part the flags are pointing outwards but the race line goes
# the opposite way"): the shipped style tracks' free-standing flags were turned to face the BUILT racing line where it
# passes them (work/r7_flags/orient_flags.py, from the game's own line), and r6 turned some slalom marks to the cloth's
# side and swapped those flags' inverted-colour twins. Neither can be worked out here (the line is the game's), so the
# result is kept in tools/style_flag_fixes.json (work/r7_flags/make_style_flag_table.py) and put back on a generated
# track whose flag stands at the same place: its yaw, its gate (twin colour) and the marks of its route entries.
FLAG_FIXES = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'style_flag_fixes.json')


def apply_flag_fixes(track, name):
    if not os.path.exists(FLAG_FIXES):
        return 0
    fixes = json.load(open(FLAG_FIXES, encoding='utf8')).get(name, {})
    done = 0
    for si, fx in fixes.items():
        i = int(si)
        if i >= len(track['items']):
            continue
        it = track['items'][i]
        if max(abs(float(a) - float(b)) for a, b in zip(it['pos'], fx['pos'])) > 0.01:
            continue                      # another layout: the fix is not for this flag
        it['yaw'] = fx['yaw']
        it['gate'] = fx['gate']
        for sk, mark in fx['marks'].items():
            k = int(sk)
            if k < len(track['route']) and isinstance(track['route'][k], dict) and int(track['route'][k].get('item', -1)) == i \
                    and 'mark' in track['route'][k]:
                track['route'][k]['mark'] = mark
        done += 1
    return done


def merge_index(written=()):
    """index.json: the owner's Mambo tracks (mambo_*.json, tools/add_mambo_track.py) first, then the event tracks
    (make_tracks.py), then the style tracks on disk in this script's order."""
    ipath = OUT + '/index.json'
    index = json.load(open(ipath, encoding='utf8')) if os.path.exists(ipath) else []
    order = [s['key'] for s in STYLES + [MCK]]
    mambo_disk = sorted(f for f in os.listdir(OUT) if f.startswith('mambo_') and f.endswith('.json'))
    mambo = [f for f in index if f in mambo_disk] + [f for f in mambo_disk if f not in index]
    keep = mambo + [f for f in index if not f.startswith('style_') and not f.startswith('mambo_')]
    on_disk = [f for f in os.listdir(OUT) if f.startswith('style_') and f.endswith('.json')]
    styles_now = sorted(set(on_disk) | set(written),
                        key=lambda f: (order.index(f.split('_')[1]) if f.split('_')[1] in order else 99, f))
    json.dump(keep + styles_now, open(ipath, 'w', encoding='utf8'), indent='\t')
    return len(keep + styles_now)


if __name__ == '__main__':
    main()
