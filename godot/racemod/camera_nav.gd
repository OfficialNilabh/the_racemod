extends RefCounted
# Where the menu camera can go (owner 2026-12-25: "when browsing maps make sure the camera doesn't go through objects it
# should be a smooth transition"). map/nav.bin (made by map_kowloon/nav.py from the finished map) holds, for every metre of
# the park, how far the nearest solid thing or leaf is, and a net of free places joined by free straights: from one court
# to the next over the trees, and through the doors of the hall. On top of that, for one flight, the pieces of the track.
#   best_view()  a place to look at a track from: nothing in the way, all of it in the picture
#   path()       a smooth way from here to there that keeps clear of everything

const Game = preload("res://racemod/game.gd")

const FILE: String = "res://racemod/map/nav.bin"
const ROOM: float = 1.3          # room kept on the way where there is that much, metres

var ready: bool = false

var _o: Vector3
var _nx: int
var _ny: int
var _nz: int
var _layer: int
var _step: float = 0.05
var _d: PackedByteArray
var _net: AStar3D
var _pts: PackedVector3Array
# Bytes changed by the pieces of a track, to be put back.
var _undo_at: PackedInt32Array
var _undo_was: PackedByteArray


func open(path: String = FILE) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_buffer(4).get_string_from_ascii() != "ZRNV" or f.get_32() != 1:
		return false
	_o = Vector3(f.get_float(), f.get_float(), f.get_float())
	f.get_float()
	_nx = f.get_32()
	_ny = f.get_32()
	_nz = f.get_32()
	_layer = _nx * _nz
	_step = f.get_float()
	var packed: PackedByteArray = f.get_buffer(f.get_32())
	_d = packed.decompress(_layer * _ny, FileAccess.COMPRESSION_DEFLATE)
	if _d.size() != _layer * _ny:
		return false
	var n: int = f.get_32()
	var xyz: PackedFloat32Array = f.get_buffer(n * 12).to_float32_array()
	_pts.resize(n)
	_net = AStar3D.new()
	_net.reserve_space(n + 8)
	for i: int in n:
		var p: Vector3 = Vector3(xyz[i * 3], xyz[i * 3 + 1], xyz[i * 3 + 2])
		_pts[i] = p
		# Tight places cost more: the way keeps to the open where it can.
		_net.add_point(i, p, 1.0 + 1.6 * maxf(0.0, 5.0 - clear(p)) / 5.0)
	var links: PackedInt32Array = f.get_buffer(f.get_32() * 8).to_int32_array()
	for k: int in range(0, links.size(), 2):
		_net.connect_points(links[k], links[k + 1])
	ready = true
	return true


# Metres from p to the nearest thing (0 inside one, and outside the park's air).
func clear(p: Vector3) -> float:
	var x: float = p.x - _o.x
	var y: float = p.y - _o.y
	var z: float = p.z - _o.z
	if x < 0.0 or y < 0.0 or z < 0.0 or x >= _nx - 1.001 or y >= _ny - 1.001 or z >= _nz - 1.001:
		return 0.0
	var i: int = int(x)
	var j: int = int(y)
	var k: int = int(z)
	x -= i
	y -= j
	z -= k
	var a: int = i + _nx * k + _layer * j
	var b: int = a + _nx
	var low: float = lerpf(lerpf(_d[a], _d[a + 1], x), lerpf(_d[b], _d[b + 1], x), z)
	a += _layer
	b += _layer
	return lerpf(low, lerpf(lerpf(_d[a], _d[a + 1], x), lerpf(_d[b], _d[b + 1], x), z), y) * _step


# The smallest room on the straight from a to b; 0 as soon as it is under `need`.
func room(a: Vector3, b: Vector3, need: float) -> float:
	var length: float = a.distance_to(b)
	var dir: Vector3 = (b - a) / maxf(length, 0.0001)
	var at: float = 0.0
	var least: float = 99.0
	while true:
		var c: float = clear(a + dir * at)
		if c < need:
			return 0.0
		least = minf(least, c)
		if at >= length:
			return least
		at = minf(length, at + maxf(0.3, (c - need) * 0.8))
	return least


