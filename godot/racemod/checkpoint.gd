extends Node3D
# One timed opening of a track. The game's TrackHandler creates these (through GateTypes["zr_cp"]), places them
# with a position / rotation / scale triple and drives them with set_active / set_inactive / set_finish, exactly
# like its own gates. The gate MODEL is not here: it stands in the level already (course.gd), so a race reset only
# rebuilds these light triggers.
#   scale.x, scale.y = opening width and height in metres, scale.z = shape (1 rectangle, 2 round, 3 arch),
#   plus 10 when it counts in both directions, plus 100 for a flag passed like a gate (racing: its cloth's edge lights
#   up instead of the rectangle, see course.flag_outline).
#   Local +Z is the direction of flight.
# A pass can have more faces than this one (course.more_faces: the L and V shaped passes of RaceGOW diagrams): in through
# any of them and out through any of them counts, and all of them light up.

const SHADER: Shader = preload("res://racemod/checkpoint.gdshader")

# Same trigger geometry as the game's gates: through the first box, then into the second within half a second. The half
# second counts from LEAVING the first box, not from entering it as in the game's gates: a pilot who cruises along just in
# front of an opening and then turns through it (slow laps of the RaceGOW structures) is longer than that in the first box.
const THICKNESS: float = 0.184
const START_Z: float = -0.13
const END_Z: float = 0.118
const PASS_WINDOW_MS: int = 500

var size: Vector2 = Vector2(1.5, 1.5)
var shape: int = 1
# Counts whichever way it is crossed (scale.z code + 10). Used where a published sequence shows the plane but
# not reliably the direction through it.
var both_ways: bool = false
# A flag's cloth-edge highlight shown instead of the rectangle band (set by flags.gd before adding a flag pass panel;
# found by position for a flag gate in TrackHandler's race).
var outline: Node3D = null
var flag_gate: bool = false
# Held dark while the game's replay plays (replay.gd lights gates of its own then); the race state is kept.
var hold: bool = false
# One of the replay's: a light, no drone is counted. Set before it is added.
var lights_only: bool = false

var _entered_at: int = 0
var _end_at: int = 0
# Line QA r4 2026-12-22 (IO 2025 Main Stage slots 7 and 9 are one gate flown twice the same way; JDL 2024 R2 Misato
# flies one opening and then the same opening back): a checkpoint made the next gate while the drone is still in its
# trigger counted at once off the same crossing (the START entry stamped while it was the previous gate). And after a
# respawn (G, R, T) an entry the teleport itself caused could count. Now such a checkpoint first waits until the drone
# is clear of its plane (an entry with the drone more than CLEAR_Z off it), so only a new crossing counts.
const CLEAR_Z: float = 0.2
# Clear of it sideways: this far outside the opening. (0.3 m until 2026-12-29: half a cell of a RaceGOW structure, so a
# pilot who came round the leg beside a level gate just under its height was never clear and the gate never counted.)
const CLEAR_SIDE: float = 0.12
const GROUP: String = "zr_checkpoint"
var _wait_clear: bool = false
var _clear_frames: int = 0
var _on_passed: Callable = Callable()
var _front: MeshInstance3D
var _back: MeshInstance3D
var _more: Array = []                   # [[frame seen from this one, size]]
var _more_mesh: Array[MeshInstance3D] = []
var _start_areas: Array[Area3D] = []
var _end_areas: Array[Area3D] = []
var _light: OmniLight3D


func _ready() -> void:
	size = Vector2(maxf(scale.x, 0.1), maxf(scale.y, 0.1))
	var code: int = int(round(scale.z))
	flag_gate = code >= 100
	code = code % 100
	both_ways = code >= 10
	shape = clampi(code % 10, 1, 3)
	scale = Vector3.ONE

	add_to_group(GROUP)
	set_physics_process(false)
	_make_area("GateStart", START_Z, size, Transform3D.IDENTITY)
	_make_area("GateEnd", END_Z, size, Transform3D.IDENTITY)

	if flag_gate and outline == null:
		outline = _find_outline()
	_front = _make_face(false, size, Transform3D.IDENTITY)
	_back = _make_face(true, size, Transform3D.IDENTITY)
	var course: Node = get_tree().get_first_node_in_group("zr_course")
	for more: Array in course.call("more_faces", global_transform) if course != null else []:
		var xf: Transform3D = global_transform.affine_inverse() * (more[0] as Transform3D)
		_more.append([xf, more[1]])
		_make_area("GateStart%d" % (_more.size() + 1), START_Z, more[1], xf)
		_make_area("GateEnd%d" % (_more.size() + 1), END_Z, more[1], xf)
		_more_mesh.append(_make_face(false, more[1], xf))
		_more_mesh.append(_make_face(true, more[1], xf))
	_light = OmniLight3D.new()
	_light.light_color = Color(0.25, 0.95, 1.0)
	_light.light_energy = 1.6
	_light.omni_range = maxf(size.x, size.y) * 0.9 + 0.5
	_light.shadow_enabled = false
	_light.visible = false
	add_child(_light)
	_show(false, false)


