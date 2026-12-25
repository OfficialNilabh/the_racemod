"""Racing line drawn in a raster reference (MultiGP VelociDrone renders: a thin yellow line) -> ordered polyline in the
layout's sheet frame, written to research/tracks/<slug>/ref_line.json (see ref_lines.py).

The image -> sheet transform is a homography fitted to the element pixel positions noted in layout.json ("px u,v"),
dropping stale notes until the rest agree within a few pixels. The yellow pixels are thinned to a one-pixel skeleton
and walked from the start pad, straight on through crossings, jumping short gaps (gates, guide dots and logos hide the
line) towards where it was heading.
usage: ref_raster.py <slug> [image] [--debug out.png]"""
import json, math, os, re, sys
import numpy as np
from PIL import Image, ImageFilter, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RESEARCH = os.path.join(ROOT, 'research', 'tracks')


def H_from(src, dst):
    A = []
    for (x, y), (u, v) in zip(src, dst):
        A.append([x, y, 1, 0, 0, 0, -u * x, -u * y, -u]); A.append([0, 0, 0, x, y, 1, -v * x, -v * y, -v])
    _, _, Vt = np.linalg.svd(np.array(A, float)); return Vt[-1].reshape(3, 3) / Vt[-1][-1]


def ap(H, x, y):
    p = H @ [x, y, 1]; return p[0] / p[2], p[1] / p[2]


def fit_h(layout):
    P, Q = [], []
    for e in layout['elements']:
        m = re.findall(r'px (\d+(?:\.\d+)?),\s*(\d+(?:\.\d+)?)', e.get('notes') or '')
        if m and e.get('x') is not None:
            P.append((e['x'], e['y'])); Q.append(tuple(map(float, m[-1])))
    while True:
        H = H_from(P, Q)
        res = [math.dist(ap(H, *p), q) for p, q in zip(P, Q)]
        worst = max(range(len(res)), key=lambda i: res[i])
        if res[worst] < 6.0 or len(P) <= 6:
            return H, len(P), max(res)
        del P[worst], Q[worst]


def yellow(im, thr=18):
    a = np.asarray(im).astype(int)
    med = np.asarray(im.filter(ImageFilter.MedianFilter(7))).astype(int)
    d = a - med
    return (d[..., 0] > thr) & (d[..., 1] > thr) & (d[..., 2] < d[..., 0] - 5) & (a[..., 2] < 180) & (a[..., 0] > 150) & (a[..., 1] > 150)


def ridge(im, thr=13.0):
    """Thin bright line (1-2 px, any hue): brighter than both sides 2 px away across it, steady along it."""
    a = np.asarray(im).astype(float)
    L = a.mean(axis=2)
    sat = a.max(axis=2) - a.min(axis=2)
    def sh(img, dx, dy):
        return np.roll(np.roll(img, dy, 0), dx, 1)
    best = np.zeros_like(L)
    for (nx, ny), (tx, ty) in (((1, 0), (0, 1)), ((0, 1), (1, 0)), ((1, 1), (1, -1)), ((1, -1), (1, 1))):
        k = 2 if nx == 0 or ny == 0 else 1
        side = np.minimum(L - sh(L, nx * k, ny * k), L - sh(L, -nx * k, -ny * k))
        side2 = np.minimum(L - sh(L, nx * (k + 1), ny * (k + 1)), L - sh(L, -nx * (k + 1), -ny * (k + 1)))
        r = np.maximum(side, side2)
        # averaged along the line direction (+-2 px)
        r = (r + sh(r, tx, ty) + sh(r, -tx, -ty) + sh(r, 2 * tx, 2 * ty) + sh(r, -2 * tx, -2 * ty)) / 5.0
        best = np.maximum(best, r)
    colour = grow(sat > 130, 3)         # logos, coloured guide dots (grass itself is ~90)
    return (best > thr) & (L < 235) & ~colour


