"""Proof of method: race line and flag placement from shortest bounded-turn paths (Dubins 1957), over the built-in
tracks in test/audit.

Plan view (x, z). A drone at racing speed has a smallest turn radius R; the shortest path between two poses
(position + heading) with turns no tighter than R is one of six Dubins words (LSL RSR LSR RSL RLR LRL) - a theorem,
so the line built from them has, by construction:
  * no kinks (heading continuous, curvature <= 1/R),
  * every gate crossed at its centre the way it is flown,
  * no loop that the geometry does not force (each piece is the shortest possible).

1. Cheat line: the Dubins chain through the gates only (a player ignoring every flag). A flag GUIDES when that line
   passes it on the wrong side or closer than the clearance; otherwise it is cheatable (misplaced, or only a marker).
2. Race line: the chain with each flag as a pass pose beside it on its side (heading chosen by dynamic programming).
   Checked: flags on their side and clear, no kinks, loops, lap length vs the current guide.

Every Dubins piece is sampled and its end compared with the target pose (1 mm / 0.1 deg): a wrong formula cannot
pass silently.
"""
import json
import math
import os
import re
import sys

TAU = 2.0 * math.pi
HERE = os.path.dirname(os.path.abspath(__file__))
AUDIT = os.path.join(HERE, "..", "test", "audit")


def mod2pi(a):
    return a % TAU


def dubins_words(alpha, beta, d):
    """Normalised (R = 1) segment lengths (t, p, q) for each word; None where it does not exist."""
    sa, sb, ca, cb = math.sin(alpha), math.sin(beta), math.cos(alpha), math.cos(beta)
    cab = math.cos(alpha - beta)
    out = {}
    tmp = 2 + d * d - 2 * cab + 2 * d * (sa - sb)
    if tmp >= 0:
        th = math.atan2(cb - ca, d + sa - sb)
        out["LSL"] = (mod2pi(-alpha + th), math.sqrt(tmp), mod2pi(beta - th))
    tmp = 2 + d * d - 2 * cab + 2 * d * (sb - sa)
    if tmp >= 0:
        th = math.atan2(ca - cb, d - sa + sb)
        out["RSR"] = (mod2pi(alpha - th), math.sqrt(tmp), mod2pi(-beta + th))
    tmp = -2 + d * d + 2 * cab + 2 * d * (sa + sb)
    if tmp >= 0:
        p = math.sqrt(tmp)
        th = math.atan2(-ca - cb, d + sa + sb) - math.atan2(-2.0, p)
        out["LSR"] = (mod2pi(-alpha + th), p, mod2pi(-beta + th))
    tmp = d * d - 2 + 2 * cab - 2 * d * (sa + sb)
    if tmp >= 0:
        p = math.sqrt(tmp)
        th = math.atan2(ca + cb, d - sa - sb) - math.atan2(2.0, p)
        out["RSL"] = (mod2pi(alpha - th), p, mod2pi(beta - th))
    tmp = (6 - d * d + 2 * cab + 2 * d * (sa - sb)) / 8
    if abs(tmp) <= 1:
        p = mod2pi(TAU - math.acos(tmp))
        t = mod2pi(alpha - math.atan2(ca - cb, d - sa + sb) + p / 2)
        out["RLR"] = (t, p, mod2pi(alpha - beta - t + p))
    tmp = (6 - d * d + 2 * cab + 2 * d * (sb - sa)) / 8
    if abs(tmp) <= 1:
        p = mod2pi(TAU - math.acos(tmp))
        t = mod2pi(-alpha - math.atan2(ca - cb, d + sa - sb) + p / 2)
        out["LRL"] = (t, p, mod2pi(beta - alpha - t + p))
    return out


def sample(x, y, th, word, seg, R, step):
    pts = [(x, y, th)]
    for kind, length in zip(word, seg):
        n = max(1, int(math.ceil(length * R / step)))
        for _ in range(n):
            dl = length / n
            if kind == "S":
                x += math.cos(th) * dl * R
                y += math.sin(th) * dl * R
            else:
                sgn = 1.0 if kind == "L" else -1.0
                nth = th + sgn * dl
                # exact arc
                x += R * sgn * (math.sin(nth) - math.sin(th))
                y += R * sgn * (-math.cos(nth) + math.cos(th))
                th = nth
            pts.append((x, y, th))
    return pts


_cache = {}


