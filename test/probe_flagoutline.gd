extends Node
# In-game check of the flag race highlight (owner 2026-12-19: "for the flags instead of the indicator being a rectangle
# highlight the cloth edge of the flag like the edges of the gates (only in racing in track builder keep it a
# rectangle)"). On the 2023 GQ track (in memory only, never saved): flag 2 is turned into a one-sided flag GATE, flag 3
# stays a turn mark. Starts a race, switches both highlights on and shoots them with a probe camera. Logs whether the
# checkpoint / pass panel found their outline and that their rectangle band stays hidden. Shots in test/shots_flagoutline/.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_flagoutline/"
var _lines: PackedStringArray = PackedStringArray()
var _cam: Camera3D = null
var _want: Variant = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100000
	DirAccess.make_dir_recursive_absolute(OUT)
	RenderingServer.frame_pre_draw.connect(_pre_draw)
	_run.call_deferred()


var _cams: Array = []


func _pre_draw() -> void:
	if _want == null:
		return
	for c: Variant in _cams:
		if is_instance_valid(c):
			(c as Camera3D).global_transform = _want


func _find_cams(node: Node) -> void:
	if node is Camera3D and (node as Camera3D).current:
		_cams.append(node)
	for ch: Node in node.get_children():
		_find_cams(ch)


func _log(t: String) -> void:
	_lines.append(t)
	print("[probe] ", t)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + label + ".jpg", 0.9)
	_log("shot " + label)


func _checkpoints(node: Node, out: Array) -> Array:
	if node.get_script() != null and str((node.get_script() as Script).resource_path).ends_with("checkpoint.gd"):
		out.append(node)
	for c: Node in node.get_children():
		_checkpoints(c, out)
	return out


func _look(_cam_unused: Camera3D, target: Vector3, from: Vector3) -> void:
	_want = Transform3D(Basis.looking_at(target - from, Vector3.UP), from)


func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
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
	await _wait(3.0)
	var course: Node3D = mod.get("course")
	var track: Dictionary = (course.get("track") as Dictionary).duplicate(true)
	var route: Array = track["route"]
	var gate_flag: int = int(route[1]["item"])
	var mark_flag: int = int(route[2]["item"])
	route[1] = {"item": gate_flag, "opening": 0, "flip": false}
	course.set("track", track)
	course.call("rebuild")
	await _wait(1.0)
	mod.call("start_race")
	await _wait(2.5)
	var outlines: Array = get_tree().get_nodes_in_group("zr_flag_outline")
	_log("outline nodes %d" % outlines.size())
	var cps: Array = _checkpoints(get_tree().root, [])
	var flag_cp: Node = null
	var panels: Array = []
	for cp: Node in cps:
		var o: Variant = cp.get("outline")
		var in_flags: bool = cp.get_parent() != null and cp.get_parent().name == "ZRFlags"
		if o != null and is_instance_valid(o):
			if in_flags:
				panels.append(cp)
			else:
				flag_cp = cp
	_log("checkpoints %d, flag gate checkpoint with outline: %s, flag pass panels with outline: %d" % [cps.size(), str(flag_cp != null), panels.size()])
	if flag_cp != null:
		flag_cp.call("set_active", Callable())
	for p: Node in panels:
		p.call("set_active", Callable())
	await _wait(0.3)
	_find_cams(get_tree().root)
	_log("current cameras: %s" % str(_cams.map(func(c: Node) -> String: return str(c.get_path()))))
	for cp: Node in ([flag_cp] if flag_cp != null else []) + panels:
		var front: MeshInstance3D = cp.get("_front")
		_log("  %s: outline visible %s, rectangle band visible %s" % [cp.name, str((cp.get("outline") as Node3D).visible), str(front.visible)])
	# Shots: back to free flight (the race view renders in its own viewport), outlines switched on directly.
	gs.call("set_paused", false)
	var ov: Control = mod.get("overview")
	var items: Array = track["items"]
	for pair: Array in [["flag_gate", gate_flag], ["flag_mark", mark_flag]]:
		var it: Dictionary = items[int(pair[1])]
		var world: Vector3 = (course.call("item_node", int(pair[1])) as Node3D).global_position
		var mid: Vector3 = world + Vector3(0, 1.8, 0)
		var yaw: float = deg_to_rad(float(it.get("yaw", 0.0)))
		var front_dir: Vector3 = Vector3(sin(yaw), 0, cos(yaw))
		_look(null, mid, mid + front_dir * 3.2 + Vector3(0.6, 0.4, 0))
		await _wait(1.5)
		await _shot(str(pair[0]) + "_front")
		_look(null, mid, mid - front_dir * 3.2 + Vector3(-0.6, 0.4, 0))
		await _wait(1.5)
		await _shot(str(pair[0]) + "_back")
		_log("%s item %d gate %s at %s" % [pair[0], int(pair[1]), str(it["gate"]), str(world)])
	_log("DONE")
	get_tree().quit()
