"""Cones from a reference render (owner 2026-12-18: "for this track tho use the ref for the cone placements"): the
coloured guide dots of a MultiGP VelociDrone top-down render -> track "cones" [{"pos": [x, y, z], "id": cone}] in the
built-in track file (zone-relative positions, like items).

    python tools/ref_cones.py <research slug> <track slug> [--apply] [--debug out.png]

The image -> sheet frame mapping is a homography from the field's four boundary corners (given as image pixels with
--corners or found from the white boundary line); --sheet-corners gives the sheet point of each (top-left, top-right,
bottom-right, bottom-left in the image). Dots: small round blobs, white / red / blue / green.
"""
import json, math, os, sys
import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import make_tracks  # noqa: E402

RESEARCH = os.path.join(ROOT, 'research', 'tracks')
BUILTIN = os.path.join(ROOT, 'godot', 'racemod', 'tracks')
# Dot colour -> cone model: white path dots = orange saucers, red = pink domes, blue = cyan saucers, green (launch
# lane) = yellow domes.
CONE_OF = {'white': 'C14b', 'red': 'C14e', 'blue': 'C14c', 'green': 'C14d'}


def H_from(src, dst):
    A = []
    for (x, y), (u, v) in zip(src, dst):
        A.append([x, y, 1, 0, 0, 0, -u * x, -u * y, -u]); A.append([0, 0, 0, x, y, 1, -v * x, -v * y, -v])
    _, _, Vt = np.linalg.svd(np.array(A, float)); return Vt[-1].reshape(3, 3) / Vt[-1][-1]


def ap(H, x, y):
    p = H @ [x, y, 1]; return p[0] / p[2], p[1] / p[2]


def line_x(p, q):
    (x1, y1), (x2, y2) = p
    (x3, y3), (x4, y4) = q
    d = (x1 - x2) * (y3 - y4) - (y1 - y2) * (x3 - x4)
    a = x1 * y2 - y1 * x2
    b = x3 * y4 - y3 * x4
    return ((a * (x3 - x4) - (x1 - x2) * b) / d, (a * (y3 - y4) - (y1 - y2) * b) / d)


def field_corners(a):
    L = a.mean(axis=2); sat = a.max(axis=2) - a.min(axis=2)
    m = (L > 140) & (sat < 40)
    h, w = m.shape

    def ys(x, lo, hi):
        v = np.nonzero(m[lo:hi, x])[0]; return float(v.mean() + lo)

    def xs(y, lo, hi):
        v = np.nonzero(m[y, lo:hi])[0]; return float(v.mean() + lo)
    x1, x2 = int(w * 0.04), int(w * 0.96)
    y1, y2 = int(h * 0.07), int(h * 0.93)
    top = ((x1, ys(x1, 0, 40)), (x2, ys(x2, 0, 40)))
    bot = ((x1, ys(x1, h - 40, h)), (x2, ys(x2, h - 40, h)))
    left = ((xs(y1, 0, 45), y1), (xs(y2, 0, 45), y2))
    right = ((xs(y1, w - 45, w), y1), (xs(y2, w - 45, w), y2))
    return [line_x(top, left), line_x(top, right), line_x(bot, right), line_x(bot, left)]


def blobs(mask, min_px=6, max_px=90, grass=None):
    from collections import deque
    seen = np.zeros_like(mask)
    out = []
    ys, xs = np.nonzero(mask)
    for y0, x0 in zip(ys, xs):
        if seen[y0, x0]:
            continue
        q = deque([(y0, x0)]); seen[y0, x0] = True; pts = []
        while q:
            y, x = q.popleft(); pts.append((y, x))
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    yy, xx = y + dy, x + dx
                    if 0 <= yy < mask.shape[0] and 0 <= xx < mask.shape[1] and mask[yy, xx] and not seen[yy, xx]:
                        seen[yy, xx] = True; q.append((yy, xx))
        if min_px <= len(pts) <= max_px:
            p = np.array(pts, float)
            cy_, cx_ = p[:, 0].mean(), p[:, 1].mean()
            # A guide dot lies on grass: the ring 7-9 px round it is grass coloured (no gate print, logo or line).
            if grass is not None:
                ring = [(int(round(cy_ + r * math.sin(t))), int(round(cx_ + r * math.cos(t)))) for r in (7, 9) for t in np.linspace(0, 2 * math.pi, 16, endpoint=False)]
                ok = sum(1 for yy, xx in ring if 0 <= yy < grass.shape[0] and 0 <= xx < grass.shape[1] and grass[yy, xx])
                if ok < len(ring) * 0.7:
                    continue
            hgt = p[:, 0].max() - p[:, 0].min() + 1; wid = p[:, 1].max() - p[:, 1].min() + 1
            if 0.5 < wid / hgt < 2.0 and max(wid, hgt) <= 12:
                out.append((p[:, 1].mean(), p[:, 0].mean(), len(pts)))
    return out


