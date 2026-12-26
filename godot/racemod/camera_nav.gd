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


# points: what has to be in the picture. faces: [middle, normal, half its size] of every opening of the race order. yaw0: the
# side the place itself is best looked at from (radians). wide: width / height of the picture. free: the part of the picture no
# panel covers, -1..1 to the right and up. sun: where the light comes from (or ZERO). Returns {pos, look, fov, seen}.
# Owner 2026-12-26: "preview angles for the tracks can be improved too": of all sides the one that shows the openings from the
# front, side by side and lit, with the track as large as the free part of the picture lets it be, and in the middle of it.
func best_view(points: PackedVector3Array, faces: Array, floor_y: float, yaw0: float, fov: float, wide: float, free: Rect2, nearest: float, roofed: bool, sun: Vector3 = Vector3.ZERO) -> Dictionary:
	var box: AABB = AABB(points[0], Vector3.ZERO)
	for p: Vector3 in points:
		box = box.expand(p)
	var mid: Vector3 = box.get_center()
	mid.y = floor_y + minf((box.end.y - floor_y) * 0.4, 1.6)
	# A few of them, to see whether anything stands before them.
	var eyes: PackedVector3Array = PackedVector3Array()
	for i: int in range(0, faces.size(), maxi(faces.size() / 10, 1)):
		eyes.append(faces[i][0])
	for i: int in range(0, points.size(), maxi(points.size() / 5, 1)):
		eyes.append(points[i] + Vector3(0, 0.9 if points[i].y < floor_y + 0.9 else 0.0, 0))
	points = _outermost(points)
	var some: Array = []
	for i: int in range(0, faces.size(), maxi(ceili(faces.size() / 16.0), 1)):
		some.append(faces[i])
	faces = some
	var span: float = maxf(Vector2(box.size.x, box.size.z).length(), nearest)
	var light: Vector2 = Vector2(sun.x, sun.z).normalized()
	var leans: Array = [22.0, 15.0, 30.0] if roofed else [32.0, 26.0, 40.0, 50.0]
	# What can be told from the shape of the track alone, for every side; the best of them are then tried in the place.
	var sides: Array = []
	for step: int in 24:
		var yaw: float = yaw0 + deg_to_rad(15.0 * step)
		for lean: float in leans:
			var b: Vector3 = back(yaw, deg_to_rad(lean))
			var fit: Vector3 = _fit(points, mid, yaw, b, fov, wide, free, nearest)
			var pos: Vector3 = mid + b * fit.z + _side(yaw) * fit.x + b.cross(_side(yaw)) * fit.y
			var score: float = -absf(wrapf(yaw - yaw0, -PI, PI)) / PI * 0.25 - absf(lean - float(leans[0])) / 30.0 * 0.5 - 0.7 * log(fit.z / span)
			score += 0.2 * light.dot(Vector2(b.x, b.z).normalized()) + 2.2 * _front(faces, pos, yaw, b)
			sides.append([score, yaw, b, fit])
	sides.sort_custom(func(a: Array, c: Array) -> bool: return a[0] > c[0])
	var best: Dictionary = {}
	var best_score: float = -INF
	for s: Array in sides:
		if float(s[0]) + 4.4 <= best_score:
			break
		var b: Vector3 = s[2]
		var way: Array = _way_back(s[3], mid, s[1], b)
		var use: float = fov
		while float(way[2]) < float(way[1]) - 0.05 and use < 84.0:
			# No room to stand back: a wider picture instead.
			use = minf(use + 5.0, 85.0)
			way = _way_back(_fit(points, mid, s[1], b, use, wide, free, nearest * 0.5), mid, s[1], b)
		var dist: float = minf(way[1], way[2])
		if dist < nearest * 0.5:
			continue
		var pos: Vector3 = (way[0] as Vector3) + b * dist
		var here: float = clear(pos)
		if here < 0.5:
			continue
		var score: float = float(s[0]) + minf(here, 2.0) * 0.2 - (use - fov) / 30.0 - 4.0 * maxf(float(way[1]) / dist - 1.0, 0.0)
		if score + 4.0 <= best_score:
			continue
		var seen: int = 0
		for e: Vector3 in eyes:
			var to: Vector3 = e - pos
			var length: float = to.length()
			if length < 1.5 or reach(pos, to / length, length - 0.8, 0.12, 0.0) >= length - 1.2:
				seen += 1
		score += 4.0 * float(seen) / float(eyes.size())
		if score > best_score:
			score -= 2.5 * _crowded(pos, s[1], b, use, wide, dist)
		if score > best_score:
			best_score = score
			# The point the player's camera turns round: ahead, at the height of the gates.
			best = {"pos": pos, "look": way[0], "fov": use, "seen": float(seen) / float(eyes.size())}
	return best


