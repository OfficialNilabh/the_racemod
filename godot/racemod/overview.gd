extends Control
# The level seen from a free camera, shown behind the race menu and the track editor instead of the blurred FPV
# feed. Its own SubViewport shares the game's 3D world, so there is no fisheye, OSD or video-link effect on it.
# The camera orbits a target point: fly_to() flies from one view to the next on a way clear of everything
# (camera_nav.gd), orbit / pan / zoom are for the player.

const Game = preload("res://racemod/game.gd")
const Nav = preload("res://racemod/camera_nav.gd")

const GLIDE: float = 5.0

var viewport: SubViewport
var camera: Camera3D

var _container: SubViewportContainer
var _target: Vector3 = Vector3.ZERO
var _yaw: float = 0.0
var _pitch: float = 0.6
var _dist: float = 40.0
var _fov: float = 55.0
var _goal_target: Vector3 = Vector3.ZERO
var _goal_yaw: float = 0.0
var _goal_pitch: float = 0.6
var _goal_dist: float = 40.0
var _goal_fov: float = 55.0
var _lo: Vector3 = Vector3(-1000, -10, -1000)
var _hi: Vector3 = Vector3(1000, 100, 1000)
var _min_dist: float = 1.0
var _max_dist: float = 400.0
var _active: bool = false
# Orthographic view (numpad 5). A view snap (top / front / side) turns it on and orbiting turns it off again,
# like Blender's auto-perspective; a manual toggle stays as it is.
var _ortho: bool = false
var _snap_ortho: bool = false
# The free air of the map; without its file the camera glides straight, as it used to.
var nav: RefCounted
# Menu view: the player's own turning and zooming stops at things too (the editor's camera goes where its user wants).
var solid: bool = false
# The pieces of the shown track ([Transform3D, AABB]), kept clear of in flight.
var pieces: Array = []
# A flight under way: {pts, cum, length, t, time, yaw, pitch, run, side, spin}; empty when there is none.
var _flight: Dictionary = {}
var _replan: float = -1.0
var _waited: float = 0.0
var _pos: Vector3 = Vector3.ZERO
var _vel: Vector3 = Vector3.ZERO
var _spin: Vector2 = Vector2.ZERO          # how fast yaw and pitch turn in a flight, radians a second
# Distance the camera really stands at while something is in the way of the wanted one.
var _held: bool = false
var _shown: float = 40.0


func _init() -> void:
	name = "ZROverview"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_container = SubViewportContainer.new()
	_container.stretch = true
	_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_container)
	viewport = SubViewport.new()
	viewport.own_world_3d = false
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	viewport.positional_shadow_atlas_size = 2048
	_container.add_child(viewport)
	camera = Camera3D.new()
	camera.near = 0.08
	camera.far = 4000.0
	camera.current = true
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF      # moved picture by picture: drawn between two physics steps it stutters
	viewport.add_child(camera)
	visible = false


func set_active(on: bool) -> void:
	if _active == on:
		return
	_active = on
	visible = on
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if on:
		_apply()


func is_active() -> bool:
	return _active


# Limits for the player's camera: the target stays inside lo..hi, the distance inside the given range.
func set_limits(lo: Vector3, hi: Vector3, min_dist: float, max_dist: float) -> void:
	_lo = lo
	_hi = hi
	_min_dist = min_dist
	_max_dist = max_dist


func fly_to(pos: Vector3, look_at_point: Vector3, fov: float, instant: bool = false) -> void:
	var offset: Vector3 = pos - look_at_point
	var dist: float = maxf(offset.length(), 0.05)
	_goal_target = look_at_point
	_goal_dist = dist
	_goal_yaw = atan2(offset.x, offset.z)
	_goal_pitch = asin(clampf(offset.y / dist, -0.999, 0.999))
	_goal_fov = fov
	_held = false
	# Take the short way round.
	_yaw = _goal_yaw + wrapf(_yaw - _goal_yaw, -PI, PI)
	if instant:
		_flight = {}
		_target = _goal_target
		_dist = _goal_dist
		_yaw = _goal_yaw
		_pitch = _goal_pitch
		_fov = _goal_fov
		_vel = Vector3.ZERO
		_spin = Vector2.ZERO
		_apply()
	else:
		_take_off()


