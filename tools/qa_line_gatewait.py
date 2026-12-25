"""Line QA r5 (QA agent 2026-12-22): offline risk scan for the b11 checkpoint "wait until clear" rule (checkpoint.gd
_near_plane / set_active / on_teleported, laps.gd _clear_of_openings). Run on any run's dumps (r4 and r5 alike).

For every track (test/line_qa/<run>/tracks/*.json):
  * pair:   at the moment gate N counts (drone centre from 0.11 m before N's plane to LAG m past it along the line),
            is the drone inside the next gate N+1's 'near' zone (|z| < 0.2, |x| <= w/2 + 0.3, |y| <= h/2 + 0.3) while still
            BEFORE N+1's plane (so its crossing of N+1 comes while waiting = a lost pass)?
  * spawn:  is the start pad inside any timed opening's near zone (R / race start then waits; flying through it is lost)?
  * G:      laps.back_to_last_gate's spot (0.6..2.0 m past the gate) - every candidate blocked (falls back to 0.6 m) and
            that spot near the NEXT gate before its plane?
  python tools/qa_line_gatewait.py <run> [--lag 0.25]
"""
import json, glob, sys, os, math
import numpy as np
ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
run = sys.argv[1]
LAG = float(sys.argv[sys.argv.index('--lag') + 1]) if '--lag' in sys.argv else 0.25
CLEAR_Z = 0.2


def frame(n):
    xf = n['xf']
    return np.array(xf['o']), np.array(xf['x']), np.array(xf['y']), np.array(xf['z']), np.array(n['size']) * 0.5


def local(f, p):
    o, x, y, z, h = f
    d = p - o
    return np.array([d @ x / (x @ x), d @ y / (y @ y), d @ z / (z @ z)])


def near(f, p, cz=CLEAR_Z):
    q = local(f, p)
    h = f[4]
    return abs(q[2]) < cz and abs(q[0]) <= h[0] + 0.3 and abs(q[1]) <= h[1] + 0.3, q


def lap_at(lap, cum, s):
    L = cum[-1]
    s = s % L
    i = int(np.searchsorted(cum, s, side='right') - 1)
    i = min(max(i, 0), len(lap) - 2)
    t = (s - cum[i]) / max(cum[i + 1] - cum[i], 1e-9)
    return lap[i] + (lap[i + 1] - lap[i]) * t


out = []
for fn in sorted(glob.glob(ROOT + run + '/tracks/*.json')):
    d = json.load(open(fn))
    cps = [n for n in d['nodes'] if n.get('type') == 'cp' and 'xf' in n]
    gs = d['gate_s']
    lap = np.array(d['lap'], float)
    if len(lap) < 4 or len(cps) != len(gs):
        continue
    if np.linalg.norm(lap[0] - lap[-1]) > 1e-6:
        lap = np.vstack([lap, lap[:1]])
    cum = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(lap, axis=0), axis=1))])
    F = [frame(n) for n in cps]
    m = len(cps)
    tid = d['id']
    # pairs
    for k in range(m):
        k2 = (k + 1) % m
        if m < 2:
            break
        hit = None
        for off in np.arange(-0.11, LAG + 1e-6, 0.01):
            p = lap_at(lap, cum, gs[k] + off)
            nr, q = near(F[k2], p)
            if nr:
                # before N+1's crossing along the line? (its own crossing s)
                ds_next = (gs[k2] - (gs[k] + off)) % cum[-1]
                if ds_next < 1.0:
                    hit = (off, q, ds_next)
                    break
        if hit:
            same = np.linalg.norm(F[k][0] - F[k2][0]) < 0.05
            out.append((tid, 'pair', k, k2, 'same opening' if same else 'other opening', 'drone %.2f m past gate %d is %.2f m from gate %d plane, crossing it %.2f m later' % (hit[0], k, hit[1][2], k2, hit[2])))
    # spawn
    sp = np.array(d['spawn'])
    for k in range(m):
        nr, q = near(F[k], sp)
        nr2, q2 = near(F[k], sp, 0.6)
        if nr or nr2:
            out.append((tid, 'spawn', k, k, '', 'start pad z=%.2f x=%.2f y=%.2f from gate %d (half %s)%s' % (q[2], q[0], q[1], k, F[k][4], ' NEAR' if nr else ' within 0.6')))
    # G spot
    for k in range(m):
        o, x, y, z, h = F[k]
        fwd = z.copy(); fwd[1] = 0
        fwd = fwd / np.linalg.norm(fwd) if np.linalg.norm(fwd) > 0.01 else np.array([0, 0, 1.0])
        dd = None
        for cand in [0.6, 0.9, 1.2, 1.6, 2.0]:
            p = o + fwd * cand
            if all(not near(f, p, 0.5)[0] for f in F):
                dd = cand
                break
        fallback = dd is None
        p = o + fwd * (dd if dd else 0.6)
        k2 = (k + 1) % m
        nr, q = near(F[k2], p)
        if fallback or nr:
            out.append((tid, 'G', k, k2, 'fallback' if fallback else '', 'G after gate %d puts the drone at %.1f m: next gate %d local z=%.2f x=%.2f y=%.2f%s' % (k, dd if dd else 0.6, k2, q[2], q[0], q[1], ' NEAR (wait holds)' if nr else '')))
print('run', run, 'lag', LAG, 'findings', len(out))
for r in out:
    print('%-44s %-5s %2d->%2d %-14s %s' % r)
