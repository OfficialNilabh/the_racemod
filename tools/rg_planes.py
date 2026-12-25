"""Reads the flight sequence of a RaceGOW animated diagram.

  python tools/rg_planes.py <slug> [camera_slug]

The animation highlights, one after another, the plane to fly through next (green rectangle). With the fitted
camera (rg_calib.py; all RaceGOW 5 diagrams use the same scene camera, so one fit serves) every highlight is
matched to the lattice-aligned rectangle whose projection covers it best. The direction through each plane comes
from the order itself: from the previous plane's centre towards the next one's.
Writes work/racegow/<slug>_planes.json and a check sheet <slug>_planes.jpg (source frame with the matched
rectangle drawn on it, one tile per plane).
"""
import sys, json, os, math
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rg_frames, rg_calib

W = 160            # matching resolution


def green_mask(frame):
    r, g, b = [frame[..., k].astype(int) for k in range(3)]
    return (g > 70) & (g > r * 1.5) & (g > b * 1.5)


def red_mask(frame):
    r, g, b = [frame[..., k].astype(int) for k in range(3)]
    return (r > 140) & (r > g * 1.7) & (r > b * 1.7)


def red_flow(frames, first, last):
    """Mean screen motion of the red arrow over a run of frames: head (newly lit pixels) minus tail (pixels that
    went dark), as a 2D vector in pixels. None when the arrow hardly moves."""
    total = np.zeros(2)
    count = 0
    prev = red_mask(frames[max(first - 1, 0)])
    for i in range(max(first, 1), last + 1):
        cur = red_mask(frames[i])
        new, gone = cur & ~prev, prev & ~cur
        if new.sum() > 30 and gone.sum() > 30:
            ny, nx = np.nonzero(new)
            gy, gx = np.nonzero(gone)
            total += np.array([nx.mean() - gx.mean(), ny.mean() - gy.mean()])
            count += 1
        prev = cur
    return total / count if count else None


def runs_of(frames):
    """Groups consecutive frames that show the same highlight. Returns [(first, last, best_frame, mask_small)]."""
    small = []
    for f in frames:
        m = green_mask(f)
        small.append(np.asarray(Image.fromarray((m * 255).astype(np.uint8)).resize((W, W), Image.BILINEAR)) > 100)
    small = np.array(small)
    area = small.reshape(len(small), -1).sum(1)
    runs, start = [], 0
    for i in range(1, len(small) + 1):
        same = False
        if i < len(small):
            a, b = small[i - 1], small[i]
            union = (a | b).sum()
            same = union > 0 and (a & b).sum() / union > 0.45
            # a fade out followed by a fade in of a different plane also changes the bounding shape
        if not same:
            seg = range(start, i)
            best = max(seg, key=lambda k: area[k])
            if area[best] > 25:
                runs.append((start, i - 1, best, small[best]))
            start = i
    # merge neighbours that are the same plane split by a flicker
    merged = []
    for r in runs:
        if merged:
            a, b = merged[-1][3], r[3]
            if (a & b).sum() / max((a | b).sum(), 1) > 0.7:
                best = merged[-1] if merged[-1][3].sum() >= r[3].sum() else r
                merged[-1] = (merged[-1][0], r[1], best[2], best[3])
                continue
        merged.append(r)
    return merged


def candidates(lo=(-2, 0, -2), hi=(4, 4, 5), max_cells=4):
    """Axis-aligned lattice rectangles: (axis, level, u0, u1, v0, v1) with u, v the other two axes in x,y,z order."""
    out = []
    for axis in range(3):
        u_axis, v_axis = [k for k in range(3) if k != axis]
        for level in range(lo[axis], hi[axis] + 1):
            for u0 in range(lo[u_axis], hi[u_axis]):
                for u1 in range(u0 + 1, min(u0 + max_cells, hi[u_axis]) + 1):
                    for v0 in range(lo[v_axis], hi[v_axis]):
                        for v1 in range(v0 + 1, min(v0 + max_cells, hi[v_axis]) + 1):
                            out.append((axis, level, u0, u1, v0, v1))
    return out


def corners(c, mirror):
    axis, level, u0, u1, v0, v1 = c
    u_axis, v_axis = [k for k in range(3) if k != axis]
    pts = []
    for u, v in ((u0, v0), (u1, v0), (u1, v1), (u0, v1)):
        p = [0.0, 0.0, 0.0]
        p[axis], p[u_axis], p[v_axis] = level, u, v
        pts.append(p)
    pts = np.array(pts, float)
    if mirror:
        pts[:, 0] = -pts[:, 0]
    return pts


