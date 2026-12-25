"""Re-save the imported gate scenes without resource UIDs, for tools/build_pck.py.

  python tools/relink_scenes.py

Why: the editor writes each texture reference into the imported .scn as a UID plus a path. The running game's uid cache
does not know this pack, so every reference logged "invalid UID ... using text path instead". This tool builds a
preliminary pack (texture .import files without their uid line), mounts it in an empty Godot project and saves every
gate scene again; saved there, the references carry paths only. Run it after every editor import, before build_pck.py.
"""
import os, sys, json, hashlib, subprocess, shutil
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pck, build_pck

ROOT = build_pck.ROOT
GODOT = 'E:/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe'
PROJ = ROOT + '/work/verify_proj'
PRELIM = ROOT + '/work/prelim.pck'
OUT = build_pck.RELINKED


def main():
    files, _ = build_pck.collect(use_relinked=False)
    pck.write(PRELIM, files)
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    os.makedirs(OUT)
    jobs = {}
    for name in files:
        if name.endswith('.gltf.import'):
            text = files[name].decode('utf8')
            scn = text.split('path="res://', 1)[1].split('"', 1)[0]
            jobs['res://' + name[:-7]] = scn.rsplit('/', 1)[-1]
    json.dump(dict(pck=PRELIM, out=OUT, jobs=jobs), open(ROOT + '/work/relink_jobs.json', 'w'), indent=1)
    log = ROOT + '/work/relink.log'
    with open(log, 'w') as f:
        subprocess.run([GODOT, '--headless', '--path', PROJ, '--script', 'relink.gd'], stdout=f, stderr=subprocess.STDOUT)
    index = {}
    for res, scn in jobs.items():
        if os.path.exists(OUT + '/' + scn):
            index[scn] = hashlib.md5(files['.godot/imported/' + scn]).hexdigest()
    json.dump(index, open(OUT + '/index.json', 'w'), indent=1)
    os.remove(PRELIM)
    print('relinked %d of %d scenes (log: %s)' % (len(index), len(jobs), log))
    if len(index) != len(jobs):
        raise SystemExit(1)


main()
