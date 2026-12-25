extends SceneTree
func _init() -> void:
	var G: GDScript = load("res://racemod/guide.gd")
	for hint: float in [0.3, 3.0]:
		var dir: Vector3 = Vector3(0, -1, 0)
		var pos: Vector3 = Vector3(0, 3.05 if hint < 1.0 else 3.0, 0)
		var size: Vector2 = Vector2(0.3, 0.3) if hint < 1.0 else Vector2(1.5, 1.5)
		var nodes: Array = [{"type": "cp", "pos": pos, "dir": dir, "size": size, "slot": 0},
			{"type": "cp", "pos": pos, "dir": -dir, "size": size, "slot": 1}]
		var g: Node3D = G.new()
		g.build(pos + Vector3(0, 0, -2.0 * hint) - Vector3(0, pos.y - 0.05, 0), Vector3(0, 0, 1), nodes, hint, 0.05)
		for w: Dictionary in g.debug_ways:
			print("way ", w["pos"], " ", w["dir"], " arc ", w.has("arc"))
		var L: float = 0.0
		for i: int in range(1, g.raw_points.size()):
			L += g.raw_points[i].distance_to(g.raw_points[i - 1])
		print("raw ", g.raw_points.size(), " len ", L)
		var s2: String = ""
		for i: int in range(0, g.loop_points.size(), 4):
			s2 += "(%.2f,%.2f) " % [g.loop_points[i].x, g.loop_points[i].y]
		print("loop ", s2, " cps ", g.gate_s)
		g.free()
	quit()
