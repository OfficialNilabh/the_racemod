"""Racing-line QA metrics (2026-12-21). Reads the dumps test/line_qa.gd wrote and scores every line.

  python tools/qa_line_metrics.py <run> [--src tracks|ai|beginner|all] [--plots N] [--shots N]

Inputs:  test/line_qa/<run>/tracks/*.json (built lines), ai/*.json (AI-flown lines), beginner/*.json (editor layouts).
Outputs: test/line_qa/<run>/summary.json   per line: every flaw kind with count + worst value + where, score 0-100;
                                          totals per kind; the worst cases per kind.
         test/line_qa/<run>/plots/*.png   top view + zoom + height profile of the worst cases (flaw ringed red).
         test/line_qa/<run>/shots.json    camera views of the worst cases for `qa_line_run.py --mode shots`.
         test/line_qa/<run>/report.txt    the same as text.

Scale: L = max(scale_hint, 0.6) (5 inch 3.0 m, micro 1.52 m, whoop 0.6 m); dr = drone radius (0.135 / 0.069 / 0.045).
Flaw kinds (and what counts):
  gate_missed      timed opening not crossed inside, the way it is flown (wrong_way if only crossed backwards)
  order            fewer openings crossed in race order than there are
  gate_clip        crossed inside but closer than dr to the frame edge (value: margin m)
  gate_oblique     crossing more than 55 deg off square (the frame's depth, a pilot never does it)
  through_structure  a line segment passes through a track piece's collider (value: item)
  through_map      a line segment passes through the map (ground, walls, roof, fence, net)
  clips_structure  a drone-sized ball on the line overlaps a piece's collider (not counted where through_structure)
  underground      line below the map's ground (value: depth)
  too_low          line under 0.25 m (x L/3) above the ground away from openings
  ceiling          whoop room: over the room's top less a drone
  kink             direction change > 30 deg within 0.1 L each side (value: deg)
  tight_turn       turn radius (over +-0.35 L) under 0.2 L, e.g. < 0.6 m for a 5 inch (value: radius)
  zigzag           left-right-left wiggle: opposite turns (radius < 1.2 L) within 1 L of each other
  loop             >= 300 deg of turning more than the stretch needs between two route elements, no 360 / split-S /
                   power-loop asked there and not the same gate or stack again (value: extra deg; flat or vertical)
  flag_full_loop   the line winds > 300 deg round a flag that has no "orbit" (360) asked
  flag_wrong_side  winds the other way round a flag than its race order says (|winding| > 45 deg)
  detour           the stretch between two route elements is much longer than it needs (value: extra m)
  swing            the stretch bulges far sideways off the straight between its ends (value: m beyond allowance)
  knot             the line crosses itself in the top view at nearly the same height within a short stretch
  window_jump      inside one gate-to-gate leg the line passes within 0.5 L of a later point of the same leg, so the
                   race view's "nearest point" can jump ahead / hide part of the line (value: jump m)
  seam             lap end does not meet its start smoothly (value: deg / m)
  runup_join       start-pad run-up meets the lap with a gap or a turn (value: deg)
  runup_*          kink / tight / underground / through on the run-up
  high             more than 1.5 L above the tallest piece of the track
  unstable         a 5 cm move or 2-3 deg turn of one piece moves the line > max(0.25 L, 0.5 m) (value: m)
  nondeterministic same track built twice gives different lines
"""
import json, math, os, sys, glob, argparse
import numpy as np

ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'

# How bad each kind looks to a player (penalty per event, capped per kind) - for the score and the ranking.
WEIGHT = {
    'through_structure': 12, 'through_map': 12, 'underground': 12, 'gate_missed': 15, 'order': 10, 'ceiling': 8,
    'loop': 8, 'flag_full_loop': 8, 'knot': 7, 'detour': 6, 'swing': 6, 'flag_wrong_side': 8,
    'kink': 5, 'zigzag': 5, 'seam': 5, 'runup_join': 5, 'window_jump': 4,
    'tight_turn': 3, 'gate_clip': 3, 'clips_structure': 3, 'gate_oblique': 3, 'too_low': 2, 'high': 3,
    'unstable': 4, 'nondeterministic': 6,
    'runup_kink': 4, 'runup_tight_turn': 2, 'runup_underground': 10, 'runup_through_structure': 10, 'runup_through_map': 10,
    'runup_too_low': 1, 'runup_clips_structure': 2,
}
CAP = 30


def v3(a):
    return np.array([float(a[0]), float(a[1]), float(a[2])])


def arc(P):
    d = np.linalg.norm(np.diff(P, axis=0), axis=1)
    return np.concatenate([[0.0], np.cumsum(d)])


def resample(P, ds):
    S = arc(P)
    if S[-1] < ds * 2:
        return P.copy(), S
    n = int(round(S[-1] / ds))
    s = np.linspace(0, S[-1], n + 1)
    Q = np.stack([np.interp(s, S, P[:, k]) for k in range(3)], axis=1)
    return Q, s


