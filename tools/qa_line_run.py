"""Runs test/line_qa.gd in the real game once, safely (racing-line QA, 2026-12-21).

  python tools/qa_line_run.py --run r1 --mode built  [--from 0 --to 200 --only <substr> --budget 520]
  python tools/qa_line_run.py --run r1 --mode ai --from 0 --to 70
  python tools/qa_line_run.py --run r1 --mode beginner
  python tools/qa_line_run.py --run r1 --mode shots      (needs test/line_qa/r1/shots.json from qa_line_metrics.py)

What it does around the game run:
  * takes the one-game lock work/game_lock (mkdir; waits while another holds it; a lock older than 25 min is stale);
  * refuses to start while thezone.exe runs; never kills a game it did not start (a timed-out run kills only the
    thezone.exe that appeared after it started);
  * snapshots %APPDATA%/Godot/app_userdata/The Zone/racemod/ into test/line_qa/userbak/ and afterwards puts every
    file back byte for byte, removes files that were not there (ai_lines/ included) and says what it changed;
  * keeps a copy of <game>/override.cfg and puts it back if the runner could not (timeout).
"""
import argparse, hashlib, json, os, shutil, subprocess, sys, time

ROOT = 'D:/ClaudeProjects/zone-racemod/'
QA = ROOT + 'test/line_qa/'
LOCK = ROOT + 'work/game_lock'
USER = os.path.join(os.environ.get('APPDATA', 'C:/Users/My Computer/AppData/Roaming'), 'Godot', 'app_userdata', 'The Zone', 'racemod')
GAME = 'D:/SteamLibrary/steamapps/common/The Zone FPV/'
BAK = QA + 'userbak/'


def game_pids():
    out = subprocess.run(['tasklist', '/FI', 'IMAGENAME eq thezone.exe', '/FO', 'CSV', '/NH'], capture_output=True, text=True).stdout
    pids = set()
    for line in out.splitlines():
        parts = [p.strip('"') for p in line.split('","')]
        if len(parts) > 1 and parts[0].lower().startswith('thezone'):
            try:
                pids.add(int(parts[1]))
            except ValueError:
                pass
    return pids


def take_lock():
    t0 = time.time()
    while True:
        try:
            os.mkdir(LOCK)
            with open(os.path.join(LOCK, 'owner.txt'), 'w') as f:
                f.write('qa_line_run %d %s\n' % (os.getpid(), time.ctime()))
            return
        except FileExistsError:
            age = time.time() - os.path.getmtime(LOCK)
            if age > 25 * 60:
                print('stale lock (%.0f min): taking it over' % (age / 60))
                shutil.rmtree(LOCK, ignore_errors=True)
                continue
            if time.time() - t0 > 40 * 60:
                sys.exit('lock held for 40 min, giving up')
            print('lock held by another run (%.0f s old), waiting...' % age)
            time.sleep(20)


def drop_lock():
    shutil.rmtree(LOCK, ignore_errors=True)


def files_under(base):
    out = {}
    for dp, dn, fn in os.walk(base):
        for f in fn:
            full = os.path.join(dp, f)
            out[os.path.relpath(full, base).replace('\\', '/')] = full
    return out


def digest(p):
    with open(p, 'rb') as f:
        return hashlib.sha256(f.read()).hexdigest()


def flush(p):
    """On the disk for good: on 2026-12-25 the PC went down during a run and files written shortly before came back as zeros."""
    with open(p, 'r+b') as f:
        os.fsync(f.fileno())


def snapshot():
    for rel, full in files_under(USER).items():
        with open(full, 'rb') as f:
            b = f.read()
        if b and not b.strip(b'\0'):
            sys.exit('%s holds only zeros (PC went down?): put it back from a backup first' % full)
    shutil.rmtree(BAK, ignore_errors=True)
    shutil.copytree(USER, BAK)
    for full in files_under(BAK).values():
        flush(full)
    man = {rel: digest(full) for rel, full in files_under(BAK).items()}
    dirs = sorted(os.path.relpath(dp, USER).replace('\\', '/') for dp, dn, fn in os.walk(USER))
    with open(QA + 'userbak_manifest.json', 'w') as f:
        json.dump({'files': man, 'dirs': dirs, 'at': time.ctime()}, f, indent=1)
    return man, dirs


