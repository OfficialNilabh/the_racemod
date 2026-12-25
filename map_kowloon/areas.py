"""The courts of the park as places for tracks, each looked at in its own frame (x along the long side, z across, middle at 0): the flat free floor for
gates, what a line may pass over, and in 3D the distance to the next solid thing or leaf.   areas.py -> areas.pkl, areas.png"""
import json, pickle, math, re, sys, time, numpy as np, cv2, collections, concurrent.futures as cf
from scipy import ndimage as ndi
from glb import Glb
from field import raster
from wide import courts
H = .2; MAPF = 'out/the_racemod/the_racemod.glb'
# zone name: courts.json number, extra room round the court (x, z)
Z = {'field2': (2, 4, 4), 'track': (1, 6, 8), 'field3': (3, 4, 4), 'tennis1': (13, 4, 4), 'tennis2': (14, 4, 4), 'hall': (4, 0, 0), 'futsal': (6, 4, 4), 'volley': (7, 4, 4), 'pickle': (8, 4, 4), 'beach': (9, 4, 4), 'three': (10, 4, 4), 'takraw': (11, 4, 4),
     'basket': (17, 4, 4), 'rink': (19, 4, 4), 'padel': (12, 4, 4), 'tables': (20, 5, 5), 'bowls': (15, 2, 2), 'climb': (22, 4, 4)}
CO = {q['no']: q for q in courts()}
def lay(P, c):
    """world -> frame of the court (heights stay)"""
    a = math.radians(-c['a']); k, s = math.cos(a), math.sin(a); P = np.asarray(P, float) - np.array([c['c'][0], 0, c['c'][2]]); return np.stack([P[..., 0] * k + P[..., 2] * s, P[..., 1], -P[..., 0] * s + P[..., 2] * k], -1)
def unlay(P, c):
    a = math.radians(c['a']); k, s = math.cos(a), math.sin(a); P = np.asarray(P, float); return np.stack([P[..., 0] * k + P[..., 2] * s, P[..., 1], -P[..., 0] * s + P[..., 2] * k], -1) + np.array([c['c'][0], 0, c['c'][2]])
_L = None
def one(name):
    global _L
    if _L is None: g = Glb(MAPF); L = list(g.nodes()); nm = {n for _, n, _, _ in L}; _L = [(n, 2 if n + '-collider' in nm else 1, T) for _, n, _, T in L if not n.endswith('-collider')]
    no, mx, mz = Z[name]; c = CO[no]; ex, ez = c['l'] / 2 + mx, c['w'] / 2 + mz; h = c['c'][1]; lo = np.array([-ex, h - 4.1, -ez]); N = (int(2 * ex / H), 110, int(2 * ez / H)); hi = lo + np.array(N) * H; occ = np.zeros(N, np.uint8); w = []
    for n, val, T in _L:
        W = lay(T, c); k = (W.max(1) > lo).all(1) & (W.min(1) < hi).all(1); W = W[k]
        if len(W): raster(W, occ, val, lo, H); w.append(W) if val == 1 else 0
    # floor: level surfaces near the height of the court, seen from above
    W = np.concatenate(w); nrm = np.cross(W[:, 1] - W[:, 0], W[:, 2] - W[:, 0]); L2 = np.linalg.norm(nrm, axis=1) + 1e-12; k = (np.abs(nrm[:, 1]) / L2 > .97) & (W[..., 1].max(1) < h + .25) & (W[..., 1].min(1) > h - .5); F = W[k]
    from ground import top
    G = np.full((N[0], N[2]), np.nan); top(F, G, lo, H); v = G[~np.isnan(G)]; hh, e = np.histogram(v, np.arange(h - .5, h + .26, .005)); fl = float(e[np.argmax(hh)] + .0025); fl = float(np.median(v[np.abs(v - fl) < .01]))
    yc = lo[1] + (np.arange(N[1]) + .5) * H; o = occ.copy(); o[:, yc < fl + .22] = 0; flat = np.abs(G - fl) < .06; D = ndi.distance_transform_edt(o == 0, sampling=H).astype(np.float32)
    low = (o[:, (yc > fl) & (yc < fl + 1.8)] > 0).any(1); e = cv2.distanceTransform((flat & ~low).astype(np.uint8), cv2.DIST_L2, 5) * H; n, lab = cv2.connectedComponents((e > .3).astype(np.uint8)); s = int(np.argmax(np.bincount(lab[lab > 0])))
    gate = cv2.dilate((lab == s).astype(np.uint8), np.ones((3, 3), np.uint8)).astype(bool) & flat; fly = cv2.morphologyEx(cv2.copyMakeBorder(gate.astype(np.uint8), 40, 40, 40, 40, cv2.BORDER_CONSTANT), cv2.MORPH_CLOSE, np.ones((25, 25), np.uint8))[40:-40, 40:-40].astype(bool)
    if name == 'bowls': fly = cv2.morphologyEx(cv2.copyMakeBorder(gate.astype(np.uint8), 200, 200, 200, 200, cv2.BORDER_CONSTANT), cv2.MORPH_CLOSE, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (161, 161)))[200:-200, 200:-200].astype(bool)
    out = cv2.distanceTransform(fly.astype(np.uint8), cv2.DIST_L2, 5) * H; D = np.minimum(D, np.where(fly, out, 0)[:, None].astype(np.float32)); q = np.argwhere(gate) * H + lo[[0, 2]]
    up = np.argmax(o[:, (yc > fl + 1.8)] > 0, 1) * H + 1.8; up[~(o[:, (yc > fl + 1.8)] > 0).any(1)] = 99; roof = np.median(up[gate])
    return name, dict(h=fl, x0=lo[0], z0=lo[2], y0=lo[1], gate=gate, fly=fly, D=D, roof=float(roof)), '%-8s floor %.3f  flat free %5d m2  x %.1f to %.1f, z %.1f to %.1f  roof %.1f' % (name, fl, gate.sum() * H * H, q[:, 0].min(), q[:, 0].max(), q[:, 1].min(), q[:, 1].max(), roof)
if __name__ == '__main__':
    with cf.ProcessPoolExecutor(6) as ex: R = list(ex.map(one, Z))
    [print(r[2]) for r in R]; R = {r[0]: r[1] for r in R}; pickle.dump(R, open('areas.pkl', 'wb')); V = []
    for k, r in R.items():
        v = np.where(r['gate'], 210, np.where(r['fly'], 120, 0)).astype(np.uint8).T.copy(); v = np.pad(v, ((14, 4), (4, 4)), constant_values=50); cv2.putText(v, k, (4, 11), 0, .4, 255, 1); V.append(v)
    rows = []; cur = []; w = 0
    for v in sorted(V, key=lambda v: -v.shape[0]):
        if w + v.shape[1] > 1700: rows.append(cur); cur = []; w = 0
        cur.append(v); w += v.shape[1]
    rows.append(cur); rows = [np.hstack([np.pad(v, ((0, max(q.shape[0] for q in r) - v.shape[0]), (0, 0)), constant_values=50) for v in r]) for r in rows]; W = max(r.shape[1] for r in rows); cv2.imwrite('areas.png', np.vstack([np.pad(r, ((0, 0), (0, W - r.shape[1])), constant_values=50) for r in rows]))