def drop_specks(sk, min_px=30):
    ys, xs = np.nonzero(sk)
    left = set(zip(xs.tolist(), ys.tolist()))
    out = np.zeros_like(sk)
    while left:
        seed = left.pop()
        comp = [seed]; stack = [seed]
        while stack:
            x, y = stack.pop()
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    q = (x + dx, y + dy)
                    if q in left:
                        left.discard(q); comp.append(q); stack.append(q)
        if len(comp) >= min_px:
            for x, y in comp:
                out[y, x] = True
    return out


def thin(m):
    """Zhang-Suen thinning (numpy)."""
    m = m.copy().astype(np.uint8)
    m[0, :] = m[-1, :] = 0; m[:, 0] = m[:, -1] = 0
    while True:
        changed = False
        for step in (0, 1):
            P2 = np.roll(m, 1, 0); P3 = np.roll(np.roll(m, 1, 0), -1, 1); P4 = np.roll(m, -1, 1); P5 = np.roll(np.roll(m, -1, 0), -1, 1)
            P6 = np.roll(m, -1, 0); P7 = np.roll(np.roll(m, -1, 0), 1, 1); P8 = np.roll(m, 1, 1); P9 = np.roll(np.roll(m, 1, 0), 1, 1)
            nb = [P2, P3, P4, P5, P6, P7, P8, P9]
            B = sum(nb)
            A = sum(((nb[i] == 0) & (nb[(i + 1) % 8] == 1)).astype(np.uint8) for i in range(8))
            if step == 0:
                c = (P2 * P4 * P6 == 0) & (P4 * P6 * P8 == 0)
            else:
                c = (P2 * P4 * P8 == 0) & (P2 * P6 * P8 == 0)
            rm = (m == 1) & (B >= 2) & (B <= 6) & (A == 1) & c
            if rm.any():
                m[rm] = 0; changed = True
        if not changed:
            return m.astype(bool)


def grow(m, r):
    out = m.copy()
    for _ in range(r):
        o = out.copy()
        o[1:, :] |= out[:-1, :]; o[:-1, :] |= out[1:, :]; o[:, 1:] |= out[:, :-1]; o[:, :-1] |= out[:, 1:]
        out = o
    return out


