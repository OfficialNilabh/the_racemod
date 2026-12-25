extends Node
# The track builder on the courts of the park (2026-12-25): a new track on each court; pieces placed with the pointer stand on the court's own
# grid, mirrored pieces stay on it, the top view shows the court, the track belongs to the court its pieces stand in. Nothing is saved.
#   python tools/qa_line_run.py --run edmap --mode editor --script test/probe_editor_map.gd
var cfg: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _t0: int = 0
var fails: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t0 = Time.get_ticks_msec()
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(OUT + "shots")
	_run.call_deferred()

# No more frames than needed: the PC went down under full load on 2026-12-25.
func _process(_delta: float) -> void:
	Engine.max_fps = 90

func _log(text: String) -> void:
	_lines.append("%7.1f %s" % [float(Time.get_ticks_msec() - _t0) / 1000.0, text])
	print("[edmap] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log_editor.txt", FileAccess.WRITE)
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
	img.resize(1280, 720, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + "shots/%s.jpg" % label, 0.88)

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
	await _wait(0.8)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(1.0)
	var o: Control = mod.get("overview")
	var tracks: RefCounted = mod.get("tracks")
	var editor: Control = mod.get("editor")
	var course: Node3D = mod.get("course")
	# The player's own switches (free moving, for one) are put back by the runner.
	(tracks.get("prefs") as Dictionary).merge({"snap_on": true, "move_snap": 0, "turn_snap_on": true}, true)
	editor.set("move_snap", 0)
	var gates: Dictionary = {"5inch": "C02", "micro": "A01b", "whoop": "ZWP"}
	for z: String in ["large", "track", "tennis2", "medium", "bowls", "climb", "small", "tables", "padel"]:
		if str(cfg.get("only", "")) != "" and not z in str(cfg["only"]).split(","):
			continue
		var cls: String = tracks.zone(z)["drone_class"]
		mod.call("select_zone", z)
		await _wait(0.3)
		mod.call("open_editor", true, "", z, cls)
		await _wait(1.6)
		await _shot(z + "_new")
		var centre: Vector3 = tracks.zone_center(z)
		centre.y = tracks.zone_ground(z)
		var yaw: float = tracks.zone_yaw(z)
		var half: Vector2 = tracks.zone_half(z)
		var step: float = tracks.class_grid(cls, false)
		# Three gates put down with the pointer.
		var gid: String = gates[cls]
		var reach: float = minf(half.x, half.y) * 0.45
		for at: Vector2 in [Vector2(-0.8, 0.31), Vector2(0.13, -0.57), Vector2(0.77, 0.42)]:
			var want: Vector3 = centre + Vector3(at.x * reach, 0.0, at.y * reach).rotated(Vector3.UP, yaw)
			o.call("fly_to", want + Vector3(0.0, 8.0, 5.0) * (0.35 if cls == "whoop" else 0.8), want, 55.0, true)
			await get_tree().process_frame
			o.set("pointer_override", o.call("unproject", want))
			editor.call("_begin_new", gid, true)
			editor.call("_update_drag")
			var drag: Dictionary = (editor.get("_drag") as Dictionary).duplicate()
			if not bool(drag.get("valid", false)):
				_check(false, "%s: cannot place at %s" % [z, want])
				editor.call("_cancel_drag")
				continue
			editor.call("_drop")
			editor.call("_cancel_drag")
		var items: Array = (editor.get("track") as Dictionary)["items"]
		_check(items.size() == 3, "%s: 3 pieces placed (%d)" % [z, items.size()])
		if items.size() < 2:
			mod.call("close_editor", "", false)
			continue
		var from: Vector3 = editor.call("_grid_origin")
		var turn: float = editor.call("_grid_turn")
		var off: float = 0.0
		var tilt: float = 0.0
		for it: Dictionary in items:
			var p: Vector3 = Vector3(it["pos"][0], 0, it["pos"][2])
			var q: Vector3 = (p - from).rotated(Vector3.UP, -turn) / step
			off = maxf(off, maxf(absf(q.x - roundf(q.x)), absf(q.z - roundf(q.z))) * step)
			tilt = maxf(tilt, absf(rad_to_deg(wrapf(deg_to_rad(float(it["yaw"])) - turn, -PI / 4.0, PI / 4.0))))
		_check(off < 0.01, "%s: on the grid (%.3f m off, grid turned %.1f, court %.1f)" % [z, off, rad_to_deg(turn), rad_to_deg(yaw)])
		_check(tilt < 0.1, "%s: gates square to the court (%.2f degrees off)" % [z, tilt])
		var place: String = tracks.place_of(editor.get("track"))
		_check(place == z, "%s: the track belongs to %s" % [z, place])
		var ground: float = 0.0
		for it: Dictionary in items:
			ground = maxf(ground, absf(float(it["pos"][1]) - centre.y))
		_check(ground < 0.12, "%s: on the floor (%.2f m)" % [z, ground])
		# Mirrored: still on the grid's lines or half way, still square.
		editor.set("selected", 0)
		editor.call("_refresh_selection")
		editor.call("mirror_selection", "x", true)
		items = (editor.get("track") as Dictionary)["items"]
		var m: Dictionary = items[items.size() - 1]
		tilt = absf(rad_to_deg(wrapf(deg_to_rad(float(m["yaw"])) - turn, -PI / 4.0, PI / 4.0)))
		var a: Vector3 = Vector3(items[0]["pos"][0], 0, items[0]["pos"][2]).rotated(Vector3.UP, -turn)
		var b: Vector3 = Vector3(m["pos"][0], 0, m["pos"][2]).rotated(Vector3.UP, -turn)
		_check(items.size() == 4 and tilt < 0.1 and absf(a.z - b.z) < 0.01, "%s: mirrored copy beside it (%.2f degrees, %.3f m)" % [z, tilt, absf(a.z - b.z)])
		o.set("pointer_override", null)
		mod.call("frame_zone", false)
		await _wait(2.6)
		await _shot(z + "_pieces")
		o.call("set_view", 0.0, 90.0)
		await _wait(1.0)
		await _shot(z + "_top")
		editor.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(0.6)
	# The player's own tracks are there and stand in a court.
	for t: Dictionary in tracks.call("all_tracks"):
		if not bool(t.get("builtin", false)):
			mod.call("select_track", str(t["id"]))
			await _wait(4.0)
			await _shot("own_" + str(t["name"]).validate_filename())
			_log("own track %s stands in %s" % [t["name"], t["zone"]])
	var f: FileAccess = FileAccess.open(OUT + "done_editor.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"fails": fails}))
	f.close()
	_log("DONE fails %d" % fails)
	get_tree().quit()
