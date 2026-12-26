extends Node
# Race-order numbers switch (2026-12-21): shots of the numbers on two tracks, toggle checks. Writes nothing that is
# kept: prefs.json is restored byte for byte, the edited copies are closed unsaved.
var OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_numbers/"
var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0
var _fails: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	for f: String in DirAccess.get_files_at(OUT):
		DirAccess.remove_absolute(OUT + f)
	_run.call_deferred()

func _log(text: String) -> void:
	_lines.append(text)
	print("[probe] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
	_log(("ok    " if ok else "FAIL  ") + what)

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	_n += 1
	img.save_jpg(OUT + "%02d_%s.jpg" % [_n, label], 0.9)
	_log("shot %02d %s" % [_n, label])

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)
	var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	var mod: Node = boot.get_node_or_null("Mod") if boot != null else null
	if mod == null or gs == null:
		_log("FAIL mod not loaded")
		get_tree().quit()
		return
	var prefs_text: String = FileAccess.get_file_as_string("user://racemod/data/prefs.json")
	var tracks_before: PackedStringArray = DirAccess.get_files_at("user://racemod/My Tracks")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	await _wait(2.0)
	var overview: Control = mod.get("overview")
	for tid: String in ["builtin_multigp_io_2026_main_stage", "builtin_multigp_gq_2026"]:
		mod.call("open_editor", false, tid)
		await _wait(2.5)
		var editor: Control = mod.get("editor")
		var root: Node3D = editor.get("_num_root")
		editor.call("set_order_numbers", false)
		await _wait(0.2)
		_check(not root.visible, tid + ": off hides the numbers")
		editor.call("set_order_numbers", true)
		await _wait(0.3)
		var route: Array = (editor.get("track") as Dictionary)["route"]
		var shown: int = 0
		for c: Node in root.get_children():
			if not c.is_queued_for_deletion():
				shown += str((c as Label3D).text).split("·").size()
		_check(root.visible and shown == route.size(), "%s: %d numbers for %d passes" % [tid, shown, route.size()])
		_check((editor.get("_numbers_toggle") as Button).button_pressed, tid + ": switch shows on")
		mod.call("frame_zone", true)
		await _wait(1.0)
		await _shot(tid + "_overview")
		_log("number scale overview %.2f" % float(editor.get("_num_scale")))
		var track: Dictionary = editor.get("track")
		var gi: int = int((route[1] as Dictionary).get("item", 0))
		var p: Array = track["items"][gi]["pos"]
		var gp: Vector3 = Vector3(p[0], p[1], p[2])
		overview.call("fly_to", gp + Vector3(9.0, 5.0, 10.0), gp + Vector3(0, 1.2, 0), 60.0, true)
		await _wait(1.0)
		await _shot(tid + "_close")
		_log("number scale close %.2f" % float(editor.get("_num_scale")))
		# Turning a gate moves its number with it.
		editor.set("selected", gi)
		editor.call("_refresh_selection")
		editor.call("rotate_selected", 90.0)
		await _wait(0.4)
		_check(root.get_child_count() > 0, tid + ": numbers rebuilt after an edit")
		editor.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(1.0)
		_check(not root.visible, tid + ": numbers hidden after closing the editor")
	var f: FileAccess = FileAccess.open("user://racemod/data/prefs.json", FileAccess.WRITE)
	f.store_string(prefs_text)
	f.close()
	(mod.get("tracks").get("prefs") as Dictionary).erase("order_numbers")
	for fn: String in DirAccess.get_files_at("user://racemod/My Tracks"):
		if not tracks_before.has(fn):
			DirAccess.remove_absolute("user://racemod/My Tracks/" + fn)
			_log("removed new track file " + fn)
	_log("DONE fails %d" % _fails)
	get_tree().quit()
