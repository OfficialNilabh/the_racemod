extends Node
# White-box edge cases, run C. One focused case per run, picked by the user argument:
#   nan      type NAN into the X box of a gate, let it render a few seconds, discard, quit (does the game exit cleanly?)
#   control  the same with "5" typed in
#   hang     a track from a share code whose gate stands "on" itself, opened for editing, Mirror pressed on that gate
# In-memory only; a share-code import is deleted before Mirror is pressed. Log: test/edge/c_<mode>_log.txt

var OUT: String = "D:/ClaudeProjects/zone-racemod/test/edge/"
var MODE: String = "nan"
var _lines: PackedStringArray = PackedStringArray()
var mod: Node
var editor: Control
var course: Node3D
var tracks: RefCounted


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if not args.is_empty():
		MODE = args[0]
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()


func _log(text: String) -> void:
	_lines.append(text)
	print("[edge] ", text)
	var f: FileAccess = FileAccess.open(OUT + "c_%s_log.txt" % MODE, FileAccess.WRITE)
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
	img.save_jpg(OUT + "c_%s_%s.jpg" % [MODE, label], 0.85)
	_log("shot c_%s_%s.jpg" % [MODE, label])


func _run() -> void:
	_log("mode " + MODE)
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
	await _wait(2.0)
	tracks = mod.get("tracks")
	course = mod.get("course")
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	gs.call("set_paused", true)
	await _wait(1.0)
	pause.call("open_page", "Racing")
	await _wait(1.0)
	(mod.get("page") as Control).call("close_drawer")
	editor = mod.get("editor")
	if MODE == "hang":
		await _hang()
	elif MODE == "misc":
		await _figure8()
		await _structure_arrows()
		editor.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(0.5)
	else:
		await _typed(MODE == "nan")
	_log("DONE, quitting")
	get_tree().quit()


func _item(gid: String, at: Vector3, yaw: float) -> Dictionary:
	return {"gate": gid, "pos": [at.x, float(course.call("ground_at", at)), at.z], "yaw": yaw, "on": -1}


func _typed(nan: bool) -> void:
	mod.call("open_editor", true, "", "large", "5inch")
	await _wait(0.8)
	var t: Dictionary = editor.get("track")
	(t["items"] as Array).append(_item("ZOG", Vector3.ZERO, 0.0))
	(t["items"] as Array).append(_item("ZOG", Vector3(12, 0, -10), 90.0))
	(t["route"] as Array).append({"item": 0, "opening": 0, "flip": false})
	(t["route"] as Array).append({"item": 1, "opening": 0, "flip": false})
	editor.call("_after_edit", true)
	editor.set("selected", 0)
	editor.call("_refresh_selection")
	await get_tree().process_frame
	var text: String = "NAN" if nan else "5"
	for sb: Node in (editor.get("_sel_box") as Node).find_children("*", "SpinBox", true, false):
		if str(sb.get_meta("num_key", "")) == "x":
			var le: LineEdit = (sb as SpinBox).get_line_edit()
			le.grab_focus()
			le.text = text
			le.text_submitted.emit(text)
	for k: int in 3:
		await get_tree().process_frame
	_log("typed %s: item 0 pos %s" % [text, str(t["items"][0]["pos"])])
	editor.call("focus_selected")
	await _wait(3.0)
	await _shot("after_typing")
	# The item's collider and the physics space with it.
	var node: Variant = course.call("item_node", 0)
	if node is Node3D:
		_log("item 0 node global position %s" % str((node as Node3D).global_position))
	editor.set("dirty", false)
	mod.call("close_editor", "", false)
	await _wait(2.0)
	_log("editor closed (discarded)")


func _per_slot() -> String:
	var t: Dictionary = editor.get("track")
	var counts: Dictionary = {}
	for sp: Variant in (t.get("line_shape", []) if t.get("line_shape") is Array else []):
		var a: int = int((sp as Dictionary).get("after", -1))
		counts[a] = int(counts.get(a, 0)) + 1
	return "%d points, per slot %s" % [(t.get("line_shape", []) as Array).size() if t.get("line_shape") is Array else 0, str(counts)]


# A drawn line on a lap that flies the same two gates twice (A B A B): an edit away from the route re-lays it.
func _figure8() -> void:
	mod.call("open_editor", true, "", "large", "5inch")
	await _wait(0.8)
	var t: Dictionary = editor.get("track")
	(t["items"] as Array).append(_item("ZOG", Vector3(0, 0, 0), 0.0))
	(t["items"] as Array).append(_item("ZOG", Vector3(14, 0, -12), 180.0))
	(t["items"] as Array).append(_item("ZOG", Vector3(-20, 0, 20), 0.0))
	for k: int in 2:
		(t["route"] as Array).append({"item": 0, "opening": 0, "flip": false})
		(t["route"] as Array).append({"item": 1, "opening": 0, "flip": false})
	editor.call("_after_edit", true)
	editor.call("_curve_ensure")
	_log("A B A B, drawn curve on (%s): %s" % [str(t.get("line_curve", false)), _per_slot()])
	var g: Node3D = course.get("guide")
	_log("  lap %.2f" % float(g.get("lap_length")))
	await _shot("fig8_0_drawn")
	# Move the third gate, which is not in the race order, 5 m.
	var p: Array = t["items"][2]["pos"]
	editor.call("_set_place", 2, Vector2(float(p[0]) + 5.0, float(p[2])))
	_log("after moving the unflown gate 5 m: %s  lap %.2f" % [_per_slot(), float(g.get("lap_length"))])
	editor.call("_set_place", 2, Vector2(float(p[0]) + 10.0, float(p[2])))
	_log("after moving it again: %s  lap %.2f" % [_per_slot(), float(g.get("lap_length"))])
	await _shot("fig8_1_after_moves")
	editor.call("undo")
	editor.call("undo")
	_log("after 2x undo: %s  lap %.2f" % [_per_slot(), float(g.get("lap_length"))])
	editor.set("dirty", false)
	mod.call("close_editor", "", false)
	await _wait(0.4)


