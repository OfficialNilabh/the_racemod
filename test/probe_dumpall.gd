extends Node
# Dumps every track as the game builds it (items in world space, the race order, the racing line's inputs and its
# finished path) to test/audit/<id>.json, for tools/audit_tracks.py. Names no game class.

const OUT: String = "D:/ClaudeProjects/zone-racemod/test/audit/"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


static func _a(v: Vector3) -> Array:
	return [snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001)]


func _run() -> void:
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod").get_node_or_null("Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	await _wait(1.0)
	var tracks: RefCounted = mod.get("tracks")
	var course: Node3D = mod.get("course")
	var catalog: RefCounted = mod.get("catalog")
	if bool(tracks.prefs.get("mirror", false)):
		mod.call("set_pref", "mirror", false)
	var only: String = OS.get_environment("ZR_AUDIT_ONLY")
	var count: int = 0
	for t: Dictionary in tracks.all_tracks():
		var id: String = str(t.get("id"))
		if bool(t.get("builtin", false)) == false and not id.begins_with("builtin_"):
			continue
		if only != "" and not id.contains(only):
			continue
		mod.call("select_track", id)
		await get_tree().process_frame
		await get_tree().process_frame
		var shown: Dictionary = course.get("track")
		var guide: Node3D = course.get("guide")
		var d: Dictionary = {"id": id, "name": shown.get("name"), "zone": shown.get("zone"), "laps": shown.get("laps"),
			"series": shown.get("series"), "hint": course.call("scale_hint")}
		var items: Array = []
		for item: Dictionary in shown.get("items", []):
			var gid: String = str(item.get("gate"))
			var box: AABB = catalog.aabb(gid)
			items.append({"gate": gid, "kind": catalog.kind(gid), "pos": item.get("pos"), "yaw": item.get("yaw"),
				"on": item.get("on", -1), "beside": item.get("beside", -1),
				"aabb": [box.position.x, box.position.y, box.position.z, box.end.x, box.end.y, box.end.z],
				"ground": course.call("ground_at", Game_vec(item.get("pos")))})
		d["items"] = items
		d["route"] = shown.get("route", [])
		var spawn: Transform3D = course.call("spawn_transform")
		d["spawn"] = _a(spawn.origin)
		d["spawn_dir"] = _a(-spawn.basis.z)
		d["spawn_auto"] = bool((shown.get("spawn", {}) as Dictionary).get("auto", true))
		d["floor"] = course.call("ground_at", spawn.origin, spawn.origin.y + 0.5)
		var nodes: Array = []
		for node: Dictionary in course.call("path_nodes"):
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
			# Everything else the guide reads, so offline builds match the game's (line_audit.gd).
			for key2: String in ["top", "split_s", "loop_over", "curve"]:
				if node.has(key2):
					o[key2] = node[key2]
			for key3: String in ["h_in", "h_out"]:
				if node.get(key3) is Vector3:
					o[key3] = _a(node[key3])
			nodes.append(o)
		d["nodes"] = nodes
		var tops: Array = []
		for tv: Vector3 in course.call("structure_tops"):
			tops.append(_a(tv))
		d["tops"] = tops
		var frames: Array = []
		for fr: Dictionary in course.call("structure_frames"):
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
		for node: Dictionary in course.call("run_up_nodes"):
			ru.append({"type": "mark", "pos": _a(node["pos"]), "side": node["side"]})
		d["run_up"] = ru
		d["run_up_items"] = shown.get("run_up", [])
		d["warnings"] = guide.get("warnings")
		var pts: Array = []
		var lp: PackedVector3Array = guide.get("loop_points")
		for i: int in lp.size():
			pts.append(_a(lp[i]))	# every point: the kink window is finer than two samples
		d["line"] = pts
		d["gate_s"] = Array(guide.get("gate_s"))
		d["lap_length"] = guide.get("lap_length")
		var zb: Dictionary = tracks.zone(str(shown.get("zone"))).get("bounds", {})
		d["zone_bounds"] = zb
		d["map_min"] = _a(tracks.map_min())
		d["map_max"] = _a(tracks.map_max())
		var f: FileAccess = FileAccess.open(OUT + id + ".json", FileAccess.WRITE)
		f.store_string(JSON.stringify(d))
		f.close()
		count += 1
	print("[audit] dumped %d tracks" % count)
	get_tree().quit()


static func Game_vec(v: Variant) -> Vector3:
	if v is Array and (v as Array).size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO
