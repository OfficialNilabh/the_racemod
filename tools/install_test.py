"""Installs dist/The_Zone_Race_Mod.zip the way a player does and starts the game with it.

  map_kowloon/.venv/Scripts/python.exe tools/install_test.py [--vanilla | --updated] [zip]

--vanilla: dist/The_Zone_RaceGOW_6_Races.zip instead, flown without the mod by test/probe_vanilla.gd.  Result: test/line_qa/install_vanilla/.

--updated: an older full zip first, then dist/The_Zone_Race_Mod_Update.zip over it, as a player does who has the mod already.

--downloaded: the map is not the zip's but the one the game downloaded from its online list (links to custom_maps/the_racemod-<number> of the real game).

A mock Steam library in work/library (the game's own files are hard links and junctions to the real ones, no other mods,
no other custom maps), the zip unpacked into it with Windows' own unpacker, empty user data (APPDATA set for this run only).
test/install_test.gd then goes from the title screen into the map and flies a track.  Result: test/line_qa/install/.
"""
import json, os, shutil, subprocess, sys, time
import qa_line_run as q

LIB = q.ROOT + 'work/library/'
GAME = LIB + 'steamapps/common/The Zone FPV/'
DATA = q.ROOT + 'work/library_appdata'
VANILLA = '--vanilla' in sys.argv
RUN, MODE = ('install_vanilla', 'vanilla') if VANILLA else ('install', 'install')
OUT = q.QA + RUN + '/'
JUNCTIONS = ('maps2', 'library')


def clean():
    for j in JUNCTIONS:
        if os.path.lexists(GAME + j):
            os.rmdir(GAME + j)                      # The link only, never what it points to.
        assert os.path.isdir(q.GAME + j) and os.listdir(q.GAME + j)
    shutil.rmtree(LIB, ignore_errors=True)
    shutil.rmtree(DATA, ignore_errors=True)


def ps(cmd, env=None, timeout=900):
    r = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', cmd], env=env, timeout=timeout, capture_output=True, text=True)
    print((r.stdout + r.stderr).strip()[-1500:])


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    zip_path = args[0] if args else q.ROOT + ('dist/The_Zone_RaceGOW_6_Races.zip' if VANILLA else 'dist/The_Zone_Race_Mod.zip')
    clean()
    os.makedirs(GAME)
    os.makedirs(DATA)
    os.makedirs(OUT, exist_ok=True)
    for f in os.listdir(q.GAME):
        if os.path.isfile(q.GAME + f) and (f.endswith('.dll') or f in ('thezone.exe', 'thezone.pck')):
            os.link(q.GAME + f, GAME + f)
    for j in JUNCTIONS:
        ps("New-Item -ItemType Junction -Path '%s' -Target '%s' | Out-Null" % (GAME + j, q.GAME + j))
    t0 = time.time()
    ps("Expand-Archive -LiteralPath '%s' -DestinationPath '%s'" % (zip_path, LIB))
    if '--updated' in sys.argv:
        ps("Expand-Archive -Force -LiteralPath '%sdist/The_Zone_Race_Mod_Update.zip' -DestinationPath '%s'" % (q.ROOT, LIB))
    print('unpacked in %.0f s' % (time.time() - t0))
    if '--downloaded' in sys.argv:
        shutil.rmtree(GAME + 'custom_maps')
        for d in os.listdir(q.GAME + 'custom_maps'):
            if d.startswith('the_racemod-'):
                os.makedirs(GAME + 'custom_maps/' + d)
                for f in os.listdir(q.GAME + 'custom_maps/' + d):
                    os.link(q.GAME + 'custom_maps/' + d + '/' + f, GAME + 'custom_maps/' + d + '/' + f)
    for rel, full in sorted(q.files_under(LIB).items()):
        if '/maps2/' not in rel and '/library/' not in rel.split('The Zone FPV')[1]:
            print('  %12d %s' % (os.path.getsize(full), rel))
    done = OUT + 'done_%s.json' % MODE
    if os.path.exists(done):
        os.remove(done)
    q.take_lock()
    try:
        if q.game_pids():
            sys.exit('The Zone FPV is running: not starting another game')
        with open(OUT + 'config.json', 'w') as f:
            json.dump({'run': RUN, 'mode': MODE, 'set': {}}, f)
        env = dict(os.environ, ZR_QA_CFG=OUT + 'config.json', APPDATA=DATA.replace('/', '\\'))
        try:
            ps("& '%stools/run_game_script.ps1' -Script '%stest/%s' -Graphics -QuitAfter 0 -Log '%sgame_install.log' -Game '%s'"
               % (q.ROOT, q.ROOT, 'probe_vanilla.gd' if VANILLA else 'install_test.gd', OUT, GAME.rstrip('/').replace('/', '\\')), env, 420)
        except subprocess.TimeoutExpired:
            for pid in q.game_pids():
                subprocess.run(['taskkill', '/PID', str(pid), '/F'], capture_output=True)
            print('TIMEOUT: killed the game this run started')
    finally:
        q.drop_lock()
    print(open(done).read() if os.path.exists(done) else 'NO done file, see ' + OUT)
    print('user data the game made:', sorted(q.files_under(DATA))[:40])
    if '--keep' not in sys.argv:
        time.sleep(2)
        clean()


if __name__ == '__main__':
    main()
