"""Finds which lattice edges carry a pipe in a RaceGOW diagram, using a fitted camera.
  python tools/rg_structure.py <slug> <camera_slug>
Every unit edge of the 2 x 3 x 3 cell lattice is projected into the still picture (median over the animation) and
scored by how much of it lies on white pipe pixels. Prints the edges by score; writes <slug>_structure.json/.png.
"""
import sys, json, os
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rg_frames, rg_calib

slug, cam_slug = sys.argv[1], sys.argv[2]
cam = json.load(open('work/racegow/%s_camera.json' % cam_slug))
prm, mirror = cam['params'], cam['mirror']
frames = rg_frames.load(slug)
still = rg_calib.static_image(frames)
size = still.shape[0]
scale = size / float(cam['image_size'])
mask = rg_calib.white_mask(still)
# thicken by 3 px so a slightly-off projection still lands on the pipe
m = mask.copy()
for dy in range(-3, 4):
    for dx in range(-3, 4):
        m |= np.roll(np.roll(mask, dy, 0), dx, 1)
NX, NY, NZ = 2, 3, 3
edges = []
for x in range(NX + 1):
    for y in range(NY + 1):
        for z in range(NZ + 1):
            for d in ((1, 0, 0), (0, 1, 0), (0, 0, 1)):
                b = (x + d[0], y + d[1], z + d[2])
                if b[0] <= NX and b[1] <= NY and b[2] <= NZ:
                    edges.append(((x, y, z), b))
rows = []
for a, b in edges:
    t = np.linspace(0.12, 0.88, 40)[:, None]
    pts = np.array(a, float)[None, :] * (1 - t) + np.array(b, float)[None, :] * t
    if mirror:
        pts[:, 0] = -pts[:, 0]
    q, _ = rg_calib.project(prm, pts, cam['image_size'])
    q = q * scale
    xi = np.clip(np.round(q[:, 0]).astype(int), 0, size - 1)
    yi = np.clip(np.round(q[:, 1]).astype(int), 0, size - 1)
    rows.append((float(m[yi, xi].mean()), '%d%d%d-%d%d%d' % (a + b)))
rows.sort(reverse=True)
_sp = json.load(open('research/tracks/%s/layout.json' % slug, encoding='utf8')).get('structure_pipes')
known = set(_sp.get('pipes', [])) if isinstance(_sp, dict) else set()
print(slug, 'edges by white coverage (top 30):')
for i, (score, name) in enumerate(rows[:30]):
    print('  %2d %.2f %s %s' % (i + 1, score, name, ('known' if name in known else '') if known else ''))
pipes = [name for score, name in rows if score >= 0.85]
print('edges >= 0.85:', len(pipes), ' known pipes found:', len(known & set(pipes)), 'of', len(known))
json.dump({'pipes': sorted(pipes), 'scores': rows[:40]}, open('work/racegow/%s_structure.json' % slug, 'w'), indent=1)
over = Image.fromarray(still).convert('RGB')
dr = ImageDraw.Draw(over)
for name in pipes:
    pts = np.array([[int(c) for c in name[:3]], [int(c) for c in name[4:7]]], float)
    if mirror:
        pts[:, 0] = -pts[:, 0]
    q, _ = rg_calib.project(prm, pts, cam['image_size'])
    q = q * scale
    dr.line([tuple(q[0]), tuple(q[1])], fill=(255, 40, 200), width=3)
over.save('work/racegow/%s_structure.png' % slug)
