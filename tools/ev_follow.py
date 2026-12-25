"""Line QA r4 helper: the r4 tracker (qa_line_tracker.Tracker) on every follow_stress scenario + the extra on/cut
flights, in parallel, 'cur' only. Also reports LAG (window starting more than max(1.5 L, 2 m) BEHIND the drone).
  python tools/ev_follow.py <run> [--src tracks ...] [--only text]"""
import argparse, glob, json, os, sys
from multiprocessing import Pool
import numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import qa_line_follow_stress as FS
import qa_line_metrics as M
from qa_line_extra import at_s
from qa_line_tracker import Tracker

FS.ALGOS = ('cur',)


def onc(d):
    P = np.array(d['lap'], float); S = M.arc(P); lap = float(S[-1]); G = [float(g) for g in d['gate_s']]
    L = max(float(d['hint']), 0.6); ds = 0.3 if L > 1.0 else 0.12; thr = max(1.5 * L, 2.0)
    out = {}
    for kind in ('on', 'cut'):
        t = Tracker(P, S, lap, float(d['hint'])); hid = 0.0; lag = 0.0
        for k in range(int(lap / ds)):
            s = G[0] + k * ds; sl = s % lap
            p = at_s(P, S, sl) if kind == 'on' else np.mean([at_s(P, S, (s + (j - 3) / 3.0 * 0.75 * L) % lap) for j in range(7)], axis=0)
            aheads = [((g - sl) % lap) for g in G]
            cand = [(a, gi) for gi, a in enumerate(aheads) if a > 1e-4]
            nxt = min(cand)[1] if cand else 0
            f = t.step(p, nxt, G)
            err = ((f - sl + lap * 0.5) % lap) - lap * 0.5
            hid += ds if err > thr else 0.0
            lag += ds if err < -thr else 0.0
        out[kind] = round(hid, 1); out[kind + '_lag'] = round(lag, 1)
    return out


def job(f):
    d = json.load(open(f))
    r = FS.run_line(d)
    if r is None:
        return None
    o = r['cur']
    o.update(onc(d))
    return os.path.basename(os.path.dirname(f)) + '/' + os.path.basename(f)[:-5], o


if __name__ == '__main__':
    ap = argparse.ArgumentParser(); ap.add_argument('run'); ap.add_argument('--src', nargs='+', default=['tracks', 'ai', 'beginner'])
    ap.add_argument('--only', default=''); a = ap.parse_args()
    files = [f for src in a.src for f in sorted(glob.glob(FS.ROOT + a.run + '/' + src + '/*.json')) if a.only in os.path.basename(f)]
    with Pool(12) as pool:
        res = [r for r in pool.map(job, files) if r]
    keys = ('gback50', 'gback90', 'wide', 'back', 'offL', 'offR', 'weave', 'on', 'cut', 'on_lag', 'cut_lag')
    for src in a.src:
        rs = [(n, o) for n, o in res if n.startswith(src + '/')]
        print('== %s (%d)  ' % (src, len(rs)) + '  '.join('%s %.0f/%d' % (k, sum(o[k] for _, o in rs), sum(1 for _, o in rs if o[k] > 0)) for k in keys))
        w = sorted(((sum(o[k] for k in keys[:9]), n, o['worst'][:3]) for n, o in rs), reverse=True)[:6]
        for x, n, ww in w:
            if x > 0:
                print('   %-55s %.1f %s' % (n, x, ww))
