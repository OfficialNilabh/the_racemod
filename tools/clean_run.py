"""One hidden run of a probe in a clean installation: the game's own files (links), the race mod as it is in dist, no other
mods, own user data (work/clean_appdata). What another player has, where the owner's game also runs the realistic-graphics mod.

  map_kowloon/.venv/Scripts/python.exe tools/clean_run.py --run c1 --mode weight --script test/probe_weight.gd [--gpu 2 --cores 4 --set k=v --no-mod --map FOLDER]

Same options as tools/qa_line_run.py. The folder (work/clean) stays; it takes no room (links), only the user data is its own.
"""
import argparse, json, os, shutil, subprocess, sys, time
import qa_line_run as q

GAME = q.ROOT + 'work/clean/The Zone FPV/'
DATA = q.ROOT + 'work/clean_appdata'


def link(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.lexists(dst):
        os.remove(dst)
    os.link(src, dst)


# 480 physics steps a second: exactly 8 for every picture of a 60 fps film. With 500 it is 8, 8, 9: a flight then shakes 20 times a second.
MOVIE_SETTINGS = '''[general]

FPS_DEBUG=false
audio_volume=0.25
display_mode=0
DISPLAY_RESOLUTION="native"
texture_quality="100"
RENDER_RESOLUTION="100"
SHADOWS=true
ENABLE_NEW_LIGHTING=true
ASPECT_RATIO="16_9"
PHYSICS_FPS=480
use_arm_switch=false
[radio_profile_0]

controller_setup_completed=true
CONTROLLER_SETUP_V2_COMPLETED=true
'''


def prepare(no_mod=False, glb='', maps=(), races='', movie=False, size='1920x1080'):
    os.makedirs(GAME + 'mods', exist_ok=True)
    os.makedirs(DATA, exist_ok=True)
    for f in os.listdir(q.GAME):
        if os.path.isfile(q.GAME + f) and (f.endswith('.dll') or f in ('thezone.exe', 'thezone.pck')):
            link(q.GAME + f, GAME + f)
    for j in ('maps2', 'library'):
        if not os.path.lexists(GAME + j):
            subprocess.run(['powershell', '-NoProfile', '-Command', "New-Item -ItemType Junction -Path '%s' -Target '%s' | Out-Null" % (GAME + j, q.GAME + j)], check=True)
    D = q.ROOT + 'dist/'
    for f in os.listdir(D + 'mods'):
        link(D + 'mods/' + f, GAME + 'mods/' + f)
    for f in os.listdir(D + 'custom_maps/the_racemod'):
        link(glb if glb and f.endswith('.glb') else D + 'custom_maps/the_racemod/' + f, GAME + 'custom_maps/the_racemod/' + f)
    shutil.rmtree(GAME + 'mods/races', ignore_errors=True)
    for f in ('mambo_races.gd', 'mambo_races.json', 'zone_races.gd'):
        if os.path.exists(GAME + 'mods/' + f):
            os.remove(GAME + 'mods/' + f)
    if races:
        shutil.copyfile(q.ROOT + 'vanilla/zone_races.gd', GAME + 'mods/zone_races.gd')
        shutil.copytree(races, GAME + 'mods/races')
    for m in maps:
        for f in os.listdir(m):
            link(m.rstrip('/') + '/' + f, GAME + 'custom_maps/' + os.path.basename(m.rstrip('/')) + '/' + f)
    with open(GAME + 'override.cfg', 'w') as f:
        f.write('config_version=5\n\n[autoload]\n' + ('' if no_mod else '\nZRaceMod="*res://mods/zracemod_boot.gd"\n') + ('\nZRaces="*res://mods/zone_races.gd"\n' if races else '')
                + ('\n[editor]\n\nmovie_writer/mjpeg_quality=0.96\nmovie_writer/video_quality=0.96\n\n[display]\n\nwindow/size/mode=0\nwindow/size/viewport_width=%s\nwindow/size/viewport_height=%s\n' % tuple(size.split('x')) if movie else ''))
    if movie:
        with open(DATA + '/Godot/app_userdata/The Zone/settings.cfg', 'w') as f:
            f.write(MOVIE_SETTINGS)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--run', required=True)
    ap.add_argument('--mode', required=True)
    ap.add_argument('--script', required=True)
    ap.add_argument('--gpu', type=int, default=-1)
    ap.add_argument('--cores', type=int, default=0)
    ap.add_argument('--timeout', type=float, default=560)
    ap.add_argument('--set', action='append', default=[])
    ap.add_argument('--no-mod', action='store_true')
    ap.add_argument('--races', default='', help='folder of exported tracks for the game without the mod (starter: vanilla/zone_races.gd)')
    ap.add_argument('--map', action='append', default=[], help='one more map folder for custom_maps')
    ap.add_argument('--glb', default='', help='another map file under the race map\'s name')
    ap.add_argument('--size', default='1920x1080', help='pictures of --movie, e.g. 1080x1920')
    ap.add_argument('--movie', default='', help='write the run as a film with sound to this .avi (1920x1080, 60 pictures a second, every picture)')
    a = ap.parse_args()
    out = q.QA + a.run + '/'
    os.makedirs(out, exist_ok=True)
    cfg_path = out + 'config_%s.json' % a.mode
    with open(cfg_path, 'w') as f:
        json.dump({'run': a.run, 'mode': a.mode, 'set': dict(x.split('=', 1) for x in a.set)}, f)
    done = out + 'done_%s.json' % a.mode
    if os.path.exists(done):
        os.remove(done)
    q.take_lock()
    try:
        if q.game_pids():
            sys.exit('The Zone FPV is running: not starting another game')
        prepare(a.no_mod, a.glb, a.map, a.races, bool(a.movie), a.size)
        env = dict(os.environ, ZR_QA_CFG=cfg_path, APPDATA=DATA.replace('/', '\\'))
        if a.movie:
            os.makedirs(os.path.dirname(a.movie), exist_ok=True)
            env['ZR_ENGINE_ARGS'] = '|'.join(['--write-movie', a.movie, '--fixed-fps', '60', '--disable-vsync', '--windowed', '--resolution', a.size])
        cmd = ['powershell', '-ExecutionPolicy', 'Bypass', '-File', q.ROOT + 'tools/run_game_script.ps1', '-Script', q.ROOT + a.script, '-Graphics',
               '-QuitAfter', '0', '-Log', out + 'game_%s.log' % a.mode, '-Game', GAME.rstrip('/').replace('/', '\\')]
        if a.gpu >= 0:
            cmd += ['-Gpu', str(a.gpu)]
        if a.cores > 0:
            cmd += ['-Cores', str(a.cores)]
        t0 = time.time()
        try:
            r = subprocess.run(cmd, env=env, timeout=a.timeout, capture_output=True, text=True)
            print(r.stdout.strip(), r.stderr.strip()[-1500:])
        except subprocess.TimeoutExpired:
            for pid in q.game_pids():
                subprocess.run(['taskkill', '/PID', str(pid), '/F'], capture_output=True)
            print('TIMEOUT: killed the game this run started')
        print('game run %.0f s' % (time.time() - t0))
    finally:
        q.drop_lock()
    if not os.path.exists(done):
        print('NO done file, see ' + out)


if __name__ == '__main__':
    main()
