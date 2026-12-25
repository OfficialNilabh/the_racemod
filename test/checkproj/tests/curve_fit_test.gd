extends SceneTree
# Lays the drawn curve (curve_fit.gd) over every dumped track's automatic line, builds the drawn line from it and
# reports how many points it needed and how far it strays from the automatic line.

static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func _init() -> void:
	var dir: String = "D:/ClaudeProjects/zone-racemod/test/audit/"
	var CF: GDScript = load("res://racemod/curve_fit.gd")
	var G: GDScript = load("res://racemod/guide.gd")
	var worst_all: float = 0.0
	var pts_all: int = 0
	var n_tracks: int = 0
	for f: String in DirAccess.get_files_at(dir):
		if not f.ends_with(".json") or f.begins_with("_"):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + f))
		var nodes: Array = []
		for n: Dictionary in d["nodes"]:
			var o: Dictionary = {"type": n["type"], "pos": v(n["pos"])}
			if n.has("dir"):
				o["dir"] = v(n["dir"])
			if n.has("size"):
				o["size"] = Vector2(float(n["size"][0]), float(n["size"][1]))
			for key: String in ["side", "arc", "orbit", "split_s", "loop_over", "either"]:
				if n.has(key):
					o[key] = n[key]
			nodes.append(o)
		var tops: Array = []
		for t: Array in d["tops"]:
			tops.append(v(t))
		var ceiling: float = 3.05 if str(d["zone"]) == "small" else INF
		var g: Node3D = G.new()
		g.measure_only = true
		g.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, float(d["hint"]), float(d["floor"]), ceiling, tops, [], [])
		var pts: PackedVector3Array = g.loop_points
		var gs: PackedFloat32Array = g.gate_s
		var ls: PackedFloat32Array = g.loop_s
		if gs.size() < 2:
			g.free()
			continue
		var hint: float = float(d["hint"])
		var tol: float = clampf(hint * 0.04, 0.02, 0.15)
		var m: int = gs.size()
		var n_pts: int = pts.size()
		var gi: Array = []
		var gt: Array = []
		for k: int in m:
			var i: int = 0
			while i < ls.size() - 1 and ls[i] < gs[k] - 1e-4:
				i += 1
			gi.append(i)
			var tan: Vector3 = pts[(i + 3) % (n_pts - 1)] - pts[(i - 3 + n_pts - 1) % (n_pts - 1)]
			gt.append(tan.normalized())
		# Curve nodes: gate, its stretch's points, next gate ...
		var cnodes: Array = []
		var h_in: Array = []
		h_in.resize(m)
		var h_out: Array = []
		h_out.resize(m)
		var mids: Array = []
		for k: int in m:
			var kb: int = (k + 1) % m
			var i0: int = gi[k]
			var i1: int = n_pts - 1 if kb == 0 else int(gi[kb])
			var q: PackedVector3Array = pts.slice(i0, i1 + 1)
			var res: Dictionary = CF.fit(q, gt[k], gt[kb], tol)
			h_out[k] = (gt[k] as Vector3) * float(res["a0"])
			h_in[kb] = -(gt[kb] as Vector3) * float(res["a1"])
			mids.append(res["mid"])
		var count: int = 0
		for k: int in m:
			cnodes.append({"type": "cp", "pos": pts[gi[k]], "dir": gt[k], "h_in": h_in[k], "h_out": h_out[k], "curve": true})
			for mid: Array in mids[k]:
				cnodes.append({"type": "via", "pos": mid[0], "h_in": mid[1], "h_out": mid[2], "curve": true})
				count += 1
		var c: Node3D = G.new()
		c.measure_only = true
		c.build(v(d["spawn"]), v(d["spawn_dir"]), cnodes, hint, float(d["floor"]), ceiling, tops, [], [])
		# Deviation: each drawn sample to the nearest auto sample.
		var worst: float = 0.0
		var cp: PackedVector3Array = c.loop_points
		for i: int in range(0, cp.size(), 3):
			var best: float = INF
			for j: int in n_pts:
				best = minf(best, cp[i].distance_squared_to(pts[j]))
			worst = maxf(worst, sqrt(best))
		print("%-48s gates %2d points %3d  lap %.1f/%.1f m  worst %.3f m (tol %.3f)" % [f.get_basename(), m, count, c.lap_length, g.lap_length, worst, tol])
		worst_all = maxf(worst_all, worst / maxf(hint, 0.3))
		pts_all += count
		n_tracks += 1
		g.free()
		c.free()
	print("tracks %d  points %d  worst/hint %.3f" % [n_tracks, pts_all, worst_all])
	quit()
