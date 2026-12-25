"""ground.npz: height of the ground, paving, lawns and court floors on the same x, z grid as field.npz (NaN = none), without roofs, walls and furniture."""
import numpy as np, numba as nb, re
from objects import all_
from field import LO, HI, H, N
@nb.njit(cache=True)
def top(T, g, lo, h):
    nx, nz = g.shape
    for k in range(len(T)):
        a, b, c = T[k]; e = b - a; f = c - a; d = e[0] * f[2] - e[2] * f[0]
        if abs(d) < 1e-9: continue
        x0 = max(int((min(a[0], b[0], c[0]) - lo[0]) / h - .5), 0); x1 = min(int((max(a[0], b[0], c[0]) - lo[0]) / h + .5), nx - 1); z0 = max(int((min(a[2], b[2], c[2]) - lo[2]) / h - .5), 0); z1 = min(int((max(a[2], b[2], c[2]) - lo[2]) / h + .5), nz - 1)
        for i in range(x0, x1 + 1):
            for j in range(z0, z1 + 1):
                px = lo[0] + (i + .5) * h - a[0]; pz = lo[2] + (j + .5) * h - a[2]; u = (px * f[2] - pz * f[0]) / d; v = (e[0] * pz - e[2] * px) / d
                if u >= -1e-6 and v >= -1e-6 and u + v <= 1 + 1e-6:
                    y = a[1] + u * e[1] + v * f[1]
                    if not (g[i, j] >= y): g[i, j] = y
if __name__ == '__main__':
    import collections
    g = np.full((N[0], N[2]), np.nan); C = collections.Counter()
    for i, m, T in all_():
        c, n = i['coll'], i['name']
        if c.startswith('1 Ground') or (c[0] == '2' and re.search(r'field$|floor$|sand$|deck$|bowl$|island$|courts$|timber floor$|soft floor$', n)):
            if re.search('rail|fence|wall|coping|post|step light|lamp|net|cover|pier|arches|pipes|Slit', n + c, re.I): continue
            C[(c, n)] += len(T); top(T, g, LO, H)
    np.savez_compressed('ground.npz', g=g, lo=LO, h=H); print(np.isnan(g).mean()); [print(k, v) for k, v in C.items()]
