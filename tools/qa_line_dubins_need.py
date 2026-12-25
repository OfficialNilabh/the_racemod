"""Line QA r5: recompute the 'Dubins need' (least turning a fixed-radius flight needs) between two route slots, from the
dump's nodes (position + flown direction), for several radii, and what the line actually turns there.
  python tools/qa_line_dubins_need.py <run> <track id> <slot a> <slot b>
"""
import json, math, sys
import numpy as np
ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
run, tid, sa, sb = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
d = json.load(open(ROOT + run + '/tracks/' + tid + '.json'))
M = lambda a: a % (2 * math.pi)


def dubins(x0, y0, th0, x1, y1, th1, rad):
    dx = (x1 - x0) / rad; dy = (y1 - y0) / rad
    D = math.hypot(dx, dy); th = M(math.atan2(dy, dx)); al = M(th0 - th); be = M(th1 - th)
    sa_, sb_, ca, cb, cab = math.sin(al), math.sin(be), math.cos(al), math.cos(be), math.cos(al - be)
    c = []
    p2 = 2 + D*D - 2*cab + 2*D*(sa_ - sb_)
    if p2 >= 0:
        t = math.atan2(cb - ca, D + sa_ - sb_); c.append(('LSL', M(-al + t), math.sqrt(p2), M(be - t)))
    p2 = 2 + D*D - 2*cab + 2*D*(sb_ - sa_)
    if p2 >= 0:
        t = math.atan2(ca - cb, D - sa_ + sb_); c.append(('RSR', M(al - t), math.sqrt(p2), M(-be + t)))
    p2 = -2 + D*D + 2*cab + 2*D*(sa_ + sb_)
    if p2 >= 0:
        p = math.sqrt(p2); t = math.atan2(-ca - cb, D + sa_ + sb_) - math.atan2(-2, p); c.append(('LSR', M(-al + t), p, M(-be + t)))
    p2 = -2 + D*D + 2*cab - 2*D*(sa_ + sb_)
    if p2 >= 0:
        p = math.sqrt(p2); t = math.atan2(ca + cb, D - sa_ - sb_) - math.atan2(2, p); c.append(('RSL', M(al - t), p, M(be - t)))
    t5 = (6 - D*D + 2*cab + 2*D*(sa_ - sb_)) / 8
    if abs(t5) <= 1:
        p5 = M(2*math.pi - math.acos(t5)); tt = M(al - math.atan2(ca - cb, D - sa_ + sb_) + p5/2); c.append(('RLR', tt, p5, M(al - be - tt + p5)))
    t6 = (6 - D*D + 2*cab + 2*D*(sb_ - sa_)) / 8
    if abs(t6) <= 1:
        p6 = M(2*math.pi - math.acos(t6)); tt = M(-al - math.atan2(ca - cb, D + sa_ - sb_) + p6/2); c.append(('LRL', tt, p6, M(-al + be - tt + p6)))
    best = min(c, key=lambda q: q[1] + q[2] + q[3])
    turn = best[1] + best[3] + (best[2] if best[0][1] != 'S' else 0)
    return best, math.degrees(turn), (best[1] + best[2] + best[3]) * rad


def node_of_slot(s):
    for n in d['nodes']:
        if n.get('slot') == s and n.get('type') in ('cp', 'mark'):
            return n
a, b = node_of_slot(sa), node_of_slot(sb)
print(tid, 'hint', d['hint'])
for nm, n in (('a', a), ('b', b)):
    print(nm, n.get('type'), n.get('kind'), 'pos', n['pos'], 'dir', n.get('dir'), 'side', n.get('side'), 'orbit', n.get('orbit'))
pa, pb = np.array(a['pos']), np.array(b['pos'])
print('distance %.2f m (flat %.2f), height diff %.2f' % (np.linalg.norm(pb - pa), np.linalg.norm((pb - pa)[[0, 2]]), pb[1] - pa[1]))
if a.get('dir') and b.get('dir'):
    th0 = math.atan2(a['dir'][2], a['dir'][0]); th1 = math.atan2(b['dir'][2], b['dir'][0])
    print('net heading change %.0f deg' % abs(math.degrees((th1 - th0 + math.pi) % (2*math.pi) - math.pi)))
    for rad in (0.2, 0.3, 0.45, 0.6, 0.9, 1.2, 1.8):
        best, turn, length = dubins(pa[0], pa[2], th0, pb[0], pb[2], th1, rad)
        print('  radius %.2f m: %s turn %.0f deg length %.1f m' % (rad, best[0], turn, length))
# what the line turns between the two node_s
ns = d['node_s']
idx = {id(n): i for i, n in enumerate(d['nodes'])}
ia = d['nodes'].index(a); ib = d['nodes'].index(b)
s0, s1 = ns[ia], ns[ib]
lap = np.array(d['lap']); cum = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(lap, axis=0), axis=1))])
L = cum[-1]
if s1 < s0: s1 += L
ss = np.arange(s0, s1, 0.05)
pts = np.array([np.interp(s % L, cum, lap[:, k]) for k in range(3)] for s in ss) if False else np.array([[np.interp(s % L, cum, lap[:, k]) for k in range(3)] for s in ss])
h = np.unwrap(np.arctan2(np.diff(pts[:, 2]), np.diff(pts[:, 0])))
print('line between them: %.1f m, flat turning %.0f deg (sum |dh|), net %.0f' % (s1 - s0, math.degrees(np.sum(np.abs(np.diff(h)))), math.degrees(h[-1] - h[0])))
