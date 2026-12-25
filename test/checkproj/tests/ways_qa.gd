extends SceneTree
# Prints the guide's waypoints (debug_ways) for one QA dump: -- <run> <src> <file stem>
const QA: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/"
func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(QA + args[0] + "/" + args[1] + "/" + args[2] + ".json"))
	var catalog: RefCounted = load("res://racemod/catalog.gd").new()
	catalog.load_catalog()
	var tracks: RefCounted = load("res://racemod/tracks.gd").new()
	tracks.set("_catalog", catalog)
	var zd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/dist/custom_maps/the_racemod/racemod_zones.json"))
	tracks.zones = zd["zones"]
	if zd.get("map") is Dictionary:
		tracks.map_bounds = zd["map"]
	var course: Node3D = load("res://racemod/course.gd").new()
	course.catalog = catalog
	course.tracks = tracks
	var t: Dictionary
	if d.get("track") is Dictionary:
		var tmp: String = OS.get_cache_dir() + "/zr_ways.json"
		var fw: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
		fw.store_string(JSON.stringify(d["track"]))
		fw.close()
		t = tracks._read(tmp)
	else:
		t = tracks._read("D:/ClaudeProjects/zone-racemod/godot/racemod/tracks/" + str(d["id"]).trim_prefix("builtin_") + ".json")
	course.track = t
	var spawn: Transform3D = course.spawn_transform()
	var g: Node3D = load("res://racemod/guide.gd").new()
	g.build(spawn.origin, -spawn.basis.z, course.path_nodes(), course.scale_hint(), float(d["floor"]), INF, course.structure_tops(), course.structure_frames(), course.run_up_nodes())
	for w: Dictionary in g.debug_ways:
		var keys: Array = []
		for k: String in ["cp", "via", "sharp", "into_next", "node"]:
			if w.has(k):
				keys.append("%s=%s" % [k, str(w[k])])
		print("%s dir %s %s %s" % [str((w["pos"] as Vector3).snapped(Vector3.ONE * 0.01)), str((w["dir"] as Vector3).snapped(Vector3.ONE * 0.01)), " ".join(keys), ("arc %d" % (w["arc"] as PackedVector3Array).size()) if w.has("arc") else ""])
	print("warnings ", g.warnings)
	g.free()
	course.free()
	quit()
