extends SceneTree
# Why a small edit moves the line a lot: -- <track file stem> <item> <move m> <turn deg>. Prints the waypoints that
# differ between the two builds and where the lines part most.
func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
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
	var t: Dictionary = tracks._read("D:/ClaudeProjects/zone-racemod/godot/racemod/tracks/" + args[0] + ".json")
	var t2: Dictionary = t.duplicate(true)
	var it: Dictionary = (t2["items"] as Array)[int(args[1])]
	var yaw: float = float(it.get("yaw", 0.0))
	var side: Vector3 = Vector3(1, 0, 0).rotated(Vector3.UP, deg_to_rad(yaw))
	var p: Array = (it["pos"] as Array).duplicate()
	p[0] = float(p[0]) + side.x * float(args[2])
	p[2] = float(p[2]) + side.z * float(args[2])
	it["pos"] = p
	it["yaw"] = yaw + float(args[3])
	for j: int in (t2["items"] as Array).size():
		if int(((t2["items"] as Array)[j] as Dictionary).get("on", -1)) == int(args[1]):
			var pj: Array = (((t2["items"] as Array)[j] as Dictionary)["pos"] as Array).duplicate()
			pj[0] = float(pj[0]) + side.x * float(args[2])
			pj[2] = float(pj[2]) + side.z * float(args[2])
			((t2["items"] as Array)[j] as Dictionary)["pos"] = pj
	var gs: Array = []
	for tt: Dictionary in [t, t2]:
		course.track = tt
		var spawn: Transform3D = course.spawn_transform()
		var g: Node3D = load("res://racemod/guide.gd").new()
		g.measure_only = true
		g.build(spawn.origin, -spawn.basis.z, course.path_nodes(), course.scale_hint(), 0.04, INF, course.structure_tops(), course.structure_frames(), course.run_up_nodes())
		gs.append(g)
	var wa: Array = gs[0].debug_ways
	var wb: Array = gs[1].debug_ways
	print("ways %d vs %d" % [wa.size(), wb.size()])
	for i: int in mini(wa.size(), wb.size()):
		var da: float = (wa[i]["pos"] as Vector3).distance_to(wb[i]["pos"])
		var dd: float = rad_to_deg((wa[i]["dir"] as Vector3).angle_to(wb[i]["dir"]))
		if da > 0.2 or dd > 10.0 or wa[i].has("arc") != wb[i].has("arc"):
			print("way %d node %s: moved %.2f m, dir %.0f deg  %s -> %s  arc %s/%s" % [i, str(wa[i].get("node", "-")), da, dd, str(wa[i]["pos"]), str(wb[i]["pos"]),
				str((wa[i]["arc"] as PackedVector3Array).size() if wa[i].has("arc") else -1), str((wb[i]["arc"] as PackedVector3Array).size() if wb[i].has("arc") else -1)])
	var a: PackedVector3Array = gs[0].loop_points
	var b: PackedVector3Array = gs[1].loop_points
	var worst: float = 0.0
	var at: Vector3 = Vector3.ZERO
	for i: int in range(0, a.size(), 2):
		var best: float = INF
		for j: int in b.size():
			best = minf(best, a[i].distance_squared_to(b[j]))
		if sqrt(best) > worst:
			worst = sqrt(best)
			at = a[i]
	print("worst %.2f m at %s" % [worst, str(at)])
	for g2: Node3D in gs:
		g2.free()
	course.free()
	quit()