def trace(sk, start, head0=None, gap=110, max_len=200000, route=None):
    """route: [(u, v, reach_px)] the elements in flight order: the walk counts those it passes (returned as
    path.passed) and, jumping a gap, leans towards the next one."""
    H, W = sk.shape
    ys, xs = np.nonzero(sk)
    pts = set(zip(xs.tolist(), ys.tolist()))
    arr = np.array(list(pts), float)
    # start: skeleton pixel nearest the start pad
    i0 = int(np.argmin(((arr - start) ** 2).sum(1)))
    cur = tuple(map(int, arr[i0]))
    path = [cur]
    visits = {cur: 1}
    recent = [cur]
    nxt = 0
    for _ in range(max_len):
        if route and nxt < len(route) and math.dist(cur, route[nxt][:2]) < route[nxt][2]:
            nxt += 1
        # heading over the last ~8 px
        k = max(0, len(path) - 8)
        h = np.array(path[-1], float) - np.array(path[k], float)
        hn = np.linalg.norm(h)
        h = h / hn if hn > 3 else head0
        best, bc = None, 1e9
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                q = (cur[0] + dx, cur[1] + dy)
                if q == cur or q not in pts or q in recent[-12:]:
                    continue
                v = np.array([dx, dy], float); v /= np.linalg.norm(v)
                cost = (0.0 if h is None else (1.0 - v @ h)) + 0.8 * visits.get(q, 0)
                if h is not None and v @ h < -0.2:
                    continue
                if cost < bc:
                    bc, best = cost, q
        if best is None or (h is not None and bc > 1.2):
            # gap: nearest skeleton pixel ahead within reach, not just walked
            if h is None:
                break
            d = arr - np.array(cur, float)
            dist = np.sqrt((d ** 2).sum(1))
            ok = (dist > 1.5) & (dist < gap)
            with np.errstate(invalid='ignore', divide='ignore'):
                cosang = (d @ h) / np.maximum(dist, 1e-6)
            ok &= cosang > np.where(dist < 20, 0.6, np.where(dist < 60, 0.8, 0.9))
            cand = np.nonzero(ok)[0]
            cand = [c for c in cand if tuple(map(int, arr[c])) not in recent[-40:]]
            if not cand and route and nxt < len(route) and math.dist(cur, route[nxt][:2]) < 110:
                # hidden under the next gate: pick the line up just beyond it, on the far side
                g = np.array(route[nxt][:2], float)
                through = g - np.array(cur, float)
                dg = arr - g
                dd = np.sqrt((dg ** 2).sum(1))
                far = (dg @ through) > 0
                cand = [c for c in np.nonzero(far & (dd > 6) & (dd < 70))[0] if tuple(map(int, arr[c])) not in recent[-40:] and visits.get(tuple(map(int, arr[c])), 0) == 0]
                if cand:
                    best = tuple(map(int, arr[min(cand, key=lambda c: dd[c])]))
                    nxt += 1
                    cur = best
                    path.append(cur); visits[cur] = 1; recent.append(cur)
                    continue
            if not cand:
                break
            score = [dist[c] * (2.0 - cosang[c]) + 6.0 * visits.get(tuple(map(int, arr[c])), 0) for c in cand]
            if route and nxt < len(route):
                g = np.array(route[nxt][:2], float)
                here = math.dist(cur, g)
                score = [sc - 0.8 * max(0.0, here - math.dist(arr[c], g)) for sc, c in zip(score, cand)]
            best = tuple(map(int, arr[cand[int(np.argmin(score))]]))
        cur = best
        path.append(cur)
        visits[cur] = visits.get(cur, 0) + 1
        recent.append(cur)
        if len(recent) > 60:
            recent.pop(0)
        if visits[cur] > 3:
            break
    return Path(path, nxt)


class Path(list):
    def __init__(self, pts, passed):
        super().__init__(pts)
        self.passed = passed


def smooth(path, win=4):
    a = np.array(path, float)
    out = a.copy()
    for i in range(len(a)):
        out[i] = a[max(0, i - win):i + win + 1].mean(0)
    return out


