"""Cuts the race map's objects into small neighbourhoods (owner 2026-12-25: "should work on low grade hardware").
  .venv/Scripts/python.exe cells.py [IN.glb OUT.glb]      default: out/the_racemod/the_racemod.glb, in place (the old one stays as the_racemod_uncut.glb)
The map came in pieces of 100 m and more: one house in view drew the whole block, every shadow pass too, and the distance models (map_load.gd)
could not help, because the camera stood inside most pieces. The triangles, their materials and their places stay the same; a thing that hangs
together (a lamp, a bench, a wall) stays in one piece, only things longer than a cell are cut."""
import json, os, re, struct, sys
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from glb import Glb
HERE = os.path.dirname(os.path.abspath(__file__)).replace('\\', '/')
E = lambda k, v: float(os.environ.get(k, v))
# Longest side of a neighbourhood (metres) and how few triangles are not worth a cut (every piece is a draw call for the processor):
# the materials that hold most of the triangles (over HEAVY), all others, the streets round the park, the skyline.
HEAVY = 60000; CUT = dict(heavy=(E('CELL', 40), E('FEW', 900)), light=(E('CELL2', 60), E('FEW2', 1500)), city=(120., 3000), far=(400., 3000)); MANY = 12000


def parts(C, size, lim, few):
    """k-d split of the units (centre C, triangles size): lists of unit numbers"""
    out, todo = [], [np.arange(len(C))]
    while todo:
        k = todo.pop(); e = np.ptp(C[k][:, [0, 2]], axis=0); n = size[k].sum()
        if len(k) < 2 or not e.max() > .5 or ((e.max() <= lim or n <= few) and n <= MANY): out.append(k); continue
        a = (0, 2)[int(e.argmax())]; o = k[np.argsort(C[k, a], kind='stable')]; s = np.cumsum(size[o])
        if e.max() > 2 * lim: cut = np.searchsorted(C[o, a], (C[o[0], a] + C[o[-1], a]) / 2)     # long: at the middle of the length
        else: cut = np.searchsorted(s, n / 2)                                                      # else: half the triangles each
        cut = min(max(int(cut), 1), len(o) - 1); todo += [o[:cut], o[cut:]]
    return out


