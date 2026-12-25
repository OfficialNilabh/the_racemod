extends SceneTree
# Replays a guide input saved by probe_line_stress (_dump_ctx): prints the sharpest turn and dumps the points.
static func un(v: Variant) -> Variant:
	if v is Dictionary:
		if v.has("v3"): return Vector3(v["v3"][0], v["v3"][1], v["v3"][2])
		if v.has("v2"): return Vector2(v["v2"][0], v["v2"][1])
		if v.has("inf"): return INF * float(v["inf"])
		var o: Dictionary = {}
		for k: Variant in v: o[k] = un(v[k])
		return o
	if v is String and (v as String).begins_with("[X:"):
		var nums: PackedFloat64Array = PackedFloat64Array()
		var re: RegEx = RegEx.create_from_string("-?[0-9.]+(e-?[0-9]+)?")
		for m: RegExMatch in re.search_all(v):
			nums.append(float(m.get_string()))
		return Transform3D(Vector3(nums[0], nums[1], nums[2]), Vector3(nums[3], nums[4], nums[5]), Vector3(nums[6], nums[7], nums[8]), Vector3(nums[9], nums[10], nums[11]))
	if v is String and (v as String).begins_with("[P:"):
		var nb: PackedFloat64Array = PackedFloat64Array()
		for m2: RegExMatch in RegEx.create_from_string("-?[0-9.]+(e-?[0-9]+)?").search_all(v):
			nb.append(float(m2.get_string()))
		return AABB(Vector3(nb[0], nb[1], nb[2]), Vector3(nb[3], nb[4], nb[5]))
	if v is Array:
		var a: Array = []
		for x: Variant in v: a.append(un(x))
		return a
	return v
func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var c: Dictionary = un(JSON.parse_string(FileAccess.get_file_as_string(args[0])))
	var g: Node3D = load("res://racemod/guide.gd").new()
	g.build(c["spawn"], c["spawn_dir"], c["nodes"], float(c["hint"]), float(c["floor"]), float(c["ceiling"]), c["tops"], c["frames"], c["run_up"])
	var pts: PackedVector3Array = g.loop_points
	var rs: Array = [pts[0]]
	for p: Vector3 in pts:
		if p.distance_to(rs[-1]) >= 0.25: rs.append(p)
	var worst: float = 0.0
	var at: Vector3
	for i: int in range(2, rs.size()):
		var a: Vector3 = rs[i - 1] - rs[i - 2]
		var b: Vector3 = rs[i] - rs[i - 1]
		var ang: float = rad_to_deg(a.angle_to(b))
		if ang > worst: worst = ang; at = rs[i - 1]
	print("%s: sharpest %.0f at %s, hint %.2f" % [c["label"], worst, at, float(c["hint"])])
	if args.size() > 1:
		var fo: FileAccess = FileAccess.open(args[1], FileAccess.WRITE)
		for p: Vector3 in pts: fo.store_line("%f %f %f" % [p.x, p.y, p.z])
		fo.close()
		var fa: FileAccess = FileAccess.open(args[1].replace(".txt", "_arcs.txt"), FileAccess.WRITE)
		for w: Dictionary in g.debug_ways:
			if w.has("arc"):
				var line: String = ""
				for p: Vector3 in (w["arc"] as PackedVector3Array): line += "%f,%f " % [p.x, p.z]
				fa.store_line(line)
		fa.close()
	for i: int in (c["nodes"] as Array).size():
		var n: Dictionary = c["nodes"][i]
		if n["pos"].distance_to(at) < 6.0:
			print("  node %d %s" % [i, str(n).left(300)])
	for wi: int in g.debug_ways.size():
		var w2: Dictionary = g.debug_ways[wi]
		if (w2.get("pos", Vector3.INF) as Vector3).distance_to(at) < 4.0:
			var s2: String = "  way %d node %s pos %s dir %s" % [wi, str(w2.get("node", "-")), str(w2.get("pos")), str(w2.get("dir", "-"))]
			if w2.has("arc"):
				var ap: PackedVector3Array = w2["arc"]
				s2 += " arc n %d first %s last %s" % [ap.size(), ap[0], ap[ap.size() - 1]]
			print(s2)
	for w: Variant in g.warnings: print("WARN ", w)
	g.free()
	quit()
