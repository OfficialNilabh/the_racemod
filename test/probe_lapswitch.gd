extends Node
# In-game check of the 1 lap / 3 laps switch and of the racing line (owner 2026-12-30: "a 1 lap version for each track and a
# way to switch between 1 and 3 laps", "on smaller tracks the race line is a different color keep it consistent white", then "lets just keep the old line when over light background"): every
# track over every number of laps, straight and mirrored, loads as its own race with the right laps; its times and ghost are kept
# apart; pictures of the Racing page in two window sizes, and of the line in the menu, the builder and a race on light and dark
# courts under two skies.
#   map_kowloon/.venv/Scripts/python.exe tools/clean_run.py --run laps1 --mode laps1 --script test/probe_lapswitch.gd [--set ui=0 --set line=0]
const LINES: Array = ["builtin_dis_utt3_2022", "builtin_dis_utt11_2025", "builtin_dis_utt8_2024", "builtin_dis_utt7_2024", "builtin_dis_utt1_2022", "builtin_racegow_2025_s5t5",
		"builtin_dis_utt15_2026", "builtin_cdra_2024_25_qualifier", "builtin_fai_twg_2025_chengdu"]
var cfg: Dictionary = {}
var out: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _fails: int = 0
var _mod: Node
var _ig: Node
var _gs: Node
var _hold: Callable = Callable()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -1000
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	out = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(out + "shots")
	_run.call_deferred()


func _process(_delta: float) -> void:
	Engine.max_fps = 90


