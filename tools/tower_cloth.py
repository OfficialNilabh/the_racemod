"""The gate that is raised on its poles gets a banner along its bottom edge too, so its opening has cloth on all four sides (owner
2026-12-26: "make the variable height gate have cloth at the bottom like a full square gate"). It is the gate's own top banner with its
tube and fittings, one stacking step (2.471 m) lower: exactly what a gate standing on another one has under it. Same texture sheet.

  map_kowloon/.venv/Scripts/python.exe tools/tower_cloth.py       (Z?T, Z?T2, Z?TM, Z?TM2; a model that has it is left alone)

Run it again after these models were exported anew, then: editor import, tools/relink_scenes.py, tools/render_icons.py, tools/go.sh.
"""
import json, os
import numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
R = ROOT + '/godot/racemod/gates/'
PITCH = 2.471
KIND = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}


def add(gid):
    path = R + gid + '.gltf'; g = json.load(open(path, encoding='utf8')); b = open(R + g['buffers'][0]['uri'], 'rb').read(); A, V = g['accessors'], g['bufferViews']
    prim = g['meshes'][0]['primitives'][0]; at = prim['attributes']; assert len(g['meshes']) == 1 and len(g['meshes'][0]['primitives']) == 1
    read = lambda i: np.frombuffer(b, {5126: '<f4', 5123: '<u2', 5125: '<u4'}[A[i]['componentType']], A[i]['count'] * KIND[A[i]['type']], V[A[i]['bufferView']]['byteOffset']).reshape(A[i]['count'], -1)
    data = {k: read(i) for k, i in at.items()}; tri = read(prim['indices']).reshape(-1, 3).astype(np.int64); p = data['POSITION']
    if ((np.abs(p[:, 0]) < 1.0) & (p[:, 1] < -.1)).any(): return 0                     # it has one
    q = np.unique(p.round(4), axis=0, return_inverse=True)[1].ravel(); e = np.concatenate([q[tri[:, :2]], q[tri[:, 1:]]])
    lab = connected_components(coo_matrix((np.ones(len(e)), (e[:, 0], e[:, 1])), shape=(q.max() + 1,) * 2))[1][q[tri[:, 0]]]
    take = np.zeros(len(tri), bool); n = 0
    for i in range(lab.max() + 1):
        m = lab == i
        if not m.any(): continue
        lo, hi = p[tri[m].ravel()].min(0), p[tri[m].ravel()].max(0)
        if (lo[1] > 1.8 and hi[0] - lo[0] > 2.5) or lo[1] > 2.3: take |= m; n += 1      # the banner; its tube's ends and corner fittings
    assert n == 5, (gid, n)
    use = np.unique(tri[take]); to = np.full(len(p), -1); to[use] = np.arange(len(use)) + len(p); extra = to[tri[take]]
    for k in data: data[k] = np.concatenate([data[k], data[k][use]])
    data['POSITION'] = data['POSITION'].copy(); data['POSITION'][len(p):, 1] -= PITCH; tri = np.concatenate([tri, extra]); assert len(data['POSITION']) < 65536
    out = b''; views = []
    for name, i in [*at.items(), ('', prim['indices'])]:
        raw = (data[name].astype('<f4') if name else tri.astype('<u2')).tobytes(); out += b'\0' * (-len(out) % 4); a = A[i]; v = dict(V[a['bufferView']]); v.update(byteLength=len(raw), byteOffset=len(out)); views.append((a['bufferView'], v)); out += raw
        a['count'] = len(data[name]) if name else tri.size
        if name == 'POSITION': a['min'] = [float(x) for x in data[name].min(0)]; a['max'] = [float(x) for x in data[name].max(0)]
    for i, v in views: V[i] = v
    g['buffers'][0]['byteLength'] = len(out); open(R + g['buffers'][0]['uri'], 'wb').write(out); json.dump(g, open(path, 'w', encoding='utf8', newline='\n'), indent=1)
    return int(take.sum())


if __name__ == '__main__':
    cat = R + 'catalog.json'; raw = open(cat, encoding='utf8', newline='').read(); done = 0; c = json.loads(raw); by = {x['id']: x for x in c['gates']}
    for k in 'PCWRNKYOL':
        for piece in ('T', 'T2', 'TM', 'TM2'):
            gid = 'Z%s%s' % (k, piece); n = add(gid)
            if n: by[gid]['tris'] += n; done += 1
    print(done, 'models got a bottom banner')
    if done:
        s = json.dumps(c, indent=1 if '\n "' in raw else '\t' if '\n\t"' in raw else None, ensure_ascii='\\u' in raw); json.loads(s); open(cat, 'w', encoding='utf8', newline='').write(s.replace('\n', '\r\n') if '\r\n' in raw else s)
