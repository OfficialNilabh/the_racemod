extends SceneTree
# How far the racing line wraps round each flag: the angle the line sweeps as seen from the flag (plan view) while it
# is within reach of it, and which side it passes. A turn flag should be rounded, not passed by.
static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
func _init() -> void:
	var dir: String = "D:/ClaudeProjects/zone-racemod/test/audit/"
	var only: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else ""
	var low: int = 0
	var total: int = 0
	for f: String in DirAccess.get_files_at(dir):
		if not f.ends_with(".json") or f.begins_with("_") or (only != "" and not f.contains(only)):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + f))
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
		var hint: float = float(d["hint"])
		var g: Node3D = load("res://racemod/guide.gd").new()
		g.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, hint, float(d["floor"]), 3.05 if str(d["zone"]) == "small" else INF, tops, [], [])
		var pts: PackedVector3Array = g.loop_points
		var n_pts: int = pts.size()
		var out: Array = []
		for i: int in nodes.size():
			if str(nodes[i]["type"]) != "mark":
				continue
			total += 1
			var c: Vector3 = nodes[i]["pos"]
			var c2: Vector2 = Vector2(c.x, c.z)
			# Nearest line point, then walk both ways while within reach (2 x the drone's turn size).
			var best: int = 0
			for k: int in n_pts:
				if Vector2(pts[k].x, pts[k].z).distance_to(c2) < Vector2(pts[best].x, pts[best].z).distance_to(c2):
					best = k
			var reach: float = maxf(Vector2(pts[best].x, pts[best].z).distance_to(c2) * 2.5, hint * 1.2)
			var sweep: float = 0.0
			for sgn: int in [-1, 1]:
				var k: int = best
				var prev: Vector2 = Vector2(pts[k].x, pts[k].z) - c2
				for step: int in n_pts / 2:
					k = posmod(k + sgn, n_pts)
					var cur: Vector2 = Vector2(pts[k].x, pts[k].z) - c2
					if cur.length() > reach:
						break
					sweep += absf(prev.angle_to(cur))
					prev = cur
			var dmin: float = Vector2(pts[best].x, pts[best].z).distance_to(c2)
			if rad_to_deg(sweep) < 120.0:
				low += 1
				out.append("flag#%d %s sweep %d deg, %.1f m off" % [i, str(nodes[i].get("side", "")), int(rad_to_deg(sweep)), dmin])
		if not out.is_empty():
			print("%-40s %s" % [f.replace("builtin_", "").replace(".json", ""), "; ".join(out)])
		g.free()
	print("flags passed by, not rounded (< 120 deg): %d of %d" % [low, total])
	quit()
