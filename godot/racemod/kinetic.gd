extends RefCounted
# Kinetic racing line (owner 2026-12-17: "are kinetic race line possible"): the guide line flown by a simulated
# drone. A point mass with the drone class's thrust, gravity and air drag chases a point running ahead of it on the
# guide line, at the speed that stretch of line allows (how hard it can turn, brake and accelerate). The guide line is
# where a pilot aims; the kinetic line is where the drone actually goes: it swings wide out of fast turns, cuts in
# towards apexes and slows into tight loops. Gates hold it: the chased point never runs past the next opening before
# the drone is through it, and past an opening it runs on straight along the gate's direction, so the drone flies
# through square.
#
# fly(ref, gates, hint) -> { points, speeds (m/s per point), lap_time (s), missed (gate indices), top_speed }
#   ref    the guide's lap (guide.loop_points, closed: last point = first, starting in the first opening)
#   gates  [{pos, dir, half (Vector2: half width, half height)}] in race order, gates[0] = the lap start
#   hint   the drone scale (course.scale_hint: 3.0 = 5-inch MultiGP, 1.5 = school / 3-inch, 0.3 = whoop)

const G: float = 9.81


static func params(hint: float) -> Dictionary:
	# Top speed and thrust (as g) of the class: a 5-inch race quad does ~30 m/s and pulls 7 g; a whoop 4.5 m/s, 4 g.
	# response: how fast it settles onto where it is aimed (1/s); small quads react quicker.
	var top: float = clampf(10.0 * hint, 4.5, 30.0)
	return {"top": top, "thrust": G * (7.0 if hint >= 1.0 else 4.0), "response": clampf(1.2 * top / hint, 6.0, 26.0)}


static func fly(ref: PackedVector3Array, gates: Array, hint: float) -> Dictionary:
	var prm: Dictionary = params(hint)
	var top: float = float(prm["top"])
	var thrust: float = float(prm["thrust"])
	var side_acc: float = sqrt(thrust * thrust - G * G)
	var drag: float = side_acc / (top * top)
	var response: float = float(prm["response"])

	# 1. The reference, resampled evenly.
	var ds: float = clampf(hint * 0.04, 0.02, 0.12)
	var pts: PackedVector3Array = _resample(ref, ds)
	var n: int = pts.size()
	if n < 8 or gates.is_empty():
		return {}
	var lap_len: float = float(n) * ds

	# 2. Where each gate sits on it (in order, each after the one before).
	var gate_k: PackedInt32Array = PackedInt32Array()
	var from: int = 0
	for gi: int in gates.size():
		var gp: Vector3 = (gates[gi] as Dictionary)["pos"]
		var gdir: Vector3 = ((gates[gi] as Dictionary)["dir"] as Vector3).normalized()
		var gh: Vector2 = (gates[gi] as Dictionary).get("half", Vector2(0.75, 0.75))
		var best: int = from
		var best_d: float = INF
		var span: int = n if gi == 0 else n - (from if gi > 0 else 0)
		# The first pass of the line through this opening the way it is flown (a gate flown both ways is passed twice
		# at its centre; the later pass belongs to a later number).
		var near: float = pow(maxf(minf(gh.x, gh.y), 0.1), 2.0)
		for o: int in span:
			var k: int = from + o
			var d: float = pts[k % n].distance_squared_to(gp)
			var tan: Vector3 = pts[(k + 1) % n] - pts[(k - 1 + n) % n]
			if tan.dot(gdir) <= 0.0:
				continue
			if d < best_d:
				best_d = d
				best = k
			elif best_d < near and d > 4.0 * near:
				break
		if gi == 0:
			best = 0
		gate_k.append(best)
		from = best + 1

	# 3. The speed the line allows: turning limited by sideways thrust, then braking / accelerating limits.
	var w: int = maxi(2, int(round(maxf(0.35 * hint, 0.12) / ds)))
	var v_lim: PackedFloat32Array = PackedFloat32Array()
	v_lim.resize(n)
	for i: int in n:
		var a: Vector3 = pts[(i - w + n) % n] - pts[i]
		var b: Vector3 = pts[(i + w) % n] - pts[i]
		var c: float = (a - b).length()
		var k_curv: float = 2.0 * a.cross(b).length() / maxf(a.length() * b.length() * c, 1e-6)
		v_lim[i] = minf(top, sqrt(side_acc * 0.8 / maxf(k_curv, 1e-4)))
	var acc_up: float = side_acc * 0.55
	var acc_down: float = side_acc * 0.85
	for rounds: int in 2:
		for i: int in n:
			var prev: float = v_lim[(i - 1 + n) % n]
			v_lim[i] = minf(v_lim[i], sqrt(prev * prev + 2.0 * acc_up * ds))
		for o: int in n:
			var i: int = n - 1 - o
			var nxt: float = v_lim[(i + 1) % n]
			v_lim[i] = minf(v_lim[i], sqrt(nxt * nxt + 2.0 * acc_down * ds))

	# 4. Fly it. A missed opening is practised like a pilot would: brake a little earlier into it and fly again.
	var r: Dictionary = {}
	var span_s: float = 1.2 * top
	# focus: how far ahead the pilot looks there (1 = normal); a gate missed again is flown looking closer.
	var focus: PackedFloat32Array = PackedFloat32Array()
	focus.resize(n)
	focus.fill(1.0)
	for attempt: int in 14:
		r = _simulate(pts, ds, v_lim, focus, gate_k, gates, hint, top, thrust, drag, response)
		r["attempts"] = attempt + 1
		if (r["missed"] as Array).is_empty() and bool(r["finished"]):
			break
		for gi: Variant in r["missed"]:
			var gk: int = gate_k[int(gi)] if int(gi) > 0 else n
			var span: int = int(span_s / ds)
			for o: int in span:
				var k: int = (gk - o + n) % n
				v_lim[k] *= lerpf(0.82, 1.0, float(o) / float(span))
				if attempt >= 2:
					focus[k] = maxf(focus[k] * lerpf(0.75, 1.0, float(o) / float(span)), 0.25)
		for o: int in n:
			var i: int = n - 1 - o
			var nxt: float = v_lim[(i + 1) % n]
			v_lim[i] = minf(v_lim[i], sqrt(nxt * nxt + 2.0 * acc_down * ds))
	return r