func _physics_process(_delta: float) -> void:
	if _hold.is_valid():
		_hold.call()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _log(text: String) -> void:
	_lines.append(text)
	print("[laps] ", text)
	var f: FileAccess = FileAccess.open(out + "log_%s.txt" % cfg["mode"], FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
	_log(("ok    " if ok else "FAIL  ") + what)


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_jpg(out + "shots/" + label + ".jpg", 0.92)


func _on(part: String) -> bool:
	return str((cfg["set"] as Dictionary).get(part, "1")) == "1"


func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	_gs = get_tree().root.get_node("ZGamestate")
	_mod = get_tree().root.get_node("ZRaceMod/Mod")
	_gs.set("selected_map_id", "5")
	_gs.set("selected_custom_map_name", "the_racemod")
	_gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(_mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(2.0)
	_ig = get_tree().root.get_node("IngameMain")
	_mod.call("set_pref", "leaderboards", true)
	_mod.call("set_pref", "race_laps", 0)
	_mod.call("set_pref", "mirror", false)
	if _on("all"):
		await _all_tracks()
	if _on("ui"):
		await _ui()
	if _on("line"):
		await _line()
	_mod.call("set_pref", "race_laps", 0)
	_log("DONE  fails %d" % _fails)
	var done: FileAccess = FileAccess.open(out + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	done.store_string("{}")
	done.close()
	get_tree().quit()


func _all_tracks() -> void:
	var tracks: RefCounted = _mod.get("tracks")
	var th: Node = _ig.get_node("TrackHandler")
	var course: Node3D = _mod.get("course")
	var online: Node = _mod.get("online")
	_gs.call("set_paused", true)
	var n: int = 0
	var bad: int = 0
	var ids: Dictionary = {}
	for t: Dictionary in tracks.call("all_tracks"):
		var id: String = str(t["id"])
		var own: int = int(t["laps"])
		var layout: String = ""
		for mirror: bool in [false, true]:
			_mod.call("set_pref", "mirror", mirror)
			for want: int in [0, 1, 3]:
				_mod.call("set_pref", "race_laps", want)
				if str(_mod.get("track_id")) != id:
					_mod.call("select_track", id)
				var laps: int = want if want > 0 else own
				var name_: String = id + ("~mirror" if mirror else "") + ("" if laps == own else ("~1lap" if laps == 1 else "~3laps"))
				_mod.call("start_race")
				var got: Variant = th.call("loaded_race_track")
				var ok: bool = str(th.call("loaded_track_id")) == name_ and got is Dictionary and int(got["laps"]) == laps and str(_mod.call("shown_id")) == name_ \
						and tracks.call("laps_of", name_) == laps and tracks.call("base_id", name_) == id and (th.get("_active_track")["gates"] as Array).size() == (course.call("checkpoints") as Array).size()
				# Only the race a track is known for goes to the game's server.
				var posts: bool = online.call("race_of", course.track) != {}
				ok = ok and not (posts and name_ != id)
				ids[name_] = true
				n += 1
				if not ok:
					bad += 1
					_log("FAIL  %s: loaded %s, %s laps" % [name_, th.call("loaded_track_id"), got.get("laps") if got is Dictionary else "-"])
				th.call("clear_current_track")
				_gs.call("set_paused", true)
		await get_tree().process_frame
	_mod.call("set_pref", "mirror", false)
	_mod.call("set_pref", "race_laps", 0)
	_check(bad == 0, "%d races of all tracks (%d different), %d wrong" % [n, ids.size(), bad])
	# Times and ghosts apart
	var a: String = LINES[0]
	for id: String in [a, a + "~1lap", a + "~3laps"]:
		tracks.call("clear_records", id)
	_mod.call("set_pref", "race_laps", 1)
	_mod.call("select_track", a)
	_mod.call("race_finished", a + "~1lap", 12345, [0, 4000, 12345])
	_mod.call("set_pref", "race_laps", 0)
	_mod.call("race_finished", a, 65432, [0, 9000, 65432])
	_check(tracks.call("best_ms", a + "~1lap") == 12345 and tracks.call("best_ms", a) == 65432 and tracks.call("best_ms", a + "~3laps") == 0, "times are kept apart")
	tracks.call("check_layouts")
	_check(tracks.call("best_ms", a + "~1lap") == 12345 and tracks.call("best_ms", a) == 65432, "and stay when the layouts are looked over")
	var page: Control = _mod.get("page")
	_check(int(page.get("_board_rows").get_child_count() if page.get("_board_rows") != null else 1) > 0, "leaderboard has rows")
	for id: String in [a, a + "~1lap"]:
		tracks.call("clear_records", id)


func _press(text: String) -> void:
	for b: Button in _mod.get("page").get("_laps_buttons"):
		if b.visible and b.text == text:
			b.button_pressed = true
			b.pressed.emit()
			return
	_check(false, "no button \"%s\"" % text)


func _ui() -> void:
	var tracks: RefCounted = _mod.get("tracks")
	_gs.call("set_paused", true)
	await _wait(0.3)
	_ig.get_node("%PauseMenu").call("open_page", "Racing")
	_mod.call("select_track", "builtin_cdra_2024_25_qualifier")
	await _wait(4.0)
	await _shot("ui_own3")
	_press("1 lap")
	await _wait(1.0)
	_check(str(_mod.call("shown_id")).ends_with("~1lap"), "1 lap picked: %s" % _mod.call("shown_id"))
	await _shot("ui_1lap")
	await _wait(3.0)
	var five: String = ""
	for t: Dictionary in tracks.call("all_tracks"):
		if int(t["laps"]) == 5:
			five = str(t["id"])
	_mod.call("select_track", five)
	await _wait(3.0)
	_check(str(_mod.call("shown_id")) == five + "~1lap", "the choice stays on the next track: %s" % _mod.call("shown_id"))
	await _shot("ui_five_1lap")
	_press("5 laps")
	await _wait(4.0)
	_check(str(_mod.call("shown_id")) == five and int(tracks.get("prefs")["race_laps"]) == 0, "back to the track's own laps")
	await _shot("ui_five_own")
	_mod.get("page").call("_toggle_tracks") if _mod.get("page").has_method("_toggle_tracks") else null
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	for size: Vector2i in [Vector2i(1152, 648), Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1080)]:
		DisplayServer.window_set_size(size)
		await _wait(1.5)
		await _shot("ui_%dx%d" % [size.x, size.y])
		_bar_fits(size, "")
		# As in a test flight from the builder, and with the list of tracks open.
		var page: Control = _mod.get("page")
		page.set_process(false)
		(page.get("_builder_back") as Control).visible = true
		page.call("_fit_bar")
		await _wait(0.3)
		_bar_fits(size, ", test flight")
		await _shot("ui_%dx%d_test" % [size.x, size.y])
		page.set_process(true)
		await _wait(0.3)
		_bar_fits(size, ", after it")
		page.call("_open_popup", page.get("_track_popup"))
		await _wait(0.4)
		await _shot("ui_%dx%d_list" % [size.x, size.y])
		page.call("close_drawer")
		await _wait(0.2)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)


# Every part of the bar that shows lies inside the page, on no other part, and the selector can be read.
func _bar_fits(size: Vector2i, when: String) -> void:
	var page: Control = _mod.get("page")
	var parts: Dictionary = {}
	for n: String in ["_sort_button", "_selector", "_next", "_laps_pick", "_builder_back", "_start", "_editor_button"]:
		var c: Control = page.get(n)
		if c.is_visible_in_tree():
			parts[n] = c.get_global_rect()
	for n: String in page.get("_toggles"):
		parts["switch " + n] = (page.get("_toggles")[n] as Control).get_global_rect()
	var wrong: PackedStringArray = PackedStringArray()
	var whole: Rect2 = page.get_global_rect()
	for a: String in parts:
		if not whole.encloses(parts[a]):
			wrong.append(a + " outside")
		for b: String in parts:
			if a < b and (parts[a] as Rect2).grow(-1.0).intersects(parts[b]):
				wrong.append("%s on %s" % [a, b])
	var room: float = (parts["_selector"] as Rect2).size.x
	_check(wrong.is_empty() and room >= 189.0 and parts.has("_start") and parts.has("_sort_button") and (parts.has("_laps_pick") or when == ", test flight"), "%s%s: selector %.0f wide, %s %s" % [size, when, room, parts.keys().filter(func(n: String) -> bool: return not n.begins_with("switch")), ", ".join(wrong)])


func _line() -> void:
	var course: Node3D = _mod.get("course")
	var guide: Node3D = course.get("guide")
	var player: RigidBody3D = _ig.get_node("%Player") as RigidBody3D
	for id: String in LINES:
		var k: String = id.trim_prefix("builtin_")
		_gs.call("set_paused", true)
		await _wait(0.3)
		_ig.get_node("%PauseMenu").call("open_page", "Racing")
		_mod.call("select_track", id)
		await _wait(3.0)
		for sky: String in ["sunny", "industrial_sunset"]:
			_mod.call("_apply_sky", sky)
			await _wait(1.2)
			await _shot("line_%s_menu_%s" % [k, sky])
		_mod.call("start_race")
		await _wait(0.5)
		player.set("manually_armed", true)
		var gs: PackedFloat32Array = guide.get("gate_s")
		var at: float = lerpf(gs[0], gs[1], 0.35)
		var here: Vector3 = guide.call("point_at", at)
		# First through the start gate (the clock runs, the line is the one of a race), then held on the line.
		var go: Array = [gs[0] - 1.5]
		_hold = func() -> void:
			go[0] = minf(float(go[0]) + 0.02, at)
			var p: Vector3 = guide.call("point_at", go[0])
			var ahead: Vector3 = guide.call("point_at", float(go[0]) + 1.0)
			player.global_transform = Transform3D(Basis.looking_at(Vector3(ahead.x - p.x, 0.0, ahead.z - p.z).normalized(), Vector3.UP), p + Vector3(0, 0.35, 0))
			player.linear_velocity = Vector3.ZERO
			player.angular_velocity = Vector3.ZERO
		await _wait(3.0)
		for sky: String in ["sunny", "industrial_sunset"]:
			_mod.call("_apply_sky", sky)
			await _wait(1.0)
			await _shot("line_%s_race_%s" % [k, sky])
		_hold = Callable()
		_ig.get_node("TrackHandler").call("clear_current_track")
		_log("      %s: pictures, %s" % [k, here])
	# The builder
	_gs.call("set_paused", true)
	_mod.call("select_track", LINES[1])
	await _wait(1.0)
	_mod.call("open_editor", false, LINES[1], "", "", true)
	await _wait(4.0)
	await _shot("line_builder")
	_mod.get("editor").call("close")
	await _wait(0.5)
