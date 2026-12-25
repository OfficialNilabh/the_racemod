"""Racing-line QA round 2 extra checks (2026-12-21). Run on any run's dumps, so r1 and r2 compare fairly.

  python tools/qa_line_extra.py <run> [--plots N]

1. highlight: the race view's lit window (guide.set_progress) replayed in Python on the dumped line, for a drone on
   the line ("on") and a drone cutting the corners ("cut": the line averaged over +-0.75 L). Two versions of the
   lookup: "old" = nearest point over the whole gate-to-gate stretch (r1 code), "new" = r2 code (follow window from
   the last place, -1 L .. +5 L, reset at each new stretch). Counts metres of flight where the window starts more than
   max(1.5 L, 2 m) AHEAD of the drone (the line the drone is about to fly is hidden) - "hidden_m" - and the worst jump.
   The run's follow/ dumps (in-game set_progress, r2 only) are compared with the "new" replay as a check of the replay.
2. steep: the line climbing (or diving) steeper than 60 deg over at least 0.5 L of height, away from an asked loop /
   split-S (value: deg, rise m). FPV pilots climb hard, but a racing line that goes up a wall to hop a fence, or
   stands on its tail between two gates at the same height, is not a line anyone flies.
3. guard (r2 follow/ dumps): where the map fence guard lifted the line, by how much, and over what.
Writes <run>/extra.json and <run>/extra.txt (+ plots/extra_*.png of the worst steep cases).
"""
import argparse, glob, json, math, os, sys
import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import qa_line_metrics as M
from qa_line_tracker import Tracker

ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'


def at_s(P, S, s):
    return np.stack([np.interp(s, S, P[:, k]) for k in range(3)], axis=-1)


def nearest_s(P, S, p, s0, s1, lap):
    best, bd = s0, 1e18
    for off in ([0.0] if s1 <= lap else [0.0, lap]):
        ss = S + off
        m = (ss >= s0) & (ss <= s1)
        if not m.any():
            continue
        d = np.sum((P[m] - p) ** 2, axis=1)
        i = int(np.argmin(d))
        if d[i] < bd:
            bd, best = d[i], float(ss[m][i])
    return best


def tracked_s(P, S, p, s0, s1, lap, expect, ahead_w=0.3, back_w=1.0):
    """Round-3 lookup (guide._tracked_s): nearest point once each metre along the line away from `expect` costs
    ahead_w (ahead) or back_w (back). Returns (s, distance)."""
    best, bc, bd = expect, 1e18, 0.0
    for off in ([0.0] if s1 <= lap else [0.0, lap]):
        ss = S + off
        m = (ss >= s0) & (ss <= s1)
        if not m.any():
            continue
        dist = np.sqrt(np.sum((P[m] - p) ** 2, axis=1))
        al = ss[m] - expect
        c = dist + np.where(al > 0, al * ahead_w, -al * back_w)
        i = int(np.argmin(c))
        if c[i] < bc:
            bc, best, bd = c[i], float(ss[m][i]), float(dist[i])
    return best, bd


