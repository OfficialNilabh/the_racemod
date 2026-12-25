extends Node
# Shipped-track protection probe (owner 2026-12-17): layout hashes, copies off the shipped series, times archived when a
# shipped track changes. Restores times.json / layouts.json afterwards.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_protect/"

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
	# 1. hashes stable, reload gives the same
	var ids: Array = []
	var before: Dictionary = {}
	for t: Dictionary in tr.all_tracks():
		before[str(t["id"])] = tr.layout_hash(t)
		if bool(t.get("builtin", false)):
			ids.append(str(t["id"]))
	tr.call("_load_builtin")
	var same: int = 0
	for t: Dictionary in tr.all_tracks():
		if before.get(str(t["id"])) == tr.layout_hash(t):
			same += 1
	_log("tracks %d builtin %d hashes stable after reload %d/%d" % [before.size(), ids.size(), same, before.size()])
	_log("layouts stamped at startup: %s" % str(tr.get("_layouts")))
	# 2. a copy is the player's
	var src: Dictionary = tr.get_track(ids[1])
	var cp: Dictionary = tr.edit_copy(src)
	_log("source '%s' series '%s' -> copy '%s' series '%s' based_on %s builtin %s" % [src["name"], tr.series_of(src), cp["name"], tr.series_of(cp), str(cp.get("based_on")), str(cp.get("builtin"))])
	var fake: Dictionary = cp.duplicate(true)
	fake["series"] = src.get("series", "")
	fake["builtin"] = false
	_log("file claiming series '%s' is shelved under '%s'" % [fake["series"], tr.series_of(fake)])
	# 3. update of a shipped track archives its times
	var x: String = ""
	for id: String in ids:
		if tr.records(id).is_empty() and not FileAccess.file_exists("user://racemod/data/ghosts/%s.ghost" % id):
			x = id
			break
	var times_bak: Dictionary = (tr.get("_times") as Dictionary).duplicate(true)
	var layouts_bak: Dictionary = (tr.get("_layouts") as Dictionary).duplicate(true)
	tr.add_record(x, 61234, 3)
	tr.add_record(x + "~mirror", 62234, 3)
	_log("record set on %s: %d / mirror %d, stamped %s" % [x, tr.records(x).size(), tr.records(x + "~mirror").size(), str(tr.get("_layouts").get(x))])
	tr.check_layouts()
	_log("unchanged layout: records kept %d" % tr.records(x).size())
	var t: Dictionary = tr.get_track(x)
	var item: Dictionary = t["items"][0]
	var keep_pos: Array = (item["pos"] as Array).duplicate()
	item["pos"] = [float(keep_pos[0]) + 1.0, keep_pos[1], keep_pos[2]]
	tr.check_layouts()
	var archived: Array = []
	for k: String in tr.get("_times"):
		if k.begins_with(x):
			archived.append(k)
	_log("after moving gate 0 by 1 m: records %d mirror %d, keys %s" % [tr.records(x).size(), tr.records(x + "~mirror").size(), str(archived)])
	t["items"][0]["pos"] = keep_pos
	tr.check_layouts()
	_log("gate moved back: records %d mirror %d (archive restored)" % [tr.records(x).size(), tr.records(x + "~mirror").size()])
	tr.set("_times", times_bak)
	tr.set("_layouts", layouts_bak)
	Game_write("user://racemod/data/times.json", times_bak)
	Game_write("user://racemod/data/layouts.json", layouts_bak)
	_log("restored")
	# 4. browser shot (series list)
	_log("series: %s" % str(tr.series_list()))
	_log("DONE")
	get_tree().quit()

func Game_write(path: String, data: Variant) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
