extends SceneTree
# Roughens each dumped line with a short wiggle, runs the editor's Smooth line routine on it and reports how much
# of the wiggle is left, how far the smoothed line strays from the clean one and that the gate crossings held.

static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

static func rough(p: PackedVector3Array) -> float:
	var t: float = 0.0
	for i: int in range(1, p.size() - 1):
		t += (p[i - 1] + p[i + 1] - 2.0 * p[i]).length()
	return t

static func smooth_loop(hint: float, pts: PackedVector3Array, loop_s: PackedFloat32Array, gate_s: PackedFloat32Array, node_s: PackedFloat32Array, passes: int) -> Array:
	var lap: float = loop_s[loop_s.size() - 1]
	var step: float = clampf(hint * 0.2, 0.1, 0.5)
	var count: int = maxi(int(round(lap / step)), 24)
	step = lap / float(count)
	var q: PackedVector3Array = PackedVector3Array()
	q.resize(count)
	var j: int = 0
	for k: int in count:
		var s: float = float(k) * step
		while j < loop_s.size() - 2 and loop_s[j + 1] < s:
			j += 1
		var span: float = loop_s[j + 1] - loop_s[j]
		var t: float = 0.0 if span <= 1e-6 else clampf((s - loop_s[j]) / span, 0.0, 1.0)
		q[k] = pts[j].lerp(pts[j + 1], t)
	# Each crossing is held as a short straight pass through the gate, along the line's way through it.
	var pinned: Dictionary = {}
	var gate_k: Array = []
	var held: Array = []
	for gs: float in gate_s:
		var gk: int = int(round(gs / step)) % count
		gate_k.append(gk)
		var way: Vector3 = (q[(gk + 3) % count] - q[(gk - 3 + count) % count]).normalized()
		held.append([gk, q[gk], way])
	for h: Array in held:
		for d: int in range(-1, 2):
			var at: int = (int(h[0]) + d + count) % count
			pinned[at] = true
			q[at] = (h[1] as Vector3) + (h[2] as Vector3) * step * float(d)
	for _it: int in passes:
		for f: float in [0.5, -0.53]:
			var nq: PackedVector3Array = q.duplicate()
			for k: int in count:
				if pinned.has(k):
					continue
				var mid: Vector3 = (q[(k - 1 + count) % count] + q[(k + 1) % count]) * 0.5
				nq[k] = q[k] + (mid - q[k]) * f
			q = nq
	var out_pts: PackedVector3Array = q.duplicate()
	out_pts.append(q[0])
	var out_s: PackedFloat32Array = PackedFloat32Array()
	out_s.resize(out_pts.size())
	var acc: float = 0.0
	for k: int in out_pts.size():
		if k > 0:
			acc += out_pts[k].distance_to(out_pts[k - 1])
		out_s[k] = acc
	var out_gate: PackedFloat32Array = PackedFloat32Array()
	for gk: int in gate_k:
		out_gate.append(out_s[gk])
	var out_node: PackedFloat32Array = PackedFloat32Array()
	for ns: float in node_s:
		out_node.append(out_s[int(round(fposmod(ns, lap) / step)) % count])
	return [out_pts, out_s, out_gate, out_node]



func _init() -> void:
	var dir: String = "D:/ClaudeProjects/zone-racemod/test/audit/"
	var G: GDScript = load("res://racemod/guide.gd")
	for f: String in ["owner_ursa.json", "builtin_multigp_gq_2025_spring.json"]:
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
		var g: Node3D = G.new()
		g.measure_only = true
		var hint: float = float(d["hint"])
		g.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, hint, float(d["floor"]), INF, tops, [], [])
		var clean: PackedVector3Array = g.loop_points
		var pts: PackedVector3Array = clean.duplicate()
		var ls: PackedFloat32Array = g.loop_s
		for i: int in range(1, pts.size() - 1):
			var tan: Vector3 = (pts[i + 1] - pts[i - 1])
			var side: Vector3 = tan.cross(Vector3.UP).normalized()
			pts[i] += side * 0.35 * sin(ls[i] * TAU / 2.5) + Vector3.UP * 0.2 * sin(ls[i] * TAU / 1.7)
		for passes: int in [0, 30, 60]:
			var sm: Array = smooth_loop(hint, clean if passes == 0 else pts, ls, g.gate_s, g.node_s, passes)
			var sp: PackedVector3Array = sm[0]
			var worst: float = 0.0
			var mean: float = 0.0
			for i: int in sp.size():
				var best: float = INF
				for j: int in range(0, clean.size()):
					best = minf(best, sp[i].distance_squared_to(clean[j]))
				worst = maxf(worst, sqrt(best))
				mean += sqrt(best)
			var gate_err: float = 0.0
			for k: int in g.gate_s.size():
				var gi: int = 0
				while gi < ls.size() - 1 and ls[gi] < g.gate_s[k] - 1e-4:
					gi += 1
				var si: int = 0
				var ss: PackedFloat32Array = sm[1]
				while si < ss.size() - 1 and ss[si] < float(sm[2][k]) - 1e-4:
					si += 1
				gate_err = maxf(gate_err, sp[si].distance_to(pts[gi]))
			print("%-40s passes %d  rough noisy %.1f -> %.1f (clean %.1f per m: %.3f / %.3f / %.3f)  off clean mean %.3f worst %.3f  gate %.3f  lap %.1f/%.1f" % [f, passes, rough(pts), rough(sp), rough(clean), rough(pts) / g.lap_length, rough(sp) / float(sm[1][sm[1].size() - 1]), rough(clean) / g.lap_length, mean / sp.size(), worst, gate_err, float(sm[1][sm[1].size() - 1]), g.lap_length])
		g.free()
	quit()
