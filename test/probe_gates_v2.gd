extends Node
# Pictures of the rebuilt gates in the game, on the race map (2026-12-23): rows of pieces on an unsaved track, nothing is
# saved. Shots in test/shots_gates_v2, the owner's files in user://racemod are put back as they were.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_gates_v2/"
const ROWS: Array = [
	["box1", ["C24a", "C22a", "C24b", "C24d", "C22b", "C22c"], 5.6], ["box2", ["C22d", "C22e", "C22f", "C22g", "C22i", "C22h"], 4.6],
	["box3", ["C22j", "C24e", "C22k", "C22l", "C31e", "C31f"], 5.8], ["light1", ["C34a", "C34b", "C34c", "C34d"], 5.0], ["drl", ["C34e"], 11.0],
	["light2", ["C32a", "C32b", "C32c", "C32f", "C32e", "C32d"], 4.4], ["light3", ["C31a", "C31b", "C31c", "C31d", "C28d", "C29b"], 4.4],
	["truss1", ["C24c", "C28a", "C28b", "C28c", "C33a"], 5.6], ["truss2", ["C33b", "C33c", "C33d", "C33e", "C25b"], 6.2],
	["sets1", ["ZPS", "C02", "ZYG", "ZOG", "ZCG", "ZNG", "ZLG", "ZRG"], 3.3], ["sets2", ["ZPS2", "ZPG2", "ZYG2", "ZOG2", "ZCG2", "ZNG2", "ZLG2", "ZRG2"], 3.3], ["mixed", ["C04b", "C16", "C21b", "ZPM2", "C15", "ZYT2"], 5.4],
	["flags", ["ZPX", "ZOX", "ZYX", "ZCX", "ZPXT", "ZOXT", "ZYFT", "C13f", "C13g", "C13e"], 1.9],
	["flags2", ["ZPXI", "ZCXI", "ZWXI", "ZKX", "ZLX", "ZNXI", "ZRX", "ZYXI"], 1.5], ["flags3", ["ZPN", "ZCNI", "ZYN", "A13", "ZOFT", "ZPF", "C13c", "C13b"], 1.0],
	["flags4", ["C11", "C15", "C16"], 5.0], ["flagtip", ["ZCXI", "ZPX"], 0.9],
	["round", ["C19", "C20a", "C20h", "C21a", "C30b", "C12"], 4.0], ["air", ["C23a", "C23c", "C23d", "C23f", "C23b"], 6.4]]
var _lines: PackedStringArray = PackedStringArray()
var _backup: Dictionary = {}
var _want: Variant = null
var _cam: Camera3D
var _vp: SubViewport


func _look(from: Vector3, at: Vector3) -> void:
	_cam.look_at_from_position(from, at)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100000
	DirAccess.make_dir_recursive_absolute(OUT)
	for f: String in DirAccess.get_files_at(OUT):
		DirAccess.remove_absolute(OUT + f)
	_run.call_deferred()


func _log(t: String) -> void:
	_lines.append(t)
	print("[probe] ", t)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(label: String) -> void:
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for i: int in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img: Image = _vp.get_texture().get_image()
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + label + ".jpg", 0.92)
	_log("shot " + label)


func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	for f: String in DirAccess.get_files_at("user://racemod/"):
		_backup["user://racemod/" + f] = FileAccess.get_file_as_bytes("user://racemod/" + f)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod").get_node_or_null("Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var w: float = 0.0
	while int(mod.get("_attached_to")) == 0 and w < 150.0:
		await _wait(0.5)
		w += 0.5
	await _wait(2.0)
	mod.call("select_track", "builtin_multigp_gq_2023")
	await _wait(2.5)
	gs.call("set_paused", true)
	await _wait(0.5)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(1.0)
	_vp = SubViewport.new()
	_vp.size = Vector2i(1920, 760)
	_vp.world_3d = get_tree().root.world_3d
	_vp.msaa_3d = Viewport.MSAA_4X
	add_child(_vp)
	_cam = Camera3D.new()
	_cam.fov = 28.0
	_cam.far = 2000.0
	_vp.add_child(_cam)
	_cam.current = true
	mod.call("_apply_sky", "sunny")
	var course: Node3D = mod.get("course")
	var catalog: RefCounted = mod.get("catalog")
	var track: Dictionary = (course.get("track") as Dictionary).duplicate(true)
	var p0: Array = track["items"][int(track["route"][0]["item"])]["pos"]
	var centre: Vector3 = Vector3(p0[0], p0[1], p0[2])
	var only: String = FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/gates_v2_only.txt").strip_edges() if FileAccess.file_exists("D:/ClaudeProjects/zone-racemod/test/gates_v2_only.txt") else ""
	(mod.get("race_page") as Control).modulate.a = 0.0
	for row: Array in ROWS:
		if only != "" and not only.split(" ").has(str(row[0])):
			continue
		var t: Dictionary = track.duplicate(true)
		var ids: Array = (row[1] as Array).filter(func(id: String) -> bool: return catalog.call("has", id))
		if ids.size() < (row[1] as Array).size():
			_log("missing in %s: %s" % [row[0], str((row[1] as Array).filter(func(id: String) -> bool: return not catalog.call("has", id)))])
		var items: Array = []
		var step: float = float(row[2])
		for i: int in ids.size():
			var pos: Vector3 = centre + Vector3((i - (ids.size() - 1) * 0.5) * step, 0, 0)
			pos.y = float(course.call("ground_at", pos))
			items.append({"gate": ids[i], "pos": [pos.x, pos.y, pos.z], "yaw": 0.0, "on": -1})
		t["items"] = items
		t["route"] = [{"item": 0, "opening": 0, "flip": false}, {"item": mini(1, items.size() - 1), "opening": 0, "flip": false}]
		t["cones"] = []
		course.set("track", t)
		course.call("rebuild")
		await _wait(1.2)
		var width: float = (ids.size() - 1) * step + step
		var y: float = float(items[0]["pos"][1])
		var d: float = width * 0.62
		for side: int in [1, -1]:
			var top: float = 0.0
			for id: String in ids:
				top = maxf(top, (catalog.call("aabb", id) as AABB).end.y)
			var back: float = maxf(width * 0.80, top * 2.9)
			_look(centre + Vector3(-width * 0.10 * side, y - centre.y + 2.2, back * side), centre + Vector3(0, y - centre.y + top * 0.46, 0))
			await _shot(str(row[0]) + ("_sun" if side > 0 else "_shade"))
	for p: String in _backup:
		var cur: PackedByteArray = FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else PackedByteArray()
		if cur != (_backup[p] as PackedByteArray):
			var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
			f.store_buffer(_backup[p])
			f.close()
	_log("DONE")
	get_tree().quit()
