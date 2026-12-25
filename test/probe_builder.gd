extends Node
# Track builder screens (2026-12-21), before/after the builder work. Was based on probe_ux_after: the same screens as probe_ux.gd plus a few new ones (owner 2026-12-17 approved the fixes): every screen of the race mod as a
# player sees it. Shots in test/shots_ux/NN_<label>.jpg, log in test/shots_ux/log.txt. Changes nothing that is kept:
# the editor is left with "Discard" semantics (request_exit on an unchanged track or close_editor without saving).
var OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_builder/" + OS.get_environment("ZR_SHOTS")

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
	_backup()
	gs.call("set_paused", true)
	await _wait(1.0)
	pause.call("open_page", "Racing")
	await _wait(1.0)
	page.call("_open_popup", page.get("_editor_popup"))
	await _wait(0.6)
	await _shot("editor_popup")
	page.call("close_drawer")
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
	var route: Array = track["route"]
	var gate_index: int = int((route[2] as Dictionary).get("item", 0))
	editor.set("selected", gate_index)
	editor.call("_refresh_selection")
	var gp: Vector3 = Vector3((track["items"][gate_index]["pos"] as Array)[0], (track["items"][gate_index]["pos"] as Array)[1], (track["items"][gate_index]["pos"] as Array)[2])
	var overview: Control = mod.get("overview")
	overview.call("fly_to", gp + Vector3(6.0, 4.0, 7.0), gp + Vector3(0, 1.2, 0), 55.0, true)
	await _wait(0.8)
	await _shot("editor_gate_selected")
	await _features(mod, editor, page, overview)
	editor.set("selected", -1)
	editor.call("_refresh_selection")
	editor.call("set_tool", "line")
	mod.call("frame_zone", true)
	await _wait(0.8)
	await _shot("editor_line_tool")
	editor.call("set_tool", "move")
	editor.set("dirty", false)
	mod.call("close_editor", "", false)
	await _wait(1.0)
	prefs.clear()
	prefs.merge(saved_prefs)
	_restore(mod)
	_log("DONE fails %d" % _fails)
	get_tree().quit()


# ---- the 2026-12-21 builder features, each checked and shot; everything they write is put back after.
var _fails: int = 0
var _before_tracks: PackedStringArray = PackedStringArray()
var _drafts_made: Array = []
var _prefs_text: String = ""
var _clip_existed: bool = false


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
	_log(("ok    " if ok else "FAIL  ") + what)


func _backup() -> void:
	_before_tracks = DirAccess.get_files_at("user://racemod/My Tracks")
	_prefs_text = FileAccess.get_file_as_string("user://racemod/data/prefs.json")
	_clip_existed = FileAccess.file_exists("user://racemod/data/clipboard.json")


func _restore(mod: Node) -> void:
	var n: int = 0
	for f: String in DirAccess.get_files_at("user://racemod/My Tracks"):
		if not _before_tracks.has(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://racemod/My Tracks/" + f))
			n += 1
	if _prefs_text != "":
		var fa: FileAccess = FileAccess.open("user://racemod/data/prefs.json", FileAccess.WRITE)
		fa.store_string(_prefs_text)
		fa.close()
	if not _clip_existed and FileAccess.file_exists("user://racemod/data/clipboard.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://racemod/data/clipboard.json"))
	var piece: String = "user://racemod/data/pieces/Probe piece.json"
	if FileAccess.file_exists(piece):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(piece))
	for dp: String in _drafts_made:
		if FileAccess.file_exists(dp):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dp))
	mod.get("tracks").call("scan_user")
	_log("put back: %d new track files removed, prefs restored" % n)


