"""RaceGOW tracks built from the shared lattice pieces (one RGV pole per pipe) instead of a whole-structure model.

    python tools/rg_lattice_track.py [slug ...]       (default: every entry of tools/rg_lattice_tracks.json)
    python tools/rg_lattice_track.py --spec <draft.json> --out <folder> [slug ...]   (drafts, index untouched)

tools/rg_lattice_tracks.json holds, per track: slug, name, series, source, pipes ("abc-def" on the RaceGOW lattice:
a across, b up (0 = floor), c along; one step = one 24 in cell) and planes, the flight sequence: [axis, value,
[lo, hi], [lo, hi], sign] = the lattice rectangle at <axis> = value spanning the two other axes in x, y, z order
(x plane: b then c; y plane: a then c; z plane: a then b), flown towards +axis (sign 1) or -axis (sign -1); sign 0 = either way.
Every pipe becomes an RGV item (pole piece: tipped over with yaw / pitch for the level ones), so the frame is drawn
by the shared lattice code (joints and floor feet made where pipes meet) and the track stays editable piece by piece.
Optional "vias" (shaping points of the racing line after a pass, in lattice units) become the track's line_shape.
Planes are route entries with their own "plane" in the frame of the first upright pole (a pure translation).
Writes godot/racemod/tracks/<slug>.json and puts it into index.json after the other RaceGOW tracks of its season.
"""
import json, math, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
SPEC = ROOT + '/tools/rg_lattice_tracks.json'
OUT = ROOT + '/godot/racemod/tracks'
CELL = 0.6096        # 24 in between pipe centres
H = 0.3048           # half a cell: the RGV pole stands on the front-left corner of its cell
Z0 = 0.0138          # lattice kit "rg" z0: pipe centre above the floor (the feet's radius)


def node(s):
    return int(s[0]), int(s[1]), int(s[2])


