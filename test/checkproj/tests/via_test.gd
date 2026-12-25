extends SceneTree
# Shaping points (editor Line tool): insert "via" nodes into a dumped track, build, and check the line passes
# through each, has no kinks, and still crosses every opening.
static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func _init() -> void:
	var id: String = OS.get_cmdline_user_args()[0]
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/audit/builtin_" + id + ".json"))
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
	var ceiling: float = 3.05 if str(d["zone"]) == "small" else INF
	var hint: float = float(d["hint"])
	var G: GDScript = load("res://racemod/guide.gd")
	var g0: Node3D = G.new()
	g0.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, hint, float(d["floor"]), ceiling, tops, [], [])
	# Shaping points: on the plain line between nodes k and k+1, pushed 2 m sideways (and one 1 m up).
	var with_via: Array = []
	var vias: Array = []
	var picks: Array = [1, 4, 7]
	for i: int in nodes.size():
		with_via.append(nodes[i])
		if picks.has(i) and g0.node_s[i] >= 0.0 and g0.node_s[(i + 1) % nodes.size()] > g0.node_s[i]:
			var s_mid: float = (g0.node_s[i] + g0.node_s[(i + 1) % nodes.size()]) * 0.5
			var p: Vector3 = g0.point_at(s_mid)
			var ahead: Vector3 = (g0.point_at(s_mid + 0.5) - p).normalized()
			var side: Vector3 = Vector3.UP.cross(ahead).normalized()
			var at: Vector3 = p + side * 2.0 + (Vector3.UP if i == 4 else Vector3.ZERO)
			with_via.append({"type": "via", "pos": at})
			vias.append(at)
	var g: Node3D = G.new()
	g.build(v(d["spawn"]), v(d["spawn_dir"]), with_via, hint, float(d["floor"]), ceiling, tops, [], [])
	var pts: PackedVector3Array = g.loop_points
	for at: Vector3 in vias:
		var best: float = INF
		for q: Vector3 in pts:
			best = minf(best, q.distance_to(at))
		print("via ", at.snappedf(0.01), " line passes ", snappedf(best, 0.001), " m from it")
	var window: float = clampf(hint * 0.1, 0.03, 0.15)
	var step: int = maxi(int(round(window / maxf(g.lap_length / float(pts.size()), 0.005))), 1)
	var kinks: int = 0
	var i2: int = step
	while i2 + step < pts.size():
		var u: Vector3 = pts[i2] - pts[i2 - step]
		var w: Vector3 = pts[i2 + step] - pts[i2]
		if u.length() > 1e-4 and w.length() > 1e-4 and rad_to_deg(u.angle_to(w)) > 25.0:
			kinks += 1
		i2 += step
	var missed: int = 0
	for nd: Dictionary in nodes:
		if str(nd["type"]) != "cp":
			continue
		var c: Vector3 = nd["pos"]
		var dn: Vector3 = (nd["dir"] as Vector3).normalized()
		var half: Vector2 = (nd.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5
		var right: Vector3 = Vector3.UP.cross(dn)
		right = right.normalized() if right.length() > 0.1 else Vector3.RIGHT
		var upv: Vector3 = dn.cross(right).normalized()
		var ok: bool = false
		for q: int in pts.size() - 1:
			var da: float = (pts[q] - c).dot(dn)
			var db: float = (pts[q + 1] - c).dot(dn)
			if da < 0.0 and db >= 0.0:
				var x: Vector3 = pts[q].lerp(pts[q + 1], da / (da - db)) - c
				if absf(x.dot(right)) <= half.x - 0.05 and absf(x.dot(upv)) <= half.y - 0.05:
					ok = true
					break
		if not ok:
			missed += 1
	print("%s: lap %.1f -> %.1f m, %d shaping points, kinks %d, missed openings %d, node_s %d" % [id, g0.lap_length, g.lap_length, vias.size(), kinks, missed, g.node_s.size()])
	g0.free()
	g.free()
	quit()
