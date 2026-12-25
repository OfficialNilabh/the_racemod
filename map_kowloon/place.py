"""Finds a place for every track: which level of the park, turned how, how far drawn together.  place.py -> fits.json
A place is good when every gate stands on flat free floor and the racing line of the track (as flown on the old map) keeps clear of everything."""
import json, math, pickle, sys, time
import numpy as np, numba as nb, concurrent.futures as cf
import warp
H = .2; AR = pickle.load(open('areas.pkl', 'rb')); T = warp.load()
CLR = {'5inch': .9, 'micro': .7, 'whoop': .35}
# the part of each court inside its fence, walls or boards (x0, x1, z0, z1 in the court's frame)
IN = {'field2': (-50.2, 50.2, -33.2, 33.0), 'track': (-84, 84, -42, 42), 'field3': (-50.0, 50.4, -27, 27.4), 'tennis1': (-36.8, 36.6, -17.2, 17.2), 'tennis2': (-31, 31, -17, 17), 'hall': (-28.6, 28.6, -28.8, 28.6), 'futsal': (-20, 20.4, -11.8, 11.6),
      'volley': (-17.4, 19, -13, 11.4), 'pickle': (-13.8, 13.8, -9.5, 9.2), 'three': (-13.5, 13.5, -10, 10), 'takraw': (-11, 11, -11, 11), 'basket': (-32.6, 32, -9.8, 9.4), 'rink': (-22, 21.6, -10.2, 9.8), 'padel': (-13, 13, -12.4, 12.4), 'tables': (-20, 20, -9, 9),
      'bowls': (-27, 27, -27, 27), 'climb': (-23, 23, -14, 11)}
AR = {k: v for k, v in AR.items() if k in IN}
for k, v in AR.items():
    x, z = v['x0'] + (np.arange(v['gate'].shape[0]) + .5) * H, v['z0'] + (np.arange(v['gate'].shape[1]) + .5) * H; q = IN[k]; edge = np.minimum(np.minimum(x - q[0], q[1] - x)[:, None], np.minimum(z - q[2], q[3] - z)[None]); v['gate'] = v['gate'] & (edge > 0); v['D'] = np.minimum(v['D'], np.maximum(edge, 0)[:, None].astype(np.float32))
TURNS = {k: 0 for k in AR}
# courts that are the same left and right of their middle: a mirrored track is mirrored about the middle of the court; elsewhere about its own middle
MID = {k: (0., 0.) for k in ('field2', 'track', 'field3', 'tennis2', 'hall', 'futsal', 'basket', 'rink')}
CM = {'5inch': .5, 'micro': .4, 'whoop': .25}
def rot2(a): c, s = math.cos(math.radians(a)), math.sin(math.radians(a)); return np.array([[c, s], [-s, c]])
def rot(P, a): return P @ rot2(a).T
@nb.njit(cache=True, fastmath=True)
def search(D, gate, fly, GP, GY, FL, LP, LY, GM, LM, MA, mb, need, step, best, box):
    """best = smallest clearance to beat; GM, LM: the mirrored track, which stands at MA @ place + mb and needs a clearance of `need` (0: not looked at)"""
    nx, ny, nz = D.shape; r = (best, -1, -1); gx0 = min(GP[:, 0].min(), LP[:, 0].min()); gx1 = max(GP[:, 0].max(), LP[:, 0].max()); gz0 = min(GP[:, 1].min(), LP[:, 1].min()); gz1 = max(GP[:, 1].max(), LP[:, 1].max())
    cx = (gx0 + gx1) / 2; cz = (gz0 + gz1) / 2                      # box: where the middle of the track may stand
    for i in range(max(int(-gx0) + 1, int(box[0] - cx)), min(int(nx - gx1) - 1, int(box[1] - cx) + 1), step):
        for j in range(max(int(-gz0) + 1, int(box[2] - cz)), min(int(nz - gz1) - 1, int(box[3] - cz) + 1), step):
            m = 2.5; ok = True; pull = .002 * np.sqrt((i + cx - box[4]) ** 2 + (j + cz - box[5]) ** 2); lim = r[0] + pull          # .01 m of room for each metre away from the wanted middle
            if m <= lim: continue
            for k in range(len(LP)):
                d = D[int(LP[k, 0] + i), LY[k], int(LP[k, 1] + j)]
                if d < m:
                    m = d
                    if m <= lim: ok = False; break
            if not ok: continue
            for k in range(len(GP)):
                x = int(GP[k, 0] + i); z = int(GP[k, 1] + j)
                if (FL[k] and not gate[x, z]) or D[x, GY[k], z] < .21: ok = False; break
            if not ok: continue
            if need > 0:
                u = MA[0, 0] * i + MA[0, 1] * j + mb[0]; v = MA[1, 0] * i + MA[1, 1] * j + mb[1]
                for k in range(len(LM)):
                    x = int(LM[k, 0] + u); z = int(LM[k, 1] + v)
                    if x < 0 or z < 0 or x >= nx or z >= nz or D[x, LY[k], z] < need: ok = False; break
                if not ok: continue
                for k in range(len(GM)):
                    x = int(GM[k, 0] + u); z = int(GM[k, 1] + v)
                    if x < 0 or z < 0 or x >= nx or z >= nz or (FL[k] and not gate[x, z]) or D[x, GY[k], z] < .15: ok = False; break
                if not ok: continue
            r = (m - pull, i, j)
    return r
