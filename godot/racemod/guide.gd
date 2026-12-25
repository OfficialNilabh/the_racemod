extends Node3D
# Racing line through the checkpoints of the track shown in the level. Purely visual.
# build() makes the path once; set_progress() moves the lit window during a race; preview shows the whole lap.

const SHADER: Shader = preload("res://racemod/guide.gdshader")

const COLOR_START: Color = Color(0.0, 0.9, 1.0)
const COLOR_MIDDLE: Color = Color(0.55, 0.5, 1.0)
const COLOR_END: Color = Color(1.0, 0.1, 0.95)
# In a race the line reaches two gates ahead of the drone: the next one and the one after it.
const LOOKAHEAD_GATES: int = 1
# Flag turns: radius round the pole, x the drone size (1 m for a 5 inch quad).
# Flag turn radius (x scale hint), widening with the room to the passes either side (FLAG_SPREAD x the nearer one):
# measured against the organisers' own racing lines (tools/line_compare.py, 2026-12-18: 12 tracks with real lines)
# 0.35 flat -> 1.53 m mean off them, 0.5 + 0.2 spread -> 1.25 m, tight MultiGP tracks unchanged.
const FLAG_R: float = 0.5
const FLAG_SPREAD: float = 0.2
# How far the flag guard pushes a DRAWN line onto a flag's side (x scale hint): kept at the old radius - the study
# above was of auto-laid turns; a bigger push on drawn lines broke more fuzzed states (probe_line_stress, Ursa).
const GUARD_R: float = 0.35

var lap_length: float = 0.0
var run_up_length: float = 0.0
# The run-up from the pad to the first gate as drawn (for the checks).
var run_points: PackedVector3Array = PackedVector3Array()
# Path samples of the lap (closed) and their distance along it; gate_s[i] = distance at checkpoint i.
var loop_points: PackedVector3Array = PackedVector3Array()
var loop_s: PackedFloat32Array = PackedFloat32Array()
var gate_s: PackedFloat32Array = PackedFloat32Array()
# Distance along the lap of each node passed to build() (-1 where it has none): the editor maps a click on the line
# to the leg it lies on.
var node_s: PackedFloat32Array = PackedFloat32Array()
# Course faults the line had to work round (a flag side that turns against its gate), for the track audit.
var warnings: Array = []
var _fence_warned: bool = false
var _blocked_warned: bool = false
var _frames_now: Array = []           # the frames of the track being built (for the ways' own checks)
# The lap before smoothing (for the offline line checks).
var raw_points: PackedVector3Array = PackedVector3Array()
var debug_ways: Array = []
# Drawn-curve mode (owner 2026-12-17: "make the race line already have points that i can manipulate ... add in 2 sub
# points to control the curve"): the lap's anchors in lap order, from the first gate, each {"node": index into the
# nodes given to build(), "pos", "in", "out" (handle offsets, world), "cp": a gate crossing, "i": its loop point,
# "s": its distance along the lap}. Empty when the line is the automatic one.
var curve_anchors: Array = []

var _line: MeshInstance3D
# Lines built only to be measured (the auto line's trials, on a worker thread): no run-up, no mesh.
var measure_only: bool = false
# Drawn line: a flag the track maker's curve passes on the wrong side, through its pole or nowhere near gets a turn
# round it laid in when the line is built (nothing is stored in the track, so no edit can leave it broken). Off only
# to measure the difference (test/probe_line_stress.gd).
var flag_guard: bool = true
# Turns the guard laid in on the last build (flag node index -> true).
var guarded: Dictionary = {}
# What the guard did on the last build, for tests: {node, kind, best, d, lat, shift, len_b, len_a, lo, hi}.
var guard_log: Array = []
var _cp_straight: Array = []          # the last build's gate straights, crossing info and spacing (_restore_passes)
var _cp_info: Array = []
var _ds: float = 0.1
var _hint: float = 3.0
# Bumped on every change of the line: the flag panels are placed on it (flags.gd).
var version: int = 0
# Bumped on every build only.
var builds: int = 0
var _material: ShaderMaterial
# The map's own solid parts (fences, walls, roofs - not the track's pieces): course.gd sets a Callable(from, to) ->
# true when that segment runs into one. Unset (worker threads, offline tests): the line does not know the map.
var map_probe: Callable = Callable()
var _ceiling: float = INF
var _shown: Vector2i = Vector2i(-9, -9)
var _shown_from: float = -1e9
# Where the race view last found the drone on the line (set_progress), and on which stretch.
var _follow_key: Vector2i = Vector2i(-9, -9)
var _follow_s: float = -1e9
var _follow_p: Vector3 = Vector3.ZERO
# Set by reset_follow() (the drone was teleported: G back to the gate, a respawn after a crash, R): the next
# set_progress finds the drone afresh in its stretch instead of walking on from where it was.
var _follow_reset: bool = false
# The way the drone last moved (unit vector; zero = not known yet).
var _follow_dir: Vector3 = Vector3.ZERO
# The race view's tracker (set_progress -> _follow, line QA r4 2026-12-21; tools/qa_line_tracker.py is a step-for-step
# Python copy that the QA tools replay). The lit window starts at the point of the line nearest to the drone, found by
# walking along the line from where it was found last, both ways, for as long as the cost (the distance, plus a heading
# term) keeps falling, give or take a little slack for wiggles. So it is the nearest point of the stretch of line the
# drone is beside, never a later (or earlier) pass of the same spot: that lies beyond a hill of distance (a whole
# orbit, the far leg of a hairpin). It moves with the drone, forward and back, at any distance off the line.
# - Heading term: off the line, a piece of line running against the way the drone flies costs up to 2 x FOLLOW_HEAD x L
#   (none ON the line: a drone that turns back on the line is where it is). A drone flying the inside of a hairpin is
#   found on the leg it flies along, not on the one beside it.
# - The window may run ahead of the last place only about as far as the drone moved (FOLLOW_GAIN, FOLLOW_CREEP), more
#   where that point is much nearer (FOLLOW_CATCH per metre of cost saved), or where the drone is right on the line
#   (FOLLOW_NEAR): a drone drifting wide past a part of the line that curls back towards it does not skip ahead to it.
# - G, a respawn, R or a jump: reset_follow / FOLLOW_JUMP start again from the earliest point of the stretch that is
#   about as near as the nearest one (never the end of an orbit that comes back past the gate).
const FOLLOW_PULL: float = 0.02         # metres of cost per metre along the line from the last place: ties stay put
const FOLLOW_SLACK: float = 0.05        # metres (+ FOLLOW_SLACK_K x the cost) a walk may climb over a wiggle
const FOLLOW_SLACK_K: float = 0.15
const FOLLOW_JUMP: float = 4.0          # metres moved between two calls that mean a teleport (or a replay jump)
const FOLLOW_GAIN: float = 1.0
const FOLLOW_CATCH: float = 2.0
const FOLLOW_CREEP: float = 0.05
const FOLLOW_NEAR: float = 0.3          # + FOLLOW_NEAR_K x L
const FOLLOW_NEAR_K: float = 0.1
const FOLLOW_HEAD: float = 0.5          # x L, between FOLLOW_HEAD_MIN and FOLLOW_HEAD_MAX metres
const FOLLOW_HEAD_MIN: float = 0.5
const FOLLOW_HEAD_MAX: float = 2.0
const FOLLOW_DIR_MOVE: float = 0.05     # metres moved before the heading is taken

func _init() -> void:
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_line = MeshInstance3D.new()
	_line.name = "Line"
	_line.material_override = _material
	_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_line.extra_cull_margin = 4.0
	add_child(_line)


func clear() -> void:
	_line.mesh = null
	version += 1
	builds += 1
	loop_points = PackedVector3Array()
	loop_s = PackedFloat32Array()
	gate_s = PackedFloat32Array()
	node_s = PackedFloat32Array()
	lap_length = 0.0
	run_up_length = 0.0
	run_points = PackedVector3Array()
	warnings = []
	_fence_warned = false
	_blocked_warned = false
	curve_anchors = []
	_cp_info = []
	_cp_straight = []
	_shown = Vector2i(-9, -9)
	_shown_from = -1e9
	_follow_key = Vector2i(-9, -9)
	_follow_s = -1e9
	_follow_reset = false
	_follow_dir = Vector3.ZERO
	_refind_n = 0
	_refind_moved = 0.0


# The drone was teleported (main.gd: the player's "teleported" signal; laps.gd: G). The next set_progress looks for it
# afresh in its stretch, earliest pass first, so G inside an orbit lights the orbit from the gate again.
func reset_follow() -> void:
	_follow_reset = true


static func _hermite(p0: Vector3, t0: Vector3, p1: Vector3, t1: Vector3, u: float) -> Vector3:
	var u2: float = u * u
	var u3: float = u2 * u
	return p0 * (2.0 * u3 - 3.0 * u2 + 1.0) + t0 * (u3 - 2.0 * u2 + u) + p1 * (-2.0 * u3 + 3.0 * u2) + t1 * (u3 - u2)


# One leg from a to b, leaving along dir_a and arriving along dir_b. The handles grow with the distance and with
# how far the leg turns, and never get shorter than the drone's turn radius: a hairpin swings wide instead of
# kinking, and a short hop between two gates still bends the way a drone has to.
static func _leg(a: Vector3, dir_a: Vector3, b: Vector3, dir_b: Vector3, step: float, max_handle: float, min_handle: float = 0.0, split: bool = true) -> PackedVector3Array:
	var chord: Vector3 = b - a
	var dist: float = chord.length()
	var out: PackedVector3Array = PackedVector3Array()
	if dist < 0.001:
		out.append(a)
		return out
	# A reversal (the way out points back the way we came): one cubic folds it into a hairpin with no radius. A pilot
	# carries on a little, swings round on a real turn radius beyond the far end and comes back: two curves through
	# the apex of that turn, each turning about 90 degrees.
	if split and min_handle > 0.0 and dir_a.normalized().dot(dir_b.normalized()) < -0.3:
		var da: Vector3 = dir_a.normalized()
		var along: float = chord.dot(da)
		var lateral: Vector3 = chord - da * along
		lateral.y = 0.0
		var w: float = lateral.length()
		var side: Vector3 = lateral / w if w > 0.05 else Vector3.UP.cross(da).normalized()
		if side.length() < 0.5:
			side = Vector3.RIGHT
		var radius: float = maxf(w * 0.5, min_handle * 0.4)
		var apex: Vector3 = a + da * (maxf(along, 0.0) + radius) + side * (w * 0.5)
		apex.y = (a.y + b.y) * 0.5 + maxf(along, 0.0) * da.y
		out.append_array(_leg(a, dir_a, apex, side, step, max_handle, min_handle * 0.5, false))
		out.append_array(_leg(apex, side, b, dir_b, step, max_handle, min_handle * 0.5, false))
		return out
	var straight: Vector3 = chord / dist
	var turn: float = (1.0 - dir_a.dot(straight)) * 0.5 + (1.0 - dir_b.dot(straight)) * 0.5
	# A drone turns round on a radius of a few metres whatever the distance: the handle follows the distance on
	# straight-ish legs but never balloons a reversal into a loop wider than a tight turn needs.
	var lo: float = minf(min_handle * (0.5 + turn), max_handle)
	# A short straight-on leg (two waypoints close together, both heading along it): handles longer than half the way
	# would overshoot each end and fold the line back on itself.
	if turn < 0.3:
		lo = minf(lo, dist * 0.5)
	var handle: float = clampf(dist * (0.45 + 0.35 * turn), lo, minf(dist * 0.8 + min_handle, max_handle))
	var count: int = clampi(int(ceil((dist + handle * turn) * (1.0 + turn) / step)), 6, 600)
	for i: int in count:
		out.append(_hermite(a, dir_a * handle, b, dir_b * handle, float(i) / float(count)))
	return out


# Line QA round 1 (2026-12-21): a single cubic cannot turn round towards a point that lies behind or beside its start
# heading - it folds into a spike or curls into a little knot (Sprint Gates weaves, the hairpin shaping points of the
# JDL drawings). Every leg is checked: one that kinks (turns more than 40 degrees within a tenth of the drone's scale
# either side) or turns tighter than a fifth of the scale is laid again as the path a drone flies on a real turn
# radius - turn, straight, turn in the top view (Dubins), height eased along it - on the largest radius that does not
# need a longer way round. Legs that already bend smoothly are kept exactly as they were.
static func _folds(pts: PackedVector3Array, b: Vector3, hint: float) -> bool:
	var n: int = pts.size()
	if n < 3:
		return false
	var all: PackedVector3Array = pts.duplicate()
	all.append(b)
	var cum: PackedFloat32Array = PackedFloat32Array()
	cum.resize(all.size())
	cum[0] = 0.0
	for i: int in range(1, all.size()):
		cum[i] = cum[i - 1] + all[i].distance_to(all[i - 1])
	var total: float = cum[cum.size() - 1]
	if total < 1e-3:
		return false
	var w: float = maxf(hint * 0.1, 0.03)
	var w2: float = maxf(hint * 0.35, 0.1)
	var j0: int = 0
	var j1: int = 0
	var k0: int = 0
	var k1: int = 0
	for i: int in all.size():
		var s: float = cum[i]
		# Chord directions either side over w (kinks) and over w2 (turn radius).
		while j0 < i and cum[j0 + 1] <= s - w:
			j0 += 1
		while j1 < all.size() - 1 and cum[j1] < s + w:
			j1 += 1
		while k0 < i and cum[k0 + 1] <= s - w2:
			k0 += 1
		while k1 < all.size() - 1 and cum[k1] < s + w2:
			k1 += 1
		if s - cum[j0] >= w * 0.6 and cum[j1] - s >= w * 0.6:
			var u: Vector3 = all[i] - all[j0]
			var v: Vector3 = all[j1] - all[i]
			if u.length() > 1e-5 and v.length() > 1e-5 and rad_to_deg(u.angle_to(v)) > 40.0:
				return true
		if s - cum[k0] >= w2 * 0.8 and cum[k1] - s >= w2 * 0.8:
			var u2: Vector3 = all[i] - all[k0]
			var v2: Vector3 = all[k1] - all[i]
			var ang: float = u2.angle_to(v2)
			if ang > 1e-3 and w2 / ang < hint * 0.2:
				return true
	return false


static func _mod2pi(a: float) -> float:
	return fposmod(a, TAU)


# Shortest turn-straight-turn (or turn-turn-turn) path in the plane from (x0, y0) heading th0 to (x1, y1) heading th1
# on circles of radius rad: [kinds (3 chars of L/S/R), lengths of the three pieces in radians or radius units], [] if
# none. L turns towards growing heading angle.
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
	var best: Array = []
	var best_len: float = INF
	var cand: Array = []
	# LSL
	var p2: float = 2.0 + d * d - 2.0 * cab + 2.0 * d * (sa - sb)
	if p2 >= 0.0:
		var tmp: float = atan2(cb - ca, d + sa - sb)
		cand.append(["LSL", _mod2pi(-al + tmp), sqrt(p2), _mod2pi(be - tmp)])
	# RSR
	p2 = 2.0 + d * d - 2.0 * cab + 2.0 * d * (sb - sa)
	if p2 >= 0.0:
		var tmp2: float = atan2(ca - cb, d - sa + sb)
		cand.append(["RSR", _mod2pi(al - tmp2), sqrt(p2), _mod2pi(-be + tmp2)])
	# LSR
	p2 = -2.0 + d * d + 2.0 * cab + 2.0 * d * (sa + sb)
	if p2 >= 0.0:
		var p: float = sqrt(p2)
		var tmp3: float = atan2(-ca - cb, d + sa + sb) - atan2(-2.0, p)
		cand.append(["LSR", _mod2pi(-al + tmp3), p, _mod2pi(-be + tmp3)])
	# RSL
	p2 = -2.0 + d * d + 2.0 * cab - 2.0 * d * (sa + sb)
	if p2 >= 0.0:
		var p4: float = sqrt(p2)
		var tmp4: float = atan2(ca + cb, d - sa - sb) - atan2(2.0, p4)
		cand.append(["RSL", _mod2pi(al - tmp4), p4, _mod2pi(be - tmp4)])
	# RLR
	var t5: float = (6.0 - d * d + 2.0 * cab + 2.0 * d * (sa - sb)) / 8.0
	if absf(t5) <= 1.0:
		var p5: float = _mod2pi(TAU - acos(t5))
		var tt5: float = _mod2pi(al - atan2(ca - cb, d - sa + sb) + p5 * 0.5)
		cand.append(["RLR", tt5, p5, _mod2pi(al - be - tt5 + p5)])
	# LRL
	var t6: float = (6.0 - d * d + 2.0 * cab + 2.0 * d * (sb - sa)) / 8.0
	if absf(t6) <= 1.0:
		var p6: float = _mod2pi(TAU - acos(t6))
		var tt6: float = _mod2pi(-al - atan2(ca - cb, d + sa - sb) + p6 * 0.5)
		cand.append(["LRL", tt6, p6, _mod2pi(-al + be - tt6 + p6)])
	for c: Array in cand:
		var length: float = float(c[1]) + float(c[2]) + float(c[3])
		if length < best_len:
			best_len = length
			best = c
	return best


# Points along a Dubins path (start included, end not), every `step` metres.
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


# The leg from a to b as a drone flies it on a real turn radius (see _folds); empty when the directions are too steep
# for a flat turn (dives, launches: the cubic stays).
static func _dubins_leg(a: Vector3, dir_a: Vector3, b: Vector3, dir_b: Vector3, step: float, hint: float) -> PackedVector3Array:
	var fa: Vector2 = Vector2(dir_a.x, dir_a.z)
	var fb: Vector2 = Vector2(dir_b.x, dir_b.z)
	if fa.length() < 0.5 * dir_a.length() or fb.length() < 0.5 * dir_b.length() or fa.length() < 1e-4 or fb.length() < 1e-4:
		return PackedVector3Array()
	var th0: float = fa.angle()
	var th1: float = fb.angle()
	var base: float = hint * 0.6
	var tries: Array = _dubins_tries(a, th0, b, th1, base, [1.0, 0.8, 0.62, 0.48, 0.36])
	if tries.is_empty():
		return PackedVector3Array()
	var pick: Array = _dubins_pick(tries, hint)
	# Line QA r4 2026-12-21 (JDL Kitahama flag 2, Misato 2022 flag 21: a hairpin the track maker drew tighter than
	# these radii came out as a 360 curl - every radius here needed a full extra turn): where the pick turns 240
	# degrees or more beyond the change of heading, the largest tighter radius that does not is taken instead, so a
	# drawn hairpin stays a hairpin.
	var net: float = absf(wrapf(th1 - th0, -PI, PI))
	if float(pick[2]) - net >= deg_to_rad(240.0):
		for t4: Array in _dubins_tries(a, th0, b, th1, base, [0.26, 0.18, 0.12]):
			if float(t4[2]) - net < deg_to_rad(240.0):
				pick = t4
				break
	var flat: PackedVector2Array = _dubins_points(a.x, a.z, th0, pick[1], float(pick[0]), step)
	var out: PackedVector3Array = PackedVector3Array()
	var total: float = maxf(float(pick[3]), 1e-4)
	var cum: float = 0.0
	for i: int in flat.size():
		if i > 0:
			cum += flat[i].distance_to(flat[i - 1])
		var t3: float = clampf(cum / total, 0.0, 1.0)
		out.append(Vector3(flat[i].x, lerpf(a.y, b.y, t3 * t3 * (3.0 - 2.0 * t3)), flat[i].y))
	return out


# Dubins paths from (a, th0) to (b, th1) on base x each factor: [radius, path, total turn, length] (paths that
# exist only).
static func _dubins_tries(a: Vector3, th0: float, b: Vector3, th1: float, base: float, factors: Array) -> Array:
	var tries: Array = []
	for f: float in factors:
		var rad: float = base * f
		var path: Array = _dubins(a.x, a.z, th0, b.x, b.z, th1, rad)
		if path.is_empty():
			continue
		var turn: float = float(path[1]) + float(path[3]) + (float(path[2]) if (path[0] as String)[1] != "S" else 0.0)
		var length: float = (float(path[1]) + float(path[2]) + float(path[3])) * rad
		tries.append([rad, path, turn, length])
	return tries


# The widest radius that turns no more than 50 degrees beyond the least turning try and is not much longer.
static func _dubins_pick(tries: Array, hint: float) -> Array:
	var least_turn: float = INF
	var least_len: float = INF
	for t: Array in tries:
		least_turn = minf(least_turn, float(t[2]))
		least_len = minf(least_len, float(t[3]))
	var pick: Array = tries[tries.size() - 1]
	for t2: Array in tries:
		if float(t2[2]) <= least_turn + deg_to_rad(50.0) and float(t2[3]) <= least_len * 1.25 + hint * 0.2:
			pick = t2
			break
	return pick


# A leg (cubic) that is laid again on a real turn radius where the cubic folds.
static func _leg_safe(a: Vector3, dir_a: Vector3, b: Vector3, dir_b: Vector3, step: float, max_handle: float, min_handle: float, hint: float, via: bool = false, frames: Array = []) -> PackedVector3Array:
	var pts: PackedVector3Array = _via_leg(a, dir_a, b, dir_b, step) if via else _leg(a, dir_a, b, dir_b, step, max_handle, min_handle)
	if not _folds(pts, b, hint):
		# A long cubic that has to turn a long way swings wide (the handles follow the distance): out of a gate and
		# round towards a flag far behind it, it balloons metres out across the course and back over itself. Where
		# the turn-radius path is much shorter, that is the way a pilot goes.
		if via or pts.size() < 3:
			return pts
		# A reversal is split by _leg into two turns round a half circle as wide as the gap: right for gates side by
		# side, but with the target far off to the side and behind, the half circle is many metres across. Only a
		# much shorter way replaces it (small hairpins between close openings stay as they are).
		var reversal: bool = dir_a.normalized().dot(dir_b.normalized()) < -0.3
		var length: float = 0.0
		for i: int in range(1, pts.size()):
			length += pts[i].distance_to(pts[i - 1])
		length += pts[pts.size() - 1].distance_to(b)
		if length < a.distance_to(b) * 1.2:
			return pts
		var short: PackedVector3Array = _dubins_leg(a, dir_a, b, dir_b, minf(step, 0.08), hint)
		if short.size() < 2:
			return pts
		var short_len: float = 0.0
		for j: int in range(1, short.size()):
			short_len += short[j].distance_to(short[j - 1])
		short_len += short[short.size() - 1].distance_to(b)
		if length <= short_len * 1.2 + hint * 0.2 or (reversal and length <= short_len * 1.3 + hint):
			return pts
		# Not through a frame the wide swing went round (the bars of a whoop cube, a neighbouring gate).
		return pts if _hits_frame(short, frames) and not _hits_frame(pts, frames) else short
	var dub: PackedVector3Array = _dubins_leg(a, dir_a, b, dir_b, minf(step, 0.08), hint)
	return dub if dub.size() >= 2 else pts


# Half a vertical loop from p, leaving along dir and turning towards vert, back above or below p heading the other
# way (the samples from p up to just before the end). A little narrower than tall, the way a drone flies it.
static func _half_loop(p: Vector3, dir: Vector3, vert: Vector3, hr: float) -> PackedVector3Array:
	var pts: PackedVector3Array = PackedVector3Array()
	var count: int = maxi(int(ceil(PI * hr / 0.06)), 16)
	for i: int in count:
		var th: float = PI * float(i) / float(count)
		pts.append(p + dir * sin(th) * hr * 0.8 + vert * (1.0 - cos(th)) * hr)
	return pts


# A leg to or from a shaping point: a plain cubic with handles the length of the leg (a circle through evenly spaced
# points comes out round), no minimum turn radius and no hairpin split - the track maker's points set the shape.
static func _via_leg(a: Vector3, dir_a: Vector3, b: Vector3, dir_b: Vector3, step: float) -> PackedVector3Array:
	var dist: float = a.distance_to(b)
	var ta: Vector3 = dir_a.normalized() * dist
	var tb: Vector3 = dir_b.normalized() * dist
	var out: PackedVector3Array = PackedVector3Array()
	var count: int = clampi(int(ceil(dist * 1.6 / step)), 4, 600)
	for i: int in count:
		out.append(_hermite(a, ta, b, tb, float(i) / float(count)))
	return out


# Going round a flag or pole: an arc round its foot on the given side, entered and left along the tangents towards
# the previous and the next point. When the neighbouring gate stands within reach (the "gate, then round the flag"
# obstacle, or a flag right before a gate) the circle is laid through that gate's opening, tangent to the way the
# gate is flown, and round the flag with room to spare; a gate - flag - same gate sequence becomes the full 360 loop
# it is in reality. prev_dir / next_dir: the flight direction of the neighbouring gate (zero for a flag).
# Returns { "entry", "entry_dir", "exit", "exit_dir", "points" (entry .. just before exit), "through_prev",
# "through_next", "consistent" (false when the side turns against the gate next to the flag) }.
# Half the drone's size with its props (5-inch racer ~0.27 m across, 65 mm whoop ~0.1 m).
static func drone_radius(hint: float) -> float:
	return clampf(0.045 * hint, 0.045, 0.14)


# Air a pilot leaves between the drone and a pole or flag: more than a few centimetres, since a real line is flown
# with some error and the pilot's lookahead cuts the inside of a turn.
static func pole_air(hint: float) -> float:
	return 0.04 + 0.6 * drone_radius(hint)


# The least turn radius round a flag: from its pole to the far edge of its footprint (pole and cloth, the frames'
# centre + radius), plus the drone and a little air.
static func flag_room(pole: Vector3, frames: Array, hint: float) -> float:
	var reach: float = 0.0
	for f: Variant in frames:
		if not (f is Dictionary) or not (f as Dictionary).has("pole"):
			continue
		var fp: Vector3 = f["pole"]
		if Vector2(fp.x - pole.x, fp.z - pole.z).length() > 0.05:
			continue
		var c: Vector3 = f.get("centre", fp)
		reach = maxf(reach, Vector2(c.x - pole.x, c.z - pole.z).length() + float(f.get("radius", 0.0)))
	return reach + drone_radius(hint) + pole_air(hint) if reach > 0.0 else 0.0