func is_flying() -> bool:
	return _active and not _flight.is_empty()


# The way from where the camera is now to the wanted view. Its speed at the moment of a new choice is carried over.
# Owner 2026-12-25: "work on the transition speed its too slow and there feels like a delay": it moves off at once and
# spends its time on arriving softly; a second or so between courts, under 1.7 s across the whole park.
func _take_off() -> void:
	_replan = -1.0
	if nav == null or not nav.ready or _ortho or not _active:
		_land()
		return
	var to: Vector3 = _goal_target + _back(_goal_yaw, _goal_pitch) * _goal_dist
	if _pos.distance_to(to) < 0.05 and absf(_yaw - _goal_yaw) < 0.01 and absf(_pitch - _goal_pitch) < 0.01:
		_land()
		return
	nav.put_pieces(pieces)
	var pts: PackedVector3Array = nav.path(_pos, to)
	nav.lift_pieces()
	var cum: PackedFloat32Array = PackedFloat32Array([0.0])
	for i: int in pts.size() - 1:
		cum.append(cum[i] + pts[i].distance_to(pts[i + 1]))
	var length: float = cum[-1]
	var turn: float = absf(_yaw - _goal_yaw) + absf(_pitch - _goal_pitch)
	var time: float = clampf(0.35 + 0.055 * sqrt(length) + 0.2 * turn, 0.45, 1.7)
	# What there is of the last flight's speed: along the new way it goes on, to the side it runs out.
	var ahead: Vector3 = (pts[1] - pts[0]).normalized()
	var along: float = maxf(_vel.dot(ahead), 0.0)
	_flight = {"pts": pts, "cum": cum, "length": length, "t": 0.0, "time": time,
		"yaw": _yaw, "pitch": _pitch, "fov": _fov, "to_yaw": _goal_yaw, "to_pitch": _goal_pitch, "to_fov": _goal_fov, "to_target": _goal_target, "to_dist": _goal_dist, "run": clampf(along * time / maxf(length, 0.1), 0.0, 4.0), "side": (_vel - ahead * along).limit_length(60.0) * time, "spin": _spin.limit_length(3.0) * time}


# A flight given up on the way, or already there: the view goes on from where the camera is now. (It went back to where it
# was before the flight for one picture, 36 m off, when the wheel was turned at the end of a flight.)
func _land() -> void:
	if _flight.is_empty():
		return
	_flight = {}
	_vel = Vector3.ZERO
	_spin = Vector2.ZERO
	_dist = _goal_dist
	_shown = _dist
	_target = _pos - _back(_yaw, _pitch) * _dist
	_at_target = _target
	_at_yaw = _yaw
	_at_pitch = _pitch


# The player turned or zoomed while the camera was still flying: it flies on, to the new view.
# The new way is planned when the mouse rests, at the latest after a fifth of a second.
func _redirect() -> bool:
	if _flight.is_empty():
		return false
	if _replan < 0.0:
		_waited = 0.0
	_replan = 0.05
	return true


func _fly(delta: float) -> void:
	var f: Dictionary = _flight
	# A hitch (the new track being built) does not make it leap.
	delta = minf(delta, 1.0 / 30.0)
	f["t"] = float(f["t"]) + delta
	var u: float = clampf(float(f["t"]) / float(f["time"]), 0.0, 1.0)
	# Off quickly, half the way after a third of the time, then a long soft stop. `left` is what an old speed still does.
	var rest: float = (1.0 - u) * (1.0 - u) * (1.0 - u)
	var left: float = u * rest * (1.0 - u)
	var pos: Vector3 = _at_length(float(f["length"]) * clampf(1.0 - rest * (1.0 - u) * (1.0 + 4.0 * u) + float(f["run"]) * left, 0.0, 1.0))
	pos += ((f["side"] as Vector3) * left).limit_length(nav.clear(pos) * 0.6)
	# The view turns from the old one to the new one, the short way round, a little behind the camera's way.
	var turned: float = 1.0 - rest * (1.0 + 3.0 * u)
	var spin: Vector2 = (f["spin"] as Vector2) * left
	var yaw: float = lerpf(float(f["yaw"]), float(f["to_yaw"]), turned) + spin.x
	var pitch: float = clampf(lerpf(float(f["pitch"]), float(f["to_pitch"]), turned) + spin.y, -PI * 0.5, PI * 0.5)
	if delta > 0.0:
		_spin = Vector2(yaw - _yaw, pitch - _pitch) / delta
	_yaw = yaw
	_pitch = pitch
	_fov = lerpf(float(f["fov"]), float(f["to_fov"]), turned)
	if delta > 0.0:
		_vel = (pos - _pos) / delta
	_pos = pos
	_place(pos)
	if u >= 1.0:
		_flight = {}
		_vel = Vector3.ZERO
		_spin = Vector2.ZERO
		_target = f["to_target"]
		_dist = f["to_dist"]
		_shown = _dist
		_at_target = _target
		_at_yaw = _yaw
		_at_pitch = _pitch
		_apply()
		if _replan >= 0.0:
			# Turned meanwhile: on to there.
			_clear_goal()
			_take_off()


