extends SceneTree
func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var catalog: RefCounted = load("res://racemod/catalog.gd").new()
	catalog.load_catalog()
	var tracks: RefCounted = load("res://racemod/tracks.gd").new()
	tracks.set("_catalog", catalog)
	var zd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/dist/custom_maps/the_racemod/racemod_zones.json"))
	tracks.zones = zd["zones"]
	var course: Node3D = load("res://racemod/course.gd").new()
	course.catalog = catalog
	course.tracks = tracks
	var t: Dictionary = tracks._read("D:/ClaudeProjects/zone-racemod/godot/racemod/tracks/" + args[0] + ".json")
	var a: int = int(args[4])
	for mv: float in [0.0, float(args[2])]:
		var t2: Dictionary = t.duplicate(true)
		var it: Dictionary = (t2["items"] as Array)[int(args[1])]
		var side: Vector3 = Vector3(1, 0, 0).rotated(Vector3.UP, deg_to_rad(float(it.get("yaw", 0.0))))
		var p: Array = (it["pos"] as Array).duplicate()
		p[0] = float(p[0]) + side.x * mv
		p[2] = float(p[2]) + side.z * mv
		it["pos"] = p
		course.track = t2
		var g: Node3D = load("res://racemod/guide.gd").new()
		var nodes: Array = course.path_nodes()
		var hint: float = course.scale_hint()
		var out: Array = g._human_line(nodes, hint * 1.1, 0.04, INF, course.structure_tops())
		for k: int in [a, a + 1]:
			print("mv %.2f node %d raw dir %s out dir %s pos %s" % [mv, k, str(nodes[k].get("dir")), str(out[k].get("dir")), str(out[k]["pos"])])
		var wa: Dictionary = {"pos": out[a]["pos"], "dir": out[a]["dir"], "cp": true, "half": (out[a].get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5}
		var wb: Dictionary = {"pos": out[a + 1]["pos"], "dir": out[a + 1]["dir"], "cp": true, "half": (out[a + 1].get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5}
		var c: Vector3 = Vector3.ZERO
		for nd: Dictionary in nodes:
			c += nd["pos"]
		c /= nodes.size()
		print("   loop ways: ", g._loop_ways(wa, wb, hint * 1.1, 0.04, INF, course.structure_tops(), c).size())
		g.free()
	course.free()
	quit()
