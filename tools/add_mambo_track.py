"""Ship one of the owner's saved tracks in the mod's "Mambo" category (owner 2026-12-18: "add a Mambo Category with 0
tracks ill add them myself", "the Mambo category will be shipped with the mod").

  python tools/add_mambo_track.py                 list the saved tracks (newest first)
  python tools/add_mambo_track.py <n | file | name part> [--name "Shown name"]

Reads the saved track (never changes it), writes godot/racemod/tracks/mambo_<slug>.json with "series": "Mambo" and the
id builtin_mambo_<slug>, and puts it first in index.json. The same slug again replaces the shipped copy (an update).
Then rebuild and install: python tools/build_pck.py, powershell -File tools/install.ps1 -Action install (game closed).
make_tracks.py keeps mambo_*.json and their index entries.
"""
import json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, 'godot', 'racemod', 'tracks')
USER = os.path.join(os.environ.get('APPDATA', ''), 'Godot', 'app_userdata', 'The Zone', 'racemod', 'My Tracks')
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))


def saved():
    files = [os.path.join(USER, f) for f in os.listdir(USER) if f.endswith('.json')] if os.path.isdir(USER) else []
    out = []
    for p in sorted(files, key=os.path.getmtime, reverse=True):
        try:
            d = json.load(open(p, encoding='utf8'))
        except Exception:
            continue
        if isinstance(d, dict) and isinstance(d.get('items'), list) and isinstance(d.get('route'), list):
            out.append((p, d))
    return out


def main():
    args = sys.argv[1:]
    name = None
    if '--name' in args:
        i = args.index('--name')
        name = args[i + 1]
        args = args[:i] + args[i + 2:]
    tracks = saved()
    if not args:
        for n, (p, d) in enumerate(tracks, 1):
            print('%2d  %-40s %s' % (n, d.get('name', '?'), os.path.basename(p)))
        if not tracks:
            print('no saved tracks in', USER)
        return
    pick = args[0]
    if pick.isdigit() and 1 <= int(pick) <= len(tracks):
        path, track = tracks[int(pick) - 1]
    elif os.path.isfile(pick):
        path, track = pick, json.load(open(pick, encoding='utf8'))
    else:
        hits = [(p, d) for p, d in tracks if pick.lower() in str(d.get('name', '')).lower() or pick in os.path.basename(p)]
        if len(hits) != 1:
            raise SystemExit('%d saved tracks match %r; give the number from the list instead' % (len(hits), pick))
        path, track = hits[0]
    track = dict(track)
    if name:
        track['name'] = name
    slug = re.sub(r'[^a-z0-9]+', '_', str(track.get('name', 'track')).lower()).strip('_') or 'track'
    track['id'] = 'builtin_mambo_' + slug
    track['series'] = 'Mambo'
    # the builder's size group goes with the drone the track is locked to (a 5 inch track begun on a whoop court)
    sizes = {'5in_racer': '5inch', '2.5in_freestyle': 'micro', '65mm_freestyle': 'whoop'}
    track['class'] = sizes.get(str((track.get('drone') or {}).get('vehicle')), track.get('class', '5inch'))
    track.setdefault('author', 'Mambo')
    # what is written into a saved file for the game without the mod is made again by the export
    for key in ('_file', 'builtin', 'created', 'order', 'based_on', 'map_id', 'vehicle_id', 'author_time_ms', 'data'):
        track.pop(key, None)
    fname = 'mambo_%s.json' % slug
    json.dump(track, open(os.path.join(OUT, fname), 'w', encoding='utf8'), indent='\t')
    import track_index
    n = track_index.merge_index()
    print('shipped %s as %s (%s); index now %d tracks. Rebuild the pck and install to see it in game.'
          % (os.path.basename(path), fname, track['name'], n))


if __name__ == '__main__':
    main()