def snap(slug, img=None, reach_m=2.5):
    """Ordered reference by snapping: the guide's own lap (in-game dump) walked in order, each sample moved onto the
    nearest drawn-line pixel heading the same way within reach_m; where none is that close the guide's own point stays.
    A render shows the 3D line from above (a vertical loop looks like a flat oval), so the drawing is only trusted
    where it runs close to the guide's line - in practice round flags and through turns."""
    sys.path.insert(0, os.path.join(ROOT, 'tools'))
    import make_tracks
    folder = os.path.join(RESEARCH, slug)
    layout = json.load(open(os.path.join(folder, 'layout.json'), encoding='utf8'))
    spec = next(t for t in make_tracks.TRACKS if t['slug'] == slug)
    place, unplace = make_tracks.sheet_place(spec, layout)
    if img is None:
        img = [f for f in os.listdir(folder) if f.lower().endswith('.png') and not f.startswith('_')][0]
    im = Image.open(os.path.join(folder, img)).convert('RGB')
    sk, H, n, res = skeleton(layout, im)
    Hi = np.linalg.inv(H)
    ys, xs = np.nonzero(sk)
    def to_world(u, v):
        x, y = ap(Hi, u, v)
        e, nn = place(x, y)
        return np.array([e, -nn])
    W = []
    D = []
    for u, v in zip(xs.tolist(), ys.tolist()):
        w = sk[max(v - 4, 0):v + 5, max(u - 4, 0):u + 5]
        wy, wx = np.nonzero(w)
        if len(wx) < 4:
            continue
        c = np.c_[wx, wy] - np.c_[wx, wy].mean(0)
        ev = np.linalg.eigh(c.T @ c)[1][:, -1]
        p0 = to_world(u, v)
        p1 = to_world(u + ev[0] * 3, v + ev[1] * 3)
        dd = p1 - p0
        W.append(p0); D.append(dd / max(np.linalg.norm(dd), 1e-9))
    W = np.array(W); D = np.array(D)
    dump = json.load(open(os.path.join(ROOT, 'test', 'audit', 'builtin_%s.json' % slug), encoding='utf8'))
    T = json.load(open(os.path.join(ROOT, 'godot', 'racemod', 'tracks', '%s.json' % slug), encoding='utf8'))
    c = np.array([dump['items'][0]['pos'][0] - T['items'][0]['pos'][0], dump['items'][0]['pos'][2] - T['items'][0]['pos'][2]])
    line = np.array([[p[0], p[2]] for p in dump['line']]) - c
    # resample to ~0.25 m
    keep = [0]
    for i in range(1, len(line)):
        if np.linalg.norm(line[i] - line[keep[-1]]) >= 0.25:
            keep.append(i)
    line = line[keep]
    out = line.copy()
    hit = np.zeros(len(line), bool)
    for i in range(len(line)):
        t = line[(i + 1) % len(line)] - line[i - 1]
        t /= max(np.linalg.norm(t), 1e-9)
        d = np.sqrt(((W - line[i]) ** 2).sum(1))
        ok = (d < reach_m) & (np.abs(D @ t) > 0.85)
        if ok.any():
            j = np.nonzero(ok)[0][np.argmin(d[ok])]
            out[i] = W[j]; hit[i] = True
    # smooth the snapped run (the skeleton wobbles by a pixel)
    sm = out.copy()
    for i in range(len(out)):
        if hit[i]:
            idx = [k % len(out) for k in range(i - 3, i + 4) if hit[k % len(out)]]
            sm[i] = out[idx].mean(0)
    sheet = [unplace(p[0], -p[1]) for p in sm]
    res_out = {'kind': 'snapped', 'source': 'line traced in %s (homography from %d noted element positions, max residual %.1f px), '
               'snapped onto the guide lap within %.1f m' % (img, n, res, reach_m),
               'lines': [[[round(q[0], 3), round(q[1], 3)] for q in sheet] + [[round(sheet[0][0], 3), round(sheet[0][1], 3)]]]}
    json.dump(res_out, open(os.path.join(folder, 'ref_line.json'), 'w'))
    print('%-34s snapped %d of %d lap samples (%.0f%%), %d skeleton px' % (slug, hit.sum(), len(hit), 100.0 * hit.sum() / len(hit), len(W)))


def skeleton(layout, im):
    H, n, res = fit_h(layout)
    m = ridge(im, float(sys.argv[sys.argv.index('--thr') + 1]) if '--thr' in sys.argv else 13.0)
    W, Hh = layout['field_size']
    quad = [ap(H, x, y) for x, y in ((-8, -8), (W + 8, -8), (W + 8, Hh + 8), (-8, Hh + 8))]
    mask_img = Image.new('L', im.size, 0); ImageDraw.Draw(mask_img).polygon(quad, fill=1)
    m &= np.asarray(mask_img).astype(bool)
    edge = [ap(H, x, y) for x, y in ((0, 0), (W, 0), (W, Hh), (0, Hh), (0, 0))]
    sk = drop_specks(thin(grow(m, 1)))
    ys, xs = np.nonzero(sk)
    edges = [(np.array(edge[i], float), np.array(edge[i + 1], float)) for i in range(4)]
    for (x, y) in np.c_[xs, ys]:
        for a, b in edges:
            t = b - a; t /= np.linalg.norm(t)
            rel = np.array([x, y], float) - a
            if abs(rel[0] * t[1] - rel[1] * t[0]) > 14:
                continue
            w = sk[max(int(y) - 4, 0):int(y) + 5, max(int(x) - 4, 0):int(x) + 5]
            wy, wx = np.nonzero(w)
            if len(wx) < 4:
                continue
            cc = np.c_[wx, wy] - np.c_[wx, wy].mean(0)
            ev = np.linalg.eigh(cc.T @ cc)[1][:, -1]
            if abs(ev @ t) > 0.95:
                sk[int(y), int(x)] = False
                break
    return drop_specks(sk), H, n, res


