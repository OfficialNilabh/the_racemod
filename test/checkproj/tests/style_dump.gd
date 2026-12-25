extends SceneTree
# Offline twin of test/probe_dumpall.gd: reads built-in track files with the mod's own loader (tracks.gd _read) and
# course.gd's path_nodes / structure_tops / structure_frames, and writes test/audit/<id>.json for line_audit.gd,
# without the game running. Ground is the zone's ground height (no map collision here).
# Args (after --): filename filter, default "style_"; optional second arg: folder to read the track files from
# (default godot/racemod/tracks) - e.g. a scratch folder of drafts.

const SRC: String = "D:/ClaudeProjects/zone-racemod/godot/racemod/tracks/"
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/audit/"
const ZONES: String = "D:/ClaudeProjects/zone-racemod/dist/custom_maps/the_racemod/racemod_zones.json"


static func _a(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var only: String = args[0] if not args.is_empty() else "style_"
	var src: String = (args[1].replace("\\", "/").trim_suffix("/") + "/") if args.size() > 1 else SRC
	var catalog: RefCounted = load("res://racemod/catalog.gd").new()
	catalog.load_catalog()
	var tracks: RefCounted = load("res://racemod/tracks.gd").new()
	tracks.set("_catalog", catalog)
	var zd: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ZONES))
	tracks.zones = zd["zones"]
	if zd.get("map") is Dictionary:
		tracks.map_bounds = zd["map"]
	var course: Node3D = load("res://racemod/course.gd").new()
	course.catalog = catalog
	course.tracks = tracks
	DirAccess.make_dir_recursive_absolute(OUT)
	var count: int = 0
	for f: String in DirAccess.get_files_at(src):
		if not f.ends_with(".json") or f == "index.json" or not f.contains(only):
			continue
		var t: Dictionary = tracks._read(src + f)
		if t.is_empty():
			print("UNREADABLE ", f)
			continue
		course.track = t
		var id: String = str(t.get("id"))
		var d: Dictionary = {"id": id, "name": t.get("name"), "zone": t.get("zone"), "laps": t.get("laps"),
			"series": t.get("series"), "hint": course.scale_hint()}
		var items: Array = []
		for item: Dictionary in t.get("items", []):
			var gid: String = str(item.get("gate"))
			var box: AABB = catalog.aabb(gid)
			items.append({"gate": gid, "kind": catalog.kind(gid), "pos": item.get("pos"), "yaw": item.get("yaw"),
				"on": item.get("on", -1), "beside": item.get("beside", -1),
				"aabb": [box.position.x, box.position.y, box.position.z, box.end.x, box.end.y, box.end.z],
				"ground": tracks.zone_ground(str(t.get("zone")))})
		d["items"] = items
		d["route"] = t.get("route", [])
		var spawn: Transform3D = course.spawn_transform()
		d["spawn"] = _a(spawn.origin)
		d["spawn_dir"] = _a(-spawn.basis.z)
		d["floor"] = tracks.zone_ground(str(t.get("zone")))
		var nodes: Array = []
		for node: Dictionary in course.path_nodes():
			var o: Dictionary = {"type": node.get("type")}
			for key: String in ["pos", "dir"]:
				if node.has(key):
					o[key] = _a(node[key])
			if node.has("size"):
				o["size"] = [(node["size"] as Vector2).x, (node["size"] as Vector2).y]
			if node.has("side"):
				o["side"] = node["side"]
			if node.has("arc") and not bool(node["arc"]):
				o["arc"] = false
			if bool(node.get("orbit", false)):
				o["orbit"] = true
			if bool(node.get("either", false)):
				o["either"] = true
			for mv: String in ["split_s", "loop_over"]:
				if bool(node.get(mv, false)):
					o[mv] = true
			for key2: String in ["top", "curve"]:
				if node.has(key2):
					o[key2] = node[key2]
			for key3: String in ["h_in", "h_out"]:
				if node.get(key3) is Vector3:
					o[key3] = _a(node[key3])
			nodes.append(o)
		d["nodes"] = nodes
		var tops: Array = []
		for tv: Vector3 in course.structure_tops():
			tops.append(_a(tv))
		d["tops"] = tops
		var frames: Array = []
		for fr: Dictionary in course.structure_frames():
			if fr.has("pole"):
				frames.append({"pole": _a(fr["pole"]), "top": fr["top"], "bottom": fr.get("bottom", -1e9),
						"centre": _a(fr.get("centre", fr["pole"])), "radius": fr.get("radius", 0.0)})
			else:
				var xf: Transform3D = fr["xf"]
				var box: AABB = fr["box"]
				frames.append({"origin": _a(xf.origin), "bx": _a(xf.basis.x), "by": _a(xf.basis.y), "bz": _a(xf.basis.z),
					"box": [box.position.x, box.position.y, box.position.z, box.end.x, box.end.y, box.end.z], "holes": fr["holes"]})
		d["frames"] = frames
		var ru: Array = []
		for node: Dictionary in course.run_up_nodes():
			ru.append({"type": "mark", "pos": _a(node["pos"]), "side": node["side"]})
		d["run_up"] = ru
		d["zone_bounds"] = tracks.zone(str(t.get("zone"))).get("bounds", {})
		d["offline"] = true
		var fo: FileAccess = FileAccess.open(OUT + id + ".json", FileAccess.WRITE)
		fo.store_string(JSON.stringify(d))
		fo.close()
		count += 1
	print("dumped %d tracks" % count)
	course.free()
	quit()