def dots(a):
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    L = a.mean(axis=2); sat = a.max(axis=2) - a.min(axis=2)
    grass = ((g > r) & (g > b) & (L < 120)) | ((r > 140) & (g > 140) & (b < 120))
    masks = {
        'white': (L > 150) & (sat < 50),
        'red': (r > 150) & (g < 90) & (b < 90),
        'blue': (b > 150) & (r < 90) & (g < 140),
        'green': (g > 150) & (r < 120) & (b < 120),
    }
    out = []
    for name, m in masks.items():
        for x, y, n in blobs(m, grass=grass):
            out.append((name, x, y, n))
    return out


def main():
    args = [x for x in sys.argv[1:] if not x.startswith('--')]
    rslug, tslug = args[0], args[1]
    folder = os.path.join(RESEARCH, rslug)
    layout = json.load(open(os.path.join(folder, 'layout.json'), encoding='utf8'))
    img = 'Ursa.png' if os.path.exists(os.path.join(folder, 'Ursa.png')) else sorted(f for f in os.listdir(folder) if f.endswith('.png'))[0]
    if '--image' in sys.argv:
        img = sys.argv[sys.argv.index('--image') + 1]
    im = Image.open(os.path.join(folder, img)).convert('RGB')
    a = np.asarray(im).astype(int)
    corners = field_corners(a)
    W, Hh = layout['field_size']
    sheet = json.loads(sys.argv[sys.argv.index('--sheet-corners') + 1]) if '--sheet-corners' in sys.argv \
        else [[W, 0], [0, 0], [0, Hh], [W, Hh]]
    H = H_from(corners, sheet)            # image -> sheet
    Hi = np.linalg.inv(H)
    found = dots(a)
    # Inside the field only, away from its boundary line.
    keep = []
    for name, x, y, n in found:
        sx, sy = ap(H, x, y)
        if 1.0 < sx < W - 1.0 and 1.0 < sy < Hh - 1.0:
            keep.append((name, x, y, sx, sy))
    table = json.load(open(os.path.join(ROOT, 'tools', 'track_table.json'), encoding='utf8'))
    spec = next(s for s in table if s['slug'] == rslug)
    place, _ = make_tracks.sheet_place(spec, layout)
    # Optional warp (research/<slug>/cone_warp.json): the render's course can stand a few feet off the survey the
    # track is built from; each cone moves with the gates near it (inverse-distance weights of the gate offsets).
    warp = []
    wpath = os.path.join(folder, 'cone_warp.json')
    if os.path.exists(wpath) and '--no-warp' not in sys.argv:
        for pr in json.load(open(wpath, encoding='utf8'))['pairs']:
            gx, gy = ap(H, pr['image'][0], pr['image'][1])          # where the render's gate stands, on the sheet
            warp.append((gx, gy, pr['sheet'][0] - gx, pr['sheet'][1] - gy))
    def warped(sx, sy):
        if not warp:
            return sx, sy
        wsum = dx = dy = 0.0
        for gx, gy, ox, oy in warp:
            w = 1.0 / max((sx - gx) ** 2 + (sy - gy) ** 2, 1.0)
            wsum += w
            dx += w * ox
            dy += w * oy
        return sx + dx / wsum, sy + dy / wsum
    if warp:
        print('warp offsets (ft):', [(round(o[2], 1), round(o[3], 1)) for o in warp])
    cones = []
    for name, x, y, sx, sy in keep:
        sx, sy = warped(sx, sy)
        e, nn = place(sx, sy)
        cones.append({'pos': [round(e, 3), 0.0, round(-nn, 3)], 'id': CONE_OF[name]})
    counts = {}
    for c in keep:
        counts[c[0]] = counts.get(c[0], 0) + 1
    print('corners', [tuple(round(v, 1) for v in c) for c in corners], 'dots', counts)
    if '--debug' in sys.argv:
        out = sys.argv[sys.argv.index('--debug') + 1]
        d = ImageDraw.Draw(im)
        for name, x, y, sx, sy in keep:
            d.ellipse((x - 6, y - 6, x + 6, y + 6), outline=(255, 0, 255))
        for e in layout['elements']:
            if e.get('x') is None:
                continue
            u, v = ap(Hi, e['x'], e['y'])
            d.rectangle((u - 5, v - 5, u + 5, v + 5), outline=(0, 255, 255), width=2)
            d.text((u + 6, v - 6), str(e.get('n') or e.get('type', '')[:4]), fill=(0, 255, 255))
        im.save(out)
    if '--apply' in sys.argv:
        path = os.path.join(BUILTIN, tslug + '.json')
        t = json.load(open(path, encoding='utf8'))
        t['cones'] = cones
        json.dump(t, open(path, 'w', encoding='utf8'), indent='\t')
        own = os.path.join(folder, 'ref_cones.json')
        json.dump({'cones': cones, 'image': img}, open(own, 'w', encoding='utf8'), indent=1)
        print('wrote %d cones into %s and %s' % (len(cones), os.path.basename(path), own))


if __name__ == '__main__':
    main()