func _at_length(s: float) -> Vector3:
	var pts: PackedVector3Array = _flight["pts"]
	var cum: PackedFloat32Array = _flight["cum"]
	var i: int = clampi(cum.bsearch(s) - 1, 0, pts.size() - 2)
	var u: float = clampf((s - cum[i]) / maxf(cum[i + 1] - cum[i], 0.0001), 0.0, 1.0)
	if pts.size() < 4:
		return pts[i].lerp(pts[i + 1], u)
	return pts[i].cubic_interpolate(pts[i + 1], pts[maxi(i - 1, 0)], pts[mini(i + 2, pts.size() - 1)], u)


func orbit(delta: Vector2) -> void:
	# Like Blender's middle mouse: the view turns with the mouse at once (0.4 degrees a pixel, turntable), no glide.
	if _snap_ortho:
		_ortho = false
		_snap_ortho = false
	_goal_yaw -= delta.x * deg_to_rad(0.4)
	_goal_pitch = clampf(_goal_pitch + delta.y * deg_to_rad(0.4), deg_to_rad(-90.0), deg_to_rad(90.0))
	if solid:
		# The menu's view stays above the ground.
		_goal_pitch = clampf(_goal_pitch, deg_to_rad(2.0), deg_to_rad(88.0))
	_settle()


func pan(delta: Vector2) -> void:
	# Like Blender's Shift + middle mouse: the view slides in the screen plane and the point under the cursor at the
	# target's depth stays under it.
	var per_pixel: float = _goal_dist * 2.0 * tan(deg_to_rad(_goal_fov) * 0.5) / maxf(size.y, 1.0)
	var right: Vector3 = Vector3(cos(_goal_yaw), 0.0, -sin(_goal_yaw))
	var up: Vector3 = _back(_goal_yaw, _goal_pitch).cross(right)
	_shift_target((-right * delta.x + up * delta.y) * per_pixel)
	_settle()


# Moves the point looked at, and the camera with it, as far as nothing is in the way of the camera.
func _shift_target(by: Vector3) -> void:
	var to: Vector3 = (_goal_target + by).clamp(_lo, _hi)
	if _blocks() and _flight.is_empty():
		by = to - _goal_target
		for part: Vector3 in [by, Vector3(by.x, 0.0, 0.0), Vector3(0.0, 0.0, by.z), Vector3(0.0, by.y, 0.0), Vector3.ZERO]:
			to = _goal_target + part
			if nav.room(_pos, _pos + part, 0.4) > 0.0:
				break
	_goal_target = to


# Does the player's own view stop at things now?
func _blocks() -> bool:
	return solid and nav != null and nav.ready and not _ortho


# Direct manipulation: the camera is where the mouse put it now (view snaps and fly_to still glide).
func _settle() -> void:
	_held = true
	if _redirect():
		return
	_yaw = _goal_yaw
	_pitch = _goal_pitch
	_target = _goal_target
	_dist = _goal_dist
	_fov = _goal_fov
	if _active:
		_apply()


