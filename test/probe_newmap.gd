extends Node
# The race map of 2026-12-25 (Kowloon Tsai Park) in the real game: every built-in track shown in the menu the way a player browses them.
#   python tools/qa_line_run.py --run map1 --mode views --script test/probe_newmap.gd [--from 0 --to 70 --only x]
# For each track: the flight there is watched frame by frame (a ray from the camera's last place to the new one must hit nothing solid; room
# round the camera, speed and turning rate), then a picture. Then turning and zooming by "mouse", the board, and frame times.
# test/line_qa/<run>/views/*.jpg, views.json
const ROOT: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/"
var cfg: Dictionary = {}
var OUT: String = ""
var mod: Node
var tracks: RefCounted
var course: Node3D
var overview: Control
var _t0: int = 0
var _lines: PackedStringArray = PackedStringArray()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t0 = Time.get_ticks_msec()
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = ROOT + str(cfg["run"]) + "/"
	DirAccess.make_dir_recursive_absolute(OUT + "views")
	_run.call_deferred()

# No more frames than needed: the PC went down under full load on 2026-12-25.
func _process(_delta: float) -> void:
	Engine.max_fps = 90

func _log(text: String) -> void:
	_lines.append("%7.1f %s" % [float(Time.get_ticks_msec() - _t0) / 1000.0, text])
	print("[newmap] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log_%s.txt" % cfg["mode"], FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _finish(res: Dictionary) -> void:
	var f: FileAccess = FileAccess.open(OUT + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	f.store_string(JSON.stringify(res, "\t"))
	f.close()
	_log("DONE")
	get_tree().quit()

func _shot(label: String, wide: int = 1280) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > wide:
		img.resize(wide, int(float(wide) * img.get_height() / img.get_width()), Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + "views/%s.jpg" % label, 0.88)

# Watches the camera until it stands still.
func _watch(longest: float) -> Dictionary:
	var cam: Camera3D = overview.get("camera")
	var nav: RefCounted = overview.get("nav")
	var space: PhysicsDirectSpaceState3D = course.get_world_3d().direct_space_state
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
	ray.collide_with_areas = false
	ray.collision_mask = 0xFFFFFFFF
	ray.hit_back_faces = true
	var last: Vector3 = cam.global_position
	var last_dir: Vector3 = -cam.global_transform.basis.z
	var d: Dictionary = {"hits": [], "room": 99.0, "speed": 0.0, "spin": 0.0, "frames": 0, "length": 0.0, "slow_frame": 0.0, "jerk": 0.0}
	var t0: int = Time.get_ticks_usec()
	var before: int = t0
	# Speeds over stretches of 50 ms: single frames say nothing (their times are uneven).
	var from: Array = [0.0, last, last_dir]
	var clock: float = 0.0
	while float(Time.get_ticks_usec() - t0) / 1e6 < longest:
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		var dt: float = maxf(float(now - before) / 1e6, 1e-5)
		before = now
		var p: Vector3 = cam.global_position
		var dir: Vector3 = -cam.global_transform.basis.z
		var step: float = p.distance_to(last)
		if step > 1e-4:
			ray.from = last
			ray.to = p
			var hit: Dictionary = space.intersect_ray(ray)
			if not hit.is_empty() and (d["hits"] as Array).size() < 6:
				(d["hits"] as Array).append([str((hit["collider"] as Node).get_parent().name), snappedf(p.x, 0.1), snappedf(p.y, 0.1), snappedf(p.z, 0.1)])
			d["length"] = float(d["length"]) + step
			d["room"] = minf(float(d["room"]), nav.clear(p))
			if int(d["frames"]) > 2:
				d["slow_frame"] = maxf(float(d["slow_frame"]), dt * 1000.0)
		clock += minf(dt, 1.0 / 30.0)
		if clock - float(from[0]) >= 0.05:
			var part: float = clock - float(from[0])
			d["speed"] = maxf(float(d["speed"]), p.distance_to(from[1]) / part)
			d["spin"] = maxf(float(d["spin"]), rad_to_deg((from[2] as Vector3).angle_to(dir)) / part)
			from = [clock, p, dir]
		d["frames"] = int(d["frames"]) + 1
		last = p
		last_dir = dir
		if (overview.get("_flight") as Dictionary).is_empty() and int(d["frames"]) > 8:
			break
	d["seconds"] = float(Time.get_ticks_usec() - t0) / 1e6
	for k: String in ["room", "speed", "spin", "length", "slow_frame", "seconds"]:
		d[k] = snappedf(float(d[k]), 0.01)
	return d

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(0.5)
	var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
	mod = get_tree().root.get_node("ZRaceMod").get_node("Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 200.0:
		await _wait(0.5)
		waited += 0.5
	if int(mod.get("_attached_to")) == 0:
		_finish({"error": "not attached"})
		return
	_log("attached after %.1f s" % waited)
	await _wait(1.0)
	gs.call("set_paused", true)
	await _wait(0.8)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(1.0)
	tracks = mod.get("tracks")
	course = mod.get("course")
	overview = mod.get("overview")
	(tracks.get("prefs") as Dictionary)["ai_line"] = false
	(tracks.get("prefs") as Dictionary)["mirror"] = bool(cfg.get("mirror", false))
	var all: Array = tracks.call("all_tracks")
	var out: Array = []
	var only: String = str(cfg.get("only", ""))
	for i: int in range(int(cfg.get("from", 0)), mini(int(cfg.get("to", 100000)), all.size())):
		var id: String = str(all[i]["id"])
		if only != "" and not id.contains(only):
			continue
		if float(Time.get_ticks_msec() - _t0) / 1000.0 > float(cfg.get("budget_s", 520.0)):
			_log("budget reached at %d" % i)
			break
		var t0: int = Time.get_ticks_usec()
		mod.call("select_track", id)
		var ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		if i % 12 == 5:
			_mid(id)
		var d: Dictionary = await _watch(6.0)
		d.merge({"i": i, "id": id, "zone": all[i]["zone"], "select_ms": snappedf(ms, 0.1), "fov": snappedf(float(overview.get("_goal_fov")), 0.1)})
		out.append(d)
		if not (d["hits"] as Array).is_empty() or float(d["room"]) < 0.4:
			_log("%s (%s): hits %s room %.2f" % [id, d["zone"], str(d["hits"]), d["room"]])
		await _shot("%03d_%s" % [i, id.trim_prefix("builtin_")])
	# Turning all the way round and zooming, as with the mouse, at a few courts.
	var turns: Array = []
	var places: Array = ["large", "small", "tennis2", "tables", "track", "medium", "climb"]
	if (cfg.get("set", {}) as Dictionary).has("turns"):               # --set turns=small,small,large
		places = Array(str(cfg["set"]["turns"]).split(","))
	for z: String in places:
		mod.call("select_zone", z)
		await _watch(6.0)
		var cam: Camera3D = overview.get("camera")
		var nav: RefCounted = overview.get("nav")
		var least: float = 99.0
		var jump: float = 0.0
		var last: Vector3 = cam.global_position
		var space: PhysicsDirectSpaceState3D = course.get_world_3d().direct_space_state
		var hits: int = 0
		for k: int in 620:
			if k < 360:
				overview.call("orbit", Vector2(2.5, 0.0))
			elif k < 420:
				overview.call("orbit", Vector2(0.0, -1.2))
			elif k < 500:
				overview.call("orbit", Vector2(3.0, 0.0))
			elif k % 10 == 0:
				overview.call("zoom", -1.0 if k < 560 else 1.0)
			await get_tree().process_frame
			var p: Vector3 = cam.global_position
			var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(last, p, 0xFFFFFFFF)
			if p.distance_to(last) > 1e-3 and not space.intersect_ray(q).is_empty():
				hits += 1
			least = minf(least, nav.clear(p))
			if str((cfg.get("set", {}) as Dictionary).get("trace", "")) == "1" and k >= 495:
				var fl: Dictionary = overview.get("_flight")
				_log("  %d pos %s step %.2f fly %s goal y%.3f p%.3f d%.2f now y%.3f p%.3f d%.2f shown %.2f held %s pushed %.2f replan %.2f" % [k, str(p), p.distance_to(last), ("%.2f/%.2f to d%.2f" % [fl["t"], fl["time"], fl["to_dist"]]) if not fl.is_empty() else "-", overview.get("_goal_yaw"), overview.get("_goal_pitch"), overview.get("_goal_dist"), overview.get("_yaw"), overview.get("_pitch"), overview.get("_dist"), overview.get("_shown"), str(overview.get("_held")), overview.get("_pushed"), overview.get("_replan")])
			if p.distance_to(last) > maxf(jump, 3.0):
				_log("  step %d: %.2f m  %s -> %s  flight %s  goal %s %.2f %.2f %.2f at %.2f %.2f %.2f shown %.2f" % [k, p.distance_to(last), str(last), str(p), str(overview.get("_flight")).left(700), str(overview.get("_goal_target")), overview.get("_goal_yaw"), overview.get("_goal_pitch"), overview.get("_goal_dist"), overview.get("_yaw"), overview.get("_pitch"), overview.get("_dist"), overview.get("_shown")])
			jump = maxf(jump, p.distance_to(last))
			last = p
			if k in [90, 180, 270]:
				await _shot("turn_%s_%d" % [z, k], 960)
		turns.append({"zone": z, "least_room": snappedf(least, 0.01), "largest_step": snappedf(jump, 0.01), "hits": hits})
		_log("turning at %s: room %.2f, largest step %.2f m, through things %d" % [z, least, jump, hits])
	var bad: Array = out.filter(func(d: Dictionary) -> bool: return not (d["hits"] as Array).is_empty())
	var f: FileAccess = FileAccess.open(OUT + "views_%d.json" % int(cfg.get("from", 0)), FileAccess.WRITE)
	f.store_string(JSON.stringify({"views": out, "turns": turns}, "\t"))
	f.close()
	_finish({"tracks": out.size(), "flights_through_things": bad.map(func(d: Dictionary) -> Array: return [d["id"], d["hits"]]), "turns": turns,
		"least_room": out.map(func(d: Dictionary) -> float: return d["room"]).min(), "top_speed": out.map(func(d: Dictionary) -> float: return d["speed"]).max(),
		"top_spin": out.map(func(d: Dictionary) -> float: return d["spin"]).max(), "select_ms_max": out.map(func(d: Dictionary) -> float: return d["select_ms"]).max()})

# A picture half way.
func _mid(id: String) -> void:
	await _wait(1.4)
	await _shot("mid_" + id.trim_prefix("builtin_"), 960)
