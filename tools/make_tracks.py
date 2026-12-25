"""Builds the mod's built-in tracks from the researched real-world layouts.

  python tools/make_tracks.py            -> godot/racemod/tracks/<slug>.json + index.json, and a fit report

Input: research/tracks/<slug>/layout.json (element list transcribed from the organiser's track sheet) and the
table TRACKS below (which zone a track goes to, how it is turned and placed there).
Rule from the owner (2026-12-15): one type of gate per track so a track looks uniform. Every flown element is built
from ONE gate model (plus that gate's own stack module where the real track raises or stacks gates); flags and
hurdles, where the real track has them, come from the same pipe-and-banner kit.

Output positions are zone-relative (x east, z south of the zone centre, y above its ground): see tracks.gd.
"""
import json
import math, os, sys

# Track keys an owner_track.json replaces wholesale.
OWNER_TRACK_KEYS = ('items', 'route', 'spawn', 'run_up', 'line_shape', 'line_curve', 'cones', 'cone_spacing', 'laps')
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
RESEARCH = ROOT + '/research/tracks'
OUT = ROOT + '/godot/racemod/tracks'
CATALOG = ROOT + '/godot/racemod/gates/catalog.json'
ZONES = ROOT + '/dist/custom_maps/the_racemod/racemod_zones.json'
FT = 0.3048

# Per class: the one gate, its stack module (None = cannot be stacked), flag, hurdle, and the game drone.
KIT = {
    # MultiGP 7 x 6 ft kit = the race gate set (owner 2026-12-16): start gate (the gate in inverted colours), gate,
    # doubles / triples stacked (the gate on its stack module; a tower is the same with only the top flown) or side
    # by side (the gate twice or three times, uprights touching), flag; plus the dive gate (15 ft up, tilted),
    # launch gate and 10 x 5 ft hurdle where a real track has them.
    '5inch': {'gate': 'C02', 'start': 'C26', 'dive': 'C07', 'launch': 'C08', 'hurdle': 'C09', 'other': 'C02',
              'flag': 'C13c', 'module': 'C02S', 'drone': '5in_racer'},
    'micro': {'gate': 'B01', 'module': None, 'flag': 'A13', 'hurdle': None, 'drone': '2.5in_freestyle'},
    'whoop': {'gate': 'A01d', 'module': None, 'flag': 'A13', 'hurdle': None, 'drone': '65mm_freestyle'},
    # Drones in School: 36 x 30 in gates. Nearest model in the set: the 30 in square pop-up, which stacks on itself.
    'stem': {'gate': 'A01b', 'module': 'A01b', 'flag': 'A13', 'hurdle': None, 'drone': '65mm_freestyle'},
}
# Race gate sets (owner 2026-12-16: every colour scheme is a set with all the pieces). A 5-inch built-in track is
# built from ONE set (start gate, gate, stack module, feather flag, dive gate); tracks take the sets in turn unless the table names
# one ("set": "C"). Flags are the feather style (owner 2026-12-17: "also use the other style flag").
SETS5 = {
    'P': ('ZPS', 'C02', 'C02S', 'ZPX', 'ZPD'), 'C': ('ZCS', 'ZCG', 'ZCM', 'ZCX', 'ZCD'), 'W': ('ZWS', 'ZWG', 'ZWM', 'ZWX', 'ZWD'),
    'R': ('ZRS', 'ZRG', 'ZRM', 'ZRX', 'ZRD'), 'N': ('ZNS', 'ZNG', 'ZNM', 'ZNX', 'ZND'), 'K': ('ZKS', 'ZKG', 'ZKM', 'ZKX', 'ZKD'),
    'Y': ('ZYS', 'ZYG', 'ZYM', 'ZYX', 'ZYD'), 'O': ('ZOS', 'ZOG', 'ZOM', 'ZOX', 'ZOD'), 'L': ('ZLS', 'ZLG', 'ZLM', 'ZLX', 'ZLD'),
}
# The other kits in the same schemes (owner 2026-12-17: "the other types of races and gates they should also be
# uniform"): per kit, kit key -> set piece pattern (%s = scheme letter). A plain piece named in a track's kit_override is
# swapped for its set twin through PLAIN_TO_SET. A kit takes its set only when every piece it needs exists.
SET_KITS = {
    '5inch': {'hurdle': 'Z%sH', 'launch': 'Z%sL'},
    'micro': {'gate': 'Z%sB', 'other': 'Z%sB', 'start': 'Z%sBS', 'flag': 'Z%sN'},
    'whoop': {'gate': 'Z%sW', 'other': 'Z%sW', 'start': 'Z%sWS', 'flag': 'Z%sN'},
    'stem': {'gate': 'Z%sP', 'other': 'Z%sP', 'module': 'Z%sP', 'flag': 'Z%sN'},
}
PLAIN_TO_SET = {('start', 'C01'): 'Z%sQS', 'C01': 'Z%sQ', 'C01S': 'Z%sQM', 'C09': 'Z%sH', 'C08': 'Z%sL',
                'B01': 'Z%sB', 'A01d': 'Z%sW', 'A01b': 'Z%sP', 'A13': 'Z%sN'}
