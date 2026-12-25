"""Line review (owner 2026-12-17): takes the racing line the owner drew in the editor on the "_Edit" copy of a built-in
track and makes it the built-in's line.

    python tools/review_merge.py <slug>            show what changed in the newest saved copy
    python tools/review_merge.py <slug> --all --apply   take the owner's whole layout (owner_track.json)
    python tools/review_merge.py <slug> --apply    write it: research/tracks/<slug>/owner_line.json (make_tracks.py
                                                   applies it on every rebuild) and godot/racemod/tracks/<slug>.json,
                                                   then move the copy out of the tracks folder into work/review_edits

Only the line is taken (track "line_shape", the per-flag "arc" switches and the line moves set on a pass: "split_s",
"loop_over", "orbit"). Moved gates, a changed route, laps or
spawn are reported and NOT merged: those need a decision first.
"""
import json, os, shutil, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
USER_TRACKS = os.path.join(os.environ['APPDATA'], 'Godot', 'app_userdata', 'The Zone', 'racemod', 'tracks')
BUILTIN = os.path.join(ROOT, 'godot', 'racemod', 'tracks')
RESEARCH = os.path.join(ROOT, 'research', 'tracks')
MOVED = os.path.join(ROOT, 'work', 'review_edits')


def newest_copy(builtin_id):
    best = None
    for f in os.listdir(USER_TRACKS):
        if not f.lower().endswith('.json'):
            continue
        p = os.path.join(USER_TRACKS, f)
        try:
            t = json.load(open(p, encoding='utf8'))
        except Exception:
            continue
        b = t.get('based_on') or {}
        if b.get('id') == builtin_id and (best is None or os.path.getmtime(p) > os.path.getmtime(best[0])):
            best = (p, t)
    return best


MOVES = ('split_s', 'loop_over', 'orbit')
# h_in / h_out: a gate's handles of the drawn curve (track "line_curve", in the opening's own frame).
HANDLES = ('h_in', 'h_out')
LINE_KEYS = ('arc',) + MOVES + HANDLES


def shape_entry(sp):
    out = {'after': int(sp['after']), 'pos': [round(float(v), 3) for v in sp['pos']]}
    if 'loop' in sp:
        out['loop'] = str(sp['loop'])
    if 'c' in sp:
        out['c'] = [round(float(v), 3) for v in sp['c']]
    for key in ('in', 'out'):
        if key in sp:
            out[key] = [round(float(v), 4) for v in sp[key]]
    return out


def close(a, b, tol=0.02):
    return all(abs(float(x) - float(y)) <= tol for x, y in zip(a, b))


