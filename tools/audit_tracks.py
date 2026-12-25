"""Audit of every built-in track as the game builds it (test/audit/<id>.json from test/probe_dumpall.gd).

  python tools/audit_tracks.py [id-substring]

Checks per track, printed as a table and written to test/audit/REPORT.md, plus a top + side plot per track
(test/audit/<id>.png):
- laps: the track's laps against its research layout (laps / notes);
- scale: anything not 1:1 in tools/track_table.json;
- stray bits: flags or props in no race order and on no gate, items off the map, floating or sunk, doubles;
- the racing line: kinks (sharp direction changes between samples), dips into the ground, passes through a gate's
  frame or banner outside its opening, through a flag pole, or through any other structure's box;
- start: distance and heading from the start pad to the first gate.
"""
import json, math, os, sys, glob
from PIL import Image, ImageDraw

ROOT = 'D:/ClaudeProjects/zone-racemod'
AUD = ROOT + '/test/audit'
CAT = {g['id']: g for g in json.load(open(ROOT + '/godot/racemod/gates/catalog.json', encoding='utf8'))['gates']}
TABLE = {t['slug']: t for t in json.load(open(ROOT + '/tools/track_table.json', encoding='utf8'))}
# Flags the owner confirmed are passed in order, not turned round, so they are not in the race order on purpose.
# Ursa (owner 2026-12-18: "the flags are good they are not turns you just pass them in order").
PASS_FLAGS = {'multigp_gq_2025_spring': {13, 15}}


