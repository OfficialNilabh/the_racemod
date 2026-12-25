"""Recheck of the built-in real-world tracks (owner 2026-12-19: "recheck all the tracks added for their race order,
gate entry and exit directions and race line ... 95% or above for accuracy").

  python tools/recheck_tracks.py [slug-substring] [--sheets]

Chain: organiser's diagram -> research/tracks/<slug>/layout.json (transcription) -> built-in track -> what the game
builds (test/audit/builtin_<slug>.json from test/probe_dumpall.gd, line from tests/line_audit.gd).

1. layout -> game (automatic): every pass of the game's race order is mapped back into the sheet frame (the inverse of
   make_tracks.sheet_place) and matched to the nearest layout element. Scores:
     order  = longest common subsequence of the two flight orders / the longer one
     dir    = gates crossed within 45 deg of the sheet heading / gates with a heading on the sheet
     side   = flags passed on the sheet's side / flags with a side on the sheet
2. game -> diagram (visual): --sheets writes work/recheck/<slug>.png: left the GAME's track in the sheet frame
   (numbered passes, arrows = flight direction, flags with L/R, the racing line), right the organiser's diagram.

Tracks the owner set himself (owner_track.json: Ursa, Sagittarius) are scored against his order, i.e. reported as
owner-set. Writes work/recheck/REPORT.md.
"""
import json, math, os, sys, glob
from PIL import Image, ImageDraw, ImageFont
Image.MAX_IMAGE_PIXELS = None

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
sys.path.insert(0, ROOT + '/tools')
import make_tracks as MT  # noqa: E402

RESEARCH = ROOT + '/research/tracks'
AUD = ROOT + '/test/audit'
OUT = ROOT + '/work/recheck'
os.makedirs(OUT, exist_ok=True)
TABLE = {t['slug']: t for t in json.load(open(ROOT + '/tools/track_table.json', encoding='utf8'))}
FLOWN = ('start', 'gate', 'dive', 'hurdle', 'side2', 'side3', 'double', 'triple', 'tower', 'ladder', 'launch_gate',
         'tunnel', 'arch', 'other', 'hgate', 'lgate', 'cube', 'stack')


def fit_rigid(src, dst):
    """2D rotation + translation taking src -> dst (least squares)."""
    n = len(src)
    sx = sum(p[0] for p in src) / n; sy = sum(p[1] for p in src) / n
    dx = sum(p[0] for p in dst) / n; dy = sum(p[1] for p in dst) / n
    a = b = 0.0
    for (x, y), (u, v) in zip(src, dst):
        x -= sx; y -= sy; u -= dx; v -= dy
        a += x * u + y * v; b += x * v - y * u
    th = math.atan2(b, a)
    c, s = math.cos(th), math.sin(th)
    return lambda p: (c * (p[0] - sx) - s * (p[1] - sy) + dx, s * (p[0] - sx) + c * (p[1] - sy) + dy), th


def lcs(a, b):
    m = [[0] * (len(b) + 1) for _ in range(len(a) + 1)]
    for i in range(len(a)):
        for j in range(len(b)):
            m[i + 1][j + 1] = m[i][j] + 1 if a[i] == b[j] else max(m[i][j + 1], m[i + 1][j])
    return m[-1][-1]


def best_cyclic_lcs(game, ref):
    if not game:
        return 0, 0
    best = (-1, 0)
    for r in range(len(game)):
        v = lcs(game[r:] + game[:r], ref)
        if v > best[0]:
            best = (v, r)
    return best


def angdiff(a, b):
    return abs((a - b + 180.0) % 360.0 - 180.0)


def load(slug):
    spec = TABLE[slug]
    lay = json.load(open('%s/%s/layout.json' % (RESEARCH, slug), encoding='utf8'))
    track = json.load(open('%s/godot/racemod/tracks/%s.json' % (ROOT, slug), encoding='utf8'))
    dump = json.load(open('%s/builtin_%s.json' % (AUD, slug), encoding='utf8'))
    lf = '%s/_line_builtin_%s.json' % (AUD, slug)
    line = json.load(open(lf, encoding='utf8')) if os.path.exists(lf) else None
    gf = '%s/work/lines/guide_%s.json' % (ROOT, slug)   # guide line from tests/dump_lines.gd (same world frame)
    if line is None and os.path.exists(gf):
        line = json.load(open(gf, encoding='utf8'))
    return spec, lay, track, dump, line