def main():
    slug = sys.argv[1]
    apply = '--apply' in sys.argv
    bpath = os.path.join(BUILTIN, slug + '.json')
    base = json.load(open(bpath, encoding='utf8'))
    found = newest_copy(base['id'])
    if found is None:
        print('NO SAVED COPY of %s in %s' % (base['id'], USER_TRACKS))
        sys.exit(2)
    cpath, copy = found
    print('copy: %s  (%s, saved %s)' % (os.path.basename(cpath), copy.get('name'), time.ctime(os.path.getmtime(cpath))))
    other = []
    bi, ci = base['items'], copy['items']
    if len(bi) != len(ci):
        other.append('items: %d -> %d' % (len(bi), len(ci)))
    else:
        moved = [k for k in range(len(bi)) if bi[k].get('gate') != ci[k].get('gate') or not close(bi[k]['pos'], ci[k]['pos'])
                 or abs(float(bi[k].get('yaw', 0)) - float(ci[k].get('yaw', 0))) > 0.5]
        if moved:
            other.append('items changed: %s' % moved)
    br, cr = base['route'], copy['route']
    strip = lambda e: {k: v for k, v in e.items() if k not in LINE_KEYS}
    if len(br) != len(cr) or any(strip(br[k]) != strip(cr[k]) for k in range(min(len(br), len(cr)))):
        other.append('route changed (%d -> %d entries)' % (len(br), len(cr)))
    if int(base.get('laps', 3)) != int(copy.get('laps', 3)):
        other.append('laps %s -> %s' % (base.get('laps'), copy.get('laps')))
    shape = copy.get('line_shape') or []
    arc_off = [k for k, e in enumerate(cr) if e.get('arc') is False]
    old_shape = base.get('line_shape') or []
    old_arc = [k for k, e in enumerate(br) if e.get('arc') is False]
    print('line points: %d -> %d   flags with the drawn turn (arc off): %s -> %s' % (len(old_shape), len(shape), old_arc, arc_off))
    moves = {m: [k for k, e in enumerate(cr) if e.get(m)] for m in MOVES}
    old_moves = {m: [k for k, e in enumerate(br) if e.get(m)] for m in MOVES}
    for m in MOVES:
        if moves[m] != old_moves[m]:
            print('%s passes: %s -> %s' % (m, old_moves[m], moves[m]))
    if other:
        print('NOT A LINE-ONLY EDIT: ' + '; '.join(other))
    if '--all' in sys.argv:
        # The owner's whole layout (2026-12-18, "Take everything"): research/tracks/<slug>/owner_track.json, which
        # make_tracks.py applies on every rebuild, and the built-in file now.
        keys = ('items', 'route', 'spawn', 'run_up', 'line_shape', 'line_curve', 'cones', 'cone_spacing', 'laps')
        own = {k: copy[k] for k in keys if k in copy}
        own['from'] = os.path.basename(cpath)
        own['date'] = time.strftime('%Y-%m-%d %H:%M')
        if not apply:
            print('--all: would take %s' % ', '.join(k for k in keys if k in copy))
            return
        folder = os.path.join(RESEARCH, slug)
        os.makedirs(folder, exist_ok=True)
        json.dump(own, open(os.path.join(folder, 'owner_track.json'), 'w', encoding='utf8'), indent=1)
        for k in keys:
            if k in copy:
                base[k] = copy[k]
            else:
                base.pop(k, None)
        json.dump(base, open(bpath, 'w', encoding='utf8'), indent='\t')
        os.makedirs(MOVED, exist_ok=True)
        # Every saved copy of this track goes (each editor save was a new "_Edit" copy); kept in work/review_edits.
        for f in os.listdir(USER_TRACKS):
            p = os.path.join(USER_TRACKS, f)
            try:
                t = json.load(open(p, encoding='utf8'))
            except Exception:
                continue
            if (t.get('based_on') or {}).get('id') == base['id']:
                shutil.move(p, os.path.join(MOVED, slug + '__' + f))
                print('moved', f)
        print('merged everything into %s and research/tracks/%s/owner_track.json' % (os.path.basename(bpath), slug))
        return
    if not apply:
        return
    if any('route' in o for o in other):
        print('route changed: line not merged (its points refer to route entries)')
        sys.exit(3)
    folder = os.path.join(RESEARCH, slug)
    os.makedirs(folder, exist_ok=True)
    curve = bool(copy.get('line_curve', False))
    handles = {str(k): {h: [round(float(v), 4) for v in e[h]] for h in HANDLES if h in e} for k, e in enumerate(cr)
               if any(h in e for h in HANDLES)}
    print('drawn curve: %s, gates with handles: %d' % (curve, len(handles)))
    json.dump({'line_shape': [shape_entry(sp) for sp in shape], 'arc_off': arc_off, 'moves': moves,
               'line_curve': curve, 'handles': handles,
               'from': os.path.basename(cpath), 'date': time.strftime('%Y-%m-%d %H:%M')},
              open(os.path.join(folder, 'owner_line.json'), 'w', encoding='utf8'), indent=1)
    for e in br:
        for key in LINE_KEYS:
            e.pop(key, None)
    for k in arc_off:
        br[k]['arc'] = False
    for m in MOVES:
        for k in moves[m]:
            br[k][m] = True
    for k, hs in handles.items():
        br[int(k)].update(hs)
    if curve:
        base['line_curve'] = True
    else:
        base.pop('line_curve', None)
    if shape:
        base['line_shape'] = [shape_entry(sp) for sp in shape]
    else:
        base.pop('line_shape', None)
    json.dump(base, open(bpath, 'w', encoding='utf8'), indent='\t')
    os.makedirs(MOVED, exist_ok=True)
    shutil.move(cpath, os.path.join(MOVED, slug + '__' + os.path.basename(cpath)))
    print('merged into %s and research/tracks/%s/owner_line.json; copy moved to work/review_edits' % (os.path.basename(bpath), slug))


if __name__ == '__main__':
    main()
