extends SceneTree
# Split-S into a gate and a power loop out of it (editor pass moves): does the line go over the top, come through the
# opening the gate's way, and stay smooth?

func _init() -> void:
	var G: GDScript = load("res://racemod/guide.gd")
	for hint: float in [1.5, 3.0]:
		for move: String in ["split_s", "loop_over", "both"]:
			var gy: float = hint * 0.75 + 0.2
			var b: Dictionary = {"type": "cp", "pos": Vector3(0, gy, -15), "dir": Vector3(0, 0, -1), "size": Vector2(hint, hint)}
			# Split-S: B is flown back towards A's side, so it comes in over the top heading away first.
			if move != "loop_over":
				b["dir"] = Vector3(0, 0, 1)
				b["split_s"] = true
			if move != "split_s":
				b["loop_over"] = true
			var nodes: Array = [{"type": "cp", "pos": Vector3(0, gy, 0), "dir": Vector3(0, 0, -1), "size": Vector2(hint, hint)}, b,
					{"type": "cp", "pos": Vector3(20, gy, -8), "dir": Vector3(0, 0, 1), "size": Vector2(hint, hint)}]
			var tops: Array = [Vector3(0, gy + hint * 0.5 + 0.1, -15)]
			var g: Node3D = G.new()
			g.build(Vector3(0, 0.2, 8), Vector3(0, 0, -1), nodes, hint, 0.0, INF, tops)
			var pts: PackedVector3Array = g.loop_points
			var top: float = 0.0
			var cross_dir: Vector3 = Vector3.ZERO
			var cross_off: float = INF
			for i: int in range(1, pts.size()):
				if absf(pts[i].x) < 1.0 and absf(pts[i].z + 15.0) < 3.0:
					top = maxf(top, pts[i].y)
				var off: float = pts[i].distance_to(b["pos"])
				if off < cross_off:
					cross_off = off
					cross_dir = (pts[mini(i + 1, pts.size() - 1)] - pts[i - 1]).normalized()
			var worst: float = 0.0
			var win: int = maxi(int(round(clampf(hint * 0.1, 0.03, 0.15) / pts[1].distance_to(pts[0]))), 1)
			for i: int in range(win, pts.size() - win):
				var u: Vector3 = pts[i] - pts[i - win]
				var w: Vector3 = pts[i + win] - pts[i]
				if u.length() > 1e-4 and w.length() > 1e-4:
					worst = maxf(worst, rad_to_deg(u.angle_to(w)))
			print("hint %.1f %-9s: gate top %.2f  line top %.2f  through centre %.3f m  heading vs gate %.0f deg  sharpest %.1f deg/%d" % [hint, move, (tops[0] as Vector3).y, top, cross_off, rad_to_deg(cross_dir.angle_to(b["dir"])), worst, win * 2])
			g.free()
	quit()
