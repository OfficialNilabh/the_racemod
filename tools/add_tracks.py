"""Adds every researched track that is not in tools/track_table.json yet (research/tracks/<slug>/layout.json with
transcribed elements) and picks where it goes:

  python tools/add_tracks.py            (then python tools/make_tracks.py)

- 5-inch tracks: the large field; small 5-inch fields (both sides within the courts area) go to the courts.
- whoop / school (Drones in School) tracks: the courts area with the school kit; micro tracks: the courts area.
- Turned a quarter turn when that fits better; scaled down (never up) only when the real size does not fit, and the
  scale is noted in the track's name so it is never mistaken for real size.
"""
import json, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace('\\', '/')
TABLE = ROOT + '/tools/track_table.json'
ZONES = json.load(open(ROOT + '/dist/custom_maps/the_racemod/racemod_zones.json', encoding='utf8'))['zones']
FT = 0.3048


def size_of(zone):
    lo, hi = ZONES[zone]['bounds']['min'], ZONES[zone]['bounds']['max']
    return hi[0] - lo[0], hi[2] - lo[2]


def fit(w, h, zone, margin=0.9):
    zw, zh = size_of(zone)
    best = None
    for rot in (0, 90):
        a, b = (w, h) if rot == 0 else (h, w)
        s = min(1.0, zw * margin / max(a, 0.1), zh * margin / max(b, 0.1))
        if best is None or s > best[0] + 1e-6:
            best = (s, rot)
    return best


def main():
    table = json.load(open(TABLE, encoding='utf8'))
    have = {t['slug'] for t in table}
    added = []
    for slug in sorted(os.listdir(ROOT + '/research/tracks')):
        path = '%s/research/tracks/%s/layout.json' % (ROOT, slug)
        if slug in have or not os.path.exists(path):
            continue
        lay = json.load(open(path, encoding='utf8'))
        els = [e for e in lay.get('elements', []) if e.get('x') is not None and e.get('y') is not None]
        flown = [e for e in els if e.get('n') is not None and e.get('type') not in ('flag', 'cone', 'launch')]
        if len(flown) < 2:
            continue
        unit = FT if lay.get('units', 'ft') == 'ft' else 1.0
        w = (max(e['x'] for e in els) - min(e['x'] for e in els)) * unit + 6.0
        h = (max(e['y'] for e in els) - min(e['y'] for e in els)) * unit + 6.0
        cls = lay.get('class', '5inch')
        entry = {'slug': slug, 'name': lay.get('name', slug), 'laps': int(lay.get('laps') or 3), 'other_as_gate': True}
        if cls == '5inch':
            zone = 'medium' if fit(w, h, 'medium')[0] >= 1.0 and max(w, h) <= 50 else 'large'
            entry['kit'] = '5inch'
        elif cls == 'micro':
            zone = 'medium'
            entry['kit'] = 'micro'
        else:
            zone = 'medium'
            entry['kit'] = 'stem' if slug.startswith('dis_') else 'whoop'
        s, rot = fit(w, h, zone)
        entry['zone'] = zone
        if rot:
            entry['rotate'] = rot
        if s < 0.999:
            entry['scale'] = round(s, 3)
            entry['name'] += ' (%d %% scale)' % round(s * 100)
        if lay.get('series'):
            entry['series'] = lay['series']
        table.append(entry)
        added.append('%-36s %-6s %-5s %5.1f x %5.1f m  rot %3d  scale %.2f' % (slug, zone, cls, w, h, rot, s))
    json.dump(table, open(TABLE, 'w', encoding='utf8'), indent=1)
    print('\n'.join(added))
    print('added %d; table now %d tracks' % (len(added), len(table)))


if __name__ == '__main__':
    main()