def highlight(d):
    if not d.get('lap') or len(d['lap']) < 4 or len(d.get('gate_s', [])) < 2:
        return None
    P = np.array(d['lap'], float)
    S = M.arc(P)
    lap = float(S[-1])
    G = [float(g) for g in d['gate_s']]
    L = max(float(d['hint']), 0.6)
    hint = float(d['hint'])
    ds = 0.3 if L > 1.0 else 0.12
    out = {}
    for kind in ('on', 'cut'):
        for algo in ('old', 'new', 'trk', 'cur'):
            fkey, fs_, fp = None, -1e9, None
            trk4 = Tracker(P, S, lap, hint)
            worst, worst_s, hidden = 0.0, 0.0, 0.0
            n = int(lap / ds)
            for k in range(n):
                s = G[0] + k * ds
                sl = s % lap
                if kind == 'on':
                    p = at_s(P, S, sl)
                else:
                    p = np.mean([at_s(P, S, (s + (j - 3) / 3.0 * 0.75 * L) % lap) for j in range(7)], axis=0)
                aheads = [((g - sl) % lap) for g in G]
                cand = [(a, gi) for gi, a in enumerate(aheads) if a > 1e-4]
                nxt = min(cand)[1] if cand else 0
                prev = (nxt - 1) % len(G)
                frm, to = G[prev], G[nxt]
                if to <= frm:
                    to += lap
                lo, hi = frm, to
                if algo == 'new' and fkey == nxt and frm - 1e-3 <= fs_ <= to + 1e-3:
                    lo = max(frm, fs_ - hint * 1.0)
                    hi = min(to, fs_ + hint * 5.0)
                if algo == 'cur':
                    # Round 4 (guide._follow, ported in qa_line_tracker.py)
                    f = trk4.step(p, nxt, G)
                elif algo == 'trk':
                    # Round 3 (guide.set_progress): the drone tracked from where it was, moved on by how far it flew.
                    expect = frm
                    if fkey == nxt and frm - 1e-3 <= fs_ <= to + 1e-3:
                        expect = min(fs_ + min(float(np.linalg.norm(p - fp)), max(hint, 1.0) * 1.5), to)
                    f, fd = tracked_s(P, S, p, frm, to, lap, expect)
                    if fd > max(hint * 3.0, 4.0):
                        again = nearest_s(P, S, p, frm, to, lap)
                        if np.linalg.norm(at_s(P, S, again % lap) - p) < fd * 0.5:
                            f = again
                    fp = p
                else:
                    f = nearest_s(P, S, p, lo, hi, lap)
                fkey, fs_ = nxt, f
                err = ((f - sl + lap * 0.5) % lap) - lap * 0.5
                if err > worst:
                    worst, worst_s = err, sl
                if err > max(1.5 * L, 2.0):
                    hidden += ds
            out['%s_%s' % (algo, kind)] = {'worst': round(worst, 2), 'at_s': round(worst_s, 1), 'hidden_m': round(hidden, 1)}
    return out


