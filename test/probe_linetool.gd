extends Node
# In-game check of the editor's Line tool (owner 2026-12-17 "add a feature to edit the race line curves"): open a
# built-in track for editing, switch to the Line tool, click the racing line (pointer_override), drag the new point
# sideways, raise it with Shift + drag, and check the line follows it. Shots + log in test/shots_line/.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_line/"
const TRACK: String = "builtin_multigp_io_2026_main_stage"

var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0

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

func _near(pts: PackedVector3Array, at: Vector3) -> float:
	var best: float = INF
	for q: Vector3 in pts:
		best = minf(best, q.distance_to(at))
	return best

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
	await _wait(1.5)
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	var course: Node3D = mod.get("course")
	var overview: Control = mod.get("overview")
	var editor: Control = mod.get("editor")
	pause.call("open_page", "Racing")
	await _wait(1.5)
	mod.call("open_editor", false, TRACK)
	await _wait(2.5)
	var track: Dictionary = editor.get("track")
	_log("editing '%s' (copy of %s)" % [str(track.get("name")), TRACK])
	editor.call("set_tool", "line")
	await _wait(0.6)
	await _shot("line_tool_on")
	var guide: Node3D = course.get("guide")
	var pts: PackedVector3Array = guide.get("loop_points")
	var lap0: float = float(guide.get("lap_length"))
	# A point on the line on screen, a third of the way round the lap, in front of the camera.
	var pick: int = -1
	for k: int in range(pts.size() / 3, pts.size()):
		var sp: Vector2 = overview.call("unproject", pts[k])
		if not bool(overview.call("is_behind", pts[k])) and Rect2(Vector2(200, 200), overview.size - Vector2(400, 400)).has_point(sp):
			pick = k
			break
	if pick < 0:
		_log("FAIL no line point on screen")
		get_tree().quit()
		return
	var pts0_pick: Vector3 = pts[pick]
	var click: Vector2 = overview.call("unproject", pts[pick])
	overview.set("pointer_override", click)
	editor.call("_line_press")
	var shape: Array = track.get("line_shape", [])
	_log("click on the line at %s: %d shaping point(s), selected %d" % [str(pts[pick].snappedf(0.01)), shape.size(), int(editor.get("_line_sel"))])
	# Drag 120 px to the right, in steps.
	for i: int in 12:
		overview.set("pointer_override", click + Vector2(10.0 * float(i + 1), 0.0))
		await get_tree().process_frame
	editor.call("_line_release")
	await _wait(0.4)
	var p1: Vector3 = Game_vec((track["line_shape"] as Array)[0]["pos"])
	pts = guide.get("loop_points")
	_log("dragged: point at %s, moved %.2f m sideways, line passes %.3f m from it, lap %.1f -> %.1f m" % [str(p1.snappedf(0.01)), Vector2(p1.x, p1.z).distance_to(Vector2(pts0_pick.x, pts0_pick.z)), _near(pts, p1), lap0, float(guide.get("lap_length"))])
	await _shot("line_point_dragged")
	# Shift + drag up 80 px: higher.
	var shift: InputEventKey = InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.physical_keycode = KEY_SHIFT
	shift.pressed = true
	Input.parse_input_event(shift)
	await get_tree().process_frame
	var at2: Vector2 = overview.call("unproject", p1)
	overview.set("pointer_override", at2)
	editor.call("_line_press")
	for i: int in 8:
		overview.set("pointer_override", at2 - Vector2(0.0, 10.0 * float(i + 1)))
		await get_tree().process_frame
	editor.call("_line_release")
	shift.pressed = false
	Input.parse_input_event(shift)
	await _wait(0.4)
	var p2: Vector3 = Game_vec((track["line_shape"] as Array)[0]["pos"])
	pts = guide.get("loop_points")
	_log("shift-dragged: height %.2f -> %.2f m, line passes %.3f m from it" % [p1.y, p2.y, _near(pts, p2)])
	await _shot("line_point_raised")
	# Undo twice: back to no points.
	editor.call("undo")
	editor.call("undo")
	await _wait(0.3)
	_log("after 2 undos: %d shaping points" % (track.get("line_shape", []) as Array).size())
	editor.call("redo")
	editor.call("redo")
	await _wait(0.3)
	_log("after 2 redos: %d shaping points, height %.2f" % [(track.get("line_shape", []) as Array).size(), Game_vec((track["line_shape"] as Array)[0]["pos"]).y])
	editor.call("_line_remove", 0)
	await _wait(0.3)
	_log("removed: %d shaping points, lap %.1f m (was %.1f)" % [(track.get("line_shape", []) as Array).size(), float(guide.get("lap_length")), lap0])
	await _shot("line_point_removed")
	overview.set("pointer_override", null)
	_log("DONE")
	get_tree().quit()

static func Game_vec(a: Variant) -> Vector3:
	var arr: Array = a
	return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