# A flag this close to a gate's leg (metres) is the gate's own flag: MultiGP's "gate + flag" obstacle, the flag on a
# pole above the gate's upright (sheets: "flag 2 ft from the gate", "flag on the gate"). Farther out it stands alone.
FLAG_ON_GATE = 1.3

# Owner 2026-12-17: "there should be 4 flags 2 tall 2 short and one of each should be inverted for each color scheme use
# that" + "find the appropriate ones and replace them in the races": a set's feather flag comes as Z?X (short), Z?XT
# (20 % taller), Z?XI / Z?XTI (inverted colours). A flag standing on its own (turn marker, seen from far off) is the tall
# one; a flag on a gate (the gate + flag obstacle) the short one. A flag passed on its RIGHT is the inverted one, so the
# colours tell the pass side. Mini flags (Z?N) have no tall twin: only the inversion.
def flag_variant(base, catalog, standalone, side):
    if len(base) == 3 and base.startswith('Z') and base[2] in 'XN':
        v = base + ('T' if standalone and base[2] == 'X' else '') + ('I' if side == 'right' else '')
        if v in catalog:
            return v
    return base

# slug -> placement. rotate: degrees counter-clockwise applied to the sheet before it is laid on the zone
# (sheet +x -> east, sheet +y -> north). scale: 1.0 = real size. offset: metres east / north of the zone centre.
# box: optional [x0, z0, x1, z1] fractions of the zone the track must stay in (for the report only).
TRACKS = []
try:
    TRACKS = json.load(open(ROOT + '/tools/track_table.json', encoding='utf8'))
except FileNotFoundError:
    pass


def load_catalog():
    return {g['id']: g for g in json.load(open(CATALOG, encoding='utf8'))['gates']}


def rot(x, y, deg):
    a = math.radians(deg)
    return x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a)


def yaw_for(heading_deg):
    """Item yaw (degrees about +Y) whose gate normal (0,0,-1) points along the sheet heading (CCW from +x = east)."""
    h = math.radians(heading_deg)
    return round(math.degrees(math.atan2(-math.cos(h), math.sin(h))), 2)


def sheet_place(spec, layout):
    """The sheet -> track plan mapping build() uses: returns (place(x, y) -> (east, north), unplace(east, north) -> (x, y))."""
    unit = FT if layout.get('units', 'ft') == 'ft' else 1.0
    scale = float(spec.get('scale', 1.0)) * unit
    els = [e for e in layout['elements'] if e.get('x') is not None and e.get('y') is not None]
    xs = [e['x'] for e in els]
    ys = [e['y'] for e in els]
    cx, cy = (min(xs) + max(xs)) / 2.0, (min(ys) + max(ys)) / 2.0
    turn = float(spec.get('rotate', 0.0))
    off = spec.get('offset', [0.0, 0.0])
    anchor = spec.get('anchor')
    if anchor:
        cx, cy = anchor['sheet']
        off = anchor['at']

    def place(x, y):
        e, n = rot((x - cx) * scale, (y - cy) * scale, turn)
        return e + off[0], n + off[1]

    def unplace(e, n):
        x, y = rot(e - off[0], n - off[1], -turn)
        return x / scale + cx, y / scale + cy
    return place, unplace


