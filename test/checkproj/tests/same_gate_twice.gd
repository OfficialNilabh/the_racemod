extends SceneTree
# Builder r6 2026-12-22 (fuzz whoop 414: a lap of one dive gate flown twice the same way gave a 1-point line): builds
# laps of the same opening twice (same way / opposite) for a level, a dive and a climb opening at whoop and 5-inch scale.
func _init() -> void:
	var G: GDScript = load("res://racemod/guide.gd")
	for hint: float in [0.3, 3.0]:
		for dir: Vector3 in [Vector3(0, 0, 1), Vector3(0, -1, 0), Vector3(0, 1, 0)]:
			for second_flip: bool in [false, true]:
				var pos: Vector3 = Vector3(0, 3.05 if hint < 1.0 else 3.0, 0)
				var size: Vector2 = Vector2(0.3, 0.3) * (hint / 0.3) if hint < 1.0 else Vector2(1.5, 1.5)
				var nodes: Array = [{"type": "cp", "pos": pos, "dir": dir, "size": size, "slot": 0},
					{"type": "cp", "pos": pos, "dir": -dir if second_flip else dir, "size": size, "slot": 1}]
				var g: Node3D = G.new()
				g.build(pos + Vector3(0, 0, -2.0 * hint) - Vector3(0, pos.y - 0.05, 0), Vector3(0, 0, 1), nodes, hint, 0.05)
				print("hint %.1f dir %s %s: %d loop points, lap %.2f m, gate_s %s" % [hint, str(dir), "back" if second_flip else "same", g.loop_points.size(), g.lap_length, str(g.gate_s)])
				g.free()
	quit()