static func _arc(centre: Vector3, side: String, prev_p: Vector3, next_p: Vector3, same_ends: bool, hint: float, step: float,
		prev_dir: Vector3 = Vector3.ZERO, next_dir: Vector3 = Vector3.ZERO, prev_flag: bool = false, next_flag: bool = false, orbit: int = 0, min_r: float = 0.0,
		prev_gate: Vector3 = Vector3.INF, next_gate: Vector3 = Vector3.INF, frames: Array = [], centre_off: Vector2 = Vector2.ZERO, r_mul: float = 1.0,
		free: bool = false, lift_y: float = 0.0) -> Dictionary:
	# Line QA r4 2026-12-22 (defect 3: IO 2025 Main Stage's 360 round flag 13 flew through gate 14's opening first and
	# the game counted the gate early; IO 2026's round flag 19 skimmed gate 17 at 0.125 m, under the drone's size): an
	# asked orbit is placed by search. The usual circle is laid first; where it comes nearer than the drone's size and a
	# margin to the opening or frame of any gate (the gate it is laid through, only at its own pass), circles with the
	# centre moved (the flag kept inside with its room) and wider are tried, joined to the gates the ordinary way, and
	# the one that keeps clearest (then moves least) is taken.
	if orbit > 0 and not frames.is_empty() and centre_off == Vector2.ZERO and r_mul == 1.0 and not free and lift_y == 0.0:
		var near_f: Array = _frames_near(centre, hint * 2.5 + 2.0, frames)
		var base: Dictionary = _arc(centre, side, prev_p, next_p, same_ends, hint, step, prev_dir, next_dir, prev_flag, next_flag, orbit, min_r,
				prev_gate, next_gate, [], Vector2.ZERO, 1.0, false)
		if near_f.is_empty():
			return base
		var skip_head: int = 0
		var skip_tail: int = 0
		var bn: int = (base["points"] as PackedVector3Array).size()
		if bool(base["through_prev"]):
			skip_head = maxi(int(ceil(maxf(hint * 0.15, 0.2) / maxf(step, 0.01))), 2)
		if bool(base["through_next"]):
			skip_tail = maxi(int(ceil(maxf(hint * 0.15, 0.2) / maxf(step, 0.01))), 2)
		var keep: float = maxf(0.3, 2.5 * drone_radius(hint))
		# Builder r5 2026-12-22 (line QA r5: GQ 2024 Spring flag 11 stands at gate 12's side post; the circle chosen
		# was clean, but the way in from gate 10 ran on straight through gate 12's opening to reach it, and the game
		# counted gate 12 early): the ways in and out are measured too (as straight runs to and from the circle).
		var joins: Array = [prev_p, next_p, next_gate, step, false, prev_gate]
		var best_c: float = _orbit_cost(base["points"], near_f, keep, skip_head, skip_tail) + _orbit_join_cost(base, joins, near_f, keep, hint)
		if best_c <= 0.0:
			return base
		var best: Dictionary = base
		var r0: float = float(base["r"])
		# Laid through a gate it must not fly through yet (the flag at that gate's corner: every flat circle round it
		# crosses the opening twice): the circle climbs over the gate's top bar on its first time round and comes down
		# into the gate (a turn of a gentle helix), or the other way round after it.
		if bool(base["through_prev"]) or bool(base["through_next"]):
			for lift_k: int in range(1, 13):
				var lift: float = 0.25 * float(lift_k)
				if lift > maxf(1.5 * hint, 1.0):
					break
				var hx: Dictionary = _arc(centre, side, prev_p, next_p, same_ends, hint, step, prev_dir, next_dir, prev_flag, next_flag, orbit, min_r,
						prev_gate, next_gate, [], Vector2.ZERO, 1.0, false, lift)
				var c_h: float = _orbit_cost(hx["points"], near_f, keep, skip_head, skip_tail) + _orbit_join_cost(hx, joins, near_f, keep, hint) + 0.01 * lift
				if c_h < best_c - 1e-4:
					best_c = c_h
					best = hx
				if c_h <= 0.01 * lift + 1e-6:
					break
		for rm: float in [1.0, 1.2, 1.45]:
			var room: float = r0 * rm - min_r
			for mag_f: float in [0.0, 0.3, 0.6, 0.9]:
				var mag: float = maxf(room, 0.0) * mag_f
				var dirs: int = 1 if mag_f == 0.0 else 12
				for k: int in dirs:
					var off: Vector2 = Vector2.from_angle(TAU * float(k) / float(dirs)) * mag
					var alt: Dictionary = _arc(centre, side, prev_p, next_p, same_ends, hint, step, prev_dir, next_dir, prev_flag, next_flag, orbit, min_r,
							prev_gate, next_gate, [], off if mag > 0.0 else Vector2(1e-6, 0.0), rm, true)
					var c: float = _orbit_cost(alt["points"], near_f, keep, 0, 0) + _orbit_join_cost(alt, joins, near_f, keep, hint) + 0.002 * mag + 0.002 * (rm - 1.0) * r0
					if c < best_c - 1e-4:
						best_c = c
						best = alt
		return best
	var s: float = 1.0 if side == "left" else -1.0
	# Plan view in (east, north) = (x, -z): counter-clockwise is a left turn.
	var c2: Vector2 = Vector2(centre.x, -centre.z) + centre_off
	var p2: Vector2 = Vector2(prev_p.x, -prev_p.z)
	var n2: Vector2 = Vector2(next_p.x, -next_p.z)
	var d_prev: float = c2.distance_to(p2)
	var d_next: float = c2.distance_to(n2)
	var clear: float = maxf(0.3, hint * 0.15)
	# Round the flag close, the way the lines drawn on the real tracks' references wrap their poles (owner 2026-12-17:
	# "the line just curves before the flag"): about a metre off the pole for a 5 inch quad.
	var r: float = maxf(hint * FLAG_R, FLAG_SPREAD * minf(d_prev, d_next))
	# ...but no wider than the room to a close pass either side allows (a wide turn ending right at the next gate
	# arrived at the wrong angle and looped).
	r = minf(r, maxf(hint * 0.35, 0.45 * minf(d_prev, d_next)))
	# A flag close to the next or previous flag (slalom): a smaller turn, so it stays clear of the other one.
	if prev_flag:
		r = minf(r, d_prev * 0.45)
	if next_flag:
		r = minf(r, d_next * 0.45)
	r = maxf(r, maxf(hint * 0.25, 0.12))
	# Never through the flag itself: round its pole and cloth with the drone's own size to spare (AI pilot audit
	# 2026-12-19: whoop-room flags hang their cloth 13 cm out, the old 12 cm turn flew through it).
	r = maxf(r, min_r) * r_mul
	var reach: float = hint * 1.3
	var pd2: Vector2 = Vector2(prev_dir.x, -prev_dir.z)
	var nd2: Vector2 = Vector2(next_dir.x, -next_dir.z)
	var anchor: int = 0
	if free:
		pass
	elif pd2.length() > 0.2 and d_prev <= reach:
		anchor = 1
	elif nd2.length() > 0.2 and d_next <= reach:
		anchor = 2
	var consistent: bool = true
	if anchor != 0:
		var g2: Vector2 = p2 if anchor == 1 else n2
		var gd: Vector2 = (pd2 if anchor == 1 else nd2).normalized()
		var lat: Vector2 = Vector2(-gd.y, gd.x) * s
		var f: Vector2 = c2 - g2
		var fl: float = f.dot(lat)
		var ff: float = f.dot(gd)
		# Line QA r2 2026-12-21 (IO 2026 Main Stage flag 19, IO 2025 Main Stage flag 13): a 360 round a flag that stands
		# clear in front of the gate (or behind the gate it leads into) was laid as a circle through that gate's
		# opening, so it came back across the gate's plane - through the gate beside it in a row of gates. A pilot
		# leaves the gate and circles the flag out in front of the row: where a circle of the flag's own radius can
		# keep the flag inside (with room) and still stay wholly in front of the gate's plane, that is the orbit, and
		# the gate is joined to it by the ordinary way in (or out).
		# (prev_p / next_p may sit a stub out of the gate: the plane is the gate's own.)
		var plane3: Vector3 = prev_gate if anchor == 1 else next_gate
		var plane2: Vector2 = g2 if not plane3.is_finite() else Vector2(plane3.x, -plane3.z)
		var front: float = (c2 - plane2).dot(gd) * (1.0 if anchor == 1 else -1.0)
		var keep_off: float = maxf(0.3, 2.5 * drone_radius(hint))
		var room_in: float = maxf(0.3, min_r * 0.5)
		# Line QA r4 2026-12-21 (IO 2026 Main Stage flag 19 stands 0.80 m past gate 18's plane; keeping both 0.34 m
		# off the plane and 0.50 m round the flag needs 0.84 m, so the orbit stayed a big circle through gates 17 and
		# 18): when the flag stands at least three quarters of that far out, both margins give way in proportion.
		if orbit > 0 and front > 0.0 and front < keep_off + room_in and front >= 0.75 * (keep_off + room_in):
			var k_fit: float = front / (keep_off + room_in)
			keep_off *= k_fit
			room_in *= k_fit
		var shift: float = maxf(0.0, r + keep_off - front)
		var shifted: bool = false
		if orbit > 0 and fl >= -0.1 * hint and front > 0.0 and shift <= r - room_in + 1e-4:
			c2 = c2 + gd * (shift if anchor == 1 else -shift)
			d_prev = c2.distance_to(p2)
			d_next = c2.distance_to(n2)
			anchor = 0
			shifted = true
		if shifted:
			pass
		elif fl < -0.1 * hint:
			consistent = false
			anchor = 0
		elif fl <= clear or (orbit > 0 and (ff * ff + fl * fl - clear * clear) / (2.0 * (fl - clear)) > reach * 1.5):
			anchor = 0                # the flag stands in line with the gate (or is circled far from it): round it the ordinary way
		else:
			# (A 360 round a flag right beside the gate - on its corner or at its upright - is this same circle through
			# the opening, gone all the way round: line QA 2026-12-21, Main Stage flag 13 left the circle past its gate
			# and looped up over it to come back.)
			# Smallest circle tangent to the gate's line of flight at the gate that keeps the flag `clear` inside it,
			# and never tighter than the flag's own distance to the side.
			var big: float = (ff * ff + fl * fl - clear * clear) / (2.0 * (fl - clear))
			if big > reach * 4.0 and orbit == 0:
				# The gate's line of flight already passes the flag on its side, clear of it: flown straight past (a
				# circle that big is a straight line, and its tangents came out beyond the gate - a fold).
				var q: Vector2 = g2 + gd * ff
				var q3: Vector3 = Vector3(q.x, prev_p.y if anchor == 1 else next_p.y, -q.y)
				var gd3: Vector3 = Vector3(gd.x, 0.0, -gd.y)
				return {"entry": q3, "entry_dir": gd3, "exit": q3, "exit_dir": gd3, "points": PackedVector3Array([q3, q3]),
						"through_prev": false, "through_next": false, "consistent": true}
			r = maxf(maxf(big, fl), maxf(hint * 0.3, 0.12))
			c2 = g2 + lat * r
			d_prev = c2.distance_to(p2)
			d_next = c2.distance_to(n2)
	# A flag kept on the side that turns against the gate just flown (on a gate's corner, or right beside it, the turn
	# going back past it): the pilot carries on out of the gate and turns round towards the flag's side of the gate's
	# line of flight, then joins the turn round the flag on a straight tangent to both turns (circle - straight -
	# circle). Turning the other way made the line cross itself (a loop); joining at a fixed point left a corner.
	# Without any of it the turn starts heading back at the gate (a cusp in the line).
	var turn_pts: Array = []
	var turned: bool = false
	var phi_e_set: float = NAN
	if anchor == 0 and pd2.length() > 0.2 and d_prev <= reach * 1.5 and not same_ends:
		var th0: float = (p2 - c2).angle()
		var ph0: float = th0 + s * acos(clampf(r / maxf(d_prev, 1e-4), -1.0, 1.0))
		var ed0: Vector2 = Vector2(-sin(ph0), cos(ph0)) * s
		var g: Vector2 = pd2.normalized()
		if ed0.dot(g) < -0.2:
			var sg: float = signf(Vector2(-g.y, g.x).dot(c2 - p2))
			var su: float = sg if sg != 0.0 else s
			var lat2: Vector2 = Vector2(-g.y, g.x) * su
			var best_u: Array = []
			var best_len: float = INF
			for run_u: float in [clampf(hint * 0.3, 0.15, 0.6), hint * 0.6, hint * 1.0]:
				for big_r: float in [maxf(r, hint * 0.6), maxf(r, hint * 0.45), maxf(r, hint * 0.3)]:
					var a0: Vector2 = p2 + g * run_u
					var cu: Vector2 = a0 + lat2 * big_r
					var tg: Array = _cc_tangent(cu, big_r, su, c2, r, s)
					if tg.is_empty():
						continue
					var ang0: float = (a0 - cu).angle()
					var sw_u: float = fposmod(su * (float(tg[0]) - ang0), TAU)
					var length: float = run_u + sw_u * big_r + float(tg[2])
					if length < best_len:
						best_len = length
						best_u = [run_u, big_r, a0, cu, ang0, sw_u, tg]
			if not best_u.is_empty():
				var run_b: float = best_u[0]
				var rad_b: float = best_u[1]
				var a0b: Vector2 = best_u[2]
				var cub: Vector2 = best_u[3]
				var n_run: int = maxi(int(ceil(run_b / step)), 1)
				for k: int in n_run:
					turn_pts.append(p2.lerp(a0b, float(k) / float(n_run)))
				var n_u: int = maxi(int(ceil(float(best_u[5]) * rad_b / step)), 4)
				for k2: int in n_u + 1:
					var ang: float = float(best_u[4]) + su * float(best_u[5]) * float(k2) / float(n_u)
					turn_pts.append(cub + Vector2(cos(ang), sin(ang)) * rad_b)
				p2 = turn_pts[turn_pts.size() - 1]
				d_prev = c2.distance_to(p2)
				phi_e_set = float((best_u[6] as Array)[1])
				turned = true
	# The same before the next gate: round the flag, then on a tangent into a turn that ends square in front of the
	# gate (the turn round reversed in time).
	var tail_pts: Array = []
	var turned_n: bool = false
	var n2_gate: Vector2 = n2
	var phi_x_set: float = NAN
	if anchor == 0 and nd2.length() > 0.2 and d_next <= reach * 1.5 and not same_ends:
		var thn0: float = (n2 - c2).angle()
		var phx0: float = thn0 - s * acos(clampf(r / maxf(d_next, 1e-4), -1.0, 1.0))
		var xd0: Vector2 = Vector2(-sin(phx0), cos(phx0)) * s
		var gn: Vector2 = nd2.normalized()
		if xd0.dot(gn) < -0.2:
			var sgn: float = signf(Vector2(-gn.y, gn.x).dot(c2 - n2))
			var sv: float = sgn if sgn != 0.0 else s
			var latn: Vector2 = Vector2(-gn.y, gn.x) * sv
			var best_n: Array = []
			var best_len_n: float = INF
			for run_n: float in [clampf(hint * 0.3, 0.15, 0.6), hint * 0.6, hint * 1.0]:
				for big_rn: float in [maxf(r, hint * 0.6), maxf(r, hint * 0.45), maxf(r, hint * 0.3)]:
					var b0: Vector2 = n2 - gn * run_n
					var cn: Vector2 = b0 + latn * big_rn
					var tgn: Array = _cc_tangent(c2, r, s, cn, big_rn, sv)
					if tgn.is_empty():
						continue
					var ang_b: float = (b0 - cn).angle()
					var sw_n: float = fposmod(sv * (ang_b - float(tgn[1])), TAU)
					var length_n: float = run_n + sw_n * big_rn + float(tgn[2])
					if length_n < best_len_n:
						best_len_n = length_n
						best_n = [run_n, big_rn, b0, cn, float(tgn[1]), sw_n, tgn]
			if not best_n.is_empty():
				var rad_n: float = best_n[1]
				var b0b: Vector2 = best_n[2]
				var cnb: Vector2 = best_n[3]
				var n_un: int = maxi(int(ceil(float(best_n[5]) * rad_n / step)), 4)
				for k3: int in n_un:
					var ang3: float = float(best_n[4]) + sv * float(best_n[5]) * float(k3) / float(n_un)
					tail_pts.append(cnb + Vector2(cos(ang3), sin(ang3)) * rad_n)
				# Ends on the straight just before the gate (the way into the gate is laid from there): ending in the
				# gate itself left nothing to lead in with and the line looped round to come at it again.
				tail_pts.append(b0b)
				n2_gate = b0b
				n2 = tail_pts[0]
				d_next = c2.distance_to(n2)
				phi_x_set = float((best_n[6] as Array)[0])
				turned_n = true
	var th_p: float = (p2 - c2).angle()
	var th_n: float = (n2 - c2).angle()
	var phi_e: float = th_p if anchor == 1 else th_p + s * acos(clampf(r / maxf(d_prev, 1e-4), -1.0, 1.0))
	var phi_x: float = th_n if anchor == 2 else th_n - s * acos(clampf(r / maxf(d_next, 1e-4), -1.0, 1.0))
	if turned:
		phi_e = phi_e_set
	if turned_n:
		phi_x = phi_x_set
	# A full turn round the flag (owner 2026-12-17: "it should do a 360 around the flag"): the gate-and-flag obstacle.
	# Next to a gate the circle is left (or joined) heading the way that gate is flown, so the line goes round the flag
	# and straight on into the gate - also where the flag's side turns against the gate.
	# orbit 1: the circle is left along the tangent to a point just before the gate, so the line meets the gate
	# square on. orbit 2 (a full circle drawn on the reference): at least three quarters round, leaving or joining
	# the circle heading the way the gate is flown when the tangents give less.
	if orbit > 0:
		if anchor != 2 and not turned_n and nd2.length() > 0.2 and d_next <= reach * 1.5:
			var a2: Vector2 = n2 - nd2.normalized() * minf(hint * 0.5, d_next * 0.4)
			var da: float = c2.distance_to(a2)
			phi_x = (a2 - c2).angle() - s * acos(clampf(r / da, -1.0, 1.0)) if da > r * 1.05 else nd2.angle() - s * PI * 0.5
		if anchor != 1 and not turned and pd2.length() > 0.2 and d_prev <= reach * 1.5:
			var b2: Vector2 = p2 + pd2.normalized() * minf(hint * 0.5, d_prev * 0.4)
			var db: float = c2.distance_to(b2)
			phi_e = (b2 - c2).angle() + s * acos(clampf(r / db, -1.0, 1.0)) if db > r * 1.05 else pd2.angle() - s * PI * 0.5
	var sweep: float = fposmod(s * (phi_x - phi_e), TAU)
	if orbit == 2 and not same_ends and sweep < PI * 1.5:
		if anchor != 2 and not turned_n and nd2.length() > 0.2 and d_next <= reach * 1.5:
			phi_x = nd2.angle() - s * PI * 0.5
		if anchor != 1 and not turned and pd2.length() > 0.2 and d_prev <= reach * 1.5:
			phi_e = pd2.angle() - s * PI * 0.5
		sweep = fposmod(s * (phi_x - phi_e), TAU)
	if orbit > 0 and not same_ends:
		if sweep < (PI * 1.5 if orbit == 2 else PI * 0.5):
			sweep += TAU
	elif same_ends:
		if sweep < 0.35:
			sweep += TAU
	elif sweep > TAU - 2.0:
		sweep = 0.0                   # the line passes the flag on its side bending slightly the other way (slalom): no orbit
	var count: int = maxi(int(ceil(sweep * r / step)), 2)
	# The climb or drop between the neighbours is shared out by length over the way in, the turn and the way out (a
	# fixed 0.2 / 0.8 made a slalom flag passed almost straight - a turn of a few centimetres - a step in height).
	var c_in: Vector2 = c2 + Vector2(cos(phi_e), sin(phi_e)) * r
	var c_out: Vector2 = c2 + Vector2(cos(phi_e + s * sweep), sin(phi_e + s * sweep)) * r
	var len_in: float = p2.distance_to(c_in)
	var len_out: float = c_out.distance_to(n2)
	var len_all: float = maxf(len_in + sweep * r + len_out, 1e-4)
	var t0: float = 0.0 if anchor == 1 or turned else clampf(len_in / len_all, 0.0, 1.0)
	var t1: float = 1.0 if anchor == 2 or turned_n else clampf((len_in + sweep * r) / len_all, t0, 1.0)
	# A short turn laid through a gate keeps that gate's height: the climb or drop happens on the longer way to
	# or from the other neighbour, not as a step inside the turn.
	if anchor != 0 and sweep * r < 2.5 * absf(next_p.y - prev_p.y):
		t0 = 1.0 if anchor == 2 else 0.0
		t1 = t0
	var points: PackedVector3Array = PackedVector3Array()
	for q0: Variant in turn_pts:
		points.append(Vector3((q0 as Vector2).x, prev_p.y, -(q0 as Vector2).y))
	var phi_0: float = phi_e
	var lift_end: bool = anchor == 1
	var to3: Callable = func(phi: float, t: float) -> Vector3:
		var q: Vector2 = c2 + Vector2(cos(phi), sin(phi)) * r
		var y: float = lerpf(prev_p.y, next_p.y, t)
		if lift_y != 0.0 and sweep > 1e-4:
			var u: float = clampf(absf(phi - phi_0) / sweep, 0.0, 1.0)
			var e: float = u * u * (3.0 - 2.0 * u)
			y += lift_y * (e if lift_end else 1.0 - e)
		return Vector3(q.x, y, -q.y)
	var dir3: Callable = func(phi: float) -> Vector3:
		var v: Vector2 = Vector2(-sin(phi), cos(phi)) * s
		return Vector3(v.x, 0.0, -v.y)
	var circle: PackedVector3Array = PackedVector3Array()
	for i: int in count:
		var t: float = float(i) / float(count)
		circle.append(to3.call(phi_e + s * sweep * t, lerpf(t0, t1, t)))
	# The straight from the turn round onto the circle (no gap in the line).
	if turned and points.size() > 0 and circle.size() > 0:
		_fill(points, points[points.size() - 1], circle[0], step)
	points.append_array(circle)
	var phi_end: float = phi_e + s * sweep
	var exit_p: Vector3 = to3.call(phi_end, t1)
	var exit_d: Vector3 = dir3.call(phi_end)
	if turned_n:
		var e3: Vector3 = Vector3(n2.x, next_p.y, -n2.y)
		points.append(exit_p)
		_fill(points, exit_p, e3, step)
		for q1: Variant in tail_pts:
			points.append(Vector3((q1 as Vector2).x, next_p.y, -(q1 as Vector2).y))
		exit_p = Vector3(n2_gate.x, next_p.y, -n2_gate.y)
		exit_d = Vector3(nd2.x, 0.0, -nd2.y).normalized()
	return {"entry": points[0], "entry_dir": Vector3(pd2.x, 0.0, -pd2.y).normalized() if turned else dir3.call(phi_e), "exit": exit_p, "exit_dir": exit_d, "points": points,
			"through_prev": anchor == 1, "through_next": anchor == 2, "consistent": consistent, "r": r}


# What the straight run into an orbit (from prev_p) adds to its _orbit_cost where it crosses or skims the opening of the
# gate the orbit leads into (next_gate) - that gate counted before the orbit is flown. (Only that gate: the runs are
# straight stand-ins for the legs, and any other frame they meet the legs and the smoothing handle as before.)
# joins = [prev_p, next_p, next_gate, step, also the run out of the orbit against prev_gate, prev_gate].
static func _orbit_join_cost(arc: Dictionary, joins: Array, frames: Array, keep: float, hint: float) -> float:
	var step: float = maxf(float(joins[3]), 0.05)
	var cost: float = 0.0
	for k: int in 2:
		if k == 1 and not bool(joins[4]):
			break
		var gate: Vector3 = joins[2] if k == 0 else joins[5]
		if not gate.is_finite() or bool(arc["through_next"] if k == 0 else arc["through_prev"]):
			continue
		var own: Array = []
		for f: Variant in frames:
			var q: Vector3 = ((f as Dictionary)["xf"] as Transform3D).affine_inverse() * gate
			var box: AABB = (f as Dictionary)["box"]
			if absf(q.z) < 0.25 and q.x >= box.position.x and q.x <= box.end.x and q.y >= box.position.y and q.y <= box.end.y:
				own.append(f)
		if own.is_empty():
			continue
		var a: Vector3 = joins[0] if k == 0 else arc["exit"]
		var b: Vector3 = arc["entry"] if k == 0 else joins[1]
		var length: float = a.distance_to(b)
		if length < step:
			continue
		var count: int = int(ceil(length / step))
		var run: PackedVector3Array = PackedVector3Array()
		for i: int in count + 1:
			run.append(a.lerp(b, float(i) / float(count)))
		cost += _orbit_cost(run, own, keep, 0, 0)
	return cost


# Gate frames (not flags) whose middle lies within `reach` (plus their own size) of p in the top view.
static func _frames_near(p: Vector3, reach: float, frames: Array) -> Array:
	var out: Array = []
	for f: Variant in frames:
		if not (f is Dictionary) or (f as Dictionary).has("pole") or not (f as Dictionary).has("xf"):
			continue
		var xf: Transform3D = f["xf"]
		var box: AABB = f["box"]
		var o: Vector3 = xf * box.get_center()
		if Vector2(o.x - p.x, o.z - p.z).length() <= reach + box.size.length() * 0.5:
			out.append(f)
	return out


# How far a stretch of line intrudes on gate frames (defect 3): for every frame, the most by which a point comes nearer
# than `keep` to the frame's plane within its outline (+ keep), and a crossing of that plane within the outline costs
# keep and more. Points skip_head from the start and skip_tail from the end are not counted (the gate it is laid
# through). 0 = clear.
static func _orbit_cost(pts: PackedVector3Array, frames: Array, keep: float, skip_head: int, skip_tail: int) -> float:
	var n: int = pts.size()
	var cost: float = 0.0
	for f: Variant in frames:
		var fd: Dictionary = f
		var inv: Transform3D = (fd["xf"] as Transform3D).affine_inverse()
		var box: AABB = fd["box"]
		var worst: float = 0.0
		var prev_q: Vector3 = Vector3.INF
		for i: int in range(skip_head, n - skip_tail):
			var q: Vector3 = inv * pts[i]
			var inside: bool = q.x >= box.position.x - keep and q.x <= box.end.x + keep and q.y >= box.position.y - keep and q.y <= box.end.y + keep
			if inside:
				if absf(q.z) < keep:
					worst = maxf(worst, keep - absf(q.z))
				if prev_q.is_finite() and (prev_q.z > 0.0) != (q.z > 0.0):
					worst = maxf(worst, keep * 2.0)
			prev_q = q
		cost += worst
	return cost


# The straight leaving circle 1 (centre c1, radius r1, gone round in direction d1: +1 = angle growing) and joining
# circle 2 tangent to both, the way each is gone round: [angle left at on circle 1, angle joined at on circle 2,
# length of the straight]; [] when there is none (the circles overlap for an S bend).
static func _cc_tangent(c1: Vector2, r1: float, d1: float, c2: Vector2, r2: float, d2: float) -> Array:
	var dv: Vector2 = c2 - c1
	var dl: float = dv.length()
	var k: float = r2 * d2 - r1 * d1
	if dl < 1e-5 or absf(k) > dl - 1e-4:
		return []
	var al: float = dv.angle()
	var de: float = acos(clampf(k / dl, -1.0, 1.0))
	for be: float in [al + de, al - de]:
		var m: Vector2 = Vector2(cos(be), sin(be))
		var u: Vector2 = Vector2(m.y, -m.x)
		var q1: Vector2 = c1 - m * (r1 * d1)
		var q2: Vector2 = c2 - m * (r2 * d2)
		var ln: float = (q2 - q1).dot(u)
		if ln > 1e-4:
			return [(q1 - c1).angle(), (q2 - c2).angle(), ln]
	return []


# Straight points from a (already in `out`) towards b (not added), about `step` apart.
static func _fill(out: PackedVector3Array, a: Vector3, b: Vector3, step: float) -> void:
	var n: int = int(floor(a.distance_to(b) / maxf(step, 0.01)))
	for k: int in range(1, n):
		out.append(a.lerp(b, float(k) / float(n)))


# Owner 2026-12-18: "the player should always go into the turn from the entry side. the turn could be minimal 20-30
# degrees into a slalom or anything from a 90 to a 180 for turns and going around" - "and it should always lead into
# the next flag or gate"; a flag the line passes without turning round it is one a player can cut ("if the player can
# cheat the line its not placed correctly"). Degrees the built line turns towards each flag between the passes
# before and after it (negative: away from it): node index -> degrees. Flags gone round ("mark" nodes) count on their
# side; flags passed like a gate on the side their pole stands off the line (poles: node index -> pole position).
const FLAG_TURN_MIN: float = 20.0


