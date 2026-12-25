extends Node
# In-game check of the owner's handwritten notes of 2026-12-16: drone lock only while racing, splits on screen in a
# race, racing line two gates ahead, editor snap slots / gate set / gizmo / undo. Run through
# tools\run_game_script.ps1 -Script test\probe_review7.gd -Graphics. Shots + log in test/shots7/.

const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots7/"

var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0
var _saved: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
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
	_n += 1
	img.save_jpg(OUT + "%02d_%s.jpg" % [_n, label], 0.9)


func _keep(path: String) -> void:
	_saved[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null


func _restore() -> void:
	for path: String in _saved:
		if _saved[path] == null:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		else:
			var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
			if f != null:
				f.store_buffer(_saved[path])
				f.close()


func _carry(player: Node3D, cp: Dictionary) -> void:
	var pos: Vector3 = cp["pos"]
	var dir: Vector3 = cp["dir"]
	for step: float in [-0.6, -0.14, 0.12, 0.6]:
		player.global_position = pos + dir * step
		if "linear_velocity" in player:
			player.set("linear_velocity", dir * 2.0)
		await get_tree().physics_frame
		await get_tree().physics_frame
		await get_tree().physics_frame


func _items(editor: Control) -> Array:
	return (editor.get("track") as Dictionary)["items"]


func _gates_of(editor: Control) -> String:
	var out: Array = []
	for it: Dictionary in _items(editor):
		out.append("%s(on %d%s)" % [str(it.get("gate")), int(it.get("on", -1)), (" beside %d" % int(it["beside"])) if it.has("beside") else ""])
	return str(out)


func _run() -> void:
	_keep("user://racemod/data/times.json")
	_keep("user://racemod/data/prefs.json")
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_current_screen(DisplayServer.get_primary_screen())
	await _wait(0.3)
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
	await _wait(1.5)
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	var tracks: RefCounted = mod.get("tracks")
	var course: Node3D = mod.get("course")
	var handler: Node = ingame.get_node("TrackHandler")
	var player: Node3D = ingame.get_node("%Player")
	var overview: Control = mod.get("overview")
	_log("tracks: %d built-in + own" % tracks.all_tracks().size())

	# ---- 0. new tracks
	pause.call("open_page", "Racing")
	await _wait(1.5)
	for id: String in ["builtin_fai_wdrc_2024_hangzhou", "builtin_jdl_2025_r1_kitahama", "builtin_multigp_io_2025_main_stage", "builtin_multigp_champs_2023", "builtin_dis_utt3_2022"]:
		var tr: Dictionary = tracks.get_track(id)
		if tr.is_empty():
			_log("missing track " + id)
			continue
		mod.call("select_zone", str(tr.get("zone")))
		mod.call("select_track", id)
		await _wait(2.5)
		await _shot("track_" + id.replace("builtin_", ""))
	# ---- 1. free flight: any drone
	pause.call("open_page", "Racing")
	mod.call("select_zone", "large")
	await _wait(2.0)
	var want: Dictionary = tracks.drone_of(course.get("track"))
	var own: String = "5in_freestyle" if str(want.get("vehicle")) != "5in_freestyle" else "5in_racer"
	ingame.call("switch_vehicle", own)
	await _wait(0.6)
	gs.call("set_paused", false)
	await _wait(1.0)
	_log("free flight: picked %s -> selected %s (track drone %s)" % [own, str(gs.get("selected_vehicle_id")), str(want.get("vehicle"))])

	# ---- 2. race: the track's drone, locked; splits on screen; line two gates ahead
	gs.call("set_paused", true)
	await _wait(0.5)
	mod.call("start_race")
	await _wait(2.0)
	_log("race: selected %s (want %s)" % [str(gs.get("selected_vehicle_id")), str(want.get("vehicle"))])
	ingame.call("switch_vehicle", own)
	await _wait(0.6)
	_log("race: after a switch attempt selected %s" % str(gs.get("selected_vehicle_id")))
	var cps: Array = course.call("checkpoints")
	for i: int in mini(4, cps.size()):
		await _carry(player, cps[i])
	await _wait(0.5)
	var hud: CanvasLayer = mod.get("hud")
	var rows: Node = hud.get("_rows")
	_log("hud: visible=%s rows=%d title=%s" % [str(hud.visible), rows.get_child_count(), str((hud.get("_title") as Label).text)])
	var guide: Node3D = course.get("guide")
	var mat: ShaderMaterial = (guide.get("_line") as MeshInstance3D).material_override
	var gate_s: PackedFloat32Array = guide.get("gate_s")
	_log("line: preview=%s from=%.1f leg=%.1f window=%.1f gate_s=%s next=%s" % [str(mat.get_shader_parameter("preview")), float(mat.get_shader_parameter("active_from")), float(mat.get_shader_parameter("leg_length")), float(mat.get_shader_parameter("window_length")), str(Array(gate_s).slice(0, 7)), str(handler.get("_next_gate_idx"))])
	# Hover behind the drone to see the line and the panel.
	var cam_cp: Dictionary = cps[mini(4, cps.size() - 1)]
	player.global_position = (cam_cp["pos"] as Vector3) - (cam_cp["dir"] as Vector3) * 6.0 + Vector3(0, 0.5, 0)
	player.look_at(cam_cp["pos"], Vector3.UP)
	await _wait(0.4)
	await _shot("race_hud_line")
	gs.call("set_paused", true)
	await _wait(0.5)
	pause.call("open_page", "Drone")
	await _wait(0.6)
	await _shot("drone_page_racing")
	(pause.get_node("%Fly") as Button).pressed.emit()
	await _wait(1.5)
	_log("after Fly: has_track=%s selected %s (own %s)" % [str(handler.call("has_track")), str(gs.get("selected_vehicle_id")), own])

	# ---- 3. editor
	gs.call("set_paused", true)
	await _wait(0.5)
	pause.call("open_page", "Racing")
	mod.call("select_zone", "large")
	await _wait(1.0)
	mod.call("open_editor", true)
	await _wait(2.0)
	var editor: Control = mod.get("editor")
	(editor.get("_drone_button") as Button).button_pressed = false
	var size: Vector2 = get_tree().root.get_visible_rect().size
	await _shot("editor_palette_set")
	editor.call("_begin_new", "C02", true)
	overview.set("pointer_override", size * Vector2(0.5, 0.55))
	await _wait(0.3)
	editor.call("_update_drag")
	editor.call("_drop")
	await _wait(0.3)
	overview.set("pointer_override", null)
	editor.set("selected", 0)
	editor.call("_refresh_selection")
	var slots: Array = editor.get("_slots")
	var kinds: Array = []
	for s: Dictionary in slots:
		kinds.append(str(s["kind"]))
	_log("slots on a lone gate: %s" % str(kinds))
	var base: Dictionary = _items(editor)[0]
	var bp: Vector3 = Vector3(float(base["pos"][0]), float(base["pos"][1]), float(base["pos"][2]))
	overview.call("fly_to", bp + Vector3(5.5, 3.5, 7.5), bp + Vector3(0, 1.6, 0), 50.0, true)
	await _wait(0.8)
	editor.call("_refresh_selection")
	await _shot("editor_slots")
	for kind: String in ["top", "side", "flag", "top"]:
		var at: int = -1
		var now: Array = editor.get("_slots")
		for i: int in now.size():
			if str(now[i]["kind"]) == kind:
				at = i
				break
		if at < 0:
			_log("no %s slot" % kind)
			continue
		editor.call("_use_handle", {"kind": "slot", "index": at})
		await _wait(0.3)
		_log("after %s slot: %s route=%d" % [kind, _gates_of(editor), ((editor.get("track") as Dictionary)["route"] as Array).size()])
	await _shot("editor_built_up")
	for i: int in 3:
		editor.call("undo")
	await _wait(0.3)
	_log("after 3x undo: %s" % _gates_of(editor))
	editor.call("redo")
	await _wait(0.3)
	_log("after redo: %s" % _gates_of(editor))
	editor.call("set_tool", "rotate")
	await _wait(0.3)
	_log("gizmo rotate: %s" % str((editor.get("_gizmo") as Dictionary).get("kind")))
	await _shot("editor_rotate_ring")
	editor.call("set_tool", "move")
	await _wait(0.3)
	_log("gizmo move: %s" % str((editor.get("_gizmo") as Dictionary).get("kind")))
	await _shot("editor_move_arrows")
	# presets: triple stack, three side by side
	for spec: Array in [[{"stack": 3}, Vector2(0.3, 0.6)], [{"side": 3}, Vector2(0.7, 0.62)]]:
		var count_before: int = _items(editor).size()
		editor.call("_begin_new", "C02", true, spec[0])
		overview.set("pointer_override", size * (spec[1] as Vector2))
		await _wait(0.3)
		editor.call("_update_drag")
		_log("preset %s ghost valid=%s" % [str(spec[0]), str((editor.get("_drag") as Dictionary).get("valid"))])
		await _shot("editor_preset_ghost")
		editor.call("_drop")
		await _wait(0.3)
		_log("preset %s: %d -> %d items, route %d" % [str(spec[0]), count_before, _items(editor).size(), ((editor.get("track") as Dictionary)["route"] as Array).size()])
	overview.set("pointer_override", null)
	editor.call("cycle_turn_snap")
	editor.call("cycle_snap")
	editor.call("cycle_snap")
	_log("snap buttons: %s / %s" % [(editor.get("_snap_button") as Button).text, (editor.get("_turn_snap_button") as Button).text])
	mod.call("frame_zone", true)
	await _wait(0.8)
	await _shot("editor_overview")
	editor.set("dirty", false)
	editor.call("request_exit")
	await _wait(0.8)
	_restore()
	_log("DONE")
	get_tree().quit()
