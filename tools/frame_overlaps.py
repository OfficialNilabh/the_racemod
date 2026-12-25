"""Every track: pairs of placed items whose frames cut into each other (plan-view oriented boxes + height overlap),
not counting items joined on purpose (one on top of the other, side by side). Reads the built-in track files
godot/racemod/tracks/*.json and the gate catalogue (sizes)."""
import json, math, os, sys, glob

def corners(it):
    a = it['aabb']; yaw = math.radians(float(it.get('yaw', 0.0)))
    c, s = math.cos(yaw), math.sin(yaw)
    px, pz = it['pos'][0], it['pos'][2]
    out = []
    for x in (a[0], a[3]):
        for z in (a[2], a[5]):
            # Godot yaw about +Y: x' = x cos + z sin, z' = -x sin + z cos
            out.append((px + x * c + z * s, pz - x * s + z * c))
    return [out[0], out[1], out[3], out[2]]

def sat(p, q):
    for poly in (p, q):
        for i in range(4):
            x1, z1 = poly[i]; x2, z2 = poly[(i + 1) % 4]
            nx, nz = z1 - z2, x2 - x1
            pa = [nx * x + nz * z for x, z in p]; qa = [nx * x + nz * z for x, z in q]
            if max(pa) <= min(qa) + 1e-3 or max(qa) <= min(pa) + 1e-3:
                return False
    return True

def main():
    only = sys.argv[1] if len(sys.argv) > 1 else ''
    bad = 0
    cat = {g['id']: g for g in json.load(open('godot/racemod/gates/catalog.json', encoding='utf8'))['gates']}
    for f in sorted(glob.glob('godot/racemod/tracks/*.json')):
        if f.endswith('index.json'):
            continue
        if only and only not in f:
            continue
        d = json.load(open(f, encoding='utf8'))
        its = d['items']
        for it in its:
            it['aabb'] = cat[it['gate']]['aabb']
        hits = []
        for i in range(len(its)):
            for j in range(i + 1, len(its)):
                a, b = its[i], its[j]
                if a.get('on') == j or b.get('on') == i or a.get('beside') == j or b.get('beside') == i:
                    continue
                ya = (a['pos'][1] + a['aabb'][1], a['pos'][1] + a['aabb'][4]); yb = (b['pos'][1] + b['aabb'][1], b['pos'][1] + b['aabb'][4])
                if ya[1] <= yb[0] + 0.01 or yb[1] <= ya[0] + 0.01:
                    continue
                if sat(corners(a), corners(b)):
                    hits.append('#%d %s / #%d %s' % (i, a.get('gate'), j, b.get('gate')))
        if hits:
            bad += 1
            print('%-40s %s' % (os.path.basename(f)[:-5], '; '.join(hits)))
    print('%d tracks with frames cutting into each other' % bad)

main()