# How far one can go from `from` along `dir` (at most `reach`) before something comes nearer than `need`. The first metres
# are let through when `from` itself is close to something (the point looked at lies on the ground).
func reach(from: Vector3, dir: Vector3, longest: float, need: float, lead: float = 4.0) -> float:
	var at: float = 0.0
	while at < minf(lead, longest) and clear(from + dir * at) < need:
		at += 0.25
	while at < longest:
		var c: float = clear(from + dir * at)
		if c < need:
			return maxf(at - 0.25, 0.0)
		at += maxf(0.25, (c - need) * 0.8)
	return longest


# ---------------------------------------------------------------------------------------------------- the track's pieces

# boxes: [Transform3D, AABB] of every piece. They count as solid until lift_pieces().
func put_pieces(boxes: Array) -> void:
	lift_pieces()
	for entry: Array in boxes:
		var xf: Transform3D = entry[0]
		var box: AABB = entry[1]
		var inv: Transform3D = xf.affine_inverse()
		var world: AABB = xf * box
		var lo: Vector3 = world.position - _o - Vector3.ONE * 2.5
		var hi: Vector3 = world.end - _o + Vector3.ONE * 2.5
		var mid: Vector3 = box.get_center()
		var half: Vector3 = box.size * 0.5
		for j: int in range(maxi(int(lo.y), 0), mini(int(hi.y) + 1, _ny)):
			for k: int in range(maxi(int(lo.z), 0), mini(int(hi.z) + 1, _nz)):
				var row: int = _nx * k + _layer * j
				for i: int in range(maxi(int(lo.x), 0), mini(int(hi.x) + 1, _nx)):
					var q: Vector3 = (inv * (_o + Vector3(i, j, k)) - mid).abs() - half
					var far: int = int(Vector3(maxf(q.x, 0.0), maxf(q.y, 0.0), maxf(q.z, 0.0)).length() / _step)
					if far < _d[row + i]:
						_undo_at.append(row + i)
						_undo_was.append(_d[row + i])
						_d[row + i] = far


# Boxes that stay (the leaderboards). The same ones again change nothing.
func keep_clear(boxes: Array) -> void:
	put_pieces(boxes)
	_undo_at.clear()
	_undo_was.clear()


func lift_pieces() -> void:
	for n: int in range(_undo_at.size() - 1, -1, -1):
		_d[_undo_at[n]] = _undo_was[n]
	_undo_at.clear()
	_undo_was.clear()


# ---------------------------------------------------------------------------------------------------- where to look from

static func back(yaw: float, pitch: float) -> Vector3:
	return Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))