def mirror_axis(t, a, k):
    """angle of the mirror line (degrees ccw): the court's axis nearest to the way the first gate is flown, for a track turned by a"""
    for e in t['route']:
        if 'mark' not in e: y = t['items'][e['item']]['yaw'] + a; break
    y = (y + 90 - TURNS[k]) % 180; return TURNS[k] + (0 if min(y, 180 - y) <= 45 else 90)
def refl(b): c, s = math.cos(math.radians(2 * b)), math.sin(math.radians(2 * b)); return np.array([[c, -s], [-s, -c]])      # mirror about a line at b degrees ccw seen from above (z down)
def order(P):
    """far-out points first, so a place that does not fit is dropped early"""
    c = P.mean(0); return np.argsort(-np.linalg.norm(P - c, axis=1))
def shape(t, s):
    f, N, g = warp.warp(t, s); L, S = warp.line(t); L = f(L); S = f(S) if len(S) else S; sp = f([t['spawn']['pos']]); I = [dict(i, pos=n.tolist()) for i, n in zip(t['items'], N)]
    GP, GY, FL = [], [], []
    for it in I:
        a = warp.GATES[it['gate']]['aabb']; q = warp.fill(warp.corners(it), max(int((a[3] - a[0]) / .3), 2)); y0, y1 = it['pos'][1] + a[1], it['pos'][1] + a[4]
        if it.get('pitch'): y0, y1 = it['pos'][1] - max(a[3], a[4], a[5]), it['pos'][1] + max(a[3], a[4], a[5])
        for y in np.arange(max(y0, 0) + .3, max(y1, y0 + .35) + .01, .5): GP.append(q); GY.append(np.full(len(q), y)); FL.append(np.full(len(q), y0 < .1 and y < max(y0, 0) + .31))
    a = np.radians(np.arange(0, 360, 60)); r = .45; GP.append(sp[0, [0, 2]] + r * np.c_[np.cos(a), np.sin(a)]); GY.append(np.full(6, .4)); FL.append(np.ones(6, bool))
    if t.get('cones'):
        c = f([k['pos'] for k in t['cones']]); GP.append(c[:, [0, 2]]); GY.append(np.full(len(c), .3)); FL.append(np.ones(len(c), bool))
    X = []
    for Q in (np.vstack([L, L[:1]]), S):
        if len(Q) < 2: continue
        d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(Q, axis=0), axis=1))]; u = np.linspace(0, d[-1], max(int(d[-1] / .35), 2)); X.append(np.stack([np.interp(u, d, Q[:, k]) for k in range(3)], -1))
    X = np.concatenate(X); return np.concatenate(GP), np.concatenate(GY), np.concatenate(FL), X, I, g
