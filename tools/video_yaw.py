"""Integrates video_heading.py rotations into a world heading (yaw) track.
    python tools/video_yaw.py rot.json [uptilt_deg=30] -> prints/returns arrays"""
import json, math, sys, numpy as np


def yaw_track(path, tilt_deg=30.0, fov_scale=1.0):
    d = json.load(open(path))
    tilt = math.radians(tilt_deg)
    ct, st = math.cos(tilt), math.sin(tilt)
    C = np.array([[1, 0, 0], [0, ct, st], [0, -st, ct]])        # camera pitched up by tilt (y down, z forward)
    b = np.array([0.0, st, ct])                                 # body forward in camera coords (below the optical axis)
    up_w = np.array([0.0, -1.0, 0.0])
    ys, ps = [], []
    for R in d['R']:
        R = np.array(R)
        if fov_scale != 1.0:                                    # scale the rotation angle (focal length correction)
            w, v = np.linalg.eig(R)
            ang = math.acos(max(-1.0, min(1.0, (np.trace(R) - 1) / 2)))
            if ang > 1e-9:
                ax = np.array([R[2, 1] - R[1, 2], R[0, 2] - R[2, 0], R[1, 0] - R[0, 1]]) / (2 * math.sin(ang))
                a2 = ang * fov_scale
                Kx = np.array([[0, -ax[2], ax[1]], [ax[2], 0, -ax[0]], [-ax[1], ax[0], 0]])
                R = np.eye(3) + math.sin(a2) * Kx + (1 - math.cos(a2)) * Kx @ Kx
        C = R @ C
        U, S, Vt = np.linalg.svd(C)
        C = U @ Vt
        fw = C.T @ b
        ys.append(math.atan2(fw[0], fw[2]))
        ps.append(math.degrees(math.asin(max(-1, min(1, -fw[1])))))
    return np.array(d['t']), np.degrees(np.unwrap(ys)), np.array(ps)


if __name__ == '__main__':
    t, y, p = yaw_track(sys.argv[1], float(sys.argv[2]) if len(sys.argv) > 2 else 30.0)
    for k in range(0, len(t), 6):
        print('%.1f %7.1f %6.1f' % (t[k], y[k], p[k]))
