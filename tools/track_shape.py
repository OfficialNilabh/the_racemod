"""Plan-view shape of a lap (owner 2026-12-18: "no near circle loop tracks").

roundness = 4*pi*area / perimeter^2 of the lap seen from above (1 = a circle, an oval ~0.7-0.9, a figure 8 or a lap
that crosses itself, folds back or zig-zags is far lower). one_way = net turning / total turning (1 = it only ever
turns one way, as round a circle; chicanes, S bends and hairpins the other way pull it down).
A lap is a near-circle loop when it is both round and turns (almost) one way only."""
import json, math, os, sys

ROUND_MAX = 0.40      # roundness at or above this ...
ONE_WAY_MAX = 0.70    # ... together with one_way at or above this = a near-circle loop
ROUND_ANY = 0.50      # an outline this round is a loop round the venue whatever it does on the way
TIGHT_R = 1.6         # mean radius of a 180 / 360, in drone-size hints


def plan(pts, step=0.25):
    out = [(pts[0][0], pts[0][2])]
    for p in pts[1:]:
        if math.hypot(p[0] - out[-1][0], p[2] - out[-1][1]) >= step:
            out.append((p[0], p[2]))
    return out


def shape(pts):
    q = plan(pts)
    n = len(q)
    area = 0.5 * abs(sum(q[i][0] * q[(i + 1) % n][1] - q[(i + 1) % n][0] * q[i][1] for i in range(n)))
    per = sum(math.hypot(q[(i + 1) % n][0] - q[i][0], q[(i + 1) % n][1] - q[i][1]) for i in range(n))
    net = tot = 0.0
    for i in range(n):
        a, b, c = q[i - 1], q[i], q[(i + 1) % n]
        h1 = math.atan2(b[1] - a[1], b[0] - a[0])
        h2 = math.atan2(c[1] - b[1], c[0] - b[0])
        d = (h2 - h1 + math.pi) % (2 * math.pi) - math.pi
        net += d
        tot += abs(d)
    return {'roundness': 4 * math.pi * area / max(per * per, 1e-9), 'one_way': abs(net) / max(tot, 1e-9),
            'turning_deg': math.degrees(tot)}


def turns(pts, hint=3.0):
    """The lap's turns seen from above: runs of heading change one way (left +, right -), a run ending where the line
    turns the other way or flies straight (under `straight` deg per metre) for more than `bridge` m. Returns
    [(signed degrees, mean radius m)]; sizes scale with the drone (hint: 3.0 for a 5 inch, 0.3 for a whoop)."""
    step, straight, bridge = 0.08 * hint, 1.0 / hint, 0.4 * hint
    q = plan(pts, step)
    n = len(q)
    if n < 8:
        return []
    hd = [math.atan2(q[(i + 1) % n][1] - q[i][1], q[(i + 1) % n][0] - q[i][0]) for i in range(n)]
    d = [math.degrees((hd[i] - hd[i - 1] + math.pi) % (2 * math.pi) - math.pi) for i in range(n)]
    # smooth over about 1 m so sampling noise does not split a turn
    w = max(1, int(round(0.5 / step)))
    ds = [sum(d[(i + k) % n] for k in range(-w, w + 1)) / (2 * w + 1) for i in range(n)]
    lim = straight * step
    sign = [0 if abs(x) < lim else (1 if x > 0 else -1) for x in ds]
    # start the walk where the line flies straight or flips, so no run wraps round the end
    start = next((i for i in range(n) if sign[i] == 0 or sign[i] != sign[i - 1]), 0)
    runs, cur, gap, total, steps = [], 0, 0, 0.0, 0
    gap_max = int(bridge / step)

    def close():
        runs.append((total, steps * step / max(math.radians(abs(total)), 1e-6)))
    for j in range(n):
        i = (start + j) % n
        s = sign[i]
        if s == 0:
            gap += 1
            if cur and gap > gap_max:
                close()
                cur, total, steps = 0, 0.0, 0
            elif cur:
                total += d[i]
                steps += 1
            continue
        if cur and s != cur:
            close()
            cur, total, steps = 0, 0.0, 0
        if not cur:
            cur = s
        gap = 0
        total += d[i]
        steps += 1
    if cur:
        close()
    return runs


def fun(pts, hint=3.0, lr=60.0):
    """Owner 2026-12-18: "every track must have some left right + 180 and 360 turns that makes them fun" and no near
    circle loops. Returns the list of what is missing (empty = the lap passes)."""
    r = turns(pts, hint)
    s = shape(pts)
    tight = max(TIGHT_R * hint, 1.0)      # a 180 / 360 is a turn on the spot, not a long sweep round half the lap
    miss = []
    if not any(a >= lr for a, _ in r):
        miss.append('no left turn')
    if not any(a <= -lr for a, _ in r):
        miss.append('no right turn')
    if not any(150.0 <= abs(a) and rad <= tight for a, rad in r):
        miss.append('no 180')
    if not any(320.0 <= abs(a) and rad <= tight for a, rad in r):
        miss.append('no 360')
    if near_circle(s):
        miss.append('near-circle loop (round %.2f, one way %.2f)' % (s['roundness'], s['one_way']))
    return miss


def near_circle(s):
    return s['roundness'] >= ROUND_ANY or (s['roundness'] >= ROUND_MAX and s['one_way'] >= ONE_WAY_MAX)


if __name__ == '__main__':
    d = sys.argv[1] if len(sys.argv) > 1 else 'test/audit'
    filt = sys.argv[2] if len(sys.argv) > 2 else ''
    rows = []
    for f in sorted(os.listdir(d)):
        if f.startswith('_line_builtin_') and filt in f:
            s = shape(json.load(open(os.path.join(d, f)))['pts'])
            rows.append((f[14:-5], s))
    for name, s in sorted(rows, key=lambda r: r[0]):
        ln = json.load(open(os.path.join(d, '_line_builtin_%s.json' % name)))
        h = float(ln.get('hint', 3.0))
        r = turns(ln['pts'], h)
        print('%-30s round %.2f one_way %.2f | %s | %s' % (name, s['roundness'], s['one_way'],
              ' '.join('%+d/%.1f' % (a, rad / h) for a, rad in r if abs(a) >= 45), '; '.join(fun(ln['pts'], h)) or 'ok'))
