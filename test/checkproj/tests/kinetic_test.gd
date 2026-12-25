extends SceneTree
# Flies the kinetic line (racemod/kinetic.gd) on every dumped track (test/audit/*.json) and reports lap time, top
# speed and any opening the simulated drone misses. With a track id as argument it also writes
# test/kinetic/<id>.json (guide line, kinetic line, speeds, gates, frames) for tools/kinetic_side_by_side.py.

static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func _init() -> void:
	var dir: String = "D:/ClaudeProjects/zone-racemod/test/audit/"
	var only: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else ""
	var K: GDScript = load("res://racemod/kinetic.gd")
	var total_miss: int = 0
	for f: String in DirAccess.get_files_at(dir):
		if not f.ends_with(".json") or f.begins_with("_") or (only != "" and not f.contains(only)):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + f))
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
			if n.has("either"):
				o["either"] = true
			nodes.append(o)
		var tops: Array = []
		for t: Array in d["tops"]:
			tops.append(v(t))
		var G: GDScript = load("res://racemod/guide.gd")
		var g: Node3D = G.new()
		var ceiling: float = INF
		if str(d["zone"]) == "small":
			ceiling = 3.05
		var frames: Array = []
		for fr: Dictionary in d.get("frames", []):
			if fr.has("pole"):
				frames.append({"pole": v(fr["pole"]), "top": float(fr["top"])})
			else:
				var bb: Array = fr["box"]
				frames.append({"xf": Transform3D(Basis(v(fr["bx"]), v(fr["by"]), v(fr["bz"])), v(fr["origin"])),
					"box": AABB(Vector3(bb[0], bb[1], bb[2]), Vector3(bb[3] - bb[0], bb[4] - bb[1], bb[5] - bb[2])), "holes": fr["holes"]})
		var run_up: Array = []
		for m: Dictionary in d.get("run_up", []):
			run_up.append({"type": "mark", "pos": v(m["pos"]), "side": m["side"]})
		g.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, float(d["hint"]), float(d["floor"]), ceiling, tops, frames, run_up)
		# The openings as the line flies them: crossing point, direction (the way the line goes), half size.
		var gates: Array = []
		var cps: Array = []
		for nd: Dictionary in nodes:
			if str(nd["type"]) == "cp":
				cps.append(nd)
		var pts: PackedVector3Array = g.loop_points
		for c: int in mini(cps.size(), g.gate_s.size()):
			var k: int = 0
			while k < g.loop_s.size() - 1 and g.loop_s[k] < g.gate_s[c]:
				k += 1
			var tan: Vector3 = (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
			var gd: Vector3 = (cps[c]["dir"] as Vector3).normalized()
			if gd.dot(tan) < 0.0:
				gd = -gd
			var half: Vector2 = (cps[c].get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5
			gates.append({"pos": pts[k], "dir": gd, "half": half})
		var t0: int = Time.get_ticks_msec()
		var r: Dictionary = K.fly(pts, gates, float(d["hint"]))
		var ms: int = Time.get_ticks_msec() - t0
		if r.is_empty():
			print("%-44s  no lap" % f)
			continue
		total_miss += (r["missed"] as Array).size()
		print("%-44s lap %6.1f m  guide %3d gates  kinetic %6.2f s  top %4.1f m/s  tries %d  missed %s  %s  (%d ms)" % [
				f.replace("builtin_", "").replace(".json", ""), g.lap_length, gates.size(), float(r["lap_time"]),
				float(r["top_speed"]), int(r.get("attempts", 1)), str(r.get("miss_at", r["missed"])), "done" if bool(r["finished"]) else "NOT FINISHED", ms])
		if only != "":
			DirAccess.make_dir_recursive_absolute("D:/ClaudeProjects/zone-racemod/test/kinetic")
			var gl: Array = []
			for q: Vector3 in pts:
				gl.append([q.x, q.y, q.z])
			var kl: Array = []
			for q: Vector3 in r["points"]:
				kl.append([q.x, q.y, q.z])
			var gs: Array = []
			for gt: Dictionary in gates:
				var gp: Vector3 = gt["pos"]
				var gdd: Vector3 = gt["dir"]
				gs.append({"pos": [gp.x, gp.y, gp.z], "dir": [gdd.x, gdd.y, gdd.z], "half": [gt["half"].x, gt["half"].y]})
			var out: FileAccess = FileAccess.open("D:/ClaudeProjects/zone-racemod/test/kinetic/%s.json" % f.replace("builtin_", "").replace(".json", ""), FileAccess.WRITE)
			out.store_string(JSON.stringify({"guide": gl, "kinetic": kl, "speeds": Array(r["speeds"]), "lap_time": r["lap_time"],
					"top_speed": r["top_speed"], "missed": r["missed"], "gates": gs, "frames": d.get("frames", []), "items": d.get("items", []),
					"hint": d["hint"], "floor": d["floor"], "name": d.get("name", "")}))
			out.close()
		g.free()
	print("TOTAL missed %d" % total_miss)
	quit()
