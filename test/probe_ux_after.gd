extends Node
# UX fixes, after: the same screens as probe_ux.gd plus a few new ones (owner 2026-12-17 approved the fixes): every screen of the race mod as a
# player sees it. Shots in test/shots_ux/NN_<label>.jpg, log in test/shots_ux/log.txt. Changes nothing that is kept:
# the editor is left with "Discard" semantics (request_exit on an unchanged track or close_editor without saving).
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_ux_after/"

var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0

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
		get_tree().quit()
		return
	await _wait(2.0)
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	var page: Control = mod.get("page")
	# Two switches on, three off, for the picture only: the prefs file is not written.
	var prefs: Dictionary = mod.get("tracks").get("prefs")
	var saved_prefs: Dictionary = prefs.duplicate(true)
	prefs["line"] = true
	prefs["splits"] = true
	# 1. Flying on the map, before any menu.
	gs.call("set_paused", false)
	await _wait(1.5)
	await _shot("map_free_flight")
	# 2. Pause menu as it opens.
	gs.call("set_paused", true)
	await _wait(1.0)
	await _shot("pause_menu_open")
	# 3. Racing page: default selection.
	pause.call("open_page", "Racing")
	await _wait(1.5)
	await _shot("racing_page")
	# The line switch: its toast, and the preview without the line; then back on.
	var line_toggle: Button = (page.get("_toggles") as Dictionary)["line"]
	line_toggle.button_pressed = false
	await _wait(0.4)
	await _shot("line_off_toast")
	line_toggle.button_pressed = true
	await _wait(2.2)
	# The scoreboard in the level, close up.
	var board0: Node3D = mod.get("board")
	var ov0: Control = mod.get("overview")
	if board0 != null and board0.visible:
		var bp0: Vector3 = board0.global_position
		var facing: Vector3 = board0.global_transform.basis.z
		ov0.call("fly_to", bp0 + facing * 16.0 + Vector3(0, -2.0, 0), bp0, 50.0, true)
		await _wait(1.0)
		await _shot("board_close")
		mod.call("frame_zone", true)
		await _wait(0.8)
	# 4. Sort popup, track list popup, editor popup.
	for spec: Array in [["_track_popup", "track_list_popup"], ["_editor_popup", "editor_popup"]]:
		page.call("_open_popup", page.get(str(spec[0])))
		await _wait(0.6)
		await _shot(str(spec[1]))
	page.call("_open_popup", page.get("_track_popup"))
	page.call("_series_pressed", "MultiGP")
	await _wait(0.6)
	await _shot("browser_multigp")
	page.call("_series_pressed", "JDL")
	await _wait(0.6)
	await _shot("browser_jdl")
	page.call("_all_pressed")
	page.call("_open_popup", page.get("_editor_popup"))
	(page.get("_editor_search") as LineEdit).text = "kita"
	page.call("_fill_editor_list")
	await _wait(0.6)
	await _shot("editor_popup_search")
	page.call("close_drawer")
	mod.call("select_track", "builtin_multigp_io_2026_main_stage")
	await _wait(1.0)
	# 5. A medium and a small track selected (preview camera, board).
	mod.call("select_track", "builtin_multigp_io_2026_tiny_trainer")
	await _wait(1.5)
	await _shot("racing_page_medium_track")
	mod.call("select_track", "builtin_racegow_2025_s5t5")
	await _wait(1.5)
	await _shot("racing_page_small_track")
	mod.call("select_track", "builtin_multigp_io_2026_main_stage")
	await _wait(1.5)
	# 6. Race: HUD at the start and a few seconds in.
	mod.call("start_race")
	await _wait(0.5)
	gs.call("set_paused", false)
	await _wait(1.2)
	await _shot("race_start_hud")
	await _wait(4.0)
	await _shot("race_hud_waiting")
	# 7. Pause during the race.
	gs.call("set_paused", true)
	await _wait(1.0)
	await _shot("pause_during_race")
	pause.call("open_page", "Racing")
	await _wait(1.0)
	await _shot("racing_page_during_race")
	# The drone lock as the player sees it: Drone page note, and the drone settings page read-only.
	pause.call("open_page", "Drone")
	await _wait(1.0)
	await _shot("drone_page_during_race")
	pause.call("open_page", "DroneSettings")
	await _wait(1.0)
	await _shot("drone_settings_during_race")
	pause.call("open_page", "Racing")
	await _wait(0.5)
	# 8. Editor: new track (drone panel as it opens), palette per class, edit copy of a built-in.
	mod.call("select_zone", "large")
	mod.call("open_editor", true)
	await _wait(2.0)
	var editor: Control = mod.get("editor")
	await _shot("editor_new_track")
	(editor.get("_drone_button") as Button).button_pressed = false
	await _wait(0.4)
	await _shot("editor_new_track_no_drone_panel")

	mod.call("close_editor", "", false)
	await _wait(1.0)
	mod.call("open_editor", false, "builtin_multigp_io_2026_main_stage")
	await _wait(2.5)
	await _shot("editor_edit_copy")
	var track: Dictionary = editor.get("track")
	_log("edit copy name: %s" % str(track.get("name")))
	# A gate selected: its panel; a flag selected: the turn panel.
	var route: Array = track["route"]
	var gate_index: int = int((route[2] as Dictionary).get("item", 0))
	var flag_index: int = -1
	for e: Variant in route:
		if e is Dictionary and (e as Dictionary).has("mark"):
			flag_index = int(e["item"])
			break
	editor.set("selected", gate_index)
	editor.call("_refresh_selection")
	var gp: Vector3 = Vector3((track["items"][gate_index]["pos"] as Array)[0], (track["items"][gate_index]["pos"] as Array)[1], (track["items"][gate_index]["pos"] as Array)[2])
	var overview: Control = mod.get("overview")
	overview.call("fly_to", gp + Vector3(6.0, 4.0, 7.0), gp + Vector3(0, 1.2, 0), 55.0, true)
	await _wait(0.8)
	await _shot("editor_gate_selected")
	editor.call("set_tool", "rotate")
	await _wait(0.4)
	await _shot("editor_rotate_tool")
	editor.call("set_tool", "move")
	if flag_index >= 0:
		editor.set("selected", flag_index)
		editor.call("_refresh_selection")
		await _wait(0.5)
		await _shot("editor_flag_selected")
	editor.set("selected", -1)
	editor.call("_refresh_selection")
	editor.call("set_tool", "line")
	mod.call("frame_zone", true)
	await _wait(0.8)
	await _shot("editor_line_tool")
	editor.call("set_tool", "move")
	# Palettes of the other classes.
	for cls: String in ["micro", "whoop", "diy", ""]:
		editor.call("_set_class_filter", cls)
		await _wait(0.4)
		await _shot("editor_palette_" + (cls if cls != "" else "all"))
	editor.call("_set_class_filter", "5inch")
	# Exit prompt (the copy is unchanged unless dirty; make it dirty to see the prompt, then leave without saving).
	editor.call("_mark_dirty")
	editor.call("request_exit")
	await _wait(0.8)
	await _shot("editor_exit_prompt")
	var prompt: Node = pause.get_node_or_null("%Prompt")
	if prompt != null and prompt.has_method("close"):
		prompt.call("close")
	editor.set("dirty", false)

	mod.call("close_editor", "", false)
	await _wait(1.0)
	# 9. The board in the world and the drone page.
	gs.call("set_paused", false)
	var board: Node3D = mod.get("board")
	if board != null and is_instance_valid(board):
		var bp: Vector3 = board.global_position
		_log("board at %s" % str(bp.snappedf(0.01)))
	await _wait(1.0)
	await _shot("after_editor_flight")
	gs.call("set_paused", true)
	pause.call("open_page", "Drone")
	await _wait(1.0)
	await _shot("drone_page")
	prefs.clear()
	prefs.merge(saved_prefs)
	_log("DONE")
	get_tree().quit()
