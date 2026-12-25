"""Line QA r6: report of test/line_qa/<run>/gspot/*.json (probe_gspot.gd) - per G rule (b14 / r5 / r4): spots inside a
piece or the map (drone-sized ball), under or too close to the ground, put through something from the gate's centre,
walled off from the line, nose more than 90 deg off the line, far off the line, past the next gate's plane, inside the
next gate's wait zone; and the b14 tiers used.
  python tools/qa_line_gspot_report.py <run> [--list]
"""
import glob, json, sys, collections
ROOT = 'D:/ClaudeProjects/zone-racemod/test/line_qa/'
run = sys.argv[1]
lst = '--list' in sys.argv
tot = {r: collections.Counter() for r in ['b14', 'r5', 'r4']}
tiers = collections.Counter()
ex = collections.defaultdict(list)
ngates = 0
for f in sorted(glob.glob(ROOT + run + '/gspot/*.json')):
    d = json.load(open(f))
    tid = d['id'].replace('builtin_', '')
    L = max(d['hint'], 0.6)
    dr = min(max(0.045 * d['hint'], 0.045), 0.14)
    for g in d.get('gates', []):
        ngates += 1
        tiers[g['tier'].split(' ')[0]] += 1
        for r in ['b14', 'r5', 'r4']:
            c = g[r]
            flags = []
            if c['ball']:
                flags.append('in_body')
            if c['clear'] < -0.02 or (c['g_top'] > c['p'][1] + 0.02 and c['above']):
                flags.append('underground')
            elif c['clear'] < dr:
                flags.append('on_ground')
            if c['from_gate']:
                flags.append('through_wall')
            if c['to_line_hit']:
                flags.append('walled_off_line')
            if c['nose_vs_line'] > 90 and abs(c['tan_up']) < 0.8:
                flags.append('nose_backwards')
            elif c['nose_vs_line'] > 45 and abs(c['tan_up']) < 0.8:
                flags.append('nose_45')
            if c['off_line'] > 0.5 * L:
                flags.append('off_line')
            if c['past_next_plane']:
                flags.append('past_next_plane')
            if c['to_next'] < 0:
                flags.append('past_next_on_line')
            if not c['next_clear']:
                flags.append('in_next_wait_zone')
            if g['vertical_normal']:
                flags.append('vertical_opening')
            for fl in flags:
                tot[r][fl] += 1
                if r == 'b14':
                    ex[fl].append('%s g%d %s off %.2f nose %.0f clear %.2f %s %s' % (tid, g['idx'], g['tier'], c['off_line'], c['nose_vs_line'], c['clear'], (c['ball'][:1] or [''])[0], c['from_gate'] or c['to_line_hit']))
print('gates', ngates, 'b14 tiers', dict(tiers))
keys = sorted(set().union(*[set(t) for t in tot.values()]))
print('%-22s %6s %6s %6s' % ('flag', 'r4', 'r5', 'b14'))
for k in keys:
    print('%-22s %6d %6d %6d' % (k, tot['r4'][k], tot['r5'][k], tot['b14'][k]))
for k in keys:
    print('== %s (b14) %d' % (k, len(ex[k])))
    for e in ex[k][: (200 if lst else 12)]:
        print('   ', e)