def build(spec, catalog, zones, number=0):
    layout = json.load(open('%s/%s/layout.json' % (RESEARCH, spec['slug']), encoding='utf8'))
    zone_id = spec['zone']
    zone = zones[zone_id]
    kit_name = spec.get('kit', zone['drone_class'])
    kit = dict(KIT[kit_name])
    key = spec.get('set') or list(SETS5)[number % len(SETS5)]
    if kit_name == '5inch':
        pieces = SETS5[key]
        if all(p in catalog for p in pieces):
            kit.update(start=pieces[0], gate=pieces[1], other=pieces[1], module=pieces[2], flag=pieces[3])
        if pieces[4] in catalog:
            kit.update(dive=pieces[4])      # the set's own dive gate (straight, not flared supports)
    override = dict(spec.get('kit_override', {}))
    for k, v in list(override.items()):
        twin = PLAIN_TO_SET.get((k, v), PLAIN_TO_SET.get(v))
        if twin and twin % key in catalog:
            override[k] = twin % key
    kit.update(override)
    extra = {k: v % key for k, v in SET_KITS.get(kit_name, {}).items()}
    if kit_name == '5inch':
        kit.update({k: v for k, v in extra.items() if v in catalog})       # each extra piece on its own
    elif extra and all(v in catalog for v in extra.values()) and not override:
        kit.update(extra)
    elif extra and override and extra.get('flag') in catalog:
        kit['flag'] = extra['flag']
    unit = FT if layout.get('units', 'ft') == 'ft' else 1.0
    scale = float(spec.get('scale', 1.0)) * unit
    els = [e for e in layout['elements'] if e.get('x') is not None and e.get('y') is not None]
    xs = [e['x'] for e in els]
    ys = [e['y'] for e in els]
    cx, cy = (min(xs) + max(xs)) / 2.0, (min(ys) + max(ys)) / 2.0
    turn = float(spec.get('rotate', 0.0))
    off = spec.get('offset', [0.0, 0.0])
    # anchor: {"sheet": [x, y], "at": [east, north]} pins one sheet point to a spot in the zone instead of
    # centring the layout.
    anchor = spec.get('anchor')
    if anchor:
        cx, cy = anchor['sheet']
        off = anchor['at']

    def place(e):
        x, y = rot((e['x'] - cx) * scale, (e['y'] - cy) * scale, turn)
        return x + off[0], y + off[1]            # east, north (metres from the zone centre)

    gate = catalog[kit['gate']]
    module = catalog.get(kit['module']) if kit.get('module') else None
    module_top = module['stack']['top'] if module and module.get('stack') else None
    items, route, spawn = [], [], None
    by_spot = {}

    def add_item(gid, east, north, yaw, y=0.0, on=-1):
        items.append({'gate': gid, 'pos': [round(east, 3), round(y, 3), round(-north, 3)], 'yaw': yaw, 'on': on})
        return len(items) - 1

    order = sorted([e for e in els if e.get('n') is not None and e['type'] not in ('cone',)
                    and (e['type'] != 'other' or spec.get('other_as_gate'))], key=lambda e: e['n'])
    flown = [e for e in order if e['type'] != 'flag']
    notes = []
    # A heading that the sheet does not give is taken from the line previous element -> next element.
    for i, e in enumerate(flown):
        if e.get('heading_deg') is None:
            a, b = flown[i - 1], flown[(i + 1) % len(flown)]
            e['heading_deg'] = math.degrees(math.atan2(b['y'] - a['y'], b['x'] - a['x']))
            notes.append('#%s: direction not on the sheet, taken from its neighbours' % e['n'])

    def build_obstacle(e, east, north, yaw):
        """The obstacle the sheet places here. Returns the item index per opening level (bottom up)."""
        kind = e['type']
        if kind in ('side2', 'side3'):
            # Two or three gates side by side, uprights touching, linked so the editor moves them as one.
            count = 2 if kind == 'side2' else 3
            width = catalog[kit['gate']]['aabb'][3] - catalog[kit['gate']]['aabb'][0] + 0.02
            a = math.radians(yaw)
            first = None
            out = []
            for k in range(count):
                dx = (k - (count - 1) / 2.0) * width
                index = add_item(kit['gate'], east + dx * math.cos(a), north + dx * math.sin(a), yaw)
                if first is None:
                    first = index
                else:
                    items[index]['beside'] = first
                out.append((index, 0))
            return out
        model = kit.get(kind) if kind != 'flag' else None
        if model and model in catalog:
            index = add_item(model, east, north, yaw)
            count = max(len(catalog[model]['openings']), 1)
            return [(index, k) for k in range(count)]
        # No model of its own in this kit: stack the plain gate on its stack module.
        levels = {'tower': 2, 'double': 2, 'ladder': 3, 'dive': 2}.get(kind, 1)
        if levels > 1 and module_top is None:
            notes.append('%s #%s: no stack module for this kit, built as one gate on the ground' % (kind, e['n']))
            levels = 1
        stack, y = [], 0.0
        for level in range(levels):
            last = level == levels - 1
            stack.append(add_item(kit['gate'] if last else kit['module'], east, north, yaw, y, stack[-1] if stack else -1))
            if not last:
                y += module_top
        if kind == 'tower':
            return [(stack[-1], 0)]
        return [(i, 0) for i in stack]

    for e in flown:
        east, north = place(e)
        heading = float(e['heading_deg']) + turn
        kind = e['type']
        key = (round(east, 1), round(north, 1), 'hurdle' if kind == 'hurdle' else 'gate')
        if key not in by_spot:
            by_spot[key] = {'levels': build_obstacle(e, east, north, yaw_for(heading)), 'heading': heading, 'kind': kind}
        spot = by_spot[key]
        levels = spot['levels']
        if kind in ('side2', 'side3'):
            # Which of the gates, counted from the left looking the way it is flown (sheet: "opening").
            k = int(e.get('opening', 0))
            if math.cos(math.radians(heading - spot['heading'])) < 0.0:
                k = len(levels) - 1 - k
            level = min(max(k, 0), len(levels) - 1)
        elif e.get('level'):
            level = min(int(e['level']) - 1, len(levels) - 1)
        elif kind in ('tower', 'dive', 'launch', 'hurdle'):
            level = len(levels) - 1
        else:
            level = min(spot.get('passes', 0), len(levels) - 1)
        spot['passes'] = spot.get('passes', 0) + 1
        item, opening = levels[level]
        # Dive and launch gates are flown one way only (down / up through the tilted frame).
        flip = False if kind in ('dive', 'launch') else math.cos(math.radians(heading - spot['heading'])) < 0.0
        entry = {'item': item, 'opening': opening, 'flip': flip, '_n': e['n']}
        # Several numbered points of one pass (e.g. over the top, then down a dive gate) are one pass - unless a flag
        # is rounded between them: "gate, a 360 round its flag, gate again" flies the gate twice (recheck 2026-12-19:
        # the second pass was dropped on multigp_gq_2026, dis_utt4_2023, multigp_io_2024_wc1, io_2025_main_stage).
        flag_between = route and any(f.get('n') is not None and f['type'] == 'flag' and route[-1]['_n'] < f['n'] < e['n']
                                     for f in order)
        if route and not flag_between and all(route[-1].get(k) == entry[k] for k in ('item', 'opening', 'flip')):
            continue
        route.append(entry)

    # Flags: on their gate (top of the upright nearest to them) or standing alone; in the race order as turns.
    gate_items = [i for i, it in enumerate(items) if catalog[it['gate']]['openings'] and it.get('on', -1) == -1 or
                  (catalog[it['gate']]['flag_mounts'] and not any(o.get('on') == i for o in items))]
    flag_item = {}
    placed_flags = []

    def is_run_up(e):
        text = ((e.get('notes') or '') + ' ' + (e.get('label') or '')).lower()
        return any(k in text for k in ('run-up', 'run up', 'launch run', 'launch-run'))
    for e in els:
        if e['type'] != 'flag' or not kit.get('flag'):
            continue
        if e.get('n') is None and not is_run_up(e):
            notes.append('unnumbered flag "%s" not raced round: left out' % (e.get('label') or ''))
            continue
        east, north = place(e)
        here = [east, 0.0, -north]
        # One flag rounded twice (two numbers on the same spot) is one flag.
        again = next((fi for fe, fn, fi in placed_flags if math.hypot(fe - east, fn - north) < 0.3), None)
        if again is not None:
            flag_item[id(e)] = again
            notes.append('flag #%s is the flag of an earlier number, rounded again' % e.get('n'))
            continue
        best = None
        if 'stand-alone' not in (e.get('notes') or '').lower() and 'stand alone' not in (e.get('label') or '').lower():
            for gi, it in enumerate(items):
                mounts = catalog[it['gate']]['flag_mounts']
                if not mounts or any(o.get('on') == gi for o in items):
                    continue        # only the top of a stack carries the flag
                yaw = math.radians(it['yaw'])
                c, s_ = math.cos(yaw), math.sin(yaw)
                for m in mounts:
                    wx = it['pos'][0] + m[0] * c + m[2] * s_
                    wz = it['pos'][2] - m[0] * s_ + m[2] * c
                    d = math.hypot(wx - here[0], wz - here[2])
                    if d <= FLAG_ON_GATE and (best is None or d < best[0]):
                        best = (d, gi, [round(wx, 3), round(it['pos'][1] + m[1], 3), round(wz, 3)], m[0] < 0, it['yaw'])
        if best:
            # The flag's panel hangs to its +x: on the left upright turn it round so it hangs outwards.
            index = add_item(flag_variant(kit['flag'], catalog, False, e.get('pass') or 'left'), 0, 0,
                             round(best[4] + (180.0 if best[3] else 0.0), 2), on=best[1])
            items[index]['pos'] = best[2]
            notes.append('flag #%s mounted on its gate (%.1f m from the upright)' % (e.get('n'), best[0]))
        else:
            index = add_item(flag_variant(kit['flag'], catalog, True, e.get('pass') or 'left'), east, north, 0.0)
        flag_item[id(e)] = index
        placed_flags.append((east, north, index))
    # Turns round flags, inserted in their place in the sheet's order.
    full = []
    for e in order:
        if e['type'] == 'flag':
            if id(e) in flag_item:
                mk = {'item': flag_item[id(e)], 'mark': e.get('pass') or 'left', '_n': e['n']}
                if e.get('orbit'):
                    mk['orbit'] = True      # the reference draws a full circle round this flag
                full.append(mk)
        else:
            match = [r for r in route if r['_n'] == e['n']]
            full.extend(match)
    route = full
    # The owner's race order (research/tracks/<slug>/owner_route.json, line review 2026-12-17), when he calls the moves
    # himself: [{"n": sheet number, "flip": bool (optional, else as the sheet), "split_s" / "loop_over" / "orbit": true,
    # "mark": "left"/"right" for a flag}]. Every obstacle stays on the map; only the order and the moves change.
    own_route = '%s/%s/owner_route.json' % (RESEARCH, spec['slug'])
    if os.path.exists(own_route):
        orr = json.load(open(own_route, encoding='utf8'))
        by_n = {}
        for r in route:
            by_n.setdefault(r.get('_n'), r)
        new = []
        for o in orr['route']:
            base = by_n.get(o['n'])
            if base is None:
                raise SystemExit('%s: owner_route number %s is not in the race order built from the sheet' % (spec['slug'], o['n']))
            r = {k: v for k, v in base.items() if k not in ('split_s', 'loop_over', 'orbit')}
            for k in ('flip', 'mark'):
                if k in o:
                    r[k] = o[k]
            for k in ('split_s', 'loop_over', 'orbit'):
                if o.get(k):
                    r[k] = True
            new.append(r)
        route = new
        notes.append('race order from owner_route.json (%d passes)' % len(route))
    # Route index -> sheet number, for the audit tools (guide warnings name route indices).
    route_n = [r.get('_n') for r in route]
    for r in route:
        r.pop('_n', None)
    try:
        os.makedirs(ROOT + '/work/route_n', exist_ok=True)
        json.dump(route_n, open('%s/work/route_n/%s.json' % (ROOT, spec['slug']), 'w', encoding='utf8'))
    except OSError:
        pass
    # Flags rounded once on the launch run (before the first gate; not part of the lap), nearest the start first.
    launch_el = next((e for e in els if e['type'] == 'launch' and e.get('n') is None), None)
    run_up_flags = [e for e in els if e['type'] == 'flag' and e.get('n') is None and id(e) in flag_item]
    if launch_el:
        lx, ly = launch_el['x'], launch_el['y']
        run_up_flags.sort(key=lambda e: math.hypot(e['x'] - lx, e['y'] - ly))
    run_up = [{'item': flag_item[id(e)], 'mark': e.get('pass') or 'left'} for e in run_up_flags]

    for e in els:
        if e['type'] == 'launch' and e.get('n') is None and spawn is None:
            east, north = place(e)
            # The real track's start spot, facing the way the sheet's line leaves it; without a heading on the sheet,
            # facing the first thing flown (a run-up flag, else the first gate).
            if e.get('heading_deg') is not None:
                h = float(e['heading_deg']) + turn
            elif run_up_flags or flown:
                fe, fn = place(run_up_flags[0] if run_up_flags else flown[0])
                h = math.degrees(math.atan2(fn - north, fe - east))
            else:
                h = turn
            spawn = {'pos': [round(east, 3), 0.3, round(-north, 3)], 'yaw': yaw_for(h), 'auto': False}

    untangle(items, catalog, notes)

    track = {
        'version': 2, 'id': 'builtin_' + spec['slug'], 'name': spec.get('name', layout['name']), 'zone': zone_id,
        'laps': int(layout.get('laps') or spec.get('laps') or 3), 'author': layout.get('organiser', ''),
        'series': spec.get('series', layout.get('series') or ('%s %s' % (layout.get('organiser', ''), layout.get('year', ''))).strip()),
        'source': '%s %s. %s' % (layout.get('organiser', ''), layout.get('year', ''), '; '.join(layout.get('source_urls', [])[:2])),
        'drone': {'vehicle': spec.get('drone', kit['drone'])},
        'items': items, 'route': route,
    }
    if run_up:
        track['run_up'] = run_up
    track['spawn'] = spawn if spawn else {'pos': [0, 0.3, 0], 'yaw': 0, 'auto': True}
    # The racing line drawn on the reference (research/tracks/<slug>/ref_line.json, tools/ref_lines.py), in the
    # track's plan [x, z]: tools/ref_fit shapes the guide to follow it.
    ref = '%s/%s/ref_line.json' % (RESEARCH, spec['slug'])
    if os.path.exists(ref):
        rl = json.load(open(ref, encoding='utf8'))
        lines = []
        for line in rl['lines']:
            pts = []
            for q in line:
                e, n = place({'x': q[0], 'y': q[1]})
                pts.append([round(e, 2), round(-n, 2)])
            lines.append(pts)
        track['ref_line'] = {'source': rl.get('source', ''), 'lines': lines}
        # The fitted shape (test/checkproj/tests/ref_fit.gd): shaping points along the drawn line, and the flags whose
        # turn they draw ("arc": false). Only when it was fitted to this very route.
        fitf = '%s/%s/ref_fit.json' % (RESEARCH, spec['slug'])
        if os.path.exists(fitf):
            fit = json.load(open(fitf, encoding='utf8'))
            ok = all(0 <= int(sp['after']) < len(route) for sp in fit['line_shape']) and \
                all(0 <= int(k) < len(route) and 'mark' in route[int(k)] for k in fit.get('arc_off', []))
            if ok:
                track['line_shape'] = [{'after': int(sp['after']), 'pos': sp['pos']} for sp in fit['line_shape']]
                for k in fit.get('arc_off', []):
                    route[int(k)]['arc'] = False
            else:
                print('    note: ref_fit.json does not match the route, not applied')

    # Hand-set shaping points read off the organiser's drawing where the automatic line strays from it (recheck
    # 2026-12-19): research/tracks/<slug>/hand_vias.json {"source", "vias": [{"after_n": sheet number of the pass they
    # follow, "sheet": [x, y], "y": height m}]}, in drawing order. Added to the fitted ones.
    handf = '%s/%s/hand_vias.json' % (RESEARCH, spec['slug'])
    if os.path.exists(handf):
        hv = json.load(open(handf, encoding='utf8'))
        shape = list(track.get('line_shape', []))
        for v in hv['vias']:
            slots = [i for i, n in enumerate(route_n) if n == v['after_n']]
            if not slots:
                print('    note: hand via after sheet %s: no such pass' % v['after_n'])
                continue
            e, n = place({'x': v['sheet'][0], 'y': v['sheet'][1]})
            shape.append({'after': slots[-1] if v.get('pass', 'last') == 'last' else slots[0],
                          'pos': [round(e, 2), round(float(v.get('y', 1.5)), 2), round(-n, 2)]})
        shape.sort(key=lambda sp: sp['after'])          # stable: drawing order kept after the same pass
        track['line_shape'] = shape
        # flags whose turn the points draw (their own arc off), by sheet number
        for fn in hv.get('arc_off_n', []):
            for i, n in enumerate(route_n):
                if n == fn and 'mark' in route[i]:
                    route[i]['arc'] = False
        notes.append('line: %d hand-set points from %s' % (len(hv['vias']), hv.get('source', 'the drawing')))

    # The owner's own line, drawn in the editor during the line review (tools/review_merge.py, 2026-12-17): it wins over
    # the fitted one. Same form as the track file: shaping points after route entries, positions relative to the zone.
    own = '%s/%s/owner_line.json' % (RESEARCH, spec['slug'])
    if os.path.exists(own):
        ol = json.load(open(own, encoding='utf8'))
        ok = all(0 <= int(sp['after']) < len(route) for sp in ol['line_shape']) and \
            all(0 <= int(k) < len(route) and 'mark' in route[int(k)] for k in ol.get('arc_off', []))
        if ok:
            for e in route:
                e.pop('arc', None)
            # Line moves the owner set on passes (split-S in, power loop out, 360 round a flag): his choice replaces
            # the layout's.
            if 'moves' in ol and all(0 <= int(k) < len(route) for ks in ol['moves'].values() for k in ks):
                for e in route:
                    for m in ('split_s', 'loop_over', 'orbit'):
                        e.pop(m, None)
                for m, ks in ol['moves'].items():
                    for k in ks:
                        route[int(k)][m] = True
            if ol['line_shape']:
                track['line_shape'] = [{k: sp[k] for k in ('after', 'pos', 'loop', 'c', 'in', 'out') if k in sp} for sp in ol['line_shape']]
            else:
                track.pop('line_shape', None)
            # The drawn curve (owner 2026-12-17): his points' handles and each gate's two handles.
            for e in route:
                e.pop('h_in', None)
                e.pop('h_out', None)
            for k, hs in (ol.get('handles') or {}).items():
                if 0 <= int(k) < len(route):
                    route[int(k)].update(hs)
            if ol.get('line_curve'):
                track['line_curve'] = True
            else:
                track.pop('line_curve', None)
            for k in ol.get('arc_off', []):
                route[int(k)]['arc'] = False
        else:
            print('    note: owner_line.json does not match the route, not applied')

    # The reference course's own cones (tools/ref_cones.py, 2026-12-18): shown instead of the evenly spaced path cones.
    rc = '%s/%s/ref_cones.json' % (RESEARCH, spec['slug'])
    if os.path.exists(rc):
        cones = json.load(open(rc, encoding='utf8')).get('cones') or []
        if cones:
            track['cones'] = [{'id': c['id'], 'pos': c['pos']} for c in cones]

    # The owner's whole layout (tools/review_merge.py --all, line review 2026-12-18: "Take everything"): his saved
    # gates, race order, start pad, run-up and line replace what the sheet built. Wins over owner_route / owner_line.
    own_track = '%s/%s/owner_track.json' % (RESEARCH, spec['slug'])
    if os.path.exists(own_track):
        ot = json.load(open(own_track, encoding='utf8'))
        n_of_item = {}
        for k, r in enumerate(route):
            if k < len(route_n) and route_n[k] is not None:
                n_of_item.setdefault(r['item'], route_n[k])
        for key in OWNER_TRACK_KEYS:
            if key in ot:
                track[key] = ot[key]
            else:
                track.pop(key, None)
        items, route = track['items'], track['route']
        try:
            json.dump([n_of_item.get(r.get('item')) for r in route], open('%s/work/route_n/%s.json' % (ROOT, spec['slug']), 'w', encoding='utf8'))
        except OSError:
            pass
        notes.append('layout from owner_track.json (%d items, %d passes)' % (len(items), len(route)))

    lo, hi = zone['bounds']['min'], zone['bounds']['max']
    half_x, half_z = (hi[0] - lo[0]) / 2.0, (hi[2] - lo[2]) / 2.0
    ex = max(abs(i['pos'][0]) for i in items) if items else 0.0
    ez = max(abs(i['pos'][2]) for i in items) if items else 0.0
    fit = 'fits' if ex <= half_x and ez <= half_z else 'OUTSIDE THE ZONE'
    print('%-28s zone %-6s %2d items %2d route  extent +-%.1f x +-%.1f m of +-%.1f x +-%.1f  %s' % (spec['slug'], zone_id, len(items), len(route), ex, ez, half_x, half_z, fit))
    for n in sorted(set(notes)):
        print('    note: ' + n)
    return track