func _make_area(node_name: String, z: float, face: Vector2, xf: Transform3D) -> void:
	var area: Area3D = Area3D.new()
	area.name = node_name
	area.transform = xf * Transform3D(Basis.IDENTITY, Vector3(0, 0, z))
	area.monitorable = false
	area.monitoring = not lights_only
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(face.x, face.y, THICKNESS)
	cs.shape = box
	area.add_child(cs)
	add_child(area)
	if z < 0.0:
		_start_areas.append(area)
		area.body_entered.connect(_start_entered)
		area.body_exited.connect(_start_left)
	else:
		_end_areas.append(area)
		area.body_entered.connect(_end_entered)
		area.body_exited.connect(_end_left)


# A drone that turned round so close to the opening that it never left the trigger in front of it enters nothing new on
# its way through (RaceGOW 5 Track 5: under the bar and straight back under it): it is in there, that is as good.
func _inside(areas: Array[Area3D], body: Node3D) -> bool:
	for area: Area3D in areas:
		if area.monitoring and area.overlaps_body(body):
			return true
	return false


func _make_face(back: bool, face: Vector2, xf: Transform3D) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Back" if back else "Front"
	var quad: QuadMesh = QuadMesh.new()
	quad.size = face
	mi.mesh = quad
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("opening", face)
	mat.set_shader_parameter("round_shape", shape == 2)
	mat.set_shader_parameter("arch_shape", shape == 3)
	mat.set_shader_parameter("wrong_way", back and not both_ways)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A QuadMesh faces +Z. The pilot comes from -Z, so the front face looks back at them.
	mi.transform = xf * (Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -0.01)) if not back else Transform3D(Basis.IDENTITY, Vector3(0, 0, 0.01)))
	add_child(mi)
	return mi


func _exit_tree() -> void:
	if outline != null and is_instance_valid(outline):
		outline.visible = false


# The flag outline (course.gd) whose flag opening is where this checkpoint stands.
func _find_outline() -> Node3D:
	if not is_inside_tree():
		return null
	var best: Node3D = null
	var best_d: float = 0.1
	for node: Node in get_tree().get_nodes_in_group("zr_flag_outline"):
		if node.is_queued_for_deletion():
			continue                       # of the course that stood here until now
		for c: Variant in (node as Node3D).get_meta("openings", []):
			var d: float = (c as Vector3).distance_to(global_position)
			if d < best_d:
				best_d = d
				best = node as Node3D
	return best


func set_hold(on: bool) -> void:
	hold = on
	if on:
		for mi: MeshInstance3D in [_front, _back] + _more_mesh:
			if mi != null:
				mi.visible = false
		if _light != null:
			_light.visible = false
		if outline != null and is_instance_valid(outline):
			outline.visible = false
	else:
		_show(_on_passed.is_valid(), _finish)