func flag_turns(nodes: Array, poles: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {}
	var np: int = loop_points.size()
	if np < 10 or loop_s.size() != np or node_s.size() != nodes.size() or lap_length <= 0.0:
		return out
	var keyed: Array = []
	for ni: int in nodes.size():
		var kind: String = str((nodes[ni] as Dictionary).get("type", "cp"))
		if (kind == "cp" or kind == "mark") and node_s[ni] >= 0.0:
			keyed.append(ni)
	if keyed.size() < 2:
		return out
	for k: int in keyed.size():
		var ni2: int = keyed[k]
		var nd: Dictionary = nodes[ni2]
		var is_mark: bool = str(nd.get("type", "cp")) == "mark"
		if not is_mark and not poles.has(ni2):
			continue
		var pole: Vector3 = nd["pos"] if is_mark else poles[ni2]
		var s0: float = node_s[keyed[(k - 1 + keyed.size()) % keyed.size()]]
		var s1: float = node_s[keyed[(k + 1) % keyed.size()]]
		var s_at: float = node_s[ni2]
		if s1 <= s0:
			s1 += lap_length
		if s_at < s0:
			s_at += lap_length
		var i0: int = loop_s.bsearch(s0)
		var turn: float = 0.0
		var prev_h: Vector2 = Vector2.ZERO
		var right_side: int = 0
		var stride: int = maxi(1, int(np / 400))
		var i: int = i0
		var walked: int = 0
		while walked < np:
			var ia: int = i % np
			var ib: int = (i + stride) % np
			var sa: float = loop_s[ia] + (lap_length if i >= np else 0.0)
			if sa > s1:
				break
			var t: Vector3 = loop_points[ib] - loop_points[ia]
			var l: float = t.length()
			var h: Vector2 = Vector2(t.x, t.z)
			if l > 1e-5 and h.length() / l >= 0.5:
				if prev_h != Vector2.ZERO:
					turn += prev_h.angle_to(h)
				prev_h = h
				if right_side == 0 and sa >= s_at:
					var off: Vector3 = pole - loop_points[ia]
					right_side = 1 if Vector2(-h.y, h.x).dot(Vector2(off.x, off.z)) > 0.0 else -1
			else:
				prev_h = Vector2.ZERO
			i += stride
			walked += stride
		var want_right: bool = str(nd.get("side", "left")) == "right" if is_mark else right_side >= 0
		out[ni2] = rad_to_deg(turn) * (1.0 if want_right else -1.0)
	return out


# A split-S turns round over a gate for a pilot coming at it from beyond (its exit side); a power loop out turns
# round for the next pass behind it. Where the way in (or out) already lies on the right side - a gate flipped after
# the move was set - the move would only add a turn round before (after) it: flown flat, with a warning.
func _sensible_moves(nodes: Array) -> Array:
	var n: int = nodes.size()
	var out: Array = nodes
	for i: int in n:
		var nd: Dictionary = nodes[i]
		if str(nd.get("type", "cp")) != "cp" or not (nd.has("dir")) or not (bool(nd.get("split_s", false)) or bool(nd.get("loop_over", false))):
			continue
		var flat: Vector3 = Vector3((nd["dir"] as Vector3).x, 0.0, (nd["dir"] as Vector3).z)
		if flat.length() < 0.7:
			continue
		var at: Vector3 = nd["pos"]
		var prev: Vector3 = (nodes[(i - 1 + n) % n] as Dictionary)["pos"]
		var next: Vector3 = (nodes[(i + 1) % n] as Dictionary)["pos"]
		var reach: float = 1.0
		var drop: Array = []
		if bool(nd.get("split_s", false)) and (prev - at).dot(flat.normalized()) < -reach:
			drop.append("split_s")
		if bool(nd.get("loop_over", false)) and (next - at).dot(flat.normalized()) > reach:
			drop.append("loop_over")
		if drop.is_empty():
			continue
		if out == nodes:
			out = nodes.duplicate()
		var copy: Dictionary = nd.duplicate()
		for k: String in drop:
			copy[k] = false
		out[i] = copy
		warnings.append("pass %d: %s flown flat - the line already comes at it the way it is flown" % [i, " and ".join(drop.map(func(x: String) -> String: return "split-S in" if x == "split_s" else "power loop out"))])
	return out


# nodes: the race order from course.path_nodes(): { "type": "cp", "pos", "dir", "size" } for the openings to fly
# through and { "type": "mark", "pos", "side" } for flags and poles to go round.
# floor_y / ceiling_y: the ground and the roof (INF outdoors) the loops must stay between. tops: Vector3 per
# structure in the track (x, top of the structure, z), so a loop over a gate clears its top bar.
func build(spawn: Vector3, spawn_dir: Vector3, nodes: Array, scale_hint: float, floor_y: float = -INF, ceiling_y: float = INF, tops: Array = [], frames: Array = [], run_up_marks: Array = []) -> void:
	clear()
	_ceiling = ceiling_y
	_frames_now = frames
	nodes = _sensible_moves(nodes)
	if not nodes.is_empty() and bool((nodes[0] as Dictionary).get("curve", false)):
		_build_curve(spawn, spawn_dir, nodes, scale_hint, floor_y, frames, run_up_marks)
		return
	# A flag whose turn the track's own shaping points draw (followed from the reference's drawn line, "arc": false)
	# adds no turn of its own: the points around it are the turn.
	var all_n: int = nodes.size()
	var kept_of: PackedInt32Array = PackedInt32Array()
	var kept: Array = []
	for i: int in all_n:
		var nd: Dictionary = nodes[i]
		if str(nd.get("type", "cp")) == "mark" and not bool(nd.get("arc", true)):
			continue
		kept_of.append(i)
		kept.append(nd)
	if kept.size() != all_n:
		nodes = kept
	var n: int = nodes.size()
	var cp_count: int = 0
	for node: Dictionary in nodes:
		if str(node.get("type", "cp")) == "cp":
			cp_count += 1
	if cp_count < 1 or n < 2:
		return
	var step: float = clampf(scale_hint * 0.08, 0.03, 0.3)
	var max_handle: float = scale_hint * 12.0
	var min_handle: float = scale_hint * 1.1
	if is_inf(floor_y):
		floor_y = spawn.y - 0.3
	nodes = _human_line(nodes, min_handle, floor_y, ceiling_y, tops)
	nodes = _flag_heights(nodes, floor_y, scale_hint)

	# Waypoints the path goes through in order, each with its direction; an arc carries its own points.
	var ways: Array = []
	for i: int in n:
		var node: Dictionary = nodes[i]
		if str(node.get("type", "cp")) == "cp":
			var cp_way: Dictionary = {"pos": node["pos"], "dir": node["dir"], "cp": true, "half": (node.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5, "node": i,
					"normal": node.get("normal", node["dir"]), "xf": node.get("xf")}
			# Vertical moves the track maker set on this pass (owner 2026-12-17: "a split s curve so the line goes from
			# above and then under the gate"): split-S = over the top of the gate the other way, then a half loop
			# down behind it and through it; power loop = through it, then a half loop up and back over the top.
			var split_s: bool = bool(node.get("split_s", false))
			var loop_over: bool = bool(node.get("loop_over", false))
			var flat: Vector3 = Vector3((node["dir"] as Vector3).x, 0.0, (node["dir"] as Vector3).z)
			if (split_s or loop_over) and flat.length() > 0.7:
				flat = flat.normalized()
				var at: Vector3 = node["pos"]
				var half_x: float = (cp_way["half"] as Vector2).x
				var loop_r: float = min_handle * 0.55
				var top_at: float = maxf(_top_near(at, half_x + 0.3, tops), at.y + (cp_way["half"] as Vector2).y)
				var over_y: float = minf(maxf(top_at + 0.4, at.y + 2.0 * loop_r), ceiling_y - maxf(min_handle * 0.3, 0.25))
				var hr: float = (over_y - at.y) * 0.5
				if hr > 0.1:
					# Straight through the opening for a short way either side: the loop turns clear of the gate.
					var run: float = clampf(min_handle * 0.25, 0.2, 1.2)
					if split_s:
						# Over the top heading back, the half loop down beyond the gate, then straight into it.
						var s_top: Vector3 = Vector3(at.x, over_y, at.z) - flat * run
						var down: PackedVector3Array = _half_loop(s_top, -flat, Vector3.DOWN, hr)
						var low: Vector3 = s_top + Vector3.DOWN * 2.0 * hr
						for k: int in int(ceil(run / step)):
							down.append(low.lerp(at, float(k) / ceil(run / step)))
						ways.append({"pos": s_top, "dir": -flat, "arc": down})
					if loop_over:
						# Straight out of the gate, then the half loop up and back over it.
						var l_start: Vector3 = at + flat * run
						var up: PackedVector3Array = PackedVector3Array()
						for k: int in int(ceil(run / step)):
							up.append(at.lerp(l_start, float(k) / ceil(run / step)))
						up.append_array(_half_loop(l_start, flat, Vector3.UP, hr))
						cp_way["arc"] = up
						ways.append(cp_way)
						ways.append({"pos": l_start + Vector3.UP * 2.0 * hr, "dir": -flat})
						continue
			ways.append(cp_way)
			continue
		if str(node.get("type", "cp")) == "via":
			# A shaping point the track maker set in the editor: the line passes through it, heading from the element
			# before it towards the one after it.
			var vd: Vector3 = _anchor(nodes, (i + 1) % n) - _anchor(nodes, (i - 1 + n) % n)
			ways.append({"pos": node["pos"], "dir": vd.normalized() if vd.length() > 1e-3 else Vector3.FORWARD, "via": true, "node": i})
			continue
		# Height of the turn: between its neighbours' heights.
		var prev_node: Dictionary = nodes[(i - 1 + n) % n]
		var next_node: Dictionary = nodes[(i + 1) % n]
		var same: bool = prev_node.get("type") == "cp" and next_node.get("type") == "cp" \
				and (prev_node["pos"] as Vector3).distance_to(next_node["pos"]) < 0.05
		var stub: float = clampf(min_handle * 0.65, 0.2, 2.2)
		var prev_at: Vector3 = prev_node["pos"]
		var next_at: Vector3 = next_node["pos"]
		if not same and prev_node.get("type") == "cp" and prev_at.distance_to(node["pos"]) > stub * 2.5:
			prev_at += (prev_node["dir"] as Vector3) * stub
		if not same and next_node.get("type") == "cp" and next_at.distance_to(node["pos"]) > stub * 2.5:
			next_at -= (next_node["dir"] as Vector3) * stub
		var prev_cp: bool = prev_node.get("type") == "cp"
		var next_cp: bool = next_node.get("type") == "cp"
		var orbit: int = 2 if bool(node.get("orbit", false)) else 0
		var arc: Dictionary = _arc(node["pos"], str(node.get("side", "left")), prev_at, next_at, same, scale_hint, minf(step, 0.08),
				prev_node["dir"] if prev_cp else Vector3.ZERO, next_node["dir"] if next_cp else Vector3.ZERO, not prev_cp, not next_cp, orbit,
				flag_room(node["pos"], frames, scale_hint), prev_node["pos"] if prev_cp else Vector3.INF, next_node["pos"] if next_cp else Vector3.INF, frames)
		# Round the flag on its side must carry on the way the neighbouring gate is flown. Where the layout's side turns
		# against the gate, _arc lays the pilot's turn round (out of the gate, a U-turn towards the kept side, round
		# the flag; or round the flag, a U-turn back into the gate) - no full circle round the flag (owner 2026-12-18:
		# "why does it keep doing loops after passing a flag and going into the next"). A 360 only where the track
		# maker chose one (Move: 360).
		if not bool(arc["consistent"]) and orbit == 0:
			warnings.append("flag %d: pass side %s turns against the gate next to it: turned round on the way" % [i, str(node.get("side", "left"))])
		ways.append({"pos": arc["entry"], "dir": arc["entry_dir"], "arc": arc["points"], "node": i, "orbit": orbit > 0})
		ways.append({"pos": arc["exit"], "dir": arc["exit_dir"], "into_next": bool(arc.get("through_next", false)) and next_cp})

	ways = _with_loops(ways, min_handle, floor_y, ceiling_y, tops)
	# Shaping points (owner 2026-12-17: "the curve is fighting the points", "the curve wants to stay how it was"):
	# the line runs through each one heading the way its neighbouring points lie (a Catmull-Rom spline through them),
	# not towards the gates or flag poles further on, so a few points round a circle draw that circle.
	# A point where the line doubles back (a hairpin drawn with one point) and the points next to it keep the old
	# way: the drone's turn radius rounds it and the points are held loosely, else the line folds into a spike there.
	var wn: int = ways.size()
	var bends: Array = []
	bends.resize(wn)
	bends.fill(false)
	for i: int in wn:
		if bool(ways[i].get("via", false)):
			var into_i: Vector3 = (ways[i]["pos"] as Vector3) - (ways[(i - 1 + wn) % wn]["pos"] as Vector3)
			var out_i: Vector3 = (ways[(i + 1) % wn]["pos"] as Vector3) - (ways[i]["pos"] as Vector3)
			bends[i] = into_i.length() < 1e-3 or out_i.length() < 1e-3 or into_i.angle_to(out_i) > deg_to_rad(100.0)
	for i: int in wn:
		if not bool(ways[i].get("via", false)):
			continue
		if bends[i] or (bends[(i - 1 + wn) % wn] and bool(ways[(i - 1 + wn) % wn].get("via", false))) \
				or (bends[(i + 1) % wn] and bool(ways[(i + 1) % wn].get("via", false))):
			ways[i]["sharp"] = true
			continue
		var here: Vector3 = ways[i]["pos"]
		var into: Vector3 = here - (ways[(i - 1 + wn) % wn]["pos"] as Vector3)
		var out_of: Vector3 = (ways[(i + 1) % wn]["pos"] as Vector3) - here
		ways[i]["dir"] = (into.normalized() + out_of.normalized()).normalized()
	debug_ways = ways

	var w: int = ways.size()
	var first_cp: int = -1
	for i: int in w:
		if bool(ways[i].get("cp", false)):
			if first_cp < 0:
				first_cp = i
	# Start the lap at the first opening.
	var ordered: Array = ways.slice(first_cp) + ways.slice(0, first_cp)
	var cp_index: Array = []
	var cp_info: Array = []
	var node_raw: Dictionary = {}
	var vias: Array = []
	var holds: Array = []
	for i: int in w:
		var a: Dictionary = ordered[i]
		var b: Dictionary = ordered[(i + 1) % w]
		if a.has("node") and not node_raw.has(int(a["node"])):
			node_raw[int(a["node"])] = loop_points.size()
		if bool(a.get("via", false)):
			vias.append([loop_points.size(), a["pos"], bool(a.get("sharp", false))])
		if bool(a.get("cp", false)):
			cp_index.append(loop_points.size())
			cp_info.append([a["dir"], a.get("half", Vector2(0.75, 0.75)), a.get("normal", a["dir"]), a["pos"], a.get("xf")])
		if a.has("arc"):
			if bool(a.get("orbit", false)):
				holds.append([loop_points.size(), loop_points.size() + (a["arc"] as PackedVector3Array).size() - 1])
			loop_points.append_array(a["arc"])
		elif (bool(a.get("via", false)) or bool(b.get("via", false))) and not bool(a.get("sharp", false)) and not bool(b.get("sharp", false)) \
				and (a["pos"] as Vector3).distance_to(b["pos"]) > 0.01:
			loop_points.append_array(_leg_safe(a["pos"], a["dir"], b["pos"], b["dir"], step, max_handle, min_handle, scale_hint, true))
		elif (a["pos"] as Vector3).distance_to(b["pos"]) > 0.01:
			loop_points.append_array(_leg_safe(a["pos"], a["dir"], b["pos"], b["dir"], step, max_handle, min_handle, scale_hint, false, frames))
	loop_points.append(ordered[0]["pos"])
	raw_points = loop_points.duplicate()
	var raw_acc: PackedFloat32Array = PackedFloat32Array()
	raw_acc.resize(raw_points.size())
	for i: int in raw_points.size():
		raw_acc[i] = 0.0 if i == 0 else raw_acc[i - 1] + raw_points[i].distance_to(raw_points[i - 1])
	_smooth_lap(cp_index, cp_info, scale_hint, floor_y, frames, vias, holds)
	guarded = {}
	guard_log = []
	if flag_guard:
		# The automatic line's turns round flags are laid on their side, but the smoothing after can still carry a
		# tight one across: the same guard as for a drawn line.
		# (Anchors by distance along the lap: the smoothed line need not have as many points as the raw one.)
		var sm_acc: PackedFloat32Array = PackedFloat32Array()
		sm_acc.resize(loop_points.size())
		for i2: int in loop_points.size():
			sm_acc[i2] = 0.0 if i2 == 0 else sm_acc[i2 - 1] + loop_points[i2].distance_to(loop_points[i2 - 1])
		var raw_len: float = raw_acc[raw_acc.size() - 1] if raw_acc.size() > 0 else 0.0
		var sm_len: float = sm_acc[sm_acc.size() - 1] if sm_acc.size() > 0 else 0.0
		var auto_anchors: Array = []
		for k0: int in n:
			var kind0: String = str((nodes[k0] as Dictionary).get("type", "cp"))
			if node_raw.has(k0) and (kind0 == "cp" or kind0 == "via"):
				var want_s: float = raw_acc[mini(int(node_raw[k0]), raw_acc.size() - 1)] * (sm_len / raw_len if raw_len > 0.0 else 1.0)
				var at_i: int = 0
				while at_i < sm_acc.size() - 1 and sm_acc[at_i] < want_s - 1e-4:
					at_i += 1
				auto_anchors.append({"node": k0, "i": at_i, "cp": kind0 == "cp"})
		_push_off_flags(auto_anchors, nodes, scale_hint)
	# Last: clear of every pole with the drone's size to spare (the flag guard's bumps can swing a slalom's line into
	# the next flag). The closing point repeats the first.
	if loop_points.size() > 4:
		var open_pts: PackedVector3Array = loop_points.slice(0, loop_points.size() - 1)
		var moved_guard: bool = false
		var spacing: float = 0.0
		for gi2: int in range(1, open_pts.size()):
			spacing += open_pts[gi2].distance_to(open_pts[gi2 - 1])
		spacing /= float(maxi(open_pts.size() - 1, 1))
		for guard_i: int in 3:
			if not _pole_guard(open_pts, cp_index, frames, scale_hint, maxf(spacing, 1e-3)):
				break
			moved_guard = true
		# Over the map's own fences and walls (line QA 2026-12-21: the tennis-court fence), in the level only.
		if not measure_only and _map_guard(open_pts, cp_index, true, scale_hint, ceiling_y) > 0:
			moved_guard = true
		# (The guards can pull a crossing off its opening again: laid back, then the closing point.)
		if _cp_info.size() == cp_index.size() and _restore_passes(open_pts, cp_index, _cp_info, _cp_straight, scale_hint, _ds) > 0:
			moved_guard = true
		if moved_guard:
			open_pts.append(open_pts[0])
			loop_points = open_pts
	# Distances along the lap.
	loop_s.resize(loop_points.size())
	var total: float = 0.0
	for i: int in loop_points.size():
		if i > 0:
			total += loop_points[i].distance_to(loop_points[i - 1])
		loop_s[i] = total
	lap_length = total
	for index: Variant in cp_index:
		gate_s.append(loop_s[clampi(int(index), 0, loop_s.size() - 1)])
	var raw_total: float = raw_acc[raw_acc.size() - 1] if raw_acc.size() > 0 else 0.0
	var kept_s: PackedFloat32Array = PackedFloat32Array()
	kept_s.resize(n)
	for i: int in n:
		kept_s[i] = raw_acc[int(node_raw[i])] * total / raw_total if node_raw.has(i) and raw_total > 0.0 else -1.0
	# Per node of the course (a flag drawn by shaping points takes the place along the lap of what follows it).
	node_s.resize(all_n)
	node_s.fill(-1.0)
	for k: int in n:
		node_s[kept_of[k]] = kept_s[k]
	for i: int in range(all_n - 1, -1, -1):
		if node_s[i] < 0.0:
			node_s[i] = node_s[(i + 1) % all_n]

	if measure_only:
		return
	_finish_mesh(spawn, spawn_dir, run_up_marks, ordered[0], scale_hint, step, max_handle, min_handle, frames, floor_y)


# The run-up from the start pad and the line's mesh and shader settings, once the lap is laid out.
func _finish_mesh(spawn: Vector3, spawn_dir: Vector3, run_up_marks: Array, first: Dictionary, scale_hint: float, step: float, max_handle: float, min_handle: float, frames: Array, floor_y: float) -> void:
	var run_up: PackedVector3Array = _run_up(spawn, spawn_dir, run_up_marks, first, scale_hint, step, max_handle, min_handle, frames, floor_y)
	if run_up.size() > 4:
		_map_guard(run_up, [0, run_up.size() - 1], false, scale_hint, _ceiling)
	run_points = run_up
	var run_s: PackedFloat32Array = PackedFloat32Array()
	run_s.resize(run_up.size())
	var run_total: float = 0.0
	for i: int in run_up.size():
		if i > 0:
			run_total += run_up[i].distance_to(run_up[i - 1])
		run_s[i] = run_total
	run_up_length = run_total
	for i: int in run_s.size():
		run_s[i] -= run_total

	var mesh: ArrayMesh = ArrayMesh.new()
	_add_strip(mesh, loop_points, loop_s, true)
	_add_strip(mesh, run_up, run_s, false)
	_line.mesh = mesh
	_hint = scale_hint
	_lap_params()
	set_preview(true)


func _lap_params() -> void:
	var scale_hint: float = _hint
	_material.set_shader_parameter("loop_length", lap_length)
	_material.set_shader_parameter("half_width", clampf(scale_hint * 0.016, 0.006, 0.05))
	_material.set_shader_parameter("near_fade_begin", clampf(scale_hint * 0.2, 0.08, 0.6))
	_material.set_shader_parameter("near_fade_end", clampf(scale_hint * 0.75, 0.3, 2.2))
	var period: float = clampf(scale_hint * 0.7, 0.25, 2.0)
	# A whole number of chevrons per lap, so the loop closes without a seam.
	if lap_length > period:
		period = lap_length / round(lap_length / period)
	_material.set_shader_parameter("dash_period", period)
	_material.set_shader_parameter("dash_speed", period * 2.5)
	_material.set_shader_parameter("fade_length", clampf(scale_hint * 0.7, 0.2, 2.0))
	_shown = Vector2i(-9, -9)


# The lap as the track maker drew it: a cubic Bezier from each anchor (gate crossings and free points, in route order)
# to the next, through the anchor's "out" handle and the next one's "in" handle. Nothing smooths or moves it: what is
# drawn is flown. Anchors without handles get round ones (a third of the way to their neighbours, along the gate or
# between the neighbours).
func _build_curve(spawn: Vector3, spawn_dir: Vector3, nodes: Array, scale_hint: float, floor_y: float, frames: Array, run_up_marks: Array) -> void:
	var all_n: int = nodes.size()
	var anchors: Array = []
	for i: int in all_n:
		var nd: Dictionary = nodes[i]
		var kind: String = str(nd.get("type", "cp"))
		if kind != "cp" and kind != "via":
			continue
		anchors.append({"node": i, "pos": nd["pos"], "cp": kind == "cp", "dir": nd.get("dir", Vector3.ZERO), "either": bool(nd.get("either", false)),
				"half": (nd.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5, "in": nd.get("h_in"), "out": nd.get("h_out"),
				"slot": int(nd.get("slot", -1)), "shape": int(nd.get("shape", -1))})
	var first_cp: int = -1
	var cp_count: int = 0
	for k: int in anchors.size():
		if bool(anchors[k]["cp"]):
			cp_count += 1
			if first_cp < 0:
				first_cp = k
	# One gate is enough to draw with (a start gate and flags, or a gate disconnected while editing) as long as the
	# line has somewhere else to go; racing still needs two (course.can_race).
	if cp_count < 1 or anchors.size() < 2:
		return
	anchors = anchors.slice(first_cp) + anchors.slice(0, first_cp)
	var m: int = anchors.size()
	for k: int in m:
		var a: Dictionary = anchors[k]
		var here: Vector3 = a["pos"]
		var prev: Vector3 = anchors[(k - 1 + m) % m]["pos"]
		var next: Vector3 = anchors[(k + 1) % m]["pos"]
		var t: Vector3 = next - prev
		if bool(a["cp"]) and (a["dir"] as Vector3).length() > 0.5:
			var d: Vector3 = (a["dir"] as Vector3).normalized()
			t = -d if bool(a["either"]) and t.dot(d) < 0.0 else d
		t = t.normalized() if t.length() > 1e-5 else Vector3.FORWARD
		if not (a["in"] is Vector3):
			a["in"] = -t * maxf(here.distance_to(prev), 0.05) / 3.0
		if not (a["out"] is Vector3):
			a["out"] = t * maxf(here.distance_to(next), 0.05) / 3.0
	var step: float = clampf(scale_hint * 0.08, 0.03, 0.3)
	for k: int in m:
		var a: Dictionary = anchors[k]
		var b: Dictionary = anchors[(k + 1) % m]
		var p0: Vector3 = a["pos"]
		var p1: Vector3 = p0 + (a["out"] as Vector3)
		var p3: Vector3 = b["pos"]
		var p2: Vector3 = p3 + (b["in"] as Vector3)
		a["i"] = loop_points.size()
		var reach: float = p0.distance_to(p1) + p1.distance_to(p2) + p2.distance_to(p3)
		var count: int = clampi(int(ceil(reach / step)), 4, 4000)
		for j: int in count:
			loop_points.append(bezier_point(p0, p1, p2, p3, float(j) / float(count)))
	loop_points.append(anchors[0]["pos"])
	guarded = {}
	guard_log = []
	if flag_guard:
		_push_off_flags(anchors, nodes, scale_hint)
	raw_points = loop_points.duplicate()
	loop_s.resize(loop_points.size())
	var total: float = 0.0
	for i: int in loop_points.size():
		if i > 0:
			total += loop_points[i].distance_to(loop_points[i - 1])
		loop_s[i] = total
	lap_length = total
	node_s.resize(all_n)
	node_s.fill(-1.0)
	for a: Dictionary in anchors:
		a["s"] = loop_s[int(a["i"])]
		if int(a["node"]) >= 0:
			node_s[int(a["node"])] = float(a["s"])
		if bool(a["cp"]):
			gate_s.append(float(a["s"]))
	# Flags and other nodes between anchors: where the drawn line passes nearest to them on that stretch.
	for i: int in all_n:
		if node_s[i] >= 0.0:
			continue
		var s0: float = -1.0
		for back: int in range(1, all_n + 1):
			var j: int = (i - back + all_n) % all_n
			if node_s[j] >= 0.0 and str((nodes[j] as Dictionary).get("type", "cp")) != "mark":
				s0 = node_s[j]
				break
		var s1: float = -1.0
		for fwd: int in range(1, all_n + 1):
			var j2: int = (i + fwd) % all_n
			var kind2: String = str((nodes[j2] as Dictionary).get("type", "cp"))
			if kind2 == "cp" or kind2 == "via":
				s1 = node_s[j2]
				break
		if s0 < 0.0 or s1 < 0.0:
			continue
		if s1 <= s0:
			s1 += lap_length
		node_s[i] = fposmod(_nearest_s((nodes[i] as Dictionary)["pos"], s0, s1), lap_length) if lap_length > 0.0 else 0.0
	curve_anchors = anchors
	if measure_only:
		return
	var a0: Dictionary = anchors[0]
	var into: Vector3 = -(a0["in"] as Vector3)
	var first: Dictionary = {"pos": a0["pos"], "dir": into.normalized() if into.length() > 1e-4 else a0["dir"], "cp": true, "half": a0["half"]}
	_finish_mesh(spawn, spawn_dir, run_up_marks, first, scale_hint, step, scale_hint * 12.0, scale_hint * 1.1, frames, floor_y)


# The flag guard (see flag_guard): each flag the line passes on the wrong side or through its pole gets the line
# pushed across, sideways to the flight, onto its side at the usual turn radius. The push is a smooth bump along the
# line between the two gates either side of the flag (they stay put, and the bump fades out well before them), never
# sharper than the room there allows and never more in all than a few turn radii: no corner, no gap.
func _push_off_flags(anchors: Array, nodes: Array, hint: float) -> void:
	var n: int = loop_points.size()
	if n < 6:
		return
	var s: PackedFloat32Array = PackedFloat32Array()
	s.resize(n)
	s[0] = 0.0
	for i: int in range(1, n):
		s[i] = s[i - 1] + loop_points[i].distance_to(loop_points[i - 1])
	var near_min: float = maxf(0.15, hint * 0.12)
	var r_want: float = maxf(hint * GUARD_R, near_min * 2.0)
	var margin: float = maxf(hint * 0.4, 0.2)
	var budget: float = maxf(hint * 1.5, 1.0)
	var cp_node: Dictionary = {}
	for a: Dictionary in anchors:
		if bool(a["cp"]):
			cp_node[int(a["node"])] = int(a["i"])
	if cp_node.is_empty():
		return
	var all_n: int = nodes.size()
	var used: Dictionary = {}
	# Round and round until nothing moves: in a tight slalom the push for one flag can swing the line across the next.
	for sweep: int in 4:
		var pushed: bool = false
		for mi: int in all_n:
			var nd: Dictionary = nodes[mi]
			if str(nd.get("type", "cp")) != "mark":
				continue
			# The gates either side of it in the race order.
			var lo: int = -1
			var hi: int = -1
			for back: int in range(1, all_n + 1):
				var j: int = (mi - back + all_n) % all_n
				if cp_node.has(j):
					lo = int(cp_node[j])
					break
			for fwd: int in range(1, all_n + 1):
				var j2: int = (mi + fwd) % all_n
				if cp_node.has(j2):
					hi = int(cp_node[j2])
					break
			if lo < 0 or hi < 0:
				continue
			if hi <= lo:
				hi = n - 1
			var c: Vector3 = nd["pos"]
			var best: int = -1
			var best_d: float = INF
			for i: int in range(lo, hi + 1):
				var d: float = Vector2(loop_points[i].x - c.x, loop_points[i].z - c.z).length()
				if d < best_d:
					best_d = d
					best = i
			if best < 0:
				continue
			var t: Vector3 = loop_points[mini(best + 2, n - 1)] - loop_points[maxi(best - 2, 0)]
			t.y = 0.0
			if t.length() < 1e-5:
				continue
			t = t.normalized()
			# Kept on the pilot's left: the line runs to the right of the flag.
			var right: Vector3 = Vector3(-t.z, 0.0, t.x)
			var nrm: Vector3 = right if str(nd.get("side", "left")) == "left" else -right
			var lat: float = (loop_points[best] - c).dot(nrm)
			if lat >= near_min:
				continue
			var shift: float = minf(r_want - lat, budget - float(used.get(mi, 0.0)))
			if shift < 0.02:
				continue
			var done: float = _bump(s, lo, hi, best, nrm, shift, hint, margin, mi, "side")
			if done <= 0.0:
				continue
			used[mi] = float(used.get(mi, 0.0)) + done
			guarded[mi] = true
			pushed = true
		if not pushed:
			break
	# Clear of every pole between its gates, whichever pass goes by it (a slalom's next turn can swing through the
	# flag before it): pushed off sideways on the side it already passes.
	for sweep2: int in 3:
		var moved_any: bool = false
		for mi2: int in all_n:
			var nd2: Dictionary = nodes[mi2]
			if str(nd2.get("type", "cp")) != "mark":
				continue
			var c2: Vector3 = nd2["pos"]
			for attempt2: int in 3:
				var best2: int = -1
				var best_d2: float = near_min
				for i2: int in range(1, n - 1):
					var d2: float = Vector2(loop_points[i2].x - c2.x, loop_points[i2].z - c2.z).length()
					if d2 < best_d2:
						best_d2 = d2
						best2 = i2
				if best2 < 0:
					break
				var t2: Vector3 = loop_points[mini(best2 + 2, n - 1)] - loop_points[maxi(best2 - 2, 0)]
				t2.y = 0.0
				if t2.length() < 1e-5:
					break
				t2 = t2.normalized()
				var side2: Vector3 = Vector3(-t2.z, 0.0, t2.x)
				var lat2: float = (loop_points[best2] - c2).dot(side2)
				if lat2 < 0.0:
					side2 = -side2
					lat2 = -lat2
				var lo2: int = 0
				var hi2: int = n - 1
				for k: Variant in cp_node.values():
					var ci: int = int(k)
					if ci <= best2 and ci > lo2:
						lo2 = ci
					if ci > best2 and ci < hi2:
						hi2 = ci
				var shift2: float = minf(r_want - lat2, budget - float(used.get(mi2, 0.0)))
				if shift2 < 0.02:
					break
				var done2: float = _bump(s, lo2, hi2, best2, side2, shift2, hint, margin, mi2, "pole")
				if done2 <= 0.0:
					break
				used[mi2] = float(used.get(mi2, 0.0)) + done2
				guarded[mi2] = true
				moved_any = true
		if not moved_any:
			break


# One smooth push of the line between the gate crossings at lo and hi: up to `shift` along `dir` at `at`, fading to
# nothing along the line either side. Kept clear of the gates (moved in from them when the flag is passed right at
# one) and no sharper than a gentle bend.
func _bump(s: PackedFloat32Array, lo: int, hi: int, at: int, dir: Vector3, shift: float, hint: float, margin: float, node: int, kind: String) -> float:
	var want_len: float = clampf(hint * 2.0 + shift * 2.5, 1.5, 12.0)
	var span_lo: float = s[lo] + margin
	var span_hi: float = s[hi] - margin
	if span_hi - span_lo < 0.6:
		return 0.0
	var half: float = minf(want_len, (span_hi - span_lo) * 0.5)
	var centre: float = clampf(s[at], span_lo + half, span_hi - half)
	var len_b: float = minf(want_len, centre - span_lo)
	var len_a: float = minf(want_len, span_hi - centre)
	shift = minf(shift, minf(len_b, len_a) / 1.6)
	# Passed right at a gate (the bump cannot reach it without moving the gate's own crossing): left to the track
	# maker, the editor shows it in red.
	var reach: float = len_b if s[at] < centre else len_a
	var off_centre: float = absf(s[at] - centre)
	guard_log.append({"node": node, "kind": kind, "at": at, "lo": lo, "hi": hi, "shift": shift, "len_b": len_b, "len_a": len_a, "off": off_centre})
	if shift < 0.02 or off_centre > reach * 0.5:
		return 0.0
	for j: int in range(lo + 1, hi):
		var ds: float = s[j] - centre
		var span: float = len_b if ds < 0.0 else len_a
		if absf(ds) < span:
			loop_points[j] += dir * shift * 0.5 * (1.0 + cos(PI * absf(ds) / span))
	return shift


static func bezier_point(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var u: float = 1.0 - t
	return p0 * (u * u * u) + p1 * (3.0 * u * u * t) + p2 * (3.0 * u * t * t) + p3 * (t * t * t)


# From the start pad to the first gate, round the launch-run flags of the real track on their sides, then smoothed
# (its two ends held) like the lap.
func _run_up(spawn: Vector3, spawn_dir: Vector3, marks: Array, first: Dictionary, hint: float, step: float, max_handle: float, min_handle: float, frames: Array = [], floor_y: float = -INF) -> PackedVector3Array:
	var ways: Array = [{"pos": spawn, "dir": spawn_dir}]
	var height: float = (first["pos"] as Vector3).y
	for k: int in marks.size():
		var m: Dictionary = marks[k]
		var prev_p: Vector3 = (ways[-1] as Dictionary)["pos"]
		var next_p: Vector3 = (marks[k + 1] as Dictionary)["pos"] if k + 1 < marks.size() else first["pos"]
		var at: Vector3 = m["pos"]
		at.y = height
		next_p.y = height
		var arc: Dictionary = _arc(at, str(m.get("side", "left")), prev_p, next_p, false, hint, minf(step, 0.08),
				Vector3.ZERO, first["dir"] if k + 1 == marks.size() else Vector3.ZERO, false, k + 1 < marks.size(), 0,
				flag_room(m["pos"], frames, hint))
		ways.append({"pos": arc["entry"], "dir": arc["entry_dir"], "arc": arc["points"]})
		ways.append({"pos": arc["exit"], "dir": arc["exit_dir"]})
	ways.append({"pos": first["pos"], "dir": first["dir"]})
	var pts: PackedVector3Array = PackedVector3Array()
	for i: int in ways.size() - 1:
		var a: Dictionary = ways[i]
		var b: Dictionary = ways[i + 1]
		if a.has("arc"):
			pts.append_array(a["arc"])
		elif (a["pos"] as Vector3).distance_to(b["pos"]) > 0.01:
			pts.append_array(_leg_safe(a["pos"], a["dir"], b["pos"], b["dir"], step, max_handle, min_handle, hint, false, frames))
	pts.append(first["pos"])
	if pts.size() < 8:
		return pts
	# Even spacing, then Taubin with both ends held.
	var total: float = 0.0
	var cum: PackedFloat32Array = PackedFloat32Array([0.0])
	for i: int in range(1, pts.size()):
		total += pts[i].distance_to(pts[i - 1])
		cum.append(total)
	var ds: float = clampf(hint * 0.05, 0.03, 0.15)
	var count: int = maxi(int(ceil(total / ds)), 8)
	var even: PackedVector3Array = PackedVector3Array()
	var j: int = 0
	for i: int in count + 1:
		var s: float = total * float(i) / float(count)
		while j < pts.size() - 2 and cum[j + 1] < s:
			j += 1
		var span: float = cum[j + 1] - cum[j]
		even.append(pts[j].lerp(pts[j + 1], 0.0 if span <= 1e-6 else clampf((s - cum[j]) / span, 0.0, 1.0)))
	var pinned: PackedByteArray = PackedByteArray()
	pinned.resize(even.size())
	for k: int in 3:
		pinned[k] = 1
		pinned[even.size() - 1 - k] = 1
	# _relax wraps round; with both ends pinned the open run-up is not joined up.
	if not marks.is_empty():
		_relax(even, pinned, 60)
	# Like the lap, it keeps clear of flags and frames on its way (it used to run straight over a flag the lap
	# goes round later).
	for round_i: int in 4:
		if not _clear_obstacles(even, pinned, frames, total / float(count), floor_y, hint, false):
			break
		_relax(even, pinned, 20)
	return even


# ---------------------------------------------------------------------------------------------------- pilot's line
# Owner 2026-12-16: "fly like a human and have the guide follow that line". Pilots do not thread every gate dead
# centre and square on: they use the opening (never its edge), cross it on the angle that sets up the next element,
# cut the corners between gates, and take flags tight. Fast lines through gates run near their sides, not their
# centres (time-optimal planners: arXiv 2309.06837). Here every opening's crossing point slides within the inner
# 60 % of the opening towards the straight line between its neighbours, and its crossing direction follows that line
# within 35 degrees of square on. Openings a loop, split-S or turnaround starts or ends in stay centred and square
# (a pilot lines those up exactly), and so do openings flown up or down.
# Owner 2026-12-17: "the race line should always be at the center of the gate": the crossing point no longer slides
# (LINE_USE 0); only the crossing direction still follows the line between the neighbours.
const LINE_USE: float = 0.0
# Straight through each opening: STRAIGHT_F x the smaller half size either side; the hold loosens by STRAIGHT_TAPER
# towards its ends; the last rounding keeps STRAIGHT_KEEP of it.
const STRAIGHT_F: float = 0.45
const STRAIGHT_TAPER: float = 4.0
const STRAIGHT_KEEP: float = 0.5
const LINE_MAX_ANGLE: float = 35.0
const TOL_C: float = 0.15


func _human_line(nodes: Array, r: float, floor_y: float, ceiling_y: float, tops: Array) -> Array:
	var n: int = nodes.size()
	var out: Array = []
	var fixed: Array = []
	var centre: Vector3 = Vector3.ZERO
	for node: Dictionary in nodes:
		out.append(node.duplicate())
		if str(node.get("type", "cp")) == "cp":
			# The opening's own plane (dir below may be angled towards the neighbours).
			(out[out.size() - 1] as Dictionary)["normal"] = node.get("normal", node["dir"])
		fixed.append(str(node.get("type", "cp")) != "cp" or absf((node["dir"] as Vector3).y) > 0.6
				or bool(node.get("split_s", false)) or bool(node.get("loop_over", false)))
		centre += node["pos"] as Vector3
	centre /= maxf(float(n), 1.0)
	# Openings that count either way (RaceGOW faces whose direction the diagram does not show): flown the way the
	# line from the previous to the next element goes.
	nodes = nodes.duplicate()
	for i: int in n:
		if bool(nodes[i].get("either", false)):
			var flow: Vector3 = _anchor(nodes, (i + 1) % n) - _anchor(nodes, (i - 1 + n) % n)
			if flow.dot(nodes[i]["dir"]) < 0.0:
				out[i]["dir"] = -(nodes[i]["dir"] as Vector3)
				nodes[i] = out[i].duplicate()
	var looped: Array = []
	looped.resize(n)
	looped.fill(false)
	for i: int in n:
		var a: Dictionary = nodes[i]
		var b: Dictionary = nodes[(i + 1) % n]
		if str(a.get("type", "cp")) != "cp" or str(b.get("type", "cp")) != "cp":
			continue
		var wa: Dictionary = {"pos": a["pos"], "dir": a["dir"], "cp": true, "half": (a.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5}
		var wb: Dictionary = {"pos": b["pos"], "dir": b["dir"], "cp": true, "half": (b.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5}
		if not _loop_ways(wa, wb, r, floor_y, ceiling_y, tops, centre).is_empty():
			fixed[i] = true
			fixed[(i + 1) % n] = true
			looped[i] = true
	# A gate with a flag turn right beside it (gate + flag, a flag just before or after it): the turn is flown round
	# the flag through the middle of the gate, so that crossing stays centred and square too.
	for i: int in n:
		if str(nodes[i].get("type", "cp")) != "cp":
			continue
		for j: int in [(i - 1 + n) % n, (i + 1) % n]:
			if str(nodes[j].get("type", "cp")) == "mark":
				var off: Vector3 = (nodes[j]["pos"] as Vector3) - (nodes[i]["pos"] as Vector3)
				if Vector2(off.x, off.z).length() <= r * 1.2:
					fixed[i] = true
	var cos_max: float = cos(deg_to_rad(LINE_MAX_ANGLE))
	var sin_max: float = sin(deg_to_rad(LINE_MAX_ANGLE))
	for iteration: int in 24:
		for i: int in n:
			if bool(fixed[i]):
				continue
			var c: Vector3 = nodes[i]["pos"]
			var nrm: Vector3 = (nodes[i]["dir"] as Vector3).normalized()
			var right: Vector3 = Vector3.UP.cross(nrm).normalized()
			var up: Vector3 = nrm.cross(right).normalized()
			var room: Vector2 = (nodes[i].get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5 * LINE_USE
			var prev_p: Vector3 = _anchor(out, (i - 1 + n) % n)
			var next_p: Vector3 = _anchor(out, (i + 1) % n)
			var chord: Vector3 = next_p - prev_p
			var target: Vector3 = (prev_p + next_p) * 0.5
			var across: float = chord.dot(nrm)
			if across > 1e-3:
				target = prev_p + chord * clampf((c - prev_p).dot(nrm) / across, 0.0, 1.0)
			var want: Vector3 = c + right * clampf((target - c).dot(right), -room.x, room.x) + up * clampf((target - c).dot(up), -room.y, room.y)
			out[i]["pos"] = (out[i]["pos"] as Vector3).lerp(want, 0.5)
			var d: Vector3 = chord.normalized() if chord.length() > 1e-3 else nrm
			if d.dot(nrm) < cos_max:
				var sideways: Vector3 = d - nrm * d.dot(nrm)
				d = (nrm * cos_max + sideways.normalized() * sin_max) if sideways.length() > 1e-3 else nrm
			out[i]["dir"] = ((out[i]["dir"] as Vector3).lerp(d, 0.5)).normalized()
	# A crossing angled towards its neighbours must not turn a plain turn into a loop (no unnecessary loops): where it
	# would, both openings go back to square on.
	for again: int in 4:
		var changed: bool = false
		for i: int in n:
			var j: int = (i + 1) % n
			if bool(looped[i]) or str(out[i].get("type", "cp")) != "cp" or str(out[j].get("type", "cp")) != "cp":
				continue
			if bool(fixed[i]) and bool(fixed[j]):
				continue
			var wa2: Dictionary = {"pos": out[i]["pos"], "dir": out[i]["dir"], "cp": true, "half": (out[i].get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5}
			var wb2: Dictionary = {"pos": out[j]["pos"], "dir": out[j]["dir"], "cp": true, "half": (out[j].get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5}
			if not _loop_ways(wa2, wb2, r, floor_y, ceiling_y, tops, centre).is_empty():
				# Square the one whose angle makes the loop; both only if one is not enough.
				var squared: bool = false
				for k: int in [j, i]:
					if bool(fixed[k]):
						continue
					var wk: Dictionary = wa2.duplicate() if k == i else wb2.duplicate()
					wk["pos"] = nodes[k]["pos"]
					wk["dir"] = nodes[k]["dir"]
					if _loop_ways(wk if k == i else wa2, wb2 if k == i else wk, r, floor_y, ceiling_y, tops, centre).is_empty():
						out[k]["pos"] = nodes[k]["pos"]
						out[k]["dir"] = nodes[k]["dir"]
						fixed[k] = true
						squared = true
						break
				if not squared:
					for k: int in [i, j]:
						out[k]["pos"] = nodes[k]["pos"]
						out[k]["dir"] = nodes[k]["dir"]
						fixed[k] = true
				changed = true
		if not changed:
			break
	return out


# Where the line passes a neighbour: an opening's crossing point, or a flag at the height of the flight around it.
# Owner 2026-12-19: "some are into the ground". A flag's place is the foot of its pole, on the ground, and a turn
# round it took its height from its neighbours' places: between two flags (a slalom) the line ran along the ground.
# Each flag turn now flies at the height of the gates either side of it in the race order (by the distance along
# the way), and never lower than half way up a flag (0.5 to 1.2 m off its foot) nor over a metre above its top.
# Shaping points (the reference drawings' lines and hand-set ones, laid on the ground) go up to the same least height.
static func min_fly(hint: float) -> float:
	return clampf(hint * 0.2, 0.12, 0.6)


static func _flag_heights(nodes: Array, floor_y: float, hint: float) -> Array:
	var n: int = nodes.size()
	var out: Array = nodes.duplicate()
	var lo: float = min_fly(hint)
	for i: int in n:
		var nd: Dictionary = nodes[i]
		if str(nd.get("type", "cp")) == "via" and not is_inf(floor_y) and (nd["pos"] as Vector3).y < floor_y + lo:
			var raised: Dictionary = nd.duplicate()
			raised["pos"] = Vector3((nd["pos"] as Vector3).x, floor_y + lo, (nd["pos"] as Vector3).z)
			out[i] = raised
			continue
		if str(nd.get("type", "cp")) != "mark":
			continue
		var foot: Vector3 = nd["pos"]
		var heights: Array = []      # [height, distance along the way] of the nearest gate back and ahead
		for step: int in [-1, 1]:
			var dist: float = 0.0
			var last: Vector3 = foot
			for k: int in range(1, n):
				var j: int = posmod(i + step * k, n)
				var other: Dictionary = nodes[j]
				var at: Vector3 = other["pos"]
				dist += Vector2(at.x - last.x, at.z - last.z).length()
				last = at
				if str(other.get("type", "cp")) == "cp":
					heights.append([at.y, dist])
					break
		var y: float = foot.y + 1.0
		if heights.size() == 2:
			var d0: float = float(heights[0][1])
			var d1: float = float(heights[1][1])
			var t: float = 0.5 if d0 + d1 < 1e-4 else d0 / (d0 + d1)
			y = lerpf(float(heights[0][0]), float(heights[1][0]), t)
		elif heights.size() == 1:
			y = float(heights[0][0])
		var top: float = float(nd.get("top", 2.0))
		# A flag on a gate's top corner is gone round at the gate's height, round the upright under it (line QA
		# 2026-12-21: the turn climbed to half way up the flag, 3.5 m, and back - a loop over the gate in all but name).
		var low_y: float = foot.y + clampf(top * 0.4, lo, maxf(lo, 1.2))
		if bool(nd.get("mounted", false)) and not is_inf(floor_y):
			low_y = minf(low_y, floor_y + lo)
		y = clampf(y, low_y, foot.y + maxf(top, lo) + 1.0)
		var lifted: Dictionary = nd.duplicate()
		lifted["pos"] = Vector3(foot.x, y, foot.z)
		lifted["foot"] = foot
		out[i] = lifted
	return out


static func _anchor(nodes: Array, i: int) -> Vector3:
	var node: Dictionary = nodes[i]
	if str(node.get("type", "cp")) in ["cp", "via"]:
		return node["pos"]
	var n: int = nodes.size()
	var y: float = 0.0
	var k: int = 0
	for j: int in [(i - 1 + n) % n, (i + 1) % n]:
		if str(nodes[j].get("type", "cp")) == "cp":
			y += (nodes[j]["pos"] as Vector3).y
			k += 1
	var p: Vector3 = node["pos"]
	return Vector3(p.x, y / float(k) if k > 0 else p.y + 1.0, p.z)


# ---------------------------------------------------------------------------------------------------- loops
# Where a drone cannot reach the next opening by flying on, the line turns round, the way a pilot does. Owner
# 2026-12-17: "no unnecessary loops" - a vertical loop only where nothing flatter works:
# - the same gate again, or the next level of one stack, flown the same way: a loop (power loop over the top; under
#   when diving with room below; an orbit beside a stack for its levels).
# - a gate just beside or behind, flown the same way: one flat turn round, outside both frames.
# - the next opening faces back towards us from ahead (gates facing each other): over the top of it and down
#   behind it (split-S), so the line does not run through its frame.
# - the next opening faces back and sits right here (the same gate the other way, the neighbour in a side-by-side
#   pair): a flat turnaround to its side.
# - just behind and across, flown away from us: a tight flat U-turn on out of this gate.
# Never out of a flag turn (its heading is the pilot's choice), and never when the next opening lies ahead within
# reach of an S-bend or round one ordinary turn. Everything else is the plain curve.
# Each case adds one waypoint the curve must pass, with the direction of flight there.
func _with_loops(ways: Array, r: float, floor_y: float, ceiling_y: float, tops: Array) -> Array:
	var out: Array = []
	var w: int = ways.size()
	var centre: Vector3 = Vector3.ZERO
	for way: Dictionary in ways:
		centre += way["pos"] as Vector3
	centre /= maxf(float(w), 1.0)
	var stub: float = clampf(r * 0.65, 0.2, 2.2)
	for i: int in w:
		var a: Dictionary = ways[i]
		out.append(a)
		var b: Dictionary = ways[(i + 1) % w]
		if a.has("arc"):
			continue
		# Into an opening from a gate or from the way out of a flag turn: a split-S or a loop where flying on
		# cannot reach it.
		# (Not when a flag turn already ends in that opening, laid through it: the turn is the way in.)
		if bool(a.get("into_next", false)) and bool(b.get("cp", false)):
			continue
		# (Not out of a shaping point: the track maker shapes that stretch himself.)
		if bool(b.get("cp", false)) and not bool(a.get("via", false)):
			var extras: Array = _loop_ways(a, b, r, floor_y, ceiling_y, tops, centre)
			if not extras.is_empty():
				out.append_array(extras)
				continue
		out.append_array(_stubs(a, b, stub))
	return out


# Pilots fly straight through a gate and turn before or after it, never in it. Where the next point lies behind
# a gate's exit, or the gate is approached from its back, the line first runs straight out of / into the gate for
# a short stretch, so every turn happens clear of the gate (no hook in the opening).
static func _stubs(a: Dictionary, b: Dictionary, stub: float) -> Array:
	var pa: Vector3 = a["pos"]
	var pb: Vector3 = b["pos"]
	var chord: Vector3 = pb - pa
	var dist: float = chord.length()
	if dist < stub * 2.2:
		return []
	var out: Array = []
	# Line QA 2026-12-21 (turning a gate 3 degrees moved the line 1.9 m): the stretch grows in from nothing as the
	# next point swings round behind the exit, instead of all at once at one angle.
	var grow_a: float = clampf((dist * 0.7 - chord.dot(a["dir"])) / (dist * 0.2), 0.0, 1.0)
	var grow_b: float = clampf((dist * 0.7 - chord.dot(b["dir"])) / (dist * 0.2), 0.0, 1.0)
	if bool(a.get("cp", false)) and grow_a > 0.05:
		out.append({"pos": pa + (a["dir"] as Vector3) * stub * grow_a, "dir": a["dir"]})
	if bool(b.get("cp", false)) and grow_b > 0.05:
		out.append({"pos": pb - (b["dir"] as Vector3) * stub * grow_b, "dir": b["dir"]})
	return out


static func _top_near(at: Vector3, radius: float, tops: Array) -> float:
	var best: float = -INF
	for t: Variant in tops:
		var v: Vector3 = t
		if Vector2(v.x - at.x, v.z - at.z).length() <= radius:
			best = maxf(best, v.y)
	return best


func _loop_ways(a: Dictionary, b: Dictionary, r: float, floor_y: float, ceiling_y: float, tops: Array, centre: Vector3) -> Array:
	var pa: Vector3 = a["pos"]
	var pb: Vector3 = b["pos"]
	var da: Vector3 = (a["dir"] as Vector3).normalized()
	var db: Vector3 = (b["dir"] as Vector3).normalized()
	var d: Vector3 = pb - pa
	var ahead: float = d.dot(da)
	var flat_dir: Vector3 = Vector3(da.x, 0.0, da.z)
	if flat_dir.length() < 0.7 or Vector2(db.x, db.z).length() < 0.7:
		# Builder r6 2026-12-22 (fuzz whoop seed 414: a lap of one dive opening flown twice built a 1-point line - the
		# two passes sit on one spot and the plain curve between them has no length): the same steep opening again
		# is a loop out of it and back round into it in the upright plane, or, flown back the other way, a turn round
		# just beyond it. Only for the very same spot - everything else into or out of a steep opening keeps the
		# plain curve.
		if d.length() < maxf(0.1 * r, 0.05):
			return _steep_again(a, pa, pb, da, db, r, floor_y, ceiling_y, centre)
		return []                     # into or out of a dive / launch opening (flown steeply down or up): the plain curve
	flat_dir = flat_dir.normalized()
	var side: Vector3 = d - flat_dir * d.dot(flat_dir)
	side.y = 0.0
	var side_len: float = side.length()
	var same: float = da.dot(db)
	var mid: Vector3 = (pa + pb) * 0.5
	var room_top: float = ceiling_y - maxf(r * 0.3, 0.25)
	var room_floor: float = floor_y + maxf(r * 0.35, 0.3)
	var b_half: float = (b.get("half", Vector2(r, r)) as Vector2).x if b.has("half") else r * 0.6
	# Loops are flown tight (owner: "make the loops tighter"): about half the drone's cruising turn radius, and
	# never closer than 0.4 m over a frame.
	var tight: float = r * 0.55

	if same > 0.3 and ahead < -3.0 * r and side_len < 3.0 * r:
		# Far behind, in line: back along the side like a racetrack turn (towards the middle of the track), and the
		# plain curve makes the second turn into it.
		var lateral: Vector3 = side / side_len if side_len > 0.5 else Vector3(-flat_dir.z, 0.0, flat_dir.x)
		if side_len <= 0.5 and lateral.dot(centre - pa) < 0.0:
			lateral = -lateral
		var wide: Vector3 = pa + flat_dir * r * 1.5 + lateral * maxf(side_len * 0.5, 2.0 * r)
		wide.y = mid.y
		return [{"pos": wide, "dir": -flat_dir}]
	# Out of a flag turn the heading is the pilot's choice (the turn round the flag can end a little earlier or later),
	# so a loop to keep it is never needed there: the plain curve swings on into the opening.
	# (Also when the turn ends right in the opening - a 360 round a flag on the gate's corner comes back to the very
	# gate: line QA 2026-12-21 found a vertical loop added on top of it there.)
	if same > 0.3 and ahead < r * 1.2 and not bool(a.get("cp", false)):
		return []
	if same > 0.3 and ahead < r * 1.2:
		# Line QA 2026-12-21 (a 5 cm move put a loop in or took it out): what follows decides by thresholds on where
		# the next opening lies. First the plain question - can a drone get there on its tight turn radius without
		# going round once more than the turn between the two needs (the shortest turn-straight-turn path)? Then no
		# loop, whatever those thresholds say: the plain curve (laid on a real radius where it folds) flies it.
		# Line QA r2 2026-12-21 (IO 2024 WC1 cloverleaf, gate 14 then the hurdle 5.6 m behind it at 69 degrees): an
		# opening behind and turned well away is reached by turning the long way round once (360 less the angle
		# between them), which is no extra loop either - it went to the stack-level orbit and crossed the hurdle 73
		# degrees off square with a kink.
		var db_h: Vector3 = Vector3(db.x, 0.0, db.z).normalized()
		var turned: float = flat_dir.angle_to(db_h)
		if d.length() > 0.5 * r and (side_len > 0.3 * r or (turned > deg_to_rad(45.0) and Vector2(d.x, d.z).length() > 1.5 * r)):
			# Builder r5 2026-12-22 (line QA r5: MultiGP Champs 2024 gate 22 to 23, 3.3 m to the side and turned 47 degrees,
			# got a 366 degree loop where an S-turn of 155-197 degrees on a 0.6-0.9 m radius flies it): also asked on the
			# tightest turn a pilot flies through a gate pair (a quarter of the cruising radius) - not for an opening far to
			# the side, which keeps its racetrack turn (below; tried: CDRA 24-25's gates 0 and 1, 7 m apart side by side,
			# then got a hook at gate 0 and a worse score).
			var tries: Array = [tight, r * 0.25] if side_len <= 3.0 * r else [tight]
			for rad_try: float in tries:
				var dub: Array = _dubins(pa.x, pa.z, atan2(flat_dir.z, flat_dir.x), pb.x, pb.z, atan2(db_h.z, db_h.x), rad_try)
				if not dub.is_empty():
					var turn_all: float = float(dub[1]) + float(dub[3]) + (float(dub[2]) if (dub[0] as String)[1] != "S" else 0.0)
					if turn_all <= turned + deg_to_rad(200.0) or (turned > deg_to_rad(45.0) and ahead < 0.0 and turn_all <= TAU - turned + deg_to_rad(60.0)):
						return []
		if side_len > 3.0 * r:
			# Far to the side: round flat, like a racetrack turn (the plain curve then makes the second half).
			var flat: Vector3 = pa + flat_dir * r * 1.2 + side * 0.5
			flat.y = mid.y
			return [{"pos": flat, "dir": -flat_dir}]
		# No unnecessary loops (owner): when the next opening is only a little ahead and close enough to the line
		# to swing across to it, the plain curve flies straight on into it.
		var off: float = Vector2(side_len, d.y).length()
		# Line QA r4 2026-12-22 (MCK 1 gate 12 is 3.2 m straight ahead of gate 11 and 1.9 m lower: a loop was laid
		# where pilots just dive): the drop is taken on a tighter radius than a sideways step (the drone pitches into
		# it), so mostly vertical offsets reach an S-bend sooner.
		var rr: float = lerpf(r * 0.7, r * 0.5, clampf(absf(d.y) / maxf(off, 1e-3), 0.0, 1.0))
		var need: float = 2.0 * rr if off >= 2.0 * rr else sqrt(maxf(off * (4.0 * rr - off), 0.0))
		if ahead > 0.2 and ahead >= need * 0.9:
			return []
		# Nor when the next opening is turned well away from this one and lies ahead on the way the turn goes: that
		# is one plain turn (a gate at 70 degrees round a corner is not a loop).
		var c_flat: Vector3 = Vector3(d.x, 0.0, d.z)
		var c_len: float = c_flat.length()
		var db_f: Vector3 = Vector3(db.x, 0.0, db.z).normalized()
		if same < 0.85 and c_len > 0.5 * r and c_flat.dot(flat_dir) > 0.3 * c_len and c_flat.dot(db_f) > 0.3 * c_len:
			return []
		# (Levels of one stack stand on one spot: not an opening a few metres behind at another height.)
		var stack_level: bool = side_len < 0.6 * r and absf(ahead) < 0.6 * r and absf(d.y) >= 0.8
		if d.length() >= 0.5 * r and not stack_level:
			# Beside it or just behind it, flown the same way: one flat turn round, towards it (or towards the
			# middle of the track when it is in line), wide enough to pass outside both frames, not a loop over.
			var lat_f: Vector3 = side / side_len if side_len > 0.5 else Vector3(-flat_dir.z, 0.0, flat_dir.x)
			if side_len <= 0.5 and lat_f.dot(centre - pa) < 0.0:
				lat_f = -lat_f
			var a_half: float = (a.get("half", Vector2(r, r)) as Vector2).x if a.has("half") else r * 0.6
			var reach_f: float = maxf(tight, (side_len * 0.5 + maxf(a_half, b_half) + 0.5) * 0.5)
			return _ellipse_ways(pa, pb, flat_dir, lat_f, maxf(tight, reach_f * 0.8), reach_f)
		# The same opening again, or the next level of one stack: a round loop over the top of whatever stands here
		# (power loop), or under when diving and there is room, or flat round to the side under a low roof. The
		# circle starts and ends in the openings, drifting from one to the other.
		if stack_level:
			# Levels of one stack (double, triple, ladder), flown the same way: pilots orbit up or down beside the
			# stack ("sideways power loop"), not over its top. The orbit leans 25 degrees towards the climb and
			# swings out to the side the track's middle lies on, far enough to pass beside the frame.
			var lateral: Vector3 = Vector3(-flat_dir.z, 0.0, flat_dir.x)
			if lateral.dot(centre - pa) < 0.0:
				lateral = -lateral
			var lean: float = deg_to_rad(25.0)
			var swing: Vector3 = (lateral * cos(lean) + Vector3.UP * sin(lean) * signf(d.y)).normalized()
			var half_w: float = (b.get("half", Vector2(r, r)) as Vector2).x if b.has("half") else r * 0.6
			var reach: float = maxf(tight, (half_w + 0.5) / (2.0 * cos(lean)))
			return _ellipse_ways(pa, pb, flat_dir, swing, reach * 0.8, reach)
		var top: float = maxf(_top_near(mid, maxf(side_len * 0.5, r) + 0.5, tops), maxf(pa.y, pb.y))
		var rad_up: float = maxf(tight, (top + 0.4 - mid.y) * 0.5)
		var rad_down: float = tight
		var vert: Vector3 = Vector3.UP
		var rad: float = rad_up
		if (d.y < -0.5 * r or mid.y + 2.0 * rad_up > room_top) and mid.y - 2.0 * rad_down >= room_floor:
			vert = Vector3.DOWN
			rad = rad_down
		elif mid.y + 2.0 * rad_up > room_top:
			# No room above or below: round flat, towards the middle of the track.
			vert = side / side_len if side_len > 0.05 else Vector3(-flat_dir.z, 0.0, flat_dir.x)
			if side_len <= 0.05 and vert.dot(centre - pa) < 0.0:
				vert = -vert
			rad = tight
		# An orbit, not a circle (owner: "elliptical like how planets move"): the gate sits at the low, fast end
		# and the loop reaches up further than it reaches forward.
		return _ellipse_ways(pa, pb, flat_dir, vert, rad * 0.78, rad)

	if same < -0.3:
		var b_flat: Vector3 = Vector3(db.x, 0.0, db.z).normalized()
		# Out of a flag turn the heading there is the pilot's choice (line QA 2026-12-21: turning a gate 3 degrees put
		# a split-S in or took it out by that heading): only where the turn ends right behind the opening, within its
		# width, is the way down behind it the line; off to the side, a flat turn round to its front.
		var split_ok: bool = ahead > 0.5 * r and side_len < b_half + 0.5 * r and b_flat.dot(flat_dir) < -0.7
		if a.has("into_next"):
			var rel: Vector3 = pa - pb
			var behind_b: float = rel.x * b_flat.x + rel.z * b_flat.z
			var across_b: float = absf(rel.x * -b_flat.z + rel.z * b_flat.x)
			split_ok = behind_b > 0.5 * r and across_b < b_half + 0.5 * r
		if split_ok:
			# It faces us from ahead: fly over it, then a round half loop down behind it into it (split-S), in the
			# gate's own plane of flight. (Line QA 2026-12-21: the loop was laid along the way in; with the gate
			# met 60 degrees off head-on it came back down beside the opening, parallel to it, and never through it.
			# Met that far off, a flat turn into it is the line.)
			var top_b: float = maxf(_top_near(pb, b_half + 0.3, tops), pb.y)
			var over_y: float = minf(maxf(top_b + 0.4, pb.y + 2.0 * tight), room_top)
			var half_r: float = (over_y - pb.y) * 0.5
			var over: Vector3 = Vector3(pb.x, over_y, pb.z)
			var pts: PackedVector3Array = PackedVector3Array()
			var count: int = maxi(int(ceil(PI * half_r / 0.06)), 16)
			for i: int in count:
				var th: float = PI * float(i) / float(count)
				pts.append(over - b_flat * sin(th) * half_r * 0.8 + Vector3.DOWN * (1.0 - cos(th)) * half_r)
			return [{"pos": over, "dir": -b_flat, "arc": pts}, {"pos": pb, "dir": db}]
		if absf(ahead) <= 0.5 * r and side_len < 1.5 * r and absf(d.y) >= 0.8:
			# Two levels of one stack, the second the other way: top gate then a half loop down into the bottom one
			# (split-S), or bottom then up (reverse split-S). Half an orbit out in front of the stack.
			var vdir: Vector3 = Vector3.UP if d.y > 0.0 else Vector3.DOWN
			var half_h: float = absf(d.y) * 0.5
			var out_r: float = maxf(0.8 * tight, absf(d.y) * 0.6)
			var pts2: PackedVector3Array = PackedVector3Array()
			var count2: int = maxi(int(ceil(PI * maxf(half_h, out_r) / 0.06)), 16)
			for i: int in count2:
				var th: float = PI * float(i) / float(count2)
				var e: float = (1.0 - cos(th)) * 0.5
				pts2.append(pa.lerp(Vector3(pb.x, pa.y, pb.z), e) + flat_dir * sin(th) * out_r + vdir * (1.0 - cos(th)) * half_h)
			return [{"pos": pa, "dir": flat_dir, "arc": pts2}, {"pos": pb, "dir": db}]
		if absf(ahead) <= 0.5 * r and side_len < 1.5 * r and absf(d.y) < 2.0 * r:
			# Right here, the other way: on a little and a flat turn round, to the side of the next opening (or towards
			# the middle of the track when it is the same one), not a half loop over the top (owner: no unnecessary
			# loops).
			# Line QA 2026-12-21: the turn's far point used to sit r * 0.8 to the side of the middle - past the next
			# opening of a side-by-side weave - and the line curled back into it. Beside: the far point of a half circle
			# between the two openings (the leg's own reversal); the same gate: round towards the track's middle.
			var lateral: Vector3 = side / side_len if side_len > 0.05 else Vector3(-flat_dir.z, 0.0, flat_dir.x)
			if side_len <= 0.05 and lateral.dot(centre - pa) < 0.0:
				lateral = -lateral
			if side_len > 0.3 * r:
				return []
			var turn: Vector3 = mid + flat_dir * r * 0.9 + lateral * r * 0.45
			return [{"pos": turn, "dir": lateral}]

	if absf(same) <= 0.3:
		# Across, but from the back of it: the next opening faces back towards where we come from, so a plain curve
		# would cut through it backwards. Round the end of the frame on the side we are already heading for, then
		# the reversal (_leg's apex) swings back into it from the front.
		var db_flat: Vector3 = Vector3(db.x, 0.0, db.z).normalized()
		var behind: float = Vector3(pa.x - pb.x, 0.0, pa.z - pb.z).dot(db_flat)
		# Only close up: from farther away the plain curve has room to swing round in front of it by itself.
		if behind > maxf(0.3 * b_half, 0.2) and Vector2(d.x, d.z).length() < 2.5 * r:
			# Line QA 2026-12-21 (Sprint Gates: out of a gate heading away, the next one just behind and across): the
			# waypoint at the frame's end, heading back across it, made the line turn one way, then the other, then
			# round again into the opening - a loop and a wiggle. Where a drone's own turn-straight-turn path gets
			# there from the front without cutting through either frame or going round more than needed, that is the
			# line.
			# (Not between the small openings of a whoop cube: its bars and posts are more than the openings' frames
			# and the turn would cut through them - the way-round point below keeps to the outside.)
			var round_pts: PackedVector3Array = PackedVector3Array()
			if b_half >= 0.45 and Vector2(d.x, d.z).length() > 3.0 * b_half:
				round_pts = _dubins_leg(pa, flat_dir, pb, db_flat, 0.08, r)
			if round_pts.size() > 2 and _path_turn(round_pts, pb) <= flat_dir.angle_to(db_flat) + deg_to_rad(200.0) \
					and not _cuts_frame(round_pts, pb, db_flat, b_half, true) \
					and not _cuts_frame(round_pts, pa, flat_dir, (a.get("half", Vector2(r * 0.6, r * 0.6)) as Vector2).x, false) \
					and not _hits_frame(round_pts, _frames_now):
				return [{"pos": pa, "dir": da, "arc": round_pts}]
			var lat: Vector3 = Vector3(-db_flat.z, 0.0, db_flat.x)
			var lean_a: float = Vector3(pa.x - pb.x, 0.0, pa.z - pb.z).dot(lat)
			var pick: float = flat_dir.dot(lat)
			if absf(pick) < 0.3:
				pick = -lean_a
			var e_side: Vector3 = lat * signf(pick if pick != 0.0 else 1.0)
			var edge: Vector3 = pb + e_side * (b_half + maxf(tight, 0.5))
			edge.y = mid.y
			var round_ways: Array = []
			var stub_len: float = clampf(r * 0.65, 0.2, 2.2)
			if bool(a.get("cp", false)) and (edge - pa).dot(da) < (edge - pa).length() * 0.5 and (edge - pa).length() > stub_len * 2.2:
				round_ways.append({"pos": pa + da * stub_len, "dir": da})
			round_ways.append({"pos": edge, "dir": -db_flat})
			return round_ways
		# Across and just behind, flown away from our side: a tight flat U-turn on out of this gate, back down
		# between the two, then the plain curve turns into it (instead of hooking round inside this opening).
		if ahead < 0.0 and side_len > 0.5 and Vector2(d.x, d.z).length() < 2.5 * r and db_flat.dot(side / side_len) > 0.5:
			var lat_u: Vector3 = side / side_len
			var apex: Vector3 = pa + flat_dir * maxf(tight, 0.6) + lat_u * clampf(side_len * 0.3, 0.3, tight)
			apex.y = mid.y
			return [{"pos": apex, "dir": lat_u}]
	return []


# The same steep (dive / climb) opening flown again from where the line leaves it. Swung out to the side the track's
# middle lies on (or along the opening's width when there is no middle to go by), kept off the floor and roof.
func _steep_again(a: Dictionary, pa: Vector3, pb: Vector3, da: Vector3, db: Vector3, r: float, floor_y: float, ceiling_y: float, centre: Vector3) -> Array:
	var tight: float = r * 0.55
	var lateral: Vector3 = Vector3(centre.x - pa.x, 0.0, centre.z - pa.z)
	if lateral.length() < 0.3 * r:
		lateral = Vector3.RIGHT
		var xf: Variant = a.get("xf")
		if xf is Transform3D:
			var wx: Vector3 = (xf as Transform3D).basis.x
			if Vector2(wx.x, wx.z).length() > 0.3:
				lateral = Vector3(wx.x, 0.0, wx.z)
	lateral = lateral.normalized()
	# Room along the way out of the opening (below a dive, above a climb).
	var room: float = INF
	if da.y < -0.3 and floor_y > -INF:
		room = (pa.y - (floor_y + maxf(r * 0.35, 0.3))) / -da.y
	elif da.y > 0.3 and ceiling_y < INF:
		room = ((ceiling_y - maxf(r * 0.3, 0.25)) - pa.y) / da.y
	var depth: float = clampf(room, maxf(0.15 * r, 0.05), tight)
	if da.dot(db) > 0.0:
		# Flown the same way: an orbit out of it, round to the side and back in from the other side.
		return _ellipse_ways(pa, pb, da, lateral, depth, maxf(tight * 0.8, depth))
	# Flown back the other way: on a little past it and a turn round to the side, back up (or down) into it.
	var reach: float = clampf(room, maxf(0.15 * r, 0.05), r * 0.9)
	# (Swung the other way out of the other pass - the way a level opening flown back and forth turns - so the two
	# turns make an S through the opening, not two hairpins on one side.)
	var lat_b: Vector3 = lateral * (1.0 if da.y <= 0.0 else -1.0)
	return [{"pos": (pa + pb) * 0.5 + da * reach + lat_b * r * 0.45, "dir": lat_b}]


# Turning of a stretch of line in the top view (radians, every bend counted), on to its end point.
static func _path_turn(pts: PackedVector3Array, end: Vector3) -> float:
	var all: PackedVector3Array = pts.duplicate()
	all.append(end)
	var total: float = 0.0
	var prev: Vector2 = Vector2.ZERO
	for i: int in range(1, all.size()):
		var seg: Vector2 = Vector2(all[i].x - all[i - 1].x, all[i].z - all[i - 1].z)
		if seg.length() < 1e-4:
			continue
		if prev != Vector2.ZERO:
			total += absf(prev.angle_to(seg))
		prev = seg
	return total


# Does a stretch of line cross the upright plane of an opening (centre, flat normal, half width) within its frame's
# width plus room, away from the opening's centre itself (where the stretch starts or ends)?
static func _cuts_frame(pts: PackedVector3Array, centre: Vector3, normal: Vector3, half: float, _target: bool) -> bool:
	var n_flat: Vector2 = Vector2(normal.x, normal.z).normalized()
	var lat: Vector2 = Vector2(-n_flat.y, n_flat.x)
	for i: int in range(1, pts.size()):
		var p0: Vector2 = Vector2(pts[i - 1].x - centre.x, pts[i - 1].z - centre.z)
		var p1: Vector2 = Vector2(pts[i].x - centre.x, pts[i].z - centre.z)
		if p0.length() < 0.3 or p1.length() < 0.3:
			continue
		var u0: float = p0.dot(n_flat)
		var u1: float = p1.dot(n_flat)
		if (u0 > 0.0) == (u1 > 0.0) or absf(u0 - u1) < 1e-6:
			continue
		var t: float = u0 / (u0 - u1)
		if absf(p0.lerp(p1, t).dot(lat)) < half + 0.35:
			return true
	return false


# A full orbit from pa round to pb (both flown along fwd): forward semi-axis a_fwd, the other a_side along side_axis
# (up for a loop over, down for one under, sideways and leaning for an orbit beside a stack). The centre drifts from
# one opening to the other, easing in and out so the orbit leaves and enters each opening straight.
func _ellipse_ways(pa: Vector3, pb: Vector3, fwd: Vector3, side_axis: Vector3, a_fwd: float, a_side: float) -> Array:
	var pts: PackedVector3Array = PackedVector3Array()
	var count: int = maxi(int(ceil(TAU * maxf(a_fwd, a_side) / 0.06)), 32)
	for i: int in count:
		var t: float = float(i) / float(count)
		var th: float = TAU * t
		var e: float = t * t * (3.0 - 2.0 * t)
		pts.append(pa.lerp(pb, e) + fwd * sin(th) * a_fwd + side_axis * (1.0 - cos(th)) * a_side)
	return [{"pos": pa, "dir": fwd, "arc": pts}, {"pos": pb, "dir": fwd}]


# A full circle from pa round to pb (both flown along fwd), in the plane of fwd and vert; the centre drifts from
# one opening to the other. Returned as an arc way plus its exit.
func _circle_ways(pa: Vector3, pb: Vector3, fwd: Vector3, vert: Vector3, rad: float, turns: float) -> Array:
	var pts: PackedVector3Array = PackedVector3Array()
	var count: int = maxi(int(ceil(TAU * rad * turns / 0.08)), 24)
	for i: int in count:
		var t: float = float(i) / float(count)
		var th: float = TAU * turns * t
		# The drift eases in and out, so the loop leaves and enters each opening straight.
		var e: float = t * t * (3.0 - 2.0 * t)
		pts.append(pa.lerp(pb, e) + fwd * sin(th) * rad + vert * (1.0 - cos(th)) * rad)
	return [{"pos": pa, "dir": fwd, "arc": pts}, {"pos": pb, "dir": fwd}]


# ---------------------------------------------------------------------------------------------------- smoothing
# Owner 2026-12-16: "every guide line should be smooth from end to end". The pieces (curves between gates, arcs
# round flags, loops) meet with small corners; and a line that passes close beside a gate can clip its leg or banner.
# So the finished lap is resampled evenly, relaxed (each point pulled towards the middle of its neighbours) with the
# gate crossings held near where they are (each may drift a fifth of its opening, so the curve through it stays round),
# then pushed clear of every frame it crosses outside an opening and of every flag pole, and relaxed again. Last, any
# corner left (sharper than 25 degrees within a tenth of the drone's size) is rounded off locally.
# cp_index is updated to the new samples; cp_info[i] = [crossing direction, half size of the opening, (the opening's
# normal, its centre)].
func _smooth_lap(cp_index: Array, cp_info: Array, hint: float, floor_y: float, frames: Array, vias: Array = [], holds: Array = []) -> void:
	var raw: PackedVector3Array = loop_points
	var n_raw: int = raw.size()
	if n_raw < 4:
		return
	var raw_s: PackedFloat32Array = PackedFloat32Array()
	raw_s.resize(n_raw)
	var total: float = 0.0
	for i: int in n_raw:
		if i > 0:
			total += raw[i].distance_to(raw[i - 1])
		raw_s[i] = total
	if total < 1.0:
		return
	var ds: float = clampf(hint * 0.05, 0.03, 0.15)
	var count: int = maxi(int(ceil(total / ds)), 8)
	ds = total / float(count)
	var pts: PackedVector3Array = PackedVector3Array()
	pts.resize(count)
	var j: int = 0
	for i: int in count:
		var s: float = ds * float(i)
		while j < n_raw - 2 and raw_s[j + 1] < s:
			j += 1
		var span: float = raw_s[j + 1] - raw_s[j]
		var t: float = 0.0 if span <= 1e-6 else (s - raw_s[j]) / span
		pts[i] = raw[j].lerp(raw[j + 1], clampf(t, 0.0, 1.0))
	# Each gate crossing and one sample either side of it (its direction) stay within a fifth of the opening of
	# where the line was planned to cross.
	var pinned: PackedByteArray = PackedByteArray()
	pinned.resize(count)
	var pins: Dictionary = {}
	var new_cp: Array = []
	var cp_straight: Array = []
	for c: int in cp_index.size():
		var k: int = int(round(raw_s[clampi(int(cp_index[c]), 0, n_raw - 1)] / ds)) % count
		new_cp.append(k)
		var info: Array = cp_info[c] if c < cp_info.size() else [Vector3.ZERO, Vector2(0.75, 0.75)]
		var half: Vector2 = info[1]
		# Through the centre of the opening (owner 2026-12-17), give or take a centimetre or two of smoothing.
		# The crossing itself is held within 15 % of the half opening (11 cm on a 1.5 m gate, 4 cm on a whoop gate;
		# 6 mm off centre on average over all 54 tracks); tighter leaves kinks where a flag turn starts right at a gate.
		var tol: float = minf(half.x, half.y) * TOL_C
		var tol_dir: float = minf(half.x, half.y) * 0.2
		var centre_pt: Vector3 = pts[k]
		var dir: Vector3 = (info[0] as Vector3).normalized()
		# Owner 2026-12-19 ("don't follow race order"): the line flies straight through the opening for a quarter of
		# its size either side (a whoop line used to turn 5 cm before a gate beside the one just flown and run along
		# it, never through it).
		var straight: int = maxi(1, int(round(minf(half.x, half.y) * STRAIGHT_F / ds)))
		for o: int in range(-straight, straight + 1):
			var kk: int = posmod(k + o, count)
			pinned[kk] = 1
			# Held tight in the opening, looser towards the ends so the turn after it can begin smoothly.
			var f: float = absf(float(o)) / float(straight)
			pins[kk] = [centre_pt + dir * ds * float(o), tol if o == 0 else tol_dir * (1.0 + STRAIGHT_TAPER * f * f)]
		cp_straight.append(straight)
	# Shaping points from the editor: the line goes through them, give or take a few centimetres (a hairpin point:
	# held loosely, the line rounds it).
	var via_tol: float = clampf(hint * 0.03, 0.02, 0.08)
	var loose_tol: float = clampf(hint * 0.08, 0.05, 0.3)
	var held_vias: Array = []
	for v: Variant in vias:
		var kv: int = int(round(raw_s[clampi(int(v[0]), 0, n_raw - 1)] / ds)) % count
		if not pins.has(kv):
			var sharp: bool = v.size() > 2 and bool(v[2])
			pins[kv] = [v[1], loose_tol if sharp else via_tol]
			if not sharp:
				held_vias.append(kv)
	# Line QA r4 2026-12-21: an asked 360 round a flag (orbit) keeps the circle _arc laid, give or take a few
	# centimetres: 90 rounds of smoothing drew a small orbit (IO 2026 Main Stage flag 19, laid 0.34 m clear of a row of
	# gates) sideways until it skimmed the next gate's opening. Its first and last fifth stay free, to join the legs.
	var hold_tol: float = clampf(hint * 0.03, 0.03, 0.1)
	for hd: Variant in holds:
		var h0: float = raw_s[clampi(int(hd[0]), 0, n_raw - 1)]
		var h1: float = raw_s[clampi(int(hd[1]), 0, n_raw - 1)]
		var span_h: float = h1 - h0
		if span_h < ds * 6.0:
			continue
		var k0: int = int(ceil((h0 + span_h * 0.2) / ds))
		var k1: int = int(floor((h1 - span_h * 0.2) / ds))
		for kh: int in range(k0, k1 + 1):
			var kk2: int = posmod(kh, count)
			if not pins.has(kk2):
				pins[kk2] = [pts[kk2], hold_tol]
	_relax(pts, pinned, 90, pins)
	for round_i: int in 4:
		var hit_frames: bool = _clear_obstacles(pts, pinned, frames, ds, floor_y, hint)
		var hit_openings: bool = _clear_openings(pts, pinned, frames, ds, hint)
		if not hit_frames and not hit_openings:
			break
		_relax(pts, pinned, 20, pins)
	# Last rounding: only the crossing points themselves stay held, so a corner right at a gate can round too.
	var centres: Dictionary = {}
	for ci: int in new_cp.size():
		var k: int = int(new_cp[ci])
		var keep_n: int = maxi(1, int(ceil(float(cp_straight[ci]) * STRAIGHT_KEEP)))
		for o2: int in range(-keep_n, keep_n + 1):
			var k2: int = posmod(k + o2, count)
			if pins.has(k2):
				centres[k2] = pins[k2]
	# Shaping points stay held too: rounding must not pull the line off the points the track maker placed.
	# (Shaping points within the loose tolerance: a corner the points themselves draw, like a hairpin next to one,
	# can still round.)
	for k: Variant in held_vias:
		centres[k] = [pins[k][0], loose_tol]
	# Line QA r4 2026-12-21: corners are looked for over a tenth of the scale (the span QA and a pilot feel; 69 -> 17
	# kinks over the 141 lines). Over that span the rounding can also shrink a small loop next to a gate into a cusp
	# (JDL 2025 Kamogata slot 17: a 101 degree kink): both spans are tried and the one leaving fewer, milder kinks kept.
	# (Line QA r4 2026-12-22: and each with the samples evened out along the line as it rounds - see _round_corners -
	# the kinks measured along the line, as QA measures them.)
	var base_pts: PackedVector3Array = pts.duplicate()
	_finish_round(pts, centres, pinned, frames, ds, floor_y, hint, true)
	var best_lost: int = _lost_passes(pts, new_cp, cp_info, cp_straight, hint)
	var best_kink: float = _kink_score(pts, hint, ds)
	for mode: Array in [[false, false], [true, true], [false, true]]:
		# (The evened-out roundings only where kinks or lost passes are left: they cost time.)
		if bool(mode[1]) and best_kink <= 0.25 and best_lost == 0:
			break
		var cand: PackedVector3Array = base_pts.duplicate()
		_finish_round(cand, centres, pinned, frames, ds, floor_y, hint, bool(mode[0]), bool(mode[1]))
		# (A rounding that leaves a gate's crossing touching its plane instead of passing through it - RaceGOW 5 Track
		# 4's second pass of its stacked gate - loses: the gates come first.)
		var lost_c: int = _lost_passes(cand, new_cp, cp_info, cp_straight, hint)
		var kink_c: float = _kink_score(cand, hint, ds)
		if lost_c < best_lost or (lost_c == best_lost and kink_c < best_kink - 0.25):
			pts = cand
			best_lost = lost_c
			best_kink = kink_c
	_floor_guard(pts, new_cp, floor_y, hint, ds)
	for guard_i: int in 3:
		if not _pole_guard(pts, new_cp, frames, hint, ds):
			break
	# Builder r5 2026-12-22 (line QA r5 defect 4: RaceGOW 6 Track 3 seed 416 - every rounding tried lost gates 2 and 12,
	# lost already in the relaxing before them, so picking the rounding that loses fewest could not bring them back):
	# the line flies through every opening it is laid through, whatever the smoothing did.
	_restore_passes(pts, new_cp, cp_info, cp_straight, hint, ds)
	loop_points = pts
	loop_points.append(pts[0])
	cp_index.clear()
	cp_index.append_array(new_cp)
	_cp_straight = cp_straight.duplicate()
	_cp_info = cp_info.duplicate()
	_ds = ds


# How far a point may be pushed along d3 (flat) off a pole when it wants short: the gate openings near keep the
# drone's size and some air off their planes (see _pole_guard).
static func _gate_share(short: float, p: Vector3, d3: Vector3, gates_near: Array, dr: float, room_add: float) -> float:
	for g: Variant in gates_near:
		var inv: Transform3D = (g["xf"] as Transform3D).affine_inverse()
		var gb: AABB = g["box"]
		var q: Vector3 = inv * p
		var dz: float = (inv.basis * d3).z
		if q.x < gb.position.x - 0.2 or q.x > gb.end.x + 0.2 or q.y < gb.position.y - 0.2 or q.y > gb.end.y + 0.2:
			continue
		if absf(dz) < 1e-3 or q.z * dz >= 0.0:
			continue
		var avail: float = (absf(q.z) - (dr + 0.09)) / absf(dz)
		if short <= avail:
			continue
		var flag_min: float = short - (room_add - dr - 0.02)
		if flag_min <= avail:
			short = maxf(avail, 0.0)
			continue
		var avail2: float = avail + 0.06 / absf(dz)
		short = maxf(minf(flag_min, maxf(avail2, (flag_min + avail2) * 0.5)), 0.0)
	return short


# How a flag's footprint is cleared on one pass by it (the run of samples from `from` that lie within `clear` of its
# middle): [last sample of the run, true = off the cloth's free edge]. Straight away from the footprint's middle, except
# where the line cuts the cloth of a flag passed in the race order between its pole and its middle: 2026-12-23, with the
# wider trade-size cloths such a line was pushed round the pole's wrong side (JDL Kamogata, first flag).
static func _flag_run(pts: PackedVector3Array, f: Dictionary, from: int, clear: float) -> Array:
	var out: Vector2 = f.get("out", Vector2.ZERO)
	if out == Vector2.ZERO:
		return [pts.size(), false]
	var c: Vector3 = f["centre"]
	var pole: Vector3 = f["pole"]
	var lowest: float = -Vector2(c.x - pole.x, c.z - pole.z).length() - 0.2
	var across: Vector2 = out.orthogonal()
	var cuts: bool = false
	var last: Vector2 = Vector2.ZERO
	var k: int = from
	while k < pts.size():
		var flat: Vector2 = Vector2(pts[k].x - c.x, pts[k].z - c.z)
		if flat.length() >= clear:
			break
		var at: Vector2 = Vector2(flat.dot(out), flat.dot(across))
		if k > from and (at.y > 0.0) != (last.y > 0.0):
			var along: float = lerpf(last.x, at.x, last.y / (last.y - at.y))
			cuts = cuts or (along < 0.0 and along > lowest)
		last = at
		k += 1
	return [k - 1, cuts]


# The push that takes a point (`flat` from the footprint's middle) out of the circle `clear` round it.
static func _off_flag(f: Dictionary, flat: Vector2, clear: float, free_edge: bool) -> Vector2:
	if free_edge:
		var out: Vector2 = f["out"]
		var side: float = flat.dot(out.orthogonal())
		return out * (sqrt(maxf(clear * clear - side * side, 0.0)) - flat.dot(out))
	return (flat.normalized() if flat.length() > 1e-3 else Vector2(1.0, 0.0)) * (clear - flat.length())


# AI pilot audit 2026-12-19 (a drone flying the line touched whoop-room flags): no point of the line comes nearer a
# flag or pole's footprint (pole and cloth) than the drone's own size and a little air. Pushed out sideways by a
# smooth bump half a scale length wide, faded out into each gate crossing like the floor guard. True when it moved.
static func _pole_guard(pts: PackedVector3Array, cps: Array, frames: Array, hint: float, ds: float) -> bool:
	var n: int = pts.size()
	if n < 4:
		return false
	var room_add: float = drone_radius(hint) + pole_air(hint)
	var push: PackedVector3Array = PackedVector3Array()
	push.resize(n)
	push.fill(Vector3.ZERO)
	var width: int = maxi(int(ceil(0.5 * hint / ds)), 3)
	var any: bool = false
	var dr: float = drone_radius(hint)
	for f: Variant in frames:
		if not (f is Dictionary) or not (f as Dictionary).has("pole"):
			continue
		var c: Vector3 = f.get("centre", f["pole"])
		var room: float = float(f.get("radius", 0.0)) + room_add
		var top: float = float(f["top"])
		var bottom: float = float(f.get("bottom", -INF))
		var gates_near: Array = _frames_near(c, room + 1.0, frames)
		var run: Array = [-1, false]
		for i: int in n:
			var p: Vector3 = pts[i]
			if p.y > top + 0.1 or p.y < bottom - 0.1:
				continue
			var flat: Vector2 = Vector2(p.x - c.x, p.z - c.z)
			if flat.length() >= room:
				continue
			if i > int(run[0]):
				run = _flag_run(pts, f, i, room)
			var off: Vector2 = _off_flag(f, flat, room, bool(run[1]))
			var short: float = off.length()
			if short <= 0.0:
				continue
			var d2: Vector2 = off / short
			# Line QA r4 2026-12-22 (IO 2026 Main Stage flag 19: its cloth hangs 0.43 m from the plane of gate 17's
			# opening and the orbit passes between them): pushed off a pole towards a gate's opening, the line keeps the
			# drone's size and some air off that plane too (a gate counts when it is crossed). Where both cannot have
			# all their room, the flag gives up its extra air first (it keeps the drone's size and 2 cm), then the gate
			# its own (down to the drone's size and 3 cm), and past that they share what is left.
			var d3: Vector3 = Vector3(d2.x, 0.0, d2.y)
			short = _gate_share(short, p, d3, gates_near, dr, room_add)
			if short <= 0.0:
				continue
			any = true
			for o: int in range(-width, width + 1):
				var k: int = posmod(i + o, n)
				var w: float = 0.5 + 0.5 * cos(PI * float(o) / float(width + 1))
				var want_l: float = (short + 0.005) * w
				if o != 0 and not gates_near.is_empty():
					want_l = _gate_share(want_l, pts[k], Vector3(d2.x, 0.0, d2.y), gates_near, dr, room_add)
				var want: Vector3 = Vector3(d2.x, 0.0, d2.y) * want_l
				if want.length() > push[k].length():
					push[k] = want
	if not any:
		return false
	var fade: int = maxi(int(ceil(hint / ds)), 3)
	for k2: Variant in cps:
		var c3: int = int(k2)
		if c3 < 0 or c3 >= n:
			continue
		for o2: int in range(-fade, fade + 1):
			var i3: int = posmod(c3 + o2, n)
			var t2: float = absf(float(o2)) / float(fade)
			push[i3] *= t2 * t2 * (3.0 - 2.0 * t2)
	for i: int in n:
		pts[i] += push[i]
	return true


# Line QA 2026-12-21 ("the line must know the map's own colliders"): where a stretch of the line runs into the map
# (the tennis courts' 3 m fence, a wall), it is lifted over it with the drone's size to spare - a smooth climb and drop
# eased out into the gate crossings either side, which stay where they are. Nothing is done where the way over is
# higher than 8 m or under the room's roof (a building: left to the track maker). cps: indices held at 0 lift.
# Returns how many stretches were lifted.
func _map_guard(pts: PackedVector3Array, cps: Array, closed: bool, hint: float, ceiling_y: float) -> int:
	if not map_probe.is_valid():
		return 0
	var n: int = pts.size()
	if n < 4:
		return 0
	var spacing: float = 0.0
	for i: int in range(1, n):
		spacing += pts[i].distance_to(pts[i - 1])
	var ds: float = maxf(spacing / float(n - 1), 1e-3)
	var room: float = drone_radius(hint) + 0.2
	var step_up: float = clampf(hint * 0.08, 0.05, 0.25)
	var held: Array = []
	for c: Variant in cps:
		if int(c) >= 0 and int(c) < n:
			held.append(int(c))
	held.sort()
	# Line QA r2 2026-12-21: the lift was a bump per fence crossing, squeezed to nothing at the nearest gate - a gate a
	# metre from a fence got a vertical V (b09 courts: 81 degrees), crossings a few metres apart made separate humps
	# over flat ground (CDRA 2024/25), and a lifted stretch went through a gate's top bar. Now the lift is one profile
	# over the whole line, from what each fence crossing needs (all rounds together, measured from the line as built):
	#  - each need holds a level stretch either side and eases off at a climb a drone flies (FREE_CLIMB);
	#  - dips between lifts closer than BRIDGE are filled (the pilot stays up between two fences);
	#  - towards a gate crossing the lift fades to nothing on a curve that leaves the gate level for a little way
	#    (the crossing stays square) and climbs no steeper than GATE_CLIMB - where that is not enough a warning says so;
	#  - a lifted stretch that would now cross a gate's frame outside its opening is lifted over that frame too.
	var base: PackedVector3Array = pts.duplicate()
	var base_y: PackedFloat32Array = PackedFloat32Array()
	base_y.resize(n)
	for bi: int in n:
		base_y[bi] = base[bi].y
	var need: PackedFloat32Array = PackedFloat32Array()
	need.resize(n)
	need.fill(0.0)
	var lift: PackedFloat32Array = PackedFloat32Array()
	lift.resize(n)
	lift.fill(0.0)
	# How far (metres along the line) each sample is from the nearest gate crossing.
	var gate_d: PackedFloat32Array = PackedFloat32Array()
	gate_d.resize(n)
	gate_d.fill(INF)
	for hc: int in held:
		gate_d[hc] = 0.0
	for sweep_i: int in (2 if closed else 1):
		for i: int in range(1, n):
			gate_d[i] = minf(gate_d[i], gate_d[i - 1] + ds)
		if closed:
			gate_d[0] = minf(gate_d[0], gate_d[n - 1] + ds)
		for i: int in range(n - 2, -1, -1):
			gate_d[i] = minf(gate_d[i], gate_d[i + 1] + ds)
		if closed:
			gate_d[n - 1] = minf(gate_d[n - 1], gate_d[0] + ds)
	# Line QA r4 2026-12-21 (DIS UTT3 2022 gate 1 stands in the tennis court's fence: the line through it goes through
	# the wire, whatever it does before): a gate whose opening the map itself blocks gets a builder warning.
	if not _blocked_warned:
		for hc2: int in held:
			if hc2 < 1 or hc2 > n - 2:
				continue
			if bool(map_probe.call(pts[hc2 - 1], pts[hc2 + 1])):
				_blocked_warned = true
				warnings.append("a fence or wall of the map stands in a gate's opening: the line cannot fly through it cleanly (move the gate clear of it)")
				break
	var rounds: int = 0
	for round_i: int in 4:
		var any: bool = false
		var segs: int = n if closed else n - 1
		for i: int in segs:
			var j: int = (i + 1) % n
			var a: Vector3 = pts[i]
			var b: Vector3 = pts[j]
			if a.distance_to(b) < 1e-4:
				continue
			var extra: float = 0.0
			if bool(map_probe.call(a, b)):
				# A gate standing in the fence itself (its opening in the wire): the line has to go through there and
				# lifting round it only pulls the line out of the opening.
				if minf(gate_d[i], gate_d[j]) < 0.4:
					continue
				var up: float = 0.0
				var ok: bool = false
				while up < 8.0:
					up += step_up
					if not bool(map_probe.call(a + Vector3.UP * up, b + Vector3.UP * up)):
						ok = true
						break
				if not ok or maxf(a.y, b.y) + up + room > ceiling_y - drone_radius(hint):
					continue
				extra = up + room
			elif maxf(lift[i], lift[j]) > 0.01:
				extra = _frame_lift(a, b, base[i], base[j], room)
				# Over the fence, but only just (the climb towards a gate close by took the rest of the room): a little
				# higher while the fence is still within the drone's clearance under the line.
				# (Line QA r4 2026-12-22: the run-up into CDRA 2024/25's gate 0, 0.83 m behind a 3 m fence, crossed it
				# 0.11 m over the wire: there the rounding of the profile cuts the narrow top down. The run-up keeps the
				# full room, at least 0.3 m, and is raised by twice what it lacks - the clearance found by probing lower
				# in small steps - since the rounding takes about half of it off again.)
				var under_h: float = clampf(0.25 * hint / 3.0, 0.08, 0.25) if closed else maxf(room, 0.3) + 0.05
				var under: Vector3 = Vector3.UP * under_h
				if extra <= 0.0 and bool(map_probe.call(a - under, b - under)) and bool(map_probe.call(base[i], base[j])):
					if closed:
						extra = under.y + step_up
					else:
						var have: float = 0.0
						var h: float = under_h - step_up * 0.5
						while h > 0.0:
							if not bool(map_probe.call(a - Vector3.UP * h, b - Vector3.UP * h)):
								have = h
								break
							h -= step_up * 0.5
						extra = 2.0 * (under_h - have) + step_up * 0.5
			if extra <= 0.0:
				continue
			for k: int in [i, j]:
				var want: float = lift[k] + extra
				if want > need[k] + 0.01:
					need[k] = want
					any = true
		if not any:
			break
		rounds += 1
		# A gate right against the fence leaves no room for that climb: then a little steeper at a time (still
		# smooth), rather than through the fence.
		for steep_deg: float in [GATE_CLIMB, (GATE_CLIMB + GATE_CLIMB_TIGHT) * 0.5, GATE_CLIMB_TIGHT]:
			_lift_profile(need, lift, gate_d, held, closed, ds, room, hint, steep_deg, base_y)
			var short: bool = false
			for k1: int in n:
				if need[k1] > lift[k1] + 0.05:
					short = true
					break
			if not short:
				break
		for k2: int in n:
			pts[k2] = base[k2] + Vector3.UP * lift[k2]
	if rounds > 0 and not _fence_warned:
		for k3: int in n:
			if need[k3] > lift[k3] + 0.05:
				_fence_warned = true
				warnings.append("a gate sits right against a fence or wall of the map: the line climbs over it steeply there")
				break
	return rounds


const FREE_CLIMB: float = 35.0          # degrees: the lift's climb and drop away from gates
const GATE_CLIMB: float = 55.0          # degrees: the steepest climb out of (or drop into) a gate next to a fence
const GATE_CLIMB_TIGHT: float = 78.0    # degrees: ... where the fence stands so close that 55 cannot clear it
const BRIDGE: float = 4.0               # scale lengths (8 m at least): dips between two lifts closer than this are filled
# Line QA r4 2026-12-21 (CDRA 2024/25: four separate 2 m humps over fences 15-21 m apart, and a 1.9 m notch between a
# fence lift and the line's own climb): within one gate-to-gate stretch, a dip in the line's HEIGHT (not only in the
# lift) next to a lift is filled up to the lower of the two sides, over up to BRIDGE_FLY scale lengths (24 m at least).
const BRIDGE_FLY: float = 8.0
const BRIDGE_FLY_MIN: float = 24.0


# The fence guard's lift along the line from the needs (see _map_guard): written into `lift`. Nothing carries across a
# gate crossing (each stretch between two crossings is lifted on its own). steep: the gate climb allowed (degrees).
func _lift_profile(need: PackedFloat32Array, lift: PackedFloat32Array, gate_d: PackedFloat32Array, held: Array, closed: bool, ds: float, room: float, hint: float, steep_deg: float, base_y: PackedFloat32Array = PackedFloat32Array()) -> void:
	var n: int = need.size()
	# Stretch id of every sample: which gate-to-gate stretch it lies on (crossings belong to none).
	var seg: PackedInt32Array = PackedInt32Array()
	seg.resize(n)
	var cur: int = 0
	var is_held: Dictionary = {}
	for h: Variant in held:
		is_held[int(h)] = true
	for i: int in n:
		if is_held.has(i):
			cur += 1
			seg[i] = -1
		else:
			seg[i] = cur
	if closed and not held.is_empty():
		# The stretch before the first crossing is the same as the one after the last.
		for i: int in n:
			if seg[i] == -1:
				break
			seg[i] = cur
	var plat: int = maxi(int(ceil(room * 2.0 / ds)), 2)
	var drop: float = tan(deg_to_rad(FREE_CLIMB)) * ds
	var env: PackedFloat32Array = _max_filter(need, plat, closed, seg)
	# Fill the dips between lifts that stand close together (a morphological closing).
	var half: int = maxi(int(ceil(maxf(BRIDGE * hint, 8.0) * 0.5 / ds)), 1)
	env = _min_filter(_max_filter(env, half, closed, seg), half, closed, seg)
	if base_y.size() == n:
		env = _fill_height(env, base_y, maxi(int(ceil(maxf(BRIDGE_FLY * hint, BRIDGE_FLY_MIN) / ds)), 1), closed, seg)
	# Slopes: never falling faster than the free climb.
	for sweep_i: int in (2 if closed else 1):
		for i: int in range(1, n):
			if seg[i] >= 0 and seg[i] == seg[i - 1]:
				env[i] = maxf(env[i], env[i - 1] - drop)
		if closed and seg[0] >= 0 and seg[0] == seg[n - 1]:
			env[0] = maxf(env[0], env[n - 1] - drop)
		for i: int in range(n - 2, -1, -1):
			if seg[i] >= 0 and seg[i] == seg[i + 1]:
				env[i] = maxf(env[i], env[i + 1] - drop)
		if closed and seg[n - 1] >= 0 and seg[n - 1] == seg[0]:
			env[n - 1] = maxf(env[n - 1], env[0] - drop)
	# Towards a gate: level for a little way, then a smooth climb no steeper than steep_deg.
	var tight: bool = steep_deg > GATE_CLIMB + 1.0
	var hold: float = clampf(hint * 0.1, 0.1, 0.3) * (0.5 if tight else 1.0)
	var ease: float = clampf(hint * 0.2, 0.2, 0.6)
	var steep: float = tan(deg_to_rad(steep_deg))
	var cap: PackedFloat32Array = PackedFloat32Array()
	cap.resize(n)
	for i: int in n:
		var d: float = gate_d[i] - hold
		var c: float = 0.0
		if d > 0.0:
			c = steep * d * d / (2.0 * ease) if d < ease else steep * (d - ease * 0.5)
		cap[i] = c
		env[i] = minf(env[i], c)
	# Round every corner left (level stretches meeting slopes, the gate climb meeting the lift).
	var tmp: PackedFloat32Array = env.duplicate()
	var passes: int = clampi(int(ceil(1.5 / ds)), 2, 200)
	for p_i: int in passes:
		for i: int in n:
			var lo: int = posmod(i - 1, n) if closed else maxi(i - 1, 0)
			var hi: int = (i + 1) % n if closed else mini(i + 1, n - 1)
			tmp[i] = env[lo] * 0.25 + env[i] * 0.5 + env[hi] * 0.25
		for i: int in n:
			env[i] = minf(tmp[i], cap[i])
	for i: int in n:
		lift[i] = env[i]


# The lift raised so the line's height (base_y + lift) has no dip narrower than `span` samples next to a lift: each
# sample comes up to the lower of the highest heights either side of it within its stretch, where one of those sides
# is a lifted sample. Dips with no lift either side (the track's own dives) are left alone.
static func _fill_height(env: PackedFloat32Array, base_y: PackedFloat32Array, span: int, closed: bool, seg: PackedInt32Array) -> PackedFloat32Array:
	var n: int = env.size()
	var out: PackedFloat32Array = env.duplicate()
	var any: bool = false
	for i: int in n:
		if env[i] > 0.01:
			any = true
			break
	if not any:
		return out
	# Walk order: a closed lap starts at a gate crossing, so no stretch wraps round the end.
	var start: int = 0
	if closed:
		for i: int in n:
			if seg[i] < 0:
				start = i
				break
	var order: PackedInt32Array = PackedInt32Array()
	order.resize(n)
	for j: int in n:
		order[j] = (start + j) % n
	var h: PackedFloat32Array = PackedFloat32Array()
	h.resize(n)
	for j: int in n:
		h[j] = base_y[order[j]] + env[order[j]]
	# best[side][j]: highest height within span samples on that side (same stretch); lifted[side][j]: a lift there.
	var best: Array = [PackedFloat32Array(), PackedFloat32Array()]
	var lifted: Array = [PackedByteArray(), PackedByteArray()]
	for side: int in 2:
		var b: PackedFloat32Array = best[side]
		b.resize(n)
		var l: PackedByteArray = lifted[side]
		l.resize(n)
		var dq: PackedInt32Array = PackedInt32Array()
		dq.resize(n)
		var head: int = 0
		var tail: int = 0
		var last_lift: int = -1
		var cur_seg: int = -2
		for t: int in n:
			var j: int = t if side == 0 else n - 1 - t
			var sj: int = seg[order[j]]
			if sj != cur_seg:
				head = 0
				tail = 0
				last_lift = -1
				cur_seg = sj
			while head < tail and absi(dq[head] - j) > span:
				head += 1
			b[j] = h[dq[head]] if head < tail else -INF
			l[j] = 1 if last_lift >= 0 and absi(last_lift - j) <= span else 0
			if sj < 0:
				continue
			while head < tail and h[dq[tail - 1]] <= h[j]:
				tail -= 1
			dq[tail] = j
			tail += 1
			if env[order[j]] > 0.01:
				last_lift = j
		best[side] = b
		lifted[side] = l
	for j: int in n:
		var i: int = order[j]
		if seg[i] < 0 or (lifted[0][j] == 0 and lifted[1][j] == 0):
			continue
		var top: float = minf(best[0][j], best[1][j])
		if top > base_y[i] + out[i]:
			out[i] = top - base_y[i]
	return out


static func _max_filter(v: PackedFloat32Array, half: int, closed: bool, seg: PackedInt32Array) -> PackedFloat32Array:
	var n: int = v.size()
	var out: PackedFloat32Array = v.duplicate()
	for i: int in n:
		if v[i] <= 0.0 or seg[i] < 0:
			continue
		for dir: int in [-1, 1]:
			for o: int in range(1, half + 1):
				var k: int = i + o * dir
				if closed:
					k = posmod(k, n)
				elif k < 0 or k >= n:
					break
				if seg[k] != seg[i]:
					break
				out[k] = maxf(out[k], v[i])
	return out


static func _min_filter(v: PackedFloat32Array, half: int, closed: bool, seg: PackedInt32Array) -> PackedFloat32Array:
	var n: int = v.size()
	var out: PackedFloat32Array = v.duplicate()
	for i: int in n:
		if v[i] <= 0.0:
			continue
		var m: float = v[i]
		for dir: int in [-1, 1]:
			for o: int in range(1, half + 1):
				var k: int = i + o * dir
				if closed:
					k = posmod(k, n)
				elif k < 0 or k >= n:
					break
				# (Past a gate crossing or the end: nothing there narrows the lift - the dilation stopped there too.)
				if seg[k] != seg[i]:
					break
				m = minf(m, v[k])
				if m <= 0.0:
					break
			if m <= 0.0:
				break
		out[i] = m
	return out


# How much more a lifted segment (a, b; as built: a0, b0) must rise to pass over a gate frame it now crosses outside
# the opening, where the line as built did not (0 when it is clear).
func _frame_lift(a: Vector3, b: Vector3, a0: Vector3, b0: Vector3, room: float) -> float:
	var extra: float = 0.0
	for f: Variant in _frames_now:
		var fd: Dictionary = f
		if fd.has("pole"):
			continue
		var xf: Transform3D = fd["xf"]
		var hit: float = _frame_hit_y(xf.affine_inverse(), fd["box"], fd["holes"], a, b)
		if is_nan(hit) or not is_nan(_frame_hit_y(xf.affine_inverse(), fd["box"], fd["holes"], a0, b0)):
			continue
		var box: AABB = fd["box"]
		extra = maxf(extra, (box.end.y - hit) * absf(xf.basis.y.y) + room)
	return extra


# Where (local height) the segment crosses the frame's plane on its solid part or close outside it; NAN when not.
static func _frame_hit_y(inv: Transform3D, box: AABB, holes: Array, a: Vector3, b: Vector3) -> float:
	var la: Vector3 = inv * a
	var lb: Vector3 = inv * b
	if (la.z > 0.0) == (lb.z > 0.0) or absf(la.z - lb.z) < 1e-6:
		return NAN
	var t: float = la.z / (la.z - lb.z)
	var x: float = lerpf(la.x, lb.x, t)
	var y: float = lerpf(la.y, lb.y, t)
	if x < box.position.x - 0.25 or x > box.end.x + 0.25 or y < box.position.y - 0.05 or y > box.end.y + 0.25:
		return NAN
	for h: Variant in holes:
		var hh: Array = h
		if absf(x - float(hh[0])) <= float(hh[2]) - 0.12 and absf(y - float(hh[1])) <= float(hh[3]) - 0.12:
			return NAN
	return y


# Owner 2026-12-19 ("some are into the ground"): no stretch of the line flies lower than half of min_fly over the
# floor (flag turns and shaping points already sit at min_fly); only into and out of an opening that is itself lower
# does it come down, easing over two scale lengths either side. A dip is lifted by a smooth bump (cosine, a scale
# length wide), not cut flat, so loops that come near the floor keep their round shape.
static func _floor_guard(pts: PackedVector3Array, cps: Array, floor_y: float, hint: float, ds: float) -> void:
	if is_inf(floor_y) or pts.is_empty():
		return
	var n: int = pts.size()
	var want: float = floor_y + min_fly(hint) * 0.5
	var allowed: PackedFloat32Array = PackedFloat32Array()
	allowed.resize(n)
	allowed.fill(want)
	var ramp: int = maxi(int(ceil(hint * 2.0 / ds)), 4)
	for k: Variant in cps:
		var c: int = int(k)
		if c < 0 or c >= n or pts[c].y >= want:
			continue
		for o: int in range(-ramp, ramp + 1):
			var i: int = posmod(c + o, n)
			var t: float = absf(float(o)) / float(ramp)
			allowed[i] = minf(allowed[i], lerpf(pts[c].y, want, t * t * (3.0 - 2.0 * t)))
	var short: Array = []
	for i: int in n:
		var d: float = allowed[i] - pts[i].y
		if d > 0.0:
			short.append([i, d])
	if short.is_empty():
		return
	var width: int = maxi(int(ceil(hint / ds)), 3)
	var lift: PackedFloat32Array = PackedFloat32Array()
	lift.resize(n)
	lift.fill(0.0)
	for sd: Array in short:
		var c2: int = int(sd[0])
		var d2: float = float(sd[1])
		for o: int in range(-width, width + 1):
			var i2: int = posmod(c2 + o, n)
			var w: float = 0.5 + 0.5 * cos(PI * float(o) / float(width + 1))
			lift[i2] = maxf(lift[i2], d2 * w)
	# Gate crossings stay where they are: the lift fades out over a scale length into each one.
	for k2: Variant in cps:
		var c3: int = int(k2)
		if c3 < 0 or c3 >= n:
			continue
		for o2: int in range(-width, width + 1):
			var i3: int = posmod(c3 + o2, n)
			var t2: float = absf(float(o2)) / float(width)
			lift[i3] *= t2 * t2 * (3.0 - 2.0 * t2)
	for i: int in n:
		pts[i].y += lift[i]
	# Next to a crossing the lift fades out, so a gate tipped far over near the ground (tilt 75°) still sent the line
	# into the floor right after it: whatever is left under the floor is held just above it (the crossings excepted).
	var low: float = floor_y + 0.1
	var at_cp: Dictionary = {}
	for k3: Variant in cps:
		at_cp[int(k3)] = true
	for i: int in n:
		if pts[i].y < low and not at_cp.has(i):
			pts[i].y = low


# Taubin smoothing (a shrinking pass, then an inflating one): kinks melt away but loops keep their size.
# pins: sample index -> [target, tolerance]: those samples move with the rest but no further than that from target.
static func _relax(pts: PackedVector3Array, pinned: PackedByteArray, iterations: int, pins: Dictionary = {}) -> void:
	var n: int = pts.size()
	if n < 3:
		return
	# (Builder r5 2026-12-22, edit stalls: the same sums as before, without a lookup per sample per step - the samples
	# that move are listed once.)
	var free: PackedInt32Array = PackedInt32Array()
	for i: int in n:
		if not (pinned[i] == 1 and not pins.has(i)):
			free.append(i)
	var tmp: PackedVector3Array = pts.duplicate()
	var pk: PackedInt32Array = PackedInt32Array()
	var pc: PackedVector3Array = PackedVector3Array()
	var pt: PackedFloat64Array = PackedFloat64Array()
	_pack_pins(pins, pk, pc, pt)
	for it: int in iterations * 2:
		var f: float = 0.5 if it % 2 == 0 else -0.53
		for i: int in free:
			tmp[i] = pts[i] + ((pts[(i - 1 + n) % n] + pts[(i + 1) % n]) * 0.5 - pts[i]) * f
		for i: int in free:
			pts[i] = tmp[i]
		_hold_packed(pts, pk, pc, pt)


# The pins as packed arrays (same order, same values) for the inner loops.
static func _pack_pins(pins: Dictionary, pk: PackedInt32Array, pc: PackedVector3Array, pt: PackedFloat64Array) -> void:
	for k: Variant in pins:
		var pin: Array = pins[k]
		pk.append(int(k))
		pc.append(pin[0] as Vector3)
		pt.append(float(pin[1]))


static func _hold_packed(pts: PackedVector3Array, pk: PackedInt32Array, pc: PackedVector3Array, pt: PackedFloat64Array) -> void:
	for j: int in pk.size():
		var i: int = pk[j]
		var off: Vector3 = pts[i] - pc[j]
		var tol: float = pt[j]
		if off.length() > tol:
			pts[i] = pc[j] + off.normalized() * tol


static func _hold_pins(pts: PackedVector3Array, pins: Dictionary) -> void:
	for k: Variant in pins:
		var pin: Array = pins[k]
		var off: Vector3 = pts[int(k)] - (pin[0] as Vector3)
		var tol: float = float(pin[1])
		if off.length() > tol:
			pts[int(k)] = (pin[0] as Vector3) + off.normalized() * tol


# The last rounding of _smooth_lap (see there): round, then clear frames and openings the rounding drew the line back
# onto, and round what that leaves.
static func _finish_round(pts: PackedVector3Array, centres: Dictionary, pinned: PackedByteArray, frames: Array, ds: float, floor_y: float, hint: float, wide: bool, even: bool = false) -> void:
	_round_corners(pts, centres, hint, ds, wide, even)
	for again: int in 3:
		var hit_frames2: bool = _clear_obstacles(pts, pinned, frames, ds, floor_y, hint)
		var hit_openings2: bool = _clear_openings(pts, pinned, frames, ds, hint)
		if not hit_frames2 and not hit_openings2:
			break
		_round_corners(pts, centres, hint, ds, wide, even)


# Gate crossings the line no longer flies through: the point a crossing's straight begins and the one it ends are not
# on the two sides of the crossing's plane, the way it is flown - or (line QA r4 2026-12-22, RaceGOW 6 Track 3 seed 416:
# the wide rounding crossed gate 12's plane 3.7 cm ABOVE its opening) the line crosses that plane outside the opening,
# or within the drone's size (at most a fifth of the opening) of its edge.
static func _lost_passes(pts: PackedVector3Array, cps: Array, cp_info: Array, straight: Array, hint: float = 3.0) -> int:
	var n: int = pts.size()
	var lost: int = 0
	for c: int in cps.size():
		var k: int = int(cps[c])
		if c >= cp_info.size() or (cp_info[c] as Array).size() < 4:
			continue
		var way: Vector3 = cp_info[c][0]
		var normal: Vector3 = cp_info[c][2]
		var at: Vector3 = cp_info[c][3]
		if way.length() < 1e-4 or normal.length() < 1e-4:
			continue
		# The opening's own plane, crossed the way the line flies it.
		var nrm: Vector3 = normal.normalized() * (1.0 if way.dot(normal) >= 0.0 else -1.0)
		var m: int = maxi(int(straight[c]) if c < straight.size() else 1, 1)
		if (pts[posmod(k - m, n)] - at).dot(nrm) >= 0.0 or (pts[posmod(k + m, n)] - at).dot(nrm) <= 0.0:
			lost += 1
			continue
		# Where it crosses: inside the opening, clear of its edge.
		var half: Vector2 = cp_info[c][1]
		var ax: Vector3 = Vector3.ZERO
		var ay: Vector3 = Vector3.ZERO
		if (cp_info[c] as Array).size() > 4 and cp_info[c][4] is Transform3D:
			var b: Basis = (cp_info[c][4] as Transform3D).basis
			ax = b.x.normalized()
			ay = b.y.normalized()
		else:
			var up0: Vector3 = Vector3.UP if absf(nrm.y) < 0.9 else Vector3.FORWARD
			ax = up0.cross(nrm).normalized()
			ay = nrm.cross(ax).normalized()
		var margin: float = minf(drone_radius(hint), 0.2 * minf(half.x, half.y))
		for o: int in range(-m, m):
			var p0: Vector3 = pts[posmod(k + o, n)]
			var p1: Vector3 = pts[posmod(k + o + 1, n)]
			var z0: float = (p0 - at).dot(nrm)
			var z1: float = (p1 - at).dot(nrm)
			if z0 < 0.0 and z1 >= 0.0:
				var q: Vector3 = p0.lerp(p1, z0 / (z0 - z1) if absf(z0 - z1) > 1e-9 else 0.0) - at
				if absf(q.dot(ax)) > half.x - margin or absf(q.dot(ay)) > half.y - margin:
					lost += 1
				break
	return lost


# A gate crossing the line no longer flies through (_lost_passes) is laid again: the straight through the opening the
# way it was planned, eased back into the line either side (never into the next gate's straight). Returns how many.
static func _restore_passes(pts: PackedVector3Array, cps: Array, cp_info: Array, straight: Array, hint: float, ds: float) -> int:
	var n: int = pts.size()
	var fixed: int = 0
	var m_all: int = cps.size()
	if n < 16:
		return 0
	for c: int in m_all:
		if c >= cp_info.size() or c >= straight.size() or (cp_info[c] as Array).size() < 4:
			continue
		if _lost_passes(pts, [cps[c]], [cp_info[c]], [straight[c]], hint) == 0:
			continue
		var k: int = int(cps[c])
		var m: int = maxi(int(straight[c]), 1)
		var at: Vector3 = cp_info[c][3]
		var dir: Vector3 = cp_info[c][0]
		if dir.length() < 1e-4:
			continue
		dir = dir.normalized()
		# Eased in over about 0.6 of the scale, at most half the way to the next gate's (or the last one's) straight.
		var blend: int = maxi(int(ceil(maxf(hint, 0.6) * 0.6 / ds)), 3)
		# (Only where the line really does not fly through the opening, clear of its edge, the way it is flown, round
		# the crossing: a line that comes at the gate round a hairpin - its straight's start past the plane - but still
		# goes through it is left as it is; laying the straight there only put kinks in.)
		if _flown_through(pts, k, m + 2 * blend, cp_info[c], hint):
			continue
		for c2: int in m_all:
			if c2 == c:
				continue
			var gap: int = absi(posmod(int(cps[c2]) - k + n / 2, n) - n / 2)
			var room: int = (gap - m - maxi(int(straight[c2]) if c2 < straight.size() else 1, 1)) / 2
			blend = mini(blend, maxi(room, 0))
		for o: int in range(-(m + blend), m + blend + 1):
			var i: int = posmod(k + o, n)
			var a: int = absi(o)
			var w: float = 1.0 if a <= m else smoothstep(0.0, 1.0, float(m + blend + 1 - a) / float(blend + 1))
			pts[i] = pts[i].lerp(at + dir * ds * float(o), w)
		fixed += 1
	return fixed


# True when the closed line crosses a gate's opening plane the way it is flown, inside the opening and clear of its
# edge by the drone's size (at most a fifth of the opening), within w samples of sample k. info: a cp_info entry.
static func _flown_through(pts: PackedVector3Array, k: int, w: int, info: Array, hint: float) -> bool:
	var n: int = pts.size()
	var way: Vector3 = info[0]
	var normal: Vector3 = info[2]
	var at: Vector3 = info[3]
	var half: Vector2 = info[1]
	if way.length() < 1e-4 or normal.length() < 1e-4:
		return true
	var nrm: Vector3 = normal.normalized() * (1.0 if way.dot(normal) >= 0.0 else -1.0)
	var ax: Vector3
	var ay: Vector3
	if info.size() > 4 and info[4] is Transform3D:
		ax = (info[4] as Transform3D).basis.x.normalized()
		ay = (info[4] as Transform3D).basis.y.normalized()
	else:
		var up0: Vector3 = Vector3.UP if absf(nrm.y) < 0.9 else Vector3.FORWARD
		ax = up0.cross(nrm).normalized()
		ay = nrm.cross(ax).normalized()
	var margin: float = minf(drone_radius(hint), 0.2 * minf(half.x, half.y))
	for o: int in range(-mini(w, n / 2), mini(w, n / 2)):
		var p0: Vector3 = pts[posmod(k + o, n)]
		var p1: Vector3 = pts[posmod(k + o + 1, n)]
		var z0: float = (p0 - at).dot(nrm)
		var z1: float = (p1 - at).dot(nrm)
		if z0 < 0.0 and z1 >= 0.0:
			var q: Vector3 = p0.lerp(p1, z0 / (z0 - z1) if absf(z0 - z1) > 1e-9 else 0.0) - at
			if absf(q.dot(ax)) <= half.x - margin and absf(q.dot(ay)) <= half.y - margin:
				return true
	return false


# Slides each sample of a closed line along the line (along the chord of its neighbours) towards the middle of them,
# a few times: evens out the spacing without changing the shape more than a hair. Held samples stay.
static func _even_out(pts: PackedVector3Array, pins: Dictionary, tmp: PackedVector3Array, free: PackedInt32Array = PackedInt32Array(), use_free: bool = false) -> void:
	var n: int = pts.size()
	if use_free:
		# (Builder r5: the same steps over the listed free samples - the held ones stay as they are.)
		for it: int in 4:
			for i: int in free:
				var a: Vector3 = pts[(i - 1 + n) % n]
				var b: Vector3 = pts[(i + 1) % n]
				var t: Vector3 = b - a
				if t.length_squared() < 1e-12:
					tmp[i] = pts[i]
					continue
				t = t.normalized()
				tmp[i] = pts[i] + t * ((a + b) * 0.5 - pts[i]).dot(t)
			for i: int in free:
				pts[i] = tmp[i]
		return
	for it: int in 4:
		for i: int in n:
			var a: Vector3 = pts[(i - 1 + n) % n]
			var b: Vector3 = pts[(i + 1) % n]
			var t: Vector3 = b - a
			if pins.has(i) or t.length_squared() < 1e-12:
				tmp[i] = pts[i]
				continue
			t = t.normalized()
			tmp[i] = pts[i] + t * ((a + b) * 0.5 - pts[i]).dot(t)
		for i: int in n:
			pts[i] = tmp[i]


# Kinks left on a closed line (turns over 30 degrees within a tenth of the scale either side): one per kink, plus one
# per 20 degrees its worst point turns past 30.
static func _kink_score(pts_in: PackedVector3Array, hint: float, ds_in: float) -> float:
	# Line QA r4 2026-12-22: measured the way QA measures it - on the line resampled evenly every 3 % of the scale (the
	# smoothing bunches samples up in tight turns, and a corner over a few bunched samples looked gentle here).
	var L: float = maxf(hint, 0.6)
	var ds: float = 0.03 * L
	var pts: PackedVector3Array = _even_resample(pts_in, ds)
	var n: int = pts.size()
	if n < 8:
		return 0.0
	var k: int = maxi(int(round(L * 0.1 / ds)), 1)
	var score: float = 0.0
	var worst: float = 0.0
	var inside: bool = false
	for i: int in n + 1:
		if i == n:
			if inside:
				score += 1.0 + (worst - 30.0) / 20.0
			break
		var u: Vector3 = pts[i] - pts[posmod(i - k, n)]
		var w: Vector3 = pts[(i + k) % n] - pts[i]
		var a: float = 0.0
		if u.length_squared() > 1e-10 and w.length_squared() > 1e-10:
			a = rad_to_deg(u.angle_to(w))
		if a > 30.0:
			if not inside:
				worst = 0.0
			inside = true
			worst = maxf(worst, a)
		elif inside:
			score += 1.0 + (worst - 30.0) / 20.0
			inside = false
	return score


# A closed line resampled every ds along it (the closing stretch included; the first point not repeated).
static func _even_resample(pts: PackedVector3Array, ds: float) -> PackedVector3Array:
	var n: int = pts.size()
	var out: PackedVector3Array = PackedVector3Array()
	if n < 2:
		return pts.duplicate()
	var total: float = 0.0
	for i: int in n:
		total += pts[i].distance_to(pts[(i + 1) % n])
	var m: int = maxi(int(round(total / ds)), 4)
	var step: float = total / float(m)
	var j: int = 0
	var acc: float = 0.0
	var seg: float = pts[0].distance_to(pts[1 % n])
	for q: int in m:
		var want: float = step * float(q)
		while acc + seg < want and j < n - 1:
			acc += seg
			j += 1
			seg = pts[j].distance_to(pts[(j + 1) % n])
		out.append(pts[j].lerp(pts[(j + 1) % n], clampf((want - acc) / maxf(seg, 1e-9), 0.0, 1.0)))
	return out


# Finds what corners are left (more than 25 degrees of turn within a tenth of the drone's size, both sides measured
# over that span) and relaxes the line only around them, a little at a time, until none is left.
static func _round_corners(pts: PackedVector3Array, pins: Dictionary, hint: float, ds: float, wide: bool = false, even: bool = false) -> void:
	var n: int = pts.size()
	if n < 16:
		return
	# Line QA r4 2026-12-21 (wide): measured over a tenth of the scale (whoops: of 0.6 m, never less), the span a pilot
	# feels; one sample either side let a 30-40 degree whoop corner spread over a few samples through.
	var win: int = maxi(int(round(clampf(maxf(hint, 0.6) * 0.1, 0.06, 0.3) / ds)), 1) if wide \
			else maxi(int(round(clampf(hint * 0.1, 0.03, 0.15) / ds)), 1)
	# Line QA r4 2026-12-22 (JDL 2024 R2 Misato's drawn teardrop: a 72 degree kink QA measured and this never saw): the
	# smoothing bunches the samples up in a tight turn (0.03 m apart at its tip instead of 0.15), and a corner over a
	# few bunched samples looks gentle. Each pass can first slide the free samples along the line to even spacing (tried
	# both ways: evened out, the rounding also reaches further into a small loop - see _smooth_lap).
	var reach: int = maxi(int(ceil((maxf(hint, 0.6) if wide else hint) * 0.4 / ds)), 3)
	var limit: float = deg_to_rad(22.0)
	var mask: PackedFloat32Array = PackedFloat32Array()
	mask.resize(n)
	var tmp: PackedVector3Array = PackedVector3Array()
	tmp.resize(n)
	# Builder r5 2026-12-22 (edit stalls: this rounding was most of a line build): the same passes, sums and result as
	# before, but a pass only looks again where the last one moved samples (a sample's corner reads three samples: if
	# none of them moved it is still no corner), and only the masked samples are relaxed (the rest moved by 0).
	var fall: PackedFloat32Array = PackedFloat32Array()
	fall.resize(2 * reach + 1)
	for o: int in range(-reach, reach + 1):
		fall[o + reach] = 0.5 + 0.5 * cos(PI * float(o) / float(reach + 1))
	var pin_keys: PackedInt32Array = PackedInt32Array()
	var pc: PackedVector3Array = PackedVector3Array()
	var pt: PackedFloat64Array = PackedFloat64Array()
	_pack_pins(pins, pin_keys, pc, pt)
	var even_free: PackedInt32Array = PackedInt32Array()
	var is_pin: PackedByteArray = PackedByteArray()
	is_pin.resize(n)
	for i: int in pin_keys:
		is_pin[i] = 1
	if even:
		for i: int in n:
			if is_pin[i] == 0:
				even_free.append(i)
	var even_free_all: PackedInt32Array = even_free
	# (Evened out: after the first pass, and on every 10th, the whole lap is evened out; in between only round the
	# corners still being worked. Line QA r6 2026-12-22: this is NOT the same result as evening out the whole lap every
	# pass - samples far from a corner still drift a little along the line between the full passes - it moves 28 of 246
	# built lines by up to 5 cm (7.7 cm on one fuzzed edit), harmless to their shape (misato24 56 -> 51 and kitahama
	# flag360 42 -> 49 on QA's score, both threshold flips); kept for the edit time it saves.)
	var region: PackedByteArray = PackedByteArray()
	region.resize(n)
	var grow: int = 4 * reach + win
	var look: PackedInt32Array = PackedInt32Array()
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(n)
	var all_i: PackedInt32Array = PackedInt32Array()
	all_i.resize(n)
	for i: int in n:
		all_i[i] = i
	look = all_i
	var even_look: PackedInt32Array = PackedInt32Array()
	for pass_i: int in 80:
		mask.fill(0.0)
		var found: bool = false
		if even:
			var full: bool = pass_i % 10 == 0
			_even_out(pts, pins, tmp, even_free_all if full else even_free, true)
			look = all_i if full else even_look
		var masked: PackedInt32Array = PackedInt32Array()
		for i: int in look:
			var u: Vector3 = pts[i] - pts[posmod(i - win, n)]
			var w: Vector3 = pts[(i + win) % n] - pts[i]
			if u.length_squared() < 1e-10 or w.length_squared() < 1e-10 or u.angle_to(w) <= limit:
				continue
			found = true
			for o: int in range(-reach, reach + 1):
				var k: int = posmod(i + o, n)
				if mask[k] == 0.0:
					masked.append(k)
				mask[k] = maxf(mask[k], fall[o + reach])
		if not found:
			return
		for it: int in 6:
			for i: int in masked:
				tmp[i] = pts[i] + ((pts[(i - 1 + n) % n] + pts[(i + 1) % n]) * 0.5 - pts[i]) * (0.5 * mask[i])
			for i: int in masked:
				pts[i] = tmp[i]
			_hold_packed(pts, pin_keys, pc, pt)
		# Where to look next pass: every sample whose corner reads a sample that moved (or a held one).
		seen.fill(0)
		look = PackedInt32Array()
		for i: int in masked + pin_keys:
			for c: int in [i, posmod(i + win, n), posmod(i - win, n)]:
				if seen[c] == 0:
					seen[c] = 1
					look.append(c)
		look.sort()
		if even:
			# Next pass: even out round what was masked, and look again wherever that can move a corner's samples.
			region.fill(0)
			even_free = PackedInt32Array()
			for i: int in masked:
				for o: int in range(-grow, grow + 1):
					var c2: int = posmod(i + o, n)
					if region[c2] == 0:
						region[c2] = 1
						if is_pin[c2] == 0:
							even_free.append(c2)
			even_look = PackedInt32Array()
			seen.fill(0)
			for i: int in even_free + look:
				for c3: int in [i, posmod(i + win, n), posmod(i - win, n)]:
					if seen[c3] == 0:
						seen[c3] = 1
						even_look.append(c3)


# Pushes the line out of gate frames (crossing a frame's plane inside its box but outside every opening) and away
# from flag poles. Each push moves a stretch of line around the offending spot with a smooth falloff. Returns true
# when anything had to move.
# wrap: the points are a closed lap (false for the open run-up from the start pad).
static func _clear_obstacles(pts: PackedVector3Array, pinned: PackedByteArray, frames: Array, ds: float, floor_y: float, hint: float = 3.0, wrap: bool = true) -> bool:
	var n: int = pts.size()
	var moved: bool = false
	var reach: int = maxi(int(ceil(2.5 / ds)), 4)
	# Room kept between the line and a flag's footprint (pole and cloth): the drone's size and 12 cm of air at 5-inch
	# scale, less for whoops. (35 cm until 2026-12-23: the 5-inch cloths are 9-13 cm wider since, the line stays put.)
	var keep: float = clampf(hint * 0.12, 0.1, 0.26)
	# Builder r5 2026-12-22 (edit stalls): the same checks and pushes as before, but runs of samples whose bounds
	# cannot reach a frame or flag are passed over (bounds made again after any push).
	var lo: PackedVector3Array = PackedVector3Array()
	var hi: PackedVector3Array = PackedVector3Array()
	var seg_max: Array = [0.0]
	_chunk_bounds(pts, lo, hi, seg_max)
	var dirty: bool = false
	for f: Dictionary in frames:
		if dirty:
			_chunk_bounds(pts, lo, hi, seg_max)
			dirty = false
		var pushed: bool = false
		if f.has("pole"):
			var centre: Vector3 = f.get("centre", f["pole"])
			var clear: float = float(f.get("radius", 0.0)) + keep
			var top: float = float(f["top"])
			var bottom: float = float(f.get("bottom", -INF))
			var zone: AABB = AABB(Vector3(centre.x - clear - 0.01, (bottom - 0.21) if is_finite(bottom) else -1e9, centre.z - clear - 0.01),
					Vector3.ZERO)
			zone.end = Vector3(centre.x + clear + 0.01, top + 0.21, centre.z + clear + 0.01)
			var run: Array = [-1, false]
			var use_zone: bool = is_finite(top) and is_finite(centre.x) and is_finite(centre.z) and zone.end.y > zone.position.y
			var i: int = -1
			while i < n - 1:
				i += 1
				if not pushed and use_zone and i % CHUNK == 0 and not _chunk_meets(lo, hi, i / CHUNK, zone):
					i += CHUNK - 1
					continue
				var p: Vector3 = pts[i]
				# Over the flag, or under one mounted on a gate's top: nothing to hit.
				if p.y > top + 0.2 or p.y < bottom - 0.2:
					continue
				var flat: Vector2 = Vector2(p.x - centre.x, p.z - centre.z)
				if flat.length() < clear:
					if i > int(run[0]):
						run = _flag_run(pts, f, i, clear)
					var off: Vector2 = _off_flag(f, flat, clear + 0.05, bool(run[1]))
					var push: Vector3 = Vector3(off.x, 0.0, off.y)
					_push(pts, pinned, i, push, reach, wrap)
					moved = true
					pushed = true
					dirty = true
			continue
		var xf: Transform3D = f["xf"]
		var inv: Transform3D = xf.affine_inverse()
		var box: AABB = f["box"]
		var holes: Array = f["holes"]
		# Where a crossing that counts can be (the frame's plane within the box and margins below), grown by the
		# longest step: a step's first sample is within that of its crossing.
		var rect: AABB = AABB(xf * Vector3(box.position.x - 0.25, box.position.y - 0.05, 0.0), Vector3.ZERO)
		rect = rect.expand(xf * Vector3(box.end.x + 0.25, box.position.y - 0.05, 0.0))
		rect = rect.expand(xf * Vector3(box.position.x - 0.25, box.end.y + 0.25, 0.0))
		rect = rect.expand(xf * Vector3(box.end.x + 0.25, box.end.y + 0.25, 0.0))
		rect = rect.grow(float(seg_max[0]) + 0.01)
		var i: int = -1
		while i < n - 1:
			i += 1
			if not pushed and i % CHUNK == 0 and not _chunk_meets(lo, hi, i / CHUNK, rect):
				i += CHUNK - 1
				continue
			if pinned[i] == 1 or (not wrap and i == n - 1):
				continue
			var a: Vector3 = inv * pts[i]
			var b: Vector3 = inv * pts[(i + 1) % n]
			if (a.z > 0.0) == (b.z > 0.0) or absf(a.z - b.z) < 1e-6:
				continue
			var t: float = a.z / (a.z - b.z)
			var x: float = lerpf(a.x, b.x, t)
			var y: float = lerpf(a.y, b.y, t)
			var margin: float = 0.25
			if x < box.position.x - margin or x > box.end.x + margin or y < box.position.y - 0.05 or y > box.end.y + margin:
				continue
			var inside: bool = false
			for h: Variant in holes:
				var hh: Array = h
				if absf(x - float(hh[0])) <= float(hh[2]) - 0.12 and absf(y - float(hh[1])) <= float(hh[3]) - 0.12:
					inside = true
			if inside:
				continue
			# Nearest way out: past the left or right edge of the frame, or over its top.
			var to_left: float = (box.position.x - margin - 0.15) - x
			var to_right: float = (box.end.x + margin + 0.15) - x
			var to_top: float = (box.end.y + margin + 0.15) - y
			var local_push: Vector3 = Vector3(to_left, 0, 0) if absf(to_left) < absf(to_right) else Vector3(to_right, 0, 0)
			if to_top < local_push.length():
				local_push = Vector3(0, to_top, 0)
			# Gates side by side: that way out can land on the next gate's upright (and be pushed straight back). Then
			# go on into the neighbour's opening, or the other way, or over.
			var crossing: Vector3 = xf * Vector3(x, y, 0.0)
			if y < box.end.y - 0.4 and local_push.x != 0.0 and _in_other_frame(crossing + xf.basis * local_push, f, frames):
				for cand: Vector3 in [Vector3(to_right * 1.3, 0, 0), Vector3(to_left * 1.3, 0, 0), Vector3(to_right * 1.6, 0, 0),
						Vector3(to_left * 1.6, 0, 0), Vector3(to_left, 0, 0), Vector3(to_right, 0, 0), Vector3(0, to_top, 0)]:
					if signf(cand.x) == signf(local_push.x) or cand.x == 0.0 or local_push.x == 0.0:
						if not _in_other_frame(crossing + xf.basis * cand, f, frames):
							local_push = cand
							break
			var push2: Vector3 = xf.basis * local_push
			_push(pts, pinned, i, push2 * 1.05, reach, wrap)
			moved = true
			pushed = true
			dirty = true
	return moved


const CHUNK: int = 32


# Bounds of each run of CHUNK samples (lo/hi per run) and the longest step of the closed line (seg_max[0]).
static func _chunk_bounds(pts: PackedVector3Array, lo: PackedVector3Array, hi: PackedVector3Array, seg_max: Array) -> void:
	var n: int = pts.size()
	var runs: int = (n + CHUNK - 1) / CHUNK
	lo.resize(runs)
	hi.resize(runs)
	var longest: float = 0.0
	for c: int in runs:
		var a: Vector3 = pts[c * CHUNK]
		var b: Vector3 = a
		for i: int in range(c * CHUNK, mini((c + 1) * CHUNK, n)):
			var p: Vector3 = pts[i]
			a = a.min(p)
			b = b.max(p)
			longest = maxf(longest, p.distance_to(pts[(i + 1) % n]))
		lo[c] = a
		hi[c] = b
	seg_max[0] = longest


static func _chunk_meets(lo: PackedVector3Array, hi: PackedVector3Array, c: int, box: AABB) -> bool:
	var a: Vector3 = lo[c]
	var b: Vector3 = hi[c]
	var e: Vector3 = box.end
	return not (b.x < box.position.x or a.x > e.x or b.y < box.position.y or a.y > e.y or b.z < box.position.z or a.z > e.z)


# Line QA r4 2026-12-21 (IO 2026 Main Stage flag 19: the 360 round a flag 0.8 m behind a row of gates was laid clear
# of the row, and the smoothing drew it back until it skimmed 5 cm behind gate 17's opening - the drone's own body
# through a gate it does not fly). No stretch of line comes nearer than OPEN_SKIM x L (0.3 m for a 5 inch) to the plane
# of a gate's opening, inside the opening, unless it crosses that plane there (the gate it flies, or one it flies
# through on the way): pushed off, square to the gate, the side it is on. Gate crossings stay held (pinned).
const OPEN_SKIM: float = 0.1


static func _clear_openings(pts: PackedVector3Array, pinned: PackedByteArray, frames: Array, ds: float, hint: float) -> bool:
	var n: int = pts.size()
	if n < 8:
		return false
	var skim: float = clampf(hint * OPEN_SKIM, 0.08, 0.3)
	var near_cross: int = maxi(int(ceil(maxf(hint * 0.35, 0.3) / ds)), 2)
	var reach0: int = maxi(int(ceil(maxf(hint * 0.4, 0.4) / ds)), 4)
	var moved: bool = false
	var zs: PackedFloat32Array = PackedFloat32Array()
	zs.resize(n)
	var bad: PackedByteArray = PackedByteArray()
	bad.resize(n)
	for f: Variant in frames:
		var fd: Dictionary = f
		if fd.has("pole") or (fd.get("holes", []) as Array).is_empty():
			continue
		var xf: Transform3D = fd["xf"]
		var inv: Transform3D = xf.affine_inverse()
		var holes: Array = fd["holes"]
		var normal: Vector3 = xf.basis.z.normalized()
		var any: bool = false
		bad.fill(0)
		for i: int in n:
			var q: Vector3 = inv * pts[i]
			zs[i] = q.z
			if pinned[i] == 1 or absf(q.z) >= skim:
				continue
			for h: Variant in holes:
				var hh: Array = h
				if absf(q.x - float(hh[0])) <= float(hh[2]) + 0.1 and absf(q.y - float(hh[1])) <= float(hh[3]) + 0.1:
					bad[i] = 1
					any = true
					break
		if not any:
			continue
		# Runs of offending points, each pushed once at its nearest point (unless the line crosses the plane there).
		var i0: int = 0
		while i0 < n:
			if bad[i0] == 0:
				i0 += 1
				continue
			var i1: int = i0
			while i1 + 1 < n and bad[i1 + 1] == 1:
				i1 += 1
			var crosses: bool = false
			var planned: bool = false
			for k: int in range(i0 - near_cross, i1 + near_cross):
				var za: float = zs[posmod(k, n)]
				var zb: float = zs[posmod(k + 1, n)]
				if pinned[posmod(k, n)] == 1:
					planned = true
				if (za > 0.0) != (zb > 0.0):
					crosses = true
			# A dip through the opening and back (the line comes from and goes on to the same side, no gate flown
			# there: IO 2026 Main Stage's orbit drawn into gate 17 by the smoothing) is pushed back out to that side.
			var before: float = zs[posmod(i0 - 1, n)]
			var after: float = zs[posmod(i1 + 1, n)]
			if crosses and not planned and (before > 0.0) == (after > 0.0) and absf(before) >= skim * 0.5 and absf(after) >= skim * 0.5:
				var side2: float = 1.0 if before > 0.0 else -1.0
				var deep: int = i0
				for k3: int in range(i0, i1 + 1):
					if zs[k3] * side2 < zs[deep] * side2:
						deep = k3
				_push(pts, pinned, deep, normal * side2 * (skim + 0.02 - zs[deep] * side2), reach0 + (i1 - i0) / 2)
				moved = true
			elif not crosses:
				var worst: int = i0
				for k2: int in range(i0, i1 + 1):
					if absf(zs[k2]) < absf(zs[worst]):
						worst = k2
				var side: float = 1.0 if zs[worst] >= 0.0 else -1.0
				var push: Vector3 = normal * side * (skim + 0.02 - absf(zs[worst]))
				_push(pts, pinned, worst, push, reach0 + (i1 - i0) / 2)
				moved = true
			i0 = i1 + 1
	return moved


# Does this open stretch of line cross a gate frame on its solid part (or near its edge)?
static func _hits_frame(pts: PackedVector3Array, frames: Array) -> bool:
	for f: Variant in frames:
		var fd: Dictionary = f
		if fd.has("pole"):
			continue
		var inv: Transform3D = (fd["xf"] as Transform3D).affine_inverse()
		var box: AABB = fd["box"]
		var holes: Array = fd["holes"]
		for i: int in pts.size() - 1:
			var a: Vector3 = inv * pts[i]
			var b: Vector3 = inv * pts[i + 1]
			if (a.z > 0.0) == (b.z > 0.0) or absf(a.z - b.z) < 1e-6:
				continue
			var t: float = a.z / (a.z - b.z)
			var x: float = lerpf(a.x, b.x, t)
			var y: float = lerpf(a.y, b.y, t)
			if x < box.position.x - 0.25 or x > box.end.x + 0.25 or y < box.position.y - 0.05 or y > box.end.y + 0.25:
				continue
			var inside: bool = false
			for h: Variant in holes:
				var hh: Array = h
				if absf(x - float(hh[0])) <= float(hh[2]) - 0.12 and absf(y - float(hh[1])) <= float(hh[3]) - 0.12:
					inside = true
			if not inside:
				return true
	return false


# Is this point in the plane of another gate's frame, on its solid part?
static func _in_other_frame(p: Vector3, own: Dictionary, frames: Array) -> bool:
	for g: Dictionary in frames:
		if g == own or g.has("pole"):
			continue
		var q: Vector3 = (g["xf"] as Transform3D).affine_inverse() * p
		var gb: AABB = g["box"]
		if absf(q.z) > 0.3 or q.x < gb.position.x - 0.2 or q.x > gb.end.x + 0.2 or q.y < gb.position.y - 0.05 or q.y > gb.end.y + 0.2:
			continue
		var in_hole: bool = false
		for h: Variant in g["holes"]:
			var hh: Array = h
			if absf(q.x - float(hh[0])) <= float(hh[2]) - 0.12 and absf(q.y - float(hh[1])) <= float(hh[3]) - 0.12:
				in_hole = true
		if not in_hole:
			return true
	return false


static func _push(pts: PackedVector3Array, pinned: PackedByteArray, at: int, push: Vector3, reach: int, wrap: bool = true) -> void:
	var n: int = pts.size()
	for o: int in range(-reach, reach + 1):
		if not wrap and (at + o < 0 or at + o >= n):
			continue
		var k: int = posmod(at + o, n)
		if pinned[k] == 1:
			continue
		var w: float = 0.5 + 0.5 * cos(PI * float(o) / float(reach + 1))
		pts[k] += push * w


func _add_strip(mesh: ArrayMesh, points: PackedVector3Array, dist: PackedFloat32Array, lap: bool) -> void:
	var count: int = points.size()
	if count < 2:
		return
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	var indices: PackedInt32Array = PackedInt32Array()
	for i: int in count:
		var prev: Vector3 = points[maxi(i - 1, 0)]
		var next: Vector3 = points[mini(i + 1, count - 1)]
		if lap and i == 0:
			prev = points[count - 2]
		if lap and i == count - 1:
			next = points[1]
		var tangent: Vector3 = (next - prev)
		tangent = tangent.normalized() if tangent.length() > 1e-6 else Vector3.FORWARD
		var color: Color = COLOR_START
		if lap and lap_length > 0.0:
			var t: float = dist[i] / lap_length
			color = COLOR_START.lerp(COLOR_MIDDLE, t * 2.0) if t < 0.5 else COLOR_MIDDLE.lerp(COLOR_END, t * 2.0 - 2.0 * 0.5)
		for side: float in [-1.0, 1.0]:
			verts.append(points[i])
			normals.append(tangent)
			uvs.append(Vector2(dist[i], side))
			colors.append(color)
		if i > 0:
			var base: int = (i - 1) * 2
			indices.append_array(PackedInt32Array([base, base + 1, base + 2, base + 1, base + 3, base + 2]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)


# Draws another lap through the same gates in place of the built one (the kinetic line: racemod/kinetic.gd).
# build() draws the guide again.
func show_lap(points: PackedVector3Array) -> void:
	var s: PackedFloat32Array = PackedFloat32Array()
	s.resize(points.size())
	var total: float = 0.0
	for i: int in points.size():
		if i > 0:
			total += points[i].distance_to(points[i - 1])
		s[i] = total
	var mesh: ArrayMesh = ArrayMesh.new()
	_add_strip(mesh, points, s, true)
	_line.mesh = mesh
	_material.set_shader_parameter("loop_length", total)
	_shown = Vector2i(-9, -9)


# A court with a light floor (zones "pale"): the line gets a dark outline.
func set_pale(on: bool) -> void:
	_material.set_shader_parameter("pale", 1.0 if on else 0.0)


func set_preview(on: bool) -> void:
	_material.set_shader_parameter("preview", 1.0 if on else 0.0)
	# Seen from far above in the menu the line needs a little more than a hairline.
	_material.set_shader_parameter("min_pixels", 1.6 if on else 1.1)
	_shown = Vector2i(-9, -9)


# ------------------------------------------------------------------------------------------------ lines worked out before

# Laying a line out takes 35 ms, up to half a second for some tracks, and gives the same line for the same input every
# time. So it is kept: for this session, and for the mod's own tracks in the pack (map/lines.bin, written in the real game by
# test/bake_lines.gd). The key is the whole input, so a changed track or another ground never gets an old line. A line of
# the pack is found by its track's id and taken when its input is the same to within 1 cm: another build of the map file
# (cut into other pieces, or the server's copy) has its ground half a millimetre off.
const LINES: String = "res://racemod/map/lines.bin"
static var keep_max: int = 200
static var kept: Dictionary = {}
static var _lines_file: FileAccess = null
static var _lines_at: Dictionary = {}
static var _lines_open: bool = false
static var kept_from: Dictionary = {}       # Only while lines.bin is made: key -> [track id, input]
static var keep_from: bool = false
const SAME: float = 0.01
var line_of: String = ""                    # Id of the shown track when it is one of the mod's own (course.gd)
var kept_hits: int = 0


func build_kept(spawn: Vector3, spawn_dir: Vector3, nodes: Array, scale_hint: float, floor_y: float, ceiling_y: float, tops: Array, frames: Array, run_up_marks: Array) -> void:
	var hash: HashingContext = HashingContext.new()
	hash.start(HashingContext.HASH_MD5)
	var input: Array = [spawn, spawn_dir, nodes, scale_hint, floor_y, ceiling_y, tops, frames, run_up_marks]
	hash.update(var_to_bytes(input))
	var key: String = hash.finish().hex_encode()
	if keep_from:
		kept_from[key] = [line_of, input.duplicate(true)]
	var state: Array = kept[key] if kept.has(key) else _shipped_line(line_of, input)
	if not state.is_empty() and not kept.has(key) and kept.size() < keep_max:
		kept[key] = state
	if state.is_empty():
		build(spawn, spawn_dir, nodes, scale_hint, floor_y, ceiling_y, tops, frames, run_up_marks)
		state = [run_points, loop_points, gate_s, node_s, lap_length, run_up_length, warnings.duplicate(true), curve_anchors.duplicate(true), _hint]
		if kept.size() >= keep_max:
			kept.erase(kept.keys()[0])
		kept[key] = state
		return
	kept_hits += 1
	clear()
	_ceiling = ceiling_y
	_frames_now = frames
	run_points = state[0]
	loop_points = state[1]
	gate_s = state[2]
	node_s = state[3]
	lap_length = state[4]
	run_up_length = state[5]
	warnings = (state[6] as Array).duplicate(true)
	curve_anchors = (state[7] as Array).duplicate(true)
	_hint = state[8]
	loop_s = _distances(loop_points, 0.0)
	if loop_points.size() < 2:
		return
	var mesh: ArrayMesh = ArrayMesh.new()
	_add_strip(mesh, loop_points, loop_s, true)
	_add_strip(mesh, run_points, _distances(run_points, -run_up_length), false)
	_line.mesh = mesh
	_lap_params()
	set_preview(true)


static func _distances(points: PackedVector3Array, from: float) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(points.size())
	var total: float = 0.0
	for i: int in points.size():
		if i > 0:
			total += points[i].distance_to(points[i - 1])
		out[i] = total + from
	return out


# A line from the pack; [] when there is none for this input, or the file was made with another version of this script.
static func _shipped_line(id: String, input: Array) -> Array:
	if not _lines_open:
		_lines_open = true
		if FileAccess.file_exists(LINES):
			var f: FileAccess = FileAccess.open(LINES, FileAccess.READ)
			if f != null and f.get_buffer(4).get_string_from_ascii() == "ZRLN" and f.get_pascal_string() == FileAccess.get_md5("res://racemod/guide.gd"):
				_lines_at = f.get_var()
				_lines_file = f
	# Plain and mirrored stand under one id.
	for at: Array in _lines_at.get(id, []):
		if not _same_input(at[3], input[0]):
			continue
		_lines_file.seek(int(at[0]))
		var held: Variant = bytes_to_var(_lines_file.get_buffer(int(at[1])).decompress(int(at[2]), FileAccess.COMPRESSION_ZSTD))
		if held is Array and (held as Array).size() == 2 and _same_input(held[0], input) and (held[1] as Array).size() == 9:
			return held[1]
	return []


static func _same_input(a: Variant, b: Variant) -> bool:
	if typeof(a) != typeof(b):
		return false
	if a == b:                  # Also INF, whose distance to itself is no number
		return true
	match typeof(a):
		TYPE_FLOAT:
			return absf(a - b) <= SAME
		TYPE_VECTOR3:
			return (a as Vector3).distance_to(b) <= SAME
		TYPE_TRANSFORM3D:
			for i: int in 4:
				if not _same_input((a as Transform3D)[i], (b as Transform3D)[i]):
					return false
			return true
		TYPE_ARRAY, TYPE_PACKED_VECTOR3_ARRAY, TYPE_PACKED_FLOAT32_ARRAY:
			if a.size() != b.size():
				return false
			for i: int in a.size():
				if not _same_input(a[i], b[i]):
					return false
			return true
		TYPE_DICTIONARY:
			if (a as Dictionary).size() != (b as Dictionary).size():
				return false
			for k: Variant in a:
				if not (b as Dictionary).has(k) or not _same_input(a[k], b[k]):
					return false
			return true
	return false


# Everything kept so far, as lines.bin (test/bake_lines.gd).
static func write_kept(path: String) -> int:
	var index: Dictionary = {}
	var blobs: Array = []
	var order: Array = []
	for key: String in kept:
		if not kept_from.has(key) or str(kept_from[key][0]) == "":
			continue
		var raw: PackedByteArray = var_to_bytes([kept_from[key][1], kept[key]])
		blobs.append(raw.compress(FileAccess.COMPRESSION_ZSTD))
		order.append([0, (blobs[-1] as PackedByteArray).size(), raw.size(), kept_from[key][1][0]])
		if not index.has(kept_from[key][0]):
			index[kept_from[key][0]] = []
		(index[kept_from[key][0]] as Array).append(order[-1])
	# The index has the same size whatever the places in it are (whole numbers of one width).
	var head: int = 0
	for turn: int in 2:
		var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer("ZRLN".to_ascii_buffer())
		f.store_pascal_string(FileAccess.get_md5("res://racemod/guide.gd"))
		f.store_var(index)
		head = int(f.get_position())
		var at: int = head
		for n: int in order.size():
			order[n][0] = at
			at += (blobs[n] as PackedByteArray).size()
		if turn == 1:
			for b: PackedByteArray in blobs:
				f.store_buffer(b)
		f.close()
	return order.size()


# next_gate: index of the checkpoint to fly through next; started: false until the first gate was passed.
# player: where the drone is. The lit stretch starts at the drone and reaches LOOKAHEAD_GATES gates past the next
# one, so the line never trails behind the drone and never shows more than the next two gates.
func set_progress(next_gate: int, started: bool, player: Variant = null) -> void:
	var n: int = gate_s.size()
	if n < 2:
		return
	next_gate = posmod(next_gate, n)
	var from: float
	var to: float
	if not started:
		from = -run_up_length
		to = 0.0
	else:
		var prev: int = (next_gate - 1 + n) % n
		from = gate_s[prev]
		to = gate_s[next_gate]
		if to <= from:
			to += lap_length
		if player is Vector3:
			from = _follow(player, next_gate, from, to)
	var key: Vector2i = Vector2i(next_gate, 1 if started else 0)
	if key == _shown and absf(from - _shown_from) < 0.05:
		return
	_shown = key
	_shown_from = from
	var leg: float = maxf(to - from, 0.01)
	var ahead: float = leg
	var at: int = next_gate
	for i: int in LOOKAHEAD_GATES:
		var following: int = (at + 1) % n
		var add: float = fposmod(gate_s[following] - gate_s[at], lap_length)
		ahead += add if add > 0.0 else lap_length
		at = following
	_material.set_shader_parameter("active_from", fposmod(from, lap_length) if started else from)
	_material.set_shader_parameter("leg_length", leg)
	_material.set_shader_parameter("window_length", minf(ahead, lap_length + run_up_length))


# The race view's tracker (see FOLLOW_PULL): where along the stretch [from, to] (to may run past the lap's end) the drone
# at p is. A new stretch starts at the gate just passed; a teleport (reset_follow, or a jump of FOLLOW_JUMP) or a drone
# that is nowhere near the gate starts from the earliest point of the stretch that is about as near as the nearest.
func _follow(p: Vector3, next_gate: int, from: float, to: float) -> float:
	var key: Vector2i = Vector2i(next_gate, 1)
	var l: float = maxf(_hint, 0.6)
	var jump: float = maxf(FOLLOW_JUMP, 2.0 * l)
	var seed: float = _follow_s
	var reach: float = maxf(3.0 * l, 5.0)
	var ahead: float = INF
	var moved: float = p.distance_to(_follow_p)
	var fresh: bool = _follow_key != key or _follow_s < from - 1e-3 or _follow_s > to + 1e-3
	var teleported: bool = (_follow_reset and moved > 0.3) or moved > jump
	if fresh or teleported:
		_follow_dir = Vector3.ZERO
	elif moved > FOLLOW_DIR_MOVE:
		_follow_dir = (p - _follow_p) / moved
	if fresh:
		seed = from
		if point_at(fposmod(from, lap_length)).distance_to(p) > jump:
			seed = _earliest_near_s(p, from, to)
			reach = INF
	elif teleported:
		seed = _earliest_near_s(p, from, to)
		reach = INF
	else:
		reach += moved
		ahead = moved * FOLLOW_GAIN + FOLLOW_CREEP
	_follow_reset = false
	var s: float = _walk_s(p, from, to, seed, reach, ahead)
	if fresh or teleported:
		_refind_n = 0
		_refind_moved = 0.0
	else:
		s = _refind(p, s, to, l, moved)
	_follow_key = key
	_follow_s = s
	_follow_p = p
	return s


# Line QA r4 2026-12-22 (defect 1: misato 2024 r2 flag 8 -> 9, the highlight 100 m behind for 98 m): a pilot who cuts
# or skips a loop the line flies (or rejoins the line further on after a wide detour) is far from the place the walk
# holds - a hill of distance away from where he is now - and the local walk can never get over it. When the drone has
# been far from that place (REFIND_FAR x L) for a little while (REFIND_CALLS calls and REFIND_MOVE x L flown), yet
# right beside a LATER piece of the same stretch (REFIND_NEAR x L, under REFIND_RATIO of the distance to the held
# place) that runs the way it flies, the window moves on to that piece. A drone drifting wide past a part of the line
# that curls back towards it is not taken there: that part runs another way, or is not that much nearer.
const REFIND_FAR: float = 1.5
const REFIND_NEAR: float = 0.35
const REFIND_RATIO: float = 0.3
const REFIND_CALLS: int = 8
const REFIND_MOVE: float = 0.3
const REFIND_COS: float = 0.7
var _refind_n: int = 0
var _refind_moved: float = 0.0
var _refind_s: float = -1e9


func _refind(p: Vector3, s: float, to: float, l: float, moved: float) -> float:
	var count: int = loop_points.size()
	if count < 4 or lap_length <= 0.0:
		return s
	var d_cur: float = point_at(fposmod(s, lap_length)).distance_to(p)
	if d_cur < REFIND_FAR * l or _follow_dir == Vector3.ZERO:
		_refind_n = 0
		_refind_moved = 0.0
		return s
	# The nearest sample of the rest of the stretch (beyond a scale length on from the held place).
	var v0: int = _index_at(s + l) + 1
	var v1: int = _index_at(to)
	var best_v: int = -1
	var best_d: float = INF
	for v: int in range(v0, v1 + 1):
		var dv: float = loop_points[posmod(v, count)].distance_to(p)
		if dv < best_d:
			best_d = dv
			best_v = v
	if best_v < 0 or best_d > REFIND_NEAR * l or best_d > REFIND_RATIO * d_cur:
		_refind_n = 0
		_refind_moved = 0.0
		return s
	# The earliest piece about as near (an offset flight past two strands of a drawn loop is on the first of them).
	for v2: int in range(v0, best_v):
		if loop_points[posmod(v2, count)].distance_to(p) <= best_d + 0.5 * l:
			best_v = v2
			break
	var t: Vector3 = loop_points[posmod(best_v + 1, count)] - loop_points[posmod(best_v - 1, count)]
	if t.length() < 1e-6 or t.normalized().dot(_follow_dir) < REFIND_COS:
		_refind_n = 0
		_refind_moved = 0.0
		return s
	var s_c: float = _s_of(best_v)
	if _refind_n > 0 and absf(s_c - _refind_s) > l + moved:
		_refind_n = 0
		_refind_moved = 0.0
	_refind_n += 1
	_refind_moved += moved
	_refind_s = s_c
	if _refind_n < REFIND_CALLS or _refind_moved < REFIND_MOVE * l:
		return s
	_refind_n = 0
	_refind_moved = 0.0
	return _walk_s(p, s, to, s_c, l, INF)


# Index (into loop_points / loop_s, counted on past the lap's end: index + count = the same point one lap on) of the
# last sample at or before s.
func _index_at(s: float) -> int:
	var count: int = loop_s.size()
	var laps: float = floorf(s / lap_length) if lap_length > 0.0 else 0.0
	var local: float = s - laps * lap_length
	var lo: int = 0
	var hi: int = count - 1
	while hi - lo > 1:
		var mid: int = (lo + hi) / 2
		if loop_s[mid] <= local:
			lo = mid
		else:
			hi = mid
	return lo + int(laps) * count


func _s_of(v: int) -> float:
	var count: int = loop_s.size()
	return loop_s[posmod(v, count)] + lap_length * float(floori(float(v) / float(count)))


# The tracker's cost of sample v for a drone at p: the distance, plus the heading term (see FOLLOW_HEAD).
func _follow_cost(v: int, p: Vector3, d: float) -> float:
	if _follow_dir == Vector3.ZERO:
		return d
	var count: int = loop_points.size()
	var t: Vector3 = loop_points[posmod(v + 1, count)] - loop_points[posmod(v - 1, count)]
	var ln: float = t.length()
	var cosv: float = t.dot(_follow_dir) / ln if ln > 1e-6 else 1.0
	var l: float = maxf(_hint, 0.6)
	var head: float = clampf(FOLLOW_HEAD * l, FOLLOW_HEAD_MIN, FOLLOW_HEAD_MAX)
	var head_d: float = maxf(0.5 * l, 0.5)
	return d + head * (1.0 - cosv) * minf(d / head_d, 1.0)


# From `seed`, walk the line both ways inside [s0, s1] (and within `reach` of the seed) for as long as the cost keeps
# falling, give or take the slack; the point with the least cost (+ FOLLOW_PULL per metre from the seed) wins. Past
# `ahead` metres on from the seed a point counts only where it is much nearer or the drone is right on it.
func _walk_s(p: Vector3, s0: float, s1: float, seed: float, reach: float, ahead: float) -> float:
	var count: int = loop_points.size()
	if count < 2 or lap_length <= 0.0:
		return clampf(seed, s0, s1)
	var v0: int = _index_at(clampf(seed, s0, s1))
	if _s_of(v0) < s0 - 1e-4:
		v0 += 1
	var s_best: float = clampf(_s_of(v0), s0, s1)
	var c0: float = _follow_cost(v0, p, loop_points[posmod(v0, count)].distance_to(p))
	var c_best: float = c0 + FOLLOW_PULL * absf(s_best - seed)
	var near: float = FOLLOW_NEAR + FOLLOW_NEAR_K * maxf(_hint, 0.6)
	for dir: int in [1, -1]:
		var low: float = c0
		var v: int = v0 + dir
		for _k: int in count * 2:
			var s: float = _s_of(v)
			if s > s1 + 1e-4 or s < s0 - 1e-4 or absf(s - seed) > reach:
				break
			var d: float = loop_points[posmod(v, count)].distance_to(p)
			var cd: float = _follow_cost(v, p, d)
			if cd > low and cd > low + FOLLOW_SLACK + FOLLOW_SLACK_K * low:
				break
			var c: float = cd + FOLLOW_PULL * absf(s - seed)
			if s - seed > ahead + FOLLOW_CATCH * maxf(c0 - cd, 0.0) and d > near:
				c = INF
			if c < c_best:
				c_best = c
				s_best = s
			low = minf(low, cd)
			v += dir
	return clampf(s_best, s0, s1)


# The earliest point of [s0, s1] about as near to p as the nearest one (a teleport: G puts the drone just past the gate
# it last passed, and the far end of an orbit or hairpin that comes back past that gate must not win).
func _earliest_near_s(p: Vector3, s0: float, s1: float) -> float:
	var count: int = loop_points.size()
	if count < 2 or lap_length <= 0.0:
		return s0
	var v0: int = _index_at(s0)
	var v1: int = _index_at(s1) + 1
	var d_min: float = INF
	for v: int in range(v0, v1 + 1):
		var s: float = _s_of(v)
		if s < s0 - 1e-4 or s > s1 + 1e-4:
			continue
		d_min = minf(d_min, loop_points[posmod(v, count)].distance_to(p))
	var tol: float = 0.25 + 0.25 * d_min
	for v: int in range(v0, v1 + 1):
		var s: float = _s_of(v)
		if s < s0 - 1e-4 or s > s1 + 1e-4:
			continue
		if loop_points[posmod(v, count)].distance_to(p) <= d_min + tol:
			return s
	return s0


# Distance along the lap (between s0 and s1, s1 may run past the lap's end) of the path point nearest to p.
func _nearest_s(p: Vector3, s0: float, s1: float) -> float:
	var count: int = loop_points.size()
	if count < 2:
		return s0
	var best: float = s0
	var best_d: float = INF
	var laps: Array = [0.0] if s1 <= lap_length else [0.0, lap_length]
	for offset: float in laps:
		for i: int in count:
			var s: float = loop_s[i] + offset
			if s < s0 or s > s1:
				continue
			var dd: float = loop_points[i].distance_squared_to(p)
			if dd < best_d:
				best_d = dd
				best = s
	return best


# Points on the ground track of the lap every `spacing` metres, keeping `clear` metres away from each gate.
func ground_marks(spacing: float, clear: float) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var n: int = gate_s.size()
	if n < 2 or lap_length <= 0.0:
		return out
	for g: int in n:
		var from: float = gate_s[g]
		var to: float = gate_s[(g + 1) % n]
		if to <= from:
			to += lap_length
		var span: float = to - from - 2.0 * clear
		if span < spacing * 0.5:
			continue
		var count: int = maxi(int(floor(span / spacing)), 1)
		var gap: float = span / float(count + 1)
		for k: int in range(1, count + 1):
			out.append(point_at(fposmod(from + clear + gap * float(k), lap_length)))
	return out


func point_at(s: float) -> Vector3:
	var count: int = loop_s.size()
	if count == 0:
		return Vector3.ZERO
	var lo: int = 0
	var hi: int = count - 1
	while hi - lo > 1:
		var mid: int = (lo + hi) / 2
		if loop_s[mid] <= s:
			lo = mid
		else:
			hi = mid
	var span: float = loop_s[hi] - loop_s[lo]
	var t: float = 0.0 if span <= 1e-6 else (s - loop_s[lo]) / span
	return loop_points[lo].lerp(loop_points[hi], clampf(t, 0.0, 1.0))
