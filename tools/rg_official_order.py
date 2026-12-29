"""The race order and line of RaceGOW 5 Track 4 and Track 5 as the organiser flies them (corrected 2026-12-29).

  map_kowloon/.venv/Scripts/python.exe tools/rg_official_order.py [--check]

Read frame by frame off the animated diagrams of racegow.com/racegow5 (on that page a diagram stands BELOW its title) and checked
against the organiser's narrated flights (YDY7uOv0V6Y, nrQ571-0who). In lattice units, one = a 24 inch cell: a across, b up, c along;
the pipes are those already in the track files, only "route" and the racing line are written. The passes of Track 4 go into
tools/rg_lattice_tracks.json as well; after tools/rg_lattice_track.py run this again (the line).

A pass: [axis, value, [lo, hi], [lo, hi], way] = the rectangle at axis = value over the two other axes (a, b, c order), flown towards
+axis or -axis; a list of passes = one pass with several faces, any of them counts, the line goes through the first.
The line is the organiser's own flight path (tools/rg_official_paths.json), laid as a drawn line ("line_curve"): Bezier pieces from
crossing to crossing, with a point in between where one piece strays more than FIT from the path.
"""
import json, math, os, sys
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
CELL, Z0, GAP = 0.6096, 0.0138, 0.03          # an opening = the cell less the pipe
FIT = 0.02                                    # cells: 12 mm
PATHS = json.load(open(ROOT + '/tools/rg_official_paths.json', encoding='utf8'))

T4 = {
    'passes': [
        ['z', 3, [0, 1], [0, 1], -1],         # 1 start gate
        ['x', 1, [1, 2], [0, 1], 1],          # 2 up, through the upper gate
        ['x', 1, [0, 1], [0, 1], -1],         # 3 split-S, back through the lower gate
        ['x', 1, [0, 2], [-1, 0], 1],         # 4 round the outer pole
        ['x', 1, [0, 1], [0, 1], -1],         # 5 the lower gate again
        ['z', 1, [1, 2], [0, 1], -1],         # 6 slalom: round the tall pole, back between the lower legs
        ['y', 1, [1, 2], [1, 2], 1],          # 7 round the outer leg, up through the level gate
        ['z', 1, [1, 2], [1, 2], -1],         # 8 out through the back
        ['x', 1, [1, 2], [0, 1], -1],         # 9 left through the upper gate
        ['z', 1, [1, 2], [2, 3], -1],         # 10 left round the tall pole, over the top bar
        ['x', 1, [2, 3], [0, 1], -1],         # 11 left again, over the upper gate
        ['x', 2, [1, 2], [1, 2], 1],          # 12 down round the pole, through the cube
        ['y', 1, [1, 2], [1, 2], -1],         # 13 right round the corner, drop through the level gate
    ],
}
T5 = {
    'passes': [
        ['z', 0, [1, 2], [0, 1], -1],         # 1 start gate
        ['z', 0, [2, 3], [0, 2], 1],          # 2 back round the outer post
        [['x', 1, [1, 2], [0, 1], -1], ['z', 0, [1, 2], [1, 2], -1]],            # 3 over the two low gates
        ['z', 1, [-1, 0], [0, 3], 1],         # 4 round the tall pole
        [['z', 1, [1, 2], [1, 3], -1], ['z', 1, [0, 1], [2, 3], -1]],            # 5 round or over the upper gate
        ['z', 1, [0, 1], [1, 2], 1],          # 6 back through the upper gate
        ['z', 1, [-1, 0], [0, 3], -1],        # 7 round the tall pole
        ['z', 1, [0, 1], [0, 1], 1],          # 8 the lower gate
        ['z', 1, [-1, 0], [0, 3], -1],        # 9 round the tall pole
        ['x', 1, [0, 1], [0, 1], 1],          # 10 under the short end of the long bar
        ['x', 1, [0, 1], [1, 3], -1],         # 11 back under its long side
        ['x', 1, [1, 2], [1, 3], 1],          # 12 over it
        ['x', 1, [0, 1], [1, 3], -1],         # 13 under it again
        ['z', 3, [1, 2], [1, 2], -1],         # 14 round the back, through the uprights towards the track
        ['z', 1, [-1, 0], [0, 3], -1],        # 15 left of the tall pole
        ['z', 0, [2, 3], [0, 2], 1],          # 16 all the way round the start gate
        ['z', 3, [1, 2], [1, 2], 1],          # 17 back through the uprights
        ['z', 3, [2, 3], [0, 2], -1],         # 18 round the right one
        ['z', 3, [1, 2], [0, 1], 1],          # 19 the low gate
        ['x', 1, [1, 2], [1, 3], 1],          # 20 round the left upright, over the long bar
    ],
}