def restore(man, dirs):
    changed = []
    now = files_under(USER)
    for rel, full in now.items():
        if rel not in man:
            os.remove(full)
            changed.append('removed new ' + rel)
    for rel, h in man.items():
        dst = os.path.join(USER, rel)
        if not os.path.exists(dst) or digest(dst) != h:
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy2(os.path.join(BAK, rel), dst)
            flush(dst)
            changed.append('rewrote ' + rel)
    for dp, dn, fn in sorted(os.walk(USER), reverse=True):
        rel = os.path.relpath(dp, USER).replace('\\', '/')
        if rel not in dirs and not os.listdir(dp):
            os.rmdir(dp)
            changed.append('removed dir ' + rel)
    # Verify.
    bad = [rel for rel, h in man.items() if not os.path.exists(os.path.join(USER, rel)) or digest(os.path.join(USER, rel)) != h]
    extra = [rel for rel in files_under(USER) if rel not in man]
    return changed, bad, extra


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--run', required=True)
    ap.add_argument('--mode', required=True, help='built, ai, beginner, shots, follow; or the mode of another --script')
    ap.add_argument('--from', dest='frm', type=int, default=0)
    ap.add_argument('--to', type=int, default=100000)
    ap.add_argument('--only', default='')
    ap.add_argument('--budget', type=float, default=520.0)
    ap.add_argument('--timeout', type=float, default=600.0)
    ap.add_argument('--script', default='test/line_qa.gd')
    ap.add_argument('--mirror', action='store_true')
    ap.add_argument('--gpu', type=int, default=-1, help='graphics card: 0 fast, 2 the built-in one (a weak card)')
    ap.add_argument('--cores', type=int, default=0, help='only this many processor threads')
    ap.add_argument('--set', action='append', default=[], help='key=value for the probe (cfg.set)')
    a = ap.parse_args()
    out = QA + a.run + '/'
    os.makedirs(out, exist_ok=True)
    cfg = {'run': a.run, 'mode': a.mode, 'from': a.frm, 'to': a.to, 'only': a.only, 'budget_s': a.budget, 'mirror': a.mirror, 'set': dict(x.split('=', 1) for x in a.set)}
    cfg_path = out + 'config_%s.json' % a.mode
    with open(cfg_path, 'w') as f:
        json.dump(cfg, f, indent=1)
    done = out + 'done_%s.json' % a.mode
    if os.path.exists(done):
        os.remove(done)
    take_lock()
    ov = GAME + 'override.cfg'
    ov_bytes = open(ov, 'rb').read()
    if b'ZRProbe' in ov_bytes:
        drop_lock()
        sys.exit('override.cfg still has the ZRProbe line of a run that was cut off: take it out first (copy: work/override.cfg.last)')
    with open(ROOT + 'work/override.cfg.last', 'wb') as f:
        f.write(ov_bytes)
        os.fsync(f.fileno())
    try:
        if game_pids():
            sys.exit('The Zone FPV is running: not starting another game')
        man, dirs = snapshot()
        sett = os.path.join(os.path.dirname(USER), 'settings.cfg')
        sett_bytes = open(sett, 'rb').read()
        with open(QA + 'settings.cfg.last', 'wb') as f:
            f.write(sett_bytes)
            os.fsync(f.fileno())
        before = game_pids()
        env = dict(os.environ, ZR_QA_CFG=cfg_path)
        cmd = ['powershell', '-ExecutionPolicy', 'Bypass', '-File', ROOT + 'tools/run_game_script.ps1', '-Script', ROOT + a.script,
               '-Graphics', '-QuitAfter', '0', '-Log', out + 'game_%s.log' % a.mode]
        if a.gpu >= 0:
            cmd += ['-Gpu', str(a.gpu)]
        if a.cores > 0:
            cmd += ['-Cores', str(a.cores)]
        t0 = time.time()
        try:
            r = subprocess.run(cmd, env=env, timeout=a.timeout, capture_output=True, text=True)
            print(r.stdout.strip(), r.stderr.strip()[-2000:])
        except subprocess.TimeoutExpired:
            print('TIMEOUT after %.0f s' % (time.time() - t0))
            for pid in game_pids() - before:
                subprocess.run(['taskkill', '/PID', str(pid), '/F'], capture_output=True)
                print('killed the game this run started (pid %d)' % pid)
            time.sleep(3)
        print('game run %.0f s' % (time.time() - t0))
        if open(ov, 'rb').read() != ov_bytes:
            open(ov, 'wb').write(ov_bytes)
            print('override.cfg put back')
        probe = GAME + 'mods/zr_probe.gd'
        if os.path.exists(probe):
            os.remove(probe)
        if open(sett, 'rb').read() != sett_bytes:
            open(sett, 'wb').write(sett_bytes)
            flush(sett)
            print('settings.cfg put back')
        changed, bad, extra = restore(man, dirs)
        print('user files: %d put back %s; verify: %d differ, %d extra' % (len(changed), changed[:8], len(bad), len(extra)))
        if bad or extra:
            print('VERIFY FAILED', bad, extra)
    finally:
        drop_lock()
    if os.path.exists(done):
        print(open(done).read()[:3000])
    else:
        print('NO done file: the probe did not finish (see %sgame_%s.log / log_%s.txt)' % (out, a.mode, a.mode))


if __name__ == '__main__':
    main()