# Snap the camera to a fixed view: yaw 0 looks north from the south (front), 90 looks west from the east (right),
# pitch 90 looks straight down with north up (top). Snapped views are orthographic.
func set_view(yaw_deg: float, pitch_deg: float, ortho: bool = true) -> void:
	_goal_yaw = deg_to_rad(yaw_deg)
	_yaw = _goal_yaw + wrapf(_yaw - _goal_yaw, -PI, PI)
	_goal_pitch = deg_to_rad(clampf(pitch_deg, -90.0, 90.0))
	if ortho and not _ortho:
		_ortho = true
		_snap_ortho = true


# Numpad 9: the opposite side (top view turns round).
func flip_view() -> void:
	set_view(rad_to_deg(_goal_yaw) + 180.0, rad_to_deg(_goal_pitch), false)


# Numpad 4/6/8/2: orbit in 15 degree steps.
func step_view(yaw_deg: float, pitch_deg: float) -> void:
	if _snap_ortho:
		_ortho = false
		_snap_ortho = false
	_goal_yaw += deg_to_rad(yaw_deg)
	_goal_pitch = clampf(_goal_pitch + deg_to_rad(pitch_deg), deg_to_rad(-90.0), deg_to_rad(90.0))


func toggle_ortho() -> void:
	_land()
	_ortho = not _ortho
	_snap_ortho = false
	_apply()


func is_ortho() -> bool:
	return _ortho


func set_ortho(on: bool) -> void:
	if on != _ortho:
		_land()
	_ortho = on
	_snap_ortho = false
	_apply()


# As Blender writes it in the corner of the view: "Top Orthographic", "User Perspective" ...
func view_title() -> String:
	var n: String = view_name()
	return (n if n != "" else "User") + (" Orthographic" if _ortho else " Perspective")


# World size of one screen pixel at this point (for things drawn a fixed number of pixels across).
func world_per_pixel(p: Vector3) -> float:
	var h: float = maxf(size.y, 1.0)
	if _ortho:
		return camera.size / h
	var depth: float = (p - camera.global_position).dot(-camera.global_transform.basis.z)
	return maxf(depth, 0.05) * 2.0 * tan(deg_to_rad(camera.fov) * 0.5) / h


func view_yaw() -> float:
	return rad_to_deg(_goal_yaw)


# "Top", "Front", "Right", "Back", "Left" when the camera sits on a snapped view, otherwise "".
func view_name() -> String:
	var pitch: float = rad_to_deg(_goal_pitch)
	var yaw: float = wrapf(rad_to_deg(_goal_yaw), -180.0, 180.0)
	if pitch > 89.5:
		return "Top"
	if pitch < -89.5:
		return "Bottom"
	if absf(pitch) > 0.5:
		return ""
	for v in [[0.0, "Front"], [90.0, "Right"], [180.0, "Back"], [-180.0, "Back"], [-90.0, "Left"]]:
		if absf(yaw - float(v[0])) < 0.5:
			return str(v[1])
	return ""


func move(direction: Vector2, delta: float) -> void:
	var right: Vector3 = Vector3(cos(_goal_yaw), 0.0, -sin(_goal_yaw))
	var forward: Vector3 = Vector3(-sin(_goal_yaw), 0.0, -cos(_goal_yaw))
	_shift_target((right * direction.x + forward * direction.y) * _goal_dist * 0.9 * delta)


func zoom(steps: float) -> void:
	if _blocks() and _held and _flight.is_empty() and steps > 0.0:
		_goal_dist = minf(_goal_dist, _shown)          # held off by something: closer from where the camera is
	_goal_dist = clampf(_goal_dist * pow(0.87, steps), _min_dist, _max_dist)
	_held = true
	if _redirect():
		return
	_dist = _goal_dist
	if _active:
		_apply()


# Blender's dolly (the zoom button dragged with the left mouse, Ctrl + middle-drag): the view moves forward and back.
# Near the point it orbits round it does not stop: that point travels along with the view, so it can fly on through.
func dolly(steps: float) -> void:
	var near: float = maxf(_min_dist, 2.0)
	var want: float = _goal_dist * pow(0.87, steps)
	if want < near:
		var forward: Vector3 = -_back(_goal_yaw, _goal_pitch)
		_shift_target(forward * (near - want))
		want = near
	_goal_dist = clampf(want, _min_dist, _max_dist)
	_settle()


