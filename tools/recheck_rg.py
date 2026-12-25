"""RaceGOW recheck (2026-12-19): the GAME's race order on the organiser's animated diagram.

  python tools/recheck_rg.py [slug-substring]

For every RaceGOW 5 track with a fitted diagram camera (work/racegow/<slug>_camera.json): the game's passes (test/audit
dump, cp nodes in race order) and racing line are mapped into lattice units (similarity fit of the pass centres onto
the planes the track was built from), projected through the camera and drawn on the diagram still: numbered planes,
a yellow arrow = the direction the game flies it, the line cyan. Next to it, a strip of diagram frames, one per green
highlight (the organiser's order). Writes work/recheck/rg/<slug>.png and prints the fit residual.
"""
import json, math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageSequence

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
sys.path.insert(0, ROOT + '/tools')
import rg_calib  # noqa: E402

OUT = ROOT + '/work/recheck/rg'
os.makedirs(OUT, exist_ok=True)
RG = ROOT + '/work/racegow'
SPECS = {s['slug']: s for s in json.load(open(ROOT + '/tools/rg_lattice_tracks.json', encoding='utf8'))['tracks']}


def lattice_planes(slug):
    """[(centre, normal)] in lattice units, flight order, as the track was built."""
    if slug in SPECS:
        out = []
        for axis, val, r1, r2, sign in SPECS[slug]['planes']:
            k = 'xyz'.index(axis)
            o = [a for a in range(3) if a != k]
            c = [0.0, 0.0, 0.0]
            c[k] = float(val)
            c[o[0]] = (r1[0] + r1[1]) / 2.0
            c[o[1]] = (r2[0] + r2[1]) / 2.0
            n = [0.0, 0.0, 0.0]
            n[k] = float(sign or 1)
            cs = []
            for u, v in ((r1[0], r2[0]), (r1[1], r2[0]), (r1[1], r2[1]), (r1[0], r2[1])):
                q = [0.0, 0.0, 0.0]
                q[k] = float(val); q[o[0]] = float(u); q[o[1]] = float(v)
                cs.append(q)
            out.append((c, n, sign == 0, cs))
        return out
    pj = json.load(open('%s/%s_planes.json' % (RG, slug), encoding='utf8'))
    return [(p['centre'], p.get('normal', [0, 0, 0]), False, p.get('corners')) for p in pj['planes']]


def umeyama(src, dst, reflect=False):
    src, dst = np.asarray(src, float), np.asarray(dst, float)
    ms, md = src.mean(0), dst.mean(0)
    a, b = src - ms, dst - md
    U, S, Vt = np.linalg.svd(b.T @ a / len(src))
    D = np.eye(3)
    if np.linalg.det(U @ Vt) < 0 and not reflect:
        D[2, 2] = -1
    R = U @ D @ Vt
    s = np.trace(np.diag(S) @ D) / ((a ** 2).sum() / len(src))
    t = md - s * R @ ms
    return s, R, t


def main():
    only = sys.argv[1] if len(sys.argv) > 1 else ''
    f = ImageFont.truetype('arialbd.ttf', 22)
    for slug in sorted(set(list(SPECS) + [p[len(RG) + 1:-12] for p in
                                         [os.path.join(RG, x).replace('\\', '/') for x in os.listdir(RG) if x.endswith('_camera.json')]])):
        if only and only not in slug:
            continue
        camf = '%s/%s_camera.json' % (RG, slug)
        if not os.path.exists(camf):
            camf = '%s/new/%s_camera.json' % (RG, slug)
        if not os.path.exists(ROOT + '/test/audit/builtin_%s.json' % slug):
            continue
        views = [None]
        if os.path.exists(camf):
            cam = json.load(open(camf))
        else:
            views = [35.0, 215.0]       # no diagram: draw the lattice from two corners
            cam = None
        for view in views:
            run(slug, cam, view, f)


