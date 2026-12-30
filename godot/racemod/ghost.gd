extends Node3D
# Personal-best ghost: records the drone through every timed run and keeps the fastest one per track
# (user://racemod/data/ghosts); in the next runs a see-through copy of the drone flies that run alongside the player.

const Game = preload("res://racemod/game.gd")

const RATE: float = 60.0             # samples per second
const FIELDS: int = 8                # t, x, y, z, qx, qy, qz, qw
const TINT: Color = Color(0.55, 0.9, 1.0, 0.75)

var main: Node
var enabled: bool = true

var _track_id: String = ""
var _loaded: String = ""             # whose ghost is in the air: the same, or that of the race a replay shows
var _samples: PackedFloat32Array = PackedFloat32Array()
var _run_started: int = -1
var _last_t: float = -1.0
var _play: PackedFloat32Array = PackedFloat32Array()
var _play_vehicle: String = ""
var _cursor: int = 0
var _model: Node3D


func _init() -> void:
	name = "ZRGhost"


func setup(p_main: Node) -> void:
	main = p_main
	process_physics_priority = 10


# The track whose ghost is flown (the id the times are kept under: a mirrored track has its own).
func set_track(id: String) -> void:
	if id == _track_id:
		return
	_track_id = id
	_samples = PackedFloat32Array()
	_run_started = -1
	_load(id)


func _load(id: String) -> void:
	_loaded = id
	_play = PackedFloat32Array()
	var data: Dictionary = main.tracks.load_ghost(id) if id != "" else {}
	if not data.is_empty():
		_play = data["samples"]
		_set_model(str(data.get("vehicle", "")))
	else:
		_set_model("")
	_cursor = 0


# Before a race without a ghost yet: its drone is made now, in the menu, not at the finish line.
func prepare(vehicle: String) -> void:
	if _model == null:
		_set_model(vehicle)


func _set_model(vehicle: String) -> void:
	if vehicle == _play_vehicle and _model != null:
		return
	_play_vehicle = vehicle
	if _model != null:
		_model.queue_free()
		_model = null
	if vehicle == "":
		return
	var scene: Variant = Game.vehicle(vehicle).get("scene3D")
	if not (scene is PackedScene):
		return
	_model = (scene as PackedScene).instantiate() as Node3D
	if _model == null:
		return
	_model.name = "GhostDrone"
	# Only the look of the drone: no colliders, no scripts that steer it.
	for node: Node in _model.find_children("*", "CollisionShape3D", true, false):
		node.queue_free()
	if _model.has_method("set_props_spinning"):
		_model.call("set_props_spinning", true)
	var mat: ShaderMaterial = main.catalog.ghost_material(TINT)
	for mi: Node in _model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = mat
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_model.visible = false
	add_child(_model)


# Called by the race mod when a run is finished, before it is added to the times: saves it when it is the best.
func run_finished(id: String, time_ms: int, previous_best_ms: int) -> void:
	if id != _track_id or _samples.size() < FIELDS * 2:
		return
	if previous_best_ms > 0 and time_ms >= previous_best_ms:
		return
	var limit: float = float(time_ms) / 1000.0 + 0.25
	var keep: PackedFloat32Array = PackedFloat32Array()
	for i: int in range(0, _samples.size(), FIELDS):
		if _samples[i] > limit:
			break
		keep.append_array(_samples.slice(i, i + FIELDS))
	main.tracks.save_ghost(id, Game.vehicle_id(), keep)
	_play = keep
	_set_model(Game.vehicle_id())
	_cursor = 0


func _physics_process(_delta: float) -> void:
	if main != null and main.laps != null and is_instance_valid(main.laps) and main.laps.in_replay():
		return
	var handler: Node = Game.track_handler()
	var racing: bool = handler != null and bool(handler.call("has_track")) and _track_id != "" \
			and str(handler.call("loaded_track_id")) == _track_id
	if not racing or Game.is_paused():
		if _model != null:
			_model.visible = racing and enabled and not _play.is_empty() and Game.is_paused() == false
		if not racing:
			_run_started = -1
		return
	var started: Variant = handler.get("_race_started_at")
	var player: Node3D = Game.player()
	if started == null:
		# Waiting for the first gate: the ghost waits at its own start.
		_run_started = -1
		_show_at(0.0)
		return
	if int(started) != _run_started:
		_run_started = int(started)
		_samples = PackedFloat32Array()
		_last_t = -1.0
		_cursor = 0
	var t: float = float(Time.get_ticks_msec() - _run_started) / 1000.0
	if player != null and t - _last_t >= 1.0 / RATE:
		_last_t = t
		var xf: Transform3D = player.global_transform
		var q: Quaternion = xf.basis.get_rotation_quaternion()
		_samples.append_array(PackedFloat32Array([t, xf.origin.x, xf.origin.y, xf.origin.z, q.x, q.y, q.z, q.w]))
	_show_at(t)


# The game's replay (replay.gd): the best run of the race shown there flies beside it, on its clock. The run being recorded
# here stays as it is.
func replay_start() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	if _model != null:
		_model.visible = false


# t < 0: none now.
func replay_pose(id: String, t: float) -> void:
	if t >= 0.0:
		if id != _loaded:
			_load(id)
		_show_at(t)
	elif _model != null:
		_model.visible = false


func replay_end() -> void:
	if _loaded != _track_id:
		_load(_track_id)
	if _model != null:
		_model.visible = false
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_INHERIT


func _show_at(t: float) -> void:
	if _model == null:
		return
	var count: int = _play.size() / FIELDS
	if not enabled or count < 2 or t > _play[(count - 1) * FIELDS]:
		_model.visible = false
		return
	if _cursor >= count - 1 or _play[_cursor * FIELDS] > t:
		_cursor = 0
	while _cursor < count - 2 and _play[(_cursor + 1) * FIELDS] <= t:
		_cursor += 1
	var a: int = _cursor * FIELDS
	var b: int = a + FIELDS
	var span: float = maxf(_play[b] - _play[a], 1e-4)
	var k: float = clampf((t - _play[a]) / span, 0.0, 1.0)
	var pa: Vector3 = Vector3(_play[a + 1], _play[a + 2], _play[a + 3])
	var pb: Vector3 = Vector3(_play[b + 1], _play[b + 2], _play[b + 3])
	var qa: Quaternion = Quaternion(_play[a + 4], _play[a + 5], _play[a + 6], _play[a + 7])
	var qb: Quaternion = Quaternion(_play[b + 4], _play[b + 5], _play[b + 6], _play[b + 7])
	_model.global_transform = Transform3D(Basis(qa.slerp(qb, k)), pa.lerp(pb, k))
	_model.visible = true