def build(spec):
    pipes = [(node(p[:3]), node(p[4:7])) for p in spec['pipes']]
    ns = [n for p in pipes for n in p]
    a0, a1 = min(n[0] for n in ns), max(n[0] for n in ns)
    c0, c1 = min(n[2] for n in ns), max(n[2] for n in ns)
    ca, cc = (a0 + a1) / 2.0, (c0 + c1) / 2.0

    def world(a, b, c):
        return [(a - ca) * CELL, b * CELL + Z0, (c - cc) * CELL]

    items = []
    anchor = None
    for pa, pb in pipes:
        if pb < pa:
            pa, pb = pb, pa
        d = [pb[k] - pa[k] for k in range(3)]
        assert sorted(abs(v) for v in d) == [0, 0, 1], 'not a unit lattice edge: %s-%s' % (pa, pb)
        x, y, z = world(*pa)
        if d[1]:      # upright: yaw 0, pitch 0, the pole's segment is (-H, Z0, -H) .. (-H, Z0 + CELL, -H)
            pos, yaw, pitch = [x + H, y - Z0, z + H], 0.0, 0.0
        elif d[0]:    # level along +x: yaw 90, pitch 90 turns the segment to (Z0 + t CELL, H, H)
            pos, yaw, pitch = [x - Z0, y - H, z - H], 90.0, 90.0
        else:         # level along +z: pitch 90 turns it to (-H, H, Z0 + t CELL)
            pos, yaw, pitch = [x + H, y - H, z - Z0], 0.0, 90.0
        it = {'gate': 'RGV', 'pos': [round(v, 4) for v in pos], 'yaw': yaw, 'on': -1}
        if pitch:
            it['pitch'] = pitch
        if anchor is None and d[1]:
            anchor = len(items)
        items.append(it)
    if anchor is None:
        raise SystemExit(spec['slug'] + ': no upright pipe to hang the planes on')
    apos = items[anchor]['pos']

    route = []
    for axis, value, r1, r2, sign in spec['planes']:
        k = 'xyz'.index(axis)
        others = [i for i in range(3) if i != k]
        # spans of the two other axes in x, y, z order, as rg_planes.py writes them
        span = {others[0]: r1, others[1]: r2}
        lo = [0.0] * 3
        hi = [0.0] * 3
        lo[k] = hi[k] = value
        for i in others:
            lo[i], hi[i] = span[i]
        wl, wh = world(*lo), world(*hi)
        centre = [(wl[i] + wh[i]) / 2.0 - apos[i] for i in range(3)]
        ext = [abs(wh[i] - wl[i]) for i in range(3)]
        margin = 0.03
        if k == 0:
            size, up = [ext[2] - margin, ext[1] - margin], [0, 1, 0]
        elif k == 2:
            size, up = [ext[0] - margin, ext[1] - margin], [0, 1, 0]
        else:
            size, up = [ext[0] - margin, ext[2] - margin], [0, 0, 1]
        normal = [0, 0, 0]
        normal[k] = 1 if sign >= 0 else -1
        route.append({'item': anchor, 'opening': 0, 'flip': False, 'either': sign == 0,
                      'plane': {'center': [round(v, 4) for v in centre], 'normal': normal, 'up': up,
                                'size': [round(v, 4) for v in size], 'shape': 'rect'}})

    # Start pad: on the floor 1.3 m before the first plane, looking the way it is flown; moved clear of the frame.
    first = spec['planes'][0]
    p0 = route[0]['plane']
    n = p0['normal']
    cx, cz = p0['center'][0] + apos[0], p0['center'][2] + apos[2]
    if abs(n[1]) > 0.5:
        start, heading = [cx + 1.3, 0.05, cz], 90.0
    else:
        start = [cx - n[0] * 1.3, 0.05, cz - n[2] * 1.3]
        heading = math.degrees(math.atan2(-n[0], -n[2]))
    xs = [world(*q)[0] for q in ns]
    zs = [world(*q)[2] for q in ns]
    if min(xs) - 0.3 < start[0] < max(xs) + 0.3 and min(zs) - 0.3 < start[2] < max(zs) + 0.3:
        start[0] = max(xs) + 0.9
    track = {
        'version': 2, 'id': 'builtin_' + spec['slug'], 'name': spec['name'], 'zone': 'small', 'class': 'whoop',
        'laps': spec.get('laps', 3), 'author': 'RaceGOW', 'series': spec['series'], 'source': spec['source'],
        'drone': {'vehicle': '65mm_freestyle'}, 'items': items, 'route': route,
        'spawn': {'pos': [round(v, 3) for v in start], 'yaw': round(heading, 2), 'auto': False},
    }
    # "vias": {"<plane index, 0-based>": [[a, b, c], ...]}: shaping points of the racing line after that pass, in
    # lattice units (where the diagram's arrow swings out, e.g. out of a cube face and back in).
    shape = []
    for k, pts in sorted(spec.get('vias', {}).items(), key=lambda kv: int(kv[0])):
        for p in pts:
            shape.append({'after': int(k), 'pos': [round(v, 4) for v in world(*p)]})
    if shape:
        track['line_shape'] = shape
    if spec.get('note'):
        track['note'] = spec['note']
    return track


def place_in_index(fname):
    ipath = OUT + '/index.json'
    index = json.load(open(ipath, encoding='utf8'))
    if fname in index:
        return
    index.append(fname)

    def key(f):
        if not f.startswith('racegow_'):
            return None
        s = f.split('_')[2].replace('.json', '')          # s5t3
        return int(s[1:s.index('t')]), int(s[s.index('t') + 1:])
    rg = sorted([f for f in index if key(f)], key=key)
    first = min(i for i, f in enumerate(index) if key(f))
    rest = [f for f in index if not key(f)]
    index = rest[:first] + rg + rest[first:]
    json.dump(index, open(ipath, 'w', encoding='utf8'), indent='\t')


def main():
    args = sys.argv[1:]
    spec_path, out_dir = SPEC, OUT
    # --spec <file> --out <dir>: a draft spec built into a scratch folder (no index.json change)
    if '--spec' in args:
        i = args.index('--spec')
        spec_path = args[i + 1]
        del args[i:i + 2]
    if '--out' in args:
        i = args.index('--out')
        out_dir = args[i + 1]
        del args[i:i + 2]
    specs = json.load(open(spec_path, encoding='utf8'))['tracks']
    only = args
    for spec in specs:
        if only and spec['slug'] not in only:
            continue
        track = build(spec)
        fname = spec['slug'] + '.json'
        os.makedirs(out_dir, exist_ok=True)
        json.dump(track, open(out_dir + '/' + fname, 'w', encoding='utf8'), indent='\t')
        if out_dir == OUT:
            place_in_index(fname)
        print('%-24s %2d pipes  %2d planes  (%d either way)' % (spec['slug'], len(track['items']), len(track['route']),
                                                              sum(1 for r in track['route'] if r['either'])))


if __name__ == '__main__':
    main()