def v(a): return list(map(float, a))
def sub(a, b): return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
def add(a, b): return [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
def mul(a, k): return [a[0] * k, a[1] * k, a[2] * k]
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def length(a): return math.sqrt(dot(a, a))
def norm(a):
    l = length(a)
    return [a[0] / l, a[1] / l, a[2] / l] if l > 1e-9 else [0, 0, 0]


def to_local(item, p):
    """World point -> item space (item yaw about +Y, origin at pos)."""
    d = sub(p, item['pos'])
    a = math.radians(float(item.get('yaw') or 0.0))
    c, s = math.cos(a), math.sin(a)
    # Godot Basis(UP, a): x' = x c + z s, z' = -x s + z c  (local -> world); inverse:
    return [d[0] * c - d[2] * s, d[1], d[0] * s + d[2] * c]


RG_SEG = ([-0.3048, 0.0138, -0.3048], [-0.3048, 0.6234, -0.3048])	# RGV pole in its own space (test/checkproj/tests/rg_seg_check.gd)


def item_point(it, src_it, q):
    """Point q of a piece in world space: Basis(UP, yaw) * Basis(RIGHT, pitch), like the mod's item_transform."""
    pr = math.radians(float(src_it.get('pitch', 0.0)))
    x, y, z = q[0], q[1] * math.cos(pr) - q[2] * math.sin(pr), q[1] * math.sin(pr) + q[2] * math.cos(pr)
    yr = math.radians(float(it['yaw']))
    x, z = x * math.cos(yr) + z * math.sin(yr), -x * math.sin(yr) + z * math.cos(yr)
    return add(v(it['pos']), [x, y, z])


def rg_pipes(items, src):
    return {i: (item_point(it, src[i] if src else {}, RG_SEG[0]), item_point(it, src[i] if src else {}, RG_SEG[1]))
            for i, it in enumerate(items) if it['gate'] == 'RGV' and int(it.get('on', -1)) < 0}


def seg_dist(p, a, b):
    ab = sub(b, a)
    t = max(0.0, min(1.0, dot(sub(p, a), ab) / max(dot(ab, ab), 1e-9)))
    return length(sub(p, add(a, mul(ab, t))))


def audit(path):
    d = json.load(open(path, encoding='utf8'))
    tid = d['id']
    slug = tid.replace('builtin_', '')
    issues, notes = [], []
    items, route, line = d['items'], d['route'], [v(p) for p in d.get('line', [])]	# offline dumps (style_dump.gd) have none
    # The dump keeps every other point; the kink window (3-15 cm) is finer than that, so use the full line that
    # test/checkproj/tests/line_audit.gd rebuilt from this dump when it is there (same guide, same points).
    full = os.path.join(os.path.dirname(path), '_line_' + os.path.basename(path))
    if os.path.exists(full) and os.path.getmtime(full) >= os.path.getmtime(path):
        line = [v(p) for p in json.load(open(full, encoding='utf8'))['pts']]
    # ---- laps
    lay_path = '%s/research/tracks/%s/layout.json' % (ROOT, slug)
    lay = json.load(open(lay_path, encoding='utf8')) if os.path.exists(lay_path) else {}
    lay_laps = lay.get('laps')
    spec = TABLE.get(slug, {})
    if lay_laps and int(lay_laps) != int(d['laps']):
        issues.append('laps %s but the layout says %s' % (d['laps'], lay_laps))
    if not lay_laps and not spec.get('racegow'):
        notes.append('layout gives no lap count (track has %s)' % d['laps'])
    if 'scale' in spec and abs(float(spec['scale']) - 1.0) > 1e-3:
        issues.append('built at %.0f %% scale, not 1:1' % (float(spec['scale']) * 100))
    # ---- stray bits
    used = {int(r['item']) for r in route} | {int(r['item']) for r in d.get('run_up_items', [])}
    # Side-by-side groups: one opening flown, the others are part of the same obstacle.
    groups = {}
    for i, it in enumerate(items):
        root = int(it.get('beside', -1)) if int(it.get('beside', -1)) >= 0 else i
        groups.setdefault(root, []).append(i)
    for members in groups.values():
        if len(members) > 1 and any(m in used for m in members):
            used |= set(members)
    carried = {int(it['on']) for it in items if int(it.get('on', -1)) >= 0}
    lo, hi = v(d['map_min']), v(d['map_max'])
    # The dump has no pitch: read it (and lift) from the track file, items in the same order.
    src_path = '%s/godot/racemod/tracks/%s.json' % (ROOT, slug)
    src = json.load(open(src_path, encoding='utf8')).get('items', []) if os.path.exists(src_path) else []
    if len(src) != len(items):
        src = []
    pipes = rg_pipes(items, src)
    for i, (a0, a1) in pipes.items():
        g = float(items[i].get('ground') or 0.0)
        if min(a0[1], a1[1]) - g < 0.12:
            continue
        if not any(seg_dist(e, b0, b1) < 0.03 for e in (a0, a1) for j, (b0, b1) in pipes.items() if j != i):
            issues.append('#%d (%s) pipe floats: neither end touches the floor or another pipe' % (i, items[i]['gate']))
    for i, it in enumerate(items):
        p = v(it['pos'])
        if i not in used and i not in carried and int(it.get('on', -1)) < 0 and it['kind'] in ('flag', 'pole', 'cone', 'pylon') \
                and i not in PASS_FLAGS.get(slug, ()):
            issues.append('stray %s #%d (%s) at %.1f,%.1f: in no race order, on no gate' % (it['kind'], i, it['gate'], p[0], p[2]))
        if i not in used and i not in carried and it['kind'] in ('gate', 'hurdle') and int(it.get('on', -1)) < 0 and not any(int(o.get('beside', -1)) == i for o in items):
            issues.append('gate #%d (%s) is never flown' % (i, it['gate']))
        if not (lo[0] <= p[0] <= hi[0] and lo[2] <= p[2] <= hi[2]):
            issues.append('#%d off the map' % i)
        if int(it.get('on', -1)) < 0 and it.get('ground') is not None:
            gap = p[1] - float(it['ground'])
            box_lo = float(it['aabb'][1]) if it.get('aabb') else 0.0
            if box_lo < -0.5 and gap > 0:
                gap = max(0.0, p[1] + box_lo - float(it['ground']))	# lift tower: telescopic legs, fine if they reach the floor
            if i in pipes:
                gap = 0.0	# lattice pipe: checked below against the floor and the other pipes
            if abs(gap) > 0.12 and gap > -1.0:
                issues.append('#%d (%s) %s %.2f m' % (i, it['gate'], 'floats' if gap > 0 else 'is sunk', abs(gap)))
        for j in range(i):
            q = v(items[j]['pos'])
            if items[j]['gate'] == it['gate'] and length(sub(p, q)) < 0.3 and int(items[j].get('on', -1)) == int(it.get('on', -1)):
                issues.append('#%d and #%d are the same %s on the same spot' % (j, i, it['gate']))
    # ---- line
    floor = float(d['floor'])
    kinks, dips, hits = 0, 0, []
    # A kink: more than 25 degrees of turn within a tenth of the drone's size (0.15 m for a 5 inch quad).
    spacing = float(d.get('lap_length', 1.0)) / max(len(line) - 1, 1)
    win = max(int(round(min(max(float(d['hint']) * 0.1, 0.03), 0.15) / max(spacing, 1e-3))), 1)
    for k in range(win, len(line) - win, win):
        u, w = sub(line[k], line[k - win]), sub(line[k + win], line[k])
        if length(u) < 1e-4 or length(w) < 1e-4:
            continue
        if math.degrees(math.acos(max(-1.0, min(1.0, dot(norm(u), norm(w)))))) > 25.0:
            kinks += 1
    for b in line:
        if b[1] < floor + 0.15:
            dips += 1
    if kinks:
        issues.append('racing line has %d kinks (over 25 degrees within a tenth of the drone size)' % kinks)
    # Every opening crossed inside its frame, the way it is flown (either way for faces that count both ways).
    missed = []
    for k, nd in enumerate(d['nodes']):
        if nd['type'] != 'cp':
            continue
        c, dn = v(nd['pos']), norm(v(nd['dir']))
        half = [nd['size'][0] / 2, nd['size'][1] / 2]
        right = [dn[2], 0.0, -dn[0]]            # UP x dir
        right = norm(right) if length(right) > 0.1 else [1.0, 0.0, 0.0]
        up = norm([dn[1] * right[2] - dn[2] * right[1], dn[2] * right[0] - dn[0] * right[2], dn[0] * right[1] - dn[1] * right[0]])
        ok = False
        for q in range(len(line) - 1):
            da, db = dot(sub(line[q], c), dn), dot(sub(line[q + 1], c), dn)
            if (da < 0.0 <= db) or (nd.get('either') and db < 0.0 <= da):
                t = da / (da - db)
                x = sub([line[q][j] + (line[q + 1][j] - line[q][j]) * t for j in range(3)], c)
                if abs(dot(x, right)) <= half[0] - 0.05 and abs(dot(x, up)) <= half[1] - 0.05:
                    ok = True
                    break
        if not ok:
            missed.append(k)
    if missed:
        issues.append('racing line misses opening(s) %s (not crossed inside, or the wrong way)' % missed)
    # The guide's flag warnings mark a turn that goes round the gate beside the flag (a loop round the whole gate in
    # the real race, confirmed per track in research/tracks/_new/AUDIT_*.md). The line itself is checked above
    # (kinks, openings, frames), so they are notes; a miss or kink there would still be an issue.
    for w_ in d.get('warnings', []):
        notes.append('layout: ' + w_ + ' (line loops round the gate)')
    if dips:
        notes.append('racing line touches the ground at %d samples' % dips)
    # through frames: each segment crossing a gate item's plane (local z = 0) inside the item's box but outside
    # its openings; and close passes to flag poles.
    for i, it in enumerate(items):
        box = it['aabb']
        cat = CAT.get(it['gate'], {})
        if it['kind'] in ('flag', 'pole', 'pylon'):
            for k in range(len(line) - 1):
                pl = to_local(it, line[k])
                if math.hypot(pl[0], pl[2]) < 0.12 and 0.0 <= pl[1] <= box[4]:
                    hits.append('flag #%d' % i)
                    break
            continue
        if it['kind'] not in ('gate', 'hurdle') or not cat.get('openings'):
            continue
        ops = cat['openings']
        for k in range(len(line) - 1):
            a, b = to_local(it, line[k]), to_local(it, line[k + 1])
            if (a[2] > 0) == (b[2] > 0) or abs(a[2] - b[2]) < 1e-9:
                continue
            t = a[2] / (a[2] - b[2])
            x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            if not (box[0] - 0.05 <= x <= box[3] + 0.05 and box[1] <= y <= box[4] + 0.05):
                continue
            inside = False
            for o in ops:
                c, sz = o['center'], o['size']
                n = o['normal']
                if abs(n[2]) < 0.7:
                    inside = True        # an opening not in the frame's plane (launch / dive): skip
                    break
                if abs(x - c[0]) <= sz[0] / 2 and abs(y - c[1]) <= sz[1] / 2:
                    inside = True
                    break
            if not inside:
                hits.append('frame of #%d (%s) at x %.2f y %.2f' % (i, it['gate'], x, y))
    if hits:
        issues.append('racing line hits: ' + '; '.join(sorted(set(hits))[:6]) + (' ...' if len(set(hits)) > 6 else ''))
    # ---- start
    cps = [n for n in d['nodes'] if n['type'] == 'cp']
    if cps:
        sp, g0 = v(d['spawn']), v(cps[0]['pos'])
        dist = math.hypot(g0[0] - sp[0], g0[2] - sp[2])
        # With a launch run round flags the start faces the first of them.
        aim = v(d['run_up'][0]['pos']) if d.get('run_up') else g0
        face = norm([aim[0] - sp[0], 0, aim[2] - sp[2]])
        sd = norm([d['spawn_dir'][0], 0, d['spawn_dir'][2]])
        facing = math.degrees(math.acos(max(-1, min(1, dot(face, sd)))))
        want = 7.0 if d['hint'] >= 2.0 else (5.0 if d['hint'] >= 1.0 else 1.2)
        if d['spawn_auto'] and (dist < want * 0.7 or dist > want * 1.5):
            issues.append('start pad %.1f m from the first gate' % dist)
        if facing > 45 and d['spawn_auto']:
            issues.append('start pad faces %.0f degrees away from the first gate' % facing)
        elif facing > 45:
            notes.append('start faces %.0f degrees off the first %s (heading as on the sheet)' % (facing, 'run-up flag' if d.get('run_up') else 'gate'))
        notes.append('start %.1f m from gate 1, facing off by %.0f deg (%s)' % (dist, facing, 'auto' if d['spawn_auto'] else 'from the real track'))
    plot(d, line, hits)
    return tid, d, issues, notes, 0.0


def plot(d, line, hits):
    pts = line + [v(it['pos']) for it in d['items']]
    xs, zs, ys = [p[0] for p in pts], [p[2] for p in pts], [p[1] for p in line] + [0]
    x0, x1, z0, z1 = min(xs) - 3, max(xs) + 3, min(zs) - 3, max(zs) + 3
    S = max(4.0, min(20.0, 1000.0 / max(x1 - x0, z1 - z0)))
    W, H = int((x1 - x0) * S), int((z1 - z0) * S)
    SH = int((max(ys) + 1.5) * S) + 10
    img = Image.new('RGB', (W, H + SH + 30), (22, 26, 30))
    dr = ImageDraw.Draw(img)
    tp = lambda x, z: ((x - x0) * S, (z - z0) * S)
    sp = lambda x, y: ((x - x0) * S, H + 20 + SH - y * S)
    for k in range(len(line) - 1):
        col = (int(255 * k / len(line)), 210, 255 - int(255 * k / len(line)))
        dr.line([tp(line[k][0], line[k][2]), tp(line[k + 1][0], line[k + 1][2])], fill=col, width=2)
        dr.line([sp(line[k][0], line[k][1]), sp(line[k + 1][0], line[k + 1][1])], fill=col, width=1)
    for i, it in enumerate(d['items']):
        p = it['pos']
        a = math.radians(float(it.get('yaw') or 0))
        bx = it['aabb']
        hw = max(abs(bx[0]), abs(bx[3]))
        ex, ez = math.cos(a) * hw, -math.sin(a) * hw
        col = (255, 90, 200) if it['kind'] in ('gate', 'hurdle') else (255, 150, 0) if it['kind'] == 'flag' else (160, 160, 160)
        if it['kind'] in ('flag', 'pole', 'cone', 'pylon'):
            dr.ellipse([tp(p[0] - 0.5, p[2] - 0.5), tp(p[0] + 0.5, p[2] + 0.5)], outline=col, width=2)
        else:
            dr.line([tp(p[0] - ex, p[2] - ez), tp(p[0] + ex, p[2] + ez)], fill=col, width=3)
            dr.rectangle([sp(p[0] - 0.1, p[1] + bx[4]), sp(p[0] + 0.1, p[1])], outline=col)
        dr.text(tp(p[0] + 0.6, p[2] + 0.6), str(i), fill=(230, 230, 230))
    s = d['spawn']
    dr.ellipse([tp(s[0] - 0.8, s[2] - 0.8), tp(s[0] + 0.8, s[2] + 0.8)], outline=(80, 255, 80), width=2)
    dr.text((6, 4), '%s  (%s, %s laps)' % (d['name'], d['series'], d['laps']), fill=(255, 255, 255))
    img.save('%s/%s.png' % (AUD, d['id']))


def main():
    only = sys.argv[1] if len(sys.argv) > 1 else ''
    rows = []
    offline = 0
    for path in sorted(glob.glob(AUD + '/builtin_*.json')):
        if only and only not in path:
            continue
        if 'map_min' not in json.load(open(path, encoding='utf8')):
            offline += 1	# written by test/checkproj/tests/style_dump.gd, not the game: no ground / map data to check
            continue
        rows.append(audit(path))
    if offline:
        print('skipped %d offline dump(s): run test/probe_dumpall.gd in the game for the full check' % offline)
    out = ['# Track audit', '', '| track | laps | line max turn deg/m | issues | notes |', '|---|---|---|---|---|']
    bad = 0
    for tid, d, issues, notes, worst in rows:
        bad += 1 if issues else 0
        out.append('| %s | %s | %.0f | %s | %s |' % (tid.replace('builtin_', ''), d['laps'], worst, '<br>'.join(issues) or 'ok', '<br>'.join(notes)))
        print('%-40s laps %-2s %s' % (tid.replace('builtin_', ''), d['laps'], ' | '.join(issues) if issues else 'ok'))
    out.append('')
    out.append('%d of %d tracks with issues' % (bad, len(rows)))
    open(AUD + '/REPORT.md', 'w', encoding='utf8').write('\n'.join(out))
    print('%d of %d tracks with issues' % (bad, len(rows)))
    coarse = [os.path.basename(p_)[8:-5] for p_ in sorted(glob.glob(AUD + '/builtin_*.json')) if (not only or only in p_) and not (
        os.path.exists(os.path.join(AUD, '_line_' + os.path.basename(p_))) and
        os.path.getmtime(os.path.join(AUD, '_line_' + os.path.basename(p_))) >= os.path.getmtime(p_))]
    if coarse:
        # The dump's line is every other point: kinks and misses found on it can be false (2026-12-18: two were).
        print('WARNING: %d track(s) checked on the coarse dump line, run test/checkproj/tests/line_audit.gd first: %s'
              % (len(coarse), ', '.join(coarse[:8]) + (' ...' if len(coarse) > 8 else '')))


if __name__ == '__main__':
    main()
