extends RefCounted
# Cubic Bezier fitting for the drawn racing line (owner 2026-12-17: "make the race line already have points that i can
# manipulate for smoother line. also add in 2 sub points to control the curve point better").
# The automatic line is turned into a few anchors with two handles each, as close to it as `tol` (Schneider's
# least-squares fit with fixed end tangents, split at the worst point until it fits).


# Fits the points q (in flying order) with cubic Beziers that leave q[0] along t0 and arrive at q[-1] along t1.
# Returns {"a0": handle length at q[0], "a1": handle length at q[-1], "mid": [[pos, in, out], ...]} where "mid" are the
# anchors the fit added between the two ends (their handles are offsets from pos, in a straight line through it).
static func fit(q: PackedVector3Array, t0: Vector3, t1: Vector3, tol: float, depth: int = 0) -> Dictionary:
	var n: int = q.size()
	var length: float = 0.0
	for i: int in range(1, n):
		length += q[i].distance_to(q[i - 1])
	if n < 3 or length < 1e-4:
		return {"a0": length / 3.0, "a1": length / 3.0, "mid": []}
	t0 = t0.normalized() if t0.length() > 1e-6 else (q[1] - q[0]).normalized()
	t1 = t1.normalized() if t1.length() > 1e-6 else (q[n - 1] - q[n - 2]).normalized()
	var u: PackedFloat32Array = PackedFloat32Array()
	u.resize(n)
	var acc: float = 0.0
	for i: int in n:
		if i > 0:
			acc += q[i].distance_to(q[i - 1])
		u[i] = acc / length
	var lens: Vector2 = _solve(q, u, t0, t1, length)
	for round_i: int in 4:
		_reparam(q, u, q[0], q[0] + t0 * lens.x, q[n - 1] - t1 * lens.y, q[n - 1])
		lens = _solve(q, u, t0, t1, length)
	var worst: float = 0.0
	var split: int = n / 2
	var p1: Vector3 = q[0] + t0 * lens.x
	var p2: Vector3 = q[n - 1] - t1 * lens.y
	for i: int in range(1, n - 1):
		var d: float = q[i].distance_to(point(q[0], p1, p2, q[n - 1], u[i]))
		if d > worst:
			worst = d
			split = i
	if worst <= tol or n < 9 or depth >= 12:
		return {"a0": lens.x, "a1": lens.y, "mid": []}
	split = clampi(split, 4, n - 5)
	var tm: Vector3 = q[split + 2] - q[split - 2]
	if tm.length() < 1e-6:
		tm = q[split + 1] - q[split - 1]
	tm = tm.normalized()
	var left: Dictionary = fit(q.slice(0, split + 1), t0, tm, tol, depth + 1)
	var right: Dictionary = fit(q.slice(split), tm, t1, tol, depth + 1)
	var mid: Array = (left["mid"] as Array).duplicate()
	mid.append([q[split], -tm * float(left["a1"]), tm * float(right["a0"])])
	mid.append_array(right["mid"])
	return {"a0": left["a0"], "a1": right["a1"], "mid": mid}