def dubins(p0, p1, R, step=0.1, want_pts=True):
    """Shortest bounded-turn path p0 -> p1 (poses (x, y, heading)); returns (length, points, turning)."""
    dx, dy = p1[0] - p0[0], p1[1] - p0[1]
    D = math.hypot(dx, dy)
    d = D / R
    phi = math.atan2(dy, dx)
    alpha, beta = mod2pi(p0[2] - phi), mod2pi(p1[2] - phi)
    best = None
    for word, seg in sorted(dubins_words(alpha, beta, d).items(), key=lambda kv: sum(kv[1])):
        pts = sample(p0[0], p0[1], p0[2], word, seg, R, step)
        ex, ey, eth = pts[-1]
        err_p = math.hypot(ex - p1[0], ey - p1[1])
        err_a = abs((eth - p1[2] + math.pi) % TAU - math.pi)
        if err_p > 1e-3 or err_a > math.radians(0.1):
            continue  # self-check: this word does not reach the target (never trusted unverified)
        turning = (seg[0] if word[0] != "S" else 0) + (seg[1] if word[1] != "S" else 0) + (seg[2] if word[2] != "S" else 0)
        best = (sum(seg) * R, pts, turning)
        break
    if best is None:
        raise RuntimeError("no verified Dubins word")
    return best


def heading(v):
    return math.atan2(v[2], v[0])


def load(path):
    d = json.load(open(path))
    return d


def flag_side_pose(flag, side, th, c):
    # right of travel (x, z): (-sin, cos); flag on the pilot's right -> the drone is on the flag's left.
    rx, rz = -math.sin(th), math.cos(th)
    s = 1.0 if side == "right" else -1.0
    return (flag[0] - s * rx * c, flag[2] - s * rz * c, th)


def side_and_dist(pts, flag):
    best = None
    for i in range(1, len(pts) - 1):
        x, y, th = pts[i]
        dd = math.hypot(flag[0] - x, flag[2] - y)
        if best is None or dd < best[0]:
            rx, rz = -math.sin(th), math.cos(th)
            right = rx * (flag[0] - x) + rz * (flag[2] - y) > 0
            best = (dd, right)
    return best


def guide_laps():
    laps = {}
    p = os.path.join(HERE, "..", "work", "audit_now.txt")
    if os.path.exists(p):
        for line in open(p):
            m = re.match(r"(\S+)\s+lap\s+([\d.]+)", line)
            if m:
                laps[m.group(1)] = float(m.group(2))
    return laps