def main(src, dst):
    g = Glb(src); J = g.g; A = J['accessors']; fam = {}
    for nd in J['nodes']:
        n = nd['name']
        if n.endswith('-collider'): continue
        m = re.match(r'^(.*?)_(n|far|thin)(\d+)$', n) or re.match(r'^(.*?)()()$', n); p = J['meshes'][nd['mesh']]['primitives'][0]
        fam.setdefault((m[1], m[2], p['material']), []).append(nd)
    has = {nd['name'][:-9]: nd['mesh'] for nd in J['nodes'] if nd['name'].endswith('-collider')}
    out = open(dst, 'wb'); views, acc, meshes, nodes, blobs, pos = [], [], [], [], [], 0

    def view(b, target=None):
        nonlocal pos
        b = b if isinstance(b, (bytes, memoryview)) else b.tobytes(); v = dict(buffer=0, byteOffset=pos, byteLength=len(b))
        if target: v['target'] = target
        views.append(v); pad = -len(b) % 16; blobs.append(b); blobs.append(b'\0' * pad); pos += len(b) + pad; return len(views) - 1

    def mesh(name, P, N, U, I, mat):
        a = {}
        for k, V, t in (('POSITION', P, 'VEC3'), ('NORMAL', N, 'VEC3'), ('TEXCOORD_0', U, 'VEC2')):
            acc.append(dict(bufferView=view(V.astype('<f4'), 34962), componentType=5126, count=len(V), type=t)); a[k] = len(acc) - 1
            if k == 'POSITION': acc[-1].update(min=V.astype('<f4').min(0).astype(float).tolist(), max=V.astype('<f4').max(0).astype(float).tolist())
        acc.append(dict(bufferView=view(I.astype('<u2'), 34963), componentType=5123, count=len(I), type='SCALAR'))
        meshes.append(dict(name=name, primitives=[dict(attributes=a, indices=len(acc) - 1, material=mat)])); return len(meshes) - 1

    # the empty mesh that stands in for the collision of leaves and other soft things
    none = {}
    for mi in set(has.values()):
        p = J['meshes'][mi]['primitives'][0]; q = p['attributes']
        none[mi] = mesh(J['meshes'][mi]['name'], g.acc(q['POSITION']), g.acc(q['NORMAL']), g.acc(q['TEXCOORD_0']), g.acc(p['indices'])[:, 0], p['material'])
    before = after = 0
    for (base, kind, mat), nds in fam.items():
        soft = {nd['name'] in has for nd in nds}; assert len(soft) == 1, (base, kind, soft); soft = soft.pop(); W, N, U, I, o = [], [], [], [], 0
        for nd in nds:
            p = J['meshes'][nd['mesh']]['primitives'][0]; q = p['attributes']; v = g.acc(q['POSITION']).astype(float) + np.array(nd['translation']); assert not {'rotation', 'scale', 'matrix'} & set(nd)
            W.append(v); N.append(g.acc(q['NORMAL'])); U.append(g.acc(q['TEXCOORD_0'])); I.append(g.acc(p['indices'])[:, 0].astype(np.int64) + o); o += len(v)
        W, N, U = map(np.concatenate, (W, N, U)); I = np.concatenate(I).reshape(-1, 3); before += len(I); lim, few = CUT['far' if kind == 'far' else 'city' if '_city_' in base else 'heavy' if len(I) > HEAVY else 'light']
        _, weld = np.unique(np.round(W * 2000).astype(np.int64), axis=0, return_inverse=True); weld = weld.ravel(); T = weld[I]
        _, lab = connected_components(coo_matrix((np.ones(2 * len(T), np.int8), (np.r_[T[:, 0], T[:, 1]], np.r_[T[:, 1], T[:, 2]])), (weld.max() + 1,) * 2), directed=False)
        c = lab[T[:, 0]]; tc = W[I].mean(1); lo = np.full((lab.max() + 1, 3), 1e9); hi = -lo; np.minimum.at(lo, c, W[I].min(1)); np.maximum.at(hi, c, W[I].max(1))
        whole = (hi - lo)[:, [0, 2]].max(1) <= lim * .6; cnt = np.bincount(c, minlength=len(lo)); whole &= cnt <= MANY
        # units: a thing that hangs together, or each triangle of a long one
        unit = np.where(whole[c], c, len(lo) + np.arange(len(I))); u, unit = np.unique(unit, return_inverse=True); size = np.bincount(unit)
        C = np.stack([np.bincount(unit, tc[:, k]) / size for k in range(3)], 1); w = whole[c]; mid = (lo + hi) / 2; C[unit[w]] = mid[c[w]]
        P = parts(C, size, lim, few); of = np.empty(len(size), int)
        for k, x in enumerate(P): of[x] = k
        of = of[unit]
        for k in range(len(P)):
            t = I[of == k]
            if not len(t): continue
            v, inv = np.unique(t, return_inverse=True)
            # corners in the order they are first used, so the card's vertex cache works
            first = np.full(len(v), 1 << 60); np.minimum.at(first, inv.ravel(), np.arange(t.size)); order = np.argsort(first); rank = np.empty(len(v), int); rank[order] = np.arange(len(v)); v = v[order]; idx = rank[inv.ravel()]
            assert len(v) < 65536; at = ((W[v].min(0) + W[v].max(0)) / 2).round(3)
            name = f'{base}_{kind}{k + 1}' if kind else (base if len(P) == 1 else f'{base}_n{k + 1}')
            nodes.append(dict(name=name, mesh=mesh(name, W[v] - at, N[v], U[v], idx, mat), translation=at.tolist())); after += len(t)
            if soft: nodes.append(dict(name=name + '-collider', mesh=none[next(iter(has.values()))], translation=at.tolist()))
    assert before == after and len({n['name'] for n in nodes}) == len(nodes), (before, after)
    J['images'] = [dict(im, bufferView=view(memoryview(g.b)[g.base + J['bufferViews'][im['bufferView']].get('byteOffset', 0):][:J['bufferViews'][im['bufferView']]['byteLength']])) for im in J['images']]
    J.update(nodes=nodes, meshes=meshes, accessors=acc, bufferViews=views, buffers=[dict(byteLength=pos)]); J['scenes'][0]['nodes'] = list(range(len(nodes)))
    js = json.dumps(J, separators=(',', ':'), ensure_ascii=False).encode(); js += b' ' * (-len(js) % 4)
    out.write(struct.pack('<4sII', b'glTF', 2, 12 + 8 + len(js) + 8 + pos)); out.write(struct.pack('<I4s', len(js), b'JSON')); out.write(js); out.write(struct.pack('<I4s', pos, b'BIN\0'))
    for b in blobs: out.write(b)
    out.flush(); os.fsync(out.fileno()); out.close(); drawn = [n for n in nodes if not n['name'].endswith('-collider')]
    print('%d triangles; pieces %d -> %d; %.0f MB' % (after, sum(len(x) for x in fam.values()), len(drawn), os.path.getsize(dst) / 1e6))


if __name__ == '__main__':
    a = sys.argv[1:]
    if a: main(*a)
    else:
        P = HERE + '/out/the_racemod/the_racemod.glb'; Q = HERE + '/out/the_racemod_uncut.glb'; os.replace(P, Q); main(Q, P)
