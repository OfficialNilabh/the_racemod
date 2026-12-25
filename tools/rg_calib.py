"""Fits the fixed camera of a RaceGOW animated diagram to a known pipe structure.

  python tools/rg_calib.py <slug>     (needs "structure_pipes" in research/tracks/<slug>/layout.json)

World frame: x = across, y = up, z = along the long bar, one unit = one lattice cell.
Writes work/racegow/<slug>_camera.json and an overlay picture to check the fit by eye.
"""
import sys, json, math, os
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rg_frames

S = 256           # working resolution of the fit


def static_image(frames):
    """Median over time: the moving red line and the green planes drop out, the structure stays."""
    step = max(1, len(frames) // 60)
    return np.median(frames[::step], axis=0).astype(np.uint8)


def white_mask(img):
    r, g, b = [img[..., k].astype(int) for k in range(3)]
    return (r > 120) & (g > 120) & (b > 120) & (abs(r - g) < 30) & (abs(g - b) < 30)


def distance_map(mask):
    """Euclidean distance (pixels) to the nearest True pixel, brute force in chunks (small images only)."""
    ys, xs = np.nonzero(mask)
    pts = np.stack([xs, ys], 1).astype(np.float32)
    h, w = mask.shape
    gy, gx = np.mgrid[0:h, 0:w]
    grid = np.stack([gx.ravel(), gy.ravel()], 1).astype(np.float32)
    out = np.empty(len(grid), np.float32)
    for i in range(0, len(grid), 4096):
        d = grid[i:i + 4096, None, :] - pts[None, :, :]
        out[i:i + 4096] = np.sqrt((d * d).sum(2).min(1))
    return out.reshape(h, w)


def pipe_points(pipes, mirror, per=14):
    pts = []
    for p in pipes:
        a = np.array([int(c) for c in p[:3]], float)
        b = np.array([int(c) for c in p[4:7]], float)
        for t in np.linspace(0, 1, per):
            pts.append(a + (b - a) * t)
    pts = np.array(pts)
    if mirror:
        pts[:, 0] = -pts[:, 0]
    return pts


def project(params, pts, size):
    """params: azimuth, elevation (deg), distance, target xyz, vertical fov (deg), roll (deg). Returns Nx2 pixels + depth."""
    az, el, dist, tx, ty, tz, fov, roll = params
    target = np.array([tx, ty, tz])
    a, e = math.radians(az), math.radians(el)
    cam = target + dist * np.array([math.cos(e) * math.sin(a), math.sin(e), math.cos(e) * math.cos(a)])
    fwd = target - cam
    fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, [0, 1, 0])
    right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    r = math.radians(roll)
    right, up = right * math.cos(r) + up * math.sin(r), up * math.cos(r) - right * math.sin(r)
    d = pts - cam
    z = d @ fwd
    f = 0.5 * size / math.tan(math.radians(fov) / 2)
    x = size / 2 + f * (d @ right) / z
    y = size / 2 - f * (d @ up) / z
    return np.stack([x, y], 1), z


def loss_forward(params, pts, dmap):
    p, z = project(params, pts, S)
    if (z <= 0.1).any():
        return 1e6
    xi = np.clip(np.round(p[:, 0]).astype(int), 0, S - 1)
    yi = np.clip(np.round(p[:, 1]).astype(int), 0, S - 1)
    out = ((p[:, 0] < 0) | (p[:, 0] >= S) | (p[:, 1] < 0) | (p[:, 1] >= S))
    d = np.minimum(dmap[yi, xi], 20.0)
    return float(d.mean() + 20.0 * out.mean())


def loss_both(params, pts, dmap, mask_pts):
    f = loss_forward(params, pts, dmap)
    if f >= 1e5:
        return f
    p, _ = project(params, pts, S)
    d = mask_pts[:, None, :] - p[None, :, :]
    back = np.minimum(np.sqrt((d * d).sum(2).min(1)), 20.0).mean()
    return f + 0.6 * float(back)


def fit(pipes, mask, seed=1, mirrors=(False,)):
    """Coarse random search with the two-way loss, then hill climbing from the best starts.
    The diagram camera stands high on the +x / +z side and looks steeply down (read off the Track 8 picture)."""
    rng = np.random.default_rng(seed)
    dmap = distance_map(mask)
    ys, xs = np.nonzero(mask)
    mask_pts = np.stack([xs, ys], 1).astype(np.float32)[::4]
    best = None
    for mirror in mirrors:
        pts = pipe_points(pipes, mirror, per=9)
        centre = pts.mean(0)
        cands = []
        for _ in range(30000):
            prm = [rng.uniform(0, 90), rng.uniform(30, 82), rng.uniform(3, 14), centre[0] + rng.uniform(-1.5, 1.5),
                   centre[1] + rng.uniform(-1.5, 1.5), centre[2] + rng.uniform(-1.5, 1.5), rng.uniform(20, 95), 0.0]
            f = loss_forward(prm, pts, dmap)
            if f < 12.0:
                cands.append((loss_both(prm, pts, dmap, mask_pts), prm))
        cands.sort(key=lambda c: c[0])
        print('  coarse: %d candidates, best %.3f' % (len(cands), cands[0][0] if cands else -1))
        for _, prm in cands[:10]:
            prm = list(prm)
            cur = loss_both(prm, pts, dmap, mask_pts)
            scale = np.array([6.0, 4.0, 0.8, 0.3, 0.3, 0.3, 4.0, 2.0])
            for it in range(2500):
                trial = list(np.array(prm) + rng.normal(0, 1, 8) * scale * (0.6 ** (it // 300)))
                val = loss_both(trial, pts, dmap, mask_pts)
                if val < cur:
                    cur, prm = val, trial
            if best is None or cur < best[0]:
                best = (cur, prm, mirror)
        print('  mirror=%s best so far %.3f' % (mirror, best[0]))
    return best


def main(slug):
    layout = json.load(open('research/tracks/%s/layout.json' % slug, encoding='utf8'))
    pipes = layout['structure_pipes']['pipes']
    frames = rg_frames.load(slug)
    still = static_image(frames)
    Image.fromarray(still).save('work/racegow/%s_static.png' % slug)
    size = still.shape[0]
    small = np.asarray(Image.fromarray(still).resize((S, S), Image.BILINEAR))
    mask = white_mask(small)
    loss, prm, mirror = fit(pipes, mask)
    print('fit loss %.3f px at %d px, mirror=%s, params=%s' % (loss, S, mirror, [round(float(v), 3) for v in prm]))
    json.dump({'params': [float(v) for v in prm], 'mirror': bool(mirror), 'loss': loss, 'fit_size': S, 'image_size': size},
              open('work/racegow/%s_camera.json' % slug, 'w'), indent=1)
    over = Image.fromarray(still).convert('RGB')
    dr = ImageDraw.Draw(over)
    for p in pipes:
        a = np.array([int(c) for c in p[:3]], float)
        b = np.array([int(c) for c in p[4:7]], float)
        pts = np.array([a, b])
        if mirror:
            pts[:, 0] = -pts[:, 0]
        q, _ = project(prm, pts, size)
        dr.line([tuple(q[0]), tuple(q[1])], fill=(255, 40, 200), width=3)
    over.save('work/racegow/%s_fit.png' % slug)


if __name__ == '__main__':
    main(sys.argv[1])