RELAX = "--relax" in sys.argv
AUTOSIDE = "--autoside" in sys.argv
SIDE = {}
TURNS = {}
SIDE_CHANGED = []
TURN_BAD = []
DUMP = next((a[7:] for a in sys.argv if a.startswith("--dump=")), "")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    only = args[0] if args else ""
    laps = guide_laps()
    tot = {"flags": 0, "guide": 0, "cheat": 0, "orbit": 0, "race_wrong": 0, "race_close": 0, "loops": 0, "pieces": 0,
           "max_curv": 0.0, "dub_lap": 0.0, "guide_lap": 0.0, "tracks": 0}
    per = []
    cheat_list = []
    for f in sorted(os.listdir(AUDIT)):
        if not f.endswith(".json") or f.startswith("_") or only not in f:
            continue
        d = load(os.path.join(AUDIT, f))
        hint = float(d["hint"])
        R = 0.35 * hint                      # the guide's own flag turn radius (FLAG_R)
        clear = max(0.3, hint * 0.15)        # the guide's flag clearance
        nodes = d["nodes"]
        gates = [i for i, n in enumerate(nodes) if n["type"] == "cp"]
        if len(gates) < 2:
            continue
        name = f.replace("builtin_", "").replace(".json", "")
        # -- 1. cheat line: gates only (either-way gates: the cheaper way, by DP over 2 states) --
        def gpose(i, flip=False):
            n = nodes[i]
            th = heading(n["dir"]) + (math.pi if flip else 0.0)
            return (n["pos"][0], n["pos"][2], th)

        def gstates(i):
            n = nodes[i]
            base = [gpose(i)] + ([gpose(i, True)] if n.get("either") else [])
            if not RELAX:
                return base
            half = 0.3 * float(n.get("size", [2.0, 2.0])[0]) * 0.5
            out = []
            for bp in base:
                for da in (-30, -15, 0, 15, 30):
                    for lo in (-half, 0.0, half):
                        ax, az = -math.sin(bp[2]), math.cos(bp[2])
                        out.append((bp[0] + ax * lo, bp[1] + az * lo, bp[2] + math.radians(da)))
            return out

        # Gates only, the whole lap by DP (the shortest a player ignoring every flag can fly).
        gseq = gates + [gates[0]]
        glayers = [[gpose(gates[0])]] + [gstates(i) for i in gates[1:]] + [[gpose(gates[0])]]
        gcost = [{0: (0.0, None)}]
        for li in range(1, len(glayers)):
            c = {}
            for b, pb in enumerate(glayers[li]):
                best = None
                for a, (ca, _) in gcost[-1].items():
                    L, _, _ = dubins(glayers[li - 1][a], pb, R, step=0.5)
                    if best is None or ca + L < best[0]:
                        best = (ca + L, a)
                c[b] = best
            gcost.append(c)
        b = 0
        gch = []
        for li in range(len(glayers) - 1, -1, -1):
            gch.append(glayers[li][b])
            b = gcost[li][b][1] if gcost[li][b][1] is not None else 0
        gch.reverse()
        cheat_pts_by_gap = {}
        for k, gi in enumerate(gates):
            cheat_pts_by_gap[gi] = dubins(gch[k], gch[k + 1], R)[1]
        flags_here = 0
        guide_here = 0
        cheat_here = []
        for k, gi in enumerate(gates):
            gj = gates[(k + 1) % len(gates)]
            span = list(range(gi + 1, gj if gj > gi else len(nodes))) + (list(range(0, gj)) if gj <= gi else [])
            for mi in span:
                n = nodes[mi]
                if n["type"] != "mark":
                    continue
                flags_here += 1
                if n.get("orbit"):
                    tot["orbit"] += 1
                dd, right = side_and_dist(cheat_pts_by_gap[gi], n["pos"])
                ok_side = right == (n["side"] == "right")
                if ok_side and dd >= clear:
                    cheat_here.append("#%d %s %.1fm" % (mi, n["side"], dd))
                else:
                    guide_here += 1
        tot["flags"] += flags_here
        tot["guide"] += guide_here
        tot["cheat"] += len(cheat_here)
        if cheat_here:
            cheat_list.append("%-38s %s" % (name, ", ".join(cheat_here)))
        # -- 2. race line: gates fixed, each flag a pass pose on its side, headings by DP (Viterbi over 36) --
        order = [i for i, n in enumerate(nodes) if n["type"] in ("cp", "mark")]
        H = [k * TAU / 36 for k in range(36)]

        def states(i):
            n = nodes[i]
            if n["type"] == "cp":
                base = [gpose(i)] + ([gpose(i, True)] if n.get("either") else [])
                if not RELAX:
                    return base
                # Crossed up to 30 deg off square and off centre (inside the opening's middle 60 %), as pilots do.
                half = 0.3 * float(n.get("size", [2.0, 2.0])[0]) * 0.5
                out = []
                for bp in base:
                    for da in (-30, -15, 0, 15, 30):
                        for lo in (-half, 0.0, half):
                            th = bp[2] + math.radians(da)
                            ax, az = -math.sin(bp[2]), math.cos(bp[2])
                            out.append((bp[0] + ax * lo, bp[1] + az * lo, th))
                return out
            return [flag_side_pose(n["pos"], SIDE.get(i, n["side"]), th, clear) for th in H]

        # Close the lap: start at the first gate (fixed pose), run round to it again.
        seq = order[order.index(gates[0]):] + order[:order.index(gates[0])] + [gates[0]]
        SIDE = {}
        for _round in range(3 if AUTOSIDE else 1):
          g0 = [gpose(seq[0])]
          layers = [g0] + [states(i) for i in seq[1:-1]] + [g0]
          cost = [{0: (0.0, None)}]
          for li in range(1, len(layers)):
              c = {}
              for b, pb in enumerate(layers[li]):
                  best = None
                  for a, (ca, _) in cost[-1].items():
                      L, _, _ = dubins(layers[li - 1][a], pb, R, step=0.5)
                      if best is None or ca + L < best[0]:
                          best = (ca + L, a)
                  c[b] = best
              cost.append(c)
          b = 0
          chosen = []
          for li in range(len(layers) - 1, -1, -1):
              chosen.append(layers[li][b])
              b = cost[li][b][1] if cost[li][b][1] is not None else 0
          chosen.reverse()
          if AUTOSIDE:
            # each flag: with its neighbours' passes fixed, the side the line turns into (>= 20 deg towards it), else
            # the side turning most towards it
            changed = 0
            for k in range(1, len(seq) - 1):
                n = nodes[seq[k]]
                if n["type"] != "mark":
                    continue
                P, N = chosen[k - 1], chosen[k + 1]
                best = None
                for sd in ("left", "right"):
                    for th in H:
                        pose = flag_side_pose(n["pos"], sd, th, clear)
                        L1, p1, _ = dubins(P, pose, R, step=0.25)
                        L2, p2, _ = dubins(pose, N, R, step=0.25)
                        pp = p1 + p2[1:]
                        turn = sum((pp[q][2] - pp[q - 1][2] + math.pi) % TAU - math.pi for q in range(1, len(pp)))
                        toward = math.degrees(turn) * (1.0 if sd == "right" else -1.0)
                        key = (0 if toward >= 20 else 1, L1 + L2 if toward >= 20 else -toward)
                        if best is None or key < best[0]:
                            best = (key, sd)
                if SIDE.get(seq[k], n["side"]) != best[1]:
                    changed += 1
                SIDE[seq[k]] = best[1]
            if changed == 0:
                break
        lap = 0.0
        all_pts = []
        piece_pts = []
        loops = 0
        for a, b2 in zip(chosen[:-1], chosen[1:]):
            L, pts, turning = dubins(a, b2, R, step=0.1)
            lap += L
            all_pts.extend(pts)
            piece_pts.append(pts)
            tot["pieces"] += 1
            if turning > TAU - 0.3:
                loops += 1
        # curvature check (sampled): heading change per metre <= 1/R
        mc = 0.0
        for i in range(1, len(all_pts)):
            ds = math.hypot(all_pts[i][0] - all_pts[i - 1][0], all_pts[i][1] - all_pts[i - 1][1])
            if ds > 1e-4:
                dth = abs((all_pts[i][2] - all_pts[i - 1][2] + math.pi) % TAU - math.pi)
                mc = max(mc, dth / ds)
        tot["max_curv"] = max(tot["max_curv"], mc * R)
        # flags on their side and clear on the race line
        wrong = close = 0
        for k in range(1, len(seq) - 1):
            n = nodes[seq[k]]
            if n["type"] != "mark":
                continue
            # its own stretch: the pieces into and out of its pass pose
            dd, right = side_and_dist(piece_pts[k - 1] + piece_pts[k], n["pos"])
            if right != (SIDE.get(seq[k], n["side"]) == "right"):
                wrong += 1
            elif dd < clear - 0.02:
                close += 1
        # Owner 2026-12-18: the line turns into each flag from its entry side - at least 20 deg round it (slalom), 90-180
        # for a turn, more going round - and leads on into the next flag or gate.
        for k in range(1, len(seq) - 1):
            n = nodes[seq[k]]
            if n["type"] != "mark":
                continue
            pts2 = piece_pts[k - 1] + piece_pts[k][1:]
            turn = 0.0
            for i in range(1, len(pts2)):
                turn += (pts2[i][2] - pts2[i - 1][2] + math.pi) % TAU - math.pi
            sd_used = SIDE.get(seq[k], n["side"])
            toward = math.degrees(turn) * (1.0 if sd_used == "right" else -1.0)
            if sd_used != n["side"]:
                SIDE_CHANGED.append("%s #%d" % (name, seq[k]))
            bucket = "away/straight <20" if toward < 20 else ("slalom 20-90" if toward < 90 else ("turn 90-180" if toward <= 200 else "round >200"))
            TURNS[bucket] = TURNS.get(bucket, 0) + 1
            if toward < 20:
                TURN_BAD.append("%s #%d %s %+.0f deg" % (name, seq[k], n["side"], toward))
        if DUMP:
            json.dump({"cheat": [p for k in range(len(gates)) for p in cheat_pts_by_gap[gates[k]]], "race": all_pts},
                      open(os.path.join(DUMP, name + "_dubins.json"), "w"))
        tot["race_wrong"] += wrong
        tot["race_close"] += close
        tot["loops"] += loops
        tot["dub_lap"] += lap
        gl = laps.get(name)
        if gl:
            tot["guide_lap"] += gl
        tot["tracks"] += 1
        per.append("%-38s flags %3d guide %3d cheat %3d | race line lap %6.1f (guide %6s) loops %d wrong-side %d close %d"
                   % (name, flags_here, guide_here, len(cheat_here), lap, "%.1f" % gl if gl else "-", loops, wrong, close))
    for line in per:
        print(line)
    print()
    print("CHEATABLE FLAGS (the shortest line through the gates alone already passes them on their side, clear):")
    for line in cheat_list:
        print("  " + line)
    print()
    print("TOTAL tracks %d | flags %d: guide %d, cheatable %d (%.0f%%), orbit flags %d" % (
        tot["tracks"], tot["flags"], tot["guide"], tot["cheat"], 100.0 * tot["cheat"] / max(1, tot["flags"]), tot["orbit"]))
    print("race line: %d Dubins pieces, every one verified against its target pose; max curvature x R = %.3f (<= 1 means no "
          "turn tighter than R: no kinks)" % (tot["pieces"], tot["max_curv"]))
    print("race line: flags wrong side %d, closer than the clearance %d, pieces with a full loop %d" % (
        tot["race_wrong"], tot["race_close"], tot["loops"]))
    print("turn round each flag towards it (race line): %s" % TURNS)
    print("sides the rule changed from the data: %d" % len(SIDE_CHANGED))
    for t in TURN_BAD:
        print("  under 20 deg: " + t)
    print("lap length: Dubins %.0f m vs current guide %.0f m (all tracks)" % (tot["dub_lap"], tot["guide_lap"]))


if __name__ == "__main__":
    main()
