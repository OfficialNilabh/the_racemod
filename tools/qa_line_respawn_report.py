"""Line QA r4 (QA agent 2026-12-22): reads test/line_qa/<run>/respawn/*.json (test/line_qa/r4/probe_respawn_follow.gd:
the real game, a race flown by moving the player, G / R / T through the game's own functions) and reports per track and
scenario: hidden m (window start > max(1.5 L, 2 m) ahead of the drone's place), lag m (that far behind), back-jumps of
the window start (> max(0.5 L, 1 m) per frame while flying on), and what happened after each G / R / T. The same
positions are replayed through tools/qa_line_tracker.py (resets where the game sent "teleported") and compared with the
game's guide._follow_s, as a check of the port AND of the teleported-signal path.

  python tools/qa_line_respawn_report.py <run>
"""
import glob, json, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import qa_line_metrics as M
from qa_line_tracker import Tracker

ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'


def main():
    run = sys.argv[1]
    base = ROOT + run + '/respawn/'
    out = []
    allres = {}
    tot = {}
    for f in sorted(glob.glob(base + '*.json')):
        d = json.load(open(f))
        tid = d['id']
        dump = json.load(open(ROOT + run + '/tracks/%s.json' % tid))
        P = np.array(dump['lap'], float); S = M.arc(P); lap = float(S[-1])
        G = [float(g) for g in dump['gate_s']]
        same = abs(lap - d['lap']) < 0.05
        hint = float(d['hint']); L = max(hint, 0.6)
        thr = max(1.5 * L, 2.0); jthr = max(0.5 * L, 1.0)
        res = {}
        for sc in d['scen']:
            tr = sc['trace']
            ev_at = {e[0]: e[1] for e in sc['events']}
            hid = lag = 0.0; jumps = 0; worst = 0.0; prev = None
            after = []
            t = Tracker(P, S, lap, hint)
            port_bad = 0; port_n = 0; port_worst = 0.0
            last_ev = None; since = 0.0
            tgt = d['tgt']; n = len(d['gate_s'])
            desync = None
            for i, row in enumerate(tr):
                st, fs, af, nxt, started, flag = row[0], row[1], row[2], row[3], row[4], row[5]
                p = np.array(row[6:9])
                # The game's own gate trigger fired before the line's planned crossing (the probe then counts the gate
                # again and the race runs one gate ahead): everything after it is not judged.
                if started and desync is None:
                    want = next((k for k in range(1, len(tgt)) if tgt[k] > st + 1e-3), len(tgt) - 1) % n
                    if int(nxt) != want and abs(st - tgt[0]) > 0.5:
                        desync = [i, round(st, 1), int(nxt), want]
                if desync is not None:
                    continue
                if i in ev_at and ev_at[i] in ('R',):
                    t.reset()
                    last_ev = 'R'; since = 0.0; prev = None
                if flag in (1, 3):
                    t.reset()
                    last_ev = 'G' if flag == 1 else 'T'; since = 0.0; prev = None
                if not started:
                    continue
                e = ((fs - st + lap * 0.5) % lap) - lap * 0.5
                step = sc['step']
                if e > thr:
                    hid += step; worst = max(worst, e)
                    if last_ev:
                        after.append([last_ev, round(since, 1), round(e, 1)])
                elif e < -thr:
                    lag += step
                if prev is not None and -lap * 0.5 < fs - prev < -jthr:
                    jumps += 1
                prev = fs
                since += step
                if same:
                    ps = t.step(p, int(nxt), G)
                    port_n += 1
                    dv = abs(((ps - fs + lap * 0.5) % lap) - lap * 0.5)
                    port_worst = max(port_worst, dv)
                    if dv > 0.05:
                        port_bad += 1
            res[sc['kind']] = {'hidden': round(hid, 1), 'lag': round(lag, 1), 'jumps': jumps, 'worst_ahead': round(worst, 1),
                               'after_events': after[:6], 'events': len(sc['events']), 'frames': sc['frames'],
                               'port_calls': port_n, 'port_diff': port_bad, 'port_worst': round(port_worst, 3), 'desync': desync}
            k = tot.setdefault(sc['kind'], {'hidden': 0.0, 'lag': 0.0, 'jumps': 0, 'events': 0, 'port_diff': 0, 'port_calls': 0, 'tracks_hidden': 0})
            k['hidden'] += hid; k['lag'] += lag; k['jumps'] += jumps; k['events'] += len(sc['events'])
            k['port_diff'] += port_bad; k['port_calls'] += port_n; k['tracks_hidden'] += 1 if hid > 0 else 0
        allres[tid] = res
        out.append('%-40s lap %.1f (dump %s)' % (tid, d['lap'], 'same' if same else 'DIFFERENT %.1f' % lap))
        for kind, r in res.items():
            out.append('    %-9s hidden %6.1f m  lag %6.1f m  back-jumps %3d  worst ahead %5.1f  events %2d  port %d/%d differ (worst %.3f)  %s' % (
                kind, r['hidden'], r['lag'], r['jumps'], r['worst_ahead'], r['events'], r['port_diff'], r['port_calls'], r['port_worst'],
                ('after events: %s' % r['after_events']) if r['after_events'] else '') + (('  GAME COUNTED A GATE EARLY at s %.1f (race next %d, line says %d): rest not judged' % tuple(r['desync'][1:])) if r['desync'] else ''))
    out.append('== totals')
    for kind, k in tot.items():
        out.append('  %-9s hidden %.1f m on %d tracks, lag %.1f m, back-jumps %d, events %d, port differs on %d of %d calls' % (
            kind, k['hidden'], k['tracks_hidden'], k['lag'], k['jumps'], k['events'], k['port_diff'], k['port_calls']))
    json.dump(allres, open(ROOT + run + '/respawn_report.json', 'w'), indent=1)
    open(ROOT + run + '/respawn_report.txt', 'w').write('\n'.join(out))
    print('\n'.join(out))


if __name__ == '__main__':
    main()