# The race order's arrow buttons next to a structure's fixed passes.
func _structure_arrows() -> void:
	mod.call("open_editor", false, "builtin_racegow_2025_s5t1")
	await _wait(1.0)
	var t: Dictionary = editor.get("track")
	var route: Array = t["route"]
	var before: String = JSON.stringify(route.map(func(e: Dictionary) -> Variant: return e.get("plane", {}).get("center") if e.get("plane") is Dictionary else "gate"))
	_log("racegow route: %d passes, plane centres %s" % [route.size(), before])
	# A plain gate added to it and to the race order (the Add to race order button).
	var c: Vector3 = tracks.call("zone_center", str(t.get("zone")))
	(t["items"] as Array).append(_item("ZOG", c + Vector3(3, 0, 3), 0.0))
	editor.call("_after_edit", true)
	editor.set("selected", (t["items"] as Array).size() - 1)
	editor.call("_add_pass")
	route = t["route"]
	var last: int = route.size() - 1
	editor.call("_move_route", last, last - 1)
	_log("Order drag of the gate onto a structure pass: route[%d] still the gate: %s" % [last, str(not (route[last] as Dictionary).has("plane"))])
	editor.call("_shift_route", last, -1)
	route = t["route"]
	_log("Earlier arrow on the gate: route[%d] is now %s, route[%d] is %s" % [last - 1, "the gate" if not (route[last - 1] as Dictionary).has("plane") else "a structure pass", last, "a structure pass" if (route[last] as Dictionary).has("plane") else "the gate"])
	editor.call("_shift_route", last - 1, -1)
	editor.call("_shift_route", last - 2, -1)
	route = t["route"]
	var after: String = JSON.stringify(route.map(func(e: Dictionary) -> Variant: return e.get("plane", {}).get("center") if e.get("plane") is Dictionary else "gate"))
	_log("after 3 Earlier presses: %s" % after)


func _code(form: Variant) -> String:
	var raw: PackedByteArray = JSON.stringify(form).to_utf8_buffer()
	var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	var head: PackedByteArray = PackedByteArray()
	head.resize(4)
	head.encode_u32(0, raw.size())
	return "ZRT1." + Marshalls.raw_to_base64(head + packed)


func _hang() -> void:
	# The player's tracks folder as it is (the import below is deleted again before anything else).
	var before: PackedStringArray = DirAccess.get_files_at("user://racemod/My Tracks")
	var form: Dictionary = {"version": 2, "name": "edge self-on", "zone": "large", "laps": 3,
		"items": [{"gate": "ZOG", "pos": [0.0, 0.0, 0.0], "yaw": 0.0, "on": 0}, {"gate": "ZOG", "pos": [12.0, 0.0, -10.0], "yaw": 90.0, "on": -1}],
		"route": [{"item": 0, "opening": 0, "flip": false}, {"item": 1, "opening": 0, "flip": false}],
		"spawn": {"pos": [0.0, 0.3, 7.0], "yaw": 0.0, "auto": true}}
	var id: Variant = tracks.call("import_code", _code(form))
	_log("imported share code -> '%s'" % str(id))
	if not (id is String) or str(id) == "":
		return
	var tr: Dictionary = tracks.call("get_track", str(id))
	_log("library copy item 0: %s" % str(tr["items"][0]))
	mod.call("open_editor", false, str(id))
	await _wait(1.0)
	tracks.call("delete_user_track", str(id))
	for f: String in DirAccess.get_files_at("user://racemod/My Tracks"):
		if not before.has(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://racemod/My Tracks/" + f))
	_log("import deleted again; tracks folder %d files (was %d)" % [DirAccess.get_files_at("user://racemod/My Tracks").size(), before.size()])
	var t: Dictionary = editor.get("track")
	_log("edit copy item 0: %s" % str(t["items"][0]))
	editor.set("selected", 0)
	editor.set("_multi", [])
	editor.call("_refresh_selection")
	await _wait(0.5)
	await _shot("before_mirror")
	_log("calling mirror_selection('x', false) on item 0 ...")
	await _wait(0.2)
	editor.call("mirror_selection", "x", false)
	_log("mirror_selection RETURNED")
	editor.set("dirty", false)
	mod.call("close_editor", "", false)
