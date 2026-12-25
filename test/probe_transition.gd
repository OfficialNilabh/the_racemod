extends Node
# How the menu camera feels when a player steps through the tracks with the arrow button (owner 2026-12-25: "work on the transition
# speed its too slow and there feels like a delay").  Every step: how long the click blocks, when the picture starts to move, when it
# is 90 % there, when it stands, the slowest frames on the way, and that it goes through nothing.  Then hasty clicking.
#   python tools/qa_line_run.py --run trans0 --mode trans --script test/probe_transition.gd [--from 0 --to 139]
var cfg: Dictionary = {}
var OUT: String = ""
var _t0: int = 0
var _lines: PackedStringArray = PackedStringArray()
var mod: Node
var overview: Control
var course: Node3D

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000
	_t0 = Time.get_ticks_msec()
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 144

func _log(text: String) -> void:
	_lines.append("%7.1f %s" % [float(Time.get_ticks_msec() - _t0) / 1000.0, text])
	var f: FileAccess = FileAccess.open(OUT + "log_trans.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _hit(a: Vector3, b: Vector3) -> bool:
	if a.distance_to(b) < 1e-3:
		return false
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(a, b, 0xFFFFFFFF)
	q.hit_back_faces = true
	return not course.get_world_3d().direct_space_state.intersect_ray(q).is_empty()

# One click; watched until the camera stands (or `longest` seconds).
func _step(by: int, longest: float) -> Dictionary:
	var cam: Camera3D = overview.get("camera")
	var from: Transform3D = cam.global_transform
	var click: int = Time.get_ticks_usec()
	mod.call("step_track", by)
	var block: float = float(Time.get_ticks_usec() - click) / 1000.0
	var track: Array = []
	var last: Vector3 = from.origin
	var before: int = Time.get_ticks_usec()
	var frames: PackedFloat32Array = PackedFloat32Array()
	var hits: int = 0
	var room: float = 99.0
	while track.is_empty() or float(Time.get_ticks_usec() - click) / 1e6 < longest:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		if track.size() > 0:
			frames.append(float(now - before) / 1000.0)
		before = now
		var p: Vector3 = cam.global_position
		track.append([float(now - click) / 1000.0, p, cam.global_transform.basis.get_rotation_quaternion()])
		if _hit(last, p):
			hits += 1
		room = minf(room, overview.get("nav").clear(p))
		last = p
		if (overview.get("_flight") as Dictionary).is_empty() and track.size() > 3:
			break
	var end: Array = track[-1]
	var way: float = maxf(from.origin.distance_to(end[1]), 0.001)
	var spin: float = maxf(from.basis.get_rotation_quaternion().angle_to(end[2]), 0.001)
	var first: float = -1.0
	var most: float = -1.0
	var length: float = 0.0
	var prev: Vector3 = from.origin
	for t: Array in track:
		length += prev.distance_to(t[1])
		prev = t[1]
	var gone: float = 0.0
	prev = from.origin
	for t: Array in track:
		gone += prev.distance_to(t[1])
		prev = t[1]
		var turned: float = from.basis.get_rotation_quaternion().angle_to(t[2])
		# Movement the eye sees: 1.5 % of the way or 1.5 degrees.
		if first < 0.0 and (gone > maxf(length * 0.015, 0.05) or rad_to_deg(turned) > 1.5):
			first = t[0]
		if most < 0.0 and gone >= length * 0.9 and turned >= spin * 0.85:
			most = t[0]
	var sorted: Array = Array(frames)
	sorted.sort()
	return {"block": block, "first": first, "most": most, "end": end[0], "length": length, "straight": way, "turn": rad_to_deg(spin), "worst": sorted[-1] if not sorted.is_empty() else 0.0,
		"slow": sorted.filter(func(x: float) -> bool: return x > 16.7).size(), "frames": sorted.size(), "hits": hits, "room": room}

func _stat(rows: Array, key: String) -> String:
	var a: Array = rows.map(func(r: Dictionary) -> float: return float(r[key]))
	a.sort()
	return "%-7s median %7.1f  p90 %7.1f  max %7.1f" % [key, a[a.size() / 2], a[int(a.size() * 0.9)], a[-1]]

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	mod = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(1.0)
	gs.call("set_paused", true)
	await _wait(0.8)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(2.0)
	overview = mod.get("overview")
	course = mod.get("course")
	var guide: Node3D = course.get("guide")
	var rows: Array = []
	var only: String = str(cfg.get("only", ""))
	var n: int = 0 if only.contains("hasty") else mini(int(cfg.get("to", 139)), 139) - int(cfg.get("from", 0))
	if only.contains("noai"):
		(mod.get("tracks").get("prefs") as Dictionary)["ai_line"] = false
	if only.contains("nonav"):
		overview.set("nav", null)
	for i: int in n:
		var d: Dictionary = await _step(1, 7.0)
		d["id"] = str(mod.get("track_id"))
		d["kept"] = int(guide.get("kept_hits")) if guide.get("kept_hits") != null else -1
		rows.append(d)
		# A player looks at the track for a moment.
		await _wait(0.6)
	for k: String in (["block", "first", "most", "end", "length", "turn", "worst", "slow"] if n > 0 else []):
		_log(_stat(rows, k))
	if n > 0:
		_log("through things: %d, least room %.2f, lines ready-made %s" % [rows.filter(func(r: Dictionary) -> bool: return int(r["hits"]) > 0).size(), rows.map(func(r: Dictionary) -> float: return r["room"]).min(), str(rows[-1]["kept"])])
	# The same tracks again, back: everything has been shown once.
	var again: Array = []
	for i: int in mini(n, 40):
		again.append(await _step(-1, 7.0))
		await _wait(0.4)
	_log("back over the last 40")
	for k: String in (["block", "first", "most", "end", "worst", "slow"] if n > 0 else []):
		_log(_stat(again, k))
	# Hasty clicking: the next click comes while the camera is still on its way.
	var hasty: Array = []
	for pace: float in ([0.15, 0.3, 0.6] if n > 0 else [0.15, 0.3, 0.05, 0.15, 0.3, 0.05, 0.15, 0.3]):
		for i: int in (14 if n > 0 else 60):
			var h: Dictionary = await _step(1 if i % 7 != 6 else -1, pace) if overview.get("nav") != null else {}
			if h.is_empty():
				mod.call("step_track", 1)
				await _wait(pace)
				continue
			hasty.append(h)
			if n == 0:
				_log("pace %.2f, %d: %s block %.0f" % [pace, i, str(mod.get("track_id")), h["block"]])
		await _wait(3.0)
	if hasty.is_empty():
		hasty = [{"block": 0.0, "first": 0.0, "worst": 0.0, "hits": 0, "room": 9.0}]
	_log("hasty clicking")
	for k: String in ["block", "first", "worst"]:
		_log(_stat(hasty, k))
	_log("through things: %d, least room %.2f" % [hasty.filter(func(r: Dictionary) -> bool: return int(r["hits"]) > 0).size(), hasty.map(func(r: Dictionary) -> float: return r["room"]).min()])
	var f: FileAccess = FileAccess.open(OUT + "done_trans.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"steps": rows, "again": again, "hasty": hasty}, "\t"))
	f.close()
	_log("DONE")
	get_tree().quit()