def run(slug, cam, view, f):
    if True:
        dump = json.load(open(ROOT + '/test/audit/builtin_%s.json' % slug))
        line = json.load(open(ROOT + '/test/audit/_line_builtin_%s.json' % slug))
        planes = lattice_planes(slug)
        cps = [n for n in dump['nodes'] if n['type'] == 'cp']
        if len(cps) != len(planes):
            print('%-22s %d game passes vs %d planes: no fit' % (slug, len(cps), len(planes)))
            return
        src = [n['pos'] for n in cps]
        dst = [p[0] for p in planes]
        s, R, t = umeyama(src, dst)
        res = np.linalg.norm((s * (R @ np.asarray(src).T)).T + t - np.asarray(dst), axis=1)
        flipped = []
        for k, (n, p) in enumerate(zip(cps, planes)):
            gd = R @ np.asarray(n['dir'], float)
            if not p[2] and np.dot(gd, p[1]) < 0:
                flipped.append(k + 1)
        print('%-22s fit residual mean %.2f max %.2f cells; game direction against the built plane: %s' % (
            slug, res.mean(), res.max(), flipped or 'none'))
        gif = ROOT + '/research/tracks/%s/diagram.gif' % slug
        still = '%s/%s_static.png' % (RG, slug)
        tag = ''
        if cam is None:
            spec = SPECS[slug]
            nodes = [[int(c) for c in q] for pp in spec['pipes'] for q in pp.split('-')]
            ctr = np.mean(np.asarray(nodes, float), 0)
            cam = {'params': [view, 28.0, 9.0, ctr[0], ctr[1] * 0.8, ctr[2], 38.0, 0.0], 'mirror': False}
            im = Image.new('RGB', (1024, 1024), (30, 30, 34))
            dpi = ImageDraw.Draw(im)
            for pp in spec['pipes']:
                a_, b_ = [[float(c) for c in q] for q in pp.split('-')]
                qq = rg_calib.project(cam['params'], np.asarray([a_, b_]), 1024)[0]
                dpi.line([tuple(qq[0]), tuple(qq[1])], fill=(215, 215, 215), width=7)
            gq = rg_calib.project(cam['params'], np.asarray([[x, 0, z] for x in range(-1, 4) for z in range(-1, 5)], float), 1024)[0]
            for g in gq:
                dpi.ellipse([g[0] - 2, g[1] - 2, g[0] + 2, g[1] + 2], fill=(90, 90, 90))
            still = '%s/%s_synth%d.png' % (OUT, slug, int(view))
            im.save(still)
            tag = '_view%d' % int(view)
        im = Image.open(still).convert('RGB')
        size = im.size[0]

        def P(pts):
            q = (s * (R @ np.asarray(pts, float).T)).T + t
            if cam['mirror']:
                q[:, 0] = -q[:, 0]
            return rg_calib.project(cam['params'], q, size)[0]
        d = ImageDraw.Draw(im)
        q = P(line['pts'][::2])
        for i in range(len(q) - 1):
            d.line([tuple(q[i]), tuple(q[i + 1])], fill=(80, 220, 255), width=2)
        for k, n in enumerate(cps):
            a = np.asarray(n['pos'], float)
            b = a + np.asarray(n['dir'], float) * 0.25
            qa, qb = P([a, b])
            d.line([tuple(qa), tuple(qb)], fill=(255, 220, 0), width=5)
            d.ellipse([qb[0] - 5, qb[1] - 5, qb[0] + 5, qb[1] + 5], fill=(255, 220, 0))
            d.text((qa[0] + 6, qa[1] - 24), str(k + 1), fill=(255, 255, 0), font=f, stroke_width=3, stroke_fill=(0, 0, 0))
        d.text((10, 10), 'GAME order on the diagram: number = pass, yellow stick+dot = flight direction (dot = exit side)',
               fill=(255, 255, 255), font=ImageFont.truetype('arial.ttf', 18))
        im.save('%s/%s%s.png' % (OUT, slug, tag))
        # One thumbnail per game pass, drawn like the diagram: the plane filled, an arrow through it.
        base = Image.open(still).convert('RGB')
        tw = 320
        cols = 6
        rows = (len(cps) + cols - 1) // cols
        grid = Image.new('RGB', (cols * tw, rows * tw), (0, 0, 0))
        fs = ImageFont.truetype('arialbd.ttf', 34)
        for k, (n, p) in enumerate(zip(cps, planes)):
            th = base.copy()
            ov = Image.new('RGBA', th.size, (0, 0, 0, 0))
            od = ImageDraw.Draw(ov)
            q = (s * (R @ np.asarray(n['pos'], float).T)).T + t
            if p[3]:
                cq = np.asarray(p[3], float)
                if cam['mirror']:
                    cq[:, 0] = -cq[:, 0]
                pc = rg_calib.project(cam['params'], cq, size)[0]
                od.polygon([tuple(x) for x in pc], fill=(0, 200, 0, 110), outline=(0, 255, 0, 255))
            th = Image.alpha_composite(th.convert('RGBA'), ov).convert('RGB')
            dd = ImageDraw.Draw(th)
            a = np.asarray(n['pos'], float)
            dv = np.asarray(n['dir'], float) * (0.45 / s)
            pa, pb = P([a - dv, a + dv])
            dd.line([tuple(pa), tuple(pb)], fill=(255, 60, 60), width=9)
            ang = math.atan2(pb[1] - pa[1], pb[0] - pa[0])
            for sgn in (1, -1):
                aa = ang + math.pi + sgn * 0.5
                dd.line([tuple(pb), (pb[0] + 30 * math.cos(aa), pb[1] + 30 * math.sin(aa))], fill=(255, 60, 60), width=9)
            th = th.resize((tw, tw))
            ImageDraw.Draw(th).text((8, 6), str(k + 1), fill=(255, 255, 0), font=fs, stroke_width=3, stroke_fill=(0, 0, 0))
            grid.paste(th, ((k % cols) * tw, (k // cols) * tw))
        grid.save('%s/%s%s_game_passes.jpg' % (OUT, slug, tag), quality=88)
        if os.path.exists(gif) and not tag:
            frames = [fr.convert('RGB') for fr in ImageSequence.Iterator(Image.open(gif))]
            pick = frames[::max(1, len(frames) // 40)]
            tw = 256
            cols = 8
            rows = (len(pick) + cols - 1) // cols
            sheet = Image.new('RGB', (cols * tw, rows * tw), (0, 0, 0))
            dd = ImageDraw.Draw(sheet)
            for i, fr in enumerate(pick):
                sheet.paste(fr.resize((tw, tw)), ((i % cols) * tw, (i // cols) * tw))
                dd.text(((i % cols) * tw + 4, (i // cols) * tw + 4), 'f%d' % (i * max(1, len(frames) // 40)), fill=(255, 255, 0))
            sheet.save('%s/%s_frames.jpg' % (OUT, slug), quality=85)


if __name__ == '__main__':
    main()