def pipe_set(pipes):
    """Unit lattice edges that carry a pipe, as frozensets of two nodes."""
    out = set()
    for p in pipes:
        out.add(frozenset([tuple(int(c) for c in p[:3]), tuple(int(c) for c in p[4:7])]))
    return out


def edge_share(c, pipes):
    """Share of the rectangle's outline that runs along pipes of the structure (0..1)."""
    axis, level, u0, u1, v0, v1 = c
    u_axis, v_axis = [k for k in range(3) if k != axis]

    def node(u, v):
        p = [0, 0, 0]
        p[axis], p[u_axis], p[v_axis] = level, u, v
        return tuple(p)
    edges = []
    for u in range(u0, u1):
        edges += [(node(u, v0), node(u + 1, v0)), (node(u, v1), node(u + 1, v1))]
    for v in range(v0, v1):
        edges += [(node(u0, v), node(u0, v + 1)), (node(u1, v), node(u1, v + 1))]
    return sum(1 for e in edges if frozenset(e) in pipes) / float(len(edges))


def inside(c, lo=(0, 0, 0), hi=(2, 3, 3)):
    axis, level, u0, u1, v0, v1 = c
    u_axis, v_axis = [k for k in range(3) if k != axis]
    return lo[axis] <= level <= hi[axis] and lo[u_axis] <= u0 and u1 <= hi[u_axis] and lo[v_axis] <= v0 and v1 <= hi[v_axis]


def raster(poly, size):
    img = Image.new('L', (size, size), 0)
    ImageDraw.Draw(img).polygon([tuple(p) for p in poly], fill=255)
    return np.asarray(img) > 0


