"""Line QA r4: drive the REAL guide.gd tracker (set_progress / reset_follow) headless on the same flights the
follow-stress replay flies, and compare it with the Python port (qa_line_tracker.Tracker).

  python tools/qa_line_tracker_check.py <run> [--src tracks] [--only text] [--max N]

1. Python flies every qa_line_follow_stress scenario (gback50/90 with the teleport reset, wide, back, offL/offR/weave)
   on each dump with the port and records every call (drone position, next gate, reset) and its answer.
2. test/checkproj/tests/follow_replay.gd loads godot/racemod/guide.gd (copied into test/checkproj/racemod first),
   sets the dumped lap on a fresh guide and replays the calls: reset_follow() where G was pressed, then
   set_progress(next, true, drone); it writes guide._follow_s after each call.
3. Reports calls that differ by more than 0.05 m. Writes <run>/tracker_check.txt.
"""
import argparse, glob, json, os, shutil, subprocess, sys
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import qa_line_follow_stress as FS
import qa_line_metrics as M
import qa_line_tracker as T

PROJ = 'D:/ClaudeProjects/zone-racemod/'
GODOT = 'E:/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe'


class Rec(T.Tracker):
    log = []

    def __init__(self, *a, **k):
        super().__init__(*a, **k)
        self.calls = []
        Rec.log.append(self.calls)
        self._r = False

    def reset(self):
        self._r = True
        super().reset()

    def step(self, p, nxt, G):
        s = super().step(p, nxt, G)
        self.calls.append([round(float(p[0]), 5), round(float(p[1]), 5), round(float(p[2]), 5), int(nxt), 1 if self._r else 0, s])
        self._r = False
        return s


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('run'); ap.add_argument('--src', default='tracks'); ap.add_argument('--only', default='')
    ap.add_argument('--max', type=int, default=0)
    a = ap.parse_args()
    FS.ALGOS = ('cur',)
    FS.Tracker = Rec
    files = [f for f in sorted(glob.glob(FS.ROOT + a.run + '/' + a.src + '/*.json')) if a.only in os.path.basename(f)]
    if a.max:
        files = files[:a.max]
    lines = []
    for f in files:
        d = json.load(open(f))
        if not d.get('lap') or len(d['lap']) < 4 or len(d.get('gate_s', [])) < 2:
            continue
        P = np.array(d['lap'], np.float32).astype(float)
        S = M.arc(P).astype(np.float32).astype(float)
        d2 = dict(d); d2['lap'] = P.tolist()
        Rec.log = []
        # run_line recomputes S from P with float64: use the float32 copies for both sides
        orig_arc = M.arc
        M.arc = lambda Q: np.asarray(orig_arc(Q)).astype(np.float32).astype(float)
        try:
            FS.run_line(d2)
        finally:
            M.arc = orig_arc
        lines.append({'id': os.path.basename(f)[:-5], 'P': P.tolist(), 'S': S.tolist(), 'lap': float(S[-1]),
                      'G': [float(g) for g in d['gate_s']], 'hint': float(d['hint']), 'flights': Rec.log})
    inp = PROJ + 'test/checkproj/follow_flights.json'
    out = PROJ + 'test/checkproj/follow_answers.json'
    json.dump({'lines': lines}, open(inp, 'w'))
    for g in glob.glob(PROJ + 'godot/racemod/*.gd'):
        shutil.copy(g, PROJ + 'test/checkproj/racemod/')
    r = subprocess.run([GODOT, '--headless', '--path', PROJ + 'test/checkproj', '-s', 'tests/follow_replay.gd'],
                       capture_output=True, text=True, timeout=3000)
    if not os.path.exists(out):
        print(r.stdout[-3000:], r.stderr[-3000:]); sys.exit(1)
    ans = json.load(open(out))
    calls = diff = 0
    worst = []
    for ln, la in zip(lines, ans['lines']):
        for fl, fa in zip(ln['flights'], la):
            for c, sg in zip(fl, fa):
                calls += 1
                e = abs(c[5] - sg)
                if e > 0.05:
                    diff += 1
                    worst.append((round(e, 2), ln['id'], c[:5], round(c[5], 2), round(sg, 2)))
    worst.sort(reverse=True)
    txt = ['tracker check (%s/%s): %d lines, %d calls, %d differ by > 0.05 m between guide.gd and qa_line_tracker.py' %
           (a.run, a.src, len(lines), calls, diff)] + ['  %s' % (w,) for w in worst[:20]]
    os.remove(inp); os.remove(out)
    open(FS.ROOT + a.run + '/tracker_check%s.txt' % ('_' + a.src if a.src != 'tracks' else ''), 'w').write('\n'.join(txt))
    print('\n'.join(txt))


if __name__ == '__main__':
    main()
