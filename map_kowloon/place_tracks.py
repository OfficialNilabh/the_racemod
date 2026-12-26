"""Stands the tracks in their courts: placements.json + the tracks of the old map (backup) -> godot/racemod/tracks/*.json. Every track keeps its size and shape, it is only
moved and turned.   place_tracks.py [--write]    (without --write: checks only)"""
import json, math, os, sys, glob, numpy as np
import warp; from areas import Z, CO, lay, unlay; from zones import ID
OUT = warp.ROOT + 'godot/racemod/tracks/'; P = json.load(open('placements.json')); ZF = json.load(open('out/the_racemod/racemod_zones.json', encoding='utf8'))['zones']
r4 = lambda v: [round(float(x), 4) + 0. for x in v]
wrap = lambda y: round((y + 180) % 360 - 180, 2) + 0.
def move(t, pl):
    """the track in its new place; heights stay (they count from the floor of the place)"""
    t = json.loads(json.dumps({k: v for k, v in t.items() if k != '_file'})); c = CO[Z[pl['zone']][0]]; a = pl['turn'] + c['a']; z = ZF[ID[pl['zone']]]; b = z['bounds']; mid = np.array([(b['min'][0] + b['max'][0]) / 2, 0, (b['min'][2] + b['max'][2]) / 2])
    o = unlay(np.array([pl['x'], 0, pl['z']]), c) - mid; k, s = math.cos(math.radians(a)), math.sin(math.radians(a))
    d = lambda p: [p[0] * k + p[2] * s, p[1], -p[0] * s + p[2] * k]                         # a direction or offset
    g = lambda p: r4(np.array(d(p)) + o)
    t['class'] = t.get('class') or warp.CLS[t['zone']]; t['zone'] = ID[pl['zone']]
    for i in t['items']: i['pos'] = g(i['pos']); i['yaw'] = wrap(i['yaw'] + a)
    t['spawn'].update(pos=g(t['spawn']['pos']), yaw=wrap(t['spawn']['yaw'] + a))
    for q in t.get('cones', []): q['pos'] = g(q['pos']); q.update({'yaw': wrap(q['yaw'] + a)} if 'yaw' in q else {})
    for q in t.get('line_shape', []):
        q['pos'] = g(q['pos'])
        for h in ('in', 'out'):
            if h in q: q[h] = r4(d(q[h]))
        if 'c' in q: q['c'] = g(q['c'])
    for q in (t.get('ref_line') or {}).get('lines', []): q[:] = [[round(float(v), 2) for v in np.array(d([p[0], 0, p[1]]))[[0, 2]] + o[[0, 2]]] for p in q]
    assert not ({'preview', 'views'} & set(t)); return t, a, o + mid
if __name__ == '__main__':
    src = warp.load(); assert set(src) == set(P) and len(src) == 139; n = 0; bad = []; low = []
    known = {'version', 'id', 'name', 'zone', 'laps', 'author', 'series', 'source', 'drone', 'items', 'route', 'spawn', 'class', 'style', 'level', 'variant', 'line_shape', 'ref_line', 'run_up', 'line_curve', 'cones', 'cone_spacing', '_file'}
    for i, t in src.items():
        assert not set(t) - known, set(t) - known; m, a, o = move(t, P[i]); z = ZF[m['zone']]; c = CO[Z[P[i]['zone']][0]]
        A = np.array([q['pos'] for q in t['items']]); B = np.array([q['pos'] for q in m['items']]); e = np.abs(np.linalg.norm(A[:, None] - A[None], axis=-1) - np.linalg.norm(B[:, None] - B[None], axis=-1)).max(); assert e < 5e-4, (i, e)
        # inside the court, and the line as it was flown clear of the scoreboard
        mid = np.array([(z['bounds']['min'][0] + z['bounds']['max'][0]) / 2, 0, (z['bounds']['min'][2] + z['bounds']['max'][2]) / 2]); q = lay(B + mid, c); u = np.array(z['half']) + .6; out = (np.abs(q[:, [0, 2]]) - u).max()
        if out > 0: bad.append((i, m['zone'], round(float(out), 2)))
        L = np.vstack(warp.line(t)); k, s = math.cos(math.radians(a)), math.sin(math.radians(a)); W = np.stack([L[:, 0] * k + L[:, 2] * s + o[0], L[:, 1] + z['ground_y'], -L[:, 0] * s + L[:, 2] * k + o[2]], -1); b = z.get('board')
        if b:
            y = math.radians(b['yaw']); v = W - np.array(b['pos']); x = np.abs(v[:, 0] * math.cos(y) - v[:, 2] * math.sin(y)) - b['width'] / 2; dz = np.abs(v[:, 0] * math.sin(y) + v[:, 2] * math.cos(y)); near = np.sqrt(np.maximum(x, 0) ** 2 + dz ** 2 + np.maximum(np.abs(v[:, 1]) - b['width'] * .29, 0) ** 2).min()
            if near < 1.2: low.append((i, m['zone'], round(float(near), 2)))
        if '--write' in sys.argv and not t['_file'].startswith('style_'):       # the generated ones are not shipped any more
            f = OUT + t['_file']; s = json.dumps(m, indent='\t', ensure_ascii=False); open(f, 'w', encoding='utf8', newline='\n').write(s + '\n'); n += 1
    print('written', n, '| pieces outside the court lines:', bad, '| old line near the scoreboard:', low)
