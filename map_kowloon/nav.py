"""What the menu camera flies by: godot/racemod/map/nav.bin (in the mod's pack).   nav.py [out]
 1. clearance: every metre of the park the distance to the nearest solid thing or leaf (one byte, .05 m a step, up to 12.7 m; 0 = inside something or closed in);
 2. a net of free places joined by free straights (roadmap), for a way round, over or through a door.
Out of wide.npz (half-metre cells of the finished map).
File: "ZRNV", int32 version, float32 origin x3, float32 cell, int32 nx ny nz, float32 byte step, int32 zlib size + zlib bytes (order x + nx * (z + nz * y)),
int32 nodes, float32 xyz each, int32 links, int32 a b each"""
import sys, struct, math, time, numpy as np, numba as nb
from scipy import ndimage as ndi
from scipy.spatial import cKDTree
LO = np.array([-330., -6., -225.]); HI = np.array([270., 98., 175.]); S = .05; CAP = 254 * S
@nb.njit(cache=True)
def clear(D, p0, p1, p2):
    x = p0 - LO[0]; y = p1 - LO[1]; z = p2 - LO[2]
    if x < 0 or y < 0 or z < 0 or x >= D.shape[0] - 1.001 or y >= D.shape[1] - 1.001 or z >= D.shape[2] - 1.001: return 0.
    i = int(x); j = int(y); k = int(z); u = x - i; v = y - j; w = z - k; s = 0.
    for a in range(2):
        for b in range(2):
            for c in range(2): s += D[i + a, j + b, k + c] * (u if a else 1 - u) * (v if b else 1 - v) * (w if c else 1 - w)
    return s
@nb.njit(cache=True)
def seg(D, a, b, need):
    """smallest clearance on the way from a to b (0 as soon as it falls under need)"""
    L = math.sqrt(((b - a) ** 2).sum()); t = 0.; m = 99.
    while True:
        q = a + (b - a) * (t / max(L, 1e-6)); d = clear(D, q[0], q[1], q[2]); m = min(m, d)
        if d < need: return 0.
        if t >= L: return m
        t = min(L, t + max(.35, (d - need) * .8))
@nb.njit(cache=True)
def pick(D, C, rmin, k, taken):
    """free places, the roomiest first; each keeps the others out of k times its own room"""
    out = []; X, Y, Z = D.shape
    for n in range(len(C)):
        p = C[n]; i, j, l = int(p[0]), int(p[1]), int(p[2])
        if taken[i, j, l]: continue
        r = max(min(D[i, j, l], 12.7) * k, rmin); out.append(n); w = int(r) + 1
        for a in range(max(i - w, 0), min(i + w + 1, X)):
            for b in range(max(j - w, 0), min(j + w + 1, Y)):
                for c in range(max(l - w, 0), min(l + w + 1, Z)):
                    if (a - i) ** 2 + (b - j) ** 2 + (c - l) ** 2 < r * r: taken[a, b, c] = True
    return out