def face(p, local):
    axis, value, r1, r2, way = p
    k = 'xyz'.index(axis)
    o = [i for i in range(3) if i != k]
    c = [0.0] * 3
    c[k], c[o[0]], c[o[1]] = value, sum(r1) / 2.0, sum(r2) / 2.0
    n = [0, 0, 0]
    n[k] = way
    s1, s2 = (r1[1] - r1[0]) * CELL - GAP, (r2[1] - r2[0]) * CELL - GAP
    # [width, height]: the up side is b, or c for a level face.
    size = {'x': [s2, s1], 'y': [s1, s2], 'z': [s1, s2]}[axis]
    return {'center': [round(v, 4) for v in local(c)], 'normal': n, 'up': [0, 0, 1] if axis == 'y' else [0, 1, 0],
            'size': [round(v, 4) for v in size], 'shape': 'rect'}


def spline(path):
    """The path at any picture number: a closed cubic spline through its points."""
    x = np.array(path, float)
    n = len(x)
    m = np.zeros((n, n))
    for i in range(n):
        m[i, i], m[i, (i - 1) % n], m[i, (i + 1) % n] = 4, 1, 1
    d = np.linalg.solve(m, 3 * (np.roll(x, -1, 0) - np.roll(x, 1, 0)))

    def at(t, slope=False):
        i = int(math.floor(t))
        f = t - i
        p, q, u, v = x[i % n], x[(i + 1) % n], d[i % n], d[(i + 1) % n]
        a, b = 2 * p - 2 * q + u + v, -3 * p + 3 * q - 2 * u - v
        return 3 * a * f * f + 2 * b * f + u if slope else ((a * f + b) * f + u) * f + p
    return at, n


def piece(at, t0, t1):
    """Handles of the Bezier piece along the path from t0 to t1 and how far it strays."""
    pts = np.array([at(t) for t in np.linspace(t0, t1, 41)])
    p, q = pts[0], pts[-1]
    a, b = at(t0, True), -at(t1, True)
    a, b = a / np.linalg.norm(a), b / np.linalg.norm(b)
    s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]
    u = s / s[-1]
    for _ in range(12):
        c0, c1, c2, c3 = (1 - u) ** 3, 3 * u * (1 - u) ** 2, 3 * u * u * (1 - u), u ** 3
        m = np.concatenate([np.stack([c1 * a[k], c2 * b[k]], 1) for k in range(3)])
        r = np.concatenate([pts[:, k] - (c0 + c1) * p[k] - (c2 + c3) * q[k] for k in range(3)])
        h = np.clip(np.linalg.lstsq(m, r, rcond=None)[0], s[-1] * .05, s[-1])
        w = np.linspace(0, 1, 401)[:, None]
        z = (1 - w) ** 3 * p + 3 * w * (1 - w) ** 2 * (p + a * h[0]) + 3 * w * w * (1 - w) * (q + b * h[1]) + w ** 3 * q
        d = np.linalg.norm(pts[:, None] - z[None], axis=2)
        u = np.maximum.accumulate(w[d.argmin(1), 0])
    return a * h[0], b * h[1], d.min(1).max()


def line(slug):
    """The crossings [point, handle in, handle out] and per pass the points up to the next one [[point, in, out]]."""
    at, n = spline(PATHS[slug]['path'])
    ts = PATHS[slug]['passes']
    cross = [[at(t), None, None] for t in ts]
    between = [[] for _ in ts]
    for k, t0 in enumerate(ts):
        t1 = ts[k + 1] if k + 1 < len(ts) else ts[0] + n
        for parts in range(1, 9):
            cut = np.linspace(t0, t1, parts + 1)
            got = [piece(at, a, b) for a, b in zip(cut, cut[1:])]
            if max(g[2] for g in got) < FIT:
                break
        mids = [[at(t), None, None] for t in cut[1:-1]]
        chain = [cross[k]] + mids + [cross[(k + 1) % len(ts)]]
        for i, g in enumerate(got):
            chain[i][2], chain[i + 1][1] = g[0], g[1]
        between[k] = mids
    return cross, between


