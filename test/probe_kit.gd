extends Node
# RaceGOW and MCK pieces in the builder: what is shown to click, to extend and to read the race order (owner 2026-12-26).
#   python tools/qa_line_run.py --run kit --mode kit --script test/probe_kit.gd [--set label=before]
var cfg: Dictionary = {}
var OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_kit/"
var _lines: PackedStringArray = []
var _fails: int = 0
var editor: Control
var overview: Control
var course: Node3D
var mod: Node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT += str(cfg["set"].get("label", "now")) + "/"
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()

func _process(_d: float) -> void:
	Engine.max_fps = 120

func _log(text: String) -> void:
	_lines.append(text)
	print("[probe] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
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
	img.save_jpg(OUT + label + ".jpg", 0.9)

func _slots() -> Array:
	return (editor.get("_slots") as Array).map(func(s: Dictionary) -> String: return "%s:%s" % [s["kind"], s["arg"]])

func _run() -> void:
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
	mod = get_tree().root.get_node("ZRaceMod/Mod")
	var prefs_text: String = FileAccess.get_file_as_string("user://racemod/data/prefs.json")
	var before: PackedStringArray = DirAccess.get_files_at("user://racemod/My Tracks")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(3.0)
	mod.call("_apply_sky", "sunny")
	gs.call("set_paused", true)
	await _wait(0.8)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(0.8)
	overview = mod.get("overview")
	course = mod.get("course")
	editor = mod.get("editor")
	# ---- single pieces, selected
	for spec: Array in [["RGC", "three", "whoop"], ["RGG", "three", "whoop"], ["RGV", "three", "whoop"], ["C27a", "large", "5inch"], ["C27h", "large", "5inch"], ["C27g", "large", "5inch"], ["C27f", "large", "5inch"], ["C02", "large", "5inch"], ["ZPW", "three", "whoop"]]:
		var gid: String = spec[0]
		mod.call("open_editor", true, "", spec[1], spec[2])
		await _wait(1.2)
		var home: Vector3 = (course.call("spawn_transform") as Transform3D).origin
		var hint: float = float(course.call("scale_hint"))
		var tr: Dictionary = editor.get("track")
		var p0: Vector3 = home + Vector3(2.0 * hint, 2, 0)
		tr["items"] = [{"gate": gid, "pos": [p0.x, course.call("ground_at", p0), p0.z], "yaw": 20.0, "on": -1}]
		tr["route"] = [{"item": 0, "opening": 0, "flip": false}] if not (mod.get("catalog").call("openings", gid) as Array).is_empty() else []
		editor.set("selected", 0)
		editor.call("_after_edit", true)
		await _wait(0.3)
		editor.call("focus_selected")
		await _wait(1.0)
		await _shot("piece_" + gid)
		_log("%s: %d openings, slots %s" % [gid, (mod.get("catalog").call("openings", gid) as Array).size(), _slots()])
		editor.call("set_tool", "line")
		await _wait(0.4)
		await _shot("piece_%s_line" % gid)
		editor.call("set_tool", "move")
		editor.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(0.6)
	# ---- tracks with them
	for id: String in ["builtin_racegow_2025_s5t1", "builtin_racegow_2025_s5t5", "builtin_racegow_2026_s6t3", "builtin_mambo_gotta_go_fast_intermediate", "builtin_mambo_two_towers_beginner"]:
		mod.call("select_track", id)
		await _wait(2.0)
		mod.call("open_editor", false, id)
		await _wait(2.0)
		editor.call("set_order_numbers", true)
		mod.call("frame_zone", true)
		await _wait(1.2)
		var short: String = id.trim_prefix("builtin_")
		await _shot("track_" + short)
		editor.set("selected", 0)
		editor.call("_refresh_selection")
		await _wait(0.3)
		await _shot("track_%s_sel" % short)
		editor.call("set_tool", "line")
		await _wait(0.4)
		await _shot("track_%s_line" % short)
		editor.call("set_tool", "move")
		editor.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(0.6)
	var f: FileAccess = FileAccess.open("user://racemod/data/prefs.json", FileAccess.WRITE)
	f.store_string(prefs_text)
	f.close()
	_check(DirAccess.get_files_at("user://racemod/My Tracks") == before, "My Tracks as before")
	_log("DONE fails %d" % _fails)
	var d: FileAccess = FileAccess.open("D:/ClaudeProjects/zone-racemod/test/line_qa/%s/done_%s.json" % [cfg["run"], cfg["mode"]], FileAccess.WRITE)
	d.store_string("{}")
	d.close()
	get_tree().quit()
