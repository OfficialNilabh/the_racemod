"""Round shading for the RaceGOW pipes and joints. They were exported with one normal per face, so every pipe showed its eight flat sides
(owner 2026-12-26: "the racegow pipes are not shaded correctly the polygons are visible"). Neighbouring faces that turn away from each
other by less than LIMIT degrees share their normal now; the ends, the rims and the creases where two pipes meet stay sharp. Points,
faces, UVs and textures are untouched (their normal maps hold no trace of the flat sides, so they fit the round shading).

  map_kowloon/.venv/Scripts/python.exe tools/smooth_pipes.py       (safe to run again; needs an editor import after it: work/pack.sh)
"""
import json, os
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
R = ROOT + '/godot/racemod/gates/'
PARTS = ['RGC', 'RGCT', 'RGG', 'RGV', 'KRP'] + ['KRJ%d' % i for i in range(9)]
LIMIT = 50.0
KIND = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}
unit = lambda v: v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def smooth(gid):
    path = R + gid + '.gltf'; g = json.load(open(path, encoding='utf8')); b = open(R + g['buffers'][0]['uri'], 'rb').read(); A, V = g['accessors'], g['bufferViews']
    assert len(g['meshes']) == 1 and len(g['meshes'][0]['primitives']) == 1; prim = g['meshes'][0]['primitives'][0]; at = prim['attributes']
    read = lambda i: np.frombuffer(b, {5126: '<f4', 5123: '<u2', 5125: '<u4'}[A[i]['componentType']], A[i]['count'] * KIND[A[i]['type']], V[A[i]['bufferView']]['byteOffset']).reshape(A[i]['count'], -1)
    data = {k: read(i).copy() for k, i in at.items()}; tri = read(prim['indices']).reshape(-1, 3).astype(np.int64); p = data['POSITION'].astype(float)
    face = np.cross(p[tri[:, 1]] - p[tri[:, 0]], p[tri[:, 2]] - p[tri[:, 0]]); solid = np.linalg.norm(face, axis=1) > 1e-12; face = unit(face); mid = p[tri].mean(1)
    spot = np.unique(p.round(5), axis=0, return_inverse=True)[1].ravel(); edges = {}
    for f, t in enumerate(tri):
        for i in range(3):
            u, v = t[i], t[(i + 1) % 3]; edges.setdefault((min(spot[u], spot[v]), max(spot[u], spot[v])), []).append((f, {spot[u]: i, spot[v]: (i + 1) % 3}))
    root = np.arange(len(tri) * 3)                      # corners that share a normal
    def top(i):
        while root[i] != i: root[i] = root[root[i]]; i = root[i]
        return i
    soft = 0
    for key, two in edges.items():
        if len(two) != 2 or key[0] == key[1]: continue
        (f, a), (h, c) = two
        if not (solid[f] and solid[h]): continue
        turn = np.degrees(np.arccos(np.clip(face[f] @ face[h], -1, 1))); inward = (mid[h] - mid[f]) @ face[f] > 1e-6
        if turn > LIMIT or (inward and turn > 4): continue
        soft += turn > 4
        for s in key: root[top(f * 3 + a[s])] = top(h * 3 + c[s])
    group = np.array([top(i) for i in range(len(root))]); total = np.zeros((len(root), 3))
    for f, t in enumerate(tri):
        if not solid[f]: continue
        for i in range(3):
            x, y = unit(p[t[(i + 1) % 3]] - p[t[i]]), unit(p[t[(i + 2) % 3]] - p[t[i]]); total[group[f * 3 + i]] += face[f] * np.arccos(np.clip(x @ y, -1, 1))
    normal = unit(total); new = {}; src = []; flat = tri.ravel(); out = np.empty(len(flat), np.int64)
    for i, v in enumerate(flat): k = (v, group[i]); out[i] = new.setdefault(k, len(new)); src += [(v, group[i])] if out[i] == len(src) else []
    src = np.array(src); data = {k: x[src[:, 0]] for k, x in data.items()}; n = normal[src[:, 1]]; bad = np.linalg.norm(n, axis=1) < .5; n[bad] = data['NORMAL'][bad]
    t = data['TANGENT'][:, :3].astype(float); t = unit(t - n * (t * n).sum(1, keepdims=True)); data['NORMAL'] = n.astype('<f4'); data['TANGENT'][:, :3] = t; tri = out.reshape(-1, 3); assert len(n) < 65536
    raw_out = b''; views = []
    for name, i in [*at.items(), ('', prim['indices'])]:
        raw = (data[name].astype('<f4') if name else tri.astype('<u2')).tobytes(); raw_out += b'\0' * (-len(raw_out) % 4); a = A[i]; v = dict(V[a['bufferView']]); v.update(byteLength=len(raw), byteOffset=len(raw_out)); views.append((a['bufferView'], v)); raw_out += raw
        a['count'] = len(data[name]) if name else tri.size; a['componentType'] = 5126 if name else 5123
        if name == 'POSITION': a['min'] = [float(x) for x in data[name].min(0)]; a['max'] = [float(x) for x in data[name].max(0)]
    for i, v in views: V[i] = v
    g['buffers'][0]['byteLength'] = len(raw_out); open(R + g['buffers'][0]['uri'], 'wb').write(raw_out); json.dump(g, open(path, 'w', encoding='utf8', newline='\n'), indent=1)
    return soft, len(tri), len(n)


if __name__ == '__main__':
    for gid in PARTS: print(gid, '%d edges round, %d triangles, %d points' % smooth(gid))
