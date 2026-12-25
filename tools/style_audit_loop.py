"""Racing-line gate for the style tracks: generate (make_style_tracks.py), dump offline (style_dump.gd), build the
line with the mod's own guide (line_audit.gd), and reject every variant whose line has a kink, misses an opening,
passes over 0.1 m off an opening's centre, warns, leaves its venue (fence / room walls / ceiling), or breaks the owner's
fun rules (tools/track_shape.py: left and right turns, a 180, a 360, no near-circle loop). Rejected variants
go to tools/style_rejects.json, so make_style_tracks.py picks the next layout and the output stays reproducible.

python tools/style_audit_loop.py [style keys...]      (default: all)
"""
import json, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import make_style_tracks as M
import track_shape  # noqa: E402

GODOT = 'E:/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe'
CHECK = os.path.join(ROOT, 'test', 'checkproj')
AUDIT = os.path.join(ROOT, 'test', 'audit')
REJECTS = os.path.join(ROOT, 'tools', 'style_rejects.json')
ZONES = json.load(open(os.path.join(ROOT, 'dist/custom_maps/the_racemod/racemod_zones.json')))['zones']
OFF_MAX = 0.1


def godot(script, *args):
    r = subprocess.run([GODOT, '--headless', '--path', CHECK, '--script', script, '--'] + list(args),
                       capture_output=True, text=True, encoding='utf8', errors='replace')
    return r.stdout + r.stderr


def centre(zone):
    b = ZONES[zone]['bounds']
    return (b['min'][0] + b['max'][0]) / 2.0, (b['min'][2] + b['max'][2]) / 2.0


def venue_of(track):
    if track.get('style') == 'mck':
        return 'tennis'
    for s in M.STYLES:
        if s['key'] == track.get('style'):
            return s['venue']
    return {'large': 'field', 'medium': 'tennis', 'small': 'room'}[track['zone']]


def leaves_venue(fname, track):
    """Line points outside the venue box (plus 1.2 m on the field, 0.9 m to the tennis fence, 0.25 m to room walls)."""
    p = os.path.join(AUDIT, '_line_' + fname)
    if not os.path.exists(p):
        return 'no line dump'
    pts = json.load(open(p))['pts']
    v = venue_of(track)
    box = M.VENUES[v]['box']
    slack = {'field': 1.2, 'tennis': 0.9, 'basket': 0.9, 'room': 0.25}[v]
    cx, cz = centre(track['zone'])
    worst = 0.0
    for x, y, z in pts:
        e, n = x - cx, -(z - cz)
        out = max(box[0] - slack - e, e - box[2] - slack, box[1] - slack - n, n - box[3] - slack, 0.0)
        if v == 'room':
            out = max(out, y - 2.95)
        worst = max(worst, out)
    return ('line leaves the venue by %.2f m' % worst) if worst > 0.0 else None


def audit():
    log = godot('tests/style_dump.gd', 'style_')
    log = godot('tests/line_audit.gd', 'style_')
    fails = {}
    for line in log.splitlines():
        m = re.match(r'(style_\S+)\s+lap\s+([\d.]+)\s+kinks\s+(\d+)', line)
        if m and int(m.group(3)) > 0:
            fails.setdefault(m.group(1), []).append('%s kinks' % m.group(3))
        m = re.match(r'\s+(OFF|MISS|WARN|ORDER|SIDE) builtin_(style_\w+)\.json:?\s*(.*)', line)
        if m:
            if m.group(1) == 'OFF' and float(m.group(3).split()[-1]) <= OFF_MAX:
                continue
            fails.setdefault(m.group(2), []).append(m.group(1) + ' ' + m.group(3))
    for f in sorted(os.listdir(M.OUT)):
        if f.startswith('style_') and f.endswith('.json'):
            track = json.load(open(os.path.join(M.OUT, f), encoding='utf8'))
            why = leaves_venue('builtin_' + f, track)
            if why:
                fails.setdefault(f[:-5], []).append(why)
            # owner 2026-12-18: left and right turns, a 180 and a 360 on every track, no near-circle loops
            lp = os.path.join(AUDIT, '_line_builtin_' + f)
            if os.path.exists(lp):
                ln = json.load(open(lp))
                for miss in track_shape.fun(ln['pts'], float(ln.get('hint', 3.0))):
                    fails.setdefault(f[:-5], []).append(miss)
    return fails, log


def main():
    keys = sys.argv[1:] or [s['key'] for s in M.STYLES + [M.MCK]]
    rejects = json.load(open(REJECTS)) if os.path.exists(REJECTS) else {}
    for rnd in range(30):
        subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'make_style_tracks.py')] + keys, check=True,
                       stdout=subprocess.DEVNULL)
        fails, log = audit()
        fails = {k: v for k, v in fails.items() if k.split('_')[1] in keys}
        print('round %d: %d failing %s' % (rnd, len(fails), ' '.join(sorted(fails))))
        if not fails:
            break
        for name, why in fails.items():
            track = json.load(open(os.path.join(M.OUT, name + '.json'), encoding='utf8'))
            rejects.setdefault(name, []).append(int(track['variant']))
            print('   reject %s variant %d: %s' % (name, track['variant'], '; '.join(why)[:160]))
        json.dump(rejects, open(REJECTS, 'w'), indent=1, sort_keys=True)
        keys = sorted({k.split('_')[1] for k in fails})
    tot = [ln for ln in log.splitlines() if ln.startswith('TOTAL')]
    print(tot[0] if tot else '')


if __name__ == '__main__':
    main()
