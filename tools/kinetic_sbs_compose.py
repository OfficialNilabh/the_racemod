"""Side-by-side video frames from test/probe_kinetic_sbs.gd: guide line (left) | kinetic line (right).

usage: kinetic_sbs_compose.py [end card png]  -> test/kinetic/sbs_out/f_####.jpg (then tools/frames_to_mp4.py)
Labels on each half, the kinetic drone's speed and lap clock, and an optional end card (e.g. the overhead plot from
tools/kinetic_plot.py) held for 4 seconds.
"""
import glob, json, os, sys
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = ROOT + '/test/kinetic/sbs/'
OUT = ROOT + '/test/kinetic/sbs_out/'
os.makedirs(OUT, exist_ok=True)
for f in glob.glob(OUT + '*.jpg'):
    os.remove(f)
meta = json.load(open(SRC + 'meta.json'))
fps = float(meta['fps'])
per_s = float(meta['samples_per_s'])
speeds = meta['speeds']
a_files = sorted(glob.glob(SRC + 'a_*.jpg'))
b_files = sorted(glob.glob(SRC + 'b_*.jpg'))
count = min(len(a_files), len(b_files))


def font(size):
    for name in ('segoeuib.ttf', 'arialbd.ttf', 'DejaVuSans-Bold.ttf'):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


big, small = font(26), font(18)


def label(d, xy, text, f, fill=(255, 255, 255)):
    x, y = xy
    box = d.textbbox((x, y), text, font=f)
    d.rectangle((box[0] - 8, box[1] - 5, box[2] + 8, box[3] + 5), fill=(0, 0, 0, 150))
    d.text((x, y), text, font=f, fill=fill)


n = 0
for i in range(count):
    a, b = Image.open(a_files[i]).convert('RGB'), Image.open(b_files[i]).convert('RGB')
    w, h = a.size
    frame = Image.new('RGB', (w * 2, h))
    frame.paste(a, (0, 0))
    frame.paste(b, (w, 0))
    d = ImageDraw.Draw(frame, 'RGBA')
    d.line([(w, 0), (w, h)], fill=(255, 255, 255), width=3)
    t = i / fps
    k = min(int(t * per_s), len(speeds) - 1)
    label(d, (16, 14), 'Racing line (guide)', big)
    label(d, (16, 52), 'where the pilot aims', small, (210, 210, 210))
    label(d, (w + 16, 14), 'Kinetic line (simulated drone)', big)
    label(d, (w + 16, 52), 'thrust, gravity and drag: where a quad really goes', small, (210, 210, 210))
    label(d, (w + 16, h - 46), '%5.1f m/s   %5.1f km/h' % (speeds[k], speeds[k] * 3.6), big, (255, 190, 90))
    label(d, (w * 2 - 190, h - 46), 'lap %5.2f s' % t, big, (255, 190, 90))
    label(d, (16, h - 40), meta.get('name', meta['track']).split(' (')[0][:70], small, (230, 230, 230))
    frame.save(OUT + 'f_%04d.jpg' % n, quality=92)
    n += 1
if len(sys.argv) > 1 and os.path.exists(sys.argv[1]):
    card = Image.open(sys.argv[1]).convert('RGB')
    W, H = (w * 2, h)
    card.thumbnail((W, H))
    bg = Image.new('RGB', (W, H), (24, 28, 34))
    bg.paste(card, ((W - card.width) // 2, (H - card.height) // 2))
    for j in range(int(4 * fps)):
        bg.save(OUT + 'f_%04d.jpg' % n, quality=92)
        n += 1
print('frames', n, '->', OUT)
