"""Heading of an FPV lap video from frame-to-frame camera rotation (far scenery ~ pure rotation: H = K R K^-1).
    python tools/video_heading.py <video> <out.json> [fov_deg=120] [uptilt_deg=30] [t0] [t1]
Writes per-frame time, yaw (deg, + = right turn, unwrapped) and the per-frame rotation for later matching."""
import cv2, numpy as np, sys, json, math
vid, out = sys.argv[1], sys.argv[2]
fov = float(sys.argv[3]) if len(sys.argv) > 3 else 120.0
tilt = math.radians(float(sys.argv[4]) if len(sys.argv) > 4 else 30.0)
t0 = float(sys.argv[5]) if len(sys.argv) > 5 else 0.0
t1 = float(sys.argv[6]) if len(sys.argv) > 6 else 1e9
W, Hh = 640, 360
c = cv2.VideoCapture(vid)
fps = c.get(cv2.CAP_PROP_FPS)
c.set(cv2.CAP_PROP_POS_MSEC, t0 * 1000)
mask = np.full((Hh, W), 255, np.uint8)
mask[:60, :] = 0                 # top HUD text
mask[Hh - 110:, :] = 0           # sticks / HUD bars
mask[:, :70] = 0
mask[:, W - 70:] = 0
rots, ts = [], []
prev = None
t = t0
while t <= t1:
    ok, f = c.read()
    if not ok:
        break
    g = cv2.cvtColor(cv2.resize(f, (W, Hh)), cv2.COLOR_BGR2GRAY)
    if prev is not None:
        p0 = cv2.goodFeaturesToTrack(prev, 400, 0.01, 8, mask=mask)
        R = np.eye(3)
        if p0 is not None and len(p0) > 20:
            p1, st, _ = cv2.calcOpticalFlowPyrLK(prev, g, p0, None, winSize=(21, 21), maxLevel=3)
            ok_ = st.ravel() == 1
            if ok_.sum() > 15:
                rots.append(None)
                rots.pop()
                fx = (W / 2) / math.tan(math.radians(fov) / 2)
                K = np.array([[fx, 0, W / 2], [0, fx, Hh / 2], [0, 0, 1]])
                Hm, inl = cv2.findHomography(p0[ok_], p1[ok_], cv2.RANSAC, 2.0)
                if Hm is not None:
                    M = np.linalg.inv(K) @ Hm @ K
                    U, S, Vt = np.linalg.svd(M)
                    R = U @ Vt
                    if np.linalg.det(R) < 0:
                        R = -R
        rots.append(R.tolist())
        ts.append(t)
    prev = g
    t += 1.0 / fps
json.dump({'fps': fps, 'fov': fov, 't': ts, 'R': rots}, open(out, 'w'))
print('frames', len(ts))