# points: what has to be in the picture. yaw0: the side the place is best looked at from (radians). wide: width / height of
# the picture. fill: the part of its width and height the track may take. Returns {pos, look, fov, seen}.
func best_view(points: PackedVector3Array, floor_y: float, yaw0: float, fov: float, wide: float, fill: Vector2, nearest: float, roofed: bool) -> Dictionary:
	var box: AABB = AABB(points[0], Vector3.ZERO)
	for p: Vector3 in points:
		box = box.expand(p)
	var look: Vector3 = box.get_center()
	look.y = floor_y + minf((box.end.y - floor_y) * 0.4, 1.6)
	var tv: float = tan(deg_to_rad(fov) * 0.5)
	# A few of them, to see whether anything stands before them.
	var eyes: PackedVector3Array = PackedVector3Array()
	var every: int = maxi(points.size() / 9, 1)
	for i: int in range(0, points.size(), every):
		eyes.append(points[i] + Vector3(0, 0.9 if points[i].y < floor_y + 0.9 else 0.0, 0))
	var best: Dictionary = {}
	var best_score: float = -INF
	for turn: float in [0.0, 20.0, -20.0, 40.0, -40.0, 60.0, -60.0, 80.0, -80.0, 100.0, -100.0, 120.0, -120.0, 140.0, -140.0, 160.0, -160.0, 180.0]:
		for lean: float in ([22.0, 15.0, 30.0] if roofed else [34.0, 42.0, 27.0, 52.0, 62.0]):
			var cheap: float = -absf(turn) / 180.0 * 0.8 - absf(lean - (22.0 if roofed else 34.0)) / 30.0 * 0.6
			if cheap + 3.4 <= best_score:
				continue
			var yaw: float = yaw0 + deg_to_rad(turn)
			var b: Vector3 = back(yaw, deg_to_rad(lean))
			var right: Vector3 = Vector3(cos(yaw), 0.0, -sin(yaw))
			var up: Vector3 = b.cross(right)
			var need: float = nearest
			for p: Vector3 in points:
				var q: Vector3 = p - look
				need = maxf(need, q.dot(b) + maxf(absf(q.dot(right)) / (tv * wide * fill.x), absf(q.dot(up)) / (tv * fill.y)))
			var dist: float = minf(need, reach(look, b, need + 0.6, 0.55) - 0.4)
			if dist < nearest * 0.5:
				continue
			var pos: Vector3 = look + b * dist
			var here: float = clear(pos)
			if here < 0.5:
				continue
			var use: float = fov
			var lost: int = 0
			if dist < need - 0.05:
				# No room to stand back: a wider picture instead.
				var t: float = tv
				for p: Vector3 in points:
					var q: Vector3 = p - look
					var depth: float = dist - q.dot(b)
					if depth < 0.5:
						lost += 1
						continue
					t = maxf(t, maxf(absf(q.dot(right)) / (wide * fill.x), absf(q.dot(up)) / fill.y) / depth)
				use = minf(rad_to_deg(atan(t)) * 2.0, 85.0)
			cheap += minf(here, 2.0) * 0.2 - (use - fov) / 30.0 - 2.0 * float(lost) / float(points.size())
			if cheap + 3.0 <= best_score:
				continue
			var seen: int = 0
			for e: Vector3 in eyes:
				var to: Vector3 = e - pos
				var length: float = to.length()
				if length < 1.5 or reach(pos, to / length, length - 0.8, 0.12, 0.0) >= length - 1.2:
					seen += 1
			var score: float = cheap + 3.0 * float(seen) / float(eyes.size())
			if score > best_score:
				best_score = score
				best = {"pos": pos, "look": look, "fov": use, "seen": float(seen) / float(eyes.size())}
	return best


# ---------------------------------------------------------------------------------------------------- the way there

# Points of a smooth way from a to b.
func path(a: Vector3, b: Vector3) -> PackedVector3Array:
	var need: float = clampf(minf(clear(a), clear(b)) * 0.9, 0.35, ROOM)
	if room(a, b, need) > 0.0:
		return PackedVector3Array([a, b])
	var raw: PackedVector3Array = _net_way(a, b)
	if raw.size() < 3:
		return PackedVector3Array([a, b])
	# Straight on wherever that is as free as the way round.
	var least: PackedFloat32Array = PackedFloat32Array()
	for i: int in raw.size() - 1:
		least.append(maxf(room(raw[i], raw[i + 1], 0.0), 0.1))
	var way: PackedVector3Array = PackedVector3Array([a])
	var at: int = 0
	while at < raw.size() - 1:
		var to: int = at + 1
		var tight: float = least[at]
		for j: int in range(at + 2, raw.size()):
			tight = minf(tight, least[j - 1])
			if room(raw[at], raw[j], minf(ROOM, tight * 0.97)) > 0.0:
				to = j
		way.append(raw[to])
		at = to
	return _round_off(way)