static func point(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var s: float = 1.0 - t
	return p0 * (s * s * s) + p1 * (3.0 * s * s * t) + p2 * (3.0 * s * t * t) + p3 * (t * t * t)


# Splits the Bezier p0..p3 at t (de Casteljau): [left p1, left p2, the point, right p1, right p2].
static func split(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Array:
	var a: Vector3 = p0.lerp(p1, t)
	var b: Vector3 = p1.lerp(p2, t)
	var c: Vector3 = p2.lerp(p3, t)
	var d: Vector3 = a.lerp(b, t)
	var e: Vector3 = b.lerp(c, t)
	return [a, d, d.lerp(e, t), e, c]


# Handle lengths (a0 along t0 from q[0], a1 back along t1 from q[-1]) that fit q at parameters u best.
static func _solve(q: PackedVector3Array, u: PackedFloat32Array, t0: Vector3, t1: Vector3, length: float) -> Vector2:
	var n: int = q.size()
	var p0: Vector3 = q[0]
	var p3: Vector3 = q[n - 1]
	var c00: float = 0.0
	var c01: float = 0.0
	var c11: float = 0.0
	var x0: float = 0.0
	var x1: float = 0.0
	for i: int in n:
		var t: float = u[i]
		var s: float = 1.0 - t
		var b0: float = s * s * s
		var b1: float = 3.0 * s * s * t
		var b2: float = 3.0 * s * t * t
		var b3: float = t * t * t
		var a1: Vector3 = t0 * b1
		var a2: Vector3 = -t1 * b2
		c00 += a1.dot(a1)
		c01 += a1.dot(a2)
		c11 += a2.dot(a2)
		var rest: Vector3 = q[i] - (p0 * (b0 + b1) + p3 * (b2 + b3))
		x0 += a1.dot(rest)
		x1 += a2.dot(rest)
	var det: float = c00 * c11 - c01 * c01
	var fallback: Vector2 = Vector2(length / 3.0, length / 3.0)
	if absf(det) < 1e-12:
		return fallback
	var l0: float = (x0 * c11 - x1 * c01) / det
	var l1: float = (c00 * x1 - c01 * x0) / det
	var eps: float = length * 1e-3
	if l0 < eps or l1 < eps or l0 > length * 2.0 or l1 > length * 2.0:
		return fallback
	return Vector2(l0, l1)


# One Newton step per point towards the parameter of the curve point nearest to it.
static func _reparam(q: PackedVector3Array, u: PackedFloat32Array, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3) -> void:
	for i: int in range(1, q.size() - 1):
		var t: float = u[i]
		var s: float = 1.0 - t
		var f: Vector3 = point(p0, p1, p2, p3, t) - q[i]
		var d1: Vector3 = (p1 - p0) * (3.0 * s * s) + (p2 - p1) * (6.0 * s * t) + (p3 - p2) * (3.0 * t * t)
		var d2: Vector3 = (p2 - p1 * 2.0 + p0) * (6.0 * s) + (p3 - p2 * 2.0 + p1) * (6.0 * t)
		var den: float = d1.dot(d1) + f.dot(d2)
		if absf(den) > 1e-9:
			u[i] = clampf(t - f.dot(d1) / den, 0.0, 1.0)


# The sharpest turn (degrees per `step` metres) of the chain of Beziers through `anchors` ([pos, in, out] each, the
# handles as offsets), with the line carried on `step` past both ends along their end tangents.
static func sharpest(anchors: Array, step: float) -> float:
	return sharpest_at(anchors, step).x


# The same, and where (0..1 of the way from the first anchor to the last). Line QA r4 2026-12-22: measured with the
# 0.25 m steps starting anywhere (1/16 step apart) - one start missed a corner another start (the QA probe's, from the
# lap's start) caught at 69 degrees.
static func sharpest_at(anchors: Array, step: float) -> Vector2:
	var dense_pts: PackedVector3Array = PackedVector3Array()
	var first: Array = anchors[0]
	var last: Array = anchors[anchors.size() - 1]
	var t0: Vector3 = (first[2] as Vector3).normalized()
	var t1: Vector3 = -(last[1] as Vector3).normalized()
	dense_pts.append((first[0] as Vector3) - t0 * step)
	for k: int in anchors.size() - 1:
		var a: Array = anchors[k]
		var b: Array = anchors[k + 1]
		for j: int in 64:
			dense_pts.append(point(a[0], (a[0] as Vector3) + (a[2] as Vector3), (b[0] as Vector3) + (b[1] as Vector3), b[0], j / 64.0))
	dense_pts.append(last[0])
	dense_pts.append((last[0] as Vector3) + t1 * step)
	# Every start of the 0.25 m steps, 1/16 of a step apart: the turn at each fine point between the step before and
	# the step after it.
	var fine: PackedVector3Array = resample(dense_pts, step * 0.0625)
	var worst: float = 0.0
	var at: float = 0.0
	var nf: int = fine.size()
	for i: int in range(16, nf - 16):
		var u: Vector3 = fine[i] - fine[i - 16]
		var w: Vector3 = fine[i + 16] - fine[i]
		if u.length_squared() < 1e-12 or w.length_squared() < 1e-12:
			continue
		var ang: float = rad_to_deg(u.angle_to(w))
		if ang > worst:
			worst = ang
			at = float(i) / float(maxi(nf - 1, 1))
	return Vector2(worst, at)


# ---------------------------------------------------------------------------------------------------- refit checks
# Line QA r4 2026-12-22 (a gate flipped on a drawn line: the stretches either side were re-laid with kinks of 70-177
# degrees and once through the flipped gate the wrong way): the editor's refit now measures every attempt the way the
# QA does and keeps one that is clean, so these are the tools for it.

# The chain of Beziers through `anchors` ([pos, in, out], handles as offsets) as a polyline about `step` apart, carried
# on `ext` past both ends along their end tangents (the neighbouring stretches leave and arrive that way).
static func dense(anchors: Array, step: float, ext: float = 0.0) -> PackedVector3Array:
	var raw: PackedVector3Array = PackedVector3Array()
	var first: Array = anchors[0]
	var last: Array = anchors[anchors.size() - 1]
	var t0: Vector3 = (first[2] as Vector3).normalized()
	var t1: Vector3 = -(last[1] as Vector3).normalized()
	if ext > 0.0:
		raw.append((first[0] as Vector3) - t0 * ext)
	for k: int in anchors.size() - 1:
		var a: Array = anchors[k]
		var b: Array = anchors[k + 1]
		var p0: Vector3 = a[0]
		var p1: Vector3 = p0 + (a[2] as Vector3)
		var p3: Vector3 = b[0]
		var p2: Vector3 = p3 + (b[1] as Vector3)
		var reach: float = p0.distance_to(p1) + p1.distance_to(p2) + p2.distance_to(p3)
		var count: int = clampi(int(ceil(reach / maxf(step * 0.5, 1e-3))), 8, 4000)
		for j: int in count:
			raw.append(point(p0, p1, p2, p3, float(j) / float(count)))
	raw.append(last[0])
	if ext > 0.0:
		raw.append((last[0] as Vector3) + t1 * ext)
	return resample(raw, step)


# A polyline resampled every `step` metres along it (first and last point kept).
static func resample(pts: PackedVector3Array, step: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	if pts.is_empty():
		return out
	out.append(pts[0])
	var carry: float = 0.0
	for i: int in range(1, pts.size()):
		var a: Vector3 = pts[i - 1]
		var seg: Vector3 = pts[i] - a
		var l: float = seg.length()
		if l < 1e-9:
			continue
		var at: float = step - carry
		while at <= l:
			out.append(a + seg * (at / l))
			at += step
		carry = l - (at - step)
	if out[out.size() - 1].distance_to(pts[pts.size() - 1]) > step * 0.25:
		out.append(pts[pts.size() - 1])
	return out


# The QA probe's kink measure on a polyline: the sharpest turn per `step` metres, the steps starting anywhere (1/16 of
# a step apart), and where (0..1 along it).
static func step_worst(poly: PackedVector3Array, step: float) -> Vector2:
	var fine: PackedVector3Array = resample(poly, step * 0.0625)
	var worst: float = 0.0
	var at: float = 0.0
	var nf: int = fine.size()
	for i: int in range(16, nf - 16):
		var u: Vector3 = fine[i] - fine[i - 16]
		var w: Vector3 = fine[i + 16] - fine[i]
		if u.length_squared() < 1e-12 or w.length_squared() < 1e-12:
			continue
		var ang: float = rad_to_deg(u.angle_to(w))
		if ang > worst:
			worst = ang
			at = float(i) / float(maxi(nf - 1, 1))
	return Vector2(worst, at)


# Worst turn (degrees) between the chord `span` metres before and the one `span` after any point of an evenly
# resampled polyline (spacing ds): the QA's kink measure is span 0.1 L.
static func kink(poly: PackedVector3Array, ds: float, span: float) -> float:
	var k: int = maxi(int(round(span / maxf(ds, 1e-4))), 1)
	var worst: float = 0.0
	for i: int in range(k, poly.size() - k):
		var u: Vector3 = poly[i] - poly[i - k]
		var w: Vector3 = poly[i + k] - poly[i]
		if u.length_squared() > 1e-10 and w.length_squared() > 1e-10:
			worst = maxf(worst, rad_to_deg(u.angle_to(w)))
	return worst


# The way a drone flies from a (heading ta) to b (heading tb) on circles of radius `rad` in the top view (shortest
# turn - straight - turn), the height eased from a's to b's: points about `step` apart, a included, b not. Empty when
# either heading is too steep for a flat turn.
static func turn_path(a: Vector3, ta: Vector3, b: Vector3, tb: Vector3, rad: float, step: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var fa: Vector2 = Vector2(ta.x, ta.z)
	var fb: Vector2 = Vector2(tb.x, tb.z)
	if fa.length() < 0.5 * ta.length() or fb.length() < 0.5 * tb.length() or fa.length() < 1e-4 or fb.length() < 1e-4 or rad <= 1e-3:
		return out
	var th0: float = fa.angle()
	var path: Array = _dubins(a.x, a.z, th0, b.x, b.z, fb.angle(), rad)
	if path.is_empty():
		return out
	var flat: PackedVector2Array = _dubins_points(a.x, a.z, th0, path, rad, step)
	var total: float = maxf((float(path[1]) + float(path[2]) + float(path[3])) * rad, 1e-4)
	var cum: float = 0.0
	for i: int in flat.size():
		if i > 0:
			cum += flat[i].distance_to(flat[i - 1])
		var t: float = clampf(cum / total, 0.0, 1.0)
		out.append(Vector3(flat[i].x, lerpf(a.y, b.y, t * t * (3.0 - 2.0 * t)), flat[i].y))
	return out


# Total turning (radians) of the shortest such path (0 when there is none).
static func turn_need(a: Vector3, ta: Vector3, b: Vector3, tb: Vector3, rad: float) -> float:
	var fa: Vector2 = Vector2(ta.x, ta.z)
	var fb: Vector2 = Vector2(tb.x, tb.z)
	if fa.length() < 1e-4 or fb.length() < 1e-4:
		return 0.0
	var path: Array = _dubins(a.x, a.z, fa.angle(), b.x, b.z, fb.angle(), rad)
	if path.is_empty():
		return 0.0
	return float(path[1]) + float(path[3]) + (float(path[2]) if (path[0] as String)[1] != "S" else 0.0)


static func _mod2pi(a: float) -> float:
	return fposmod(a, TAU)


# Shortest Dubins path (the same construction as the guide's): [kinds, three lengths in radius units], [] if none.
static func _dubins(x0: float, y0: float, th0: float, x1: float, y1: float, th1: float, rad: float) -> Array:
	var dx: float = (x1 - x0) / rad
	var dy: float = (y1 - y0) / rad
	var d: float = sqrt(dx * dx + dy * dy)
	var th: float = _mod2pi(atan2(dy, dx))
	var al: float = _mod2pi(th0 - th)
	var be: float = _mod2pi(th1 - th)
	var sa: float = sin(al)
	var sb: float = sin(be)
	var ca: float = cos(al)
	var cb: float = cos(be)
	var cab: float = cos(al - be)
	var cand: Array = []
	var p2: float = 2.0 + d * d - 2.0 * cab + 2.0 * d * (sa - sb)
	if p2 >= 0.0:
		var tmp: float = atan2(cb - ca, d + sa - sb)
		cand.append(["LSL", _mod2pi(-al + tmp), sqrt(p2), _mod2pi(be - tmp)])
	p2 = 2.0 + d * d - 2.0 * cab + 2.0 * d * (sb - sa)
	if p2 >= 0.0:
		var tmp2: float = atan2(ca - cb, d - sa + sb)
		cand.append(["RSR", _mod2pi(al - tmp2), sqrt(p2), _mod2pi(-be + tmp2)])
	p2 = -2.0 + d * d + 2.0 * cab + 2.0 * d * (sa + sb)
	if p2 >= 0.0:
		var p: float = sqrt(p2)
		var tmp3: float = atan2(-ca - cb, d + sa + sb) - atan2(-2.0, p)
		cand.append(["LSR", _mod2pi(-al + tmp3), p, _mod2pi(-be + tmp3)])
	p2 = -2.0 + d * d + 2.0 * cab - 2.0 * d * (sa + sb)
	if p2 >= 0.0:
		var p4: float = sqrt(p2)
		var tmp4: float = atan2(ca + cb, d - sa - sb) - atan2(2.0, p4)
		cand.append(["RSL", _mod2pi(al - tmp4), p4, _mod2pi(be - tmp4)])
	var t5: float = (6.0 - d * d + 2.0 * cab + 2.0 * d * (sa - sb)) / 8.0
	if absf(t5) <= 1.0:
		var p5: float = _mod2pi(TAU - acos(t5))
		var tt5: float = _mod2pi(al - atan2(ca - cb, d - sa + sb) + p5 * 0.5)
		cand.append(["RLR", tt5, p5, _mod2pi(al - be - tt5 + p5)])
	var t6: float = (6.0 - d * d + 2.0 * cab + 2.0 * d * (sb - sa)) / 8.0
	if absf(t6) <= 1.0:
		var p6: float = _mod2pi(TAU - acos(t6))
		var tt6: float = _mod2pi(-al - atan2(ca - cb, d + sa - sb) + p6 * 0.5)
		cand.append(["LRL", tt6, p6, _mod2pi(-al + be - tt6 + p6)])
	var best: Array = []
	var best_len: float = INF
	for c: Array in cand:
		var length: float = float(c[1]) + float(c[2]) + float(c[3])
		if length < best_len:
			best_len = length
			best = c
	return best


static func _dubins_points(x0: float, y0: float, th0: float, path: Array, rad: float, step: float) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	var x: float = x0
	var y: float = y0
	var h: float = th0
	for k: int in 3:
		var kind: String = (path[0] as String)[k]
		var amount: float = float(path[k + 1])
		var length: float = amount * rad
		var count: int = maxi(int(ceil(length / step)), 1) if length > 1e-6 else 0
		for i: int in count:
			var f: float = amount * float(i) / float(count)
			if kind == "S":
				out.append(Vector2(x + cos(h) * f * rad, y + sin(h) * f * rad))
			elif kind == "L":
				out.append(Vector2(x + rad * (sin(h + f) - sin(h)), y + rad * (cos(h) - cos(h + f))))
			else:
				out.append(Vector2(x + rad * (sin(h) - sin(h - f)), y + rad * (cos(h - f) - cos(h))))
		if kind == "S":
			x += cos(h) * length
			y += sin(h) * length
		elif kind == "L":
			x += rad * (sin(h + amount) - sin(h))
			y += rad * (cos(h) - cos(h + amount))
			h += amount
		else:
			x += rad * (sin(h) - sin(h - amount))
			y += rad * (cos(h - amount) - cos(h))
			h -= amount
	return out