def steep(d):
    if not d.get('lap') or len(d['lap']) < 4:
        return []
    P = np.array(d['lap'], float)
    L = max(float(d['hint']), 0.6)
    ds = 0.03 * L
    Q, s = M.resample(P, ds)
    lap = s[-1]
    k = max(int(round(0.5 * L / ds)), 2)
    n = len(Q)
    B = Q[(np.arange(n) + k) % (n - 1)]
    dy = B[:, 1] - Q[:, 1]
    dh = np.linalg.norm((B - Q)[:, [0, 2]], axis=1)
    ang = np.degrees(np.arctan2(np.abs(dy), np.maximum(dh, 1e-6)))
    # Asked loops / split-S: skip the stretch from the element before to the element after.
    asked_ranges = []
    nodes = d['nodes']
    gs = d.get('gate_s', [])
    node_s = d.get('node_s', [])
    cps = [(j, n_) for j, n_ in enumerate(nodes) if n_['type'] == 'cp']
    for j, n_ in enumerate(nodes):
        if n_.get('loop_over') or n_.get('split_s') or n_.get('orbit'):
            sj = node_s[j] if j < len(node_s) and node_s[j] is not None and node_s[j] >= 0 else None
            if sj is None:
                continue
            asked_ranges.append((sj - 3.0 * L, sj + 3.0 * L))
    out = []
    mask = (ang > 60) & (np.abs(dy) > 0.4 * L)
    for a, b, w in M.events(mask, s, ang):
        sw = s[w]
        if any(lo <= sw <= hi or lo <= sw + lap <= hi or lo <= sw - lap <= hi for lo, hi in asked_ranges):
            continue
        # Rise over the whole steep run.
        rise = float(Q[min(b + k, n - 1), 1] - Q[a, 1])
        out.append({'deg': round(float(ang[w]), 1), 'rise': round(rise, 2), 'dir': 'climb' if dy[w] > 0 else 'dive',
                    'at': [round(float(x), 2) for x in Q[w]], 's': round(float(sw), 1), 'len': round(float(s[b] - s[a] + k * ds), 1)})
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('run')
    ap.add_argument('--plots', type=int, default=4)
    a = ap.parse_args()
    base = ROOT + a.run + '/'
    res = {'run': a.run, 'lines': {}, 'totals': {}}
    plot_cases = []
    for src in ('tracks', 'ai', 'beginner'):
        tot = res['totals'].setdefault(src, {'lines': 0})
        for f in sorted(glob.glob(base + src + '/*.json')):
            d = json.load(open(f))
            key = '%s/%s' % (src, os.path.basename(f)[:-5])
            r = {'hint': d['hint'], 'line_from': d.get('line_from')}
            h = highlight(d)
            if h:
                r['highlight'] = h
                for k2, v in h.items():
                    t = tot.setdefault('hl_' + k2, {'lines_hidden': 0, 'hidden_m': 0.0, 'lines_jump': 0})
                    t['hidden_m'] = round(t['hidden_m'] + v['hidden_m'], 1)
                    if v['hidden_m'] > 0:
                        t['lines_hidden'] += 1
            st = steep(d)
            r['steep'] = st
            for e in st:
                t = tot.setdefault('steep_' + e['dir'], {'events': 0, 'lines': set()})
                t['events'] += 1
                t['lines'].add(key)
                plot_cases.append((e['deg'] * abs(e['rise']), src, key, d, e))
            tot['lines'] += 1
            res['lines'][key] = r
    for src, tot in res['totals'].items():
        for k, v in tot.items():
            if isinstance(v, dict) and isinstance(v.get('lines'), set):
                v['lines'] = len(v['lines'])
    # In-game follow dumps (r2+): compare with the replay, and the guard's lift.
    fol = sorted(glob.glob(base + 'follow/*.json'))
    if fol:
        g = {'tracks': 0, 'lifted_tracks': 0, 'lifted_stretches': 0, 'max_lift': [], 'what': {}, 'replay_vs_game': []}
        for f in fol:
            fd = json.load(open(f))
            g['tracks'] += 1
            key = 'tracks/' + fd['id']
            rl = res['lines'].get(key, {})
            for kind in ('on', 'cut'):
                if kind in fd and 'highlight' in rl:
                    # The in-game set_progress against the replay of the same code: 'new' up to round 2, 'trk' since round 3
                    # (whichever is closer is the code the game ran).
                    alg = min(('new', 'trk', 'cur'), key=lambda a_: abs(rl['highlight'][a_ + '_' + kind]['hidden_m'] - fd[kind]['hidden_m']))
                    g['replay_vs_game'].append([fd['id'], kind, round(fd[kind]['hidden_m'], 1), rl['highlight'][alg + '_' + kind]['hidden_m'],
                                                round(fd[kind]['worst_ahead'], 2), rl['highlight'][alg + '_' + kind]['worst'], alg])
            lift = np.array(fd.get('lift', []), float)
            if len(lift) and np.max(np.abs(lift)) > 0.01:
                g['lifted_tracks'] += 1
                m = np.abs(lift) > 0.01
                runs = M.events(m, np.arange(len(lift)), np.abs(lift))
                g['lifted_stretches'] += len(runs)
                names = {}
                for h in fd.get('lift_hits', []):
                    nm = h['what'].split('/')[-1] if h['what'] else '?'
                    names[h['what'][:80]] = names.get(h['what'][:80], 0) + 1
                g['max_lift'].append([fd['id'], round(float(np.max(lift)), 2), len(runs), sorted(names.items(), key=lambda t: -t[1])[:4],
                                      fd.get('lift_dxz'), fd.get('warnings', [])])
                for nm in names:
                    g['what'][nm] = g['what'].get(nm, 0) + names[nm]
            elif fd.get('bare_n') != fd.get('shown_n'):
                g['max_lift'].append([fd['id'], 'point counts differ', fd.get('bare_n'), fd.get('shown_n')])
        g['max_lift'].sort(key=lambda t: -(t[1] if isinstance(t[1], float) else 0))
        res['guard'] = g
    # Plots of the worst steep cases.
    plot_cases.sort(key=lambda t: -t[0])
    seen = set()
    n = 0
    for sc, src, key, d, e in plot_cases:
        if key in seen or n >= a.plots * 3:
            continue
        seen.add(key)
        ev = {'at': e['at'], 's': e['s'], 'text': '%s %.0f deg, %.1f m over %.1f m of line' % (e['dir'], e['deg'], e['rise'], e['len'])}
        M.plot(d, 'steep', ev, base + 'plots/extra_steep_%d_%s_%s.png' % (n, src, d['id'].replace('builtin_', '')[:60]))
        n += 1
    json.dump(res, open(base + 'extra.json', 'w'), indent=1, default=str)
    lines = []
    for src, tot in res['totals'].items():
        lines.append('== %s (%d lines)' % (src, tot['lines']))
        for k, v in sorted(tot.items()):
            if k != 'lines':
                lines.append('  %-22s %s' % (k, v))
        # worst per check
        worst_h = sorted(((v['highlight']['new_on']['hidden_m'] + v['highlight']['new_cut']['hidden_m'], k) for k, v in res['lines'].items()
                          if k.startswith(src + '/') and 'highlight' in v), reverse=True)[:6]
        lines.append('  worst hidden (new on+cut): ' + ', '.join('%s %.1f' % (k.split('/', 1)[1], x) for x, k in worst_h if x > 0))
        worst_t = sorted(((v['highlight']['trk_on']['hidden_m'] + v['highlight']['trk_cut']['hidden_m'], k) for k, v in res['lines'].items()
                          if k.startswith(src + '/') and 'highlight' in v), reverse=True)[:6]
        lines.append('  worst hidden (trk = round-3 code, on+cut): ' + ', '.join('%s %.1f' % (k.split('/', 1)[1], x) for x, k in worst_t if x > 0))
        worst_c = sorted(((v['highlight']['cur_on']['hidden_m'] + v['highlight']['cur_cut']['hidden_m'], k) for k, v in res['lines'].items()
                          if k.startswith(src + '/') and 'highlight' in v), reverse=True)[:6]
        lines.append('  worst hidden (cur = round-4 code, on+cut): ' + ', '.join('%s %.1f' % (k.split('/', 1)[1], x) for x, k in worst_c if x > 0))
        worst_s = sorted(((max(e['deg'] * abs(e['rise']) for e in v['steep']), k, v['steep']) for k, v in res['lines'].items()
                          if k.startswith(src + '/') and v['steep']), reverse=True)[:8]
        for x, k, st in worst_s:
            e = max(st, key=lambda e: e['deg'] * abs(e['rise']))
            lines.append('  steep %-50s %s %.0f deg %+.1f m at s=%.1f (%d events)' % (k, e['dir'], e['deg'], e['rise'], e['s'], len(st)))
    if 'guard' in res:
        g = res['guard']
        lines.append('== guard: %d of %d tracks lifted, %d stretches' % (g['lifted_tracks'], g['tracks'], g['lifted_stretches']))
        for row in g['max_lift'][:25]:
            lines.append('  %s' % (row,))
        lines.append('  lifted over: %s' % sorted(g['what'].items(), key=lambda t: -t[1])[:20])
        bad = [r for r in g['replay_vs_game'] if abs(r[2] - r[3]) > 1.0]
        lines.append('  replay vs in-game hidden_m mismatches >1 m: %d of %d %s' % (len(bad), len(g['replay_vs_game']), bad[:6]))
    open(base + 'extra.txt', 'w').write('\n'.join(lines))
    print('\n'.join(lines))


if __name__ == '__main__':
    main()
