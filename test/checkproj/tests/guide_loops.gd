extends SceneTree
# Headless check of the racing line's loop logic: prints the extent of each leg for typical cases.

func _cp(p: Vector3, d: Vector3) -> Dictionary:
	return {"type": "cp", "pos": p, "dir": d.normalized(), "size": Vector2(2.13, 1.83)}

func _report(title: String, nodes: Array, tops: Array) -> void:
	var G: GDScript = load("res://racemod/guide.gd")
	var g: Node3D = G.new()
	g.build(Vector3(0, 0.3, -10), Vector3(0, 0, 1), nodes, 2.0, 0.0, INF, tops)
	var pts: PackedVector3Array = g.loop_points
	var lo: Vector3 = pts[0]
	var hi: Vector3 = pts[0]
	for p: Vector3 in pts:
		lo = lo.min(p)
		hi = hi.max(p)
	var crossings: Array = []
	for t: Variant in tops:
		var gp: Vector3 = t
		for i: int in range(1, pts.size()):
			var a: Vector3 = pts[i - 1]
			var b: Vector3 = pts[i]
			if (a.z - gp.z) * (b.z - gp.z) < 0.0:
				var u: float = (gp.z - a.z) / (b.z - a.z)
				var q: Vector3 = a.lerp(b, u)
				if absf(q.x - gp.x) < 1.6:
					crossings.append("%.1f@(%.0f,%.0f)" % [q.y, gp.x, gp.z])
	print("   plane crossings (y): ", crossings)
	print("%-28s points %4d  lap %6.1f m  x %5.1f..%5.1f  y %5.1f..%5.1f  z %5.1f..%5.1f" % [title, pts.size(), g.lap_length, lo.x, hi.x, lo.y, hi.y, lo.z, hi.z])
	g.free()

func _init() -> void:
	var F: Vector3 = Vector3(0, 0, 1)
	# 1. same gate twice, same direction: power loop over the top (y should rise above the gate top 2.5 m)
	_report("power loop (same gate)", [_cp(Vector3(0, 0.92, 0), F), _cp(Vector3(0, 0.92, 0), F), _cp(Vector3(0, 0.92, 30), F)], [Vector3(0, 2.47, 0), Vector3(0, 2.47, 30)])
	# 2. ladder: bottom then middle level, same direction
	_report("ladder up (same dir)", [_cp(Vector3(0, 0.92, 0), F), _cp(Vector3(0, 3.39, 0), F), _cp(Vector3(0, 5.86, 0), F), _cp(Vector3(0, 0.92, 30), F)], [Vector3(0, 7.4, 0)])
	# 3. ladder zig-zag: alternate directions
	_report("ladder zig-zag", [_cp(Vector3(0, 0.92, 0), F), _cp(Vector3(0, 3.39, 0), -F), _cp(Vector3(0, 5.86, 0), F), _cp(Vector3(0, 0.92, 30), F)], [Vector3(0, 7.4, 0)])
	# 4. gates facing each other 15 m apart: over the second and down behind it
	_report("facing gates (split-S)", [_cp(Vector3(0, 0.92, 0), F), _cp(Vector3(0, 0.92, 15), -F), _cp(Vector3(20, 0.92, 7), F)], [Vector3(0, 2.47, 0), Vector3(0, 2.47, 15)])
	# 5. side by side pair, back through the neighbour
	_report("side pair turnaround", [_cp(Vector3(0, 0.92, 0), F), _cp(Vector3(3.07, 0.92, 0), -F), _cp(Vector3(20, 0.92, 7), F)], [Vector3(0, 2.47, 0), Vector3(3.07, 2.47, 0)])
	# 6. plain slalom: nothing special
	_report("plain course", [_cp(Vector3(0, 0.92, 0), F), _cp(Vector3(5, 0.92, 15), F), _cp(Vector3(0, 0.92, 30), F), _cp(Vector3(-10, 0.92, 15), -F)], [])
	quit()
