"""Line QA r4 (2026-12-21): Python port of the race view's tracker in godot/racemod/guide.gd (set_progress -> _follow,
_walk_s, _earliest_near_s, reset_follow). Kept step for step with the GDScript so the QA replays judge the code the game
runs; tools/qa_line_tracker_check.py (+ test/checkproj/tests/follow_replay.gd) drives the real guide.gd headless on the
same flights and compares.

  t = Tracker(P, S, lap, hint)       P = lap points (n x 3), S = their distance along the lap (S[-1] = lap)
  s = t.step(p, next_gate, G)        G = gate_s; returns the lit window's start (unwrapped, in [G[prev], G[next]])
  t.reset()                          the drone was teleported (G, respawn, R): guide.reset_follow()
"""
import numpy as np

FOLLOW_PULL = 0.02
FOLLOW_SLACK = 0.05
FOLLOW_SLACK_K = 0.15
FOLLOW_JUMP = 4.0
FOLLOW_GAIN = 1.0
FOLLOW_CATCH = 2.0
FOLLOW_CREEP = 0.05
FOLLOW_NEAR = 0.3
FOLLOW_NEAR_K = 0.1
FOLLOW_HEAD = 0.5
FOLLOW_HEAD_MIN = 0.5
FOLLOW_HEAD_MAX = 2.0
FOLLOW_DIR_MOVE = 0.05
# b10 (line QA r4 defect 1): re-find on a later piece of the stretch (guide._refind)
REFIND_FAR = 1.5
REFIND_NEAR = 0.35
REFIND_RATIO = 0.3
REFIND_CALLS = 8
REFIND_MOVE = 0.3
REFIND_COS = 0.7


