extends SceneTree
# Builds the racing line from a course dump (test/linedemo/course_dump.json, written by test/probe_linedemo.gd) and
# writes the path to test/linedemo/line_points.json for tools/plot_line.py.

const DIR: String = "D:/ClaudeProjects/zone-racemod/test/linedemo/"

static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func _init() -> void:
	var tag: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else ""
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + ("course_dump_%s.json" % tag if tag != "" else "course_dump.json")))
	var nodes: Array = []
	for n: Dictionary in d["nodes"]:
		var o: Dictionary = {"type": n["type"], "pos": v(n["pos"])}
		if n.has("dir"):
			o["dir"] = v(n["dir"])
		if n.has("size"):
			o["size"] = Vector2(float(n["size"][0]), float(n["size"][1]))
		if n.has("side"):
			o["side"] = n["side"]
		if n.has("arc"):
			o["arc"] = n["arc"]
		if n.has("orbit"):
			o["orbit"] = n["orbit"]
		nodes.append(o)
	var tops: Array = []
	for t: Array in d["tops"]:
		tops.append(v(t))
	var G: GDScript = load("res://racemod/guide.gd")
	var g: Node3D = G.new()
	g.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, float(d["hint"]), float(d["floor"]), INF, tops)
	var pts: Array = []
	for p: Vector3 in g.loop_points:
		pts.append([p.x, p.y, p.z])
	var gs: Array = []
	for s: float in g.gate_s:
		gs.append(s)
	var f: FileAccess = FileAccess.open(DIR + ("line_points_%s.json" % tag if tag != "" else "line_points.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"points": pts, "gate_s": gs, "lap": g.lap_length}))
	f.close()
	print("lap %.1f m, %d points" % [g.lap_length, pts.size()])
	g.free()
	quit()
