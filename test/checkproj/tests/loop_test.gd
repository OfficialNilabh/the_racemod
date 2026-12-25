extends SceneTree
# One-click loop from the editor (six shaping points round a circle beside a point on the line): does the guide draw
# it round, through the points, without kinks? Prints radius spread and the sharpest turn per 0.15 m.

func _init() -> void:
	var G: GDScript = load("res://racemod/guide.gd")
	for hint: float in [1.5, 3.0]:
		for left: bool in [true, false]:
			var R: float = hint * 0.9
			var at: Vector3 = Vector3(0, 1, -15)
			var t: Vector3 = Vector3(0, 0, -1)
			var side: Vector3 = Vector3.UP.cross(t) * (1.0 if left else -1.0)
			var c: Vector3 = at + side * R
			var start: Vector3 = at - c
			var nodes: Array = [{"type": "cp", "pos": Vector3(0, 1, 0), "dir": Vector3(0, 0, -1), "size": Vector2(hint, hint)}]
			for k: int in 6:
				var ang: float = deg_to_rad(30.0 + 60.0 * k) * (1.0 if left else -1.0)
				nodes.append({"type": "via", "pos": c + start.rotated(Vector3.UP, ang)})
			nodes.append({"type": "cp", "pos": Vector3(0, 1, -30), "dir": Vector3(0, 0, -1), "size": Vector2(hint, hint)})
			nodes.append({"type": "cp", "pos": Vector3(25, 1, -15), "dir": Vector3(0, 0, 1), "size": Vector2(hint, hint)})
			var g: Node3D = G.new()
			g.build(Vector3(0, 1, 8), Vector3(0, 0, -1), nodes, hint, 0.0)
			var pts: PackedVector3Array = g.loop_points
			var rmin: float = INF
			var rmax: float = 0.0
			for p: Vector3 in pts:
				var d: float = Vector2(p.x - c.x, p.z - c.z).length()
				if d < R * 1.6 and absf(p.z - c.z) < R * 1.6:
					var ang_p: float = rad_to_deg(Vector2(p.x - c.x, p.z - c.z).angle_to(Vector2(start.x, start.z)))
					if absf(ang_p) > 25.0 and side.dot(p - at) > R * 0.3:
						rmin = minf(rmin, d)
						rmax = maxf(rmax, d)
			var off: float = 0.0
			for k: int in range(1, 7):
				var best: float = INF
				for p: Vector3 in pts:
					best = minf(best, p.distance_to(nodes[k]["pos"]))
				off = maxf(off, best)
			var worst: float = 0.0
			var win: int = 4
			for i: int in range(win, pts.size() - win):
				var u: Vector3 = pts[i] - pts[i - win]
				var w: Vector3 = pts[i + win] - pts[i]
				if u.length() > 1e-4 and w.length() > 1e-4:
					worst = maxf(worst, rad_to_deg(u.angle_to(w)))
			print("hint %.1f %s: R %.2f  line radius %.2f..%.2f  points off %.3f  sharpest %.1f deg over %d samples" % [hint, "left" if left else "right", R, rmin, rmax, off, worst, win * 2])
			g.free()
	quit()