def _plan_box(it, catalog):
    """Plan-view corners (x, z) of an item's box, and its height range."""
    a = catalog[it['gate']]['aabb']
    yaw = math.radians(float(it.get('yaw', 0.0)))
    c, s = math.cos(yaw), math.sin(yaw)
    px, pz = it['pos'][0], it['pos'][2]
    pts = [(px + x * c + z * s, pz - x * s + z * c) for x, z in ((a[0], a[2]), (a[3], a[2]), (a[3], a[5]), (a[0], a[5]))]
    return pts, (it['pos'][1] + a[1], it['pos'][1] + a[4])


def _boxes_cut(p, q):
    for poly in (p, q):
        for i in range(4):
            x1, z1 = poly[i]
            x2, z2 = poly[(i + 1) % 4]
            nx, nz = z1 - z2, x2 - x1
            ln = math.hypot(nx, nz) or 1.0
            pa = [(nx * x + nz * z) / ln for x, z in p]
            qa = [(nx * x + nz * z) / ln for x, z in q]
            if max(pa) <= min(qa) + 1e-3 or max(qa) <= min(pa) + 1e-3:
                return False
    return True


def untangle(items, catalog, notes):
    """Frames that cut into each other are not in the real track: the sheets space gates for the organiser's own
    frames (a standard MultiGP frame is 8 ft wide, the game's 7x6 ft gate 10 ft). Gates side by side in one plane
    become a linked pair with uprights touching (the editor moves them as one); a flag standing against a frame
    steps clear of it; anything else crossing is pushed apart, half each."""
    def root(i):
        seen = 0
        while items[i].get('on', -1) >= 0 and seen < 20:
            i = items[i]['on']
            seen += 1
        return i

    def move(r, dx, dz):
        for k, it in enumerate(items):
            if root(k) == r:
                it['pos'][0] = round(it['pos'][0] + dx, 3)
                it['pos'][2] = round(it['pos'][2] + dz, 3)

    def is_marker(i):
        return catalog[items[i]['gate']].get('kind') in ('flag', 'cone', 'pole', 'pylon')

    def width(i):
        a = catalog[items[i]['gate']]['aabb']
        return a[3] - a[0]

    told = set()
    for rounds in range(120):
        moved = False
        for i in range(len(items)):
            for j in range(i + 1, len(items)):
                ri, rj = root(i), root(j)
                if ri == rj or items[ri].get('beside', -1) == rj or items[rj].get('beside', -1) == ri:
                    continue
                pi, yi = _plan_box(items[i], catalog)
                pj, yj = _plan_box(items[j], catalog)
                if yi[1] <= yj[0] + 0.01 or yj[1] <= yi[0] + 0.01 or not _boxes_cut(pi, pj):
                    continue
                a, b = items[ri], items[rj]
                ya, yb = math.radians(a['yaw']), math.radians(b['yaw'])
                u = (math.cos(ya), -math.sin(ya))         # a's width axis in (x, z)
                nrm = (math.sin(ya), math.cos(ya))        # a's facing axis in (x, z)
                dx, dz = b['pos'][0] - a['pos'][0], b['pos'][2] - a['pos'][2]
                along = dx * u[0] + dz * u[1]
                across = dx * nrm[0] + dz * nrm[1]
                gates_both = not is_marker(ri) and not is_marker(rj)
                if gates_both and abs(math.cos(ya - yb)) > 0.9 and abs(across) < 0.6 and abs(along) > 0.3:
                    pitch = (width(ri) + width(rj)) / 2.0 + 0.02
                    grow = (pitch - abs(along)) / 2.0 * (1.0 if along > 0 else -1.0)
                    move(ri, -u[0] * grow, -u[1] * grow)
                    move(rj, u[0] * grow - nrm[0] * across, u[1] * grow - nrm[1] * across)
                    if a.get('beside', -1) < 0 and b.get('beside', -1) < 0:
                        b['beside'] = ri
                    notes.append('%s / %s side by side with frames cutting into each other: uprights set touching (%.2f m -> %.2f m apart)'
                                 % (a['gate'], b['gate'], abs(along), pitch))
                    moved = True
                    continue
                d = math.hypot(dx, dz)
                ex, ez = (dx / d, dz / d) if d > 1e-3 else (u[0], u[1])
                step = 0.05
                if is_marker(rj) and b.get('on', -1) < 0:
                    move(rj, ex * step, ez * step)
                elif is_marker(ri) and a.get('on', -1) < 0:
                    move(ri, -ex * step, -ez * step)
                else:
                    move(ri, -ex * step / 2, -ez * step / 2)
                    move(rj, ex * step / 2, ez * step / 2)
                if (ri, rj) not in told:
                    told.add((ri, rj))
                    notes.append('%s / %s frames cut into each other: moved apart' % (a['gate'], b['gate']))
                moved = True
        if not moved:
            return
    notes.append('UNTANGLE: frames still cut into each other after 120 rounds')



