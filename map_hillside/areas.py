"""The levels of the park a track can stand on: floor height, the part of the floor that is flat and free (gates), the part a line may pass over,
and the distance to the next solid thing or leaf in 3D. areas3.pkl"""
import numpy as np, cv2, pickle
from scipy import ndimage as ndi
f = np.load('field.npz'); G = np.load('ground.npz')['g']; OCC = f['occ']; LO = f['lo']; H = float(f['h'])
# name: floor height, a point on it, box x0 x1 z0 z1 (keeps to the place itself), how deep the floor may fall away under a line (skate bowls)
A = {'field': (11.325, (-10, 0), (-38.4, 17.0, -23.6, 23.7), 0), 'basketball': (21.725, (20, -70), (-11, 53.8, -83.4, -43.9), 0), 'skate': (21.7, (-76, -80), (-80, -11.5, -86, -34), 4.0),
     'volley': (4.33, (-15, 55), (-27, 32, 44, 83), 0), 'deck': (13.425, (25, -33), (20, 58, -38, 37), 0), 'climb': (12.31, (66, 10), (52, 102, -2, 64), 0), 'hall': (8.365, (62, 70), (48, 80, 58, 92), 0)}
def build():
    R = {}
    for k, (h, (px, pz), (x0, x1, z0, z1), deep) in A.items():
        a, b = int((x0 - LO[0]) / H), int((x1 - LO[0]) / H); c, d = int((z0 - LO[2]) / H), int((z1 - LO[2]) / H); y0 = int(round((h - .1 - LO[1]) / H)); g = G[a:b, c:d]
        o = OCC[a:b, y0:y0 + 70, c:d].copy(); yc = LO[1] + (y0 + np.arange(70) + .5) * H; o[:, yc < h + .16] = 0                # heights of the cells; what lies on the floor is no obstacle
        if deep: g2 = np.nan_to_num(g, nan=-99)
        flat = np.abs(g - h) < .06; over = flat if not deep else (g2 < h + .06) & (g2 > h - deep)
        D = ndi.distance_transform_edt(o == 0, sampling=H).astype(np.float32)
        low = (o[:, (yc > h) & (yc < h + 1.6)] > 0).any(1); e = cv2.distanceTransform((flat & ~low).astype(np.uint8), cv2.DIST_L2, 5) * H
        n, L = cv2.connectedComponents((e > .3).astype(np.uint8)); s = L[int((px - x0) / H), int((pz - z0) / H)]; assert s, k
        gate = cv2.dilate((L == s).astype(np.uint8), np.ones((3, 3), np.uint8)).astype(bool) & flat
        w = over & ~low; n, L = cv2.connectedComponents(cv2.erode(w.astype(np.uint8), np.ones((3, 3), np.uint8))); s = L[int((px - x0) / H), int((pz - z0) / H)]; fly = cv2.dilate((L == s).astype(np.uint8), np.ones((3, 3), np.uint8)).astype(bool)
        fly = cv2.morphologyEx(fly.astype(np.uint8), cv2.MORPH_CLOSE, np.ones((13, 13), np.uint8)).astype(bool)                       # benches, poles and trees inside the place: the distance field knows them
        out = cv2.distanceTransform(fly.astype(np.uint8), cv2.DIST_L2, 5) * H; D = np.minimum(D, np.where(fly, out, 0)[:, None, :].astype(np.float32) + 0)  # and the edge of the place is a wall too
        q = np.argwhere(gate) * H + [x0, z0]; R[k] = dict(h=h, x0=a * H + LO[0], z0=c * H + LO[2], y0=y0 * H + LO[1], gate=gate, fly=fly, D=D); print(k, 'gates %d m2' % (gate.sum() * H * H), 'fly %d m2' % (fly.sum() * H * H), q.min(0).round(1), q.max(0).round(1))
    return R
if __name__ == '__main__':
    R = build(); pickle.dump(R, open('areas3.pkl', 'wb'))
    V = [cv2.resize(np.where(r['fly'], np.where(r['gate'], 200, 120), 0).astype(np.uint8).T, None, fx=2, fy=2, interpolation=0) for r in R.values()]
    W = max(v.shape[1] for v in V); cv2.imwrite('areas.png', np.vstack([np.pad(v, ((0, 12), (0, W - v.shape[1])), constant_values=60) for v in V]))
