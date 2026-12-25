extends Node
# Move + turn gizmo (2026-12-21): hover picks, a ring drag with its sweep, an arrow drag; undone after. Restores prefs.
# kept: prefs.json is restored byte for byte, the edited copies are closed unsaved.
var OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_gizmo/"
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
	await _wait(2.0)
	var overview: Control = mod.get("overview")
	mod.call("open_editor", false, "builtin_multigp_io_2026_main_stage")
	await _wait(2.5)
	var editor: Control = mod.get("editor")
	editor.call("set_tool", "move")
	_check(not (editor.get("_tool_buttons") as Dictionary).has("rotate"), "one move + turn tool, no separate rotate tool")
	var track: Dictionary = editor.get("track")
	var route: Array = track["route"]
	var gi: int = int((route[2] as Dictionary).get("item", 0))
	editor.set("selected", gi)
	editor.call("_refresh_selection")
	var p: Array = track["items"][gi]["pos"]
	var gp: Vector3 = Vector3(p[0], p[1], p[2])
	overview.call("fly_to", gp + Vector3(6.0, 7.0, 8.0), gp + Vector3(0, 0.5, 0), 55.0, true)
	await _wait(1.2)
	editor.call("_place_gizmo")
	await _wait(0.2)
	await _shot("gizmo")
	var gz: Dictionary = editor.get("_gizmo")
	var c: Vector3 = gz["centre"]
	var r: float = float(gz["radius"])
	var ring_r: float = float(editor.get("RING_R"))
	var c_px: Vector2 = overview.call("unproject", c)
	# Hover: the ring, an arrow, the free circle.
	var ring_pt: Vector3 = c + Vector3(1, 0, 0).rotated(Vector3.UP, 0.4) * r * ring_r
	overview.set("pointer_override", overview.call("unproject", ring_pt))
	var h: Dictionary = editor.call("_handle_at_pointer")
	_check(str(h.get("kind")) == "ring", "pointer on the ring picks the ring: %s" % str(h))
	editor.call("_update_hover")
	await _wait(0.2)
	await _shot("gizmo_ring_hover")
	var axis_x: Vector3 = (gz["axes"][0] as Dictionary)["dir"]
	overview.set("pointer_override", overview.call("unproject", c + axis_x * r * 0.7))
	h = editor.call("_handle_at_pointer")
	_check(str(h.get("kind")) == "axis", "pointer on an arrow picks the arrow: %s" % str(h))
	overview.set("pointer_override", c_px)
	h = editor.call("_handle_at_pointer")
	_check(str(h.get("kind")) == "free", "pointer in the middle picks the free move: %s" % str(h))
	# Ring drag: grab, sweep the pointer round 50 degrees, let go.
	var yaw0: float = float(track["items"][gi].get("yaw", 0.0))
	overview.set("pointer_override", overview.call("unproject", ring_pt))
	editor.call("_use_handle", editor.call("_handle_at_pointer"))
	var arm: Vector2 = (overview.call("unproject", ring_pt) as Vector2) - c_px
	for k: int in 11:
		overview.set("pointer_override", c_px + arm.rotated(deg_to_rad(-5.0 * k)))
		editor.call("_update_drag")
		await get_tree().process_frame
	await _wait(0.2)
	await _shot("ring_drag_sweep")
	var fx: Node = editor.get("_turn_fx")
	_check(fx != null and is_instance_valid(fx), "the sweep shows while turning")
	editor.call("_drop")
	await _wait(0.3)
	var yaw1: float = float((editor.get("track") as Dictionary)["items"][gi].get("yaw", 0.0))
	_check(absf(wrapf(yaw1 - yaw0, -180.0, 180.0)) > 20.0, "ring drag turned the gate %.1f -> %.1f" % [yaw0, yaw1])
	_check(editor.get("_turn_fx") == null, "the sweep is gone after letting go")
	await _shot("after_turn")
	# Arrow drag right after, no tool change.
	editor.call("_place_gizmo")
	gz = editor.get("_gizmo")
	c = gz["centre"]
	r = float(gz["radius"])
	c_px = overview.call("unproject", c)
	axis_x = (gz["axes"][0] as Dictionary)["dir"]
	overview.set("pointer_override", overview.call("unproject", c + axis_x * r * 0.7))
	editor.call("_use_handle", editor.call("_handle_at_pointer"))
	overview.set("pointer_override", overview.call("unproject", c + axis_x * (r * 0.7 + 3.0)))
	editor.call("_update_drag")
	editor.call("_drop")
	await _wait(0.3)
	var p2: Array = (editor.get("track") as Dictionary)["items"][gi]["pos"]
	_check(Vector3(p2[0], p2[1], p2[2]).distance_to(gp) > 1.0, "arrow drag right after moved it %.2f m" % Vector3(p2[0], p2[1], p2[2]).distance_to(gp))
	overview.set("pointer_override", null)
	editor.set("dirty", false)
	mod.call("close_editor", "", false)
	await _wait(1.0)
	var f: FileAccess = FileAccess.open("user://racemod/data/prefs.json", FileAccess.WRITE)
	f.store_string(prefs_text)
	f.close()
	for fn: String in DirAccess.get_files_at("user://racemod/My Tracks"):
		if not tracks_before.has(fn):
			DirAccess.remove_absolute("user://racemod/My Tracks/" + fn)
			_log("removed new track file " + fn)
	_log("DONE fails %d" % _fails)
	get_tree().quit()
