extends SceneTree
# What showing a track costs, part by part, without the game (first and second visit): models, collision shapes, line, cones.
#   tools/offline.sh build_time.gd      (mounts dist/mods/thezone_racemod.pck for the models)

func _ms(t: int) -> float:
	return float(Time.get_ticks_usec() - t) / 1000.0

func _init() -> void:
	ProjectSettings.load_resource_pack("D:/ClaudeProjects/zone-racemod/dist/mods/thezone_racemod.pck", false)
	_run.call_deferred()

func _run() -> void:
	var catalog: RefCounted = load("res://racemod/catalog.gd").new()
	catalog.load_catalog()
	var tracks: RefCounted = load("res://racemod/tracks.gd").new()
	print("tracks ", tracks.setup(catalog))
	var course: Node3D = load("res://racemod/course.gd").new()
	course.setup(catalog, tracks)
	root.add_child(course)
	await process_frame
	var rows: Array = []
	for t: Dictionary in tracks.all_tracks():
		var ids: Dictionary = {}
		for it: Dictionary in t["items"]:
			ids[str(it["gate"])] = true
		var t0: int = Time.get_ticks_usec()
		for id: String in ids:
			catalog.mesh_entries(id)
		var load_ms: float = _ms(t0)
		t0 = Time.get_ticks_usec()
		var n: Node3D = Node3D.new()
		for id: String in ids:
			catalog.add_collision(id, n)
		n.free()
		var shape_ms: float = _ms(t0)
		t0 = Time.get_ticks_usec()
		course.show_track(t.duplicate(true))
		var all_ms: float = _ms(t0)
		t0 = Time.get_ticks_usec()
		course.refresh_route()
		var route_ms: float = _ms(t0)
		t0 = Time.get_ticks_usec()
		course._rebuild_cones()
		var cones_ms: float = _ms(t0)
		t0 = Time.get_ticks_usec()
		course._redraw([])
		rows.append({"id": t["id"], "load": load_ms, "shape": shape_ms, "show": all_ms, "line": route_ms - cones_ms, "cones": cones_ms, "redraw": _ms(t0)})
		await process_frame
	for k: String in ["load", "shape", "show", "line", "cones", "redraw"]:
		var a: Array = rows.map(func(r: Dictionary) -> float: return r[k])
		a.sort()
		print("%-7s median %6.1f  p90 %6.1f  max %6.1f ms" % [k, a[a.size() / 2], a[int(a.size() * 0.9)], a[-1]])
	rows.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x["show"] + x["load"] + x["shape"] > y["show"] + y["load"] + y["shape"])
	for r: Dictionary in rows.slice(0, 8):
		print(r)
	quit()