if __name__ == '__main__':
    import zlib
    t0 = time.time(); o = np.load('wide.npz'); occ, lo, H = o['occ'], o['lo'], float(o['h']); a = np.round((LO - lo) / H).astype(int); b = a + np.round((HI - LO) / H).astype(int) + 2
    pad = 24; a2 = np.maximum(a - pad, 0); b2 = np.minimum(b + pad, occ.shape); O = occ[tuple(slice(i, j) for i, j in zip(a2, b2))] > 0; print('cells', O.shape, O.mean())
    ground = np.zeros_like(O); D = ndi.distance_transform_edt(~O, sampling=H).astype(np.float32) - .25 * 1.2     # to the face of the cell (a little more on the slant)
    sky, n = ndi.label(D > .55); c = np.bincount(sky.ravel()); c[0] = 0; D[sky != np.argmax(c)] = 0; print('open air', c.max(), 'closed in', c.sum() - c.max())
    s = a - a2; F = D[s[0]:s[0] + 2 * int(HI[0] - LO[0]) + 1:2, s[1]:s[1] + 2 * int(HI[1] - LO[1]) + 1:2, s[2]:s[2] + 2 * int(HI[2] - LO[2]) + 1:2]
    # a grid point sits on the corner of 8 cells: the smallest of them counts
    F = np.minimum.reduce([D[s[0] - i:s[0] - i + 2 * int(HI[0] - LO[0]) + 1:2, s[1] - j:s[1] - j + 2 * int(HI[1] - LO[1]) + 1:2, s[2] - k:s[2] - k + 2 * int(HI[2] - LO[2]) + 1:2] for i in (0, 1) for j in (0, 1) for k in (0, 1)])
    F = np.clip(F, 0, CAP); B = np.floor(F / S).astype(np.uint8); F = B.astype(np.float32) * S; print('field', B.shape, round(time.time() - t0), 's')
    from wide import courts; from areas import lay, Z; Q = {q['no']: q for q in courts()}
    def near(C, nos, out, up):
        r = np.zeros(len(C), bool)
        for n in nos: q = Q[n]; p = lay(C + LO, q); r |= (np.abs(p[:, 0]) < q['l'] / 2 + out) & (np.abs(p[:, 2]) < q['w'] / 2 + out) & (p[:, 1] > q['c'][1]) & (p[:, 1] < q['c'][1] + up)
        return r
    U = np.zeros(F.shape, bool); P = []; rng = np.random.default_rng(5); used = [v[0] for v in Z.values()]
    # roomy air over the whole park; the courts and round them; the hall, its doors and the table-tennis roof
    for lim, rmin, k, nos, out, up in ((4., 7., 1.5, None, 0, 0), (1.5, 4., .8, used, 8, 14), (.75, 2., .7, [4, 20], 5, 13)):
        C = np.argwhere((F > lim) & ~U).astype(np.float32); C = C[near(C, nos, out, up)] if nos else C; d = F[tuple(C.astype(int).T)]; C = C[np.argsort(-(d + rng.random(len(d)) * 1.5))]; p = C[pick(F, C, rmin, k, U)]; print('places', len(p)); P.append(p)
    P = np.concatenate(P) + LO
    T = cKDTree(P); R = np.array([clear(F, *p) for p in P]); E = {}
    for i in range(len(P)):
        ds, js = T.query(P[i], k=14)
        for q, j in zip(ds[1:], js[1:]):
            if j > len(P) - 1 or (min(i, j), max(i, j)) in E: continue
            m = seg(F, P[i], P[int(j)], .7)
            if m > 0: E[min(i, j), max(i, j)] = q * (1 + 1.6 * max(0., 5 - m) / 5)
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    e = np.array(list(E)); w = np.array(list(E.values())); n, lab = connected_components(coo_matrix((w, e.T), (len(P),) * 2), False); g = np.argmax(np.bincount(lab)); keep = lab == g; print('links', len(e), 'parts', n, 'left out', (~keep).sum())
    new = np.cumsum(keep) - 1; m = keep[e[:, 0]]; e, w = new[e[m]], w[m]; P = P[keep]; z = zlib.compress(B.transpose(1, 2, 0).tobytes(), 9); print('compressed', len(z))
    out = sys.argv[1] if len(sys.argv) > 1 else 'out/nav.bin'
    with open(out, 'wb') as f:
        f.write(b'ZRNV' + struct.pack('<i3ff3if', 1, *LO, 1., *B.shape, S)); f.write(struct.pack('<i', len(z)) + z); f.write(struct.pack('<i', len(P)) + P.astype('<f4').tobytes()); f.write(struct.pack('<i', len(e)) + e.astype('<i4').tobytes())
    np.savez_compressed('nav.npz', B=B, P=P, e=e, w=w); h = np.array([-156.5, 17.7, -28.9]); ins = (np.abs(P - h - [0, 4, 0]) < [27, 4, 27]).all(1); print('places in the hall', ins.sum(), round(time.time() - t0), 's'); import os; print(os.path.getsize(out))
