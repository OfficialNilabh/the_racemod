extends Node
# Randomised (seeded) fuzzer for the race mod's track builder and racing line (2026-12-21).
# Random operation sequences go through the editor's own functions, its key handler and its pointer (overview
# pointer_override) the way the UI calls them; after EVERY op a set of invariants is checked. A failing sequence is
# saved (test/fuzz/fail_*.json) and shrunk to a short op list (test/fuzz/repro_*.json).
# Nothing is saved: edit copies only (closed with Discard semantics). Every file under user://racemod is snapshotted at
# the start and put back byte for byte at the end (new files removed).
# Config: test/fuzz/config.json {name, tracks[], seeds[], ops, budget_s, shrink, shrink_s, undo_check, rt, weights{},
# replay: "<fail json>"}.
const ROOT: String = "D:/ClaudeProjects/zone-racemod/test/fuzz/"
const PAD: int = -2

const LOGGER_SRC: String = """extends Logger
var errs: Array = []
var lock: Mutex = Mutex.new()

func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	lock.lock()
	if errs.size() < 400:
		errs.append("%s:%d %s | %s | %s" % [file, line, function, code, rationale])
	lock.unlock()

func _log_message(message: String, error: bool) -> void:
	if error and (message.contains("SCRIPT ERROR") or message.contains("racemod")):
		lock.lock()
		if errs.size() < 400:
			errs.append("msg: " + message.strip_edges())
		lock.unlock()

func take() -> Array:
	lock.lock()
	var out: Array = errs.duplicate()
	errs.clear()
	lock.unlock()
	return out
"""

const DEFAULT_W: Dictionary = {
	"select": 5.0, "shift_select": 4.0, "box": 2.0, "rotate": 5.0, "delete": 3.0, "delete_stack": 1.5, "dup": 3.0,
	"place": 7.0, "move": 5.0, "gizmo": 4.0, "slot": 5.0, "set_place": 2.0, "set_height": 2.0, "set_tilt": 2.0,
	"set_turn": 2.0, "set_lift": 1.0, "flip": 3.0, "cycle_opening": 2.0, "add_pass": 3.0, "remove_pass": 3.0,
	"shift_route": 2.0, "make_first": 2.0, "move_route": 3.0, "reverse": 1.5, "choose_move": 2.0, "mirror": 2.0,
	"array": 2.0, "copy_paste": 2.0, "undo": 5.0, "redo": 3.0, "undo_burst": 2.0, "drag_key": 3.0, "line_click": 3.0,
	"line_cut": 2.0, "flip_slot": 1.0, "line_edit": 2.0, "tool": 1.0, "pad": 1.0,
}
const KEYS: Array = [["del", KEY_DELETE, false, false], ["sdel", KEY_DELETE, false, true], ["q", KEY_Q, false, false],
	["r", KEY_R, false, false], ["f", KEY_F, false, false], ["undo", KEY_Z, true, false], ["redo", KEY_Z, true, true],
	["copy", KEY_C, true, false], ["paste", KEY_V, true, false], ["dup", KEY_D, true, false], ["sdup", KEY_D, false, true],
	["cones", KEY_C, false, false]]

var cfg: Dictionary = {}
var mod: Node
var ed: Control
var course: Node3D
var tracks: RefCounted
var catalog: RefCounted
var ov: Control
var _logf: FileAccess = null
var _logger: Object = null
var _t_start: int = 0
var _ops_total: int = 0
var _ops_shrink: int = 0
var _checked: Dictionary = {}
var _fail_kinds: Dictionary = {}
var _soft: Dictionary = {}
var _soft_examples: Dictionary = {}
var _initial: Dictionary = {}
var _cam: Dictionary = {}
var _area_c: Vector3 = Vector3.ZERO
var _area_span: float = 30.0
var _gates_all: Array = []
var _gates_track: Array = []
var _track_label: String = ""
var _weights: Dictionary = {}
var _backup: Dictionary = {}
var _backup_dirs: Array = []
var _prefs_mem: Dictionary = {}
var _shrunk_kinds: Dictionary = {}
var _seed_now: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _log(text: String) -> void:
	print("[fuzz] ", text)
	if _logf != null:
		_logf.store_line(text)
		_logf.flush()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _elapsed() -> float:
	return float(Time.get_ticks_msec() - _t_start) / 1000.0


# ---------------------------------------------------------------------------------------------------- run

func _run() -> void:
	_t_start = Time.get_ticks_msec()
	DirAccess.make_dir_recursive_absolute(ROOT)
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(ROOT + "config.json"))
	cfg = parsed if parsed is Dictionary else {}
	_logf = FileAccess.open(ROOT + str(cfg.get("name", "run")) + ".log", FileAccess.WRITE)
	_log("fuzz run config " + JSON.stringify(cfg))
	_weights = DEFAULT_W.duplicate()
	var wo = cfg.get("weights", {})
	if wo is Dictionary:
		for k in wo:
			_weights[str(k)] = float(wo[k])
	_backup_user()
	_install_logger()
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	mod = boot.get_node_or_null("Mod") if boot != null else null
	if mod == null or gs == null:
		_log("FAIL mod not loaded")
		await _finish()
		return
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	if int(mod.get("_attached_to")) == 0:
		_log("FAIL not attached")
		await _finish()
		return
	await _wait(2.0)
	tracks = mod.get("tracks")
	course = mod.get("course")
	catalog = mod.get("catalog")
	ov = mod.get("overview")
	var prefs: Dictionary = tracks.get("prefs")
	_prefs_mem = prefs.duplicate(true)
	prefs["ai_line"] = false
	var ai = mod.get("ai")
	if ai != null and ai.has_method("cancel"):
		ai.call("cancel")
	for id in catalog.get("order"):
		_gates_all.append(str(id))
	_log("catalog %d pieces; boot %.1f s" % [_gates_all.size(), _elapsed()])
	_t_start = Time.get_ticks_msec()
	for rp in cfg.get("replays", []):
		await _replay_file(str(rp))
	if str(cfg.get("replay", "")) != "":
		await _replay_file(str(cfg["replay"]))
	else:
		for spec in cfg.get("tracks", []):
			if _elapsed() > float(cfg.get("budget_s", 420.0)):
				break
			await _fuzz_track(str(spec))
	_summary()
	await _finish()


func _finish() -> void:
	if ed != null and is_instance_valid(ed) and ed.visible:
		ed.call("_cancel_drag")
		ed.set("dirty", true)
		mod.call("close_editor", "", false)
		await _frames(3)
	if ov != null:
		ov.set("pointer_override", null)
	if tracks != null and not _prefs_mem.is_empty():
		var prefs: Dictionary = tracks.get("prefs")
		prefs.clear()
		prefs.merge(_prefs_mem.duplicate(true))
	_restore_user()
	if FileAccess.file_exists(ROOT + "rt_tmp.json"):
		DirAccess.remove_absolute(ROOT + "rt_tmp.json")
	if _logger != null:
		OS.remove_logger(_logger)
	_log("DONE %.1f s" % _elapsed())
	if _logf != null:
		_logf.close()
		_logf = null
	get_tree().quit()


func _summary() -> void:
	_log("==== SUMMARY: %d fuzz ops, %d shrink-replay ops" % [_ops_total, _ops_shrink])
	_log("invariant checks: " + JSON.stringify(_checked))
	_log("hard failures by kind (first per seed): " + JSON.stringify(_fail_kinds))
	_log("soft (line quality) by kind: " + JSON.stringify(_soft))
	for k in _soft_examples:
		_log("  soft example %s: %s" % [k, str(_soft_examples[k])])


# ---------------------------------------------------------------------------------------------------- user files

func _walk(dir: String, files: Array, dirs: Array) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	dirs.append(dir)
	for f in DirAccess.get_files_at(dir):
		files.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_walk(dir.path_join(d), files, dirs)


func _backup_user() -> void:
	var files: Array = []
	var dirs: Array = []
	_walk("user://racemod", files, dirs)
	for p in files:
		_backup[p] = FileAccess.get_file_as_bytes(p)
	_backup_dirs = dirs
	_log("user files snapshotted: %d files, %d dirs" % [files.size(), dirs.size()])