static func _simulate(pts: PackedVector3Array, ds: float, v_lim: PackedFloat32Array, focus: PackedFloat32Array, gate_k: PackedInt32Array, gates: Array,
		hint: float, top: float, thrust: float, drag: float, response: float) -> Dictionary:
	var n: int = pts.size()
	var lap_len: float = float(n) * ds
	var dt: float = 1.0 / 240.0
	var tangent: Vector3 = (pts[1] - pts[0]).normalized()
	var p: Vector3 = pts[0] - tangent * 0.05
	var v: Vector3 = tangent * v_lim[0]
	var progress: int = 0                        # unwrapped index of the reference point the drone is at
	var next_gate: int = 0                       # gates[0] is crossed first (the start), then each in turn, then 0 again
	var laps_gate: int = 0                       # gates passed (or missed) so far, start crossing included
	var started: bool = false
	var t: float = 0.0
	var out: PackedVector3Array = PackedVector3Array()
	var speeds: PackedFloat32Array = PackedFloat32Array()
	var missed: Array = []
	var miss_at: Array = []
	var top_seen: float = 0.0
	var steps: int = 0
	var max_steps: int = int(lap_len / maxf(top * 0.08, 0.3) / dt) + 2000
	# Searched ahead for where the drone is on the line: about its own size (a whoop lattice lap passes the same spot
	# several times within a metre, so a wider search jumps to a later pass).
	var window: int = int(maxf(0.6 * hint, 0.15) / ds) + 6
	var prev_side: float = ((p - _gp(gates, 0)).dot(_gd(gates, 0)))
	while steps < max_steps:
		steps += 1
		# Where on the reference the drone is now (searching ahead only).
		var best: int = progress
		var best_d: float = INF
		for o: int in window:
			var k: int = progress + o
			var d: float = pts[k % n].distance_squared_to(p)
			if d < best_d:
				best_d = d
				best = k
		progress = best
		var speed: float = v.length()
		top_seen = maxf(top_seen, speed)
		var look: float = clampf(0.3 * speed, 0.35 * hint, 6.0) * focus[progress % n]
		var target_k: int = progress + int(look / ds)
		var gk: int = _unwrapped_gate(gate_k, laps_gate, gates.size(), n)
		var target: Vector3 = pts[target_k % n]
		var gp2: Vector3 = _gp(gates, laps_gate % gates.size())
		var gd2: Vector3 = _gd(gates, laps_gate % gates.size())
		var to_gate: float = float(gk - progress) * ds
		if (p - gp2).dot(gd2) < 0.0 and to_gate < 2.0 * look:
			# Closing in on the next opening: line up on the gate's own axis (a point in front of it that slides
			# into the opening and on through it), so it goes through square and near the middle; never past the
			# opening before the drone is through it.
			var axis: Vector3 = gp2 + gd2 * (float(target_k - gk) * ds if target_k > gk else -0.45 * to_gate)
			var w: float = clampf(1.0 - to_gate / (2.0 * look), 0.0, 1.0)
			target = axis if target_k > gk else target.lerp(axis, w)
		var want_speed: float = v_lim[(progress + int(0.15 * look / ds)) % n]
		var to_target: Vector3 = target - p
		var v_des: Vector3 = to_target.normalized() * want_speed if to_target.length() > 1e-4 else v
		var a_cmd: Vector3 = (v_des - v) * response
		var force: Vector3 = a_cmd + Vector3(0.0, G, 0.0) + v * speed * drag
		if force.length() > thrust:
			force = force.normalized() * thrust
		var acc: Vector3 = force - Vector3(0.0, G, 0.0) - v * speed * drag
		v += acc * dt
		var p_new: Vector3 = p + v * dt
		# Through the next opening?
		var gi: int = laps_gate % gates.size()
		var gp: Vector3 = _gp(gates, gi)
		var gd: Vector3 = _gd(gates, gi)
		var side_new: float = (p_new - gp).dot(gd)
		# A crossing of its plane counts only at the opening itself (as the game's checkpoint does): one through the
		# next gate of a stack or a side-by-side row is no attempt at this one.
		var at_gate: bool = false
		if prev_side < 0.0 and side_new >= 0.0:
			var tt0: float = prev_side / (prev_side - side_new)
			var off: Vector3 = p.lerp(p_new, tt0) - gp
			var r0: Vector3 = gd.cross(Vector3.UP)
			r0 = r0.normalized() if r0.length() > 0.3 else Vector3.RIGHT
			var u0: Vector3 = r0.cross(gd).normalized()
			at_gate = absf(off.dot(r0)) < _gh(gates, gi).x + 0.5 and absf(off.dot(u0)) < _gh(gates, gi).y + 0.5
		if at_gate:
			var tt: float = prev_side / (prev_side - side_new)
			var hit: Vector3 = p.lerp(p_new, tt) - gp
			var right: Vector3 = gd.cross(Vector3.UP)
			if right.length() < 0.3:
				right = Vector3.RIGHT
			right = right.normalized()
			var up: Vector3 = right.cross(gd).normalized()
			var half: Vector2 = _gh(gates, gi)
			if absf(hit.dot(right)) > half.x or absf(hit.dot(up)) > half.y:
				missed.append(gi)
				miss_at.append([gi, snappedf(hit.dot(right), 0.01), snappedf(hit.dot(up), 0.01), "outside"])
			if laps_gate == 0:
				started = true
				t = 0.0
			laps_gate += 1
			if laps_gate > gates.size():
				break                              # back through the start: the lap is done
			var ng: int = laps_gate % gates.size()
			prev_side = (p_new - _gp(gates, ng)).dot(_gd(gates, ng))
		elif progress > _unwrapped_gate(gate_k, laps_gate, gates.size(), n) + int(2.0 * hint / ds) + 4:
			# Went by it without going through.
			missed.append(gi)
			miss_at.append([gi, snappedf(p.distance_to(gp), 0.01), snappedf((p - gp).dot(gd), 0.01), "passed by"])
			laps_gate += 1
			if laps_gate > gates.size():
				break
			var ng2: int = laps_gate % gates.size()
			prev_side = (p_new - _gp(gates, ng2)).dot(_gd(gates, ng2))
		else:
			prev_side = side_new
		p = p_new
		t += dt
		if started and steps % 3 == 0:
			out.append(p)
			speeds.append(v.length())
	return {"points": out, "speeds": speeds, "lap_time": t, "missed": missed, "miss_at": miss_at, "top_speed": top_seen, "finished": laps_gate > gates.size()}