def write(slug, spec, local, place):
    """local: lattice point -> the structure's own space; place: from there onto the court."""
    path = '%s/godot/racemod/tracks/%s.json' % (ROOT, slug)
    raw = open(path, encoding='utf8').read()
    t = json.loads(raw)
    r4 = lambda v: [round(float(x), 4) + 0.0 for x in v]
    along = lambda v: [a - b for a, b in zip(place([x * CELL for x in v]), place([0, 0, 0]))]        # a direction: no offset
    cross, between = line(slug)
    route, shape = [], []
    for i, p in enumerate(spec['passes']):
        faces = p if isinstance(p[0], list) else [p]
        k = 'xyz'.index(faces[0][0])
        at, h_in, h_out = cross[i]
        assert abs(at[k] - faces[0][1]) < 0.03, (slug, i + 1, at)
        at = np.array(at)
        at[k] = faces[0][1]
        plane = face(faces[0], local)
        plane['line'] = r4(local(at))
        if len(faces) > 1:
            plane['also'] = [face(f, local) for f in faces[1:]]
        up, z = np.array(plane['up'], float), np.array(plane['normal'], float)
        own = np.stack([np.cross(up, z), up, z])             # the opening's frame: side, up, direction of flight
        assert (own @ h_out)[2] > 0, (slug, i + 1, 'flown the wrong way')
        route.append({'item': 0, 'opening': 0, 'flip': False, 'either': False, 'plane': plane,
                      'h_in': r4(own @ h_in * CELL), 'h_out': r4(own @ h_out * CELL)})
        shape += [{'after': i, 'pos': r4(place(local(q))), 'in': r4(along(a)), 'out': r4(along(b))} for q, a, b in between[i]]
    new = {k: route if k == 'route' else v for k, v in t.items() if k not in ('line_shape', 'line_curve')}
    new['line_curve'] = True
    new['line_shape'] = shape
    out = json.dumps(new, **STYLE(raw))
    if raw.endswith('\n'):
        out += '\n'
    if '--check' in sys.argv:
        return print(slug, 'same' if out == raw else 'DIFFERENT')
    open(path, 'w', encoding='utf8', newline='').write(out)
    print(slug, len(route), 'passes,', len(shape), 'points between')


def STYLE(raw):
    if raw.startswith('{\n'):
        ind = len(raw.split('\n')[1]) - len(raw.split('\n')[1].lstrip(' \t'))
        return {'indent': '\t' if raw.split('\n')[1].startswith('\t') else ind, 'ensure_ascii': False}
    return {'separators': (', ', ': ') if '": ' in raw[:200] else (',', ':'), 'ensure_ascii': False}


def main():
    # Track 4: pipe by pipe; planes stand in the space of the first upright pole, which is turned the way the court is.
    t = json.load(open(ROOT + '/godot/racemod/tracks/racegow_2025_s5t4.json', encoding='utf8'))
    it = t['items'][0]
    turn = lambda q, yaw: [q[0] * math.cos(yaw) + q[2] * math.sin(yaw), q[1], -q[0] * math.sin(yaw) + q[2] * math.cos(yaw)]
    on = lambda it: (lambda q: [a + b for a, b in zip(it['pos'], turn(q, math.radians(it['yaw'])))])
    write('racegow_2025_s5t4', T4, lambda c: [(c[0] - 1.5) * CELL, c[1] * CELL + Z0, (c[2] - 0.5) * CELL], on(it))
    t = json.load(open(ROOT + '/godot/racemod/tracks/racegow_2025_s5t5.json', encoding='utf8'))
    write('racegow_2025_s5t5', T5, lambda c: [(c[0] - 1.0) * CELL, c[1] * CELL + Z0, (c[2] - 1.5) * CELL], on(t['items'][0]))
    # The spec the pipe track was first built from says the same.
    path = ROOT + '/tools/rg_lattice_tracks.json'
    spec = json.load(open(path, encoding='utf8'))
    for s in spec['tracks']:
        if s['slug'] == 'racegow_2025_s5t4':
            s['planes'] = T4['passes']
            s.pop('vias', None)
            s['how'] = ('Pipes read from the official animated diagram (20 pipes = the RaceGOW 5 set), camera fit 1.52 px. Order, directions and line: '
                        'tools/rg_official_order.py (2026-12-29, diagram read frame by frame + the organiser\'s narrated flight).')
    if '--check' not in sys.argv:
        open(path, 'w', encoding='utf8', newline='\r\n').write(json.dumps(spec, indent=1, ensure_ascii=False) + '\n')


if __name__ == '__main__':
    main()