func _restore_user() -> void:
	var files: Array = []
	var dirs: Array = []
	_walk("user://racemod", files, dirs)
	var removed: int = 0
	var rewritten: int = 0
	for p in files:
		if not _backup.has(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
			removed += 1
	for p in _backup:
		var cur: PackedByteArray = FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else PackedByteArray()
		if cur != (_backup[p] as PackedByteArray) or not FileAccess.file_exists(p):
			var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
			if f != null:
				f.store_buffer(_backup[p])
				f.close()
				rewritten += 1
	dirs.reverse()
	for d in dirs:
		if not _backup_dirs.has(d) and DirAccess.get_files_at(d).is_empty() and DirAccess.get_directories_at(d).is_empty():
			DirAccess.remove_absolute(ProjectSettings.globalize_path(d))
	_log("user files put back: %d new removed, %d rewritten" % [removed, rewritten])


func _install_logger() -> void:
	var s: GDScript = GDScript.new()
	s.source_code = LOGGER_SRC
	var err: int = s.reload()
	if err != OK:
		_log("logger unavailable (%d): script errors are seen through state only" % err)
		return
	_logger = s.new()
	OS.add_logger(_logger)
	_log("logger installed")


func _drain() -> Array:
	if _logger == null:
		return []
	return _logger.call("take")


# ---------------------------------------------------------------------------------------------------- tracks

func _open_spec(spec: String) -> bool:
	if spec.begins_with("new:"):
		var parts: PackedStringArray = spec.split(":")
		mod.call("open_editor", true, "", parts[1] if parts.size() > 1 else "large", parts[2] if parts.size() > 2 else "")
	else:
		mod.call("open_editor", false, spec)
	await _frames(3)
	ed = mod.get("editor")
	return ed != null and ed.visible


func _fuzz_track(spec: String) -> void:
	_track_label = spec
	var ok: bool = await _open_spec(spec)
	if not ok:
		_log("FAIL could not open " + spec)
		return
	_initial = (ed.get("track") as Dictionary).duplicate(true)
	_setup_area()
	_gates_track = []
	for it in _initial.get("items", []):
		if not _gates_track.has(str(it.get("gate"))):
			_gates_track.append(str(it.get("gate")))
	_log("==== track %s: %d items, %d passes, zone %s, class %s" % [spec, (_initial["items"] as Array).size(), (_initial["route"] as Array).size(), str(_initial.get("zone")), str(_initial.get("class"))])
	# The track as opened, checked once (baseline; the line checks here are what the shipped track has already).
	var base: Dictionary = _line_checks()
	_log("baseline line: hard %s soft %s" % [str(base["hard"]), str(base["soft"]).left(600)])
	var seeds: Array = cfg.get("seeds", [1])
	var track_t0: float = _elapsed()
	for s in seeds:
		if _elapsed() > float(cfg.get("budget_s", 420.0)) or _elapsed() - track_t0 > float(cfg.get("track_s", 1.0e9)):
			_log("budget reached")
			break
		_seed_now = int(s)
		await _reset()
		var res: Dictionary = await _run_seq(int(s), [], true)
		if res.has("fail"):
			var f: Dictionary = res["fail"]
			_fail_kinds[f["kind"]] = int(_fail_kinds.get(f["kind"], 0)) + 1
			_log("SEED %d FAIL at op %d: %s: %s" % [int(s), int(res["at"]), f["kind"], str(f["detail"]).left(1500)])
			for extra in (res["fails"] as Array).slice(1, 4):
				_log("   also: %s: %s" % [extra["kind"], str(extra["detail"]).left(500)])
			var fname: String = "fail_%s_%d.json" % [spec.replace(":", "_"), int(s)]
			_save_json(fname, {"track": spec, "seed": int(s), "kind": f["kind"], "detail": f["detail"], "ops": res["ops"], "cam": _cam_json()})
			if bool(cfg.get("shrink", true)) and not _shrunk_kinds.has(str(f["kind"])) and _elapsed() < float(cfg.get("budget_s", 420.0)):
				_shrunk_kinds[str(f["kind"])] = true
				await _shrink(int(s), res["ops"], str(f["kind"]), float(cfg.get("shrink_s", 90.0)))
		else:
			_log("SEED %d ok (%d ops)" % [int(s), (res["ops"] as Array).size()])
	ed.call("_cancel_drag")
	ed.set("dirty", true)
	mod.call("close_editor", "", false)
	await _frames(3)


func _replay_file(path: String) -> void:
	var ign = cfg.get("ignore_kinds", [])
	cfg["ignore_kinds"] = []
	await _replay_one(path)
	cfg["ignore_kinds"] = ign


func _replay_one(path: String) -> void:
	var data = JSON.parse_string(FileAccess.get_file_as_string(ROOT + path))
	if not (data is Dictionary):
		_log("FAIL replay file unreadable " + path)
		return
	_track_label = str(data["track"])
	if not await _open_spec(_track_label):
		_log("FAIL could not open " + _track_label)
		return
	_initial = (ed.get("track") as Dictionary).duplicate(true)
	_setup_area()
	_seed_now = int(data.get("seed", 0))
	await _reset()
	var res: Dictionary = await _run_seq(0, data["ops"], true)
	if res.has("fail"):
		_log("REPLAY FAIL at op %d: %s: %s" % [int(res["at"]), res["fail"]["kind"], str(res["fail"]["detail"]).left(2000)])
		for extra in (res["fails"] as Array).slice(1, 4):
			_log("   also: %s: %s" % [extra["kind"], str(extra["detail"]).left(800)])
		if bool(cfg.get("shrink", false)):
			await _shrink(_seed_now, res["ops"], str(res["fail"]["kind"]), float(cfg.get("shrink_s", 300.0)))
	else:
		_log("REPLAY no failure (%d ops)" % (res["ops"] as Array).size())
	ed.call("_cancel_drag")
	ed.set("dirty", true)
	mod.call("close_editor", "", false)
	await _frames(3)


func _save_json(fname: String, data: Dictionary) -> void:
	var f: FileAccess = FileAccess.open(ROOT + fname, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func _setup_area() -> void:
	var items: Array = _initial.get("items", [])
	var zone: String = str(_initial.get("zone", "large"))
	if items.is_empty():
		_area_c = tracks.call("zone_center", zone)
		var zlo: Vector3 = tracks.call("zone_min", zone)
		var zhi: Vector3 = tracks.call("zone_max", zone)
		_area_span = clampf(maxf(zhi.x - zlo.x, zhi.z - zlo.z) * 0.6, 8.0, 50.0)
	else:
		var lo: Vector3 = Vector3(INF, INF, INF)
		var hi: Vector3 = -lo
		for it in items:
			var p: Vector3 = _v3(it.get("pos"))
			lo = lo.min(p)
			hi = hi.max(p)
		_area_c = (lo + hi) * 0.5
		_area_span = maxf(maxf(hi.x - lo.x, hi.z - lo.z) + 8.0, 12.0)
	_area_c.y = course.call("ground_at", _area_c)
	var h: float = clampf(_area_span * 0.9, 10.0, 150.0)
	if zone == "small":
		var shot: Dictionary = ov.call("current_shot")
		_cam = {"pos": shot["pos"], "look": shot["look"], "fov": float(shot.get("fov", 55.0))}
	else:
		_cam = {"pos": _area_c + Vector3(0.0, h, h * 0.3), "look": _area_c, "fov": 55.0}


func _cam_json() -> Dictionary:
	return {"pos": _a3(_cam["pos"]), "look": _a3(_cam["look"]), "fov": _cam["fov"], "c": _a3(_area_c), "span": _area_span}


func _set_cam() -> void:
	ov.call("fly_to", _cam["pos"], _cam["look"], float(_cam["fov"]), true)


func _reset() -> void:
	ed.call("_cancel_drag")
	ed.set("dirty", true)
	ed.call("close")
	# Editor state that outlives a track (clipboard, last flag kind picked): cleared so every sequence replays alike.
	ed.set("_clip", {})
	ed.set("flag_choice", "")
	ed.set("_flag_kind", 0)
	ed.set("_group_tool", "")
	if FileAccess.file_exists("user://racemod/data/clipboard.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://racemod/data/clipboard.json"))
	ed.call("open", _initial.duplicate(true))
	ed.call("set_tool", "move")
	_calm()
	await _frames(2)
	_set_cam()
	ov.set("pointer_override", Vector2(4, 4))
	_drain()


func _calm() -> void:
	ed.set("_plan_wait", -1.0)
	ed.set("_autosave_wait", 1.0e9)


# ---------------------------------------------------------------------------------------------------- helpers

static func _v3(a) -> Vector3:
	if a is Array and (a as Array).size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


static func _a3(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func _track() -> Dictionary:
	return ed.get("track")


func _items() -> Array:
	return _track().get("items", [])


func _route() -> Array:
	return _track().get("route", [])


func _shape() -> Array:
	var s = _track().get("line_shape", [])
	return s if s is Array else []


func _ptr(p) -> void:
	_set_cam()
	var v: Vector3 = _v3(p)
	if ov.call("is_behind", v):
		v = _area_c
	ov.set("pointer_override", ov.call("unproject", v))


func _sel_click(i: int) -> void:
	if str(ed.get("tool_mode")) == "line":
		ed.call("set_tool", "move")
	var sel: Array = ed.call("_selection")
	if sel.has(i):
		sel.erase(i)
		ed.set("_multi", sel)
	else:
		ed.set("_multi", [])
	ed.set("selected", i)
	ed.call("_refresh_selection")


func _to_move_tool() -> void:
	if str(ed.get("tool_mode")) == "line":
		ed.call("set_tool", "move")


func _resolve_drag(p) -> void:
	if (ed.get("_drag") as Dictionary).is_empty():
		return
	if p != null:
		_ptr(p)
		await get_tree().physics_frame
		if not (ed.get("_drag") as Dictionary).is_empty():
			ed.call("_update_drag")
			ed.call("_drop")
	if not (ed.get("_drag") as Dictionary).is_empty():
		ed.call("_cancel_drag")
	ed.call("_refresh_selection")


func _ground_pt(x: float, z: float) -> Array:
	var y: float = course.call("ground_at", Vector3(x, 0.0, z))
	return [snappedf(x, 0.001), snappedf(y, 0.001), snappedf(z, 0.001)]


func _pt(rng: RandomNumberGenerator, near: float = 0.25):
	var items: Array = _items()
	var u: float = rng.randf()
	if u < near and not items.is_empty():
		var it: Dictionary = items[rng.randi_range(0, items.size() - 1)]
		var b: Vector3 = _v3(it.get("pos"))
		var top: float = (catalog.call("aabb", str(it.get("gate"))) as AABB).end.y
		return [snappedf(b.x + rng.randf_range(-0.6, 0.6), 0.001), snappedf(b.y + top * rng.randf_range(0.3, 1.1), 0.001), snappedf(b.z + rng.randf_range(-0.6, 0.6), 0.001)]
	if u < near + 0.06:
		var lo: Vector3 = tracks.call("map_min")
		var hi: Vector3 = tracks.call("map_max")
		var x: float = lo.x + rng.randf_range(-3.0, 3.0) if rng.randf() < 0.5 else hi.x + rng.randf_range(-3.0, 3.0)
		var z: float = clampf(_area_c.z + rng.randf_range(-_area_span, _area_span), lo.z - 3.0, hi.z + 3.0)
		if rng.randf() < 0.5:
			z = lo.z + rng.randf_range(-3.0, 3.0) if rng.randf() < 0.5 else hi.z + rng.randf_range(-3.0, 3.0)
			x = clampf(_area_c.x + rng.randf_range(-_area_span, _area_span), lo.x - 3.0, hi.x + 3.0)
		return _ground_pt(x, z)
	return _ground_pt(_area_c.x + rng.randf_range(-0.5, 0.5) * _area_span, _area_c.z + rng.randf_range(-0.5, 0.5) * _area_span)


func _gate(rng: RandomNumberGenerator) -> String:
	if not _gates_track.is_empty() and rng.randf() < 0.5:
		return str(_gates_track[rng.randi_range(0, _gates_track.size() - 1)])
	return str(_gates_all[rng.randi_range(0, _gates_all.size() - 1)])


func _ri(rng: RandomNumberGenerator, n: int) -> int:
	return rng.randi_range(0, n - 1) if n > 0 else -1


func _pick(rng: RandomNumberGenerator, arr: Array):
	return arr[rng.randi_range(0, arr.size() - 1)]


# ---------------------------------------------------------------------------------------------------- generation

func _gen(rng: RandomNumberGenerator) -> Dictionary:
	var n: int = _items().size()
	var r: int = _route().size()
	var pool: Dictionary = {}
	for k in _weights:
		var w: float = float(_weights[k])
		if w <= 0.0:
			continue
		if n == 0 and not (k in ["place", "undo", "redo", "undo_burst", "pad", "tool", "drag_key"]):
			continue
		if r == 0 and k in ["cycle_opening", "shift_route", "make_first", "move_route", "choose_move", "line_cut", "flip_slot"]:
			continue
		pool[k] = w
	if n < 3 and pool.has("place"):
		pool["place"] = float(pool["place"]) * 3.0
	var total: float = 0.0
	for k in pool:
		total += float(pool[k])
	var x: float = rng.randf() * total
	var t: String = "place"
	for k in pool:
		x -= float(pool[k])
		if x <= 0.0:
			t = str(k)
			break
	var op: Dictionary = {"t": t, "uc": rng.randf() < float(cfg.get("undo_check", 0.5)), "rt": rng.randf() < float(cfg.get("rt", 0.3))}
	if t in ["rotate", "delete", "delete_stack", "flip", "add_pass", "remove_pass", "dup", "mirror", "array", "copy_paste"]:
		op["pre"] = rng.randf() < 0.6
	match t:
		"select":
			op["i"] = rng.randi_range(-1, n - 1)
		"shift_select", "delete", "delete_stack", "flip", "add_pass", "remove_pass":
			op["i"] = _ri(rng, n)
		"box":
			op["a"] = _pt(rng, 0.0)
			op["b"] = _pt(rng, 0.0)
		"rotate":
			op["i"] = _ri(rng, n)
			op["deg"] = _pick(rng, [5.0, -5.0, 15.0, -15.0, 45.0, -45.0, 90.0, 180.0, -90.0]) if rng.randf() < 0.75 else snappedf(rng.randf_range(-180.0, 180.0), 0.01)
		"dup":
			op["i"] = _ri(rng, n)
			op["connect"] = rng.randf() < 0.5
			op["p"] = _pt(rng) if rng.randf() < 0.8 else null
		"place":
			op["gate"] = _gate(rng)
			op["p"] = _pt(rng, 0.35)
			op["rot"] = _pick(rng, [0.0, 0.0, 0.0, 90.0, 45.0, -15.0, 180.0])
		"move":
			op["i"] = _ri(rng, n)
			op["p"] = _pt(rng, 0.3)
		"gizmo":
			op["i"] = _ri(rng, n)
			op["h"] = _pick(rng, ["x", "z", "yaw", "free"])
			op["amt"] = snappedf(rng.randf_range(-6.0, 6.0), 0.01)
			op["p"] = _pt(rng, 0.2)
		"slot":
			op["i"] = _ri(rng, n)
			op["k"] = snappedf(rng.randf(), 0.001)
		"set_place":
			op["i"] = _ri(rng, n)
			op["abs"] = rng.randf() < 0.1
			op["dx"] = snappedf(rng.randf_range(-400.0, 400.0) if bool(op["abs"]) else rng.randf_range(-15.0, 15.0), 0.01)
			op["dz"] = snappedf(rng.randf_range(-400.0, 400.0) if bool(op["abs"]) else rng.randf_range(-15.0, 15.0), 0.01)
		"set_height":
			op["i"] = _ri(rng, n)
			op["h"] = _pick(rng, [0.0, 0.25, 1.0, 3.0, 10.0, 30.0, snappedf(rng.randf_range(0.0, 5.0), 0.01)])
		"set_tilt":
			op["i"] = _ri(rng, n)
			op["deg"] = _pick(rng, [75.0, -75.0, 0.0, snappedf(rng.randf_range(-75.0, 75.0), 0.1)])
		"set_turn":
			op["i"] = _ri(rng, n)
			op["deg"] = snappedf(rng.randf_range(-180.0, 180.0), 0.1)
		"set_lift":
			op["i"] = _ri(rng, n)
			op["h"] = snappedf(rng.randf_range(0.0, 5.5), 0.01)
		"cycle_opening", "make_first", "flip_slot":
			op["s"] = _ri(rng, r)
		"shift_route":
			op["s"] = _ri(rng, r)
			op["by"] = _pick(rng, [-1, 1])
		"move_route":
			op["a"] = _ri(rng, r)
			op["b"] = _ri(rng, r)
		"choose_move":
			op["s"] = _ri(rng, r)
			var mark: bool = (_route()[op["s"]] as Dictionary).has("mark")
			op["f"] = _pick(rng, ["side", "move"] if mark else ["dir", "entry", "exit"])
			var vals: Dictionary = {"dir": ["auto", "front", "back"], "entry": ["auto", "straight", "split_s"], "exit": ["auto", "straight", "loop"], "side": ["auto", "left", "right"], "move": ["auto", "180", "360"]}
			op["v"] = _pick(rng, vals[op["f"]])
		"mirror":
			op["i"] = _ri(rng, n)
			op["axis"] = _pick(rng, ["x", "z"])
			op["copy"] = rng.randf() < 0.5
		"array":
			op["i"] = _ri(rng, n)
			op["count"] = rng.randi_range(1, 4)
			op["step"] = snappedf(rng.randf_range(-8.0, 12.0), 0.01)
			op["way"] = _pick(rng, ["ahead", "side"])
			op["order"] = rng.randf() < 0.6
		"copy_paste":
			op["i"] = _ri(rng, n)
			op["p"] = _pt(rng) if rng.randf() < 0.8 else null
		"undo_burst":
			op["u"] = rng.randi_range(1, 8)
			op["r"] = rng.randi_range(0, 8)
		"drag_key":
			op["new"] = n == 0 or rng.randf() < 0.25
			op["gate"] = _gate(rng)
			op["i"] = _ri(rng, n)
			var key_pool: Array = []
			for kk in KEYS:
				if not (cfg.get("keys_exclude", []) as Array).has(str(kk[0])):
					key_pool.append(kk)
			op["key"] = str(_pick(rng, key_pool)[0])
			op["p0"] = _pt(rng, 0.2)
			op["p"] = _pt(rng, 0.3)
		"line_click":
			op["target"] = _pick(rng, ["line", "line", "shape", "gate", "ground"])
			op["f"] = snappedf(rng.randf(), 0.0001)
			op["to"] = _pick(rng, ["none", "px", "px", "gate", "shape"])
			op["f2"] = snappedf(rng.randf(), 0.0001)
			op["dx"] = rng.randi_range(-160, 160)
			op["dy"] = rng.randi_range(-160, 160)
			op["p"] = _pt(rng, 0.0)
		"line_cut":
			op["s"] = _ri(rng, r)
			op["renumber"] = rng.randf() < 0.5
		"line_edit":
			op["what"] = _pick(rng, ["raise", "remove", "loop_l", "loop_r", "smooth", "curve", "scale"])
			op["k"] = snappedf(rng.randf(), 0.0001)
			op["by"] = snappedf(rng.randf_range(-2.0, 3.0), 0.01)
		"tool":
			op["mode"] = _pick(rng, ["move", "line"])
		"pad":
			op["mode"] = _pick(rng, ["turn", "drag"])
			op["deg"] = _pick(rng, [15.0, -45.0, 90.0, 180.0])
			op["p"] = _pt(rng, 0.0)
	return op


# ---------------------------------------------------------------------------------------------------- execution

func _valid_i(op: Dictionary) -> bool:
	var i: int = int(op.get("i", -1))
	return i >= 0 and i < _items().size()


func _valid_s(op: Dictionary, key: String = "s") -> bool:
	var s: int = int(op.get(key, -1))
	return s >= 0 and s < _route().size()


# Typed boxes exist only for a piece on its own, outside the whoop room (editor _transform_panel).
func _typed_ok(i: int) -> bool:
	var it: Dictionary = _items()[i]
	return int(it.get("on", -1)) < 0 and not bool(ed.call("_grid_only"))


func _key_event(name: String) -> InputEventKey:
	for k in KEYS:
		if str(k[0]) == name:
			var ev: InputEventKey = InputEventKey.new()
			ev.keycode = k[1]
			ev.physical_keycode = k[1]
			ev.pressed = true
			ev.ctrl_pressed = bool(k[2])
			ev.shift_pressed = bool(k[3])
			return ev
	return null


func _exec(op: Dictionary) -> void:
	_set_cam()
	if bool(op.get("pre", false)) and _valid_i(op):
		_sel_click(int(op["i"]))
	match str(op["t"]):
		"select":
			if int(op["i"]) < 0:
				ed.set("selected", -1)
				ed.set("_multi", [])
				ed.call("_refresh_selection")
			elif _valid_i(op):
				_sel_click(int(op["i"]))
		"shift_select":
			if _valid_i(op):
				_to_move_tool()
				ed.call("_toggle_multi", int(op["i"]))
				ed.call("_refresh_selection")
		"box":
			var a: Vector2 = ov.call("unproject", _v3(op["a"]))
			ed.set("_box", {"mouse": a, "moved": false, "tool": str(ed.get("tool_mode"))})
			_ptr(op["b"])
			ed.call("_box_update")
			ed.call("_box_finish")
			ed.call("_refresh_selection")
		"rotate":
			_to_move_tool()
			ed.call("rotate_selected", float(op["deg"]))
		"delete":
			_to_move_tool()
			ed.call("delete_selected")
		"delete_stack":
			_to_move_tool()
			ed.call("delete_stack")
		"dup":
			_to_move_tool()
			ed.call("duplicate_selected", bool(op["connect"]))
			await _resolve_drag(op["p"])
		"copy_paste":
			_to_move_tool()
			ed.call("copy_selection")
			ed.call("paste_clip")
			await _resolve_drag(op["p"])
		"place":
			_to_move_tool()
			if not catalog.get("gates").has(str(op["gate"])):
				return
			ed.call("_begin_new", str(op["gate"]), false)
			_ptr(op["p"])
			await get_tree().physics_frame
			_ptr(op["p"])
			ed.call("_update_drag")
			if float(op.get("rot", 0.0)) != 0.0:
				ed.call("rotate_selected", float(op["rot"]))
			ed.call("_drop")
			if not (ed.get("_drag") as Dictionary).is_empty():
				ed.call("_cancel_drag")
			ed.call("_refresh_selection")
		"move":
			if not _valid_i(op):
				return
			_sel_click(int(op["i"]))
			ed.call("_begin_move", int(op["i"]))
			await _resolve_drag(op["p"])
		"gizmo":
			if not _valid_i(op):
				return
			_sel_click(int(op["i"]))
			ed.call("_place_gizmo")
			var gz: Dictionary = ed.get("_gizmo")
			if gz.is_empty() or not gz.has("centre"):
				return
			var c: Vector3 = gz["centre"]
			var rad: float = float(gz.get("radius", 1.0))
			var c_px: Vector2 = ov.call("unproject", c)
			var h: String = str(op["h"])
			if h == "x" or h == "z":
				var axes: Array = gz.get("axes", [])
				var ai: int = 0 if h == "x" else 1
				if ai >= axes.size():
					return
				var dir: Vector3 = (axes[ai] as Dictionary)["dir"]
				ov.set("pointer_override", ov.call("unproject", c + dir * rad * 0.7))
				var hd: Dictionary = ed.call("_handle_at_pointer")
				if hd.is_empty():
					return
				ed.call("_use_handle", hd)
				ov.set("pointer_override", ov.call("unproject", c + dir * (rad * 0.7 + float(op["amt"]))))
				ed.call("_update_drag")
				ed.call("_drop")
			elif h == "yaw":
				var ring_pt: Vector3 = c + Vector3(1, 0, 0).rotated(Vector3.UP, 0.4) * rad * 1.5
				ov.set("pointer_override", ov.call("unproject", ring_pt))
				var hd2: Dictionary = ed.call("_handle_at_pointer")
				if hd2.is_empty():
					return
				ed.call("_use_handle", hd2)
				var arm: Vector2 = (ov.call("unproject", ring_pt) as Vector2) - c_px
				var steps: int = int(absf(float(op["amt"])) * 2.0) + 1
				for k in steps + 1:
					ov.set("pointer_override", c_px + arm.rotated(deg_to_rad(5.0 * float(k) * signf(float(op["amt"])))))
					ed.call("_update_drag")
				ed.call("_drop")
			else:
				ov.set("pointer_override", c_px)
				var hd3: Dictionary = ed.call("_handle_at_pointer")
				if hd3.is_empty():
					return
				ed.call("_use_handle", hd3)
				await _resolve_drag(op["p"])
			if not (ed.get("_drag") as Dictionary).is_empty():
				ed.call("_cancel_drag")
			ed.call("_refresh_selection")
		"slot":
			if not _valid_i(op):
				return
			_sel_click(int(op["i"]))
			var slots: Array = ed.get("_slots")
			if slots.is_empty():
				return
			var k: int = mini(int(float(op["k"]) * slots.size()), slots.size() - 1)
			ed.call("_use_handle", {"kind": "slot", "index": k})
		"set_place":
			if not _valid_i(op) or not _typed_ok(int(op["i"])):
				return
			var p: Vector3 = _v3(_items()[int(op["i"])].get("pos"))
			var zc: Vector3 = tracks.call("zone_center", str(_track().get("zone", "large")))
			var xz: Vector2 = Vector2(zc.x + float(op["dx"]), zc.z + float(op["dz"])) if bool(op["abs"]) else Vector2(p.x + float(op["dx"]), p.z + float(op["dz"]))
			ed.call("_set_place", int(op["i"]), xz)
		"set_height":
			if _valid_i(op) and _typed_ok(int(op["i"])) and not bool(ed.call("_can_lift", str(_items()[int(op["i"])].get("gate")))):
				ed.call("_set_height", int(op["i"]), float(op["h"]))
		"set_tilt":
			if not _valid_i(op) or not _typed_ok(int(op["i"])):
				return
			var i: int = int(op["i"])
			var gid: String = str(_items()[i].get("gate"))
			var cubes: Array = ["RGC", "RGCT", "RGG", "RGV", "C27h", "C27i", "C27j", "C27k", "C27g"]
			if cubes.has(gid) or (catalog.call("openings", gid) as Array).is_empty() or not (ed.call("_dependents", i) as Array).is_empty():
				return
			ed.call("_set_tilt", i, float(op["deg"]))
		"set_turn":
			if _valid_i(op) and _typed_ok(int(op["i"])):
				ed.call("_set_turn", int(op["i"]), float(op["deg"]))
		"set_lift":
			if _valid_i(op):
				ed.call("set_lift", int(op["i"]), float(op["h"]))
		"flip":
			_to_move_tool()
			ed.call("flip_selected")
		"add_pass":
			ed.call("_add_pass")
		"remove_pass":
			ed.call("_remove_pass")
		"cycle_opening":
			if _valid_s(op):
				var pass_of: Dictionary = (ed.call("_route") as Array)[int(op["s"])]
				var ways: int = (ed.call("_item_openings", int(pass_of.get("item", -1))) as Array).size()
				if ways > 1 and not pass_of.has("mark") and not pass_of.has("plane"):
					ed.set("selected", int(pass_of["item"]))
					ed.call("_toggle_opening", (int(pass_of.get("opening", 0)) + 1) % ways)
		"shift_route":
			if _valid_s(op):
				ed.call("_shift_route", int(op["s"]), int(op["by"]))
		"make_first":
			if _valid_s(op):
				ed.call("_make_first", int(op["s"]))
		"move_route":
			if _valid_s(op, "a") and _valid_s(op, "b"):
				ed.call("_move_route", int(op["a"]), int(op["b"]))
		"reverse":
			ed.call("_reverse_route")
		"choose_move":
			if not _valid_s(op):
				return
			var mark: bool = (_route()[int(op["s"])] as Dictionary).has("mark")
			if mark != (str(op["f"]) in ["side", "move"]):
				return
			ed.call("_choose_move", int(op["s"]), str(op["f"]), str(op["v"]))
		"mirror":
			_to_move_tool()
			ed.call("mirror_selection", str(op["axis"]), bool(op["copy"]))
		"array":
			_to_move_tool()
			ed.call("array_selection", int(op["count"]), float(op["step"]), str(op["way"]), bool(op["order"]))
		"undo":
			ed.call("undo")
		"redo":
			ed.call("redo")
		"undo_burst":
			for k in int(op["u"]):
				ed.call("undo")
			for k in int(op["r"]):
				ed.call("redo")
		"drag_key":
			_to_move_tool()
			if bool(op["new"]):
				if not catalog.get("gates").has(str(op["gate"])):
					return
				ed.call("_begin_new", str(op["gate"]), true)
			else:
				if not _valid_i(op):
					return
				_sel_click(int(op["i"]))
				ed.call("_begin_move", int(op["i"]))
			_ptr(op["p0"])
			await get_tree().physics_frame
			_ptr(op["p0"])
			ed.call("_update_drag")
			ed.call("_key", _key_event(str(op["key"])))
			await _resolve_drag(op["p"])
		"line_click":
			if str(ed.get("tool_mode")) != "line":
				ed.call("set_tool", "line")
			var at = _line_target(str(op["target"]), float(op["f"]), op["p"])
			_ptr(at)
			ed.call("_line_press")
			var ld: Dictionary = ed.get("_line_drag")
			if not ld.is_empty():
				var to: String = str(op["to"])
				if to == "px":
					ov.set("pointer_override", (ov.get("pointer_override") as Vector2) + Vector2(float(op["dx"]), float(op["dy"])))
				elif to == "gate" or to == "shape":
					_ptr(_line_target(to, float(op["f2"]), op["p"]))
				ed.call("_line_update")
				ed.call("_line_update")
				ed.call("_line_release")
			elif not (ed.get("_box") as Dictionary).is_empty():
				ed.call("_box_finish")
		"line_cut":
			if _valid_s(op):
				ed.call("_line_cut_gate", int(op["s"]), bool(op["renumber"]))
		"flip_slot":
			if _valid_s(op):
				ed.call("_flip_slot", int(op["s"]))
		"line_edit":
			if str(ed.get("tool_mode")) != "line":
				ed.call("set_tool", "line")
			var shape: Array = _shape()
			var what: String = str(op["what"])
			if what == "smooth":
				ed.call("_line_smooth_all")
			elif what == "curve":
				ed.call("_curve_ensure")
			elif not shape.is_empty():
				var k2: int = mini(int(float(op["k"]) * shape.size()), shape.size() - 1)
				if what == "remove":
					ed.call("_line_remove", k2)
				elif what == "scale":
					var lid: String = str((shape[k2] as Dictionary).get("loop", ""))
					if lid != "":
						ed.call("_line_scale_loop", lid, 1.5 if float(op["by"]) > 0.5 else 0.7)
				else:
					ed.set("_line_sel", k2)
					if what == "raise":
						ed.call("_line_raise", float(op["by"]))
					else:
						ed.call("_line_make_loop", what == "loop_l")
		"tool":
			ed.call("set_tool", str(op["mode"]))
		"pad":
			_to_move_tool()
			if str(op["mode"]) == "turn":
				ed.set("selected", PAD)
				ed.set("_multi", [])
				ed.call("rotate_selected", float(op["deg"]))
			else:
				ed.call("_begin_pad")
				_ptr(op["p"])
				ed.call("_update_drag")
				ed.call("_drop")
			ed.call("_refresh_selection")


func _line_target(kind: String, f: float, p):
	if kind == "shape":
		var shape: Array = _shape()
		if not shape.is_empty():
			return (shape[mini(int(f * shape.size()), shape.size() - 1)] as Dictionary).get("pos")
		kind = "line"
	if kind == "gate":
		var route: Array = _route()
		if not route.is_empty():
			var e: Dictionary = route[mini(int(f * route.size()), route.size() - 1)]
			var fr: Dictionary = course.call("checkpoint_frame", e)
			if not fr.is_empty():
				return _a3(fr["pos"])
			var idx: int = int(e.get("item", -1))
			if idx >= 0 and idx < _items().size():
				return _items()[idx].get("pos")
		kind = "line"
	if kind == "line":
		var pts: PackedVector3Array = course.get("guide").get("loop_points")
		if pts.size() > 0:
			return _a3(pts[mini(int(f * pts.size()), pts.size() - 1)])
	return p


# ---------------------------------------------------------------------------------------------------- sequences

func _run_seq(seed: int, given: Array, verbose: bool) -> Dictionary:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed
	var ops: Array = []
	var n: int = given.size() if not given.is_empty() else int(cfg.get("ops", 60))
	var soft_seen: Dictionary = {}
	for k in n:
		var op: Dictionary = (given[k] as Dictionary).duplicate(true) if not given.is_empty() else _gen(rng)
		ops.append(op)
		if verbose:
			_log("  #%d %s" % [k, JSON.stringify(op)])
		var before: String = _state_json()
		var shape0: int = _shape().size()
		var smap0: Dictionary = _shape_map()
		var h0: int = int(ed.get("_history_at"))
		var hs0: int = (ed.get("_history") as Array).size()
		_drain()
		if verbose and int(cfg.get("dump_at", -1)) == k:
			_save_json("dump_before.json", {"route": _route().duplicate(true), "shape": _shape().duplicate(true), "curve": (ed.get("track") as Dictionary).get("line_curve", false), "items": _items().duplicate(true)})
		var t0: int = Time.get_ticks_msec()
		await _exec(op)
		_calm()
		if verbose and int(cfg.get("dump_at", -1)) == k:
			_save_json("dump_after.json", {"route": _route().duplicate(true), "shape": _shape().duplicate(true), "curve": (ed.get("track") as Dictionary).get("line_curve", false), "items": _items().duplicate(true)})
		var dt: int = Time.get_ticks_msec() - t0
		if verbose and bool(cfg.get("dump", false)):
			var parts: Array = []
			for it in _items():
				parts.append("%s@%s on%d" % [str(it.get("gate")), str(_a3(_v3(it.get("pos")))), int(it.get("on", -1))])
			_log("     items[%d]: %s | route %d | selected %d" % [_items().size(), " ; ".join(parts).left(600), _route().size(), int(ed.get("selected"))])
		if verbose:
			_ops_total += 1
		else:
			_ops_shrink += 1
		var shape1: int = _shape().size()
		if shape1 > shape0 * 4 + 60 and shape1 > 12 * maxi(_route().size(), 1):
			_count("line_points_bounded")
			var res0: Dictionary = {"hard": [{"kind": "line_points_explode", "detail": "%s: drawn-line points %d -> %d (route %d passes)" % [str(op["t"]), shape0, shape1, _route().size()]}], "soft": []}
			return {"fail": res0["hard"][0], "fails": res0["hard"], "ops": ops, "at": k}
		_count("line_points_bounded")
		if dt > 15000:
			return {"fail": {"kind": "op_hang", "detail": "%s took %d ms (line points %d -> %d)" % [str(op["t"]), dt, shape0, shape1]}, "fails": [], "ops": ops, "at": k}
		var res: Dictionary = await _check(op, before, h0, hs0)
		(res["hard"] as Array).append_array(_shape_follow(smap0, str(op["t"])))
		for sf in (res["soft"] as Array).duplicate():
			if (cfg.get("promote", []) as Array).has(str(sf["kind"])):
				(res["hard"] as Array).append(sf)
		if dt > 5000:
			(res["soft"] as Array).append({"kind": "slow_op", "detail": "%s took %d ms (line points %d -> %d)" % [str(op["t"]), dt, shape0, shape1]})
		if verbose:
			for s in res["soft"]:
				var key: String = str(s["kind"])
				_soft[key] = int(_soft.get(key, 0)) + 1
				if not soft_seen.has(key):
					soft_seen[key] = true
					_log("    soft %s: %s" % [key, str(s["detail"]).left(400)])
					if not _soft_examples.has(key):
						_soft_examples[key] = "%s seed %d op %d: %s" % [_track_label, _seed_now, k, str(s["detail"]).left(300)]
		var demoted: Array = []
		for hf in (res["hard"] as Array).duplicate():
			if (cfg.get("ignore_kinds", []) as Array).has(str(hf["kind"])):
				(res["hard"] as Array).erase(hf)
				demoted.append(hf)
		if verbose:
			for hf in demoted:
				var key2: String = "known:" + str(hf["kind"])
				_soft[key2] = int(_soft.get(key2, 0)) + 1
				if not soft_seen.has(key2):
					soft_seen[key2] = true
					_log("    known %s: %s" % [str(hf["kind"]), str(hf["detail"]).left(300)])
		if not (res["hard"] as Array).is_empty():
			return {"fail": res["hard"][0], "fails": res["hard"], "ops": ops, "at": k}
	return {"ops": ops}


func _shrink(seed: int, ops_in: Array, kind: String, budget: float) -> void:
	var t0: int = Time.get_ticks_msec()
	var ops: Array = ops_in.duplicate(true)
	_log("  shrinking %s from %d ops (budget %.0f s)" % [kind, ops.size(), budget])
	var tries: int = 0
	var chunk: int = maxi(ops.size() / 2, 1)
	while chunk >= 1 and float(Time.get_ticks_msec() - t0) / 1000.0 < budget:
		var changed: bool = false
		var i: int = 0
		while i < ops.size() and float(Time.get_ticks_msec() - t0) / 1000.0 < budget and ops.size() > 1:
			var cand: Array = ops.slice(0, i) + ops.slice(i + chunk)
			if cand.is_empty():
				i += chunk
				continue
			tries += 1
			await _reset()
			var r: Dictionary = await _run_seq(0, cand, false)
			if r.has("fail") and str(r["fail"]["kind"]) == kind:
				ops = (r["ops"] as Array).duplicate(true)
				changed = true
				_log("    shrink: %d ops" % ops.size())
			else:
				i += chunk
		if not changed:
			if chunk == 1:
				break
			chunk = maxi(chunk / 2, 1)
	# Simplify flags: the undo / round-trip check only where it is needed.
	for j in ops.size():
		for flag in ["uc", "rt"]:
			if bool((ops[j] as Dictionary).get(flag, false)) and float(Time.get_ticks_msec() - t0) / 1000.0 < budget + 30.0:
				var cand2: Array = ops.duplicate(true)
				cand2[j][flag] = false
				await _reset()
				var r2: Dictionary = await _run_seq(0, cand2, false)
				if r2.has("fail") and str(r2["fail"]["kind"]) == kind:
					ops = cand2
	await _reset()
	var fin: Dictionary = await _run_seq(0, ops, true)
	_repros += 1
	var detail: String = str(fin["fail"]["detail"]) if fin.has("fail") else "(did not reproduce at the end)"
	var fname: String = "repro_%s_%s_%d.json" % [kind, _track_label.replace(":", "_"), seed]
	_save_json(fname, {"track": _track_label, "seed": seed, "kind": kind, "detail": detail, "ops": ops, "tries": tries, "cam": _cam_json()})
	_log("  REPRO %s: %d ops (%d tries) -> %s :: %s" % [kind, ops.size(), tries, fname, detail.left(1200)])


var _repros: int = 0


# ---------------------------------------------------------------------------------------------------- invariants

func _state() -> Dictionary:
	var t: Dictionary = _track()
	return {"items": t.get("items", []), "route": t.get("route", []), "spawn": t.get("spawn", {}),
		"line_shape": t.get("line_shape", []) if t.get("line_shape") is Array else [],
		"line_curve": bool(t.get("line_curve", false)), "cone_spacing": t.get("cone_spacing"),
		"run_up": t.get("run_up", []) if not _ignored("run_up") else null, "zone": t.get("zone") if not _ignored("zone") else null, "preview": t.get("preview")}


func _ignored(key: String) -> bool:
	return (cfg.get("ignore_state", []) as Array).has(key)


func _state_json() -> String:
	return JSON.stringify(_state())


func _count(key: String) -> void:
	_checked[key] = int(_checked.get(key, 0)) + 1


func _diff(a_json: String, b_json: String) -> String:
	var a = JSON.parse_string(a_json)
	var b = JSON.parse_string(b_json)
	if not (a is Dictionary and b is Dictionary):
		return "unparsable"
	var out: Array = []
	for k in a:
		var sa: String = JSON.stringify(a.get(k))
		var sb: String = JSON.stringify(b.get(k))
		if sa == sb:
			continue
		if a.get(k) is Array and b.get(k) is Array:
			var aa: Array = a[k]
			var bb: Array = b[k]
			var first: int = -1
			for i in mini(aa.size(), bb.size()):
				if JSON.stringify(aa[i]) != JSON.stringify(bb[i]):
					first = i
					break
			out.append("%s: sizes %d vs %d, first diff [%d]: %s  VS  %s" % [k, aa.size(), bb.size(), first,
				JSON.stringify(aa[first]).left(260) if first >= 0 else "-", JSON.stringify(bb[first]).left(260) if first >= 0 else "-"])
		else:
			out.append("%s: %s VS %s" % [k, sa.left(200), sb.left(200)])
	return "; ".join(out)


func _check(op: Dictionary, before: String, h0: int, hs0: int) -> Dictionary:
	var hard: Array = []
	var soft: Array = []
	# Script errors the game printed while the op ran.
	for e in _drain():
		var s: String = str(e)
		if s.contains("zr_probe") or s.contains("fuzz_"):
			hard.append({"kind": "harness_error", "detail": s})
		elif s.contains("racemod"):
			hard.append({"kind": "script_error", "detail": s})
	_count("script_errors")
	hard.append_array(_structure())
	var drag: Dictionary = ed.get("_drag")
	_count("no_stuck_drag")
	if not drag.is_empty():
		hard.append({"kind": "stuck_drag", "detail": str(drag.keys())})
		ed.call("_cancel_drag")
	if not hard.is_empty():
		return {"hard": hard, "soft": soft}
	var after: String = _state_json()
	var h1: int = int(ed.get("_history_at"))
	var d: int = h1 - h0
	var t: String = str(op["t"])
	var hist_op: bool = t in ["undo", "redo", "undo_burst"] or (t == "drag_key" and str(op.get("key")) in ["undo", "redo"])
	if not hist_op and hs0 < 190:
		_count("edit_recorded_in_undo")
		if d <= 0 and after != before:
			hard.append({"kind": "edit_not_in_undo", "detail": _diff(before, after)})
	if not hist_op and d > 0 and bool(op.get("uc", false)) and hard.is_empty():
		_count("undo_redo_roundtrip")
		var line_after: int = _line_hash()
		for k in d:
			ed.call("undo")
		var u: String = _state_json()
		if u != before:
			var du: String = _diff(before, u)
			hard.append({"kind": "undo_zone" if du.begins_with("zone:") and not du.contains("; ") else "undo_mismatch", "detail": "%d undo(s) after %s: %s" % [d, t, du]})
		for k in d:
			ed.call("redo")
		var r: String = _state_json()
		if r != after:
			var dr: String = _diff(after, r)
			hard.append({"kind": "redo_zone" if dr.begins_with("zone:") and not dr.contains("; ") else "redo_mismatch", "detail": "%d redo(s) after %s: %s" % [d, t, dr]})
		elif _line_hash() != line_after:
			hard.append({"kind": "line_nondeterministic", "detail": "same track state after undo/redo of %s gives another racing line" % t})
		_calm()
		hard.append_array(_structure())
	if bool(op.get("rt", false)) and hard.is_empty():
		_count("file_roundtrip")
		hard.append_array(_roundtrip())
	var lc: Dictionary = _line_checks()
	hard.append_array(lc["hard"])
	soft.append_array(lc["soft"])
	return {"hard": hard, "soft": soft}


func _finite(v) -> bool:
	return (v is float or v is int) and not is_nan(float(v)) and not is_inf(float(v))


func _structure() -> Array:
	var out: Array = []
	_count("structure")
	var t: Dictionary = _track()
	var items: Array = t.get("items", [])
	var route: Array = t.get("route", [])
	var n: int = items.size()
	var lo: Vector3 = tracks.call("map_min")
	var hi: Vector3 = tracks.call("map_max")
	var gates: Dictionary = catalog.get("gates")
	for i in n:
		var it = items[i]
		if not (it is Dictionary):
			out.append({"kind": "item_not_dict", "detail": "item %d" % i})
			continue
		var gid: String = str(it.get("gate"))
		if not gates.has(gid):
			out.append({"kind": "unknown_gate", "detail": "item %d gate %s" % [i, gid]})
		var p = it.get("pos")
		if not (p is Array) or (p as Array).size() != 3 or not (_finite(p[0]) and _finite(p[1]) and _finite(p[2])):
			out.append({"kind": "nan_pos", "detail": "item %d pos %s" % [i, str(p)]})
			continue
		if not _finite(it.get("yaw", 0.0)) or not _finite(it.get("pitch", 0.0)):
			out.append({"kind": "nan_angle", "detail": "item %d yaw %s pitch %s" % [i, str(it.get("yaw")), str(it.get("pitch"))]})
		var v: Vector3 = _v3(p)
		if v.x < lo.x - 0.5 or v.x > hi.x + 0.5 or v.z < lo.z - 0.5 or v.z > hi.z + 0.5:
			out.append({"kind": "outside_map", "detail": "item %d %s at %s (map x %.0f..%.0f z %.0f..%.0f)" % [i, gid, str(_a3(v)), lo.x, hi.x, lo.z, hi.z]})
		if v.y < lo.y - 1.0 or v.y > hi.y + 1.0:
			out.append({"kind": "outside_map_height", "detail": "item %d %s at y %.2f (map y %.0f..%.0f)" % [i, gid, v.y, lo.y, hi.y]})
		var on: int = int(it.get("on", -1))
		if on != -1 and (on < 0 or on >= n or on == i):
			out.append({"kind": "bad_on", "detail": "item %d on %d (n %d)" % [i, on, n]})
		elif on >= 0 and items[on] is Dictionary:
			var base: Dictionary = items[on]
			var bp: Vector3 = _v3(base.get("pos"))
			var reach: float = (catalog.call("aabb", str(base.get("gate"))) as AABB).size.length() + 0.6
			if Vector2(v.x - bp.x, v.z - bp.z).length() > reach or v.y < bp.y - 0.3:
				out.append({"kind": "detached_on", "detail": "item %d %s on %d %s but %.2f m away (reach %.2f), dy %.2f" % [i, gid, on, str(base.get("gate")), Vector2(v.x - bp.x, v.z - bp.z).length(), reach, v.y - bp.y]})
		if it.has("beside"):
			var by: int = int(it.get("beside", -1))
			if by < 0 or by >= n or by == i:
				out.append({"kind": "bad_beside", "detail": "item %d beside %d (n %d)" % [i, by, n]})
			elif items[by] is Dictionary:
				var bpos: Vector3 = _v3(items[by].get("pos"))
				var w: float = (catalog.call("aabb", str(items[by].get("gate"))) as AABB).size.x + (catalog.call("aabb", gid) as AABB).size.x
				if Vector2(v.x - bpos.x, v.z - bpos.z).length() > w * 1.5 + 1.0:
					out.append({"kind": "detached_beside", "detail": "item %d %s beside %d %s but %.2f m away" % [i, gid, by, str(items[by].get("gate")), Vector2(v.x - bpos.x, v.z - bpos.z).length()]})
	# No cycles in on / beside.
	for i in n:
		var at: int = i
		var steps: int = 0
		while steps <= n + 1:
			var it2 = items[at]
			if not (it2 is Dictionary):
				break
			var up: int = int(it2.get("on", -1))
			if up < 0:
				up = int(it2.get("beside", -1)) if it2.has("beside") else -1
			if up < 0 or up >= n:
				break
			at = up
			steps += 1
		if steps > n:
			out.append({"kind": "on_cycle", "detail": "item %d is in an on/beside cycle" % i})
			break
	var non_mark: int = 0
	for slot in route.size():
		var e = route[slot]
		if not (e is Dictionary):
			out.append({"kind": "route_not_dict", "detail": "slot %d" % slot})
			continue
		var idx: int = int(e.get("item", -1))
		if idx < 0 or idx >= n:
			out.append({"kind": "route_item_range", "detail": "slot %d item %d (n %d): %s" % [slot, idx, n, JSON.stringify(e)]})
			continue
		var gid2: String = str(items[idx].get("gate"))
		if e.has("mark"):
			if not (str(e["mark"]) in ["left", "right"]):
				out.append({"kind": "bad_mark", "detail": "slot %d mark %s" % [slot, str(e["mark"])]})
		else:
			if not bool(e.get("off", false)):
				non_mark += 1
			if not (e.get("plane") is Dictionary):
				var ops: Array = catalog.call("openings", gid2)
				var o: int = int(e.get("opening", 0))
				if ops.is_empty():
					out.append({"kind": "pass_without_opening", "detail": "slot %d item %d %s has no openings: %s" % [slot, idx, gid2, JSON.stringify(e)]})
				elif o < 0 or o >= ops.size():
					out.append({"kind": "opening_range", "detail": "slot %d item %d %s opening %d of %d" % [slot, idx, gid2, o, ops.size()]})
	var shape: Array = _shape()
	for k in shape.size():
		var sp = shape[k]
		if not (sp is Dictionary):
			continue
		var af: int = int(sp.get("after", -1))
		if af < 0 or af >= route.size():
			out.append({"kind": "shape_after_range", "detail": "line point %d after %d (route %d)" % [k, af, route.size()]})
		var sp_p = sp.get("pos")
		if not (sp_p is Array) or (sp_p as Array).size() != 3 or not (_finite(sp_p[0]) and _finite(sp_p[1]) and _finite(sp_p[2])):
			out.append({"kind": "shape_nan", "detail": "line point %d pos %s" % [k, str(sp_p)]})
	var ru = t.get("run_up", [])
	if ru is Array:
		for e2 in ru:
			if e2 is Dictionary and (int(e2.get("item", -1)) < 0 or int(e2.get("item", -1)) >= n):
				out.append({"kind": "run_up_range", "detail": JSON.stringify(e2)})
	var sp2 = (t.get("spawn", {}) as Dictionary).get("pos")
	if sp2 != null and (not (sp2 is Array) or not (_finite(sp2[0]) and _finite(sp2[1]) and _finite(sp2[2]))):
		out.append({"kind": "spawn_nan", "detail": str(sp2)})
	var sel: int = int(ed.get("selected"))
	if sel < PAD or sel >= n:
		out.append({"kind": "stale_selection", "detail": "selected %d with %d items" % [sel, n]})
	var ha: int = int(ed.get("_history_at"))
	if ha < 0 or ha >= (ed.get("_history") as Array).size():
		out.append({"kind": "history_index", "detail": "%d of %d" % [ha, (ed.get("_history") as Array).size()]})
	if not is_same(course.get("track"), t):
		out.append({"kind": "course_shows_other_track", "detail": "course.track is not the editor's track"})
	var cps: int = (course.call("checkpoints") as Array).size()
	if cps != non_mark:
		out.append({"kind": "checkpoint_count", "detail": "%d checkpoints for %d timed passes" % [cps, non_mark]})
	return out


# A pass by what it is (piece by kind and place, opening, flag or gate, structure plane), not by its slot number.
func _pass_ident(e, items: Array) -> String:
	if not (e is Dictionary):
		return "?"
	var i: int = int(e.get("item", -1))
	if i < 0 or i >= items.size():
		return "?"
	var it: Dictionary = items[i]
	return "%s@%s|o%d|%s|%s" % [str(it.get("gate")), str(_v3(it.get("pos")).snapped(Vector3.ONE * 0.01)), int(e.get("opening", 0)),
		"mark" if (e as Dictionary).has("mark") else "gate", JSON.stringify(e.get("plane")) if e.get("plane") is Dictionary else ""]


# Shaping point (by its place) -> the pass it is set after.
func _shape_map() -> Dictionary:
	var out: Dictionary = {}
	var route: Array = _route()
	var items: Array = _items()
	for sp in _shape():
		if not (sp is Dictionary):
			continue
		var key: String = str(_v3(sp.get("pos")).snapped(Vector3.ONE * 0.001))
		var af: int = int(sp.get("after", -1))
		out[key] = _pass_ident(route[af], items) if af >= 0 and af < route.size() else "OUT"
	return out


# Invariant: a shaping point that did not move stays set after the same pass while that pass is still in the order.
func _shape_follow(before: Dictionary, what: String) -> Array:
	_count("shape_point_keeps_its_pass")
	if before.is_empty():
		return []
	var now: Dictionary = _shape_map()
	var live: Dictionary = {}
	for e in _route():
		live[_pass_ident(e, _items())] = true
	var bad: Array = []
	for key in before:
		if now.has(key) and str(before[key]) != "OUT" and str(now[key]) != str(before[key]) and live.has(before[key]):
			bad.append("point %s: after %s -> %s" % [key, str(before[key]), str(now[key])])
	if bad.is_empty():
		return []
	return [{"kind": "shape_point_changed_pass", "detail": "%s: %d shaping points now set after another pass, e.g. %s" % [what, bad.size(), " ; ".join(bad.slice(0, 2))]}]


func _line_hash() -> int:
	var g: Node3D = course.get("guide")
	return hash(g.get("loop_points")) ^ hash(g.get("run_points"))


func _line_checks() -> Dictionary:
	var hard: Array = []
	var soft: Array = []
	var cps: Array = course.call("checkpoints")
	if cps.size() < 2:
		return {"hard": hard, "soft": soft}
	_count("line")
	var guide: Node3D = course.get("guide")
	var loop: PackedVector3Array = guide.get("loop_points")
	var run: PackedVector3Array = guide.get("run_points")
	if loop.size() < 4:
		hard.append({"kind": "no_line", "detail": "%d timed passes, %d line points" % [cps.size(), loop.size()]})
		return {"hard": hard, "soft": soft}
	for pts in [loop, run]:
		for q in pts:
			if is_nan(q.x) or is_nan(q.y) or is_nan(q.z) or is_inf(q.x) or is_inf(q.y) or is_inf(q.z):
				hard.append({"kind": "line_nan", "detail": "NaN / INF in the racing line"})
				return {"hard": hard, "soft": soft}
	# Through each timed opening, the way it is flown (soft: random layouts can be unflyable).
	var route: Array = _route()
	var missed: Array = []
	for slot in route.size():
		var e: Dictionary = route[slot]
		if e.has("mark") or bool(e.get("off", false)):
			continue
		var f: Dictionary = course.call("checkpoint_frame", e)
		if f.is_empty():
			continue
		var xf: Transform3D = f["xf"]
		var half: Vector2 = (f["size"] as Vector2) * 0.5
		var either: bool = bool(e.get("either", false))
		var through: bool = false
		for i in range(1, loop.size()):
			var da: float = (loop[i - 1] - xf.origin).dot(xf.basis.z)
			var db: float = (loop[i] - xf.origin).dot(xf.basis.z)
			if (da < 0.0 and db >= 0.0) or (either and da >= 0.0 and db < 0.0):
				var tt: float = da / (da - db) if absf(da - db) > 1e-9 else 0.0
				var c: Vector3 = loop[i - 1].lerp(loop[i], tt) - xf.origin
				if absf(c.dot(xf.basis.x)) <= half.x and absf(c.dot(xf.basis.y)) <= half.y:
					through = true
					break
		if not through:
			missed.append("%d(item %d)" % [slot, int(e.get("item", -1))])
	if not missed.is_empty():
		soft.append({"kind": "gate_not_flown", "detail": "%d of %d timed passes not flown through: %s" % [missed.size(), cps.size(), ", ".join(missed.slice(0, 8))]})
	# Above the floor (soft), sampled.
	var step: int = maxi(loop.size() / 200, 1)
	var under: int = 0
	var worst: float = 0.0
	var worst_at: Vector3 = Vector3.ZERO
	for i in range(0, loop.size(), step):
		var q: Vector3 = loop[i]
		var inside: bool = false
		for cp in cps:
			var lp: Vector3 = (cp["xf"] as Transform3D).affine_inverse() * q
			var hs: Vector2 = (cp["size"] as Vector2) * 0.5
			if absf(lp.z) < 0.6 and absf(lp.x) <= hs.x and absf(lp.y) <= hs.y:
				inside = true
				break
		if inside:
			continue
		var gy: float = course.call("ground_at", q, q.y + 0.6)
		if q.y - gy < -0.05:
			under += 1
			if q.y - gy < worst:
				worst = q.y - gy
				worst_at = q
	if under > 0:
		soft.append({"kind": "line_underground", "detail": "%d samples under the ground, worst %.2f m at %s" % [under, worst, str(_a3(worst_at))]})
	return {"hard": hard, "soft": soft}


func _roundtrip() -> Array:
	var out: Array = []
	var t: Dictionary = _track()
	var form: Dictionary = tracks.call("_file_form", t)
	var f: FileAccess = FileAccess.open(ROOT + "rt_tmp.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(form, "\t"))
	f.close()
	var back: Dictionary = tracks.call("_read", ROOT + "rt_tmp.json")
	if back.is_empty():
		return [{"kind": "roundtrip", "detail": "saved file does not read back"}]
	var a_items: Array = t.get("items", [])
	var b_items: Array = back.get("items", [])
	if a_items.size() != b_items.size():
		out.append({"kind": "roundtrip", "detail": "items %d -> %d" % [a_items.size(), b_items.size()]})
		return out
	for i in a_items.size():
		var a: Dictionary = a_items[i]
		var b: Dictionary = b_items[i]
		var bad: Array = []
		if str(a.get("gate")) != str(b.get("gate")):
			bad.append("gate")
		if _v3(a.get("pos")).distance_to(_v3(b.get("pos"))) > 0.002:
			bad.append("pos %s vs %s" % [str(a.get("pos")), str(b.get("pos"))])
		if absf(float(a.get("yaw", 0.0)) - float(b.get("yaw", 0.0))) > 0.01 or absf(float(a.get("pitch", 0.0)) - float(b.get("pitch", 0.0))) > 0.01:
			bad.append("angles")
		if int(a.get("on", -1)) != int(b.get("on", -1)) or int(a.get("beside", -1)) != int(b.get("beside", -1)):
			bad.append("on/beside %d/%d vs %d/%d" % [int(a.get("on", -1)), int(a.get("beside", -1)), int(b.get("on", -1)), int(b.get("beside", -1))])
		if absf(float(a.get("lift", 0.0)) - float(b.get("lift", 0.0))) > 0.001 or bool(a.get("mirror", false)) != bool(b.get("mirror", false)):
			bad.append("lift/mirror")
		if not bad.is_empty():
			out.append({"kind": "roundtrip", "detail": "item %d: %s" % [i, ", ".join(bad)]})
			return out
	var ar: Array = t.get("route", [])
	var br: Array = back.get("route", [])
	if ar.size() != br.size():
		out.append({"kind": "roundtrip", "detail": "route %d -> %d" % [ar.size(), br.size()]})
		return out
	for s in ar.size():
		var a: Dictionary = ar[s]
		var b: Dictionary = br[s]
		var ka: String = _entry_key(a)
		var kb: String = _entry_key(b)
		if ka != kb:
			out.append({"kind": "roundtrip", "detail": "route slot %d: %s -> %s" % [s, ka, kb]})
			return out
	var sa: Array = _shape()
	var sb = back.get("line_shape", [])
	sb = sb if sb is Array else []
	if sa.size() != (sb as Array).size():
		out.append({"kind": "roundtrip", "detail": "line points %d -> %d" % [sa.size(), (sb as Array).size()]})
		return out
	for k in sa.size():
		if int(sa[k].get("after", -1)) != int(sb[k].get("after", -1)) or _v3(sa[k].get("pos")).distance_to(_v3(sb[k].get("pos"))) > 0.002:
			out.append({"kind": "roundtrip", "detail": "line point %d changed" % k})
			return out
	if bool(t.get("line_curve", false)) != bool(back.get("line_curve", false)):
		out.append({"kind": "roundtrip", "detail": "line_curve lost"})
	var ra = t.get("run_up", [])
	var rb = back.get("run_up", [])
	if JSON.stringify(ra if ra is Array else []) != JSON.stringify(rb if rb is Array else []):
		out.append({"kind": "roundtrip", "detail": "run_up %s -> %s" % [JSON.stringify(ra), JSON.stringify(rb)]})
	var spa: Vector3 = _v3((t.get("spawn", {}) as Dictionary).get("pos"))
	var spb: Vector3 = _v3((back.get("spawn", {}) as Dictionary).get("pos"))
	if spa.distance_to(spb) > 0.002:
		out.append({"kind": "roundtrip", "detail": "spawn moved %s -> %s" % [str(spa), str(spb)]})
	return out


func _entry_key(e: Dictionary) -> String:
	var auto: Array = []
	if e.get("auto") is Array:
		for x in e["auto"]:
			auto.append(str(x))
	auto.sort()
	if e.has("mark"):
		return "M%d:%s:arc%s:orb%s:off%s:auto%s" % [int(e.get("item", -1)), str(e["mark"]), str(bool(e.get("arc", true))), str(bool(e.get("orbit", false))), str(bool(e.get("off", false))), ",".join(auto)]
	var hin: String = JSON.stringify(e.get("h_in")) if e.get("h_in") is Array else "-"
	var hout: String = JSON.stringify(e.get("h_out")) if e.get("h_out") is Array else "-"
	return "G%d:o%d:f%s:pl%s:ei%s:ss%s:lo%s:off%s:auto%s:h%s/%s" % [int(e.get("item", -1)), int(e.get("opening", 0)), str(bool(e.get("flip", false))),
		str(e.get("plane") is Dictionary), str(bool(e.get("either", false))), str(bool(e.get("split_s", false))), str(bool(e.get("loop_over", false))),
		str(bool(e.get("off", false))), ",".join(auto), hin.left(40), hout.left(40)]
