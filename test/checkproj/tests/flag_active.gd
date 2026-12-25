extends SceneTree
# Does each flag guide? Built without it, does the line already pass it on its side, clear of it (a player could fly
# that line and never notice the flag: cheatable / misplaced)? Over the built-in tracks (test/audit).
static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
func _nodes(d: Dictionary) -> Array:
	var nodes: Array = []
	for n: Dictionary in d["nodes"]:
		var o: Dictionary = {"type": n["type"], "pos": v(n["pos"])}
		if n.has("dir"): o["dir"] = v(n["dir"])
		if n.has("size"): o["size"] = Vector2(float(n["size"][0]), float(n["size"][1]))
		for k: String in ["side", "arc", "orbit", "either"]:
			if n.has(k): o[k] = n[k]
		nodes.append(o)
	return nodes
func _build(d: Dictionary, nodes: Array) -> Node3D:
	var tops: Array = []
	for t: Array in d["tops"]: tops.append(v(t))
	var g: Node3D = load("res://racemod/guide.gd").new()
	g.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, float(d["hint"]), float(d["floor"]), 3.05 if str(d["zone"]) == "small" else INF, tops, [], [])
	return g
func _init() -> void:
	var dir: String = "D:/ClaudeProjects/zone-racemod/test/audit/"
	var only: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else ""
	var total: int = 0
	var cheat: int = 0
	var lines: Array = []
	for f: String in DirAccess.get_files_at(dir):
		if not f.ends_with(".json") or f.begins_with("_") or (only != "" and not f.contains(only)):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + f))
		var all: Array = _nodes(d)
		var clear: float = maxf(0.3, float(d["hint"]) * 0.15)
		var bad: Array = []
		for i: int in all.size():
			if str(all[i]["type"]) != "mark":
				continue
			total += 1
			var reduced: Array = all.duplicate()
			reduced.remove_at(i)
			var g: Node3D = _build(d, reduced)
			var pts: PackedVector3Array = g.loop_points
			var ls: PackedFloat32Array = g.loop_s
			var ns: PackedFloat32Array = g.node_s
			var lap: float = g.lap_length
			var a: int = (i - 1 + reduced.size()) % reduced.size()
			var b: int = i % reduced.size()
			var sa: float = ns[a] if a < ns.size() else -1.0
			var sb: float = ns[b] if b < ns.size() else -1.0
			var flag: Vector3 = all[i]["pos"]
			var best: float = INF
			var best_k: int = -1
			for k: int in range(1, pts.size() - 1):
				if sa >= 0.0 and sb >= 0.0:
					var s: float = ls[k]
					var inside: bool = (s >= sa and s <= sb) if sb >= sa else (s >= sa or s <= sb)
					if not inside:
						continue
				var dd: float = Vector2(pts[k].x - flag.x, pts[k].z - flag.z).length()
				if dd < best:
					best = dd
					best_k = k
			if best_k < 0:
				g.free()
				continue
			var t: Vector3 = pts[best_k + 1] - pts[best_k - 1]
			var right: Vector3 = Vector3(-t.z, 0.0, t.x).normalized()
			var off: Vector3 = flag - pts[best_k]
			var flag_on_right: bool = right.dot(Vector3(off.x, 0.0, off.z)) > 0.0
			var want_right: bool = str(all[i]["side"]) == "right"
			if flag_on_right == want_right and best >= clear and not bool(all[i].get("orbit", false)):
				cheat += 1
				bad.append("#%d %s %.1fm" % [i, str(all[i]["side"]), best])
			g.free()
		if not bad.is_empty():
			lines.append("%-40s %s" % [f.replace("builtin_", "").replace(".json", ""), ", ".join(bad)])
	for l: String in lines: print(l)
	print("flags %d, cheatable (the line without the flag already passes it on its side, clear) %d" % [total, cheat])
	quit()