def close(I, g, I0):
    """smallest gap between pieces that do not belong together, now and before"""
    P = [warp.fill(warp.corners(i), 9) for i in I]; Q = [warp.fill(warp.corners(i), 9) for i in I0]; m = (9., 9.)
    for i in range(len(I)):
        for j in range(i):
            if g[i] != g[j]: a = np.linalg.norm(P[i][:, None] - P[j][None], axis=-1).min(); b = np.linalg.norm(Q[i][:, None] - Q[j][None], axis=-1).min(); m = min(m, (a, b))
    return m
def run(id_, areas=None, scales=None, step=2, turns=None, floor=None, mirror=True, small=False, box=None, tidy=False):
    t = warp.smaller(T[id_]) if small else T[id_]; cls = t.get('class') or warp.CLS[t['zone']]; out = {}
    for k in areas or [a for a in AR if warp.CLS[t['zone']] != '5inch' or a in ('field2', 'track', 'field3', 'tennis1', 'tennis2', 'hall')]:
        A = AR[k]; ny = A['D'].shape[1]; got = None
        for s in scales if scales is not None else np.arange(1, .34, -.05):
            GP, GY, FL, X, I, g = shape(t, s); C0 = np.array([i['pos'] for i in I])[:, [0, 2]]; LP = X[:, [0, 2]]; o = order(LP); LP = LP[o]; Ly = X[o, 1]; o = order(GP); GP, GY, FL = GP[o], GY[o], FL[o]
            gy = np.clip(((GY + A['h'] - A['y0']) / H).astype(np.int64), 0, ny - 1); ly = np.clip(((Ly + A['h'] - A['y0']) / H).astype(np.int64), 0, ny - 1); b = (floor or CLR[cls]) - 1e-3; hit = None
            for a in turns if turns is not None else range(0, 360, 15):
                w = a + TURNS[k]; P, Q = rot(GP, w) / H, rot(LP, w) / H; F = refl(mirror_axis(t, w, k))
                if k in MID: c = (np.array(MID[k]) - [A['x0'], A['z0']]) / H; MA, mb, PM, QM = F, c - F @ c, P @ F.T, Q @ F.T
                else: R2 = rot2(TURNS[k]); c = rot(C0, w) @ R2 / H; c = R2 @ ((c.min(0) + c.max(0)) / 2); MA, mb, PM, QM = np.eye(2), np.zeros(2), (P - c) @ F.T + c, (Q - c) @ F.T + c
                r = search(A['D'], A['gate'], A['fly'], P, gy, FL, Q, ly, PM, QM, MA, mb, CM[cls] if mirror else 0., step, b, (np.array(box if box is not None else (-1e5, 1e5, -1e5, 1e5, 0, 0)) - np.array([A['x0'], A['x0'], A['z0'], A['z0'], A['x0'], A['z0']])) / H)
                if tidy:                                  # square to the court is worth .4 m, more than 2 m of room is worth nothing
                    if r[1] >= 0:
                        v = min(r[0], 2.) + (.4 if a % 90 == 0 else 0)
                        if hit is None or v > hit[4]: hit = (round(float(r[0]), 2), w % 360, round(A['x0'] + r[1] * H, 2), round(A['z0'] + r[2] * H, 2), v)
                    continue
                if r[1] >= 0: b = r[0] + (.15 if hit is None else 0); hit = (round(float(r[0]), 2), w, round(A['x0'] + r[1] * H, 2), round(A['z0'] + r[2] * H, 2))
            if hit: got = dict(s=np.round(s, 2).tolist(), clear=hit[0], turn=hit[1], x=hit[2], z=hit[3]); break
        out[k] = got
    return id_, cls, t['zone'], out
if __name__ == '__main__':
    t0 = time.time(); ids = list(T)
    with cf.ProcessPoolExecutor(20) as ex: R = list(ex.map(run, ids))
    json.dump(R, open('fits.json', 'w'), indent=0); print(round(time.time() - t0), 's')
    for z in ('large', 'medium', 'small'):
        for i, c, zz, o in sorted([r for r in R if r[2] == z], key=lambda r: max((v['s'] if v else 0) for v in r[3].values())): print('%-44s %-6s ' % (i[8:52], c) + '  '.join('%s %s' % (k[:5], '%.2f(%.1f)' % (v['s'], v['clear']) if v else '-') for k, v in o.items()))
