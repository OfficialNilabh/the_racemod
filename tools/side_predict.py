"""Which simple rule predicts the side a track designer passes each flag on? Truth: the sides on file (the
organisers' real lines agree with them 163 of 165 times, tools/line_compare.py). 337 flags, 54 built-in tracks."""
import json, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import line_compare as lc
AUDIT = lc.AUDIT
res = {}
def add(k, ok):
    a = res.setdefault(k, [0, 0]); a[0] += ok; a[1] += 1
bare = {}
for f in sorted(os.listdir(AUDIT)):
    if not f.endswith(".json") or f.startswith("_") or f.endswith("ursa.json"):
        continue
    d = json.load(open(os.path.join(AUDIT, f)))
    nodes = d["nodes"]
    keyed = [i for i, n in enumerate(nodes) if n["type"] in ("cp", "mark")]
    name = f.replace("builtin_", "").replace(".json", "")
    gl = os.path.join(lc.ROOT, "work", "lines", "bare_%s.json" % name)
    for k, ni in enumerate(keyed):
        n = nodes[ni]
        if n["type"] != "mark":
            continue
        truth = n["side"]
        P = nodes[keyed[(k - 1) % len(keyed)]]["pos"]
        N = nodes[keyed[(k + 1) % len(keyed)]]["pos"]
        F = n["pos"]
        # 1. inside of the turn prev -> flag -> next (x/z, right turn positive like Godot's right of travel)
        a = (F[0] - P[0], F[2] - P[2]); b = (N[0] - F[0], N[2] - F[2])
        cross = a[0] * b[1] - a[1] * b[0]
        add("inside of the corner prev->flag->next", ("right" if cross > 0 else "left") == truth)
        # 2. the far side from the straight prev->next (the line bends round the flag from outside)
        add("opposite: flag kept on the outside", ("left" if cross > 0 else "right") == truth)
        # 3. with the gates' own directions: way in at the previous gate
        pn = nodes[keyed[(k - 1) % len(keyed)]]
        if pn["type"] == "cp":
            dvec = pn["dir"]
            c2 = dvec[0] * (F[2] - P[2]) - dvec[2] * (F[0] - P[0])
            add("side of the previous gate's line of flight the flag is on", ("right" if c2 > 0 else "left") == truth)
    # 4. the current guide line without its shaping points (sides forced) - skip; 5. shortest line through gates only
    try:
        dd = json.load(open(gl))
    except Exception:
        dd = None
print("flags:", next(iter(res.values()))[1] if res else 0)
for k, (ok, n) in sorted(res.items(), key=lambda kv: -kv[1][0] / kv[1][1]):
    print("  %-62s %3d/%3d  %.0f%%" % (k, ok, n, 100.0 * ok / n))

# 6. the cheat line: shortest flyable line through the gates alone; the designer's side forces the line off it (the
#    opposite of the side that line passes the flag on), also the same side as it (for the record)
ok_opp = ok_same = tot = 0
near = [0, 0]
for f in sorted(os.listdir(AUDIT)):
    if not f.endswith(".json") or f.startswith("_") or f.endswith("ursa.json"):
        continue
    d = json.load(open(os.path.join(AUDIT, f)))
    gates_only = dict(d)
    gates_only["nodes"] = [n for n in d["nodes"] if n["type"] == "cp"]
    if len(gates_only["nodes"]) < 2:
        continue
    pts, _, _ = lc.plan(gates_only, R_f=0.5)
    rp = lc.resample(pts + [pts[0]])
    hs = lc.headings(rp)
    for n in d["nodes"]:
        if n["type"] != "mark":
            continue
        side, dist, _ = lc.side_at(rp, hs, n["pos"])
        tot += 1
        ok_same += side == n["side"]
        ok_opp += side != n["side"]
        if dist < 1.5:
            near[0] += side != n["side"]; near[1] += 1
print("  %-62s %3d/%3d  %.0f%%" % ("cheat line: opposite of the side it passes the flag on", ok_opp, tot, 100.0 * ok_opp / tot))
print("  %-62s %3d/%3d  %.0f%%" % ("cheat line: same side it passes the flag on", ok_same, tot, 100.0 * ok_same / tot))
print("  %-62s %3d/%3d  %.0f%%" % ("  ...opposite, flags within 1.5 m of the cheat line", near[0], near[1], 100.0 * near[0] / max(1, near[1])))
