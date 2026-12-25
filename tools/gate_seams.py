"""Texture seams on the gates that show as a line: every edge where two pieces of the texture sheet meet on a flat surface is looked up
from both sides, in the full picture and in the smaller steps the game uses from farther away (mipmaps). Where the two sides differ
there, a line shows in the game (neighbours on the sheet bleed in).

  map_kowloon/.venv/Scripts/python.exe tools/gate_seams.py [id ...]      -> work/gate_seams.json, worst first
"""
import json, os, sys
import numpy as np
from PIL import Image
from multiprocessing import Pool

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
R = ROOT + '/godot/racemod/gates/'
MIPS = 5
WIDE = .04


def load(n):
    g = json.load(open(R + n + '.gltf', encoding='utf8')); b = open(R + g['buffers'][0]['uri'], 'rb').read(); A = g['accessors']; V = g['bufferViews']
    def acc(i):
        a = A[i]; v = V[a['bufferView']]; k = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}[a['type']]; t = {5126: '<f4', 5123: '<u2', 5125: '<u4', 5121: 'u1'}[a['componentType']]
        return np.frombuffer(b, t, a['count'] * k, v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, k)
    out = []
    for m in g['meshes']:
        for p in m['primitives']:
            q = p['attributes']; mat = g['materials'][p['material']]; tex = mat.get('pbrMetallicRoughness', {}).get('baseColorTexture')
            if tex is None: continue
            out.append(dict(P=acc(q['POSITION']).astype(float), N=acc(q['NORMAL']).astype(float), U=acc(q['TEXCOORD_0']).astype(float), I=acc(p['indices']).reshape(-1, 3).astype(int), img=g['images'][g['textures'][tex['index']]['source']]['uri']))
    return g, out


def mips(path):
    a = np.asarray(Image.open(R + path).convert('RGB')).astype(np.float32); out = [a]
    for _ in range(MIPS - 1):
        a = (a[0::2, 0::2] + a[1::2, 0::2] + a[0::2, 1::2] + a[1::2, 1::2]) / 4; out.append(a)
    return out


def at(m, uv):
    # The sheet repeats at its edges, as in the game.
    h, w = m.shape[:2]; x = uv[:, 0] * w - .5; y = uv[:, 1] * h - .5; i = np.floor(x).astype(int); j = np.floor(y).astype(int); fx = (x - i)[:, None]; fy = (y - j)[:, None]; i0, i1, j0, j1 = i % w, (i + 1) % w, j % h, (j + 1) % h
    return (m[j0, i0] * (1 - fx) + m[j0, i1] * fx) * (1 - fy) + (m[j1, i0] * (1 - fx) + m[j1, i1] * fx) * fy


def seams(P, N, U, I):
    """Edges of flat surfaces whose two triangles lie apart on the sheet: (positions a, b, uv on side 1, uv on side 2, inwards 1, 2)."""
    _, w = np.unique(np.round(P * 5000).astype(np.int64), axis=0, return_inverse=True); w = w.ravel(); T = P[I]; fn = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); ln = np.linalg.norm(fn, axis=1, keepdims=True); fn = fn / np.maximum(ln, 1e-12)
    E = {}
    for t in np.where(ln[:, 0] > 1e-9)[0]:
        for k in range(3):
            a, b, c = I[t][k], I[t][(k + 1) % 3], I[t][(k + 2) % 3]
            if w[a] == w[b]: continue
            s = (a, b, c, t) if w[a] < w[b] else (b, a, c, t); E.setdefault((w[s[0]], w[s[1]]), []).append(s)
    out = []
    for L in E.values():
        for i in range(len(L)):
            for j in range(i):
                (a, b, c, t), (d, e, f, u) = L[i], L[j]
                # Flat, and wide on both sides (banners, panels): on a pipe or a hem nobody sees it.
                e1 = P[b] - P[a]; e1 = e1 / np.linalg.norm(e1); wide = min(np.linalg.norm(np.cross(P[q] - P[a], e1)) for q in (c, f))
                if fn[t] @ fn[u] < .97 or wide < WIDE or (np.abs(U[a] - U[d]).max() < 2e-4 and np.abs(U[b] - U[e]).max() < 2e-4): continue
                out.append((P[a], P[b], U[a], U[b], U[d], U[e], U[c], U[f]))
    return out


def one(n):
    res = []
    try:
        for m in load(n)[1]:
            S = seams(m['P'], m['N'], m['U'], m['I'])
            if not S: continue
            M = mips(m['img'])
            for a, b, ua, ub, ud, ue, uc, uf in S:
                k = 9; t = ((np.arange(k) + .5) / k)[:, None]; s1 = ua + (ub - ua) * t; s2 = ud + (ue - ud) * t; d = [float(np.abs(at(x, s1) - at(x, s2)).max(1).mean()) for x in M]
                res.append((float(np.linalg.norm(b - a)), d, [round(float(x), 3) for x in (a + b) / 2], m['img']))
    except Exception as e: return n, None, repr(e)
    return n, res, None


if __name__ == '__main__':
    ids = sys.argv[1:] or [x['id'] for x in json.load(open(R + 'catalog.json', encoding='utf8'))['gates']]
    with Pool(4) as p: out = p.map(one, ids, chunksize=4)
    rows = []
    for n, r, e in out:
        if e: print(n, e); continue
        # metres of seam that show: the two sides 10 levels or more apart from nearby (steps 0-2) and from farther off (3-4)
        near = sum(l for l, d, *_ in r if max(d[:3]) > 10); far = sum(l for l, d, *_ in r if max(d) > 10); worst = max((max(d) for l, d, *_ in r if l > .05), default=0); rows.append((n, round(sum(l for l, *_ in r), 2), round(near, 2), round(far, 2), round(worst)))
    rows.sort(key=lambda x: -x[3]); json.dump(rows, open(ROOT + '/work/gate_seams.json', 'w'))
    print(len(rows), 'gates; with a seam showing near', sum(x[2] > .05 for x in rows), 'far', sum(x[3] > .05 for x in rows))
    for x in rows[:60]: print('%-10s seams %.2f m  near %.2f  far %.2f  worst %d' % x)
    if len(ids) < 4:
        for n, r, e in out:
            for l, d, p, i in sorted(r, key=lambda q: -max(q[1]) * q[0])[:25]: print('  ', n, round(l, 3), [round(x) for x in d], p)