class Tracker:
    def __init__(self, P, S, lap, hint):
        self.P = np.asarray(P, float)
        self.S = np.asarray(S, float)
        self.lap = float(lap)
        self.hint = float(hint)
        self.n = len(self.P)
        self.key = None
        self.fs = -1e9
        self.fp = np.zeros(3)
        self.flag = False
        self.near = FOLLOW_NEAR + FOLLOW_NEAR_K * max(self.hint, 0.6)
        self.head = min(max(FOLLOW_HEAD * max(self.hint, 0.6), FOLLOW_HEAD_MIN), FOLLOW_HEAD_MAX)
        self.dir = np.zeros(3)
        self.head_d = max(0.5 * max(self.hint, 0.6), 0.5)
        self.rn = 0
        self.rmoved = 0.0
        self.rs = -1e9

    def reset(self):
        self.flag = True

    # --- helpers mirroring guide.gd ---
    def point_at(self, s):
        return np.array([np.interp(s, self.S, self.P[:, k]) for k in range(3)])

    def index_at(self, s):
        laps = np.floor(s / self.lap) if self.lap > 0 else 0.0
        local = s - laps * self.lap
        lo = int(np.searchsorted(self.S, local, side='right')) - 1
        lo = min(max(lo, 0), self.n - 2)
        return lo + int(laps) * self.n

    def s_of(self, v):
        v = np.asarray(v)
        return self.S[np.mod(v, self.n)] + self.lap * np.floor_divide(v, self.n)

    def dist(self, v, p):
        return np.sqrt(np.sum((self.P[np.mod(v, self.n)] - p) ** 2, axis=-1))

    def cost_d(self, v, p):
        # distance + heading term: a piece of line running against the way the drone moves costs up to 2 x head
        d = self.dist(v, p)
        if not self.dir.any():
            return d
        t = self.P[np.mod(np.asarray(v) + 1, self.n)] - self.P[np.mod(np.asarray(v) - 1, self.n)]
        ln = np.sqrt(np.sum(t * t, axis=-1))
        cosv = np.where(ln > 1e-6, np.sum(t * self.dir, axis=-1) / np.maximum(ln, 1e-6), 1.0)
        # only off the line: a drone ON the line that turns back is where it is, whichever way it flies
        return d + self.head * (1.0 - cosv) * np.minimum(d / self.head_d, 1.0)

    def walk(self, p, s0, s1, seed, reach, ahead):
        if self.n < 2 or self.lap <= 0:
            return min(max(seed, s0), s1)
        v0 = self.index_at(min(max(seed, s0), s1))
        if self.s_of(v0) < s0 - 1e-4:
            v0 += 1
        s_best = min(max(float(self.s_of(v0)), s0), s1)
        d0 = float(self.cost_d(v0, p))
        c_best = d0 + FOLLOW_PULL * abs(s_best - seed)
        span = self.n * 2
        for dr in (1, -1):
            vs = v0 + dr * np.arange(1, span + 1)
            ss = self.s_of(vs)
            ok = (ss <= s1 + 1e-4) & (ss >= s0 - 1e-4) & (np.abs(ss - seed) <= reach)
            stop = int(np.argmin(ok)) if not ok.all() else len(ok)
            vs, ss = vs[:stop], ss[:stop]
            if not len(vs):
                continue
            d = self.cost_d(vs, p)
            dd = self.dist(vs, p)
            low_before = np.minimum.accumulate(np.concatenate([[d0], d]))[:-1]
            brk = (d > low_before) & (d > low_before + FOLLOW_SLACK + FOLLOW_SLACK_K * low_before)
            if brk.any():
                k = int(np.argmax(brk))
                vs, ss, d, dd = vs[:k], ss[:k], d[:k], dd[:k]
            if not len(vs):
                continue
            c = d + FOLLOW_PULL * np.abs(ss - seed)
            # Ahead of where the drone could have got to along the line, only a point the drone is right on counts.
            c = np.where((ss - seed > ahead + FOLLOW_CATCH * np.maximum(d0 - d, 0.0)) & (dd > self.near), np.inf, c)
            i = int(np.argmin(c))
            if c[i] < c_best:
                c_best, s_best = float(c[i]), float(ss[i])
        return min(max(s_best, s0), s1)

    def earliest_near(self, p, s0, s1):
        if self.n < 2 or self.lap <= 0:
            return s0
        v0 = self.index_at(s0)
        v1 = self.index_at(s1) + 1
        vs = np.arange(v0, v1 + 1)
        ss = self.s_of(vs)
        m = (ss >= s0 - 1e-4) & (ss <= s1 + 1e-4)
        if not m.any():
            return s0
        vs, ss = vs[m], ss[m]
        d = self.dist(vs, p)
        dmin = float(d.min())
        tol = 0.25 + 0.25 * dmin
        i = int(np.argmax(d <= dmin + tol))
        return float(ss[i])

    def step(self, p, next_gate, G):
        p = np.asarray(p, float)
        n = len(G)
        prev = (next_gate - 1) % n
        frm, to = float(G[prev]), float(G[next_gate])
        if to <= frm:
            to += self.lap
        key = next_gate
        L = max(self.hint, 0.6)
        jump = max(FOLLOW_JUMP, 2.0 * L)
        seed = self.fs
        reach = max(3.0 * L, 5.0)
        ahead = np.inf
        moved = float(np.linalg.norm(p - self.fp))
        fresh = self.key != key or self.fs < frm - 1e-3 or self.fs > to + 1e-3
        if fresh or (self.flag and moved > 0.3) or moved > jump:
            self.dir = np.zeros(3)
        elif moved > FOLLOW_DIR_MOVE:
            self.dir = (p - self.fp) / moved
        if fresh:
            seed = frm
            if float(np.linalg.norm(self.point_at(frm % self.lap) - p)) > jump:
                seed = self.earliest_near(p, frm, to)
                reach = np.inf
        elif (self.flag and moved > 0.3) or moved > jump:
            seed = self.earliest_near(p, frm, to)
            reach = np.inf
        else:
            reach += moved
            ahead = moved * FOLLOW_GAIN + FOLLOW_CREEP
        teleported = (self.flag and moved > 0.3) or moved > jump
        self.flag = False
        s = self.walk(p, frm, to, seed, reach, ahead)
        if fresh or teleported:
            self.rn = 0
            self.rmoved = 0.0
        else:
            s = self.refind(p, s, to, L, moved)
        self.key, self.fs, self.fp = key, s, p
        return s

    def refind(self, p, s, to, L, moved):
        if self.n < 4 or self.lap <= 0:
            return s
        d_cur = float(np.linalg.norm(self.point_at(s % self.lap) - p))
        if d_cur < REFIND_FAR * L or not self.dir.any():
            self.rn = 0; self.rmoved = 0.0
            return s
        v0 = self.index_at(s + L) + 1
        v1 = self.index_at(to)
        if v1 < v0:
            self.rn = 0; self.rmoved = 0.0
            return s
        vs = np.arange(v0, v1 + 1)
        d = self.dist(vs, p)
        i = int(np.argmin(d))
        best_v, best_d = int(vs[i]), float(d[i])
        if best_d > REFIND_NEAR * L or best_d > REFIND_RATIO * d_cur:
            self.rn = 0; self.rmoved = 0.0
            return s
        # the earliest piece about as near
        e = np.where(d[:i] <= best_d + 0.5 * L)[0]
        if len(e):
            best_v = int(vs[int(e[0])])
        t = self.P[(best_v + 1) % self.n] - self.P[(best_v - 1) % self.n]
        tl = float(np.linalg.norm(t))
        if tl < 1e-6 or float(np.dot(t / tl, self.dir)) < REFIND_COS:
            self.rn = 0; self.rmoved = 0.0
            return s
        s_c = float(self.s_of(best_v))
        if self.rn > 0 and abs(s_c - self.rs) > L + moved:
            self.rn = 0; self.rmoved = 0.0
        self.rn += 1
        self.rmoved += moved
        self.rs = s_c
        if self.rn < REFIND_CALLS or self.rmoved < REFIND_MOVE * L:
            return s
        self.rn = 0; self.rmoved = 0.0
        return self.walk(p, s, to, s_c, L, np.inf)
