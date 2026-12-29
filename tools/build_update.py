"""The small update pack: everything under godot/racemod that differs from the pack players already have.

  map_kowloon/.venv/Scripts/python.exe tools/build_update.py            -> dist/mods/thezone_racemod_update.pck
  map_kowloon/.venv/Scripts/python.exe tools/build_update.py --base     dist/mods/thezone_racemod.pck is a new release: remember what is in it

The big pack (thezone_racemod.pck, 940 MB, mostly gate textures) stays what it was in the first release. Its list of files and their md5 is
tools/base_files.json. The update holds every file that changed since then, so the newest update is always enough, whatever a player has.
The loader (dist/mods/zracemod_boot.gd) mounts the update first and the big pack after it without replacing anything: the update's files win.
Building the big pack again (tools/build_pck.py) means a download of 1 GB for everybody: only for changes too big for an update.
"""
import hashlib, json, os, sys
import build_pck, pck

BASE = build_pck.ROOT + '/tools/base_files.json'
OUT = build_pck.ROOT + '/dist/mods/thezone_racemod_update.pck'
md5 = lambda b: hashlib.md5(b).hexdigest()


def main():
    if '--base' in sys.argv:
        p = pck.Pck(build_pck.OUT)
        have = {n: e[2] for n, e in sorted(p.entries.items())}
        json.dump({'size': os.path.getsize(build_pck.OUT), 'files': have}, open(BASE, 'w', newline='\n'), indent=0)
        if os.path.exists(OUT):
            os.remove(OUT)
        return print('base: %d files' % len(have))
    base = json.load(open(BASE))
    assert os.path.getsize(build_pck.OUT) == base['size'], 'dist/mods/thezone_racemod.pck is not the released one (tools/base_files.json)'
    files, _ = build_pck.collect()
    new = {n: d for n, d in files.items() if base['files'].get(n) != md5(d)}
    gone = sorted(set(base['files']) - set(files))
    for n in new:
        assert n.startswith('racemod/') or n.startswith('.godot/imported/'), n
        assert not any(k in n.lower() for k in ('ai_run', 'pilot')), n                    # tests only
    if gone:
        print('NOTE: %d files are not used any more but stay in the big pack: %s ...' % (len(gone), gone[0]))
    if not new:
        if os.path.exists(OUT):
            os.remove(OUT)
        return print('nothing changed since the release')
    pck.write(OUT, new)
    back = pck.Pck(OUT)
    assert {n: back.get(n) for n in back.entries} == new
    back.f.close()
    for n in sorted(new):
        print('%9d %s%s' % (len(new[n]), n, '' if n in base['files'] else '  (new)'))
    print('UPDATE %s: %d files, %.2f MB' % (OUT, len(new), os.path.getsize(OUT) / 1e6))


if __name__ == '__main__':
    main()
