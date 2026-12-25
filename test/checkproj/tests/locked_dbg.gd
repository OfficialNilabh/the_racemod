extends SceneTree
func _init() -> void:
	var y: float = 0.7
	var nodes: Array = [
		{"type": "cp", "pos": Vector3(-12, 0.96, -6), "dir": Vector3(1, 0, 0), "size": Vector2(2.14, 1.85)},
		{"type": "mark", "pos": Vector3(-6, 0.0, -5.4), "side": "right", "top": 1.32, "arc": true, "orbit": false, "cloth": Vector3(1, 0, 0), "mounted": false},
		{"type": "cp", "pos": Vector3(-3, y, -6.03), "dir": Vector3(1, 0, 0), "size": Vector2(0.88, 1.1)},
		{"type": "cp", "pos": Vector3(0, y, -5.97), "dir": Vector3(1, 0, 0), "size": Vector2(0.88, 1.1)},
		{"type": "cp", "pos": Vector3(6, 0.96, -6), "dir": Vector3(1, 0, 0), "size": Vector2(2.14, 1.85)},
		{"type": "cp", "pos": Vector3(6.5, 2.0, -8.5), "dir": Vector3(-1, 0, 0), "size": Vector2(1.5, 2.5)},
		{"type": "mark", "pos": Vector3(-18, 0, -9), "side": "left", "top": 1.32, "arc": true, "orbit": false, "cloth": Vector3(1, 0, 0), "mounted": false},
	]
	var hint: float = float(OS.get_cmdline_user_args()[0]) if not OS.get_cmdline_user_args().is_empty() else 3.0
	var g: Node3D = load("res://racemod/guide.gd").new()
	g.build(Vector3(-16, 0.5, -6), Vector3(1, 0, 0), nodes, hint, 0.0, INF, [], [], [])
	var pts: PackedVector3Array = g.loop_points
	var worst: float = 0.0
	var at: Vector3
	for i: int in range(2, pts.size() - 2):
		var a: Vector3 = pts[i] - pts[i - 2]
		var b: Vector3 = pts[i + 2] - pts[i]
		a.y = 0; b.y = 0
		if a.length() < 1e-3 or b.length() < 1e-3: continue
		var ang: float = rad_to_deg(a.angle_to(b))
		if ang > worst:
			worst = ang; at = pts[i]
	print("hint %.1f sharpest %.0f at %s" % [hint, worst, at])
	for i: int in pts.size():
		if pts[i].x > -4.5 and pts[i].x < -1 and absf(pts[i].z + 6) < 1.5:
			printraw("(%.2f,%.2f) " % [pts[i].x, pts[i].z])
	print("")
	for w: Dictionary in g.debug_ways:
		if w.has("node") and int(w["node"]) <= 3:
			var s: String = "way node %d pos %s" % [int(w["node"]), str(w.get("pos"))]
			if w.has("arc"): s += " arc first %s last %s n %d" % [(w["arc"] as PackedVector3Array)[0], (w["arc"] as PackedVector3Array)[-1], (w["arc"] as PackedVector3Array).size()]
			print(s)
	for wn: Variant in g.warnings: print("WARN ", wn)
	g.free()
	quit()
