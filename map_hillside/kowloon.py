"""Does Kowloon Tsai Park hold the large tracks? Its big courts, each laid square, voxelised at .2 m like the hillside map."""
import json, pickle, math, re, sys, numpy as np, cv2, collections, concurrent.futures as cf
from scipy import ndimage as ndi
from glb import Glb
import objects; objects.TURNED = False
from field import raster
from ground import top
P0 = 'D:/ClaudeProjects/drone-gates/sports_map/hillpark/game/'; H = .2
C = [c for c in json.load(open(P0 + 'courts.json', encoding='utf8'))['maps']['kowloon_tsai_park']['courts']]
NETS = r'(goal|corner flag|\bnet\b|referee stand|umpire chair)'
def lay(P, c):
    a = math.radians(-c['long_side_against_x_deg']); k, s = math.cos(a), math.sin(a); P = np.asarray(P, float) - np.array([c['centre'][0], 0, c['centre'][2]]); return np.stack([P[..., 0] * k + P[..., 2] * s, P[..., 1], -P[..., 0] * s + P[..., 2] * k], -1)
if __name__ == '__main__':
    d = pickle.load(open(P0 + 'work/kowloon_tsai_park/geo.pkl', 'rb')); objects._d = d; g = Glb(P0 + 'map/kowloon_tsai_park/kowloon_tsai_park.glb'); L = [(n, T) for _, n, _, T in g.nodes() if not n.endswith('-collider')]; names = {n for _, n, _, _ in g.nodes()}
    O = [(i, T) for i, m, T in objects.all_()]; R = {}
    for no in [int(q) for q in sys.argv[1].split(',')]:
        c = next(q for q in C if q['no'] == no); h = c['centre'][1]; ex, ez = c['length'] / 2 + 6, c['width'] / 2 + 6; N = (int(2 * ex / H), 75, int(2 * ez / H)); lo = np.array([-ex, h - .1, -ez]); occ = np.zeros(N, np.uint8); hi = lo + np.array(N) * H
        for n, T in L:
            W = lay(T, c); k = (W.max(1) > lo).all(1) & (W.min(1) < hi).all(1); W = W[k]
            if len(W): raster(W, occ, 2 if n + '-collider' in names else 1, lo, H)
        G = np.full((N[0], N[2]), np.nan); near = collections.Counter(); gone = collections.Counter()
        for i, T in O:
            W = lay(T, c); a, b = W.min((0, 1)), W.max((0, 1))
            if (b < lo).any() or (a > hi).any(): continue
            nm = i['name']
            if re.search(NETS, nm, re.I) and (b - a).max() < 14 and b[1] > h + .3:
                q0 = np.maximum(((a - lo) / H - 1).astype(int), 0); q1 = ((b - lo) / H + 2).astype(int); occ[q0[0]:q1[0], max(q0[1], 1):q1[1], q0[2]:q1[2]] = 0; gone[re.sub(r' · .*| \d+$', '', nm)] += 1; continue
            k = (W[..., 1].max(1) < h + .25) & (W[..., 1].min(1) > h - .3)
            if k.any(): top(W[k], G, lo[[0, 1, 2]], H)
            if b[1] > h + .5 and abs(a[0] + b[0]) / 2 < c['length'] / 2 - 2 and abs(a[2] + b[2]) / 2 < c['width'] / 2 - 2 and a[1] < h + 6: near[re.sub(r' · .*|[\d_.-]+$', '', nm)] += 1
        yc = lo[1] + (np.arange(N[1]) + .5) * H; o = occ.copy(); o[:, yc < h + .3] = 0; flat = np.abs(G - h) < .13; D = ndi.distance_transform_edt(o == 0, sampling=H).astype(np.float32); low = (o[:, (yc > h) & (yc < h + 1.8)] > 0).any(1)
        e = cv2.distanceTransform((flat & ~low).astype(np.uint8), cv2.DIST_L2, 5) * H; n, lab = cv2.connectedComponents((e > .3).astype(np.uint8)); v = np.bincount(lab[lab > 0]) if lab.max() else [0]; s = int(np.argmax(v)); gate = cv2.dilate((lab == s).astype(np.uint8), np.ones((3, 3), np.uint8)).astype(bool) & flat
        fly = cv2.morphologyEx(cv2.copyMakeBorder(gate.astype(np.uint8), 40, 40, 40, 40, cv2.BORDER_CONSTANT), cv2.MORPH_CLOSE, np.ones((25, 25), np.uint8))[40:-40, 40:-40].astype(bool); out = cv2.distanceTransform(fly.astype(np.uint8), cv2.DIST_L2, 5) * H; D = np.minimum(D, np.where(fly, out, 0)[:, None].astype(np.float32))
        q = np.argwhere(gate) * H + lo[[0, 2]]; k = 'k%d' % no; R[k] = dict(h=h, x0=lo[0], z0=lo[2], y0=lo[1], gate=gate, fly=fly, D=D); print(no, c['name'], 'flat free %d m2' % (gate.sum() * H * H), q.min(0).round(), q.max(0).round(), '| nets out:', dict(gone), '| stands there:', dict(near.most_common(12)), flush=True)
        cv2.imwrite('k%d.png' % no, np.where(gate, 210, np.where(fly, 120, 0)).astype(np.uint8).T)
    pickle.dump(R, open('kowloon.pkl', 'wb'))
