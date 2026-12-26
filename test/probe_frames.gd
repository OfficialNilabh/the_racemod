extends Node
# RaceGOW frames and MCK cubes built by clicking their markers: pieces, squares in the race order, moves in the order,
# the Line tool's dots, undo, deleting the pipe that held the passes (owner 2026-12-26).
#   python tools/qa_line_run.py --run frames --mode frames --script test/probe_frames.gd
var cfg: Dictionary = {}
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_kit/frames/"
var _lines: PackedStringArray = []
var _fails: int = 0
var editor: Control
var course: Node3D
var mod: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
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


func _track() -> Dictionary:
	return editor.get("track")


func _slots(kind: String) -> Array:
	var out: Array = []
	var all: Array = editor.get("_slots")
	for i: int in all.size():
		if str(all[i]["kind"]) == kind:
			out.append(i)
	return out


# Click the marker of this kind nearest to a place.
func _click(kind: String, at: Vector3) -> bool:
	var best: int = -1
	var best_d: float = INF
	var all: Array = editor.get("_slots")
	for i: int in _slots(kind):
		var d: float = (all[i]["pos"] as Vector3).distance_to(at)
		if d < best_d:
			best_d = d
			best = i
	if best < 0:
		return false
	editor.call("_use_handle", {"kind": "slot", "index": best})
	return true


func _pose(item: Dictionary) -> Transform3D:
	return course.get_script().item_transform(item)


func _open(zone: String, cls: String, items: Array, yaw: float) -> Vector3:
	mod.call("open_editor", true, "", zone, cls)
	await _wait(1.0)
	var home: Vector3 = (course.call("spawn_transform") as Transform3D).origin
	var p: Vector3 = home + Vector3(2.5 * float(course.call("scale_hint")), 2, 0)
	p.y = course.call("ground_at", p)
	_track()["items"] = [{"gate": items[0], "pos": [p.x, p.y, p.z], "yaw": yaw, "on": -1}]
	_track()["route"] = []
	editor.set("selected", 0)
	editor.call("_after_edit", true)
	await _wait(0.2)
	editor.call("focus_selected")
	await _wait(0.6)
	return p