static func _unwrapped_gate(gate_k: PackedInt32Array, passed: int, count: int, n: int) -> int:
	if passed >= count:
		return gate_k[0] + n * (passed / count)
	return gate_k[passed]


static func _gp(gates: Array, i: int) -> Vector3:
	return (gates[i] as Dictionary)["pos"]


static func _gd(gates: Array, i: int) -> Vector3:
	return ((gates[i] as Dictionary)["dir"] as Vector3).normalized()


static func _gh(gates: Array, i: int) -> Vector2:
	return (gates[i] as Dictionary).get("half", Vector2(0.75, 0.75))


static func _resample(ref: PackedVector3Array, ds: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	if ref.size() < 2:
		return out
	out.append(ref[0])
	var carry: float = 0.0
	for i: int in range(1, ref.size()):
		var a: Vector3 = ref[i - 1]
		var b: Vector3 = ref[i]
		var seg: float = a.distance_to(b)
		var at: float = ds - carry
		while at <= seg:
			out.append(a.lerp(b, at / seg))
			at += ds
		carry = seg - (at - ds)
	# The lap is closed: drop the last point if it sits on the first.
	if out.size() > 2 and out[out.size() - 1].distance_to(out[0]) < ds * 0.5:
		out.resize(out.size() - 1)
	return out