# The view as it stands, and back to it at once (the builder after a test flight).
func view_state() -> Dictionary:
	return {"target": _goal_target, "yaw": _goal_yaw, "pitch": _goal_pitch, "dist": _goal_dist, "fov": _goal_fov, "ortho": _ortho, "snap": _snap_ortho}


func restore_view(s: Dictionary) -> void:
	if s.is_empty():
		return
	_flight = {}
	_replan = -1.0
	_goal_target = s["target"]
	_goal_yaw = float(s["yaw"])
	_goal_pitch = float(s["pitch"])
	_goal_dist = clampf(float(s["dist"]), _min_dist, _max_dist)
	_goal_fov = float(s["fov"])
	_target = _goal_target
	_yaw = _goal_yaw
	_pitch = _goal_pitch
	_dist = _goal_dist
	_fov = _goal_fov
	_shown = _dist
	_ortho = bool(s["ortho"])
	_snap_ortho = bool(s["snap"])
	_apply()


# Where the camera is and what it looks at now (the goal it is gliding to).
func current_shot() -> Dictionary:
	var offset: Vector3 = Vector3(sin(_goal_yaw) * cos(_goal_pitch), sin(_goal_pitch), cos(_goal_yaw) * cos(_goal_pitch)) * _goal_dist
	return {"pos": _goal_target + offset, "look": _goal_target, "fov": _goal_fov}


func focus(point: Vector3) -> void:
	_goal_target = point.clamp(_lo, _hi)


func target() -> Vector3:
	return _goal_target


# Blender's View Selected (the . key): glides round to look at a sphere of this radius, the view's angle kept.
func frame(centre: Vector3, radius: float) -> void:
	_goal_target = centre.clamp(_lo, _hi)
	var half: float = deg_to_rad(clampf(_goal_fov, 20.0, 120.0)) * 0.5
	_goal_dist = clampf(maxf(radius, 0.3) / sin(half) * 1.15, _min_dist, _max_dist)


func _process(delta: float) -> void:
	if not _active:
		return
	if _replan >= 0.0 and not _flight.is_empty():
		_replan -= delta
		_waited += delta
		if _replan < 0.0 or _waited > 0.2:
			_clear_goal()
			_take_off()
	if not _flight.is_empty():
		_fly(delta)
		return
	_replan = -1.0
	_blend = 1.0 - exp(-9.0 * delta)
	_step = delta
	var k: float = 1.0 - exp(-GLIDE * delta)
	_target = _target.lerp(_goal_target, k)
	_dist = lerpf(_dist, _goal_dist, k)
	_yaw = lerpf(_yaw, _goal_yaw, k)
	_pitch = lerpf(_pitch, _goal_pitch, k)
	_fov = lerpf(_fov, _goal_fov, k)
	_apply()
	_step = 0.0
	_blend = 0.0


static func _back(yaw: float, pitch: float) -> Vector3:
	return Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))


func _apply() -> void:
	# Built from yaw and pitch directly so straight down (top view) keeps north up instead of spinning.
	var back: Vector3 = _back(_yaw, _pitch)
	camera.fov = clampf(_fov, 20.0, 120.0)
	camera.near = 0.08
	var dist: float = _dist
	if _ortho:
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.size = maxf(2.0 * _dist * tan(deg_to_rad(camera.fov) * 0.5), 0.05)
		# Back off so nothing between the camera and the target is cut away; the view size sets the zoom.
		dist = _dist + 80.0
		# In a hall the roof and the wall before the room are left out of the picture.
		if room_box.size != Vector3.ZERO:
			camera.near = maxf(dist - _way_out(_target, back), 0.08)
	else:
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		if _blocks() and _held:
			_hold_off()
			back = _back(_yaw, _pitch)
			dist = _shown
	_shown = dist
	_at_yaw = _yaw
	_at_pitch = _pitch
	_at_target = _target
	_pos = _target + back * dist
	_place(_pos)


