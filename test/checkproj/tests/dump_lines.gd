extends SceneTree
# Every built-in track's current guide line (and the owner's Ursa) as plain points: work/lines/guide_<name>.json.
static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
func _init() -> void:
	var dir: String = "D:/ClaudeProjects/zone-racemod/test/audit/"
	for f: String in DirAccess.get_files_at(dir):
		if not f.ends_with(".json") or f.begins_with("_"):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + f))
		var nodes: Array = []
		var bare: bool = OS.get_cmdline_user_args().has("bare")
		for n: Dictionary in d["nodes"]:
			if bare and str(n["type"]) == "via":
				continue
			var o: Dictionary = {"type": n["type"], "pos": v(n["pos"])}
			if n.has("dir"): o["dir"] = v(n["dir"])
			if n.has("size"): o["size"] = Vector2(float(n["size"][0]), float(n["size"][1]))
			for k: String in ["side", "arc", "orbit", "either"]:
				if n.has(k): o[k] = n[k]
			if bare:
				o.erase("arc")
			nodes.append(o)
		var tops: Array = []
		for t: Array in d["tops"]: tops.append(v(t))
		var g: Node3D = load("res://racemod/guide.gd").new()
		g.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, float(d["hint"]), float(d["floor"]), 3.05 if str(d["zone"]) == "small" else INF, tops, [], [])
		var pts: Array = []
		for p: Vector3 in g.loop_points: pts.append([snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)])
		var fo: FileAccess = FileAccess.open("D:/ClaudeProjects/zone-racemod/work/lines/" + ("bare_" if bare else "guide_") + f.replace("builtin_", ""), FileAccess.WRITE)
		fo.store_string(JSON.stringify({"pts": pts, "node_s": Array(g.node_s), "s": Array(g.loop_s)}))
		fo.close()
		g.free()
	quit()
