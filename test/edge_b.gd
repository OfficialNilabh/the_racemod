extends Node
# White-box edge cases, run B: typed NaN/INF one by one and where a NaN goes (draft, share code, file), malformed
# share codes, corrupted drafts, a draft of a place that does not exist, bad clipboard / piece files.
# In-memory edit copies only; never saves. Every file it makes under user://racemod is removed again and the root
# files (prefs, times, layouts, clipboard) are put back byte for byte. Log: test/edge/b_log.txt

var OUT: String = "D:/ClaudeProjects/zone-racemod/test/edge/"
var _lines: PackedStringArray = PackedStringArray()
var mod: Node
var editor: Control
var course: Node3D
var tracks: RefCounted
var _root_backup: Dictionary = {}
var _before_tracks: PackedStringArray = PackedStringArray()
var _before_drafts: PackedStringArray = PackedStringArray()
var _before_pieces: PackedStringArray = PackedStringArray()
var _had_drafts_dir: bool = false
var _had_pieces_dir: bool = false
var _had_ai_lines: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()


func _log(text: String) -> void:
	_lines.append(text)
	print("[edge] ", text)
	var f: FileAccess = FileAccess.open(OUT + "b_log.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _backup() -> void:
	for f: String in DirAccess.get_files_at("user://racemod/"):
		_root_backup["user://racemod/" + f] = FileAccess.get_file_as_bytes("user://racemod/" + f)
	_before_tracks = DirAccess.get_files_at("user://racemod/My Tracks")
	_had_drafts_dir = DirAccess.dir_exists_absolute("user://racemod/data/drafts")
	if _had_drafts_dir:
		_before_drafts = DirAccess.get_files_at("user://racemod/data/drafts")
	_had_pieces_dir = DirAccess.dir_exists_absolute("user://racemod/data/pieces")
	if _had_pieces_dir:
		_before_pieces = DirAccess.get_files_at("user://racemod/data/pieces")
	_had_ai_lines = DirAccess.dir_exists_absolute("user://racemod/data/ai_lines")


func _rm(path: String) -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _restore_files() -> void:
	var n: int = 0
	for f: String in DirAccess.get_files_at("user://racemod/My Tracks"):
		if not _before_tracks.has(f):
			_rm("user://racemod/My Tracks/" + f)
			n += 1
	for f: String in DirAccess.get_files_at("user://racemod/"):
		if not _root_backup.has("user://racemod/" + f):
			_rm("user://racemod/" + f)
	for p: String in _root_backup:
		var cur: PackedByteArray = FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else PackedByteArray()
		if cur != (_root_backup[p] as PackedByteArray):
			var fa: FileAccess = FileAccess.open(p, FileAccess.WRITE)
			fa.store_buffer(_root_backup[p])
			fa.close()
			_log("  put back " + p)
	if DirAccess.dir_exists_absolute("user://racemod/data/drafts"):
		for f: String in DirAccess.get_files_at("user://racemod/data/drafts"):
			if not _before_drafts.has(f):
				_rm("user://racemod/data/drafts/" + f)
		if not _had_drafts_dir:
			_rm("user://racemod/data/drafts")
	if DirAccess.dir_exists_absolute("user://racemod/data/pieces"):
		for f: String in DirAccess.get_files_at("user://racemod/data/pieces"):
			if not _before_pieces.has(f):
				_rm("user://racemod/data/pieces/" + f)
		if not _had_pieces_dir:
			_rm("user://racemod/data/pieces")
	if not _had_ai_lines and DirAccess.dir_exists_absolute("user://racemod/data/ai_lines"):
		for f: String in DirAccess.get_files_at("user://racemod/data/ai_lines"):
			_rm("user://racemod/data/ai_lines/" + f)
		_rm("user://racemod/data/ai_lines")
	if DirAccess.dir_exists_absolute("user://racemod/edge_tmp"):
		for f: String in DirAccess.get_files_at("user://racemod/edge_tmp"):
			_rm("user://racemod/edge_tmp/" + f)
		_rm("user://racemod/edge_tmp")
	tracks.call("scan_user")
	_log("restore: %d new track files removed; root files, drafts, pieces put back" % n)


static func _v(a: Variant) -> Vector3:
	if a is Array and (a as Array).size() >= 3 and a[0] != null and a[1] != null and a[2] != null:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3(NAN, NAN, NAN)


func _line_state(tag: String) -> void:
	var g: Variant = course.get("guide")
	var loop: PackedVector3Array = (g as Node3D).get("loop_points")
	var nan: int = 0
	for p: Vector3 in loop:
		if not p.is_finite():
			nan += 1
	var cps: Variant = course.call("checkpoints")
	_log("  LINE %s: pts %d nan %d lap %s checkpoints %s" % [tag, loop.size(), nan, str((g as Node3D).get("lap_length")), str(cps.size()) if cps is Array else ("ERROR " + str(cps))])


func _close_editor() -> void:
	if bool(editor.get("visible")):
		editor.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(0.3)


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
	tracks = mod.get("tracks")
	course = mod.get("course")
	_backup()
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	gs.call("set_paused", true)
	await _wait(1.0)
	pause.call("open_page", "Racing")
	await _wait(1.0)
	(mod.get("page") as Control).call("close_drawer")
	editor = mod.get("editor")
	await _typed_one_by_one()
	await _share_codes()
	await _drafts()
	await _clipboard()
	await _close_editor()
	_restore_files()
	_log("DONE")
	get_tree().quit()


func _item(gid: String, at: Vector3, yaw: float) -> Dictionary:
	return {"gate": gid, "pos": [at.x, float(course.call("ground_at", at)), at.z], "yaw": yaw, "on": -1}


func _fresh_two() -> void:
	await _close_editor()
	mod.call("select_zone", "large")
	mod.call("open_editor", true, "", "large", "5inch")
	await _wait(0.6)
	var t: Dictionary = editor.get("track")
	(t["items"] as Array).append(_item("ZOG", Vector3.ZERO, 0.0))
	(t["items"] as Array).append(_item("ZOG", Vector3(12, 0, -10), 90.0))
	(t["route"] as Array).append({"item": 0, "opening": 0, "flip": false})
	(t["route"] as Array).append({"item": 1, "opening": 0, "flip": false})
	editor.call("_after_edit", true)


func _type_into(key: String, text: String) -> bool:
	editor.set("selected", 0)
	editor.set("_multi", [])
	editor.call("_refresh_selection")
	await get_tree().process_frame
	var sel_box: Node = editor.get("_sel_box")
	for sb: Node in sel_box.find_children("*", "SpinBox", true, false):
		if str(sb.get_meta("num_key", "")) == key:
			var le: LineEdit = (sb as SpinBox).get_line_edit()
			le.grab_focus()
			le.text = text
			le.text_submitted.emit(text)
			for k: int in 3:
				await get_tree().process_frame
			return true
	return false


# ------------------------------------------------------------------ typed values, each on a fresh gate
func _typed_one_by_one() -> void:
	_log("=== TYPED VALUES (fresh gate each) ===")
	for spec: Array in [["x", "NAN"], ["x", "INF"], ["x", "-INF"], ["x", "1e400"], ["z", "0.0/0.0"], ["tilt", "NAN"], ["tilt", "INF"], ["turn", "NAN"], ["turn", "INF"]]:
		await _fresh_two()
		var ok: bool = await _type_into(str(spec[0]), str(spec[1]))
		var it: Dictionary = ((editor.get("track") as Dictionary)["items"] as Array)[0]
		var p: Vector3 = _v(it.get("pos"))
		var finite: bool = p.is_finite() and is_finite(float(it.get("yaw", 0.0))) and is_finite(float(it.get("pitch", 0.0)))
		_log("  %s typed '%s' (box found %s) -> pos %s yaw %s pitch %s  %s" % [spec[0], spec[1], str(ok), str(it.get("pos")), str(it.get("yaw")), str(it.get("pitch", "-")), "OK" if finite else "NOT FINITE"])
	# Where a NaN position goes: undo, the autosave draft, the share code / saved file.
	await _fresh_two()
	await _type_into("x", "NAN")
	var t: Dictionary = editor.get("track")
	_line_state("NaN gate")
	editor.call("undo")
	_log("  undo after NaN: pos %s" % str(((editor.get("track") as Dictionary)["items"] as Array)[0].get("pos")))
	editor.call("redo")
	t = editor.get("track")
	editor.set("_autosave_wait", 0.0)
	editor.call("_autosave_tick", 1.0)
	var dpath: String = str(editor.call("_draft_path"))
	var dtext: String = FileAccess.get_file_as_string(dpath)
	var at: int = dtext.find("\"pos\"")
	_log("  autosave draft %s: first pos in file: %s" % [dpath, dtext.substr(at, 60).replace("\n", " ").replace("\t", "")])
	var dcopy: String = "user://racemod/data/drafts/edge_nan_copy.json"
	var fa: FileAccess = FileAccess.open(dcopy, FileAccess.WRITE)
	fa.store_string(dtext.replace(str(t.get("id")), "edge_nan_copy"))
	fa.close()
	var code: Variant = tracks.call("share_code", t)
	_log("  share code of the NaN track: %d chars" % str(code).length())
	await _close_editor()
	print("[edge] BEGIN import NaN code")
	var id: Variant = tracks.call("import_code", str(code))
	_log("  import of that code -> id '%s'" % str(id))
	if str(id) != "":
		var tr: Variant = tracks.call("get_track", str(id))
		_log("  imported item 0: %s" % str(((tr as Dictionary)["items"] as Array)[0]))
		print("[edge] BEGIN select NaN-imported track")
		mod.call("select_track", str(id))
		await _wait(0.3)
		_line_state("NaN-imported track shown in the menu")
	print("[edge] BEGIN open draft with NaN")
	mod.call("open_draft", dcopy)
	await _wait(0.6)
	var dt: Dictionary = editor.get("track")
	_log("  open_draft(NaN draft): editor visible %s, item 0 %s" % [str(editor.get("visible")), str((dt.get("items", []) as Array)[0] if not (dt.get("items", []) as Array).is_empty() else "-")])
	_line_state("NaN draft opened")
	await _close_editor()
	_rm(dcopy)


# ------------------------------------------------------------------ share codes
func _code(form: Variant) -> String:
	var raw: PackedByteArray = JSON.stringify(form).to_utf8_buffer()
	var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	var head: PackedByteArray = PackedByteArray()
	head.resize(4)
	head.encode_u32(0, raw.size())
	return "ZRT1." + Marshalls.raw_to_base64(head + packed)


func _try(label: String, code: String) -> String:
	var n0: int = DirAccess.get_files_at("user://racemod/My Tracks").size()
	print("[edge] BEGIN import ", label)
	var id: Variant = tracks.call("import_code", code)
	var n1: int = DirAccess.get_files_at("user://racemod/My Tracks").size()
	_log("  [%s] import -> %s ; files in tracks folder %d -> %d%s" % [label, "'" + str(id) + "'" if id is String else "ERROR(" + str(id) + ")", n0, n1, "  LEFT A FILE BEHIND" if n1 > n0 and str(id) == "" else ""])
	return str(id) if id is String else ""


func _exercise(label: String, id: String) -> void:
	if id == "":
		return
	print("[edge] BEGIN select ", label)
	mod.call("select_track", id)
	await _wait(0.3)
	_line_state(label + " shown in menu")
	var dyn: Variant = course.call("dynamic_track")
	if dyn is Dictionary:
		_log("  dynamic_track gates: %s" % JSON.stringify(((dyn as Dictionary)["data"] as Dictionary)["gates"]).left(300))
	else:
		_log("  dynamic_track ERROR %s" % str(dyn))
	print("[edge] BEGIN edit ", label)
	mod.call("open_editor", false, id)
	await _wait(0.5)
	_line_state(label + " in editor")
	await _close_editor()


func _share_codes() -> void:
	_log("=== SHARE CODES ===")
	await _close_editor()
	mod.call("open_editor", false, "builtin_dis_utt1_2022")
	await _wait(0.8)
	var t: Dictionary = (editor.get("track") as Dictionary).duplicate(true)
	var code: String = str(tracks.call("share_code", t))
	await _close_editor()
	# Round trip.
	var id0: String = _try("valid", code)
	if id0 != "":
		var back: Dictionary = tracks.call("get_track", id0)
		var worst: float = 0.0
		for i: int in (t["items"] as Array).size():
			worst = maxf(worst, _v(t["items"][i]["pos"]).distance_to(_v(back["items"][i]["pos"])))
		var same_route: bool = JSON.stringify(t["route"]) == JSON.stringify(back["route"])
		var same_shape: bool = JSON.stringify(t.get("line_shape")) == JSON.stringify(back.get("line_shape"))
		_log("  round trip: worst item shift %.4f m, route identical %s, line_shape identical %s, layout hash same %s" % [worst, str(same_route), str(same_shape), str(tracks.call("layout_hash", t) == tracks.call("layout_hash", back))])
		tracks.call("delete_user_track", id0)
	# Transport damage.
	_try("truncated", code.left(code.length() / 2))
	_try("not base64", "ZRT1.@@@@!!!!")
	_try("prefix only", "ZRT1.")
	var raw_bytes: PackedByteArray = Marshalls.base64_to_raw(code.substr(5))
	raw_bytes.encode_u32(0, 16 * 1024 * 1024)
	_try("size header 16 MB", "ZRT1." + Marshalls.raw_to_base64(raw_bytes))
	raw_bytes.encode_u32(0, 10)
	_try("size header too small", "ZRT1." + Marshalls.raw_to_base64(raw_bytes))
	_try("json array", _code([1, 2, 3]))
	# Hand-made payloads in the file form.
	var form: Dictionary = tracks.call("_file_form", t)
	form.erase("id")
	var cases: Array = []
	var f1: Dictionary = form.duplicate(true)
	f1["items"][0]["yaw"] = {"a": 1}
	cases.append(["yaw is an object", f1])
	var f2: Dictionary = form.duplicate(true)
	f2["items"][0]["pos"] = [null, null, null]
	cases.append(["pos nulls", f2])
	var f3: Dictionary = form.duplicate(true)
	f3["route"][0]["plane"] = {"center": [0, 0.9, 0], "normal": [0, 0, -1], "up": [0, 1, 0], "size": [2]}
	cases.append(["plane size one number", f3])
	var f4: Dictionary = form.duplicate(true)
	f4["route"][0]["plane"] = {"center": [0, 0.9, 0], "normal": [0, 0, 0], "up": [0, 0, 0], "size": [2, 2]}
	cases.append(["plane normal zero", f4])
	var f5: Dictionary = form.duplicate(true)
	f5["route"][0]["item"] = [1]
	cases.append(["route item is an array", f5])
	var f6: Dictionary = form.duplicate(true)
	f6["items"][0]["pos"] = [1e308, 1e308, 1e308]
	cases.append(["pos 1e308", f6])
	var f7: Dictionary = form.duplicate(true)
	f7["line_curve"] = true
	f7["route"][0]["h_in"] = [-1e308, -1e308, -1e308]
	f7["route"][0]["h_out"] = [1e308, 1e308, 1e308]
	cases.append(["curve handles 1e308", f7])
	var f8: Dictionary = form.duplicate(true)
	f8["items"][0]["on"] = 0
	f8["items"][1]["on"] = 2
	f8["items"][2]["on"] = 1
	cases.append(["self + cyclic on", f8])
	var f9: Dictionary = form.duplicate(true)
	f9["items"][0]["pitch"] = "abc"
	f9["items"][1]["lift"] = 1e9
	cases.append(["pitch text, lift 1e9", f9])
	var f10: Dictionary = form.duplicate(true)
	f10["route"][0]["opening"] = -5
	f10["route"][1]["opening"] = 99
	cases.append(["opening -5 / 99", f10])
	var f11: Dictionary = form.duplicate(true)
	f11["items"][0]["gate"] = "NOPE"
	f11["route"].append({"item": 99, "opening": 0})
	cases.append(["unknown gate + route item 99", f11])
	for cs: Array in cases:
		var label: String = str(cs[0])
		var id: String = _try(label, _code(cs[1]))
		if id != "":
			var tr: Dictionary = tracks.call("get_track", id)
			_log("    kept items[0..2]: %s" % str((tr["items"] as Array).slice(0, 3).map(func(x: Dictionary) -> String: return "%s pos %s on %s" % [str(x.get("gate")), str(x.get("pos")), str(x.get("on"))])))
			await _exercise(label, id)
			tracks.call("delete_user_track", id)
	_log("  tracks folder now %d files (was %d)" % [DirAccess.get_files_at("user://racemod/My Tracks").size(), _before_tracks.size()])
	for f: String in DirAccess.get_files_at("user://racemod/My Tracks"):
		if not _before_tracks.has(f):
			_log("    leftover file: %s" % f)


# ------------------------------------------------------------------ drafts
func _write(path: String, data: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var fa: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	fa.store_string(JSON.stringify(data))
	fa.close()


func _drafts() -> void:
	_log("=== DRAFTS ===")
	await _close_editor()
	var good_item: Dictionary = _item("ZOG", Vector3.ZERO, 0.0)
	var b1: String = "user://racemod/data/drafts/edge_bad_items.json"
	_write(b1, {"name": "edge bad", "at": 1, "track": {"id": "edge_bad_items", "name": "edge bad", "zone": "large", "items": ["x", 5, good_item], "route": [{"item": 99, "opening": 0}, {"item": 2, "opening": 0}], "spawn": {"pos": [0, 0, 0], "yaw": 0, "auto": true}}})
	print("[edge] BEGIN open_draft bad items")
	mod.call("open_draft", b1)
	await _wait(0.5)
	_log("  bad-items draft: editor visible %s, items %s" % [str(editor.get("visible")), str((editor.get("track") as Dictionary).get("items"))])
	await _close_editor()
	_rm(b1)
	var b2: String = "user://racemod/data/drafts/edge_gone_zone.json"
	_write(b2, {"name": "edge gone", "at": 2, "track": {"id": "edge_gone_zone", "name": "edge gone", "zone": "atlantis", "laps": 3, "items": [good_item, _item("ZOG", Vector3(12, 0, -10), 90.0)], "route": [{"item": 0, "opening": 0, "flip": false}, {"item": 1, "opening": 0, "flip": false}], "spawn": {"pos": [0, 0, 5], "yaw": 0, "auto": false}}})
	print("[edge] BEGIN open_draft gone zone")
	mod.call("open_draft", b2)
	await _wait(0.5)
	var t: Dictionary = editor.get("track")
	_log("  gone-zone draft: editor visible %s, zone '%s', class %s" % [str(editor.get("visible")), str(t.get("zone")), str(t.get("class"))])
	_line_state("gone-zone draft")
	# What Save would write and read back (written to a scratch folder, not the tracks folder).
	var form: Dictionary = tracks.call("_file_form", t)
	_log("  file form item 0 pos %s (world pos %s)" % [str(form["items"][0]["pos"]), str(t["items"][0]["pos"])])
	_write("user://racemod/edge_tmp/gone.json", form)
	var back: Variant = tracks.call("_read", "user://racemod/edge_tmp/gone.json")
	_log("  _read of that file: %s" % ("EMPTY - the saved track would not load" if back is Dictionary and (back as Dictionary).is_empty() else str(back).left(120)))
	await _close_editor()
	_rm(b2)
	# A draft whose route points past the items.
	var b3: String = "user://racemod/data/drafts/edge_bad_route.json"
	_write(b3, {"name": "edge route", "at": 3, "track": {"id": "edge_bad_route", "name": "edge route", "zone": "large", "items": [good_item], "route": [{"item": 0, "opening": 0}, {"item": 7, "mark": "left"}, {"item": -3, "opening": 0}], "line_shape": [{"after": 50, "pos": [0, 1, 0]}], "spawn": {"pos": [0, 0, 5], "yaw": 0, "auto": true}}})
	print("[edge] BEGIN open_draft bad route")
	mod.call("open_draft", b3)
	await _wait(0.5)
	_line_state("bad-route draft")
	editor.set("selected", 0)
	editor.call("_refresh_selection")
	print("[edge] BEGIN reverse bad route")
	editor.call("_reverse_route")
	editor.call("_move_route", 1, 2)
	_log("  bad-route draft after reverse/move: route %s" % str((editor.get("track") as Dictionary).get("route")))
	await _close_editor()
	_rm(b3)


# ------------------------------------------------------------------ clipboard and pieces
func _clipboard() -> void:
	_log("=== CLIPBOARD / PIECES ===")
	await _fresh_two()
	_write("user://racemod/data/clipboard.json", {"items": [1, "x"]})
	editor.set("_clip", {})
	print("[edge] BEGIN paste bad clipboard")
	editor.call("paste_clip")
	_log("  bad clipboard pasted: items now %d" % ((editor.get("track") as Dictionary)["items"] as Array).size())
	editor.call("_cancel_drag")
	_write("user://racemod/data/clipboard.json", {"items": [{"gate": "ZOG", "pos": [0, 0, 0], "on": 0, "beside": 0}, {"gate": "ZOG", "pos": [0, 2.5, 0], "on": 0}, {"gate": "ZOG", "pos": "far", "yaw": "x"}]})
	editor.set("_clip", {})
	print("[edge] BEGIN paste self-on clipboard")
	editor.call("paste_clip")
	_log("  self-on clipboard pasted: items now %d: %s" % [((editor.get("track") as Dictionary)["items"] as Array).size(), str(((editor.get("track") as Dictionary)["items"] as Array).slice(2))])
	editor.call("_cancel_drag")
	_write("user://racemod/data/pieces/edge_piece.json", {"name": "edge piece", "items": "nope"})
	print("[edge] BEGIN pieces list")
	var pcs: Variant = editor.call("_pieces")
	_log("  _pieces() with a piece whose items is a string: %s" % (str((pcs as Array).size()) + " pieces" if pcs is Array else "ERROR"))
	_write("user://racemod/data/pieces/edge_piece.json", {"name": "edge piece", "items": [{"gate": "ZOG"}, 3]})
	editor.call("_set_class_filter", "fav")
	await get_tree().process_frame
	print("[edge] BEGIN place bad piece")
	var piece: Variant = Game_read("user://racemod/data/pieces/edge_piece.json")
	editor.call("_place_group", piece, "edge piece")
	_log("  bad piece placed: items now %d" % ((editor.get("track") as Dictionary)["items"] as Array).size())
	editor.call("_cancel_drag")
	_rm("user://racemod/data/pieces/edge_piece.json")


func Game_read(path: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(path))
