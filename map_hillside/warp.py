"""Tracks of the old map in file form, and how one is drawn closer together: pieces that belong together (stacked, side by side, a flag on its gate) keep their
places to each other and every gate keeps its size; only the ways between shrink. A bend of the line round a piece keeps its radius."""
import json, glob, os, math
import numpy as np
ROOT = 'D:/ClaudeProjects/zone-racemod/'; SRC = ROOT + 'backups/2026-12-25_before_hillside/'
CAT = json.load(open(ROOT + 'godot/racemod/gates/catalog.json', encoding='utf8')); GATES = {g['id']: g for g in CAT['gates']} if isinstance(CAT['gates'], list) else CAT['gates']
Z = json.load(open(SRC + 'dist_custom_maps_the_racemod/racemod_zones.json'))['zones']
def centre(z): b = Z[z]['bounds']; return np.array([(b['min'][0] + b['max'][0]) / 2, Z[z]['ground_y'], (b['min'][2] + b['max'][2]) / 2])
CLS = {'large': '5inch', 'medium': 'micro', 'small': 'whoop'}
def load():
    out = {}
    for f in sorted(glob.glob(SRC + 'builtin_tracks/*.json')):
        t = json.load(open(f, encoding='utf8'))
        if isinstance(t, dict): t['_file'] = os.path.basename(f); out[t['id']] = t
    return out
def line(t):
    """racing line and launch run on the old map, relative to the old zone"""
    n = ROOT.replace('zone-racemod', 'zone-mod-loader') + 'out/mods/racemod/tracks/'; f = n + t['id'] + '.json'
    if not os.path.exists(f): f = n + t['id'].replace('builtin_', '') + '.json'
    d = json.load(open(f, encoding='utf8')); c = centre(t['zone']); g = lambda k: (np.array(d['line'][k]) - c) if d['line'].get(k) else np.zeros((0, 3)); return g('lap'), g('start')
def corners(it):
    a = GATES[it['gate']]['aabb']; c, s = math.cos(math.radians(it['yaw'])), math.sin(math.radians(it['yaw'])); p = it.get('pitch', 0)
    B = np.array([(x, z) for x in (a[0], a[3]) for z in (a[2], a[5])]) if not p else np.array([(x, z) for x in (a[0], a[3]) for z in (-max(map(abs, (a[1], a[2], a[4], a[5]))), max(map(abs, (a[1], a[2], a[4], a[5]))))])
    return np.stack([B[:, 0] * c + B[:, 1] * s + it['pos'][0], -B[:, 0] * s + B[:, 1] * c + it['pos'][2]], -1)
def fill(C, n=5):
    u = np.linspace(0, 1, n)[:, None, None]; v = np.linspace(0, 1, 3)[None, :, None]; return ((C[0] + u * (C[2] - C[0])) + v * (C[1] - C[0])).reshape(-1, 2)
def groups(t):
    I = t['items']; n = len(I); g = list(range(n)); P = [fill(corners(i), 9) for i in I]
    def join(a, b): a, b = g[a], g[b]; g[:] = [a if q == b else q for q in g]
    for i, it in enumerate(I):
        for k in ('on', 'beside'):
            if it.get(k, -1) >= 0: join(i, it[k])
    for i in range(n):
        for j in range(i):
            if g[i] == g[j]: continue
            d = np.linalg.norm(P[i][:, None] - P[j][None], axis=-1).min(); flag = 'flag' in (GATES[I[i]['gate']]['kind'], GATES[I[j]['gate']]['kind'])
            if d < (1.35 if flag else .45): join(i, j)
    return np.array(g), P
SMALL = {}      # the 7 x 6 ft pieces of a set and its 5 x 5 ft pieces
for k in GATES:
    if len(k) == 3 and k[0] == 'Z' and k[2] == 'G' and k[:2] + 'Q' in GATES: SMALL.update({k: k[:2] + 'Q', k[:2] + 'S': k[:2] + 'QS', k[:2] + 'M': k[:2] + 'QM'})
SMALL.update({'C02': 'ZPQ', 'C02S': 'ZPQM'})
def smaller(t):
    """the same track with the 5 x 5 ft gates of its set; what stands on or beside a gate moves in with it"""
    t = json.loads(json.dumps(t)); I = t['items']; old = [i['gate'] for i in I]
    for i in I: i['gate'] = SMALL.get(i['gate'], i['gate'])
    for n, i in enumerate(I):
        if i.get('on', -1) >= 0:
            b = i['on']; h = 0
            while b >= 0: h += GATES[I[b]['gate']]['stack']['top']; b = I[b].get('on', -1)
            i['pos'][1] = round(h, 4)
        b = i.get('beside', -1)
        if b >= 0 and old[n] in SMALL and old[b] in SMALL: i['pos'][0] = round(I[b]['pos'][0] + (i['pos'][0] - I[b]['pos'][0]) * 2.1354 / 3.0498, 4); i['pos'][2] = round(I[b]['pos'][2] + (i['pos'][2] - I[b]['pos'][2]) * 2.1354 / 3.0498, 4)
    return t
def warp(t, s, R=(1.5, 5.0)):
    """s: one factor, or one for x and one for z. Returns f(points n x 3) -> points, and the new item places"""
    s = np.array([s, s] if np.isscalar(s) else s, float); s3 = np.array([s[0], 1, s[1]])
    I = t['items']; X = np.array([i['pos'] for i in I], float); g, P = groups(t); C = np.array([X[g == q].mean(0) for q in g]); N = C * s3 + (X - C) * 1.0; N[:, 1] = X[:, 1]
    G = {q: np.concatenate([P[i] for i in np.flatnonzero(g == q)]) for q in set(g)}; K = {q: X[g == q].mean(0)[[0, 2]] for q in G}
    def f(p):
        p = np.asarray(p, float).reshape(-1, 3); o = p * s3; b = np.full(len(p), 1e9); a = np.zeros((len(p), 2))
        for q in G:
            d = np.linalg.norm(p[:, None, [0, 2]] - G[q][None], axis=-1).min(1); n = d < b; b[n] = d[n]; a[n] = K[q]
        w = np.clip((b - R[0]) / (R[1] - R[0]), 0, 1); w = w * w * (3 - 2 * w); near = a * s + (p[:, [0, 2]] - a); o[:, [0, 2]] = near * (1 - w)[:, None] + o[:, [0, 2]] * w[:, None]; return o
    return f, N, g