RG_CELL = 0.6096        # 24 in between pipe centres
RG_FLOOR = 0.0138       # the feet (fittings) lift the lattice's floor level by their radius


def build_racegow(spec, catalog, zones):
    """A RaceGOW track: one PVC structure (its own model) and the planes of its published flight sequence, read
    from the organiser's animated diagram by tools/rg_planes.py (work/racegow/<slug>_planes.json)."""
    layout = json.load(open('%s/%s/layout.json' % (RESEARCH, spec['slug']), encoding='utf8'))
    planes = json.load(open('%s/work/racegow/%s_planes.json' % (ROOT, spec['slug']), encoding='utf8'))['planes']
    gid = spec['structure']
    assert gid in catalog, 'structure model missing from the catalogue: ' + gid

    def local(p):
        return [(p[0] - 1.0) * RG_CELL, p[1] * RG_CELL + RG_FLOOR, (p[2] - 1.5) * RG_CELL]

    route, unsure = [], 0
    for p in planes:
        axis = 'xyz'.index(p['axis'])
        cs = [local(c) for c in p['corners']]
        centre = [sum(c[i] for c in cs) / 4.0 for i in range(3)]
        ext = [max(c[i] for c in cs) - min(c[i] for c in cs) for i in range(3)]
        margin = 0.03
        if axis == 0:
            size, up = [ext[2] - margin, ext[1] - margin], [0, 1, 0]
        elif axis == 2:
            size, up = [ext[0] - margin, ext[1] - margin], [0, 1, 0]
        else:
            size, up = [ext[0] - margin, ext[2] - margin], [0, 0, 1]
        sign = p['normal'][axis] or 1.0
        normal = [0, 0, 0]
        normal[axis] = sign
        # Direction is certain only when the arrow in the diagram clearly crosses the plane that way.
        clear = p.get('by_arrow', 0) != 0 and (p.get('agree', True) or abs(p.get('arrow_cos', 0)) >= 0.8)
        unsure += 0 if clear else 1
        route.append({'item': 0, 'opening': 0, 'flip': False, 'either': not clear,
                      'plane': {'center': [round(v, 4) for v in centre], 'normal': normal, 'up': up, 'size': [round(v, 4) for v in size], 'shape': 'rect'}})
    # Start pad: on the floor beside the structure, level with the first plane, looking the way it is flown.
    first = route[0]['plane']
    n = first['normal']
    start = [first['center'][0] - n[0] * 1.3, 0.05, first['center'][2] - n[2] * 1.3]
    box = catalog[gid]['aabb']
    if box[0] - 0.3 < start[0] < box[3] + 0.3 and box[2] - 0.3 < start[2] < box[5] + 0.3:
        start[0] = box[3] + 0.9
    heading = math.degrees(math.atan2(-n[0], -n[2])) if abs(n[1]) < 0.5 else 0.0
    track = {
        'version': 2, 'id': 'builtin_' + spec['slug'], 'name': spec.get('name', layout['name']), 'zone': spec['zone'],
        'laps': int(layout.get('laps') or spec.get('laps') or 3), 'author': 'RaceGOW',
        'series': spec.get('series', layout.get('series', 'RaceGOW')),
        'source': 'RaceGOW (International Game of Whoop) %s. %s' % (layout.get('year', ''), '; '.join(layout.get('source_urls', [])[:2])),
        'drone': {'vehicle': spec.get('drone', '65mm_freestyle')},
        'items': [{'gate': gid, 'pos': [0.0, 0.0, 0.0], 'yaw': 0.0, 'on': -1}], 'route': route,
        'spawn': {'pos': [round(v, 3) for v in start], 'yaw': round(heading, 2), 'auto': False},
    }
    # "vias" in the planes file: {"<plane index, 0-based>": [[x, y, z], ...]} shaping points of the racing line after that
    # pass, in lattice units like the corners (recheck 2026-12-19: where the diagram's line goes round behind a cube).
    pf = json.load(open('%s/work/racegow/%s_planes.json' % (ROOT, spec['slug']), encoding='utf8'))
    shape = [{'after': int(k), 'pos': [round(v, 4) for v in local(q)]}
             for k, pts in sorted(pf.get('vias', {}).items(), key=lambda kv: int(kv[0])) for q in pts]
    if shape:
        track['line_shape'] = shape
    print('%-28s zone %-6s structure %s, %d planes (%d count either way: direction unclear in the diagram)' % (spec['slug'], spec['zone'], gid, len(route), unsure))
    return track


def main():
    catalog = load_catalog()
    zones = json.load(open(ZONES, encoding='utf8'))['zones']
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(OUT):
        # style_*: tools/make_style_tracks.py; mambo_*: the owner's own shipped tracks (tools/add_mambo_track.py)
        if f.endswith('.json') and not f.startswith('style_') and not f.startswith('mambo_'):
            os.remove(OUT + '/' + f)
    index = []
    for number, spec in enumerate(TRACKS):
        track = build_racegow(spec, catalog, zones) if spec.get('racegow') else build(spec, catalog, zones, number)
        name = spec['slug'] + '.json'
        json.dump(track, open(OUT + '/' + name, 'w', encoding='utf8'), indent='\t')
        index.append(name)
    json.dump(index, open(OUT + '/index.json', 'w', encoding='utf8'), indent='\t')
    print('wrote %d tracks' % len(index))
    # RaceGOW tracks built from lattice poles (tools/rg_lattice_tracks.json): written and slotted in after the others
    # of their season.
    import rg_lattice_track
    sys.argv = [sys.argv[0]]
    rg_lattice_track.main()
    import make_style_tracks
    print('index with the style tracks: %d' % make_style_tracks.merge_index())


if __name__ == '__main__':
    main()
