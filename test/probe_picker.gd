extends Node
# The piece picker (owner 2026-12-23: type, size, colour and style selectors): shots in test/shots_picker, checks in log.txt.
# Works on an unsaved copy of a built-in track, never saves.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_picker/"
var Sets: Variant

var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0
var _bad: int = 0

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
		_bad += 1
	_log(("ok   " if ok else "FAIL ") + what)

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	_n += 1
	img.save_jpg(OUT + "%02d_%s.jpg" % [_n, label], 0.92)
	_log("shot %02d %s" % [_n, label])

func _tiles(editor: Control) -> int:
	var n: int = 0
	for c: Node in (editor.get("_palette_box") as Node).get_children():
		if c is GridContainer:
			n += c.get_child_count()
	return n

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
	await _wait(2.0)
	gs.call("set_paused", true)
	await _wait(0.8)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(0.8)
	Sets = load("res://racemod/sets.gd")
	var catalog: RefCounted = mod.get("catalog")
	var gates: Dictionary = catalog.get("gates")
	# Which set pieces are missing (all of them there after the 2026-12-23 rebuild).
	var missing: Array = []
	for c: Array in Sets.COLORS:
		for piece: String in Sets.PIECES:
			for st: int in ([1, 2] if Sets.STYLED.has(piece) else [1]):
				var id: String = Sets.make_id(str(c[0]), piece, st)
				if not gates.has(id):
					missing.append(id)
					if st == 2:                      # stand-in, to see the layout before the pieces are built
						var twin: Dictionary = (gates[Sets.make_id(str(c[0]), piece, 1)] as Dictionary).duplicate(true)
						twin["id"] = id
						gates[id] = twin
						(catalog.get("order") as Array).append(id)
	_check(missing.is_empty(), "every set piece is in the catalogue (%d missing %s)" % [missing.size(), str(missing.slice(0, 12))])
	var prefs: Dictionary = mod.get("tracks").get("prefs")
	var keep: Dictionary = {}
	for k: String in ["gate_color", "gate_style", "gate_swap"]:
		keep[k] = prefs.get(k)
	prefs["gate_color"] = "P"
	prefs["gate_style"] = 1
	prefs["gate_swap"] = false
	mod.call("open_editor", false, "builtin_multigp_io_2026_main_stage")
	await _wait(2.5)
	var editor: Control = mod.get("editor")
	var picker: RefCounted = editor.get("_picker")
	await _shot("all_5inch")
	_log("tiles in All: %d" % _tiles(editor))
	for t: String in ["gate", "stack", "flag", "pole", "round", "cube", "dive", "metal", "air"]:
		picker.set("type_filter", t)
		picker.set("size_filter", "")
		editor.call("_set_class_filter", "5inch")
		await _wait(0.5)
		await _shot("type_" + t)
		_log("tiles in %s: %d" % [t, _tiles(editor)])
	picker.set("type_filter", "metal")
	for k: String in ["box", "hub", "led", "truss", "panel", "pad"]:
		picker.set("size_filter", k)
		editor.call("_set_class_filter", "5inch")
		await _wait(0.4)
		_log("metal %s: %d tiles" % [k, _tiles(editor)])
		_check(_tiles(editor) > 0, "metal chip %s shows pieces" % k)
		if k in ["box", "led"]:
			await _shot("metal_" + k)
	picker.set("size_filter", "")
	picker.set("type_filter", "gate")
	for spec: Array in [["Y", 1, false], ["O", 2, false], ["C", 2, true]]:
		prefs["gate_color"] = spec[0]
		prefs["gate_style"] = spec[1]
		prefs["gate_swap"] = spec[2]
		editor.call("_set_class_filter", "5inch")
		await _wait(0.5)
		await _shot("gates_%s%d%s" % [spec[0], spec[1], "_swapped" if spec[2] else ""])
	picker.set("size_filter", "7x6")
	editor.call("_set_class_filter", "5inch")
	await _wait(0.4)
	await _shot("gates_7x6")
	picker.set("type_filter", "")
	picker.set("size_filter", "")
	prefs["gate_swap"] = false
	for cls: String in ["micro", "whoop", "diy", ""]:
		editor.call("_set_class_filter", cls)
		await _wait(0.4)
		await _shot("class_" + (cls if cls != "" else "all"))
		_log("tiles in class %s: %d" % [cls, _tiles(editor)])
	(editor.get("_search") as LineEdit).text = "flag red"
	editor.call("_set_class_filter", "5inch")
	await _wait(0.4)
	await _shot("search_flag_red")
	(editor.get("_search") as LineEdit).text = ""
	editor.call("_set_class_filter", "5inch")
	# Placed pieces: another colour, style and swap, one and several.
	var track: Dictionary = editor.get("track")
	var items: Array = track["items"]
	var picked: Array = []
	for i: int in items.size():
		if not Sets.parse(str(items[i]["gate"])).is_empty():
			picked.append(i)
	_log("set pieces on the track: %d of %d" % [picked.size(), items.size()])
	if not picked.is_empty():
		var first: int = picked[0]
		for i: int in picked:
			if str(Sets.parse(str(items[i]["gate"]))["piece"]) in ["G", "M"]:
				first = i
				break
		editor.set("selected", first)
		editor.call("_refresh_selection")
		var p: Array = items[first]["pos"]
		var gp: Vector3 = Vector3(p[0], p[1], p[2])
		(mod.get("overview") as Control).call("fly_to", gp + Vector3(6.0, 4.0, 7.0), gp + Vector3(0, 1.2, 0), 55.0, true)
		await _wait(1.0)
		await _shot("selected_gate")
		var was: String = str(items[first]["gate"])
		editor.call("restyle", [first], "Y")
		items = editor.get("track")["items"]
		_check(str(Sets.parse(str(items[first]["gate"]))["key"]) == "Y", "recolour %s -> %s" % [was, items[first]["gate"]])
		editor.call("restyle", [first], "", 2)
		_check(int(Sets.parse(str(items[first]["gate"]))["style"]) == 2, "second style -> %s" % items[first]["gate"])
		editor.call("undo")
		editor.call("undo")
		items = editor.get("track")["items"]
		_check(str(items[first]["gate"]) == was, "undo twice gives %s back" % was)
		var before: Array = items.map(func(d: Dictionary) -> String: return JSON.stringify([d["pos"], d["yaw"], d.get("on", -1)]))
		var route: String = JSON.stringify(editor.get("track")["route"])
		editor.call("restyle", picked, "O", 2)
		await _wait(1.0)
		items = editor.get("track")["items"]
		_check(items.map(func(d: Dictionary) -> String: return JSON.stringify([d["pos"], d["yaw"], d.get("on", -1)])) == before, "recolouring everything moves nothing")
		_check(JSON.stringify(editor.get("track")["route"]) == route, "the race order stays")
		await _shot("whole_track_orange_steps")
	# Building with the second style: stack, tower, plain.
	for spec: Array in [["ZPG2", "ZPM2", "ZPT2"], ["ZYG", "ZYM", "ZYT"], ["C02", "C02S", "ZPT"], ["ZCQ2", "ZCQM2", ""]]:
		_check(str(editor.call("_module_for", spec[0])) == spec[1], "%s stacks on %s (%s)" % [spec[0], spec[1], editor.call("_module_for", spec[0])])
		_check(str(editor.call("_plain_for", spec[1])) == spec[0], "%s on its own is %s (%s)" % [spec[1], spec[0], editor.call("_plain_for", spec[1])])
		if spec[2] != "":
			_check(str((editor.get("TOWER_OF") as Dictionary).get(spec[0])) == spec[2], "%s lifts to %s" % [spec[0], spec[2]])
			_check(str(editor.call("_normal_of", spec[2])) == spec[0], "%s down is %s" % [spec[2], spec[0]])
	_check(str(editor.call("_plain_for", "ZPTM2")) == "ZPT2", "tower module down to the tower gate: %s" % editor.call("_plain_for", "ZPTM2"))
	_check(str(editor.call("_plain_for", "ZPTM")) == "ZPT", "tower module down to the tower gate: %s" % editor.call("_plain_for", "ZPTM"))
	editor.set("dirty", false)
	for k: String in keep:
		if keep[k] == null:
			prefs.erase(k)
		else:
			prefs[k] = keep[k]
	mod.get("tracks").call("save_prefs")
	mod.call("close_editor", "", false)
	await _wait(1.0)
	_log("DONE, %d failed" % _bad)
	get_tree().quit()
