extends Node
# Racing-line demo: a test course with every case from the owner's sketch (power loop through the same gate,
# ladder, gate facing back = split-S, side-by-side pair, raised gate, hurdle, flag turn), shown as
#  1. an orbit round the whole line (preview), frames test/linedemo/orbit_####.jpg
#  2. a flight along the line through the race (the lit stretch two gates ahead), frames fpv_####.jpg
#  3. a chase view behind the drone (the line seen from outside, in race mode), frames chase_####.jpg
# The course file is put into the tracks folder for the run and removed again.

const OUT: String = "D:/ClaudeProjects/zone-racemod/test/linedemo/"
const DEMO: String = "user://racemod/My Tracks/zz_line_demo.json"
const FPS: float = 30.0
const SPEED: float = 13.0

var _lines: PackedStringArray = PackedStringArray()
var _counts: Dictionary = {}
var _args: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	for a: String in OS.get_cmdline_user_args():
		var kv: PackedStringArray = a.split("=")
		_args[kv[0].trim_prefix("--")] = kv[1] if kv.size() > 1 else "1"
	_run.call_deferred()


func _log(text: String) -> void:
	_lines.append(text)
	print("[demo] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _frame(kind: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1280:
		img.resize(1280, 720, Image.INTERPOLATE_BILINEAR)
	var n: int = int(_counts.get(kind, 0))
	_counts[kind] = n + 1
	img.save_jpg(OUT + "%s_%04d.jpg" % [kind, n], 0.88)


func _course() -> Dictionary:
	# x east, z south of the large zone's centre, y up. Yaw 0 = flown north (-z), 180 = flown south.
	var items: Array = [
		{"gate": "ZPS", "pos": [0, 0, 0], "yaw": 0, "on": -1},          # 0 start
		{"gate": "C02", "pos": [0, 0, -16], "yaw": 0, "on": -1},        # 1 power loop: flown twice the same way
		{"gate": "C02S", "pos": [0, 0, -36], "yaw": 0, "on": -1},       # 2-4 ladder, all three levels the same way
		{"gate": "C02S", "pos": [0, 2.471, -36], "yaw": 0, "on": 2},
		{"gate": "C02", "pos": [0, 4.942, -36], "yaw": 0, "on": 3},
		{"gate": "C02", "pos": [0, 0, -56], "yaw": 180, "on": -1},      # 5 faces back towards us: split-S
		{"gate": "C02", "pos": [11, 0, -42], "yaw": 180, "on": -1},     # 6-7 side by side, both flown south
		{"gate": "C02", "pos": [14.07, 0, -42], "yaw": 180, "on": -1, "beside": 6},
		{"gate": "C02S", "pos": [13, 0, -22], "yaw": 180, "on": -1},    # 8-9 double stack: top flown south, then split-S into the bottom one north
		{"gate": "C02", "pos": [13, 2.471, -22], "yaw": 180, "on": 8},
		{"gate": "C09", "pos": [13, 0, -8], "yaw": 180, "on": -1},      # 10 hurdle
		{"gate": "ZPF", "pos": [7, 0, 9], "yaw": 0, "on": -1},          # 11 flag: round it, back to the start
		{"gate": "C02", "pos": [26, 0, -30], "yaw": 0, "on": -1},       # 12 flown north, then straight back south
	]
	var route: Array = [
		{"item": 0, "opening": 0, "flip": false},
		{"item": 1, "opening": 0, "flip": false},
		{"item": 1, "opening": 0, "flip": false},
		{"item": 2, "opening": 0, "flip": false},
		{"item": 3, "opening": 0, "flip": false},
		{"item": 4, "opening": 0, "flip": false},
		{"item": 5, "opening": 0, "flip": false},
		{"item": 6, "opening": 0, "flip": false},
		{"item": 7, "opening": 0, "flip": false},
		{"item": 9, "opening": 0, "flip": false},
		{"item": 8, "opening": 0, "flip": true},
		{"item": 12, "opening": 0, "flip": false},
		{"item": 12, "opening": 0, "flip": true},
		{"item": 10, "opening": 0, "flip": false},
		{"item": 11, "mark": "right"},
	]
	return {"version": 2, "id": "zz_line_demo", "name": "Racing line demo", "zone": "large", "laps": 3, "series": "My tracks",
		"drone": {"vehicle": "5in_racer"}, "spawn": {"pos": [0, 0.3, 12], "yaw": 0, "auto": false}, "items": items, "route": route,
		"preview": {"pos": [34, 22, 26], "look": [6, 2, -24], "fov": 50}}


func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_current_screen(DisplayServer.get_primary_screen())
	await _wait(0.3)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod").get_node_or_null("Mod")
	var f: FileAccess = FileAccess.open(DEMO, FileAccess.WRITE)
	f.store_string(JSON.stringify(_course(), "\t"))
	f.close()
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	await _wait(1.5)
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	var tracks: RefCounted = mod.get("tracks")
	var course: Node3D = mod.get("course")
	var overview: Control = mod.get("overview")
	var player: Node3D = ingame.get_node("%Player")
	var handler: Node = ingame.get_node("TrackHandler")
	tracks.scan_user()
	pause.call("open_page", "Racing")
	var pick: String = OS.get_environment("ZR_DEMO_TRACK")
	mod.call("select_track", pick if pick != "" else "zz_line_demo")
	await _wait(2.0)
	var guide: Node3D = course.get("guide")
	_log("demo track: %d checkpoints, lap %.1f m, run-up %.1f m" % [(course.call("checkpoints") as Array).size(), float(guide.get("lap_length")), float(guide.get("run_up_length"))])
	# Everything the line is built from, for offline work on the line (test/checkproj/tests/line_offline.gd).
	var dump: Dictionary = {"nodes": [], "tops": [], "hint": course.call("scale_hint")}
	var spawn_xf: Transform3D = course.call("spawn_transform")
	dump["spawn"] = [spawn_xf.origin.x, spawn_xf.origin.y, spawn_xf.origin.z]
	dump["spawn_dir"] = [-spawn_xf.basis.z.x, -spawn_xf.basis.z.y, -spawn_xf.basis.z.z]
	dump["floor"] = course.call("ground_at", spawn_xf.origin)
	for node: Dictionary in course.call("path_nodes"):
		var o: Dictionary = {"type": node.get("type")}
		for key: String in ["pos", "dir"]:
			if node.has(key):
				var v: Vector3 = node[key]
				o[key] = [v.x, v.y, v.z]
		if node.has("size"):
			o["size"] = [(node["size"] as Vector2).x, (node["size"] as Vector2).y]
		if node.has("side"):
			o["side"] = node["side"]
		dump["nodes"].append(o)
	for t: Vector3 in course.call("structure_tops"):
		dump["tops"].append([t.x, t.y, t.z])
	var df: FileAccess = FileAccess.open(OUT + ("course_dump_%s.json" % OS.get_environment("ZR_DEMO_TRACK") if OS.get_environment("ZR_DEMO_TRACK") != "" else "course_dump.json"), FileAccess.WRITE)
	df.store_string(JSON.stringify(dump, "	"))
	df.close()
	var centre: Vector3 = Vector3.ZERO
	var pts: PackedVector3Array = guide.get("loop_points")
	for p: Vector3 in pts:
		centre += p
	centre /= float(maxi(pts.size(), 1))
	var only: String = str(_args.get("only", OS.get_environment("ZR_DEMO_ONLY")))

	# ---- 1. orbit, the whole line
	if only == "dump":
		DirAccess.remove_absolute(ProjectSettings.globalize_path(DEMO))
		get_tree().quit()
		return
	if only == "" or only == "orbit":
		var orbit_frames: int = int(_args.get("orbit_frames", int(OS.get_environment("ZR_DEMO_FRAMES")) if OS.get_environment("ZR_DEMO_FRAMES") != "" else 180))
		for i: int in orbit_frames:
			var a: float = TAU * float(i) / float(orbit_frames) + 0.6
			var eye: Vector3 = centre + Vector3(cos(a) * 42.0, 20.0, sin(a) * 42.0)
			overview.call("fly_to", eye, centre + Vector3(0, 1.5, 0), 50.0, true)
			await get_tree().process_frame
			await _frame("orbit")
		# close-ups of the loops
		for spec: Array in [["powerloop", Vector3(0, 2, -16), Vector3(14, 5, -6)], ["ladder", Vector3(0, 4, -36), Vector3(16, 7, -26)],
				["splits", Vector3(0, 2, -56), Vector3(-14, 6, -46)], ["pair", Vector3(12.5, 2, -42), Vector3(26, 6, -32)],
				["flag", Vector3(7, 1, 4), Vector3(-6, 9, 18)]]:
			overview.call("fly_to", spec[1] + spec[2], spec[1], 50.0, true)
			await _wait(0.3)
			await _frame("still_" + str(spec[0]))

	# ---- 2. flight along the line in a race
	if only == "" or only == "fpv" or only == "chase":
		mod.call("start_race")
		await _wait(1.5)
		var lap: float = float(guide.get("lap_length"))
		var step: float = SPEED / FPS
		var up: Vector3 = Vector3.UP
		var tilt: float = deg_to_rad(float(_args.get("tilt", 28.0)))
		var cam: Camera3D = null
		if only == "chase":
			cam = Camera3D.new()
			cam.fov = 70.0
			# The game draws its view in a viewport of its own: put the chase camera in the same one.
			var host: Node = ingame
			for c: Node in ingame.find_children("*", "Camera3D", true, false):
				if (c as Camera3D).current and c.get_viewport() != null:
					host = c.get_viewport()
			host.add_child(cam)
			cam.make_current()
		var s: float = lap - 9.0
		var end_s: float = lap * 2.0 + 2.0
		var chase_pos: Vector3 = Vector3.INF
		while s < end_s:
			var here: Vector3 = guide.call("point_at", fposmod(s, lap))
			var ahead: Vector3 = guide.call("point_at", fposmod(s + 0.8, lap))
			var fwd: Vector3 = (ahead - here).normalized()
			# The frame a real quad would hold: its thrust (body up) points along acceleration + gravity, so it
			# banks into turns, is upside down over the top of a loop and level on straights.
			var back: Vector3 = guide.call("point_at", fposmod(s - 1.5, lap))
			var front: Vector3 = guide.call("point_at", fposmod(s + 1.5, lap))
			var dt: float = 1.5 / SPEED
			var accel: Vector3 = (front - 2.0 * here + back) / (dt * dt)
			var thrust: Vector3 = accel + Vector3.UP * 9.81
			thrust -= fwd * fwd.dot(thrust)
			if thrust.length() > 2.0:
				up = up.slerp(thrust.normalized(), 0.35).normalized() if up.dot(thrust.normalized()) > -0.95 else thrust.normalized()
			up = (up - fwd * fwd.dot(up)).normalized()
			var b: Basis = Basis.looking_at(fwd, up)
			# The FPV camera looks up from the frame: pitch the frame down so the camera looks along the path.
			b = b.rotated(b.x, -tilt)
			player.global_transform = Transform3D(b, here)
			if "linear_velocity" in player:
				player.set("linear_velocity", fwd * SPEED)
			if cam != null:
				var want: Vector3 = here - fwd * 4.5 + Vector3.UP * 1.6
				chase_pos = want if chase_pos == Vector3.INF else chase_pos.lerp(want, 0.25)
				cam.global_position = chase_pos
				cam.look_at(here + fwd * 3.0, Vector3.UP)
			await get_tree().physics_frame
			await get_tree().physics_frame
			await _frame("chase" if cam != null else "fpv")
			s += step
		_log("flight: next gate %s, gates passed %s" % [str(handler.get("_next_gate_idx")), str(handler.get("_gates_passed"))])
		if cam != null:
			cam.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DEMO))
	_log("frames: %s" % str(_counts))
	_log("DONE")
	get_tree().quit()
