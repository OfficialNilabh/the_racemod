extends SceneTree
# How long one guide build + kinetic fly takes on Ursa (owner route), to size the auto-line search.
static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func _init() -> void:
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/audit/owner_ursa.json"))
	var nodes: Array = []
	for n: Dictionary in d["nodes"]:
		var o: Dictionary = {"type": n["type"], "pos": v(n["pos"])}
		for k: String in ["side", "arc", "orbit", "either", "split_s", "loop_over"]:
			if n.has(k):
				o[k] = n[k]
		if n.has("dir"):
			o["dir"] = v(n["dir"])
		if n.has("size"):
			o["size"] = Vector2(float(n["size"][0]), float(n["size"][1]))
		nodes.append(o)
	var tops: Array = []
	for t: Array in d["tops"]:
		tops.append(v(t))
	var frames: Array = []
	for fr: Dictionary in d.get("frames", []):
		if fr.has("pole"):
			frames.append({"pole": v(fr["pole"]), "top": float(fr["top"])})
		else:
			var bb: Array = fr["box"]
			frames.append({"xf": Transform3D(Basis(v(fr["bx"]), v(fr["by"]), v(fr["bz"])), v(fr["origin"])),
				"box": AABB(Vector3(bb[0], bb[1], bb[2]), Vector3(bb[3] - bb[0], bb[4] - bb[1], bb[5] - bb[2])), "holes": fr["holes"]})
	var G: GDScript = load("res://racemod/guide.gd")
	var K: GDScript = load("res://racemod/kinetic.gd")
	for variant: int in 2:
		var ns: Array = nodes.duplicate(true)
		if variant == 1:
			for n: Dictionary in ns:
				n.erase("split_s")
				n.erase("loop_over")
		var t0: int = Time.get_ticks_msec()
		var g: Node3D = G.new()
		g.build(v(d["spawn"]), v(d["spawn_dir"]), ns, float(d["hint"]), float(d["floor"]), INF, tops, frames, [])
		var t1: int = Time.get_ticks_msec()
		var gates: Array = []
		for n: Dictionary in ns:
			if n["type"] == "cp":
				gates.append({"pos": n["pos"], "dir": n["dir"], "half": (n["size"] as Vector2) * 0.5})
		var r: Dictionary = K.fly(g.loop_points, gates, float(d["hint"]))
		var t2: int = Time.get_ticks_msec()
		print("%s: build %d ms, fly %d ms, lap %.2f s, missed %s, guide %.1f m" % ["owner moves" if variant == 0 else "no moves", t1 - t0, t2 - t1, float(r.get("lap_time", -1)), str(r.get("missed", [])), g.lap_length])
		g.free()
	quit()
