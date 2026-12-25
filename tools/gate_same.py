"""Do the models look the same with their new sheets? Takes points on every face and compares the colour there: backup (.bin UVs + sheet) against now.
  <venv python> tools/gate_same.py <backup folder>"""
import glob, json, os, sys
import numpy as np
from PIL import Image
NEW, OLD = 'godot/racemod/gates/', sys.argv[1].rstrip('/') + '/'
C = {}


def tex(p):
    if p not in C:
        if len(C) > 40: C.clear()
        C[p] = np.asarray(Image.open(p).convert('RGB'), np.float32)
    return C[p]


def look(d, n, kind):
    g = json.load(open(d + n + '.gltf', encoding='utf8')); raw = open(d + g['buffers'][0]['uri'], 'rb').read(); out = []
    def acc(i, t, k):
        a = g['accessors'][i]; v = g['bufferViews'][a['bufferView']]; o = v.get('byteOffset', 0) + a.get('byteOffset', 0)
        return np.frombuffer(raw, t, a['count'] * k, o).reshape(-1, k)
    im = [i['uri'] for i in g['images'] if kind in i['uri']]
    if not im: return None
    T = tex(d + im[0]); H, W = T.shape[:2]; rng = np.random.default_rng(1)
    for m in g['meshes']:
        for p in m['primitives']:
            uv = acc(p['attributes']['TEXCOORD_0'], '<f4', 2); ix = g['accessors'][p['indices']]; I = acc(p['indices'], {5123: '<u2', 5125: '<u4'}[ix['componentType']], 1).reshape(-1, 3)
            for _ in range(3):
                b = rng.dirichlet((2, 2, 2), len(I)).astype(np.float32); q = (uv[I] * b[..., None]).sum(1); x, y = (q[:, 0] % 1) * W - .5, (q[:, 1] % 1) * H - .5
                x0, y0 = np.floor(x).astype(int), np.floor(y).astype(int); fx, fy = (x - x0)[:, None], (y - y0)[:, None]; X, Y = np.clip([x0, x0 + 1], 0, W - 1), np.clip([y0, y0 + 1], 0, H - 1)
                out.append((T[Y[0], X[0]] * (1 - fx) + T[Y[0], X[1]] * fx) * (1 - fy) + (T[Y[1], X[0]] * (1 - fx) + T[Y[1], X[1]] * fx) * fy)
    return np.concatenate(out)


R = []
for f in sorted(glob.glob(OLD + '*.gltf')):
    n = os.path.basename(f)[:-5]; r = [n]
    for kind in ('BaseColor', 'ORM', 'Normal'):
        try: a, b = look(OLD, n, kind), look(NEW, n, kind)
        except FileNotFoundError as e: r.append(-1.); continue
        r.append(None if a is None else -2. if len(a) != len(b) else float(np.abs(a - b).mean()))
    R.append(r)
for k in (1, 2, 3):
    v = [r[k] for r in R if r[k] is not None and r[k] >= 0]; print(('colour', 'orm', 'normal')[k - 1], len(v), 'mean', round(np.mean(v), 2), 'worst', sorted(((round(r[k], 2), r[0]) for r in R if r[k] is not None), reverse=True)[:6], 'missing', sum(1 for r in R if r[k] is not None and r[k] < 0))
