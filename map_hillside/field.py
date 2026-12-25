"""Voxel picture of the hillside map: what is solid, what is leaves (a drone passes, but nobody races through a crown), and the ground height.
  python field.py            writes field.npz
Grid: x, y, z from LO in steps of H. occ: 1 = solid, 2 = leaves or cloth without collision."""
import sys, time
import numpy as np, numba as nb
from glb import Glb
from objects import all_
LO = np.array([-125., 0., -125.]); HI = np.array([135., 56., 135.]); H = .2; N = np.round((HI - LO) / H).astype(int)

@nb.njit(cache=True)
def raster(T, occ, val, lo, h):
    nx, ny, nz = occ.shape
    for k in range(len(T)):
        a, b, c = T[k]; e = b - a; f = c - a
        le = np.sqrt((e * e).sum()); lf = np.sqrt((f * f).sum()); lg = np.sqrt(((f - e) ** 2).sum()); m = max(le, lf, lg)
        n = int(np.ceil(m / (h * .45))) + 1
        if n > 6000: n = 6000
        for i in range(n + 1):
            u = i / n
            for j in range(n + 1 - i):
                v = j / n
                x = int((a[0] + u * e[0] + v * f[0] - lo[0]) / h); y = int((a[1] + u * e[1] + v * f[1] - lo[1]) / h); z = int((a[2] + u * e[2] + v * f[2] - lo[2]) / h)
                if 0 <= x < nx and 0 <= y < ny and 0 <= z < nz and (occ[x, y, z] == 0 or occ[x, y, z] > val): occ[x, y, z] = val

if __name__ == '__main__':
    t0 = time.time(); g = Glb('out/the_racemod/the_racemod.glb'); occ = np.zeros(N, np.uint8); L = list(g.nodes()); soft = {n[:-9] for _, n, _, _ in L if n.endswith('-collider')}
    for _, n, m, T in L:
        if n.endswith('-collider') or '_far' in n: continue
        k = (T.max(1) > LO).all(1) & (T.min(1) < HI).all(1); T = T[k]
        if len(T): raster(T.astype(np.float64), occ, 2 if n in soft else 1, LO, H)
    print('voxels', round(time.time() - t0), 's', (occ == 1).sum(), (occ == 2).sum()); np.savez_compressed('field.npz', occ=occ, lo=LO, h=H)
    print(sorted(soft)[:60])
