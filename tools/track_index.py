"""index.json of the shipped tracks: the owner's Mambo tracks first (mambo_*.json, tools/add_mambo_track.py), then the event
tracks in the order make_tracks.py wrote them. The mod's own generated "AI" tracks (style_*.json) are not shipped since
2026-12-26 (owner: "exclude AI tracks from the ship")."""
import json, os
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'godot', 'racemod', 'tracks')


def merge_index():
    path = os.path.join(OUT, 'index.json')
    index = json.load(open(path, encoding='utf8')) if os.path.exists(path) else []
    disk = sorted(f for f in os.listdir(OUT) if f.endswith('.json') and f != 'index.json')
    mambo = [f for f in index if f in disk and f.startswith('mambo_')] + [f for f in disk if f.startswith('mambo_') and f not in index]
    out = mambo + [f for f in index if f in disk and not f.startswith('mambo_')]
    out += [f for f in disk if f not in out]
    json.dump(out, open(path, 'w', encoding='utf8', newline='\r\n'), indent='\t')
    return len(out)


if __name__ == '__main__':
    print('%d tracks in the index' % merge_index())