func _close() -> void:
	editor.set("dirty", false)
	mod.call("close_editor", "", false)
	await _wait(0.5)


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
	course = mod.get("course")
	editor = mod.get("editor")
	# ---- a square built pole by pole, at an odd angle
	var yaw: float = 20.0
	await _open("three", "whoop", ["RGV"], yaw)
	var x: Vector3 = Basis(Vector3.UP, deg_to_rad(yaw)).x
	_check(_slots("piece").size() == 9, "a pole on the floor has 9 arrows (4 round each end, 1 on top): %d" % _slots("piece").size())
	_check(_slots("face").is_empty(), "one pole makes no square")
	var foot: Vector3 = _pose(_track()["items"][0]) * Vector3(-0.3048, 0.0138, -0.3048)
	var up: Vector3 = Vector3.UP * 0.6096
	var on: Vector3 = x * 0.6096
	_click("piece", foot + up + on * 0.42)            # along x at the top
	await _wait(0.2)
	_check((_track()["items"] as Array).size() == 2 and int(editor.get("selected")) == 1, "a pipe goes on at the top and is the selected one")
	_check((editor.call("_frame_faces") as Array).is_empty(), "two pipes make no square")
	_click("piece", foot + up * 0.58 + on)            # down from its far end
	await _wait(0.2)
	var faces: Array = editor.call("_frame_faces")
	_check((_track()["items"] as Array).size() == 3 and faces.size() == 1, "three pipes make a square: %d pieces, %d squares" % [(_track()["items"] as Array).size(), faces.size()])
	await _shot("1_three_pipes")
	if faces.size() == 1:
		var down: Vector3 = _pose(_track()["items"][0]) * Vector3(-0.3048, 0.0138, -0.3048)
		var want: Vector3 = down + x * 0.3048 + Vector3.UP * 0.3048
		_check((faces[0]["pos"] as Vector3).distance_to(want) < 0.01, "its middle is where it should be (off %.4f m)" % (faces[0]["pos"] as Vector3).distance_to(want))
	_check(_slots("face").size() == 1, "it has a plus")
	_click("face", foot + up * 0.5 + on * 0.5)
	await _wait(0.6)
	_check((_track()["route"] as Array).size() == 1 and (_track()["route"][0] as Dictionary).has("plane"), "the plus puts it in the race order")
	_check(_slots("face").is_empty(), "no plus on it any more")
	_log("      row: " + str(editor.call("_slot_title", 0)))
	await _shot("2_square_in_order")
	# a second square beside the first, through the panel's own calls
	_click("piece", foot + up + on * 1.42)
	await _wait(0.2)
	_click("piece", foot + up * 0.58 + on * 2.0)
	await _wait(0.2)
	_check((editor.call("_free_faces") as Array).size() == 1, "two more pipes make the second square: %d free" % (editor.call("_free_faces") as Array).size())
	_click("face", foot + up * 0.5 + on * 0.5)
	await _wait(0.6)
	var route: Array = _track()["route"]
	_check(route.size() == 2, "both are in the order")
	if route.size() != 2:
		_log("DONE fails %d (stopped)" % _fails)
		get_tree().quit()
		return
	var a0: Vector3 = (course.call("checkpoint_frame", route[0]) as Dictionary)["pos"]
	var a1: Vector3 = (course.call("checkpoint_frame", route[1]) as Dictionary)["pos"]
	editor.call("_shift_route", 0, 1)
	await _wait(0.3)
	route = _track()["route"]
	_check((course.call("checkpoint_frame", route[0]) as Dictionary)["pos"].distance_to(a1) < 0.001 and (course.call("checkpoint_frame", route[1]) as Dictionary)["pos"].distance_to(a0) < 0.001, "the order can be changed with the arrows")
	editor.call("_move_route", 0, 1)
	await _wait(0.3)
	_check((course.call("checkpoint_frame", (_track()["route"] as Array)[0]) as Dictionary)["pos"].distance_to(a0) < 0.001, "and by dragging a row")
	# every pipe but the two in the middle can go: the passes stay where they are, on pipes that stay
	var held: Array = (_track()["route"] as Array).map(func(e: Dictionary) -> int: return int(e["item"]))
	_log("      the passes are held by pieces %s" % str(held))
	editor.set("selected", held[0])
	editor.call("_refresh_selection")
	editor.call("delete_selected")
	await _wait(0.4)
	route = _track()["route"]
	_check(route.size() == 2, "deleting the pipe that held a pass keeps the pass: %d" % route.size())
	if route.size() == 2:
		_check((course.call("checkpoint_frame", route[0]) as Dictionary)["pos"].distance_to(a0) < 0.002 and (course.call("checkpoint_frame", route[1]) as Dictionary)["pos"].distance_to(a1) < 0.002, "in its place")
	editor.call("undo")
	await _wait(0.4)
	route = _track()["route"]
	_check(route.size() == 2 and (_track()["items"] as Array).size() == 5 and (course.call("checkpoint_frame", route[0]) as Dictionary)["pos"].distance_to(a0) < 0.002, "undo brings the pipe back")
	# the Line tool's dots
	editor.call("set_tool", "line")
	await _wait(0.3)
	var dots: Array = (editor.call("_connect_dots") as Array).filter(func(d: Dictionary) -> bool: return d.has("plane"))
	_check(dots.size() == 2 and dots.all(func(d: Dictionary) -> bool: return d["routed"]), "the Line tool has a dot in each: %d" % dots.size())
	await _shot("3_line_tool")
	editor.call("set_tool", "move")
	(_track()["route"] as Array).clear()
	editor.call("_after_edit", false)
	dots = (editor.call("_connect_dots") as Array).filter(func(d: Dictionary) -> bool: return d.has("plane"))
	_check(dots.size() == 2 and not dots.any(func(d: Dictionary) -> bool: return d["routed"]), "dots of squares not in the order: %d" % dots.size())
	if dots.size() == 2:
		editor.call("_connect", dots[0], dots[1], false)
		await _wait(0.5)
		_check((_track()["route"] as Array).size() == 2, "dragging from one to the other connects them")
		editor.call("_connect", dots[1], dots[0], false)
		await _wait(0.4)
		_check((_track()["route"] as Array).size() == 2, "and back closes the lap, nothing doubled: %d" % (_track()["route"] as Array).size())
	await _close()
	# ---- cells and MCK cubes: four sides, top; the shared wall is one opening
	for gid: String in ["RGC", "C27h"]:
		await _open("three" if gid == "RGC" else "large", "whoop" if gid == "RGC" else "5inch", [gid], yaw)
		_check(_slots("piece").size() == 4 and _slots("top").size() == 1, "%s: an arrow on its four sides and on top (%d + %d)" % [gid, _slots("piece").size(), _slots("top").size()])
		var ways: int = _slots("open").size()
		_check(ways == (mod.get("catalog").call("openings", gid) as Array).size(), "%s: a plus in each of its %d openings" % [gid, ways])
		_click("piece", Course_pos(_track()["items"][0]) + x * 10.0)
		await _wait(0.4)
		var items: Array = _track()["items"]
		_check(items.size() == 2 and int(editor.get("selected")) == 1, "%s: one beside it, selected" % gid)
		_check(_slots("piece").size() == 3, "%s: its arrow towards the first one is gone (%d left)" % [gid, _slots("piece").size()])
		# the wall between them, flown through the first one's opening: no plus for it on the second
		var wall: Vector3 = (Course_pos(items[0]) + Course_pos(items[1])) * 0.5
		var picked: int = -1
		for o: int in (mod.get("catalog").call("openings", gid) as Array).size():
			var f: Dictionary = course.call("checkpoint_frame", {"item": 0, "opening": o})
			if absf((f["pos"] as Vector3).x - wall.x) < 0.1 and absf((f["pos"] as Vector3).z - wall.z) < 0.1 and absf((f["dir"] as Vector3).y) < 0.5:
				picked = o
		_check(picked >= 0, "%s: the wall they share is an opening of the first" % gid)
		editor.call("_add_opening", 0, picked)
		await _wait(0.5)
		_check(_slots("open").size() == ways - 1, "%s: the second has a plus in every other one (%d of %d)" % [gid, _slots("open").size(), ways])
		var at_wall: Array = (editor.call("_connect_dots") as Array).filter(func(d: Dictionary) -> bool: return not bool(d.get("pad", false)) and Vector2((d["pos"] as Vector3).x - wall.x, (d["pos"] as Vector3).z - wall.z).length() < 0.1)
		_check(at_wall.size() == 1 and bool(at_wall[0]["routed"]), "%s: one dot in the wall they share: %d" % [gid, at_wall.size()])
		_click("piece", Course_pos(_track()["items"][1]) + Basis(Vector3.UP, deg_to_rad(yaw)).z * 10.0)
		await _wait(0.3)
		_click("top", Vector3.UP)
		await _wait(0.4)
		_check((_track()["items"] as Array).size() == 4 and (_track()["route"] as Array).size() == 1, "%s: cubes put on do not push themselves into the order (%d pieces, %d in it)" % [gid, (_track()["items"] as Array).size(), (_track()["route"] as Array).size()])
		_log("      row: " + str(editor.call("_slot_title", 0)))
		mod.call("frame_zone", true)
		editor.call("focus_selected")
		await _wait(1.0)
		await _shot("4_%s" % gid)
		await _close()
	# ---- the shipped tracks opened for editing: every pass where it was, each on a pipe of its own square
	for id: String in ["builtin_racegow_2025_s5t1", "builtin_racegow_2025_s5t2", "builtin_racegow_2025_s5t4", "builtin_racegow_2026_s6t1", "builtin_racegow_2026_s6t2", "builtin_racegow_2026_s6t3", "builtin_racegow_2026_s6t4", "builtin_racegow_2026_s6t5", "builtin_racegow_2026_s6t6"]:
		mod.call("select_track", id)
		await _wait(0.8)
		var frames: Array = (course.call("checkpoints") as Array).map(func(c: Dictionary) -> Transform3D: return c["xf"])
		var line: PackedVector3Array = course.get("guide").get("points") if course.get("guide").get("points") is PackedVector3Array else PackedVector3Array()
		mod.call("open_editor", false, id)
		await _wait(1.0)
		var now: Array = (course.call("checkpoints") as Array).map(func(c: Dictionary) -> Transform3D: return c["xf"])
		var off: float = 0.0
		for k: int in mini(frames.size(), now.size()):
			off = maxf(off, (frames[k] as Transform3D).origin.distance_to((now[k] as Transform3D).origin) + (frames[k] as Transform3D).basis.z.distance_to((now[k] as Transform3D).basis.z) + (frames[k] as Transform3D).basis.y.distance_to((now[k] as Transform3D).basis.y))
		var owners: Dictionary = {}
		for e: Dictionary in _track()["route"]:
			owners[int(e["item"])] = true
		_check(frames.size() == now.size() and off < 0.002, "%s: %d passes in place (off %.5f), held by %d pipes" % [id.trim_prefix("builtin_"), now.size(), off, owners.size()])
		# deleting the first pass's pipe keeps the count
		editor.set("selected", int((_track()["route"][0] as Dictionary)["item"]))
		editor.call("delete_selected")
		await _wait(0.6)
		_check((_track()["route"] as Array).size() == frames.size(), "      one pipe out: %d of %d passes left" % [(_track()["route"] as Array).size(), frames.size()])
		editor.set("dirty", false)
		await _close()
	var f: FileAccess = FileAccess.open("user://racemod/data/prefs.json", FileAccess.WRITE)
	f.store_string(prefs_text)
	f.close()
	_check(DirAccess.get_files_at("user://racemod/My Tracks") == before, "My Tracks as before")
	_log("DONE fails %d" % _fails)
	var d: FileAccess = FileAccess.open("D:/ClaudeProjects/zone-racemod/test/line_qa/%s/done_%s.json" % [cfg["run"], cfg["mode"]], FileAccess.WRITE)
	d.store_string("{}")
	d.close()
	get_tree().quit()


func Course_pos(item: Dictionary) -> Vector3:
	var p: Array = item["pos"]
	return Vector3(p[0], p[1], p[2])