def events(mask, S, vals=None, worst='max', min_gap=1):
    """Contiguous runs of True -> [(i_start, i_end, i_worst)]."""
    out = []
    idx = np.nonzero(mask)[0]
    if len(idx) == 0:
        return out
    start = prev = idx[0]
    for i in list(idx[1:]) + [None]:
        if i is None or i - prev > min_gap:
            seg = np.arange(start, prev + 1)
            if vals is not None:
                w = seg[np.argmax(vals[seg])] if worst == 'max' else seg[np.argmin(vals[seg])]
            else:
                w = seg[len(seg) // 2]
            out.append((int(start), int(prev), int(w)))
            if i is not None:
                start = i
        prev = i if i is not None else prev
    return out


class Line:
    def __init__(self, d, part='lap'):
        self.d = d
        self.hint = float(d['hint'])
        self.L = max(self.hint, 0.6)
        self.dr = float(d.get('drone_radius', 0.135))
        self.P = np.array(d[part], dtype=float) if d.get(part) else np.zeros((0, 3))
        self.S = arc(self.P) if len(self.P) > 1 else np.zeros(len(self.P))


def angle(u, v):
    nu = np.linalg.norm(u, axis=-1)
    nv = np.linalg.norm(v, axis=-1)
    c = np.sum(u * v, axis=-1) / np.maximum(nu * nv, 1e-12)
    return np.degrees(np.arccos(np.clip(c, -1, 1)))


def turn_profile(Q, w, closed):
    """Angle between the chords of length ~w either side of each point (uniform Q), and the turn radius."""
    n = len(Q)
    ds = np.linalg.norm(Q[1] - Q[0]) if n > 1 else 1.0
    k = max(int(round(w / max(ds, 1e-6))), 1)
    if closed:
        A = Q[(np.arange(n) - k) % (n - 1)] if n > 1 else Q
        B = Q[(np.arange(n) + k) % (n - 1)] if n > 1 else Q
    else:
        A = Q[np.clip(np.arange(n) - k, 0, n - 1)]
        B = Q[np.clip(np.arange(n) + k, 0, n - 1)]
    ang = angle(Q - A, B - Q)
    if not closed:
        ang[:k] = 0
        ang[-k:] = 0
    rad = np.where(ang > 1e-3, (k * ds) / np.maximum(np.radians(ang), 1e-9), np.inf)
    return ang, rad, k


def signed_turn_h(Q, k, closed):
    n = len(Q)
    if closed:
        A = Q[(np.arange(n) - k) % (n - 1)]
        B = Q[(np.arange(n) + k) % (n - 1)]
    else:
        A = Q[np.clip(np.arange(n) - k, 0, n - 1)]
        B = Q[np.clip(np.arange(n) + k, 0, n - 1)]
    u = (Q - A)[:, [0, 2]]
    v = (B - Q)[:, [0, 2]]
    cross = u[:, 0] * v[:, 1] - u[:, 1] * v[:, 0]
    dot = np.sum(u * v, axis=1)
    return np.degrees(np.arctan2(cross, dot))  # + = turning one way in the top view


def crossings(P, S, node):
    """Crossings of a cp node's plane: [(s, inside, forward, x, y, seg_i, tangent)]."""
    xf = node['xf']
    o, X, Y, Z = v3(xf['o']), v3(xf['x']), v3(xf['y']), v3(xf['z'])
    half = np.array(node['size'], dtype=float) * 0.5
    ell = int(node.get('shape', 1)) % 10 in (0, 2)
    dz = (P - o) @ Z
    out = []
    neg = dz < 0
    idx = np.nonzero(neg[:-1] != neg[1:])[0]
    for i in idx:
        t = dz[i] / (dz[i] - dz[i + 1]) if dz[i] != dz[i + 1] else 0.0
        h = P[i] + (P[i + 1] - P[i]) * t
        lx, ly = (h - o) @ X, (h - o) @ Y
        if ell:
            inside = (lx / max(half[0], 1e-3)) ** 2 + (ly / max(half[1], 1e-3)) ** 2 <= 1.0
            margin = (1.0 - math.hypot(lx / max(half[0], 1e-3), ly / max(half[1], 1e-3))) * min(half)
        else:
            inside = abs(lx) <= half[0] and abs(ly) <= half[1]
            margin = min(half[0] - abs(lx), half[1] - abs(ly))
        tan = P[i + 1] - P[i]
        out.append({'s': S[i] + np.linalg.norm(P[i + 1] - P[i]) * t, 'inside': bool(inside), 'fwd': bool(dz[i + 1] > dz[i]),
                    'margin': float(margin), 'i': int(i), 'tan': tan / max(np.linalg.norm(tan), 1e-9), 'at': h, 'Z': Z})
    return out


def analyse(d, src):
    flaws = {}
    L = max(float(d['hint']), 0.6)
    dr = float(d.get('drone_radius', 0.135))
    hint = float(d['hint'])

    def add(kind, value, at, text, s=None, worse='max'):
        f = flaws.setdefault(kind, {'count': 0, 'worst': None, 'events': []})
        f['count'] += 1
        ev = {'value': round(float(value), 3), 'at': [round(float(x), 2) for x in at], 'text': text}
        if s is not None:
            ev['s'] = round(float(s), 2)
        f['events'].append(ev)
        if f['worst'] is None or (value > f['worst'] if worse == 'max' else value < f['worst']):
            f['worst'] = round(float(value), 3)

    if not d.get('lap') or len(d['lap']) < 4:
        add('gate_missed', 99, d.get('spawn', [0, 0, 0]), 'no racing line at all')
        return flaws, {}
    P = np.array(d['lap'], dtype=float)
    S = arc(P)
    lap = S[-1]
    nodes = d['nodes']
    cps = [n for n in nodes if n['type'] == 'cp' and 'xf' in n]
    marks = [(k, n) for k, n in enumerate(nodes) if n['type'] == 'mark']
    items = d.get('items', [])
    zone = d.get('zone')
    info = {'lap': round(lap, 1), 'cps': len(cps), 'flags': len(marks), 'L': L}

    # ---- openings: crossings, order, clip, oblique
    allx = [crossings(P, S, n) for n in cps]
    m = len(cps)
    # Race order: start from a good crossing of the first opening, then each next one later along the lap.
    best_n, best_seq = -1, []
    starts = [c for c in allx[0] if c['inside'] and (c['fwd'] or cps[0].get('either'))] if m else []
    for c0 in starts or [None]:
        if c0 is None:
            break
        at = c0['s']
        seq = [c0]
        for k in range(1, m):
            cand = []
            for c in allx[k]:
                if not c['inside'] or not (c['fwd'] or cps[k].get('either')):
                    continue
                s2 = c['s'] if c['s'] > at + 1e-3 else c['s'] + lap
                if s2 <= c0['s'] + lap + 1e-3:
                    cand.append((s2, c))
            if not cand:
                break
            s2, c = min(cand, key=lambda t: t[0])
            at = s2
            seq.append(c)
        if len(seq) > best_n:
            best_n, best_seq = len(seq), seq
    if m and best_n < m:
        add('order', m - max(best_n, 0), cps[min(max(best_n, 0), m - 1)]['pos'], '%d of %d openings crossed in race order' % (max(best_n, 0), m))
    used = {}
    for k, n in enumerate(cps):
        good = [c for c in allx[k] if c['inside'] and (c['fwd'] or n.get('either'))]
        if not good:
            back = [c for c in allx[k] if c['inside'] and not c['fwd']]
            near = float(np.min(np.linalg.norm(P - v3(n['pos']), axis=1)))
            add('gate_missed', near, n['pos'], 'slot %d (item %s) not flown through%s; line passes %.2f m from its centre' % (n['slot'], n.get('item'), ' (crossed backwards)' if back else '', near))
            continue
        c = best_seq[k] if k < len(best_seq) else max(good, key=lambda c: c['margin'])
        used[k] = c
        if c['margin'] < dr:
            add('gate_clip', c['margin'], c['at'], 'slot %d: crosses %.2f m from the frame edge (drone radius %.2f)' % (n['slot'], c['margin'], dr), c['s'], 'min')
        obl = float(angle(c['tan'], c['Z'] if c['fwd'] else -c['Z']))
        if obl > 55:
            add('gate_oblique', obl, c['at'], 'slot %d: crossed %.0f deg off square' % (n['slot'], obl), c['s'])
    info['crossed_in_order'] = max(best_n, 0)

    # ---- physics (game only): through pieces / map, balls, ground
    def phys(part, prefix, PP, SS):
        gate_items = {int(n.get('item', -1)) for n in cps}
        hits = d.get(part + '_ray', [])
        seen = set()
        for h in hits:
            key = (h['what'], int(h['i']) // max(int(0.5 * L / max(np.median(np.diff(SS)) if len(SS) > 2 else 1, 1e-3)), 1))
            if key in seen:
                continue
            seen.add(key)
            kind = 'through_structure' if int(h.get('item', -1)) >= 0 else 'through_map'
            i = min(int(h['i']), len(SS) - 1)
            add(prefix + kind, int(h.get('item', -1)), h['at'], '%s: segment %d hits %s' % (part, h['i'], h['what']), SS[i])
        ray_i = {int(h['i']) for h in hits}
        bh = [h for h in d.get(part + '_ball', []) if int(h.get('item', -1)) >= 0 and not any(abs(int(h['i']) - r) < 3 for r in ray_i)]
        if bh:
            mask = np.zeros(len(PP), bool)
            what = {}
            for h in bh:
                mask[int(h['i'])] = True
                what[int(h['i'])] = h['what']
            for a, b, w in events(mask, SS, min_gap=2):
                add(prefix + 'clips_structure', SS[b] - SS[a], PP[w], '%s: drone-sized ball touches %s over %.2f m' % (part, what[w], SS[b] - SS[a]), SS[w])
        g = np.array(d.get(part + '_ground', []), dtype=float)
        if len(g) == len(PP):
            clear = PP[:, 1] - g
            low_lim = 0.25 * min(hint / 3.0, 1.0)
            # Inside a low opening the clearance is the opening's: skip 0.6 m round each crossing.
            near_gate = np.zeros(len(PP), bool)
            if prefix == '':
                for c in used.values():
                    near_gate |= np.abs(SS - c['s']) < 0.6
            for a, b, w in events(clear < -0.02, SS, -clear):
                add(prefix + 'underground', -clear[w], PP[w], '%s: %.2f m under the ground over %.1f m' % (part, -clear[w], SS[b] - SS[a]), SS[w])
            mlow = (clear >= -0.02) & (clear < low_lim) & ~near_gate
            if prefix == 'runup_':
                mlow &= SS > 2.0  # take-off from the pad
            for a, b, w in events(mlow, SS, -clear):
                add(prefix + 'too_low', clear[w], PP[w], '%s: %.2f m above the ground over %.1f m' % (part, clear[w], SS[b] - SS[a]), SS[w], 'min')
        if d.get('ceiling') is not None:
            top = float(d['ceiling'])
            for a, b, w in events(PP[:, 1] > top - dr, SS, PP[:, 1]):
                add(prefix + 'ceiling' if prefix == '' else prefix + 'through_map', PP[w, 1] - top, PP[w], '%s: %.2f m from the room top (%.2f)' % (part, top - PP[w, 1], top), SS[w])
    phys('lap', '', P, S)
    R = np.array(d['run'], dtype=float) if d.get('run') and len(d['run']) > 1 else None
    if R is not None:
        phys('run', 'runup_', R, arc(R))

    # ---- shape: kinks, tight turns, zigzags (uniform resample)
    ds = 0.03 * L
    Q, s = resample(P, ds)
    ang_k, rad_k, kk = turn_profile(Q, 0.1 * L, True)
    for a, b, w in events(ang_k > 30, s, ang_k):
        add('kink', ang_k[w], Q[w], 'turns %.0f deg within %.2f m' % (ang_k[w], 0.1 * L), s[w])
    ang_t, rad_t, kt = turn_profile(Q, 0.35 * L, True)
    r_tight = 0.2 * L
    for a, b, w in events(rad_t < r_tight, s, rad_t, 'min'):
        add('tight_turn', rad_t[w], Q[w], 'turn radius %.2f m (limit %.2f) over %.1f m' % (rad_t[w], r_tight, s[b] - s[a]), s[w], 'min')
    sh = signed_turn_h(Q, kt, True)
    # Horizontal-only curvature radius from the signed angle.
    with np.errstate(divide='ignore'):
        rh = np.where(np.abs(sh) > 1e-3, (kt * ds) / np.radians(np.abs(sh)), np.inf)
    strong = rh < 1.2 * L
    sign = np.sign(sh) * strong
    # Peaks of strong turning, by sign, then opposite neighbours close together.
    peaks = []
    for a, b, w in events(sign > 0, s, -rh):
        peaks.append((s[w], 1, w))
    for a, b, w in events(sign < 0, s, -rh):
        peaks.append((s[w], -1, w))
    peaks.sort()
    zz = []
    for j in range(len(peaks) - 2):
        (s0, g0, w0), (s1, g1, w1), (s2, g2, w2) = peaks[j], peaks[j + 1], peaks[j + 2]
        if g0 != g1 and g1 != g2 and s2 - s0 < 2.0 * L:
            zz.append((s2 - s0, w1))
    last = -1e9
    for span, w in zz:
        if s[w] - last > L:
            add('zigzag', span, Q[w], 'left-right-left within %.2f m' % span, s[w], 'min')
            last = s[w]

    # ---- stretches between route elements: loops, detours, swings
    elem = []   # (s, kind, node index, text, item)
    for k, n in enumerate(cps):
        if k in used:
            elem.append((used[k]['s'], 'cp', n, 'slot %d' % n['slot']))
    node_s = d.get('node_s', [])
    for k, n in marks:
        if k < len(node_s) and node_s[k] is not None and node_s[k] >= 0:
            elem.append((float(node_s[k]) % lap if lap > 0 else 0.0, 'mark', n, 'flag slot %d' % n['slot']))
    elem.sort(key=lambda e: e[0])
    tang = np.gradient(Q, axis=0)
    tn = tang / np.maximum(np.linalg.norm(tang, axis=1, keepdims=True), 1e-9)
    step_ang = np.concatenate([[0.0], angle(tn[:-1], tn[1:])])
    cum_turn = np.cumsum(step_ang)
    head = np.degrees(np.arctan2(tn[:, 2], tn[:, 0]))

    def at_s(x):
        return int(np.clip(np.searchsorted(s, x % lap if lap > 0 else 0), 0, len(s) - 1))

    def is_pair_same(a, b):
        ia, ib = a.get('item'), b.get('item')
        if ia is None or ib is None:
            return False
        if ia == ib:
            return True
        pa, pb = v3(a['pos']), v3(b['pos'])
        return abs(pa[0] - pb[0]) < 0.6 and abs(pa[2] - pb[2]) < 0.6  # stack levels
    for j in range(len(elem)):
        sa, ka, na, ta = elem[j]
        sb, kb, nb, tb = elem[(j + 1) % len(elem)]
        if j + 1 == len(elem):
            sb += lap
        if sb - sa < 0.3:
            continue
        ia, ib = at_s(sa + 0.05), at_s(sb - 0.05)
        if ib >= ia:
            total = cum_turn[ib] - cum_turn[ia]
            seg = Q[ia:ib + 1]
        else:
            total = (cum_turn[-1] - cum_turn[ia]) + cum_turn[ib]
            seg = np.concatenate([Q[ia:], Q[:ib + 1]])
        net = float(angle(tn[ia], tn[ib]))
        extra = total - net
        asked = bool(nb.get('orbit') or na.get('orbit') or na.get('loop_over') or nb.get('split_s') or nb.get('loop_over') or na.get('split_s'))
        same = kb == 'cp' and ka == 'cp' and is_pair_same(na, nb)
        # Flat or vertical: how much the heading turned in the top view.
        hseg = np.unwrap(np.radians(head[ia:ib + 1] if ib >= ia else np.concatenate([head[ia:], head[:ib + 1]])))
        flat_turn = float(np.degrees(np.sum(np.abs(np.diff(hseg))))) if len(hseg) > 1 else 0.0
        mid = seg[len(seg) // 2]
        if extra >= 300 and not asked and not same:
            kind = 'flat' if flat_turn > 0.6 * total else 'vertical'
            add('loop', extra, mid, '%s -> %s: %.0f deg of turning, %.0f needed (%s loop)' % (ta, tb, total, net, kind), sa)
        dist = float(np.linalg.norm(v3(Q[ia]) - v3(Q[ib])))
        length = sb - sa
        allow = dist * 1.35 + math.radians(max(net, 0)) * 0.6 * L + 1.5 * L + (2 * math.pi * 0.6 * L if (asked or same) else 0)
        if length > allow and length - allow > 0.5 * L:
            add('detour', length - allow, mid, '%s -> %s: %.1f m of line for %.1f m apart (allowance %.1f)' % (ta, tb, length, dist, allow), sa)
        # Sideways bulge off the chord in the top view.
        a2, b2 = seg[0][[0, 2]], seg[-1][[0, 2]]
        ch = b2 - a2
        cl = np.linalg.norm(ch)
        if cl > 1e-3 and len(seg) > 2:
            nrm = np.array([-ch[1], ch[0]]) / cl
            off = np.abs((seg[:, [0, 2]] - a2) @ nrm)
            along = (seg[:, [0, 2]] - a2) @ (ch / cl)
            over = np.maximum(np.maximum(-along, along - cl), 0)
            bulge = float(np.max(np.hypot(off, over)))
            lim = 0.45 * cl + 1.6 * L + (0.9 * L if (asked or same or kb == 'mark' or ka == 'mark') else 0)
            if bulge > lim and bulge > 2.0 * L:
                w = int(np.argmax(np.hypot(off, over)))
                add('swing', bulge - lim, seg[w], '%s -> %s: swings %.1f m off the straight between them (%.1f m apart, allowance %.1f)' % (ta, tb, bulge, cl, lim), sa)

    # ---- flags: winding round the pole between the gates either side
    gate_s_list = sorted(c['s'] for c in used.values())
    for k, n in marks:
        if k >= len(node_s) or node_s[k] is None or node_s[k] < 0 or not gate_s_list:
            continue
        sm = float(node_s[k]) % lap
        # The flag's own stretch: from the route element before it to the one after it (a gate-to-gate window
        # holds every other flag of a slalom too, and the line's turns round those wind round this pole as well).
        es = sorted(e[0] for e in elem if e[2] is not n)
        s0 = max([g for g in es if g <= sm - 1e-3], default=(es[-1] - lap) if es else sm - lap * 0.5)
        s1 = min([g for g in es if g > sm + 1e-3], default=(es[0] + lap) if es else sm + lap * 0.5)
        pole = v3(n['pos'])
        i0, i1 = at_s(s0), at_s(s1)
        seg = Q[i0:i1 + 1] if i1 >= i0 else np.concatenate([Q[i0:], Q[:i1 + 1]])
        vv = seg[:, [0, 2]] - pole[[0, 2]]
        a1 = np.arctan2(vv[:, 1], vv[:, 0])
        swept = float(np.degrees(np.sum(np.angle(np.exp(1j * np.diff(a1))))))
        # Godot: +x east, +z south, y up. Looking down (y up) a counter-clockwise turn round the pole in the x-z plane
        # with z south... keep the raceaudit convention: left = (prev x v).y > 0 = v1.z*v2.x - v1.x*v2.z > 0.
        cross = vv[:-1, 1] * vv[1:, 0] - vv[:-1, 0] * vv[1:, 1]
        dots = np.sum(vv[:-1] * vv[1:], axis=1)
        swept = float(np.degrees(np.sum(np.arctan2(cross, dots))))
        left = swept > 0
        want_left = str(n.get('side', 'left')) == 'left'
        near = float(np.min(np.linalg.norm(vv, axis=1)))
        # A loop round the flag: the line turns (3D tangent) >= 300 deg more than it needs from the element before
        # the flag to the one after it (a hairpin round a pole winds ~360 deg round it but turns only 180).
        # Only the part of the stretch near this pole (the closest pass, out to 3x that distance or 1.5 L): turns
        # round the neighbouring flags (an asked 360 one element before) stay out of it.
        ia2, ib2 = at_s(s0 + 0.05), at_s(s1 - 0.05)
        idxs = np.arange(ia2, ib2 + 1) if ib2 >= ia2 else np.concatenate([np.arange(ia2, len(Q)), np.arange(0, ib2 + 1)])
        if len(idxs) > 3:
            dh = np.linalg.norm(Q[idxs][:, [0, 2]] - pole[[0, 2]], axis=1)
            c0 = int(np.argmin(dh))
            rl = max(3.0 * dh[c0], 1.5 * L)
            lo_, hi_ = c0, c0
            while lo_ > 0 and dh[lo_ - 1] < rl:
                lo_ -= 1
            while hi_ < len(idxs) - 1 and dh[hi_ + 1] < rl:
                hi_ += 1
            ia2, ib2 = int(idxs[lo_]), int(idxs[hi_])
        if s1 - s0 > 0.3:
            tot_turn = (cum_turn[ib2] - cum_turn[ia2]) if ib2 >= ia2 else (cum_turn[-1] - cum_turn[ia2]) + cum_turn[ib2]
            net_turn = float(angle(tn[ia2], tn[ib2]))
            prev_cp = next((e for e in reversed(elem) if e[0] < sm - 1e-3 and e[1] == 'cp'), None)
            nxt_cp = next((e for e in elem if e[0] > sm + 1e-3 and e[1] == 'cp'), None)
            same_gate = prev_cp is not None and nxt_cp is not None and prev_cp[2].get('item') == nxt_cp[2].get('item')
            asked = any(bool(e[2].get(k)) for e in (prev_cp, nxt_cp) if e is not None for k in ('loop_over', 'split_s'))
            if tot_turn - net_turn >= 300 and not n.get('orbit') and not same_gate and not asked:
                kind_ = 'drawn' if n.get('arc') is False else ('mounted' if n.get('mounted') else 'auto')
                add('flag_full_loop', tot_turn - net_turn, n['pos'], 'flag slot %d (%s turn): the line turns %.0f deg round it where %.0f would do (no 360 asked)' % (n['slot'], kind_, tot_turn, net_turn), sm)
        if left != want_left and abs(swept) > 45:
            add('flag_wrong_side', abs(swept), n['pos'], 'flag slot %d: passed on the %s (winds %.0f deg), race order says %s' % (n['slot'], 'left' if left else 'right', swept, n.get('side')), sm)

    # ---- knots: top-view self-crossings at about the same height within a short stretch
    step = max(1, int(round(0.15 * L / ds)))
    K = Q[::step]
    ks = s[::step]
    A2 = K[:-1][:, [0, 2]]
    B2 = K[1:][:, [0, 2]]
    nseg = len(A2)
    found = 0
    if nseg > 3:
        lo = np.minimum(A2, B2)
        hi = np.maximum(A2, B2)
        for i in range(nseg):
            cand = np.nonzero((lo[:, 0] <= hi[i, 0]) & (hi[:, 0] >= lo[i, 0]) & (lo[:, 1] <= hi[i, 1]) & (hi[:, 1] >= lo[i, 1]))[0]
            cand = cand[cand > i + 1]
            for jj in cand:
                if i == 0 and jj == nseg - 1:
                    continue
                p, r = A2[i], B2[i] - A2[i]
                q, t2 = A2[jj], B2[jj] - A2[jj]
                den = r[0] * t2[1] - r[1] * t2[0]
                if abs(den) < 1e-12:
                    continue
                u = ((q[0] - p[0]) * t2[1] - (q[1] - p[1]) * t2[0]) / den
                w2 = ((q[0] - p[0]) * r[1] - (q[1] - p[1]) * r[0]) / den
                if 0 <= u <= 1 and 0 <= w2 <= 1:
                    y1 = K[i, 1] + (K[i + 1, 1] - K[i, 1]) * u
                    y2 = K[jj, 1] + (K[jj + 1, 1] - K[jj, 1]) * w2
                    gap = ks[jj] - ks[i]
                    gap = min(gap, lap - gap)
                    if abs(y1 - y2) < 0.25 * L and gap < 8 * L:
                        # An asked 360 round a flag crosses itself by design.
                        xy = p + r * u
                        orbit_near = any(n.get('orbit') and np.linalg.norm(v3(n['pos'])[[0, 2]] - xy) < 2.5 * L for _, n in marks)
                        if not orbit_near:
                            add('knot', gap, [xy[0], y1, xy[1]], 'line crosses itself %.1f m further on at %.2f m height difference' % (gap, abs(y1 - y2)), ks[i], 'min')
                            found += 1
                if found > 20:
                    break
            if found > 20:
                break

    # ---- race view: nearest-point jumps inside a gate-to-gate leg
    if len(gate_s_list) >= 2:
        sub = max(1, int(round(0.1 * L / ds)))
        Qs, ss = Q[::sub], s[::sub]
        for j in range(len(gate_s_list)):
            a0 = gate_s_list[j]
            b0 = gate_s_list[(j + 1) % len(gate_s_list)] + (lap if j + 1 == len(gate_s_list) else 0)
            sel = np.nonzero(((ss >= a0) & (ss <= b0)) | ((ss + lap >= a0) & (ss + lap <= b0)))[0]
            if len(sel) < 4:
                continue
            sl = np.where(ss[sel] >= a0, ss[sel], ss[sel] + lap)
            order_ = np.argsort(sl)
            sel, sl = sel[order_], sl[order_]
            pts = Qs[sel]
            Dm = np.linalg.norm(pts[:, None, :] - pts[None, :, :], axis=2)
            gapm = sl[None, :] - sl[:, None]
            bad = (Dm < 0.5 * L) & (gapm > 3.0 * L)
            if bad.any():
                ii, jj = np.nonzero(bad)
                w = int(np.argmax(gapm[ii, jj]))
                add('window_jump', gapm[ii[w], jj[w]], pts[ii[w]], 'between gates %d and %d the line comes back within %.2f m of itself %.1f m later' % (j, (j + 1) % len(gate_s_list), Dm[ii[w], jj[w]], gapm[ii[w], jj[w]]), sl[ii[w]])

    # ---- seam and run-up join
    gap = float(np.linalg.norm(P[-1] - P[0]))
    t_end = P[-1] - P[-2]
    t_start = P[1] - P[0]
    seam = float(angle(t_end, t_start))
    if gap > 0.05 or seam > 20:
        add('seam', max(seam, gap * 100), P[0], 'lap ends %.2f m from its start, turning %.0f deg at the join' % (gap, seam), 0.0)
    if R is not None and len(R) > 2:
        jg = float(np.min(np.linalg.norm(P - R[-1], axis=1)))
        j = int(np.argmin(np.linalg.norm(P - R[-1], axis=1)))
        tr = R[-1] - R[-2]
        tl = P[(j + 1) % (len(P) - 1)] - P[j]
        ja = float(angle(tr, tl))
        if jg > 0.1 or ja > 20:
            add('runup_join', ja if jg <= 0.1 else ja + jg * 100, R[-1], 'run-up meets the lap %.2f m off, turning %.0f deg' % (jg, ja))
        RQ, rs = resample(R, ds)
        if len(RQ) > 10:
            ra, rr, _ = turn_profile(RQ, 0.1 * L, False)
            for a, b, w in events(ra > 30, rs, ra):
                add('runup_kink', ra[w], RQ[w], 'run-up turns %.0f deg within %.2f m' % (ra[w], 0.1 * L), rs[w])
            ra2, rr2, _ = turn_profile(RQ, 0.35 * L, False)
            for a, b, w in events(rr2 < r_tight, rs, rr2, 'min'):
                add('runup_tight_turn', rr2[w], RQ[w], 'run-up turn radius %.2f m' % rr2[w], rs[w], 'min')

    # ---- far above everything
    tops = [float(it['o'][1]) + float(it['box'][4]) for it in items] or [float(d.get('floor', 0)) + 2.5]
    hmax = max(tops) + 1.5 * L
    for a, b, w in events(P[:, 1] > hmax, S, P[:, 1]):
        add('high', P[w, 1] - max(tops), P[w], '%.1f m above the tallest piece' % (P[w, 1] - max(tops)), S[w])

    # ---- stability
    st = d.get('stability')
    if st:
        if not st.get('rebuild_same', True) and st.get('rebuild_dev', 0) > 0.001:
            add('nondeterministic', st.get('rebuild_dev', 0), P[0], 'same track built twice: lines differ by %.3f m' % st.get('rebuild_dev', 0))
        lim = max(0.25 * L, 0.5)
        for e in st.get('edits', []):
            if e['dev'] > lim:
                it = items[e['item']] if e['item'] < len(items) else {'o': P[0]}
                add('unstable', e['dev'], it['o'], '%s on item %d moves the line up to %.2f m (lap %.1f -> %.1f m)' % (e['edit'], e['item'], e['dev'], e['len_a'], e['len_b']))
    ed = d.get('edit')
    if ed and ed.get('dev', 0) > max(0.25 * L, 0.5) and ed['what'] != 'move_1m':
        add('unstable', ed['dev'], P[0], 'beginner %s: the line moves up to %.2f m' % (ed['what'], ed['dev']))
    if ed and ed['what'] == 'move_1m' and ed.get('dev', 0) > max(3.0 * L, 6.0):
        add('unstable', ed['dev'], P[0], 'beginner move 1 m: the line moves up to %.2f m' % ed['dev'])
    return flaws, info


def score(flaws):
    pen = 0.0
    for k, f in flaws.items():
        pen += min(WEIGHT.get(k, 3) * f['count'], CAP)
    return max(0.0, 100.0 - pen)


# ---------------------------------------------------------------------------------------------------- plots

def plot(d, flaw_kind, ev, path):
    from PIL import Image, ImageDraw
    P = np.array(d['lap'], dtype=float)
    R = np.array(d['run'], dtype=float) if d.get('run') else np.zeros((0, 3))
    L = max(float(d['hint']), 0.6)
    W = 1500
    allp = np.concatenate([P, R]) if len(R) else P
    x0, x1 = allp[:, 0].min() - 2 * L, allp[:, 0].max() + 2 * L
    z0, z1 = allp[:, 2].min() - 2 * L, allp[:, 2].max() + 2 * L
    sc = min(700 / max(x1 - x0, 1e-3), 700 / max(z1 - z0, 1e-3))
    img = Image.new('RGB', (W, 1000), (22, 26, 30))
    dr_ = ImageDraw.Draw(img)

    def items_draw(tp, clip=None):
        for it in d.get('items', []):
            o, X, Z = v3(it['o']), v3(it['x']), v3(it['z'])
            b = it['box']
            cs = [o + X * b[0] + Z * b[2], o + X * b[3] + Z * b[2], o + X * b[3] + Z * b[5], o + X * b[0] + Z * b[5]]
            col = (240, 200, 60) if it['kind'] in ('flag', 'pole') else (170, 170, 190)
            pts = [tp(c) for c in cs]
            dr_.polygon(pts, outline=col)
            if it['kind'] in ('flag', 'pole'):
                c = tp(o)
                dr_.ellipse([c[0] - 3, c[1] - 3, c[0] + 3, c[1] + 3], fill=col)

    def line_draw(tp, pts, colfn, width=2):
        for i in range(len(pts) - 1):
            dr_.line([tp(pts[i]), tp(pts[i + 1])], fill=colfn(i / max(len(pts) - 1, 1)), width=width)

    def lapcol(t):
        return (int(40 + 200 * t), int(220 - 150 * t), 255)
    tp = lambda p: (20 + (p[0] - x0) * sc, 20 + (p[2] - z0) * sc)
    items_draw(tp)
    if len(R):
        line_draw(tp, R, lambda t: (120, 255, 120), 1)
    line_draw(tp, P, lapcol, 2)
    for n in d['nodes']:
        if n['type'] == 'cp':
            c = tp(v3(n['pos']))
            dz = v3(n['dir'])
            e = tp(v3(n['pos']) + dz * L * 0.6)
            dr_.line([c, e], fill=(255, 255, 255), width=1)
            dr_.text((c[0] + 4, c[1] + 2), str(n['slot']), fill=(255, 255, 255))
        elif n['type'] == 'mark':
            c = tp(v3(n['pos']))
            dr_.text((c[0] + 4, c[1] - 12), '%d%s%s' % (n['slot'], 'L' if n.get('side') == 'left' else 'R', ' 360' if n.get('orbit') else ''), fill=(255, 220, 80))
    at = v3(ev['at'])
    c = tp(at)
    dr_.ellipse([c[0] - 14, c[1] - 14, c[0] + 14, c[1] + 14], outline=(255, 40, 40), width=3)
    # Zoom (right): top view 3.5 L round the event, and below it the side view of the same box (along the line's
    # way there), each drawn on its own panel so nothing spills.
    span = 3.5 * L
    j0 = int(np.argmin(np.linalg.norm(P - at, axis=1)))
    tdir = P[(j0 + 4) % len(P)] - P[(j0 - 4) % len(P)]
    tdir[1] = 0
    tdir = tdir / max(np.linalg.norm(tdir), 1e-6) if np.linalg.norm(tdir) > 1e-6 else np.array([1.0, 0, 0])
    for panel in ('top', 'side'):
        pw, ph = (700, 440) if panel == 'top' else (700, 250)
        sub = Image.new('RGB', (pw, ph), (30, 34, 40))
        sd = ImageDraw.Draw(sub)
        if panel == 'top':
            zsc = min(pw, ph) / (2 * span)
            tz = lambda p: (pw / 2 + (p[0] - at[0]) * zsc, ph / 2 + (p[2] - at[2]) * zsc)
        else:
            zsc = pw / (2 * span)
            yc = at[1]
            tz = lambda p: (pw / 2 + ((p - at) @ tdir) * zsc, ph * 0.6 - (p[1] - yc) * zsc)
            # Ground line (zone floor).
            gy = tz(np.array([at[0], float(d.get('floor', 0.0)), at[2]]))[1]
            sd.line([(0, gy), (pw, gy)], fill=(120, 90, 60), width=2)
        box_ok = lambda p: abs(p[0] - at[0]) < span * 1.2 and abs(p[2] - at[2]) < span * 1.2
        for it in d.get('items', []):
            o, X, Z = v3(it['o']), v3(it['x']), v3(it['z'])
            if not box_ok(o):
                continue
            b2 = it['box']
            col = (240, 200, 60) if it['kind'] in ('flag', 'pole') else (170, 170, 190)
            if panel == 'top':
                cs = [o + X * b2[0] + Z * b2[2], o + X * b2[3] + Z * b2[2], o + X * b2[3] + Z * b2[5], o + X * b2[0] + Z * b2[5]]
            else:
                Y = v3(it['y'])
                cs = [o + X * b2[0] + Y * b2[1], o + X * b2[3] + Y * b2[1], o + X * b2[3] + Y * b2[4], o + X * b2[0] + Y * b2[4]]
            sd.polygon([tz(c) for c in cs], outline=col)
        for pts, colf, wd in ((R, lambda t: (120, 255, 120), 1), (P, lapcol, 3)):
            for i in range(len(pts) - 1):
                if box_ok(pts[i]):
                    sd.line([tz(pts[i]), tz(pts[i + 1])], fill=colf(i / max(len(pts) - 1, 1)), width=wd)
        c = tz(at)
        sd.ellipse([c[0] - 16, c[1] - 16, c[0] + 16, c[1] + 16], outline=(255, 40, 40), width=3)
        for n in d['nodes']:
            if n['type'] in ('cp', 'mark') and box_ok(v3(n['pos'])):
                cc = tz(v3(n['pos']))
                sd.text((cc[0] + 5, cc[1] + 3), ('slot %d' % n['slot']) + ((' ' + n.get('side', '')) if n['type'] == 'mark' else ''), fill=(255, 255, 255))
        sd.text((6, 4), '%s view, %.0f m across' % (panel, 2 * span), fill=(200, 200, 200))
        img.paste(sub, (760, 20) if panel == 'top' else (760, 470))
    # Height profile along the lap (bottom).
    S = arc(P)
    g = np.array(d.get('lap_ground', []), dtype=float)
    ymin = min(P[:, 1].min(), g.min() if len(g) else 0) - 0.5
    ymax = P[:, 1].max() + 0.5
    ty = lambda sv, y: (20 + sv / max(S[-1], 1e-3) * 1440, 980 - (y - ymin) / max(ymax - ymin, 1e-3) * 220)
    for i in range(len(P) - 1):
        dr_.line([ty(S[i], P[i, 1]), ty(S[i + 1], P[i + 1, 1])], fill=lapcol(i / len(P)), width=2)
        if len(g) == len(P):
            dr_.line([ty(S[i], g[i]), ty(S[i + 1], g[i + 1])], fill=(120, 90, 60), width=1)
    for gs in d.get('gate_s', []):
        x = ty(gs, ymin)[0]
        dr_.line([(x, 750), (x, 980)], fill=(70, 70, 70))
    if 's' in ev:
        x = ty(ev['s'], ymin)[0]
        dr_.line([(x, 750), (x, 980)], fill=(255, 40, 40), width=2)
    dr_.text((20, 740), '%s  [%s]  %s: %s' % (d['id'], d.get('line_from', ''), flaw_kind, ev['text'])[:230], fill=(255, 255, 255))
    img.save(path)


def views_for(d, ev):
    L = max(float(d['hint']), 0.6)
    at = v3(ev['at'])
    P = np.array(d['lap'], dtype=float)
    j = int(np.argmin(np.linalg.norm(P - at, axis=1)))
    t = P[(j + 3) % len(P)] - P[(j - 3) % len(P)]
    t[1] = 0
    t = t / max(np.linalg.norm(t), 1e-6)
    side = np.array([-t[2], 0, t[0]])
    top = at + np.array([0.0, 7.0 * L, 0.3 * L])
    obl = at + side * 4.0 * L - t * 3.0 * L + np.array([0, 2.5 * L, 0])
    return [{'pos': top.round(3).tolist(), 'look': at.round(3).tolist(), 'fov': 55},
            {'pos': obl.round(3).tolist(), 'look': at.round(3).tolist(), 'fov': 55}]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('run')
    ap.add_argument('--src', default='all')
    ap.add_argument('--plots', type=int, default=4)
    ap.add_argument('--shots', type=int, default=3)
    a = ap.parse_args()
    base = ROOT + a.run + '/'
    srcs = ['tracks', 'ai', 'beginner'] if a.src == 'all' else [a.src]
    out = {'run': a.run, 'lines': {}, 'totals': {}, 'worst': {}}
    cases = []
    for src in srcs:
        for f in sorted(glob.glob(base + src + '/*.json')):
            d = json.load(open(f))
            try:
                flaws, info = analyse(d, src)
            except Exception as e:  # a broken dump is a finding too
                flaws, info = {'analysis_error': {'count': 1, 'worst': 0, 'events': [{'value': 0, 'at': [0, 0, 0], 'text': repr(e)}]}}, {}
            key = '%s/%s' % (src, os.path.basename(f)[:-5])
            sc = score(flaws)
            out['lines'][key] = {'id': d['id'], 'src': src, 'line_from': d.get('line_from'), 'zone': d.get('zone'), 'owner_drawn': d.get('owner_drawn', False),
                                 'score': round(sc, 1), 'info': info,
                                 'flaws': {k: {'count': v['count'], 'worst': v['worst'], 'events': v['events'][:6]} for k, v in flaws.items()}}
            tot = out['totals'].setdefault(src, {})
            for k, v in flaws.items():
                t = tot.setdefault(k, {'events': 0, 'lines': 0})
                t['events'] += v['count']
                t['lines'] += 1
                for ev in v['events']:
                    cases.append((k, src, key, d, ev))
    # Worst cases per kind (one per line), owner-drawn lines last.
    lower_better = {'gate_clip', 'tight_turn', 'too_low', 'knot', 'zigzag', 'runup_tight_turn', 'runup_too_low'}
    by_kind = {}
    for k, src, key, d, ev in cases:
        by_kind.setdefault((src, k), []).append((key, d, ev))
    plots_dir = base + 'plots/'
    os.makedirs(plots_dir, exist_ok=True)
    for f in glob.glob(plots_dir + '*.png'):
        os.remove(f)
    shots = []
    for (src, k), lst in sorted(by_kind.items()):
        lst.sort(key=lambda t: (t[1].get('owner_drawn', False), t[2]['value'] if k in lower_better else -t[2]['value']))
        seen = set()
        top = []
        for key, d, ev in lst:
            base_key = key
            if src == 'beginner':
                for suf in ('_move_5cm', '_move_1m', '_turn_3deg'):
                    base_key = base_key.replace(suf, '')
            if base_key in seen:
                continue
            seen.add(base_key)
            top.append((key, d, ev))
            if len(top) >= 6:
                break
        out['worst'].setdefault(src, {})[k] = [{'line': key, 'value': ev['value'], 'text': ev['text'], 'at': ev['at']} for key, d, ev in top]
        for n, (key, d, ev) in enumerate(top[:a.plots]):
            name = '%s_%s_%d_%s' % (src, k, n, d['id'].replace('builtin_', ''))[:120]
            plot(d, k, ev, plots_dir + name + '.png')
            out['worst'][src][k][n]['plot'] = 'plots/' + name + '.png'
            if n < a.shots:
                sid = d['id'] if src != 'beginner' else key.split('/', 1)[1]
                if src == 'beginner' or not d.get('owner_drawn'):
                    shots.append({'name': name, 'id': sid, 'src': {'tracks': 'built', 'ai': 'ai', 'beginner': 'beginner'}[src],
                                  'views': views_for(d, ev), 'marks': [ev['at']]})
                    out['worst'][src][k][n]['shot'] = 'shots/%s_0.jpg' % name
    with open(base + 'shots.json', 'w') as f:
        json.dump(shots, f, indent=1)
    # Score summary.
    for src in srcs:
        sc = [v['score'] for v in out['lines'].values() if v['src'] == src]
        if sc:
            out.setdefault('score', {})[src] = {'mean': round(float(np.mean(sc)), 1), 'min': min(sc), 'lines': len(sc), 'clean': sum(1 for x in sc if x >= 100)}
    with open(base + 'summary.json', 'w') as f:
        json.dump(out, f, indent=1)
    lines = []
    for src in srcs:
        if src not in out['totals']:
            continue
        lines.append('== %s: %s' % (src, out.get('score', {}).get(src)))
        for k, t in sorted(out['totals'][src].items(), key=lambda kv: -WEIGHT.get(kv[0], 3) * kv[1]['lines']):
            lines.append('  %-26s %4d events on %3d lines' % (k, t['events'], t['lines']))
            for w in out['worst'][src].get(k, [])[:3]:
                lines.append('      %-60s %8.3f  %s' % (w['line'], w['value'], w['text'][:150]))
    open(base + 'report.txt', 'w').write('\n'.join(lines))
    print('\n'.join(lines))


if __name__ == '__main__':
    main()