def main():
    if '--snap' in sys.argv:
        args = [a for a in sys.argv[1:] if not a.startswith('--')]
        snap(args[0], args[1] if len(args) > 1 else None)
        return
    slug = sys.argv[1]
    folder = os.path.join(RESEARCH, slug)
    layout = json.load(open(os.path.join(folder, 'layout.json'), encoding='utf8'))
    img = sys.argv[2] if len(sys.argv) > 2 and not sys.argv[2].startswith('--') else None
    if img is None:
        cands = [f for f in os.listdir(folder) if f.lower().endswith('.png') and not f.startswith('_')]
        img = cands[0]
    im = Image.open(os.path.join(folder, img)).convert('RGB')
    H, n, res = fit_h(layout)
    Hi = np.linalg.inv(H)
    m = ridge(im, float(sys.argv[sys.argv.index('--thr') + 1]) if '--thr' in sys.argv else 13.0)
    # inside the field (its rectangle in the image, a little grown)
    W, Hh = layout['field_size']
    quad = [ap(H, x, y) for x, y in ((-8, -8), (W + 8, -8), (W + 8, Hh + 8), (-8, Hh + 8))]
    mask_img = Image.new('L', im.size, 0); ImageDraw.Draw(mask_img).polygon(quad, fill=1)
    m &= np.asarray(mask_img).astype(bool)
    # the field's own boundary lines
    band = Image.new('L', im.size, 0)
    edge = [ap(H, x, y) for x, y in ((0, 0), (W, 0), (W, Hh), (0, Hh), (0, 0))]
    ImageDraw.Draw(band).line(edge, fill=1, width=4)
    m &= ~np.asarray(band).astype(bool)
    sk = drop_specks(thin(grow(m, int(sys.argv[sys.argv.index('--grow') + 1]) if '--grow' in sys.argv else 1)))
    # The field boundary lines: skeleton within 14 px of an edge and running along it (local direction over 9 px).
    ys, xs = np.nonzero(sk)
    P = np.c_[xs, ys].astype(float)
    edges = [(np.array(edge[i], float), np.array(edge[i + 1], float)) for i in range(4)]
    for (x, y) in P:
        for a, b in edges:
            t = b - a; tl = np.linalg.norm(t); t /= tl
            rel = np.array([x, y]) - a
            if abs(rel[0] * t[1] - rel[1] * t[0]) > 14:
                continue
            w = sk[max(int(y) - 4, 0):int(y) + 5, max(int(x) - 4, 0):int(x) + 5]
            wy, wx = np.nonzero(w)
            if len(wx) < 4:
                continue
            c = np.c_[wx, wy] - np.c_[wx, wy].mean(0)
            ev = np.linalg.eigh(c.T @ c)[1][:, -1]
            if abs(ev @ t) > 0.95:
                sk[int(y), int(x)] = False
                break
    # The gates' own frames (bright edges): masked; the walk jumps through each gate to the line beyond it.
    unit_m = 0.3048 if layout.get('units', 'ft') == 'ft' else 1.0
    gm = Image.new('L', im.size, 0)
    gdr = ImageDraw.Draw(gm)
    for e in layout['elements']:
        if e.get('x') is None or e['type'] in ('flag', 'launch', 'cone'):
            continue
        u, v = ap(H, e['x'], e['y'])
        u2, v2 = ap(H, e['x'] + 1.0 / unit_m, e['y'])
        r = 1.3 * math.dist((u, v), (u2, v2))         # 1.3 m round the gate's centre
        gdr.ellipse([u - r, v - r, u + r, v + r], fill=1)
    sk &= ~np.asarray(gm).astype(bool)
    sk = drop_specks(sk)
    launch = next((e for e in layout['elements'] if e['type'] == 'launch'), None)
    start = np.array(ap(H, launch['x'], launch['y']) if launch else ap(H, *next((e['x'], e['y']) for e in layout['elements'] if e.get('n') == 1)))
    head0 = None
    if launch and launch.get('heading_deg') is not None:
        hr = math.radians(launch['heading_deg'])
        q = np.array(ap(H, launch['x'] + math.cos(hr) * 3, launch['y'] + math.sin(hr) * 3)) - start
        head0 = q / np.linalg.norm(q)
        start = start + head0 * 18.0       # just off the pad, on the line leaving it
    # The elements in flight order (gates by their opening, flags a little wider), from the first after the pad.
    route = []
    for e in sorted([e for e in layout['elements'] if e.get('n') is not None and e.get('x') is not None], key=lambda e: e['n']):
        u, v = ap(H, e['x'], e['y'])
        u2, v2 = ap(H, e['x'] + 1.0 / unit_m, e['y'])
        px_m = math.dist((u, v), (u2, v2))
        route.append((u, v, 40.0 if e['type'] == 'flag' else 1.3 * px_m + 14.0))
    # The line leaving the pad: of the skeleton pixels near it, the start whose whole walk passes most elements in
    # order (then the longest).
    ys, xs = np.nonzero(sk)
    near = [(x, y) for x, y in zip(xs.tolist(), ys.tolist()) if math.dist((x, y), start) < 50]
    path, key = None, None
    for c in near[::3]:
        for hd in ([head0] if head0 is not None else []) + [None]:
            t = trace(sk, np.array(c, float), hd, route=route)
            k = (t.passed, len(t))
            if key is None or k > key:
                key, path = k, t
    print('  walk passes %d of %d elements in order' % (path.passed, len(route)))
    sm = smooth(path)
    sheet = [ap(Hi, u, v) for u, v in sm[::2]]
    length = sum(math.dist(a, b) for a, b in zip(sheet, sheet[1:]))
    out = {'kind': 'raster', 'source': 'yellow racing line traced from %s (homography from %d noted element positions, max residual %.1f px)' % (img, n, res),
           'lines': [[[round(p[0], 3), round(p[1], 3)] for p in sheet]]}
    json.dump(out, open(os.path.join(folder, 'ref_line.json'), 'w'))
    unit = 'ft' if layout.get('units', 'ft') == 'ft' else 'm'
    print('%-34s %5d px traced, %.0f %s, H from %d pts (res %.1f px)' % (slug, len(path), length, unit, n, res))
    if '--debug' in sys.argv:
        dbg = sys.argv[sys.argv.index('--debug') + 1]
        o = (np.asarray(im) * 0.4).astype(np.uint8)
        o[sk] = [200, 190, 0]
        d = Image.fromarray(o); dr = ImageDraw.Draw(d)
        for i in range(1, len(sm)):
            t = i / len(sm)
            dr.line([tuple(sm[i - 1]), tuple(sm[i])], fill=(int(255 * (1 - t)), int(255 * t), 255), width=2)
        for e in layout['elements']:
            if e.get('x') is None:
                continue
            u, v = ap(H, e['x'], e['y'])
            dr.ellipse([u - 4, v - 4, u + 4, v + 4], outline=(255, 255, 255)); dr.text((u + 5, v - 5), str(e.get('n')), fill=(255, 255, 255))
        d.save(dbg)


if __name__ == '__main__':
    main()