def main(slug, cam_slug):
    cam = json.load(open('work/racegow/%s_camera.json' % cam_slug))
    prm, mirror = cam['params'], cam['mirror']
    frames = rg_frames.load(slug)
    size = frames.shape[1]
    runs = runs_of(frames)
    cands = candidates()
    masks, keep = [], []
    for c in cands:
        q, z = rg_calib.project(prm, corners(c, mirror), W)
        if (z <= 0.2).any():
            continue
        m = raster(q, W)
        if m.sum() < 12:
            continue
        masks.append(m.ravel())
        keep.append(c)
    masks = np.array(masks)
    areas = masks.sum(1)
    out = []
    layout = json.load(open('research/tracks/%s/layout.json' % slug, encoding='utf8'))
    pipes = pipe_set(layout.get('structure_pipes', {}).get('pipes', []))
    share = np.array([edge_share(c, pipes) for c in keep])
    within = np.array([1.0 if inside(c) else 0.0 for c in keep])
    for first, last, best, small in runs:
        g = small.ravel()
        inter = (masks & g[None, :]).sum(1)
        iou = inter / (areas + g.sum() - inter)
        # Several lattice rectangles can project onto nearly the same quad. Among those that cover the highlight
        # about equally well, the real one is framed by pipes and lies inside the structure's box.
        score = iou + 0.12 * share + 0.05 * within
        order = np.argsort(-score)[:4]
        c = keep[order[0]]
        pts = corners(c, False)                       # lattice coordinates, never mirrored
        out.append({'frames': [int(first), int(last)], 'frame': int(best), 'axis': 'xyz'[c[0]], 'rect': [int(v) for v in c],
                    'corners': pts.tolist(), 'centre': pts.mean(0).tolist(), 'iou': round(float(iou[order[0]]), 3),
                    'pipes': round(float(share[order[0]]), 2), 'inside': bool(within[order[0]]),
                    'second': {'rect': [int(v) for v in keep[order[1]]], 'iou': round(float(iou[order[1]]), 3), 'pipes': round(float(share[order[1]]), 2)}})
    # The animation loops: its last highlight is the first plane coming up again, not another pass.
    if len(out) > 2 and out[-1]['rect'] == out[0]['rect']:
        out[0]['frames_at_end'] = out[-1]['frames']
        out.pop()
    # direction through each plane: along previous centre -> next centre
    n = len(out)
    for i, p in enumerate(out):
        axis = 'xyz'.index(p['axis'])
        sign = 0.0
        for span in (1, 2, 3):
            a = np.array(out[(i - span) % n]['centre'])
            b = np.array(out[(i + span) % n]['centre'])
            if abs(b[axis] - a[axis]) > 0.2:
                sign = 1.0 if b[axis] > a[axis] else -1.0
                p['direction_from'] = span
                break
        # Second opinion from the picture itself: the red arrow's motion on screen against the plane's normal.
        # The highlight jumps to the next plane as the arrow goes through this one, so the last frames of the
        # run are the crossing itself: use those, and fall back to the whole run when the arrow is not moving.
        last = p['frames'][1]
        flow = red_flow(frames, max(p['frames'][0], last - 3), min(last + 1, len(frames) - 1))
        if flow is None or np.linalg.norm(flow) <= 1.0:
            flow = red_flow(frames, p['frames'][0], last)
        p['by_order'] = sign
        p['by_arrow'] = 0.0
        if flow is not None and np.linalg.norm(flow) > 1.0:
            c0 = np.array(p['centre'])
            ends = np.array([c0, c0 + np.eye(3)[axis]])
            if mirror:
                ends[:, 0] = -ends[:, 0]
            e, _ = rg_calib.project(prm, ends, size)
            n2 = e[1] - e[0]
            cosine = float(np.dot(flow, n2) / (np.linalg.norm(flow) * np.linalg.norm(n2) + 1e-9))
            p['arrow_cos'] = round(cosine, 2)
            if abs(cosine) > 0.3:
                p['by_arrow'] = 1.0 if cosine > 0 else -1.0
        if p['by_arrow'] != 0.0:
            sign = p['by_arrow']
        normal = [0.0, 0.0, 0.0]
        normal[axis] = sign
        p['normal'] = normal
        p['agree'] = p['by_arrow'] == 0.0 or p['by_order'] == 0.0 or p['by_arrow'] == p['by_order']
    json.dump({'slug': slug, 'camera': cam_slug, 'planes': out}, open('work/racegow/%s_planes.json' % slug, 'w'), indent=1)

    tile = 256
    cols = 6
    sheet = Image.new('RGB', (cols * tile, ((n + cols - 1) // cols) * tile), (0, 0, 0))
    for i, p in enumerate(out):
        im = Image.fromarray(frames[p['frame']]).convert('RGB')
        dr = ImageDraw.Draw(im)
        q, _ = rg_calib.project(prm, corners(tuple(p['rect']), mirror), size)
        dr.line([tuple(v) for v in q] + [tuple(q[0])], fill=(255, 255, 0), width=5)
        # arrow along the direction of flight
        c0 = np.array(p['centre'])
        nrm = np.array(p['normal'])
        ends = np.array([c0 - nrm * 0.6, c0 + nrm * 0.6])
        if mirror:
            ends[:, 0] = -ends[:, 0]
        e, _ = rg_calib.project(prm, ends, size)
        dr.line([tuple(e[0]), tuple(e[1])], fill=(0, 200, 255), width=6)
        dr.ellipse([e[1][0] - 12, e[1][1] - 12, e[1][0] + 12, e[1][1] + 12], fill=(0, 200, 255))
        im = im.resize((tile, tile), Image.BILINEAR)
        ImageDraw.Draw(im).text((4, 2), '#%d f%d %s iou %.2f' % (i + 1, p['frame'], p['rect'], p['iou']), fill=(255, 255, 0))
        sheet.paste(im, ((i % cols) * tile, (i // cols) * tile))
    sheet.save('work/racegow/%s_planes.jpg' % slug, quality=88)
    print(slug, 'planes:', n)
    for i, p in enumerate(out):
        print('  %2d f%3d-%3d %s=%2d  %d..%d x %d..%d  iou %.2f pipes %.2f %s | 2nd %s iou %.2f pipes %.2f | n=%s' % (i + 1, p['frames'][0], p['frames'][1], p['axis'], p['rect'][1], p['rect'][2], p['rect'][3], p['rect'][4], p['rect'][5], p['iou'], p['pipes'], 'in ' if p['inside'] else 'OUT', p['second']['rect'], p['second']['iou'], p['second']['pipes'], str(p['normal']) + ('' if p['agree'] else '  <-- order says %+d, arrow %+d (cos %s)' % (p['by_order'], p['by_arrow'], p.get('arrow_cos'))) + ('' if p['by_arrow'] else '  (arrow unclear, from order)')))


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else sys.argv[1])
