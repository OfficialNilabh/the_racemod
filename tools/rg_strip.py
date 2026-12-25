"""Check sheet for chosen planes of a RaceGOW sequence: python tools/rg_strip.py <slug> <plane numbers...>
One row per plane: frames at the start, middle and end of its highlight and just after, with the matched rectangle."""
import sys, json, os
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rg_frames, rg_calib, rg_planes
slug = sys.argv[1]
picks = [int(v) for v in sys.argv[2:]]
data = json.load(open('work/racegow/%s_planes.json' % slug))
cam = json.load(open('work/racegow/%s_camera.json' % data['camera']))
frames = rg_frames.load(slug)
size = frames.shape[1]
tile = 400
sheet = Image.new('RGB', (4 * tile, len(picks) * tile))
for row, n in enumerate(picks):
    p = data['planes'][n - 1]
    a, b = p['frames']
    for col, f in enumerate([a, (a + b) // 2, b, min(b + 3, len(frames) - 1)]):
        im = Image.fromarray(frames[f]).convert('RGB')
        q, _ = rg_calib.project(cam['params'], rg_planes.corners(tuple(p['rect']), cam['mirror']), size)
        dr = ImageDraw.Draw(im)
        dr.line([tuple(v) for v in q] + [tuple(q[0])], fill=(255, 255, 0), width=3)
        im = im.resize((tile, tile), Image.BILINEAR)
        ImageDraw.Draw(im).text((6, 4), '#%d f%d %s n=%s' % (n, f, p['rect'], p['normal']), fill=(255, 255, 0))
        sheet.paste(im, (col * tile, row * tile))
sheet.save('work/racegow/%s_strip.jpg' % slug, quality=88)
print('saved', sheet.size)
