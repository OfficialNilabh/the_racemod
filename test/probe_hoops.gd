extends Node
# The remade basketball hoops in the real game (owner 2026-12-25) and the line on the mod's map card ("Race Mod: Ver 1.0").
#   python tools/qa_line_run.py --run hoops --mode hoops --script test/probe_hoops.gd
var cfg: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(OUT + "shots")
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 90

func _log(text: String) -> void:
	_lines.append(text)
	print("[hoops] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log_hoops.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String, view: Viewport = null) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = (view if view != null else get_tree().root).get_texture().get_image()
	img.resize(1600, 900, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + "shots/%s.jpg" % label, 0.92)

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	# the card of the map list, made by the game's own scene; the list itself stays shut, it would fetch pictures from the web
	var box: VBoxContainer = VBoxContainer.new()
	box.name = "MapContainer"
	box.position = Vector2(500, 300)
	var card: Control = (load("res://menus/custom_map_list_item.tscn") as PackedScene).instantiate()
	card.call("set_map", {"name": "the_racemod", "description": "Custom map", "map_id": "5"})
	box.add_child(card)
	get_tree().current_scene.add_child(box)
	await _wait(1.2)
	var d: Label = card.get_node_or_null("%Description") as Label
	_log("%s map card: \"%s\"" % ["ok  " if d != null and d.text == "Race Mod: Ver 1.0" else "FAIL", d.text if d != null else "no label"])
	await _shot("0_card")
	box.queue_free()
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(1.5)
	gs.call("set_paused", true)
	await _wait(1.0)
	var course: Node3D = mod.get("course")
	for n: Node in get_tree().root.find_children("hp1_hoop*", "Node3D", true, false):
		_log("%s %s" % [n.name, n.get_class()])
	var sub: SubViewport = SubViewport.new()
	sub.size = Vector2i(1600, 900)
	sub.world_3d = course.get_world_3d()
	sub.msaa_3d = Viewport.MSAA_4X
	sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sub)
	var cam: Camera3D = Camera3D.new()
	sub.add_child(cam)
	cam.fov = 50
	var space: PhysicsDirectSpaceState3D = course.get_world_3d().direct_space_state
	var H: Array = JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/hoops.json"))
	for i: int in H.size():
		var m: Array = H[i]
		var t: Transform3D = Transform3D(Basis(Vector3(m[0], m[1], m[2]), Vector3(m[3], m[4], m[5]), Vector3(m[6], m[7], m[8])), Vector3(m[9], m[10], m[11]))
		var ray: Callable = func(a: Vector3, b: Vector3) -> String:
			var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(t * a, t * b))
			return "free" if hit.is_empty() else "hit at %.2f m" % (t * a).distance_to(hit["position"])
		var through: String = ray.call(Vector3(1.56, 4.0, 0), Vector3(1.56, 1.0, 0))
		var ring: String = ray.call(Vector3(1.8008, 4.0, 0), Vector3(1.8008, 2.5, 0))
		var glass: String = ray.call(Vector3(3.0, 3.6, 0.6), Vector3(0.0, 3.6, 0.6))
		var pad: String = ray.call(Vector3(0.5, 1.0, 0), Vector3(-1.25, 1.0, 0))
		var under: String = ray.call(Vector3(0.6, 1.5, 0), Vector3(0.6, -1.0, 0))
		_log("%s hoop %d: through the ring %s, ring %s, glass %s, pad %s, ground under it %s" % ["ok  " if through == "free" and ring.begins_with("hit") and glass.begins_with("hit at 1.8") and pad.begins_with("hit at 1.5") else "FAIL", i, through, ring, glass, pad, under])
		if i in [0, 4, 6]:
			for v: Array in [["far", Vector3(9.5, 1.7, 4.5), Vector3(0.4, 2.0, 0)], ["front", Vector3(4.4, 2.2, 2.2), Vector3(0.9, 3.1, 0)], ["back", Vector3(-1.6, 3.9, -2.6), Vector3(0.9, 3.2, 0)], ["rim", Vector3(2.4, 3.5, 1.0), Vector3(1.4, 3.0, 0)], ["foot", Vector3(0.6, 0.9, 1.4), Vector3(-1.25, 0.55, 0)]]:
				cam.look_at_from_position(t * (v[1] as Vector3), t * (v[2] as Vector3))
				cam.current = true
				await _wait(0.7)
				await _shot("%d_%s" % [i, v[0]], sub)
	_log("DONE")
	var f: FileAccess = FileAccess.open(OUT + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	get_tree().quit()