def analyse(slug):
    spec, lay, track, dump, line = load(slug)
    place, unplace = MT.sheet_place(spec, lay)
    unit = MT.FT if lay.get('units', 'ft') == 'ft' else 1.0
    scale = float(spec.get('scale', 1.0)) * unit
    turn = float(spec.get('rotate', 0.0))
    # world (dump) -> zone (track file): rigid fit on the items
    wz = [(i['pos'][0], i['pos'][2]) for i in dump['items']]
    zz = [(i['pos'][0], i['pos'][2]) for i in track['items']]
    w2z, th = fit_rigid(wz, zz)

    def w2sheet(p):            # world x, z -> sheet x, y
        x, z = w2z((p[0], p[2]))
        return unplace(x, -z)

    def wdir2heading(d):        # world direction -> sheet heading (deg CCW from +x)
        c, s = math.cos(th), math.sin(th)
        x, z = c * d[0] - s * d[2], s * d[0] + c * d[2]
        e, n = x, -z
        return (math.degrees(math.atan2(n, e)) - turn) % 360.0

    els = [e for e in lay['elements'] if e.get('x') is not None and e.get('y') is not None]
    numbered = sorted([e for e in els if e.get('n') is not None and e['type'] not in ('cone', 'launch')],
                      key=lambda e: (e['n'] if isinstance(e['n'], (int, float)) else 999))
    ref_seq = [e['n'] for e in numbered]
    passes = []
    prev_n = None
    nums = [e['n'] for e in numbered]
    # Shaping points (line_shape / ref fit) are "via" nodes between the route's own nodes: drop them to pair nodes with
    # route entries (offline dumps list them; every route entry has exactly one non-via node).
    rnodes = [nd for nd in dump['nodes'] if nd['type'] != 'via']
    if len(rnodes) != len(dump['route']):
        rnodes = dump['nodes']
    for k, (r, nd) in enumerate(zip(dump['route'], rnodes)):
        if 'mark' not in r and 'opening' not in r:
            continue                       # a plain via point of a drawn line
        it = dump['items'][r['item']]
        zit = track['items'][r['item']]
        is_flag = 'mark' in r
        sp = w2sheet(nd['pos']) if (nd['type'] == 'cp' and not is_flag) else w2sheet(it['pos'])
        p = {'k': k, 'type': 'mark' if is_flag else 'cp', 'sheet': sp, 'item': r['item'], 'orbit': bool(r.get('orbit'))}
        if not is_flag and nd['type'] == 'cp':
            p['heading'] = wdir2heading(nd['dir'])      # the opening's own normal (lattice planes, stacks)
        elif not is_flag:
            yaw = math.radians(float(zit.get('yaw') or 0.0))
            e_, n_ = -math.sin(yaw), math.cos(yaw)
            if r.get('flip'):
                e_, n_ = -e_, -n_
            p['heading'] = (math.degrees(math.atan2(n_, e_)) - turn) % 360.0
        else:
            p['side'] = r.get('mark')
        cands = [e for e in numbered if (e['type'] == 'flag') == is_flag] or numbered
        dmin = min(math.dist((e['x'], e['y']), sp) for e in cands)
        tol = max(dmin * 1.3, 0.75 / scale)
        near = [e for e in cands if math.dist((e['x'], e['y']), sp) <= tol]
        want = None
        if prev_n is not None and prev_n in nums:
            want = nums[(nums.index(prev_n) + 1) % len(nums)]

        def rank(e):
            head_bad = 0
            if 'heading' in p and e.get('heading_deg') is not None:
                head_bad = 1 if angdiff(p['heading'], float(e['heading_deg'])) > 45 else 0
            return (0 if e['n'] == want else 1, head_bad, math.dist((e['x'], e['y']), sp))
        e = min(near, key=rank)
        prev_n = e['n']
        p.update({'n': e['n'], 'el': e, 'err': math.dist((e['x'], e['y']), sp) * scale})
        if 'heading' in p and e.get('heading_deg') is not None:
            p['dd'] = angdiff(p['heading'], float(e['heading_deg']))
        if is_flag and e.get('pass'):
            p['ref_side'] = e['pass']
        passes.append(p)
    game_seq = [p['n'] for p in passes]
    l, rot = best_cyclic_lcs(game_seq, ref_seq)
    order = l / max(len(game_seq), len(ref_seq), 1)
    dirs = [p for p in passes if 'dd' in p]
    dir_ok = [p for p in dirs if p['dd'] <= 45.0]
    sides = [p for p in passes if 'ref_side' in p]
    side_ok = [p for p in sides if str(p['side']).lower() == str(p['ref_side']).lower()]
    res = {'slug': slug, 'name': track.get('name', slug), 'owner': os.path.exists('%s/%s/owner_track.json' % (RESEARCH, slug)),
           'passes': passes, 'game_seq': game_seq, 'ref_seq': ref_seq, 'order': order,
           'dir': (len(dir_ok), len(dirs)), 'side': (len(side_ok), len(sides)),
           'pos_err_max': max([p['err'] for p in passes] or [0]),
           'w2sheet': w2sheet, 'lay': lay, 'dump': dump, 'line': line, 'scale': scale, 'confidence': lay.get('confidence', '')}
    return res


