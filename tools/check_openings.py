"""Counts the clear openings in every gate model (front, side and from above) and compares them with the catalogue's.
A piece whose model has more flyable squares than the race order knows shows up here.
  python tools/check_openings.py [id ...]"""
import json, os, sys, collections
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); G = os.path.join(ROOT, 'godot', 'racemod', 'gates')
CT = {5121: 'u1', 5123: '<u2', 5125: '<u4', 5126: '<f4'}; W = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}
MIN = {'5inch': 1.0, 'micro': .7, 'whoop': .3, 'TinyWhoop': .3}

def tris(gid):
    p = os.path.join(G, gid + '.gltf'); J = json.load(open(p, encoding='utf8')); B = [open(os.path.join(G, b['uri']), 'rb').read() for b in J['buffers']]; out = []
    def acc(i):
        a = J['accessors'][i]; v = J['bufferViews'][a['bufferView']]; t = np.dtype(CT[a['componentType']]); w = W[a['type']]
        return np.array(np.ndarray((a['count'], w), t, B[v['buffer']], v.get('byteOffset', 0) + a.get('byteOffset', 0), (v.get('byteStride', t.itemsize * w), t.itemsize)))
    def walk(n, M):
        nd = J['nodes'][n]; T = np.eye(4)
        if 'matrix' in nd: T = np.array(nd['matrix']).reshape(4, 4).T
        else:
            x, y, z, w = nd.get('rotation', [0, 0, 0, 1]); R = np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)], [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])
            T[:3, :3] = R * np.array(nd.get('scale', [1, 1, 1])); T[:3, 3] = nd.get('translation', [0, 0, 0])
        M = M @ T
        if 'mesh' in nd:
            for q in J['meshes'][nd['mesh']]['primitives']:
                v = acc(q['attributes']['POSITION']).astype(float) @ M[:3, :3].T + M[:3, 3]; out.append(v[acc(q['indices'])[:, 0].astype(int)].reshape(-1, 3, 3))
        for c in nd.get('children', []): walk(c, M)
    for n in J['scenes'][J.get('scene', 0)]['nodes']: walk(n, np.eye(4))
    return np.concatenate(out) if out else np.zeros((0, 3, 3))

def holes(T, axis, least, ground, cell=.02):
    """[(u, v, w, h, fill)] of the enclosed clear regions seen along an axis (u, v = the two other axes, up last)"""
    u, v = {2: (0, 1), 0: (2, 1), 1: (0, 2)}[axis]; P = T[:, :, [u, v]]; lo = P.min((0, 1)) - 6 * cell; hi = P.max((0, 1)) + 6 * cell
    if ground: lo[1] = max(lo[1], -.0)
    n = np.maximum(((hi - lo) / cell).astype(int), 8); im = Image.new('L', tuple(int(k) for k in n), 0); d = ImageDraw.Draw(im); Q = (P - lo) / cell
    for t in Q: d.polygon([tuple(q) for q in t], fill=255, outline=255)
    a = np.array(im) > 0
    if ground: a[0] = True                                  # the floor closes an opening that runs down to it
    a = ndimage.binary_closing(np.pad(a, 3), iterations=2)[3:-3, 3:-3] | a
    if ground: b = np.pad(a, ((0, 1), (1, 1)))
    else: b = np.pad(a, 1)
    lab, k = ndimage.label(~b); out_ids = set(np.unique(np.concatenate([lab[-1], lab[:, 0], lab[:, -1]] + ([] if ground else [lab[0]])))); res = []
    for i, s in enumerate(ndimage.find_objects(lab), 1):
        if i in out_ids or s is None: continue
        h, w = (s[0].stop - s[0].start) * cell, (s[1].stop - s[1].start) * cell; m = lab[s] == i; f = m.mean()
        if min(w, h) < least or f < .4: continue
        cy, cx = ndimage.center_of_mass(m); res.append((round(lo[0] + (s[1].start + cx) * cell, 2), round(lo[1] + (s[0].start + cy) * cell, 2), round(w, 2), round(h, 2), round(float(f), 2)))
    return res

if __name__ == '__main__':
    C = json.load(open(os.path.join(G, 'catalog.json'), encoding='utf8'))['gates']; only = sys.argv[1:]; bad = 0
    for g in C:
        i = g['id']
        if only and i not in only: continue
        if g['kind'] in ('flag', 'cone', 'pole', 'part', 'pylon') or (not only and i[0] == 'Z' and i[1] != 'R'): continue
        T = tris(i)
        if not len(T): continue
        least = MIN.get(g['class'], .5) * .8; H = {a: holes(T, a, least, a != 1) for a in (2, 0, 1)}; n = collections.Counter(max(range(3), key=lambda k: abs(o['normal'][k])) for o in g['openings'])
        # a cube's front and back are one hole in the picture
        want = {a: len({(round(o['center'][{2: 0, 0: 2, 1: 0}[a]], 1), round(o['center'][{2: 1, 0: 1, 1: 2}[a]], 1)) for o in g['openings'] if max(range(3), key=lambda k: abs(o['normal'][k])) == a}) for a in (2, 0, 1)}
        if any(len(H[a]) != want[a] for a in H):
            bad += 1; print('%-6s %-34s %-10s openings %d | front %d of %d, side %d of %d, top %d of %d' % (i, g['name'][:34], g['kind'], len(g['openings']), want[2], len(H[2]), want[0], len(H[0]), want[1], len(H[1])), {('front', 'side', 'top')[{2: 0, 0: 1, 1: 2}[a]]: H[a] for a in H if len(H[a]) != want[a]})
    print(bad, 'pieces differ')
