extends Node
# In-game check of the second 2026-12-18 batch on the owner's newest Sagittarius copy (in memory, never saved):
# reorder round trip keeps / brings back the line, a point snapped onto a flag dot, box select, group move,
# Shift + D, the . focus, pass arrows, and the race flags (panels, pass, missed).
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_1218b/"
const TRACK: String = "user_1797565433_8577"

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

func _route_str(track: Dictionary) -> String:
	var parts: Array = []
	for e: Dictionary in track.get("route", []):
		var s: String = ("%d:%s" % [e["item"], e["mark"]]) if e.has("mark") else ("%d%s" % [e["item"], "<" if e.get("flip", false) else ">"])
		parts.append(s + ("(off)" if e.get("off", false) else ""))
	return " ".join(parts)

# Line length and its sharpest bend (degrees between 0.5 m steps) - a jagged, stretched line shows in both.
func _line_stats(course: Node3D) -> String:
	var pts: PackedVector3Array = course.get("guide").get("loop_points")
	var length: float = 0.0
	var worst: float = 0.0
	for i: int in range(1, pts.size()):
		length += pts[i].distance_to(pts[i - 1])
	for i: int in range(2, pts.size()):
		var a: Vector3 = pts[i - 1] - pts[i - 2]
		var b: Vector3 = pts[i] - pts[i - 1]
		if a.length() > 0.05 and b.length() > 0.05:
			worst = maxf(worst, rad_to_deg(a.angle_to(b)))
	return "length %.1f m, sharpest step %.0f deg, %d points" % [length, worst, pts.size()]

