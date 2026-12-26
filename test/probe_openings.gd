extends Node
# Owner 2026-12-25: every opening of a piece goes into the race order on its own, category order, the shipped Mambo tracks.
#   python tools/qa_line_run.py --run openings --mode openings --script test/probe_openings.gd
var cfg: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _t0: int = 0
var fails: int = 0
var gs: Node
var mod: Node
var pause: Node
var G: GDScript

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
	print("[openings] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log_openings.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _check(ok: bool, what: String) -> void:
	if not ok:
		fails += 1
	_log(("ok    " if ok else "FAIL  ") + what)

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	img.resize(1600, 900, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + "shots/%s.jpg" % label, 0.9)

# The board of the court in use from close by, with a camera of its own.
func _board_shot(label: String) -> void:
	var b: Node3D = mod.get("board")
	var stand: Object = (b.get("_stands") as Dictionary)[str(b.get("_active"))]
	var at: Transform3D = (stand.get("holder") as Node3D).global_transform.orthonormalized()
	var sub: SubViewport = SubViewport.new()
	sub.size = Vector2i(1600, 900)
	sub.world_3d = (mod.get("course") as Node3D).get_world_3d()
	sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sub)
	var cam: Camera3D = Camera3D.new()
	sub.add_child(cam)
	cam.fov = 50
	var w: float = float((stand.get("spot") as Dictionary)["width"])
	cam.look_at_from_position(at * Vector3(0.1 * w, 0, 0.85 * w), at.origin)
	cam.current = true
	await _wait(1.0)
	await RenderingServer.frame_post_draw
	sub.get_texture().get_image().save_jpg(OUT + "shots/%s.jpg" % label, 0.9)
	_log("      board %s: %s" % [label, stand.get("key")])
	sub.queue_free()

func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var e: InputEventKey = InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		await get_tree().process_frame

func _type(text: String) -> void:
	for i: int in text.length():
		for down: bool in [true, false]:
			var e: InputEventKey = InputEventKey.new()
			e.unicode = text.unicode_at(i) if down else 0
			e.keycode = OS.find_keycode_from_string(text[i].to_upper()) if text[i] != " " else KEY_SPACE
			e.pressed = down
			Input.parse_input_event(e)
			await get_tree().process_frame

func _hover(at: Vector2) -> void:
	var m: InputEventMouseMotion = InputEventMouseMotion.new()
	m.position = at
	m.global_position = at
	Input.parse_input_event(m)
	await get_tree().process_frame
	await get_tree().process_frame

func _wheel(at: Vector2, up: bool) -> void:
	for down: bool in [true, false]:
		var b: InputEventMouseButton = InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		b.pressed = down
		b.factor = 1.0
		b.position = at
		b.global_position = at
		Input.parse_input_event(b)
		await get_tree().process_frame

func _dist() -> float:
	return float((mod.get("overview") as Object).call("view_state")["dist"])

func _racing_page() -> void:
	gs.call("set_paused", true)
	await _wait(0.4)
	pause.call("open_page", "Racing")
	await _wait(0.8)