func _show(active: bool, finish: bool) -> void:
	if hold:
		return
	# The course rebuilt its flags (a track shown for a replay and back): find this flag's outline again.
	if flag_gate and (outline == null or not is_instance_valid(outline) or outline.is_queued_for_deletion()):
		outline = _find_outline()
	if outline != null and is_instance_valid(outline):
		outline.visible = active
		for mi: Node in outline.get_children():
			if mi is MeshInstance3D:
				((mi as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("finish", finish)
	for mi: MeshInstance3D in [_front, _back] + _more_mesh:
		if mi == null:
			continue
		mi.visible = active and (outline == null or not is_instance_valid(outline))
		var mat: ShaderMaterial = mi.material_override as ShaderMaterial
		mat.set_shader_parameter("finish", finish)
	if _light != null:
		_light.visible = active


# Is the drone (body) near this checkpoint's plane, inside its opening's reach (not yet clear of the last crossing)?
func _near_plane(body: Node3D) -> bool:
	if body == null or not is_instance_valid(body) or not is_inside_tree():
		return false
	var q: Vector3 = global_transform.affine_inverse() * body.global_position
	for face: Array in [[Transform3D.IDENTITY, size]] + _more:
		var p: Vector3 = (face[0] as Transform3D).affine_inverse() * q
		if absf(p.z) < CLEAR_Z and absf(p.x) <= face[1].x * 0.5 + CLEAR_SIDE and absf(p.y) <= face[1].y * 0.5 + CLEAR_SIDE:
			return true
	return false


# Entries are not counted while waiting for the drone to get clear (see _wait_clear); true when this one may count.
# (Builder b10 2026-12-22: the wait ended at the first entry seen with the drone clear - a step that carried the drone
# from just before the plane to clear past it, 0.4 m at the respawn probe's speed, released it and counted that very
# crossing: IO 2025 slot 9 off slot 7's pass. Now only a physics frame that finds the drone clear ends the wait, before
# any entry of the next step; entries while waiting never count.)
func _may_count(_body: Node3D) -> bool:
	if not _wait_clear:
		return true
	_entered_at = 0
	_end_at = 0
	return false


func _start_wait() -> void:
	_entered_at = 0
	_end_at = 0
	_wait_clear = true
	_clear_frames = 0
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	if not _wait_clear:
		set_physics_process(false)
		return
	# (Two frames running: a teleport that lands just after the signal is seen where it lands.)
	var body: Node3D = _player()
	_clear_frames = _clear_frames + 1 if body == null or not _near_plane(body) else 0
	if _clear_frames >= 2:
		_wait_clear = false
		set_physics_process(false)


# The drone was teleported (main.gd: the player's "teleported" signal - G, R, T, a crash reset): nothing entered
# before counts, and an entry the landing itself causes waits for the drone to get clear first.
func on_teleported() -> void:
	_start_wait()


func _start_entered(body: Node3D) -> void:
	if body.name != "Player":
		return
	if not _may_count(body):
		return
	var now: int = Time.get_ticks_msec()
	if both_ways and ((_end_at != 0 and now - _end_at <= PASS_WINDOW_MS) or _inside(_end_areas, body)):
		_entered_at = 0
		_end_at = 0
		if _on_passed.is_valid():
			_on_passed.call()
		return
	_entered_at = now


func _end_entered(body: Node3D) -> void:
	if body.name != "Player":
		return
	if not _may_count(body):
		return
	var now: int = Time.get_ticks_msec()
	var ok: bool = (_entered_at != 0 and now - _entered_at <= PASS_WINDOW_MS) or _inside(_start_areas, body)
	_entered_at = 0
	if ok:
		_end_at = 0
		if _on_passed.is_valid():
			_on_passed.call()
	else:
		_end_at = now


func _start_left(body: Node3D) -> void:
	if body.name == "Player" and _entered_at != 0:
		_entered_at = Time.get_ticks_msec()


func _end_left(body: Node3D) -> void:
	if body.name == "Player" and _end_at != 0:
		_end_at = Time.get_ticks_msec()


# --- the interface TrackHandler uses -------------------------------------------------------------------------

var _finish: bool = false


func set_active(on_passed: Callable) -> void:
	_on_passed = on_passed
	# Made the next gate while the drone is still in this opening's trigger (the same opening flown again, either way):
	# the crossing that counted the last gate does not count this one too.
	var body: Node3D = _player()
	if body != null and _near_plane(body):
		_start_wait()
	_show(true, _finish)


func _player() -> Node3D:
	if not is_inside_tree():
		return null
	var ig: Node = get_tree().root.get_node_or_null("IngameMain")
	return ig.get_node_or_null("%Player") as Node3D if ig != null else null


func set_inactive() -> void:
	_on_passed = Callable()
	_show(false, _finish)


func set_finish(finish: bool) -> void:
	_finish = finish
	if _on_passed.is_valid() or (_front != null and _front.visible):
		_show(true, finish)