func _place(pos: Vector3) -> void:
	var back: Vector3 = _back(_yaw, _pitch)
	var right: Vector3 = Vector3(cos(_yaw), 0.0, -sin(_yaw))
	if camera.projection == Camera3D.PROJECTION_PERSPECTIVE:
		camera.fov = clampf(_fov, 20.0, 120.0)
	camera.global_transform = Transform3D(Basis(right, back.cross(right), back), pos)


# The room of a roofed place (world box; empty outdoors).
var room_box: AABB = AABB()
var _blend: float = 1.0
var _step: float = 0.016
var _pushed: float = 0.0           # how far the player has pushed on against something with no way past it, metres


# From p along `dir`: metres to the side of the room.
func _way_out(p: Vector3, dir: Vector3) -> float:
	var out: float = 400.0
	for axis: int in 3:
		if absf(dir[axis]) > 0.2:
			var face: float = room_box.end[axis] if dir[axis] > 0.0 else room_box.position[axis]
			out = minf(out, (face - p[axis]) / dir[axis])
	return maxf(out, 0.1)


# Where the camera stood last (what _hold_off starts from).
var _at_yaw: float = 0.0
var _at_pitch: float = 0.0
var _at_target: Vector3 = Vector3.ZERO
const KEEP: float = 0.45          # room the camera keeps from things while the player turns it, metres


# The player turns, moves or zooms the menu's view: the camera goes there in small steps. Where something is in its place it
# slides along it, nearer or farther, whichever is less; it never passes to the other side of a thing, and where there is
# no way on it stays. When the way is free again it goes back to the distance asked for. Sliding takes its time: what is
# left of the turn follows in the next frames.
func _hold_off() -> void:
	var from_yaw: float = _yaw + wrapf(_at_yaw - _yaw, -PI, PI)
	var arc: float = (absf(_yaw - from_yaw) + absf(_pitch - _at_pitch)) * _shown + _target.distance_to(_at_target)
	var steps: int = clampi(ceili(arc / 0.3), 1, 200)
	var far: float = maxf(_dist * 1.35, _dist + 4.0)
	var near: float = minf(_min_dist, _dist)
	var budget: float = maxf(arc, maxf(_shown, 8.0) * minf(_step, 0.033))
	var slid: bool = false
	var start: Vector3 = _pos
	# The last place that was free on the way.
	var was: Array = [_at_target, from_yaw, _at_pitch, _back(from_yaw, _at_pitch)]
	for i: int in range(1, steps + 1):
		var u: float = float(i) / float(steps)
		var now: Array = [_at_target.lerp(_target, u), lerpf(from_yaw, _yaw, u), lerpf(_at_pitch, _pitch, u), null]
		var back: Vector3 = _back(now[1], now[2])
		now[3] = back
		var target: Vector3 = now[0]
		var free: float = _shown
		if nav.clear(target + back * _shown) < KEEP:
			free = -1.0
			var open: Array = [true, true]
			var off: float = 0.1
			while off < 25.0 and free < 0.0 and (open[0] or open[1]):
				for side: int in 2:
					var d: float = _shown + off * (1.0 if side == 1 else -1.0)
					# Nearer or farther where it stands, then across.
					var on: Vector3 = (was[0] as Vector3) + (was[3] as Vector3) * d
					open[side] = open[side] and d >= near and d <= far and nav.clear(on) >= KEEP * 0.6
					if open[side] and nav.clear(target + back * d) >= KEEP and nav.room(on, target + back * d, KEEP * 0.6) > 0.0:
						free = d
						break
				off += 0.1
		if free < 0.0:
			# No way on: the view stays at the last free place, or goes round the thing when the player keeps on.
			var turn: Vector2 = Vector2(_yaw - from_yaw, _pitch - _at_pitch)
			_goal_target = was[0]
			_goal_yaw = was[1]
			_goal_pitch = was[2]
			_stand(was)
			_pushed += arc
			if _pushed > maxf(1.0, _shown * 0.05) and absf(turn.x) > absf(turn.y):
				_pushed = 0.0
				_go_round(signf(turn.x))
			return
		if absf(free - _shown) > budget:
			# Along the thing first; the rest of the turn waits.
			_shown += signf(free - _shown) * budget
			_stand(was)
			return
		slid = slid or free != _shown
		# Round a corner in one picture would look like a way through it.
		if slid and i > 1 and nav.room(start, target + back * free, 0.12) <= 0.0:
			_stand(was)
			return
		budget -= absf(free - _shown)
		_shown = free
		was = now
	if arc > 0.01:
		_pushed = 0.0
	# Towards the distance asked for, as far as the way there is free.
	var line: Vector3 = _back(_yaw, _pitch)
	var to: float = lerpf(_shown, _dist, _blend if absf(_dist - _shown) > 0.01 else 1.0)
	to = clampf(to, _shown - maxf(_shown, 8.0) * _step, _shown + maxf(_shown, 8.0) * _step)
	var way: float = signf(to - _shown)
	while absf(to - _shown) > 0.0001:
		var next: float = _shown + way * minf(0.2, absf(to - _shown))
		if nav.clear(_target + line * next) < KEEP:
			break
		_shown = next


