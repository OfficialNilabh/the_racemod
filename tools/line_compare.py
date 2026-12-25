"""Which way of building the race line (and choosing flag sides) comes closest to real racing lines?

Ground truth: the organisers' own racing lines fitted onto the tracks (test/audit/_reffit_*.json: JDL course PDFs,
MultiGP IO 2026 main stage) and the owner's own drawn line for Ursa (test/audit/_line_owner_ursa.json).

Methods:
  guide            the game's current line (work/lines/guide_<track>.json from tests/dump_lines.gd)
  dubins ...       shortest bounded-turn paths (tools/dubins_proof.py) with options:
      R      turn radius as a share of the track's scale hint
      ang    how far off square a gate may be crossed (deg)
      off    how far off centre (share of the half opening)
      k      time-ish cost: extra metres per radian turned (0 = plain shortest)
      sides  "data" (the sides on file) or "rule" (each flag on the side the line turns into, >= 20 deg)

Scores per track: mean distance line <-> reference (both ways, m), flags passed on the reference's side, flags the
line turns >= 20 deg into, kinks (curvature over 1/R), full loops.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import dubins_proof as dp  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
AUDIT = os.path.join(ROOT, "test", "audit")
TAU = 2 * math.pi


def resample(pts, step=0.25):
    out = [pts[0]]
    for p in pts[1:]:
        while math.hypot(p[0] - out[-1][0], p[1] - out[-1][1]) >= step:
            a = out[-1]
            d = math.hypot(p[0] - a[0], p[1] - a[1])
            t = step / d
            out.append((a[0] + (p[0] - a[0]) * t, a[1] + (p[1] - a[1]) * t))
    return out


class Grid:
    def __init__(self, pts, cell=1.0):
        self.c = cell
        self.g = {}
        self.pts = pts
        for i, p in enumerate(pts):
            self.g.setdefault((int(p[0] // cell), int(p[1] // cell)), []).append(i)

    def nearest(self, q, maxr=30):
        cx, cz = int(q[0] // self.c), int(q[1] // self.c)
        best = (1e9, -1)
        for r in range(0, maxr):
            for dx in range(-r, r + 1):
                for dz in range(-r, r + 1):
                    if max(abs(dx), abs(dz)) != r:
                        continue
                    for i in self.g.get((cx + dx, cz + dz), []):
                        p = self.pts[i]
                        d = math.hypot(p[0] - q[0], p[1] - q[1])
                        if d < best[0]:
                            best = (d, i)
            if best[1] >= 0 and best[0] < (r - 1) * self.c:
                break
        return best


def mean_dist(a, b):
    gb = Grid(b)
    da = [gb.nearest(p)[0] for p in a]
    ga = Grid(a)
    db = [ga.nearest(p)[0] for p in b]
    return (sum(da) / len(da) + sum(db) / len(db)) / 2, max(max(da), max(db))


def headings(pts):
    out = []
    n = len(pts)
    for i in range(n):
        a, b = pts[max(i - 1, 0)], pts[min(i + 1, n - 1)]
        out.append(math.atan2(b[1] - a[1], b[0] - a[0]))
    return out


def side_at(pts, hs, flag):
    g = Grid(pts)
    d, i = g.nearest((flag[0], flag[2]))
    th = hs[i]
    rx, rz = -math.sin(th), math.cos(th)
    return ("right" if rx * (flag[0] - pts[i][0]) + rz * (flag[2] - pts[i][1]) > 0 else "left"), d, i


def turn_between(hs, i0, i1, n):
    """Signed turn (rad, + = right in Godot's x/z) from index i0 forward to i1 along a closed line of n points."""
    t = 0.0
    i = i0
    steps = 0
    while i != i1 and steps < n:
        j = (i + 1) % n
        t += (hs[j] - hs[i] + math.pi) % TAU - math.pi
        i = j
        steps += 1
    return t


def flag_report(pts, nodes, sides_used=None):
    """Per flag: side the line passes it on, turn towards it (deg) between its neighbouring nodes."""
    hs = headings(pts)
    g = Grid(pts)
    n = len(pts)
    keyed = [i for i, nd in enumerate(nodes) if nd["type"] in ("cp", "mark")]
    out = {}
    for k, ni in enumerate(keyed):
        nd = nodes[ni]
        if nd["type"] != "mark":
            continue
        side, d, i_at = side_at(pts, hs, nd["pos"])
        pa = nodes[keyed[(k - 1) % len(keyed)]]["pos"]
        pb = nodes[keyed[(k + 1) % len(keyed)]]["pos"]
        ia = g.nearest((pa[0], pa[2]))[1]
        ib = g.nearest((pb[0], pb[2]))[1]
        # walk ia -> i_at -> ib forward
        t = turn_between(hs, ia, i_at, n) + turn_between(hs, i_at, ib, n)
        want = (sides_used or {}).get(ni, nd["side"])
        toward = math.degrees(t) * (1.0 if want == "right" else -1.0)
        out[ni] = {"side": side, "dist": d, "toward": toward}
    return out


def load_truth():
    truth = {}
    for f in os.listdir(AUDIT):
        if f.startswith("_reffit_"):
            name = f[len("_reffit_"):-5]
            line = json.load(open(os.path.join(AUDIT, f)))["line"]
            truth[name] = [(p[0], p[2]) for p in line]
    ow = json.load(open(os.path.join(AUDIT, "_line_owner_ursa.json")))
    truth["owner_ursa"] = [(p[0], p[2]) for p in ow["pts"]]
    return truth


def audit_nodes(name):
    for cand in ("builtin_%s.json" % name, "%s.json" % name):
        p = os.path.join(AUDIT, cand)
        if os.path.exists(p):
            return json.load(open(p))
    return None


# ---------------------------------------------------------------- Dubins planner with options

def plan(d, R_f=0.35, ang=30, off=0.3, k_turn=0.0, sides="data", heads=36):
    nodes = d["nodes"]
    hint = float(d["hint"])
    R = R_f * hint
    clear = max(0.3, hint * 0.15)
    gates = [i for i, n in enumerate(nodes) if n["type"] == "cp"]
    order = [i for i, n in enumerate(nodes) if n["type"] in ("cp", "mark")]
    H = [kk * TAU / heads for kk in range(heads)]
    side = {}

    def gpose(i, flip=False):
        n = nodes[i]
        th = dp.heading(n["dir"]) + (math.pi if flip else 0.0)
        return (n["pos"][0], n["pos"][2], th)

    def states(i):
        n = nodes[i]
        if n["type"] == "cp":
            base = [gpose(i)] + ([gpose(i, True)] if n.get("either") else [])
            half = off * float(n.get("size", [2.0, 2.0])[0]) * 0.5
            angs = sorted(set([-ang, -ang / 2, 0, ang / 2, ang])) if ang > 0 else [0]
            offs = [-half, 0.0, half] if half > 0 else [0.0]
            out = []
            for bp in base:
                for da in angs:
                    for lo in offs:
                        ax, az = -math.sin(bp[2]), math.cos(bp[2])
                        out.append((bp[0] + ax * lo, bp[1] + az * lo, bp[2] + math.radians(da)))
            return out
        return [dp.flag_side_pose(n["pos"], side.get(i, n["side"]), th, clear) for th in H]

    def cost(a, b):
        L, _, turning = dp.dubins(a, b, R, step=0.5)
        return L + k_turn * turning

    seq = order[order.index(gates[0]):] + order[:order.index(gates[0])] + [gates[0]]
    chosen = None
    for _round in range(4 if sides == "rule" else 1):
        g0 = [gpose(seq[0])]
        layers = [g0] + [states(i) for i in seq[1:-1]] + [g0]
        cst = [{0: (0.0, None)}]
        for li in range(1, len(layers)):
            c = {}
            for b, pb in enumerate(layers[li]):
                best = None
                for a, (ca, _) in cst[-1].items():
                    v = ca + cost(layers[li - 1][a], pb)
                    if best is None or v < best[0]:
                        best = (v, a)
                c[b] = best
            cst.append(c)
        b = 0
        chosen = []
        for li in range(len(layers) - 1, -1, -1):
            chosen.append(layers[li][b])
            b = cst[li][b][1] if cst[li][b][1] is not None else 0
        chosen.reverse()
        if sides != "rule":
            break
        changed = 0
        for kk in range(1, len(seq) - 1):
            n = nodes[seq[kk]]
            if n["type"] != "mark":
                continue
            P, N = chosen[kk - 1], chosen[kk + 1]
            best = None
            for sd in ("left", "right"):
                for th in H[::2]:
                    pose = dp.flag_side_pose(n["pos"], sd, th, clear)
                    L1, p1, t1 = dp.dubins(P, pose, R, step=0.25)
                    L2, p2, t2 = dp.dubins(pose, N, R, step=0.25)
                    pp = p1 + p2[1:]
                    turn = sum((pp[q][2] - pp[q - 1][2] + math.pi) % TAU - math.pi for q in range(1, len(pp)))
                    toward = math.degrees(turn) * (1.0 if sd == "right" else -1.0)
                    key = (0 if toward >= 20 else 1, L1 + L2 + k_turn * (t1 + t2) if toward >= 20 else -toward)
                    if best is None or key < best[0]:
                        best = (key, sd)
            if side.get(seq[kk], n["side"]) != best[1]:
                changed += 1
            side[seq[kk]] = best[1]
        if changed == 0:
            break
    pts = []
    loops = 0
    for a, b in zip(chosen[:-1], chosen[1:]):
        L, p, turning = dp.dubins(a, b, R, step=0.1)
        pts.extend(p if not pts else p[1:])
        if turning > TAU - 0.3:
            loops += 1
    return [(p[0], p[1]) for p in pts], side, loops


def score(name, pts, truth, nodes, sides_used=None):
    rp = resample(pts + [pts[0]])
    rt = resample(truth)
    md, mx = mean_dist(rp, rt)
    fr = flag_report(rp, nodes, sides_used)
    ft = flag_report(rt, nodes)
    agree = sum(1 for k in fr if fr[k]["side"] == ft[k]["side"])
    rule = sum(1 for k in fr if fr[k]["toward"] >= 20)
    return {"mean": md, "max": mx, "flags": len(fr), "agree": agree, "rule": rule}


def main():
    truth = load_truth()
    only = [a for a in sys.argv[1:] if not a.startswith("--")]
    names = sorted(t for t in truth if not only or any(o in t for o in only))
    methods = [("guide with traced shaping points", None), ("guide, gates + flags only", "bare")]
    for R_f in (0.25, 0.35, 0.5, 0.7):
        methods.append(("dubins R%.2f ang30 off.3 k0 data" % R_f, dict(R_f=R_f)))
    for ang in (0, 15, 45):
        methods.append(("dubins R0.35 ang%d off.3 k0 data" % ang, dict(ang=ang)))
    methods.append(("dubins R0.35 ang30 off0 k0 data", dict(off=0.0)))
    methods.append(("dubins R0.35 ang30 off.6 k0 data", dict(off=0.6)))
    for k in (0.5, 1.0, 2.0):
        methods.append(("dubins R0.35 ang30 off.3 k%.1f data" % k, dict(k_turn=k)))
    methods.append(("dubins R0.35 ang30 off.3 k0 rule", dict(sides="rule")))
    if "--wide" in sys.argv:
        methods = methods[1:2]
        for R_f in (1.0, 1.4, 2.0):
            methods.append(("dubins R%.2f ang30 off.3 k0 data" % R_f, dict(R_f=R_f)))
            methods.append(("dubins R%.2f ang45 off.6 k1 data" % R_f, dict(R_f=R_f, ang=45, off=0.6, k_turn=1.0)))
    if "--quick" in sys.argv:
        methods = methods[:3]
    # the reference lines themselves: their sides on file and the 20 deg rule
    tot_ref = {"flags": 0, "agree_data": 0, "rule": 0}
    for name in names:
        d = audit_nodes(name)
        if d is None:
            continue
        rt = resample(truth[name])
        ft = flag_report(rt, d["nodes"])
        tot_ref["flags"] += len(ft)
        tot_ref["agree_data"] += sum(1 for k in ft if ft[k]["side"] == d["nodes"][k]["side"])
        tot_ref["rule"] += sum(1 for k in ft if ft[k]["toward"] >= 20)
    print("REFERENCE lines: %d flags; passed on the side on file %d; turned into >= 20 deg %d" % (
        tot_ref["flags"], tot_ref["agree_data"], tot_ref["rule"]))
    rows = []
    for mname, opts in methods:
        tot = {"mean": 0.0, "max": 0.0, "flags": 0, "agree": 0, "rule": 0, "loops": 0, "n": 0}
        per = []
        for name in names:
            d = audit_nodes(name)
            if d is None:
                continue
            if opts is None or opts == "bare":
                gp = os.path.join(ROOT, "work", "lines", ("bare_" if opts == "bare" else "guide_") + "%s.json" % name)
                if not os.path.exists(gp):
                    continue
                pts = [(p[0], p[2]) for p in json.load(open(gp))["pts"]]
                sides_used, loops = None, -1
            else:
                pts, sides_used, loops = plan(d, **opts)
            s = score(name, pts, truth[name], d["nodes"], sides_used)
            per.append("    %-32s mean %.2f max %5.1f sides %d/%d rule %d/%d" % (name, s["mean"], s["max"], s["agree"], s["flags"], s["rule"], s["flags"]))
            tot["mean"] += s["mean"]
            tot["max"] = max(tot["max"], s["max"])
            for k2 in ("flags", "agree", "rule"):
                tot[k2] += s[k2]
            tot["loops"] += max(loops, 0)
            tot["n"] += 1
        row = "%-36s tracks %2d | mean off the real line %.2f m (worst %.1f) | flags on the real line's side %d/%d | turned into >=20 %d/%d | loops %s" % (
            mname, tot["n"], tot["mean"] / max(1, tot["n"]), tot["max"], tot["agree"], tot["flags"], tot["rule"], tot["flags"],
            tot["loops"] if isinstance(opts, dict) else "-")
        print(row)
        if "--per" in sys.argv:
            print("\n".join(per))
        sys.stdout.flush()
        rows.append(row)


if __name__ == "__main__":
    main()
