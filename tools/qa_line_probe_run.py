"""Line QA r4 (QA agent 2026-12-22): runs any probe script in the real game once, with the same safety as qa_line_run.py
(one-game lock work/game_lock, refuses while thezone.exe runs, user data snapshotted and put back byte for byte,
ai_lines/ and other new files removed, override.cfg kept, a timed-out run kills only the game it started).

  python tools/qa_line_probe_run.py <script.gd> <log file> [--timeout 1200] [--headless]
"""
import argparse, os, subprocess, sys, time
sys.path.insert(0, os.path.dirname(__file__))
import qa_line_run as R


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('script'); ap.add_argument('log')
    ap.add_argument('--timeout', type=float, default=1200.0)
    ap.add_argument('--headless', action='store_true')
    a = ap.parse_args()
    R.take_lock()
    ov = R.GAME + 'override.cfg'
    ov_bytes = open(ov, 'rb').read()
    try:
        if R.game_pids():
            sys.exit('The Zone FPV is running: not starting another game')
        man, dirs = R.snapshot()
        before = R.game_pids()
        cmd = ['powershell', '-ExecutionPolicy', 'Bypass', '-File', R.ROOT + 'tools/run_game_script.ps1', '-Script', a.script,
               '-QuitAfter', '0', '-Log', a.log]
        if not a.headless:
            cmd.insert(cmd.index('-QuitAfter'), '-Graphics')
        t0 = time.time()
        try:
            r = subprocess.run(cmd, timeout=a.timeout, capture_output=True, text=True)
            print(r.stdout.strip(), r.stderr.strip()[-2000:])
        except subprocess.TimeoutExpired:
            print('TIMEOUT after %.0f s' % (time.time() - t0))
            for pid in R.game_pids() - before:
                subprocess.run(['taskkill', '/PID', str(pid), '/F'], capture_output=True)
                print('killed the game this run started (pid %d)' % pid)
            time.sleep(3)
        print('game run %.0f s' % (time.time() - t0))
        if open(ov, 'rb').read() != ov_bytes:
            open(ov, 'wb').write(ov_bytes)
            print('override.cfg put back')
        probe = R.GAME + 'mods/zr_probe.gd'
        if os.path.exists(probe):
            os.remove(probe)
        changed, bad, extra = R.restore(man, dirs)
        print('user files: %d put back %s; verify: %d differ, %d extra' % (len(changed), changed[:8], len(bad), len(extra)))
        if bad or extra:
            print('VERIFY FAILED', bad, extra)
    finally:
        R.drop_lock()


if __name__ == '__main__':
    main()
