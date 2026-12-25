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
	var c: Vector3 = v(d["nodes"][int(args[1])]["pos"])
	for i: int in g.debug_ways.size():
		var w: Dictionary = g.debug_ways[i]
		if (w["pos"] as Vector3).distance_to(c) < float(args[2]) or (args.size() > 3 and i >= int(args[3]) and i <= int(args[4])):
			print(i, " pos ", (w["pos"] as Vector3).snappedf(0.01), " dir ", (w["dir"] as Vector3).snappedf(0.01), " cp ", w.get("cp", false), " arc ", w.has("arc"), " into ", w.get("into_next", false), (" arc0 " + str((w["arc"] as PackedVector3Array)[0].snappedf(0.01)) + " arcN " + str((w["arc"] as PackedVector3Array)[-1].snappedf(0.01)) + " n " + str((w["arc"] as PackedVector3Array).size())) if w.has("arc") else "")
	g.free()
	quit()
