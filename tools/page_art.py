"""Pictures of the GitHub page that are drawn, not photographed: docs/img/banner.png, strip.png, gates.png.
The design is the print of the gates (checker steps along a slanted edge, one solid panel, Anton in italics; drone-gates/build), nothing new.
  map_kowloon/.venv/Scripts/python.exe tools/page_art.py"""
import json, os
from PIL import Image, ImageDraw, ImageFont
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/') + '/'; O = R + 'docs/img/'; FONT = R + 'godot/racemod/board/Anton-Regular.ttf'
INK, RED, WHITE, PINK, YELLOW, SLANT, S = (17, 15, 32), (229, 22, 41), (247, 247, 243), (255, 26, 148), (255, 212, 0), .3, 3


def text(im, s, xy, h, col, anchor='c'):
    """italic Anton with cap height h, its middle (or left / right edge) at xy"""
    f = ImageFont.truetype(FONT, 400); b = f.getbbox(s); t = Image.new('L', (b[2] - b[0] + 260, 700), 0); ImageDraw.Draw(t).text((130 - b[0], 60), s, font=f, fill=255); H = f.getbbox('H'); top, bot = 60 + H[1], 60 + H[3]; k = h / (bot - top); t = t.transform(t.size, Image.AFFINE, (1, .2, -.2 * (top + bot) / 2, 0, 1, 0), Image.BICUBIC); q = t.getbbox(); t = t.crop((q[0], 0, q[2], 700)); t = t.resize((round(t.width * k), round(700 * k)), Image.LANCZOS)
    x = xy[0] - {'c': t.width / 2, 'l': 0, 'r': t.width}[anchor]; im.paste(col, (round(x), round(xy[1] - (top + bot) / 2 * k)), t); return t.width


def panel(d, box, col, dark, cols=3, rows=4, ends='lr'):
    """the solid panel with its slanted ends and the checker steps that run along them, as on the crossbar of a gate"""
    x0, y0, x1, y1 = box; h = y1 - y0; c = h / rows; g = c * .32; w = cols * c; sl = lambda y: (y1 - y) * SLANT; d.rectangle(box, fill=dark)
    a = x0 + (w + g if 'l' in ends else -h); b = x1 - (w + g + h * SLANT if 'r' in ends else -h); d.polygon([(a + h * SLANT, y0), (b + h * SLANT, y0), (b, y1), (a, y1)], fill=col)
    for r in range(rows):
        ya, yb = y0 + r * c, y0 + (r + 1) * c
        for k in range(-1, cols + 1):
            if (r + k) % 2: continue
            for side in ends:
                e = a - g - (k + 1) * c if side == 'l' else b + g + k * c
                if k >= 0: d.polygon([(e + sl(ya), ya), (e + c + sl(ya), ya), (e + c + sl(yb), yb), (e + sl(yb), yb)], fill=col)


def banner():
    W, H = 1600 * S, 400 * S; im = Image.new('RGB', (W, H), INK); d = ImageDraw.Draw(im); panel(d, (0, 26 * S, W, 290 * S), RED, INK); text(im, 'THE ZONE', (W / 2, 158 * S), 150 * S, WHITE)
    text(im, 'RACE MOD', (56 * S, 345 * S), 58 * S, WHITE, 'l'); text(im, 'TRACK BUILDER   RACING LINES   LEADERBOARDS', (W - 56 * S, 344 * S), 27 * S, YELLOW, 'r'); im.resize((1600, 400), Image.LANCZOS).save(O + 'banner.png', optimize=True)


def strip():
    W, H = 1600 * S, 28 * S; im = Image.new('RGB', (W, H), INK); panel(ImageDraw.Draw(im), (0, 4 * S, W, 24 * S), RED, INK, cols=9, rows=2); im.resize((1600, 28), Image.LANCZOS).save(O + 'strip.png', optimize=True)


def gates(ids, name, cell=300, per=5):
    rows = -(-len(ids) // per); im = Image.new('RGB', (per * cell, rows * cell), INK)
    for n, i in enumerate(ids): p = Image.open(R + 'godot/racemod/icons/%s.png' % i).convert('RGBA'); b = p.getbbox(); p = p.crop(b); k = min((cell - 44) / p.width, (cell - 44) / p.height); p = p.resize((round(p.width * k), round(p.height * k)), Image.LANCZOS); im.paste(p, (n % per * cell + (cell - p.width) // 2, n // per * cell + (cell - p.height) - 22), p)
    im.save(O + name, optimize=True)


def photo(src, name, w=1600, crop=None):
    im = Image.open(R + 'test/line_qa/' + src).convert('RGB'); W, H = im.size; im = im.crop([round(v * k) for v, k in zip(crop, (W, H, W, H))]) if crop else im; im.resize((w, round(w * im.height / im.width)), Image.LANCZOS).save(O + name, quality=87, optimize=True, progressive=True)


if __name__ == '__main__':
    os.makedirs(O, exist_ok=True); banner(); strip(); gates(['ZYG', 'ZPS', 'ZCM', 'ZLG', 'ZRD', 'ZPXT', 'C27g', 'C23a', 'C24a', 'C19', 'C34b', 'C31a', 'A05', 'C12'], 'gates.png', 230, 7)
    # screenshots: test/shots_page.gd (page), test/probe_boards.gd (boards), test/probe_vanilla.gd (vanilla)
    photo('page/shots/hero_left.png', 'hero.jpg', 1600, (0, .13, 1, .95)); photo('page/shots/fpv_multigp_gq_2025_spring.png', 'race.jpg', 1000); photo('page/shots/racing_page.png', 'racing_page.jpg', 1000); photo('page/shots/builder.png', 'builder.jpg', 1000); photo('page/shots/builder_piece.png', 'builder_piece.jpg'); photo('boards/shots/large_front.jpg', 'board.jpg', 1000); photo('vanilla/shots/0_outside.jpg', 'vanilla.jpg')