func _dot_for(ed: Control, entry: Dictionary) -> Dictionary:
	for d: Dictionary in ed.call("_connect_dots"):
		if d.has("pad") or int(d["item"]) != int(entry["item"]):
			continue
		if entry.has("mark") == d.has("mark") and (entry.has("mark") or int(d.get("opening", 0)) == int(entry.get("opening", 0))):
			return d
	return {}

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
	var tr: RefCounted = mod.get("tracks")
	var path: String = OS.get_user_data_dir() + "/racemod/tracks/%s.json" % TRACK
	var mtime0: int = FileAccess.get_modified_time(path)
	gs.call("set_paused", true)
	await _wait(1.0)
	var t: Dictionary = tr.call("get_track", TRACK)
	mod.call("select_zone", str(t.get("zone", "large")))
	mod.call("select_track", TRACK)
	await _wait(0.8)
	mod.call("open_editor", false, TRACK)
	await _wait(2.0)
	var ed: Control = mod.get("editor")
	var course: Node3D = mod.get("course")
	var ov: Control = mod.get("overview")
	ed.call("set_tool", "line")
	await _wait(0.8)
	var track: Dictionary = ed.get("track")
	var route: Array = track["route"]
	_log("route %d: %s" % [route.size(), _route_str(track)])
	_log("start: shape %d, %s" % [(track["line_shape"] as Array).size(), _line_stats(course)])
	_log("pass arrows: %d (gate passes %d)" % [(ed.get("_arrow_root") as Node).get_child_count(), route.filter(func(e: Dictionary) -> bool: return not e.has("mark")).size()])
	await _shot("start")

	# 1. Reorder round trip: A B C -> A C B (drag A onto C), then back (drag A onto B).
	var orig_route: String = JSON.stringify(route)
	var orig_shape: String = JSON.stringify(track["line_shape"])
	var a: int = -1
	for k: int in range(1, route.size() - 3):
		if not (route[k] as Dictionary).has("mark") and not (route[k + 1] as Dictionary).has("mark") and not (route[k + 2] as Dictionary).has("mark"):
			a = k
			break
	if a < 0:
		_log("no three gates in a row; round trip skipped")
	else:
		var ea: Dictionary = route[a]
		var eb: Dictionary = route[a + 1]
		var ec: Dictionary = route[a + 2]
		ed.call("_connect", _dot_for(ed, ea), _dot_for(ed, ec), false)
		await _wait(1.0)
		_log("A->C: %s | shape %d, %s" % [_route_str(track), (track["line_shape"] as Array).size(), _line_stats(course)])
		await _shot("reordered")
		ed.call("_connect", _dot_for(ed, ea), _dot_for(ed, eb), false)
		await _wait(1.0)
		_log("A->B back: %s | shape %d, %s" % [_route_str(track), (track["line_shape"] as Array).size(), _line_stats(course)])
		_log("route back exactly: %s, line points back exactly: %s" % [str(JSON.stringify(route) == orig_route), str(JSON.stringify(track["line_shape"]) == orig_shape)])
		if JSON.stringify(track["line_shape"]) != orig_shape:
			var s1: Array = JSON.parse_string(orig_shape)
			var s2: Array = track["line_shape"]
			_log("  shape sizes %d vs %d; first diff at %d" % [s1.size(), s2.size(), _first_diff(s1, s2)])
		await _shot("reordered_back")

	# 2. A point dragged onto a flag's dot snaps onto it and the flag takes its place in the order.
	var shape: Array = track["line_shape"]
	var flag_slot: int = -1
	for k: int in route.size():
		if (route[k] as Dictionary).has("mark"):
			flag_slot = k
			break
	var pk: int = -1
	for i: int in shape.size():
		var aft: int = int((shape[i] as Dictionary).get("after", -1))
		if aft >= 0 and absi(aft - flag_slot) >= 3:
			pk = i
			break
	if flag_slot >= 0 and pk >= 0:
		var flag_entry: Dictionary = route[flag_slot]
		var fdot: Dictionary = {}
		for d: Dictionary in ed.call("_connect_dots"):
			if d.has("mark") and int(d["item"]) == int(flag_entry["item"]):
				fdot = d
				break
		var p0: Vector3 = Vector3(shape[pk]["pos"][0], shape[pk]["pos"][1], shape[pk]["pos"][2])
		ov.call("frame", (p0 + (fdot["pos"] as Vector3)) * 0.5, p0.distance_to(fdot["pos"]) * 0.6 + 2.0)
		await _wait(1.6)
		ov.set("pointer_override", ov.call("unproject", p0))
		ed.call("_line_press")
		var aim: Vector2 = ov.call("unproject", fdot["pos"])
		for step: int in 4:
			ov.set("pointer_override", (ov.call("unproject", p0) as Vector2).lerp(aim, float(step + 1) / 4.0))
			ed.call("_line_update")
		var drag: Dictionary = ed.get("_line_drag")
		var onto: Dictionary = drag.get("onto", {})
		_log("drag point %d (asked %d) onto flag %d dot: snapped to item %d mark %s" % [int(drag.get("index", -1)), pk, int(flag_entry["item"]), int(onto.get("item", -1)), str(onto.get("mark", false))])
		await _shot("snapped_on_flag")
		var after_slot: int = int((shape[pk] as Dictionary).get("after", -1))
		ed.call("_line_release")
		ov.set("pointer_override", null)
		await _wait(1.0)
		_log("released: point after slot %d; flag item %d now at slot %d; %s | %s" % [after_slot, int(flag_entry["item"]),
				route.find(flag_entry), _route_str(track), _line_stats(course)])
		await _shot("flag_merged")
		ed.call("undo")
		await _wait(0.6)
		_log("undo: %s" % _route_str(track))

	# 3. Box select every point on screen, then a group move.
	shape = track["line_shape"]
	mod.call("frame_zone", true)
	await _wait(1.2)
	var vp: Vector2 = ov.size
	ov.set("pointer_override", Vector2(vp.x * 0.25, vp.y * 0.2))
	ed.set("_line_sel", -1)
	ed.call("_line_press")
	_log("box started: %s" % str(not (ed.get("_box") as Dictionary).is_empty()))
	ov.set("pointer_override", Vector2(vp.x * 0.75, vp.y * 0.85))
	ed.call("_box_update")
	await _shot("box_drawn")
	ed.call("_box_finish")
	ov.set("pointer_override", null)
	var multi: Array = ed.get("_line_multi")
	var sel: int = int(ed.get("_line_sel"))
	_log("box selected %d points" % (multi.size() + (1 if sel >= 0 else 0)))
	await _wait(0.4)
	await _shot("box_selected")
	if sel >= 0 and multi.size() > 0:
		var before: Array = []
		for k: Variant in [sel] + multi:
			before.append(Vector3(shape[int(k)]["pos"][0], shape[int(k)]["pos"][1], shape[int(k)]["pos"][2]))
		var p_sel: Vector3 = before[0]
		ov.set("pointer_override", ov.call("unproject", p_sel))
		_log("  press at sel %d: point under pointer %d, handle '%s', shape %d" % [sel, int(ed.call("_line_point_at_pointer")), str(ed.call("_line_handle_at_pointer")), shape.size()])
		ed.call("_line_press")
		_log("  after press: drag %s, sel %d, multi %d, shape %d" % [str((ed.get("_line_drag") as Dictionary).keys()), int(ed.get("_line_sel")), (ed.get("_line_multi") as Array).size(), (track["line_shape"] as Array).size()])
		ov.set("pointer_override", (ov.call("unproject", p_sel) as Vector2) + Vector2(60, 0))
		ed.call("_line_update")
		ed.call("_line_update")
		_log("  before release: shape %d" % (track["line_shape"] as Array).size())
		ed.call("_line_release")
		ov.set("pointer_override", null)
		var shape2: Array = track["line_shape"]
		_log("  after release: shape %d" % shape2.size())
		var deltas: Array = []
		var i: int = 0
		for k: Variant in [sel] + multi:
			if int(k) < shape2.size():
				deltas.append((Vector3(shape2[int(k)]["pos"][0], shape2[int(k)]["pos"][1], shape2[int(k)]["pos"][2]) - before[i]).snapped(Vector3.ONE * 0.01))
			i += 1
		var same: bool = true
		for d: Variant in deltas:
			if (d as Vector3).distance_to(deltas[0]) > 0.15:
				same = false
		_log("group move: %d points, all moved together: %s (delta %s)" % [deltas.size(), str(same), str(deltas[0] if not deltas.is_empty() else "-")])
		await _shot("group_moved")
		ed.call("undo")
		await _wait(0.4)
		_log("undo: shape %d" % (track["line_shape"] as Array).size())

	# 4. Shift + D on two points, put down 50 px to the side.
	shape = track["line_shape"]
	if shape.size() > 4:
		ed.set("_line_sel", 2)
		ed.set("_line_multi", [3])
		var n0: int = shape.size()
		var q: Vector3 = Vector3(shape[2]["pos"][0], shape[2]["pos"][1], shape[2]["pos"][2])
		ov.set("pointer_override", ov.call("unproject", q))
		ed.call("_line_duplicate")
		ov.set("pointer_override", (ov.call("unproject", q) as Vector2) + Vector2(0, 50))
		ed.call("_line_update")
		ed.call("_line_release")
		ov.set("pointer_override", null)
		_log("Shift+D: %d -> %d points; selection %d + %s" % [n0, (track["line_shape"] as Array).size(), int(ed.get("_line_sel")), str(ed.get("_line_multi"))])
		ed.call("undo")
		await _wait(0.4)

	# 5. . focus on one point, then on a gate piece.
	ed.set("_line_sel", 1)
	ed.set("_line_multi", [])
	ed.call("focus_selected")
	await _wait(1.5)
	_log("focus: target %s, point %s" % [str(ov.call("target")), str(track["line_shape"][1]["pos"])])
	await _shot("focus_point")
	ed.call("set_tool", "move")
	var g: int = int((route[0] as Dictionary)["item"])
	ed.set("selected", g)
	ed.call("_refresh_selection")
	ed.call("focus_selected")
	await _wait(1.5)
	await _shot("focus_gate_arrow")

	ed.set("dirty", false)
	mod.call("close_editor", "", false)
	await _wait(1.0)

	# 6. Race flags: panels for the stretch, a pass, a miss.
	var flags: Node3D = mod.get("flags")
	flags.call("update_race", true, 0, false)
	var panels: Dictionary = flags.get("_panels")
	_log("flag panels %d (flags in route %d)" % [panels.size(), route.filter(func(e: Dictionary) -> bool: return e.has("mark")).size()])
	var stretch: int = -1
	var cps: Array = flags.get("_cp_slots")
	for k: int in range(1, cps.size() + 1):
		flags.call("update_race", true, k % cps.size(), true)
		if not (flags.get("_pending") as Dictionary).is_empty():
			stretch = k % cps.size()
			break
	var pending: Dictionary = flags.get("_pending")
	_log("stretch to gate %d: pending flags %s" % [stretch, str(pending.keys())])
	if not pending.is_empty():
		var fs: int = int(pending.keys()[0])
		var pnl: Node3D = panels[fs]
		ov.call("fly_to", pnl.global_position + Vector3(4.0, 3.0, 9.0), pnl.global_position, 55.0, true)
		await _wait(1.2)
		await _shot("flag_panel_active")
		var hud: CanvasLayer = mod.get("hud")
		gs.call("set_paused", false)
		await _wait(0.5)
		hud.visible = true
		flags.call("_on_flag", fs)
		await _wait(0.15)
		await _shot("flag_passed_flash")
		_log("after pass: pending %s" % str((flags.get("_pending") as Dictionary).keys()))
		flags.call("update_race", true, (stretch + 1) % cps.size(), true)
		await _wait(0.15)
		await _shot("next_gate_flash")
		gs.call("set_paused", true)
	flags.call("update_race", false, 0, false)
	_log("track file untouched: %s" % str(FileAccess.get_modified_time(path) == mtime0))
	_log("done")
	get_tree().quit()

func _first_diff(a: Array, b: Array) -> int:
	for i: int in mini(a.size(), b.size()):
		if JSON.stringify(a[i]) != JSON.stringify(b[i]):
			return i
	return mini(a.size(), b.size())