# The view's own axis for a fit: [the point on it at the height of `mid`, how far back from there the camera should stand, how far
# it can].
func _way_back(fit: Vector3, mid: Vector3, yaw: float, b: Vector3) -> Array:
	var right: Vector3 = _side(yaw)
	var off: Vector3 = right * fit.x + b.cross(right) * fit.y
	var foot: Vector3 = mid + off - b * (off.y / b.y)
	var dist: float = fit.z + off.y / b.y
	return [foot, dist, reach(foot, b, dist + 0.6, 0.55) - 0.4]


# 0..1: how much of the picture is taken up by things close to the camera, a roof or a tree before the track.
func _crowded(pos: Vector3, yaw: float, b: Vector3, fov: float, wide: float, dist: float) -> float:
	var right: Vector3 = _side(yaw)
	var up: Vector3 = b.cross(right)
	var tv: float = tan(deg_to_rad(fov) * 0.5)
	var near: int = 0
	for x: float in [-0.7, -0.35, 0.0, 0.35, 0.7, 0.95]:
		for y: float in [-0.75, -0.3, 0.15]:
			var dir: Vector3 = (right * (x * tv * wide) + up * (y * tv) - b).normalized()
			# Not as far as the ground.
			var most: float = minf(dist * 0.45, 0.8 * b.y * dist / maxf(-dir.y, 0.01))
			if reach(pos, dir, most, 0.12, 0.6) < most - 0.3:
				near += 1
	return near / 18.0


# The points that stick out furthest, to one side or another: only they decide how far back the camera has to stand.
static func _outermost(points: PackedVector3Array) -> PackedVector3Array:
	if points.size() < 60:
		return points
	var out: PackedVector3Array = PackedVector3Array()
	for lean: float in [-0.9, -0.3, 0.3, 0.9]:
		for turn: int in 14:
			var dir: Vector3 = back(TAU * turn / 14.0, lean)
			var most: float = -INF
			var at: Vector3
			for p: Vector3 in points:
				var d: float = p.dot(dir)
				if d > most:
					most = d
					at = p
			if not out.has(at):
				out.append(at)
	return out


static func _side(yaw: float) -> Vector3:
	return Vector3(cos(yaw), 0.0, -sin(yaw))


# How far back along b, and how far to the side and up of `mid`, the camera has to stand for all points to be inside `free`, and
# in the middle of it: {x: side, y: up, z: distance}.
func _fit(points: PackedVector3Array, mid: Vector3, yaw: float, b: Vector3, fov: float, wide: float, free: Rect2, nearest: float) -> Vector3:
	var right: Vector3 = _side(yaw)
	var up: Vector3 = b.cross(right)
	var tv: float = tan(deg_to_rad(fov) * 0.5)
	var lo: Vector2 = free.position * Vector2(tv * wide, tv)
	var hi: Vector2 = free.end * Vector2(tv * wide, tv)
	var most: Vector2 = Vector2(-INF, -INF)
	var least: Vector2 = Vector2(INF, INF)
	var near: float = -INF
	for p: Vector3 in points:
		var q: Vector3 = p - mid
		var at: Vector2 = Vector2(q.dot(right), q.dot(up))
		var z: float = q.dot(b)
		most = most.max(at + hi * z)
		least = least.min(at + lo * z)
		near = maxf(near, z)
	var need: Vector2 = (most - least) / (hi - lo)
	var dist: float = maxf(maxf(need.x, need.y), maxf(nearest, near + 0.5))
	var c: Vector2 = ((most - hi * dist) + (least - lo * dist)) * 0.5
	return Vector3(c.x, c.y, dist)


# 0..1: how much the openings are seen from the front, and not one behind the other.
func _front(faces: Array, pos: Vector3, yaw: float, b: Vector3) -> float:
	if faces.is_empty():
		return 0.0
	var right: Vector3 = _side(yaw)
	var up: Vector3 = b.cross(right)
	var at: PackedVector3Array = PackedVector3Array()
	var sum: float = 0.0
	for f: Array in faces:
		var to: Vector3 = pos - (f[0] as Vector3)
		var depth: float = maxf(to.dot(b), 0.2)
		at.append(Vector3(-to.dot(right) / depth, -to.dot(up) / depth, float(f[2]) / depth))
		sum += smoothstep(0.12, 0.72, absf(to.normalized().dot(f[1])))
	var hidden: float = 0.0
	for i: int in at.size():
		var worst: float = 0.0
		for j: int in at.size():
			if i != j and (faces[i][0] as Vector3).distance_to(faces[j][0]) > 2.6 * (float(faces[i][2]) + float(faces[j][2])):
				worst = maxf(worst, 1.0 - Vector2(at[i].x - at[j].x, at[i].y - at[j].y).length() / (at[i].z + at[j].z))
		hidden += worst
	return (sum - 0.45 * hidden) / float(faces.size())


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