func _wheel_over(c: Control, what: String, moves: bool) -> void:
	if c == null or not c.is_visible_in_tree():
		_log("      (not shown: %s)" % what)
		return
	var r: Rect2 = c.get_global_rect()
	var at: Vector2 = c.get_viewport().get_final_transform() * (r.position + r.size * 0.5)
	await _hover(at)
	var before: float = _dist()
	for i: int in 3:
		await _wheel(at, false)
	for i: int in 2:
		await _wheel(at, true)
	var now: float = _dist()
	var hovered: Control = c.get_viewport().gui_get_hovered_control()
	_check((absf(now - before) > 1e-3) == moves, "wheel over %s %s the view (%.2f -> %.2f, pointer on %s)" % [what, "moves" if moves else "leaves", before, now, hovered])
	for i: int in 3:
		await _wheel(at, true)
	for i: int in 2:
		await _wheel(at, false)

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	gs = get_tree().root.get_node("ZGamestate")
	mod = get_tree().root.get_node("ZRaceMod/Mod")
	G = load("res://racemod/game.gd")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(1.0)
	pause = get_tree().root.get_node("IngameMain").get_node("%PauseMenu")
	await _racing_page()
	var tracks: RefCounted = mod.get("tracks")
	var page: Control = mod.get("page")
	var editor: Control = mod.get("editor")
	var overview: Control = mod.get("overview")
	var course: Node3D = mod.get("course")


	# ---- categories: All tracks, Favorites, Mambo, the rest A to Z, New category under the list
	page.call("name_category", "", "Banana set")
	page.call("name_category", "", "zz last")
	page.set("_series", "")
	page.call("refresh")
	page.call("_open_popup", page.get("_track_popup"))
	await _wait(0.5)
	var names: Array = []
	for c: Node in (page.get("_sort_box") as Node).get_children():
		var b: Button = c as Button if c is Button else c.get_child(0) as Button
		names.append(b.text.rsplit("   ", true, 1)[0])
	_log("      " + str(names))
	_check(names.slice(0, 3) == ["All tracks", "Favorites", "Mambo"], "All tracks, Favorites, Mambo come first")
	var rest: Array = names.slice(3)
	var sorted: Array = rest.duplicate()
	sorted.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	_check(rest == sorted and rest.has("Banana set") and rest.has("My tracks"), "the others A to Z")
	var add_b: Control = (page.get("_new_cat_box") as Node).get_child(0)
	var list_r: Rect2 = (page.get("_sort_scroll") as Control).get_global_rect()
	_check(add_b.is_visible_in_tree() and add_b.get_global_rect().position.y >= list_r.end.y, "New category sits under the list (%s, list ends %.0f)" % [add_b.get_global_rect(), list_r.end.y])
	await _shot("1_categories")
	page.call("_series_pressed", "Mambo")
	await _wait(0.4)
	await _shot("2_mambo")
	var mambo: Array = (page.call("step_pool") as Array).map(func(t: Dictionary) -> String: return str(t.get("name")))
	_log("      Mambo: %s" % [mambo])
	_check(mambo.size() == 6, "six Mambo tracks")
	page.call("_open_popup", null)

	# ---- the Mambo tracks
	mod.call("set_pref", "leaderboards", true)
	for id: String in ["builtin_mambo_two_towers_beginner", "builtin_mambo_sabbath_slalom_beginner", "builtin_mambo_left_or_right_intermediate",
			"builtin_mambo_training_beginner", "builtin_mambo_gotta_go_fast_intermediate", "builtin_mambo_out_of_ideas_already_intermediate"]:
		mod.call("select_track", id)
		await _wait(2.5)
		var t: Dictionary = tracks.call("get_track", id)
		_check(tracks.call("ranked", t), "%s is a shipped track with a leaderboard" % t.get("name"))
		var cps: Array = course.call("checkpoints")
		_check(cps.size() == (t["route"] as Array).size(), "%d gates, all count" % cps.size())
		await _shot("3_" + id)

	# ---- openings
	mod.call("open_editor", true)
	await _wait(1.5)
	overview.call("orbit", Vector2(-120, 60))
	var camera: Camera3D = overview.get("camera")
	var cat: RefCounted = mod.get("catalog")
	for gid: String in ["C27f", "C27g", "C27h", "C06b", "C22l", "ZRD", "A03a", "C17", "C04b", "C30a", "C33c", "C31f"]:
		var tr: Dictionary = editor.get("track")
		var home: Vector3 = (course.call("spawn_transform") as Transform3D).origin
		tr["items"] = [{"gate": gid, "pos": [home.x + 6.0, course.call("ground_at", home + Vector3(6, 2, 0)), home.z], "yaw": 20.0, "on": -1}]
		tr["route"] = []
		editor.set("selected", 0)
		editor.call("_after_edit", true)
		await _wait(0.3)
		editor.call("focus_selected")
		await _wait(0.8)
		var ops: Array = cat.call("openings", gid)
		var titles: Array = editor.call("opening_names", ops, course.call("item_transform", tr["items"][0]))
		var twice: bool = false
		for a: int in titles.size():
			for b: int in a:
				twice = twice or titles[a] == titles[b]
		_check(not twice, "%s: %d openings %s" % [gid, ops.size(), titles])
		if gid in ["C27f", "C27g", "C27h", "ZRD"]:
			await _shot("4_%s_before" % gid)
		# every plus on the map, clicked with the mouse
		var made: int = 0
		for o: int in ops.size():
			var slots: Array = editor.get("_slots")
			var at: Vector3 = Vector3.INF
			for sl: Dictionary in slots:
				if str(sl["kind"]) == "open" and int(sl["arg"]) == o:
					at = sl["pos"]
			if at == Vector3.INF:
				continue
			var before: int = (tr["route"] as Array).size()
			var p: Vector2 = overview.call("unproject", at)
			await _click(p, overview)
			await _wait(0.12)
			if (tr["route"] as Array).size() == before + 1:
				made += 1
		var got: Dictionary = {}
		for e: Dictionary in tr["route"]:
			got[int(e.get("opening", 0))] = true
		# the ones hidden behind another on screen go in from the panel
		for o: int in ops.size():
			if not got.has(o):
				editor.call("_toggle_opening", o)
		_check((tr["route"] as Array).size() == ops.size() and (course.call("checkpoints") as Array).size() == ops.size(), "%s: %d by plus, all %d in the race order" % [gid, made, (tr["route"] as Array).size()])
		if gid in ["C27f", "C27g", "C27h", "ZRD"]:
			editor.call("set_order_numbers", true)
			await _wait(0.4)
			await _shot("5_%s_after" % gid)
		editor.call("_toggle_opening", 0)
		_check((tr["route"] as Array).size() == ops.size() - 1, "%s: taken out again with its button" % gid)

	# ---- a line through a cube: in at the front, out of the side, up through the middle level of the ladder
	var tr2: Dictionary = editor.get("track")
	var home2: Vector3 = (course.call("spawn_transform") as Transform3D).origin
	var g: float = course.call("ground_at", home2 + Vector3(0, 2, 0))
	tr2["items"] = [{"gate": "C27h", "pos": [home2.x + 8.0, g, home2.z], "yaw": 0.0, "on": -1}, {"gate": "C27f", "pos": [home2.x - 4.0, g, home2.z - 14.0], "yaw": 90.0, "on": -1}, {"gate": "C27g", "pos": [home2.x + 16.0, g, home2.z - 16.0], "yaw": 0.0, "on": -1}]
	tr2["route"] = []
	editor.call("_after_edit", true)
	for pass_: Array in [[0, 2], [0, 1], [1, 0], [1, 1], [1, 2], [2, 9], [2, 5]]:
		editor.call("_add_opening", pass_[0], pass_[1])
	await _wait(9.0)
	editor.set("selected", 2)
	editor.call("_refresh_selection")
	mod.call("frame_zone", false)
	await _wait(1.0)
	await _shot("6_line_through")
	var guide: Node3D = course.get("guide")
	_log("      gates on the line %d, warnings %s" % [(guide.get("gate_s") as PackedFloat32Array).size(), guide.get("warnings")])
	_check((guide.get("gate_s") as PackedFloat32Array).size() == 7, "the race line goes through all seven")
	editor.call("_order_menu") if editor.has_method("_order_menu") else null
	_log("%d failed" % fails)
	_log("done")
	var f: FileAccess = FileAccess.open(OUT + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	f.store_string(JSON.stringify({"fails": fails}))
	f.close()
	get_tree().quit()


func _click(p: Vector2, over: Control) -> void:
	var at: Vector2 = over.get_viewport().get_final_transform() * (over.get_global_transform() * p)
	await _hover(at)
	over.set("pointer_override", p)
	await get_tree().process_frame
	for down: bool in [true, false]:
		var b: InputEventMouseButton = InputEventMouseButton.new()
		b.button_index = MOUSE_BUTTON_LEFT
		b.pressed = down
		b.position = at
		b.global_position = at
		Input.parse_input_event(b)
		Input.parse_input_event(b)
		await get_tree().process_frame
		await get_tree().process_frame
	over.set("pointer_override", null)
