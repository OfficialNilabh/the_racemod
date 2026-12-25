"""the player's own two tracks: where may the middle of the zone lie so that they stand free, as they are (no turn, no scale)?"""
import json, os, glob, numpy as np, place, warp
for f in glob.glob(os.environ['APPDATA'] + '/Godot/app_userdata/The Zone/racemod/tracks/*.json'):
    t = json.load(open(f, encoding='utf8')); place.T[t['id']] = t; [i.setdefault('yaw', 0) for i in t['items']]
    def line(t, o=warp.line):
        if 'user' not in t['id']: return o(t)
        d = json.load(open('D:/ClaudeProjects/zone-mod-loader/out/mods/my_tracks/tracks/' + t['id'] + '.json')); c = warp.centre(t['zone']); return [np.array(d['line'][k]) - c for k in ('lap', 'start')]
    keep = warp.line; warp.line = line; k = {'large': 'field', 'small': 'hall'}[t['zone']]
    for m in (True, False): print(t['name'], k, 'with mirror' if m else 'without', [place.run(t['id'], [k], [1.0], 1, [-place.TURNS[k]], floor=q, mirror=m)[3] for q in (.2, .5)])
    warp.line = keep
