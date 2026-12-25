extends SceneTree
func _init() -> void:
	var G: GDScript = load("res://racemod/guide.gd")
	var hint: float = 1.5
	var gy: float = hint * 0.75 + 0.2
	var b: Dictionary = {"type": "cp", "pos": Vector3(0, gy, -15), "dir": Vector3(0, 0, -1), "size": Vector2(hint, hint), "loop_over": true}
	var nodes: Array = [{"type": "cp", "pos": Vector3(0, gy, 0), "dir": Vector3(0, 0, -1), "size": Vector2(hint, hint)}, b,
			{"type": "cp", "pos": Vector3(20, gy, -8), "dir": Vector3(0, 0, 1), "size": Vector2(hint, hint)}]
	var g: Node3D = G.new()
	g.build(Vector3(0, 0.2, 8), Vector3(0, 0, -1), nodes, hint, 0.0, INF, [Vector3(0, gy + hint * 0.5 + 0.1, -15)])
	var pts: PackedVector3Array = g.loop_points
	for i: int in pts.size():
		if pts[i].distance_to(b["pos"]) < 0.6:
			print(i, " ", pts[i])
	for w: Dictionary in g.debug_ways:
		print(w.get("pos"), " ", w.get("dir"), " cp" if w.get("cp", false) else "", " arc" if w.has("arc") else "")
	quit()
