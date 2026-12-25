import json, numpy as np, warp, place
F = {r[0]: r[3] for r in json.load(open('fits.json'))}; T = warp.load()
for i, o in sorted(F.items(), key=lambda q: max((v['s'] if v else 0) for v in q[1].values())):
    s = max((v['s'] if v else 0) for v in o.values()); t = T[i]
    if s >= .95: continue
    f, N, g = warp.warp(t, s); I = [dict(a, pos=n.tolist()) for a, n in zip(t['items'], N)]; R = [r['item'] for r in t['route']]; R += R[:1]
    X = np.array([a['pos'] for a in t['items']]); d0 = np.linalg.norm(np.diff(X[R], axis=0)[:, [0, 2]], axis=1); d1 = np.linalg.norm(np.diff(N[R], axis=0)[:, [0, 2]], axis=1); k = g[R][1:] != g[R][:-1]
    a, b = place.close(I, g, t['items']); print('%-40s s %.2f  way gate to gate: median %4.1f -> %4.1f m, shortest %4.1f -> %4.1f m; nearest pieces %4.1f -> %4.1f m' % (i[8:], s, np.median(d0[k]), np.median(d1[k]), d0[k].min(), d1[k].min(), b, a))