# The next free view on that side of what is in the way (at most 80 degrees on), flown to.
func _go_round(side: float) -> void:
	for degrees: int in range(4, 81, 4):
		var yaw: float = _yaw + side * deg_to_rad(degrees)
		var back: Vector3 = _back(yaw, _pitch)
		var d: float = nav.reach(_target, back, _dist + 0.6, 0.6) - 0.6
		if d >= minf(_dist * 0.6, _shown * 0.8) and d >= minf(_min_dist, _dist) and nav.clear(_target + back * d) >= KEEP + 0.1:
			_goal_yaw = yaw
			_goal_dist = d
			_take_off()
			return


func _stand(place: Array) -> void:
	_target = place[0]
	_yaw = place[1]
	_pitch = place[2]


# A wanted view the player turned to in flight: moved to the nearest distance where the camera can stand, as when it is turned
# without a flight (_hold_off); where there is none it looks from higher up. Something between it and the middle of the view does
# not matter: the flight goes round it.
func _clear_goal() -> void:
	if not _blocks():
		return
	var far: float = maxf(_goal_dist * 1.35, _goal_dist + 4.0)
	var near: float = maxf(minf(_min_dist, _goal_dist), _goal_dist * 0.5)
	var pitch: float = _goal_pitch
	while pitch <= maxf(_goal_pitch, deg_to_rad(88.0)):
		var back: Vector3 = _back(_goal_yaw, pitch)
		var off: float = 0.0
		while off <= maxf(far - _goal_dist, _goal_dist - near):
			for d: float in [_goal_dist - off, _goal_dist + off]:
				if d >= near and d <= far and nav.clear(_goal_target + back * d) >= KEEP + 0.1:
					_goal_dist = d
					_goal_pitch = pitch
					return
			off += 0.2
		pitch += deg_to_rad(4.0)
	if not _flight.is_empty():
		# Nowhere: on to where it was going.
		_goal_target = _flight["to_target"]
		_goal_yaw = _flight["to_yaw"]
		_goal_pitch = _flight["to_pitch"]
		_goal_dist = _flight["to_dist"]


# Where the pointer is, in this control's local coordinates. `pointer_override` lets an automated check point at
# a spot without owning the real mouse.
var pointer_override: Variant = null


func pointer() -> Vector2:
	if pointer_override is Vector2:
		return pointer_override
	return get_local_mouse_position()


func pointer_global() -> Vector2:
	if pointer_override is Vector2:
		return get_global_transform() * (pointer_override as Vector2)
	return get_global_mouse_position()


# Ray from the camera through a point given in this control's local coordinates: [origin, direction].
func ray(local_pos: Vector2) -> Array:
	var vp_size: Vector2 = Vector2(viewport.size)
	var p: Vector2 = local_pos
	if size.x > 0.0 and size.y > 0.0:
		p = local_pos * vp_size / size
	return [camera.project_ray_origin(p), camera.project_ray_normal(p)]


func unproject(world: Vector3) -> Vector2:
	var p: Vector2 = camera.unproject_position(world)
	var vp_size: Vector2 = Vector2(viewport.size)
	if vp_size.x > 0.0 and vp_size.y > 0.0:
		p = p * size / vp_size
	return p


func is_behind(world: Vector3) -> bool:
	return camera.is_position_behind(world)