func _features(mod: Node, editor: Control, page: Control, overview: Control) -> void:
	var track: Dictionary = editor.get("track")
	var items: Array = track["items"]
	var route: Array = track["route"]
	var sel: int = int(editor.get("selected"))
	var hist0: int = (editor.get("_history") as Array).size()
	# Typed values.
	var p0: Array = (items[sel]["pos"] as Array).duplicate()
	editor.call("_set_place", sel, Vector2(float(p0[0]) + 1.0, float(p0[2])))
	_check(absf(float(items[sel]["pos"][0]) - float(p0[0]) - 1.0) < 0.01, "typed X moves the gate 1 m")
	editor.call("_set_tilt", sel, 20.0)
	_check(absf(float(items[sel].get("pitch", 0.0)) - 20.0) < 0.01, "typed tilt 20 degrees")
	editor.call("_set_height", sel, 1.5)
	await _wait(0.6)
	await _shot("typed_place_tilt_height")
	for k: int in 3:
		editor.call("undo")
	var back: Dictionary = (editor.get("track")["items"] as Array)[sel]
	_check(absf(float(back["pos"][0]) - float(p0[0])) < 0.01 and not back.has("pitch"), "undo puts it back")
	# Group tools: array, mirror, copy / paste, save as a piece.
	var n0: int = items.size()
	var r0: int = route.size()
	editor.set("_group_tool", "array")
	editor.call("_refresh_selection")
	await _wait(0.4)
	await _shot("group_array_settings")
	editor.call("array_selection", 2, 5.0, "ahead", true)
	items = editor.get("track")["items"]
	route = editor.get("track")["route"]
	_check(items.size() > n0 and route.size() > r0, "array adds copies in the race order (%d -> %d items, %d -> %d passes)" % [n0, items.size(), r0, route.size()])
	await _wait(0.6)
	await _shot("group_array_made")
	editor.call("undo")
	items = editor.get("track")["items"]
	_check(items.size() == n0, "undo the array")
	editor.set("selected", sel)
	editor.call("mirror_selection", "x", true)
	_check((editor.get("track")["items"] as Array).size() > n0, "mirrored copy added")
	await _wait(0.6)
	await _shot("group_mirror_copy")
	editor.call("undo")
	editor.set("selected", sel)
	editor.set("_multi", [])
	editor.call("copy_selection")
	_check(FileAccess.file_exists("user://racemod/data/clipboard.json"), "copy writes the clipboard")
	editor.call("paste_clip")
	await _wait(0.3)
	_check(not (editor.get("_drag") as Dictionary).is_empty(), "paste picks the copy up to place")
	editor.call("_cancel_drag")
	editor.call("undo")
	editor.set("selected", sel)
	editor.call("save_piece", "Probe piece")
	_check(FileAccess.file_exists("user://racemod/data/pieces/Probe piece.json"), "saved as a piece")
	editor.call("_set_class_filter", "fav")
	await _wait(0.5)
	await _shot("palette_mine")
	(editor.get("_search") as LineEdit).text = "flag red"
	editor.call("_set_class_filter", "fav")
	await _wait(0.5)
	await _shot("palette_search")
	(editor.get("_search") as LineEdit).text = ""
	editor.call("_set_class_filter", "5inch")
	# Nothing selected: the tabs.
	editor.set("selected", -1)
	editor.set("_multi", [])
	for tab: String in ["order", "checks", "info", "share", "views"]:
		editor.set("_home_tab", tab)
		editor.call("_refresh_selection")
		await _wait(0.4)
		await _shot("home_" + tab)
	var problems: Array = editor.call("_placement_problems")
	_log("checks on this track: %s" % str(problems.map(func(x: Dictionary) -> String: return str(x["text"]))))
	# Reverse and back.
	var rt: Array = editor.get("track")["route"]
	var last_entry: Dictionary = (rt[rt.size() - 1] as Dictionary).duplicate(true)
	editor.call("_reverse_route")
	var now1: Dictionary = editor.get("track")["route"][1]
	var swapped: bool = (str(now1.get("mark", "")) != str(last_entry.get("mark", ""))) if last_entry.has("mark") else (bool(now1.get("flip", false)) != bool(last_entry.get("flip", false)))
	_check(int(now1.get("item", -1)) == int(last_entry.get("item", -2)) and swapped, "reverse: the last pass comes second, turned round")
	editor.call("undo")
	# Order list move.
	editor.call("_move_route", 1, 3)
	editor.call("undo")
	# Camera.
	editor.call("save_view", 0)
	_check((editor.get("track").get("views", []) as Array).size() >= 1, "view saved with the track")
	editor.call("pilot_eye", -1)
	await _wait(1.2)
	await _shot("pilot_eye_pad")
	editor.call("pilot_eye", 3)
	await _wait(1.2)
	await _shot("pilot_eye_gate4")
	editor.call("go_view", 0)
	await _wait(1.0)
	# Share code round trip (the imported track is removed again at the end).
	var tracks: RefCounted = mod.get("tracks")
	var code: String = tracks.call("share_code", editor.get("track"))
	var id: String = tracks.call("import_code", code)
	_check(code.begins_with("ZRT1.") and id != "", "share code %d chars imports as %s" % [code.length(), id])
	if id != "":
		var t2: Dictionary = tracks.call("get_track", id)
		_check((t2.get("items", []) as Array).size() == (editor.get("track")["items"] as Array).size(), "imported track has every piece")
	# Autosave: a draft after a change.
	editor.call("_mark_dirty")
	editor.set("_autosave_wait", 0.01)
	await _wait(0.3)
	var draft_path: String = str(editor.call("_draft_path"))
	_drafts_made.append(draft_path)
	_check(FileAccess.file_exists(draft_path), "autosave wrote a draft (%s)" % draft_path)
	editor.set("dirty", false)
	if id != "":
		# Edit the original (own track) and Fly from here on it.
		mod.call("close_editor", "", false)
		await _wait(0.8)
		_check(not FileAccess.file_exists(draft_path), "leaving the editor drops this track's draft")
		mod.call("open_editor", false, id, "", "", true)
		await _wait(1.5)
		_check(str(editor.get("track").get("id")) == id, "pen opens the track itself (same id)")
		await _shot("edit_original")
		editor.call("fly_from", 3)
		await _wait(1.5)
		_check(bool(mod.get("laps").call("section_active")), "fly from here starts at that gate")
		await _shot("fly_from_here")
		var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
		gs.call("set_paused", true)
		await _wait(0.5)
		var game_script: Script = load("res://racemod/game.gd")
		var h: Node = game_script.call("track_handler")
		if h != null and bool(h.call("has_track")):
			h.call("clear_current_track")
		tracks.call("delete_user_track", id)
		mod.call("open_editor", false, "builtin_multigp_io_2026_main_stage")
		await _wait(2.0)
