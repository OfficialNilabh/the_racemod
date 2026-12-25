extends Node
# White-box edge cases, run A: degenerate routes, odd geometry, typed values, stale shaping points, layout hash.
# Works on in-memory edit copies only; never saves. Log: test/edge/a_log.txt

var OUT: String = "D:/ClaudeProjects/zone-racemod/test/edge/"
var _lines: PackedStringArray = PackedStringArray()
var mod: Node
var editor: Control
var course: Node3D
var tracks: RefCounted
var _before_tracks: PackedStringArray = PackedStringArray()
var _prefs_bytes: PackedByteArray = PackedByteArray()
var _had_prefs: bool = false
var _clip_bytes: PackedByteArray = PackedByteArray()
var _had_clip: bool = false
var _had_ai_lines: bool = false
var _before_drafts: PackedStringArray = PackedStringArray()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()


func _log(text: String) -> void:
	_lines.append(text)
	print("[edge] ", text)
	var f: FileAccess = FileAccess.open(OUT + "a_log.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1600:
		img.resize(1600, 900, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + "a_" + label + ".jpg", 0.85)
	_log("shot a_%s.jpg" % label)


func _backup() -> void:
	_before_tracks = DirAccess.get_files_at("user://racemod/My Tracks")
	_had_prefs = FileAccess.file_exists("user://racemod/data/prefs.json")
	if _had_prefs:
		_prefs_bytes = FileAccess.get_file_as_bytes("user://racemod/data/prefs.json")
	_had_clip = FileAccess.file_exists("user://racemod/data/clipboard.json")
	if _had_clip:
		_clip_bytes = FileAccess.get_file_as_bytes("user://racemod/data/clipboard.json")
	_had_ai_lines = DirAccess.dir_exists_absolute("user://racemod/data/ai_lines")
	if DirAccess.dir_exists_absolute("user://racemod/data/drafts"):
		_before_drafts = DirAccess.get_files_at("user://racemod/data/drafts")


func _write_bytes(path: String, b: PackedByteArray) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_buffer(b)
		f.close()


func _restore_files() -> void:
	var n: int = 0
	for f: String in DirAccess.get_files_at("user://racemod/My Tracks"):
		if not _before_tracks.has(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://racemod/My Tracks/" + f))
			n += 1
	if _had_prefs:
		_write_bytes("user://racemod/data/prefs.json", _prefs_bytes)
	if _had_clip:
		_write_bytes("user://racemod/data/clipboard.json", _clip_bytes)
	elif FileAccess.file_exists("user://racemod/data/clipboard.json"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://racemod/data/clipboard.json"))
	if DirAccess.dir_exists_absolute("user://racemod/data/drafts"):
		for f: String in DirAccess.get_files_at("user://racemod/data/drafts"):
			if not _before_drafts.has(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path("user://racemod/data/drafts/" + f))
	if not _had_ai_lines and DirAccess.dir_exists_absolute("user://racemod/data/ai_lines"):
		for f: String in DirAccess.get_files_at("user://racemod/data/ai_lines"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://racemod/data/ai_lines/" + f))
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://racemod/data/ai_lines"))
	_log("restore: %d new track files removed, prefs/clipboard/drafts put back" % n)


static func _v(a: Variant) -> Vector3:
	if a is Array and (a as Array).size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


# The racing line as shown: points, NaN, which timed openings it crosses forward, lowest clearance over the ground.
func _line_check(tag: String) -> Dictionary:
	var g: Node3D = course.get("guide")
	var loop: PackedVector3Array = g.get("loop_points")
	var nan: int = 0
	for p: Vector3 in loop:
		if not p.is_finite():
			nan += 1
	var cps: Array = course.call("checkpoints")
	var missed: Array = []
	var backwards: Array = []
	for k: int in cps.size():
		var xf: Transform3D = cps[k]["xf"]
		var half: Vector2 = (cps[k]["size"] as Vector2) * 0.5
		var fwd: bool = false
		var back: bool = false
		var nrm: Vector3 = xf.basis.z
		for i: int in range(1, loop.size()):
			var da: float = (loop[i - 1] - xf.origin).dot(nrm)
			var db: float = (loop[i] - xf.origin).dot(nrm)
			if (da >= 0.0) == (db >= 0.0) or absf(da - db) < 1e-9:
				continue
			var t: float = da / (da - db)
			var hit: Vector3 = loop[i - 1].lerp(loop[i], t)
			var local: Vector3 = xf.affine_inverse() * hit
			if absf(local.x) <= half.x and absf(local.y) <= half.y:
				if db > da:
					fwd = true
				else:
					back = true
		if not fwd:
			missed.append(k)
		if back:
			backwards.append(k)
	var low: float = INF
	var low_at: Vector3 = Vector3.ZERO
	for i: int in range(0, loop.size(), 4):
		var p: Vector3 = loop[i]
		if not p.is_finite():
			continue
		var c: float = p.y - float(course.call("ground_at", p, p.y + 0.6))
		if c < low:
			low = c
			low_at = p
	var lap: float = float(g.get("lap_length"))
	var res: Dictionary = {"pts": loop.size(), "lap": lap, "nan": nan, "cps": cps.size(), "missed": missed, "back": backwards, "low": low}
	_log("  LINE %s: pts %d lap %.2f nan %d cps %d missed(fwd) %s crossed-backwards %s lowest %.2f m at %s warnings %s" % [tag, loop.size(), lap, nan, cps.size(), str(missed), str(backwards), low, str(low_at), str(g.get("warnings"))])
	return res


func _snap() -> String:
	var t: Dictionary = editor.get("track")
	return JSON.stringify({"items": t.get("items"), "route": t.get("route"), "shape": t.get("line_shape", []), "curve": t.get("line_curve", false)})


func _run() -> void:
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	mod = boot.get_node_or_null("Mod") if boot != null else null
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
	_backup()
	tracks = mod.get("tracks")
	course = mod.get("course")
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	gs.call("set_paused", true)
	await _wait(1.0)
	pause.call("open_page", "Racing")
	await _wait(1.0)
	var page: Control = mod.get("page")
	page.call("close_drawer")
	editor = mod.get("editor")
	await _degenerate()
	await _typed()
	await _stale_shape()
	await _layout_hash()
	await _first_slot_pad()
	editor.set("dirty", false)
	mod.call("close_editor", "", false)
	await _wait(0.5)
	_restore_files()
	_log("DONE")
	get_tree().quit()


func _new_track() -> Dictionary:
	if bool(editor.get("visible")):
		editor.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(0.3)
	mod.call("select_zone", "large")
	mod.call("open_editor", true, "", "large", "5inch")
	await _wait(0.8)
	return editor.get("track")


func _item(gid: String, at: Vector3, yaw: float, extra: Dictionary = {}) -> Dictionary:
	var it: Dictionary = {"gate": gid, "pos": [at.x, float(course.call("ground_at", at)), at.z], "yaw": yaw, "on": -1}
	for k: String in extra:
		it[k] = extra[k]
	return it


func _set_layout(items: Array, route: Array) -> void:
	var t: Dictionary = editor.get("track")
	(t["items"] as Array).clear()
	(t["items"] as Array).append_array(items)
	(t["route"] as Array).clear()
	(t["route"] as Array).append_array(route)
	editor.call("_after_edit", true)


# ------------------------------------------------------------------ degenerate routes and odd geometry
func _degenerate() -> void:
	_log("=== DEGENERATE / GEOMETRY ===")
	await _new_track()
	var c: Vector3 = tracks.call("zone_center", "large")
	_log("zone centre large %s, map %s .. %s" % [str(c), str(tracks.call("map_min")), str(tracks.call("map_max"))])
	var A: Dictionary = _item("ZOG", c, 0.0)
	var B: Dictionary = _item("ZOG", c + Vector3(12, 0, -10), 90.0)
	var F1: Dictionary = _item("ZOXT", c + Vector3(-6, 0, -14), 0.0)
	var F2: Dictionary = _item("ZOXT", c + Vector3(6, 0, -18), 0.0)
	# 0 passes
	print("[edge] BEGIN empty route")
	_set_layout([A.duplicate(true), B.duplicate(true)], [])
	_line_check("0 passes")
	# 1 pass
	print("[edge] BEGIN one pass")
	_set_layout([A.duplicate(true), B.duplicate(true)], [{"item": 0, "opening": 0, "flip": false}])
	_line_check("1 pass")
	# same gate twice through the editor's own Add-to-race-order button
	print("[edge] BEGIN add pass twice")
	_set_layout([A.duplicate(true), B.duplicate(true)], [])
	editor.set("selected", 0)
	editor.call("_add_pass")
	editor.call("_add_pass")
	_log("  route after Add x2 on gate 0: %s  can_race %s" % [str((editor.get("track") as Dictionary)["route"]), str(course.call("can_race"))])
	_line_check("A,A via _add_pass")
	await _wait(0.3)
	await _shot("AA_route")
	# same gate 10 times
	var r10: Array = []
	for k: int in 10:
		r10.append({"item": 0, "opening": 0, "flip": false})
	_set_layout([A.duplicate(true)], r10)
	_line_check("A x10")
	var dyn: Dictionary = course.call("dynamic_track")
	_log("  dynamic_track gates %d" % ((dyn["data"] as Dictionary)["gates"] as Array).size())
	# all passes off
	print("[edge] BEGIN all off")
	_set_layout([A.duplicate(true), B.duplicate(true)], [{"item": 0, "opening": 0, "flip": false, "off": true}, {"item": 1, "opening": 0, "flip": false, "off": true}])
	_line_check("all off")
	# only flag turns
	print("[edge] BEGIN only flags")
	_set_layout([F1.duplicate(true), F2.duplicate(true)], [{"item": 0, "mark": "left"}, {"item": 1, "mark": "right"}])
	_line_check("only flags")
	# one gate + one flag
	_set_layout([A.duplicate(true), F1.duplicate(true)], [{"item": 0, "opening": 0, "flip": false}, {"item": 1, "mark": "left"}])
	_line_check("gate + flag")
	# 180 hairpin: two gates side by side, second flown back
	print("[edge] BEGIN hairpin")
	_set_layout([A.duplicate(true), _item("ZOG", c + Vector3(3.6, 0, 0), 180.0)], [{"item": 0, "opening": 0, "flip": false}, {"item": 1, "opening": 0, "flip": false}])
	_line_check("hairpin side by side")
	await _wait(0.3)
	await _shot("hairpin")
	# two gates in one spot, crossed at 90 degrees
	print("[edge] BEGIN cross")
	_set_layout([A.duplicate(true), _item("ZOG", c, 90.0)], [{"item": 0, "opening": 0, "flip": false}, {"item": 1, "opening": 0, "flip": false}])
	_line_check("two gates in one spot at 90")
	# back to back 0.3 m apart, flown the same way, + a far gate
	_set_layout([A.duplicate(true), _item("ZOG", c + Vector3(0, 0, -0.3), 0.0), B.duplicate(true)], [{"item": 0, "opening": 0, "flip": false}, {"item": 1, "opening": 0, "flip": false}, {"item": 2, "opening": 0, "flip": false}])
	_line_check("back to back 0.3 m")
	# dive gate flown upward (flipped)
	print("[edge] BEGIN dive up")
	_set_layout([_item("ZOD", c, 0.0), B.duplicate(true)], [{"item": 0, "opening": 0, "flip": true}, {"item": 1, "opening": 0, "flip": false}])
	_line_check("dive gate flown up")
	await _wait(0.3)
	await _shot("dive_up")
	# tilted to the limit
	_set_layout([_item("ZOG", c, 0.0, {"pitch": 75.0}), B.duplicate(true)], [{"item": 0, "opening": 0, "flip": false}, {"item": 1, "opening": 0, "flip": false}])
	_line_check("gate tilted 75 fwd")
	_set_layout([_item("ZOG", c, 0.0, {"pitch": -75.0}), B.duplicate(true)], [{"item": 0, "opening": 0, "flip": false}, {"item": 1, "opening": 0, "flip": false}])
	_line_check("gate tilted -75")
	# split-S into a gate that is directly followed by itself
	_set_layout([A.duplicate(true), B.duplicate(true)], [{"item": 0, "opening": 0, "flip": false, "split_s": true, "loop_over": true}, {"item": 1, "opening": 0, "flip": false, "split_s": true, "loop_over": true}])
	_line_check("split-S + power loop on both")
	# gate placed past the map edge with typed X/Z
	print("[edge] BEGIN map edge")
	_set_layout([A.duplicate(true), B.duplicate(true)], [{"item": 0, "opening": 0, "flip": false}, {"item": 1, "opening": 0, "flip": false}])
	var hi: Vector3 = tracks.call("map_max")
	editor.call("_set_place", 1, Vector2(hi.x + 500.0, hi.z + 500.0))
	var it1: Dictionary = ((editor.get("track") as Dictionary)["items"] as Array)[1]
	_log("  typed far outside: item 1 pos %s (map max %s) zone now %s spawn %s" % [str(it1["pos"]), str(hi), str((editor.get("track") as Dictionary).get("zone")), str((editor.get("track") as Dictionary).get("spawn"))])
	_line_check("gate at map corner")
	await _wait(0.3)
	await _shot("map_corner")


# ------------------------------------------------------------------ typed values through the real SpinBoxes
func _box(key: String) -> SpinBox:
	var sel_box: Node = editor.get("_sel_box")
	for sb: Node in sel_box.find_children("*", "SpinBox", true, false):
		if str(sb.get_meta("num_key", "")) == key:
			return sb as SpinBox
	return null


func _type_into(key: String, text: String) -> void:
	var sb: SpinBox = _box(key)
	if sb == null:
		_log("  no box %s" % key)
		return
	var le: LineEdit = sb.get_line_edit()
	le.grab_focus()
	le.text = text
	le.text_submitted.emit(text)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame


func _typed() -> void:
	_log("=== TYPED VALUES ===")
	await _new_track()
	var c: Vector3 = tracks.call("zone_center", "large")
	_set_layout([_item("ZOG", c, 0.0), _item("ZOG", c + Vector3(12, 0, -10), 90.0)], [{"item": 0, "opening": 0, "flip": false}, {"item": 1, "opening": 0, "flip": false}])
	for spec: Array in [["x", "NAN"], ["x", "INF"], ["z", "-INF"], ["x", "1e400"], ["x", "0.0/0.0"], ["tilt", "NAN"], ["turn", "NAN"], ["height", "NAN"], ["height", "INF"]]:
		editor.set("selected", 0)
		editor.set("_multi", [])
		editor.call("_refresh_selection")
		await get_tree().process_frame
		await _type_into(str(spec[0]), str(spec[1]))
		var it: Dictionary = ((editor.get("track") as Dictionary)["items"] as Array)[0]
		var p: Vector3 = _v(it.get("pos"))
		_log("  typed %s = %s -> pos %s yaw %s pitch %s finite %s" % [spec[0], spec[1], str(it.get("pos")), str(it.get("yaw")), str(it.get("pitch", "-")), str(p.is_finite() and is_finite(float(it.get("yaw", 0.0))) and is_finite(float(it.get("pitch", 0.0))))])
	_line_check("after typed values")
	var dyn: Dictionary = course.call("dynamic_track")
	_log("  dynamic_track: %s" % JSON.stringify((dyn["data"] as Dictionary)["gates"]).left(400))


# ------------------------------------------------------------------ shaping points of an automatic line across route edits
func _shape_report(tag: String) -> void:
	var t: Dictionary = editor.get("track")
	var route: Array = t["route"]
	var shape: Array = t.get("line_shape", []) if t.get("line_shape") is Array else []
	var parts: Array = []
	for sp: Variant in shape:
		var a: int = int((sp as Dictionary).get("after", -1))
		var what: String = "-"
		if a >= 0 and a < route.size():
			var e: Dictionary = route[a]
			what = "item%d%s" % [int(e.get("item", -1)), (":" + str(e["mark"])) if e.has("mark") else ""]
		else:
			what = "OUT OF RANGE"
		parts.append("%d>%s" % [a, what])
	_log("  SHAPE %s curve=%s: %s" % [tag, str(t.get("line_curve", false)), ", ".join(parts)])


func _stale_shape() -> void:
	_log("=== SHAPING POINTS (automatic line, built-in line_shape) ===")
	for id: String in ["builtin_dis_utt1_2022", "builtin_cdra_2024_25_qualifier"]:
		if bool(editor.get("visible")):
			editor.set("dirty", false)
			mod.call("close_editor", "", false)
			await _wait(0.3)
		mod.call("open_editor", false, id)
		await _wait(1.0)
		_log("-- %s" % id)
		var t: Dictionary = editor.get("track")
		_log("  route: %s" % str((t["route"] as Array).map(func(e: Dictionary) -> String: return "item%d%s" % [int(e.get("item", -1)), (":" + str(e["mark"])) if e.has("mark") else ""])))
		_shape_report("as opened")
		var base: Dictionary = _line_check("as opened")
		await _wait(0.3)
		await _shot(id + "_0_opened")
		var s0: String = _snap()
		# Order tab: drag the first flag turn (slot 2) to the end of the race order.
		var last: int = (t["route"] as Array).size() - 1
		print("[edge] BEGIN move_route ", id)
		editor.call("_move_route", 2, last)
		t = editor.get("track")
		_shape_report("after _move_route(2, %d)" % last)
		_line_check("after move_route")
		await _wait(0.3)
		await _shot(id + "_1_moved")
		var s1: String = _snap()
		editor.call("undo")
		_log("  undo restores: %s" % str(_snap() == s0))
		editor.call("redo")
		_log("  redo restores: %s" % str(_snap() == s1))
		editor.call("undo")
		# Delete the first gate (route slot 0): every later slot moves down one.
		editor.set("selected", int(((editor.get("track") as Dictionary)["route"] as Array)[0]["item"]))
		editor.set("_multi", [])
		print("[edge] BEGIN delete first gate ", id)
		editor.call("delete_selected")
		_shape_report("after deleting the first gate")
		_line_check("after delete first gate")
		await _wait(0.3)
		await _shot(id + "_2_deleted")
		editor.call("undo")
		_log("  undo after delete restores: %s" % str(_snap() == s0))
		_log("  base lap %.2f" % float(base["lap"]))


# ------------------------------------------------------------------ layout hash vs drawn line
func _layout_hash() -> void:
	_log("=== LAYOUT HASH ===")
	if bool(editor.get("visible")):
		editor.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(0.3)
	mod.call("open_editor", false, "builtin_multigp_io_2026_main_stage")
	await _wait(1.0)
	var t: Dictionary = editor.get("track")
	var h0: String = tracks.call("layout_hash", t)
	# Moving a shaping point of the line (documented as not part of the layout).
	t["line_shape"] = [{"after": 1, "pos": [0.0, 2.0, 0.0]}]
	var h1: String = tracks.call("layout_hash", t)
	t.erase("line_shape")
	# Bending the drawn curve's handle at a gate (also "the drawn racing line").
	t["line_curve"] = true
	((t["route"] as Array)[1] as Dictionary)["h_out"] = [0.0, 0.5, 3.0]
	var h2: String = tracks.call("layout_hash", t)
	((t["route"] as Array)[1] as Dictionary)["h_out"] = [0.0, 0.5, 4.0]
	var h3: String = tracks.call("layout_hash", t)
	_log("  hash as opened %s | +shaping point %s (same %s) | +gate handle %s (same %s) | handle lengthened %s (same %s)" % [h0.left(8), h1.left(8), str(h1 == h0), h2.left(8), str(h2 == h0), h3.left(8), str(h3 == h2)])
	(t["route"] as Array)[1].erase("h_out")
	t.erase("line_curve")


# ------------------------------------------------------------------ start pad after the first slot is moved
func _first_slot_pad() -> void:
	_log("=== FIRST SLOT MOVED, HAND-PLACED PAD ===")
	if bool(editor.get("visible")):
		editor.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(0.3)
	mod.call("open_editor", false, "builtin_multigp_io_2026_main_stage")
	await _wait(1.0)
	var t: Dictionary = editor.get("track")
	var sp0: Vector3 = _v((t["spawn"] as Dictionary)["pos"])
	var cps0: Array = course.call("checkpoints")
	_log("  spawn auto=%s at %s, first gate at %s (%.1f m)" % [str((t["spawn"] as Dictionary).get("auto")), str(sp0), str(cps0[0]["pos"]), sp0.distance_to(cps0[0]["pos"])])
	editor.call("_move_route", 0, 6)
	var cps1: Array = course.call("checkpoints")
	var sp1: Vector3 = _v(((editor.get("track") as Dictionary)["spawn"] as Dictionary)["pos"])
	_log("  after Order drag of slot 0 -> 6: spawn auto=%s at %s, new first gate at %s (%.1f m away)" % [str(((editor.get("track") as Dictionary)["spawn"] as Dictionary).get("auto")), str(sp1), str(cps1[0]["pos"]), sp1.distance_to(cps1[0]["pos"])])
	var g: Node3D = course.get("guide")
	var run: PackedVector3Array = g.get("run_points")
	_log("  run-up length %.1f m (%d pts)" % [float(g.get("run_up_length")), run.size()])
	await _wait(0.3)
	await _shot("first_slot_moved")
