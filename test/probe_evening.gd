extends Node
# The owner's requests of the evening of 2026-12-25 in the real game: drone after a test flight, way back to the builder, practice frees the
# drone, wheel over panels, own categories, own tracks without a leaderboard, no AI pilot. Its own tracks and settings are put back by the runner.
#   python tools/qa_line_run.py --run evening --mode evening --script test/probe_evening.gd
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
	print("[evening] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log_evening.txt", FileAccess.WRITE)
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

	# ---- AI pilot
	_check(mod.get("ai") == null and not ResourceLoader.exists("res://racemod/ai_run.gd") and not ResourceLoader.exists("res://racemod/pilot.gd"), "no AI pilot in the pack")
	_check(page.find_children("*", "Button", true, false).all(func(b: Button) -> bool: return not (b.text + b.tooltip_text).to_lower().contains("pilot")), "no AI pilot button on the Racing page")

	# ---- own track: edit a copy of a built-in one, fly from a gate, change the drone, come back
	mod.call("set_pref", "leaderboards", true)
	var src: String = "builtin_multigp_gq_2025_spring"
	mod.call("select_track", src)
	await _wait(0.5)
	mod.call("open_editor", false, src)
	await _wait(1.5)
	var t: Dictionary = editor.get("track")
	t["name"] = "Evening test"
	var first: String = str((t.get("drone", {}) as Dictionary).get("vehicle", ""))
	overview.call("orbit", Vector2(140, 30))
	await _wait(0.8)
	editor.set("selected", 3)
	editor.call("_refresh_selection")
	var view0: Dictionary = overview.call("view_state")
	await _shot("1_builder_before")
	editor.call("fly_from", 2)
	await _wait(2.5)
	var id: String = str(mod.get("track_id"))
	_check(bool(mod.call("testing")), "a test flight runs (own track %s)" % id)
	_check(not bool(gs.get("paused")) if gs.get("paused") != null else true, "the game is not paused")
	_check(G.vehicle_id() == first, "flown with the track's drone (%s / %s)" % [G.vehicle_id(), first])
	var hud: Node = mod.get("hud")
	var keys: Control = hud.get("_keys")
	_check(keys != null and keys.is_visible_in_tree(), "the key prompt is shown")
	await _shot("2_test_flight")
	# another drone from the Drone page during the test
	gs.call("set_paused", true)
	await _wait(0.4)
	pause.call("open_page", "Drone")
	await _wait(0.6)
	var list: Node = pause.get_node("%DronePage").get_node("%VehicleList")
	var open_: int = 0
	var other: String = ""
	for b: Node in list.get_children():
		if b is BaseButton and b.has_meta("vehicle_id"):
			if not (b as BaseButton).disabled:
				open_ += 1
				if str(b.get_meta("vehicle_id")) != first and other == "":
					other = str(b.get_meta("vehicle_id"))
	_check(open_ > 1, "every drone can be picked in a test flight (%d open)" % open_)
	await _shot("3_drone_page")
	G.select_vehicle(other)
	await _wait(0.5)
	pause.call("open_page", "Racing")
	await _wait(0.5)
	var back_b: Control = page.get("_builder_back")
	_check(back_b != null and back_b.is_visible_in_tree(), "Back to the builder is on the Racing page")
	await _shot("4_racing_page_testing")
	gs.call("set_paused", false)
	await _wait(1.0)
	_check(G.vehicle_id() == other, "the picked drone is flown (%s)" % G.vehicle_id())
	await _key(KEY_B)
	await _wait(1.0)
	_check(editor.visible, "B goes back to the builder")
	var view1: Dictionary = overview.call("view_state")
	_check((view0["target"] as Vector3).distance_to(view1["target"]) < 0.05 and absf(float(view0["dist"]) - float(view1["dist"])) < 0.05 and absf(float(view0["yaw"]) - float(view1["yaw"])) < 0.01, "the view is as it was")
	_check(int(editor.get("selected")) == 3, "the selection is as it was (%s)" % editor.get("selected"))
	_check(str(((editor.get("track") as Dictionary).get("drone", {}) as Dictionary).get("vehicle", "")) == other, "the picked drone is the track's now")
	_check(str((editor.get("track") as Dictionary).get("id")) == id, "the same track is open, not a copy")
	await _shot("5_builder_after")
	# the drone panel after a test run (the reported fault)
	var panel: Control = editor.get("_drone_panel")
	if panel != null:
		panel.visible = true
		editor.call("_refresh_drone")
		await _wait(0.3)
		await _shot("6_drone_panel")
		var off: int = panel.find_children("*", "BaseButton", true, false).filter(func(b: BaseButton) -> bool: return b.disabled).size()
		_log("      drone panel buttons off: %d of %d" % [off, panel.find_children("*", "BaseButton", true, false).size()])
		panel.visible = false
	# ---- the wheel in the builder
	await _wheel_over(editor.get("_sel_scroll"), "the builder's selection panel", false)
	for sc: ScrollContainer in editor.find_children("*", "ScrollContainer", true, false):
		if sc.is_visible_in_tree():
			await _wheel_over(sc, "builder list %s" % sc.get_global_rect(), false)
			sc.scroll_vertical = 1000000
			await _wait(0.1)
			await _wheel_over(sc, "the same list at its end", false)
	await _racing_page()
	editor.call("save")
	mod.call("close_editor", id, false)
	await _wait(0.8)

	# ---- own track: practice only
	_check(not tracks.call("ranked", tracks.call("get_track", id)), "an own track has no leaderboard with Ranked on")
	var sw: CheckButton = page.get("_ranked")
	_check(sw.disabled, "the Ranked switch is off limits on an own track")
	tracks.call("add_record", id, 12345, [], "x") if false else null
	mod.call("race_finished", id, 45678, [0, 1000])
	_check((tracks.call("records", id) as Array).is_empty(), "no time is kept on an own track")
	page.call("refresh")
	await _wait(1.0)
	await _shot("7_own_track_page")
	await _board_shot("board_own")

	# ---- built-in track: Ranked locks, practice frees
	mod.call("select_track", src)
	page.call("refresh")
	await _wait(0.8)
	_check(not sw.disabled, "the Ranked switch works on a built-in track")
	for ranked: bool in [true, false]:
		mod.call("set_pref", "leaderboards", ranked)
		mod.call("start_race")
		await _wait(1.2)
		gs.call("set_paused", true)
		await _wait(0.4)
		pause.call("open_page", "Drone")
		await _wait(0.6)
		open_ = list.get_children().filter(func(b: Node) -> bool: return b is BaseButton and b.has_meta("vehicle_id") and not (b as BaseButton).disabled).size()
		_check((open_ == 1) == ranked, "%s: %d drones to pick from" % ["ranked" if ranked else "practice", open_])
		if not ranked:
			G.select_vehicle(other)
			gs.call("set_paused", false)
			await _wait(1.0)
			_check(G.vehicle_id() == other, "practice on a built-in track flies the picked drone")
			_check(not keys.is_visible_in_tree(), "no builder prompt in a plain race")
			await _board_shot("board_practice")
			gs.call("set_paused", true)
			await _wait(0.3)
	mod.call("_fly_pressed")
	await _wait(0.8)
	await _racing_page()

	# ---- the wheel on the Racing page
	var h: Vector2 = get_tree().root.get_visible_rect().size
	await _hover(h * Vector2(0.55, 0.45))
	var before: float = _dist()
	await _wheel(h * Vector2(0.55, 0.45), false)
	_check(absf(_dist() - before) > 1e-3, "wheel over the level zooms (%.2f -> %.2f, pointer on %s)" % [before, _dist(), get_tree().root.gui_get_hovered_control()])
	await _wheel(h * Vector2(0.55, 0.45), true)
	page.call("_open_popup", page.get("_track_popup"))
	await _wait(0.4)
	await _shot("7b_list_open")
	await _wheel_over(page.get("_scroll"), "the track list", false)
	await _wheel_over(page.get("_sort_scroll"), "the categories", false)
	(page.get("_scroll") as ScrollContainer).scroll_vertical = 100000
	await _wait(0.2)
	await _wheel_over(page.get("_scroll"), "the track list at its end", false)
	page.call("_open_popup", page.get("_editor_popup"))
	await _wait(0.4)
	await _shot("7c_editor_list")
	await _wheel_over(page.get("_editor_scroll"), "the builder's track list", false)
	page.call("_open_popup", null)
	await _wait(0.2)
	await _wheel_over(page.get("_board"), "the leaderboard box", false)
	await _wheel_over(page.get("_start"), "the Start button", false)
	await _wheel_over(pause.find_child("SideNav", true, false) as Control, "the game's side bar", false)
	var quick: Control = get_tree().root.get_node("IngameMain").get_node_or_null("%QuickBar") as Control
	await _wheel_over(quick, "the game's quick bar", false)
	if quick != null:
		await _wheel_over(quick.get_node_or_null("%DroneList") as Control, "the quick bar's drones", false)

	# ---- categories
	page.call("_open_popup", page.get("_track_popup"))
	await _wait(0.3)
	page.call("_ask_category", "")
	await _wait(0.3)
	await _type("  Evening set ")
	await _shot("7d_new_category")
	await _key(KEY_ENTER)
	await _wait(0.3)
	_check((page.call("_categories") as Array).size() == 1, "a category typed in and made with Enter (%s)" % [page.call("_categories")])
	_check(str(page.get("_series")) == "@Evening set", "and opened")
	await _wait(0.4)
	await _shot("8_empty_category")
	_check(str(page.call("name_category", "", "evening SET")) != "", "the same name again is refused")
	page.call("set_in_category", "Evening set", src, true)
	page.call("set_in_category", "Evening set", id, true)
	await _wait(0.4)
	_check((page.call("step_pool") as Array).size() == 2, "two tracks in it (%d)" % (page.call("step_pool") as Array).size())
	await _shot("9_category")
	page.call("_ask_category", "Evening set")
	await _wait(0.4)
	await _shot("10_rename")
	await _key(KEY_ESCAPE)
	await _wait(0.4)
	_check((page.get("_cat_naming") as Array).is_empty() and pause.visible and bool(page.call("drawer_open")), "Esc leaves the naming, not the list")
	_check(str(page.call("name_category", "Evening set", "Night set")) == "" and str(page.get("_series")) == "@Night set", "renamed")
	page.call("set_in_category", "Night set", id, false)
	_check((page.call("step_pool") as Array).size() == 1, "one taken out")
	page.call("delete_category", "Night set")
	await _wait(0.3)
	_check((page.call("step_pool") as Array).size() > 100, "deleted: all tracks again (%d)" % (page.call("step_pool") as Array).size())
	await _shot("11_all_again")
	mod.call("set_pref", "leaderboards", true)
	_log("DONE, %d failed" % fails)
	var f: FileAccess = FileAccess.open(OUT + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	f.store_string(JSON.stringify({"fails": fails}))
	f.close()
	get_tree().quit()
