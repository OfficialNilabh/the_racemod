"""The race mod's map out of the park "Hillside Sports Field" (custom map taipei_hillside_field, which stays as it is).
  .venv/Scripts/python.exe make_map.py       ->  out/the_racemod/{the_racemod.glb, occluder.bin, manifest.json}
Two changes, everything else is the same bytes:
  1. the park is turned by TURN degrees, so the football field, the basketball courts, the padel courts and the skate plaza stand square to the
     mod's grid and the field's long side runs along x, as the field of the old race map did;
  2. the nets that stand in the way of tracks are gone (owner 2026-12-25: "if the court nets interfere with the tracks then you can remove the
     nets"): football goals, volleyball, padel and badminton nets with their posts and chairs, and the hoops in the middle of the basketball courts.
"""
import json, struct, re, math, os, sys, shutil
import numpy as np
from scipy.spatial import cKDTree
from glb import Glb, SRC
import objects; objects.TURNED = False
from objects import all_
HERE = os.path.dirname(os.path.abspath(__file__)).replace('\\', '/'); OUT = HERE + '/out/the_racemod/'
TURN = 83.0
NETS = r'^(Youth goal|Corner flag|Volleyball net|Referee stand|Beach volleyball net|Padel net|Badminton net|Umpire chair)'
def turn(P, a=TURN):
    c, s = math.cos(math.radians(a)), math.sin(math.radians(a)); P = np.asarray(P); return np.stack([P[..., 0] * c + P[..., 2] * s, P[..., 1], -P[..., 0] * s + P[..., 2] * c], -1)
def gone():
    """(name, triangles) of what goes, in the coordinates of the original map"""
    for i, m, T in all_():
        n = i['name']
        if re.match(NETS, n) and 'sleeve' not in n: yield n, T
        elif n.startswith('Basketball hoop'):
            c = (T.reshape(-1, 3).min(0) + T.reshape(-1, 3).max(0)) / 2
            if HOOPS_OUT(c): yield n, T
# the four hoops that stand back to back in the middle (the four at the ends stay)
def HOOPS_OUT(c): return 48 < c[0] < 85 and 6 < c[2] < 21 and c[1] > 21
if __name__ == '__main__':
    import collections
    L = list(gone()); C = collections.Counter(); [C.update({re.sub(r' · .*', '', n): len(T)}) for n, T in L]; print('to remove:', dict(C))
    A = np.concatenate([T for _, T in L]); names = np.concatenate([[n] * len(T) for n, T in L]); tree = cKDTree(A.mean(1)); lo, hi = A.min((0, 1)) - .1, A.max((0, 1)) + .1
    g = Glb(SRC); J = g.g; buf = np.fromfile(SRC, np.uint8)[g.base:]; found = np.zeros(len(A), bool); R = collections.Counter(); dead = []
    def put(i, V):
        a = J['accessors'][i]; v = J['bufferViews'][a['bufferView']]; o = v.get('byteOffset', 0) + a.get('byteOffset', 0); assert 'byteStride' not in v or v['byteStride'] == V.dtype.itemsize * V.shape[1]
        b = np.frombuffer(V.tobytes(), np.uint8); buf[o:o + len(b)] = b
    seen = set()
    for ni, nd in enumerate(J['nodes']):
        t = np.array(nd['translation']); p = J['meshes'][nd['mesh']]['primitives'][0]; again = nd['mesh'] in seen; seen.add(nd['mesh']); assert not again or nd['name'].endswith('-collider')
        P = g.acc(p['attributes']['POSITION']); I = g.acc(p['indices'])[:, 0]; W = (P.astype(float) + t)[I.astype(int)].reshape(-1, 3, 3)
        near = ((W.max(1) > lo) & (W.min(1) < hi)).all(1)
        if near.any() and not nd['name'].endswith('-collider'):
            k = np.flatnonzero(near); cen = W[k].mean(1); d, j = tree.query(cen, k=6, distance_upper_bound=.004); hit = np.zeros(len(k), bool)
            for q in range(6):
                ok = np.isfinite(d[:, q]); a = np.where(ok, j[:, q], 0)
                same = ok & (np.linalg.norm(np.sort(W[k], 1) - np.sort(A[a], 1), axis=-1).max(1) < .01); hit |= same; found[a[same]] = True
            if hit.any():
                keep = np.ones(len(W), bool); keep[k[hit]] = False; I2 = I.reshape(-1, 3)[keep].ravel(); R[nd['name']] = int(hit.sum())
                if len(I2): put(p['indices'], I2[:, None].astype(I.dtype)); J['accessors'][p['indices']]['count'] = len(I2)
                else: dead.append(ni)
        nd['translation'] = turn(t).round(6).tolist()
        if again: continue
        P2 = turn(P.astype(np.float64)).astype('<f4'); put(p['attributes']['POSITION'], P2); a = J['accessors'][p['attributes']['POSITION']]; a['min'] = P2.min(0).astype(float).tolist(); a['max'] = P2.max(0).astype(float).tolist()
        put(p['attributes']['NORMAL'], turn(g.acc(p['attributes']['NORMAL']).astype(np.float64)).astype('<f4'))
    print('removed', sum(R.values()), 'of', len(A), 'triangles;', dict(R)); print('not found:', dict(collections.Counter(names[~found])))
    print('empty nodes left out:', [J['nodes'][i]['name'] for i in dead]); assert not any('children' in n for n in J['nodes']) and len(J['scenes'][0]['nodes']) == len(J['nodes'])
    J['nodes'] = [n for i, n in enumerate(J['nodes']) if i not in dead]; J['scenes'][0]['nodes'] = list(range(len(J['nodes'])))
    js = json.dumps(J, separators=(',', ':'), ensure_ascii=False).encode(); js += b' ' * (-len(js) % 4); os.makedirs(OUT, exist_ok=True)
    with open(OUT + 'the_racemod.glb', 'wb') as f:
        f.write(struct.pack('<4sII', b'glTF', 2, 12 + 8 + len(js) + 8 + len(buf))); f.write(struct.pack('<I4s', len(js), b'JSON')); f.write(js); f.write(struct.pack('<I4s', len(buf), b'BIN\0')); f.write(buf.tobytes())
    D = os.path.dirname(SRC) + '/'; o = open(D + 'occluder.bin', 'rb').read(); m, v, nv, nt = struct.unpack_from('<4sIII', o); assert m == b'ZOCC' and len(o) == 16 + nv * 12 + nt * 4
    V = turn(np.frombuffer(o, '<f4', nv * 3, 16).reshape(-1, 3).astype(float)).astype('<f4'); open(OUT + 'occluder.bin', 'wb').write(o[:16] + V.tobytes() + o[16 + nv * 12:])
    M = json.load(open(D + 'manifest.json')); s = M['spawn_point']; s[:3] = turn(np.array(s[:3])).round(3).tolist(); s[4] = round((s[4] + math.radians(TURN) + math.pi) % (2 * math.pi) - math.pi, 5); json.dump(M, open(OUT + 'manifest.json', 'w'), indent=1); print(M)
