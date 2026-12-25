extends Node
# The modelled leaderboards on every court (2026-12-25): legs on the ground, clear of the racing lines and pieces, pictures from the menu's view
# and from close by, frame times with and without.
#   python tools/qa_line_run.py --run boards --mode boards --script test/probe_boards.gd [--only large,small]
var cfg: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _t0: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t0 = Time.get_ticks_msec()
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(OUT + "shots")
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 90

func _log(text: String) -> void:
	_lines.append("%7.1f %s" % [float(Time.get_ticks_msec() - _t0) / 1000.0, text])
	print("[boards] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log_boards.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String, view: Viewport = null) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = (view if view != null else get_tree().root).get_texture().get_image()
	img.resize(1600, 900, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + "shots/%s.jpg" % label, 0.9)

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(1.0)
	gs.call("set_paused", true)
	await _wait(0.6)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(1.0)
	var tracks: RefCounted = mod.get("tracks")
	var course: Node3D = mod.get("course")
	var board: Node3D = mod.get("board")
	mod.call("set_pref", "leaderboards", true)
	# made-up times, in memory only
	var times: Dictionary = tracks.get("_times")
	var names: Array = ["NOVA", "KESTREL", "BLADE", "ORBIT", "TORQUE", "VAPOR"]
	var by_zone: Dictionary = {}
	for t: Dictionary in tracks.call("all_tracks"):
		if bool(t.get("builtin", false)):
			by_zone.get_or_add(str(t.get("zone")), []).append(str(t["id"]))
	var space: PhysicsDirectSpaceState3D = course.get_world_3d().direct_space_state
	for z: String in by_zone:
		if str(cfg.get("only", "")) != "" and not z in str(cfg["only"]).split(","):
			continue
		var first: bool = true
		var near: float = 99.0
		var near_id: String = ""
		var piece: float = 99.0
		var piece_id: String = ""
		for id: String in by_zone[z]:
			if first:
				var demo: Array = []
				for k: int in names.size():
					demo.append({"time_ms": 41000 + k * 830, "laps": 3, "pilot": names[k], "date": "2026-12-25 12:00", "splits": [], "vehicle": "5in_racer"})
				times[id] = demo
			mod.call("select_track", id)
			await _wait(1.6 if first else 0.25)
			var stand: Object = (board.get("_stands") as Dictionary)[z]
			var stood: Transform3D = (stand.get("holder") as Node3D).global_transform.orthonormalized()
			var body: Node = board.get("_body")
			var guide: Object = course.get("guide")
			var pts: PackedVector3Array = guide.get("loop_points") + guide.get("run_points")
			var round_: AABB = AABB(pts[0], Vector3.ZERO)
			for p: Vector3 in pts:
				round_ = round_.expand(p)
			round_ = round_.grow(12.0)
			var boxes: Array = []              # of every board, not only this court's
			var mine: Array = []
			for cs: Node in body.get_children():
				var half: Vector3 = ((cs as CollisionShape3D).shape as BoxShape3D).size * 0.5
				if round_.has_point((cs as CollisionShape3D).global_position):
					boxes.append([(cs as CollisionShape3D).global_transform.affine_inverse(), half])
				if (cs as Node3D).global_position.distance_to(stood.origin) < 9.0:
					mine.append([stood.affine_inverse() * (cs as Node3D).global_position, half])
			var measure: Callable = func(p: Vector3) -> float:
				var d: float = 99.0
				for b: Array in boxes:
					var e: Vector3 = ((b[0] as Transform3D) * p).abs() - (b[1] as Vector3)
					d = minf(d, e.max(Vector3.ZERO).length())
				return d
			for p: Vector3 in pts:
				var d: float = measure.call(p)
				if d < near:
					near = d
					near_id = id
			for node: Variant in course.get("_item_nodes"):
				if node != null and is_instance_valid(node):
					var d2: float = measure.call((node as Node3D).global_position + Vector3(0, 1, 0))
					if d2 < piece:
						piece = d2
						piece_id = id
			if first:
				first = false
				var legs: Array = []
				for cs2: Array in mine.slice(1):
					var foot: Vector3 = stood * Vector3((cs2[0] as Vector3).x, (cs2[0] as Vector3).y - (cs2[1] as Vector3).y, (cs2[0] as Vector3).z)
					var q3: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(foot + Vector3(0, 0.5, 0), foot - Vector3(0, 3, 0), 1, [(body as CollisionObject3D).get_rid()] as Array[RID])
					var hit: Dictionary = space.intersect_ray(q3)
					legs.append(snappedf(foot.y - float((hit["position"] as Vector3).y), 0.01) if not hit.is_empty() else "none")
				_log("%-8s %s foot over ground %s  points %d" % [z, stand.get("kind"), legs, pts.size()])
				await _wait(1.5)
				await _shot(z + "_menu")
				# from close by, with a camera of our own in the same world
				var sub: SubViewport = SubViewport.new()
				sub.size = Vector2i(1600, 900)
				sub.world_3d = course.get_world_3d()
				sub.msaa_3d = Viewport.MSAA_4X
				sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
				add_child(sub)
				var cam: Camera3D = Camera3D.new()
				sub.add_child(cam)
				cam.fov = 55
				var size: float = float((tracks.call("zone", z)["board"] as Dictionary)["width"])
				var at: Vector3 = stood.origin
				var b3: Basis = stood.basis
				for v: Array in [["front", Vector3(0.45, -0.05, 1.25)], ["close", Vector3(-0.18, 0.02, 0.5)], ["back", Vector3(-0.5, 0.05, -1.1)]]:
					cam.look_at_from_position(at + b3 * ((v[1] as Vector3) * size), at + Vector3(0, -0.06 * size, 0) + b3 * Vector3((-0.18 * size) if str(v[0]) == "close" else 0.0, 0, 0))
					cam.current = true
					await _wait(0.6)
					await _shot("%s_%s" % [z, v[0]], sub)
				sub.queue_free()
		_log("%-8s nearest line %.2f m (%s), nearest piece %.2f m (%s), %d tracks" % [z, near, near_id, piece, piece_id, (by_zone[z] as Array).size()])
	# all of them at once: every print there, and what the courts nobody is on show
	var there: int = 0
	for z2: String in board.get("_stands"):
		var st: Object = board.get("_stands")[z2]
		var pic: Texture2D = st.get("picture")
		there += 1 if pic != null else 0
		_log("%-8s %s print %s of %s  lamps %s" % [z2, st.get("kind"), pic.get_size() if pic != null else "none", str(st.get("key")).left(90), str(st.get("lamp_text")).left(60)])
	_log("%d of %d boards stand with a print" % [there, (board.get("_stands") as Dictionary).size()])
	# what it costs
	for on: bool in [true, false, true, false]:
		board.visible = on
		await _wait(0.5)
		var n: int = 0
		var gpu: float = 0.0
		var vp: RID = course.get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(vp, true)
		await _wait(0.2)
		for i: int in 90:
			await get_tree().process_frame
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(vp)
			n += 1
		_log("board %s: %.3f ms on the card" % ["shown" if on else "hidden", gpu / n])
	_log("DONE")
	var f: FileAccess = FileAccess.open(OUT + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	get_tree().quit()
