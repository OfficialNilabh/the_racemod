extends SceneTree
static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/audit/builtin_" + args[0] + ".json"))
	var nodes: Array = []
	for n: Dictionary in d["nodes"]:
		var o: Dictionary = {"type": n["type"], "pos": v(n["pos"])}
		if n.has("dir"): o["dir"] = v(n["dir"])
		if n.has("size"): o["size"] = Vector2(float(n["size"][0]), float(n["size"][1]))
		if n.has("side"): o["side"] = n["side"]
		if n.has("arc"): o["arc"] = n["arc"]
		if n.has("orbit"): o["orbit"] = n["orbit"]
		if n.has("either"): o["either"] = true
		nodes.append(o)
	var tops: Array = []
	for t: Array in d["tops"]: tops.append(v(t))
	var g: Node3D = load("res://racemod/guide.gd").new()
	var ceiling: float = 3.05 if str(d["zone"]) == "small" else INF
	g.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, float(d["hint"]), float(d["floor"]), ceiling, tops, [], [])
	var fo: FileAccess = FileAccess.open(args[1], FileAccess.WRITE)
	for p: Vector3 in g.loop_points: fo.store_line("%f %f %f" % [p.x, p.y, p.z])
	fo.close()
	var fa: FileAccess = FileAccess.open(args[1].replace(".txt", "_arcs.txt"), FileAccess.WRITE)
	for w: Dictionary in g.debug_ways:
		if w.has("arc"):
			var line: String = ""
			for p: Vector3 in (w["arc"] as PackedVector3Array): line += "%f,%f " % [p.x, p.z]
			fa.store_line(line)
	fa.close()
	g.free()
	quit()
	return
	var lo: int = int(args[1])
	var hi: int = int(args[2])
	for i: int in g.debug_ways.size():
		if i < lo or i > hi: continue
		var w: Dictionary = g.debug_ways[i]
		var s: String = "way %d node %s pos %s dir %s" % [i, str(w.get("node", "-")), str(w.get("pos", "-")), str(w.get("dir", "-"))]
		if w.has("arc"):
			var pts: PackedVector3Array = w["arc"]
			s += " arc n %d first %s last %s" % [pts.size(), pts[0], pts[pts.size() - 1]]
		print(s)
	for wn: Variant in g.warnings: print("WARN ", wn)
	g.free()
	quit()