def font(sz):
    for f in ('arialbd.ttf', 'arial.ttf'):
        try:
            return ImageFont.truetype(f, sz)
        except OSError:
            pass
    return ImageFont.load_default()


def main_image(slug, lay):
    folder = '%s/%s' % (RESEARCH, slug)
    imgs = [f for f in glob.glob(folder + '/*') if f.lower().endswith(('.png', '.jpg', '.jpeg', '.gif'))
            and not os.path.basename(f).startswith('_') and 'key_frames' not in f]
    if not imgs:
        return None
    return max(imgs, key=lambda f: os.path.getsize(f))


def sheet(res, H=1100):
    slug, lay, dump = res['slug'], res['lay'], res['dump']
    w2s = res['w2sheet']
    pts = [w2s(i['pos']) for i in dump['items']]
    line = [w2s(q) for q in res['line']['pts'][::3]] if res['line'] else []
    xs = [p[0] for p in pts + line]; ys = [p[1] for p in pts + line]
    pad = (max(xs) - min(xs) + max(ys) - min(ys)) * 0.04 + 1
    x0, x1, y0, y1 = min(xs) - pad, max(xs) + pad, min(ys) - pad, max(ys) + pad
    S = H / max(y1 - y0, 1e-3)
    W = int((x1 - x0) * S)
    if W > 1800:
        S = 1800 / (x1 - x0); W = 1800
    Hh = int((y1 - y0) * S)
    img = Image.new('RGB', (W, Hh + 60), (250, 250, 247))
    d = ImageDraw.Draw(img)

    def tp(p):
        return ((p[0] - x0) * S, 60 + (y1 - p[1]) * S)
    sc = res['scale']
    for i, it in enumerate(dump['items']):
        p = tp(w2s(it['pos']))
        a = it.get('aabb') or [-0.5, 0, -0.05, 0.5, 1, 0.05]
        if it['kind'] in ('flag', 'pole', 'pylon'):
            r = 4
            d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], outline=(120, 120, 120), width=2)
            continue
        hw = (a[3] - a[0]) / 2 / sc * S
        yaw = math.radians(float(it.get('yaw') or 0))
        # item local +x in world: (cos yaw, -sin yaw) (x, z) -> sheet via two points
        q = w2s([it['pos'][0] + math.cos(yaw), 0, it['pos'][2] - math.sin(yaw)])
        ux, uy = q[0] - w2s(it['pos'])[0], q[1] - w2s(it['pos'])[1]
        l = math.hypot(ux, uy) or 1
        ux, uy = ux / l, uy / l
        c = (90, 90, 90) if it['kind'] != 'structure' else (190, 190, 190)
        d.line([(p[0] - ux * hw, p[1] + uy * hw), (p[0] + ux * hw, p[1] - uy * hw)], fill=c, width=4)
    if line:
        n = len(line)
        for k in range(n - 1):
            t = k / n
            c = (int(40 + 200 * t), int(120 - 60 * t), int(230 - 200 * t))
            d.line([tp(line[k]), tp(line[k + 1])], fill=c, width=2)
    f = font(max(14, int(H / 45)))
    for num, p in enumerate(res['passes'], 1):
        c = tp(p['sheet'])
        if p['type'] == 'cp':
            h = math.radians(p['heading'])
            L = 26
            tip = (c[0] + math.cos(h) * L, c[1] - math.sin(h) * L)
            d.line([c, tip], fill=(200, 0, 0), width=4)
            for s in (150, -150):
                a2 = h + math.radians(s)
                d.line([tip, (tip[0] + math.cos(a2) * 10, tip[1] - math.sin(a2) * 10)], fill=(200, 0, 0), width=4)
            col = (200, 0, 0)
        else:
            col = (0, 110, 0)
            d.ellipse([c[0] - 7, c[1] - 7, c[0] + 7, c[1] + 7], outline=col, width=3)
        lab = str(num)
        if p['type'] == 'mark':
            lab += (str(p['side'])[:1].upper() if p['side'] else '') + ('o' if p['orbit'] else '')
        d.text((c[0] + 9, c[1] + 6), lab, fill=col, font=f, stroke_width=3, stroke_fill=(255, 255, 255))
    d.text((8, 8), 'GAME (sheet frame): %s   red = gate + flight direction, green = flag L/R (o = orbit), line blue->red'
           % res['name'], fill=(0, 0, 0), font=font(18))
    src = main_image(slug, lay)
    if src:
        im = Image.open(src).convert('RGB')
        r = (Hh + 60) / im.height
        im = im.resize((max(1, int(im.width * r)), Hh + 60))
        out = Image.new('RGB', (W + im.width + 10, Hh + 60), (255, 255, 255))
        out.paste(img, (0, 0)); out.paste(im, (W + 10, 0))
    else:
        out = img
    out.save('%s/%s.png' % (OUT, slug))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    only = args[0] if args else ''
    rows = []
    for slug in TABLE:
        if only and only not in slug:
            continue
        if not os.path.exists('%s/builtin_%s.json' % (AUD, slug)):
            print('no dump', slug); continue
        res = analyse(slug)
        if '--sheets' in sys.argv:
            sheet(res)
        rows.append(res)
        bad_dir = [(p['k'], p['n'], round(p['dd'])) for p in res['passes'] if p.get('dd', 0) > 45]
        bad_side = [(p['k'], p['n'], p['side'], p['ref_side']) for p in res['passes']
                    if 'ref_side' in p and str(p['side']).lower() != str(p['ref_side']).lower()]
        print('%-36s order %5.1f%%  dir %d/%d  side %d/%d  pos err max %.1f m%s' % (
            slug, 100 * res['order'], *res['dir'], *res['side'], res['pos_err_max'], '  OWNER' if res['owner'] else ''))
        if res['order'] < 0.999:
            miss = [n for n in res['ref_seq'] if n not in res['game_seq']]
            extra = [n for n in res['game_seq'] if res['game_seq'].count(n) > res['ref_seq'].count(n)]
            els = {e['n']: e for e in res['lay']['elements'] if e.get('n') is not None}
            if miss:
                print('    missing in game:', [(n, els[n]['type'], els[n].get('label', '')[:40]) for n in miss])
            if extra:
                print('    extra in game:', extra)
            if not miss and not extra:
                print('    game', res['game_seq']); print('    ref ', res['ref_seq'])
        big = [(p['k'], p['n'], round(p['err'], 1)) for p in res['passes'] if p['err'] > 1.0]
        if big:
            print('    pos err > 1 m (route k, n, m):', big)
        if bad_dir:
            print('    dir off (route k, sheet n, deg):', bad_dir)
        if bad_side:
            print('    side off:', bad_side)
    json.dump([{k: v for k, v in r.items() if k in ('slug', 'order', 'dir', 'side', 'pos_err_max', 'owner', 'game_seq', 'ref_seq')}
               for r in rows], open(OUT + '/chain.json', 'w'), indent=1)


if __name__ == '__main__':
    main()