func _net_way(a: Vector3, b: Vector3) -> PackedVector3Array:
	var n: int = _pts.size()
	for end: int in 2:
		var p: Vector3 = b if end == 1 else a
		_net.add_point(n + end, p)
		# The free places nearest to it that it can see; from inside something, simply the nearest one.
		var near: Array = []
		for i: int in n:
			var d: float = p.distance_squared_to(_pts[i])
			if d < 2500.0:
				near.append([d, i])
		near.sort()
		var own: float = clear(p)
		var linked: int = 0
		for e: Array in near.slice(0, 60):
			if room(p, _pts[int(e[1])], clampf(own * 0.9, 0.1, 0.9)) > 0.0:
				_net.connect_points(n + end, int(e[1]))
				linked += 1
				if linked >= 8:
					break
		if linked == 0 and not near.is_empty():
			_net.connect_points(n + end, int(near[0][1]))
	# The net knows the map only: a straight that a piece of the track stands in is taken out for this flight.
	var ids: PackedInt64Array = _net.get_id_path(n, n + 1)
	var cut: Array = []
	for attempt: int in 12:
		var blocked: bool = false
		for i: int in ids.size() - 1:
			if i > 0 and i < ids.size() - 2 and room(_net.get_point_position(ids[i]), _net.get_point_position(ids[i + 1]), 0.45) <= 0.0:
				_net.disconnect_points(ids[i], ids[i + 1])
				cut.append([ids[i], ids[i + 1]])
				blocked = true
		if not blocked:
			break
		var other: PackedInt64Array = _net.get_id_path(n, n + 1)
		if other.is_empty():
			break
		ids = other
	for link: Array in cut:
		_net.connect_points(int(link[0]), int(link[1]))
	var out: PackedVector3Array = PackedVector3Array()
	for id: int in ids:
		out.append(_net.get_point_position(id))
	_net.remove_point(n)
	_net.remove_point(n + 1)
	return out


# The corners drawn into long bends, as far as the room allows.
func _round_off(way: PackedVector3Array) -> PackedVector3Array:
	var length: float = 0.0
	for i: int in way.size() - 1:
		length += way[i].distance_to(way[i + 1])
	var n: int = clampi(int(length / 1.5), 24, 110)
	var p: PackedVector3Array = resample(way, n)
	# The room on each stretch from point to point: a point is only moved where both its stretches stay as free.
	var c: PackedFloat32Array = PackedFloat32Array()
	for i: int in n - 1:
		c.append(room(p[i], p[i + 1], 0.0))
	for wide: int in [24, 12, 6, 3, 1]:
		for pass_: int in 4:
			for i: int in range(1, n - 1):
				var k: int = mini(wide, mini(i, n - 1 - i))
				var q: Vector3 = p[i].lerp((p[i - k] + p[i + k]) * 0.5, 0.6)
				var r0: float = room(p[i - 1], q, minf(ROOM, c[i - 1]))
				if r0 <= 0.0:
					continue
				var r1: float = room(q, p[i + 1], minf(ROOM, c[i]))
				if r1 <= 0.0:
					continue
				p[i] = q
				c[i - 1] = r0
				c[i] = r1
	return p


static func resample(way: PackedVector3Array, n: int) -> PackedVector3Array:
	var length: float = 0.0
	for i: int in way.size() - 1:
		length += way[i].distance_to(way[i + 1])
	var out: PackedVector3Array = PackedVector3Array()
	var i: int = 0
	var done: float = 0.0
	for k: int in n:
		var s: float = length * float(k) / float(n - 1)
		while i < way.size() - 2 and done + way[i].distance_to(way[i + 1]) < s:
			done += way[i].distance_to(way[i + 1])
			i += 1
		out.append(way[i].lerp(way[i + 1], clampf((s - done) / maxf(way[i].distance_to(way[i + 1]), 0.0001), 0.0, 1.0)))
	return out
