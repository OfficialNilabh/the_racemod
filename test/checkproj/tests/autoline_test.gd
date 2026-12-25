extends SceneTree
# Auto line on a track dump: every pass on auto (directions, entries, exits, flag sides and moves), started from the
# plain order. Prints the first guess, the result per pass and the scores. Arg: dump name (test/audit/<name>.json).
static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))

func _init() -> void:
	var name: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else "owner_ursa"
	var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/audit/%s.json" % name))
	var nodes: Array = []
	var route: Array = []
	var k: int = 0
	for n: Dictionary in d["nodes"]:
		var o: Dictionary = {"type": n["type"], "pos": v(n["pos"]), "slot": k}
		for key: String in ["arc", "either"]:
			if n.has(key):
				o[key] = n[key]
		if n.has("dir"):
			o["dir"] = v(n["dir"])
		if n.has("size"):
			o["size"] = Vector2(float(n["size"][0]), float(n["size"][1]))
		o["kind"] = "hurdle" if n.has("size") and float(n["size"][0]) > 3.0 else "gate"
		if n["type"] == "mark":
			o["mounted"] = float(n["pos"][1]) > 1.0
			o["cloth"] = Vector3(0, 0, 1) if float(n["pos"][2]) > -6.0 else Vector3(0, 0, -1)
			o["item"] = k
			o["side"] = "left"
			o["top"] = 2.5
			route.append({"mark": "left", "auto": ["side", "move"]})
		else:
			route.append({"flip": false, "auto": ["dir", "entry", "exit"]})
		nodes.append(o)
		k += 1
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
	var A: GDScript = load("res://racemod/autoline.gd")
	var a: RefCounted = A.new()
	var t0: int = Time.get_ticks_msec()
	a.setup({"guide_script": load("res://racemod/guide.gd"), "kinetic_script": load("res://racemod/kinetic.gd"),
		"spawn": v(d["spawn"]), "spawn_dir": v(d["spawn_dir"]), "nodes": nodes, "route": route, "hint": float(d["hint"]),
		"floor": float(d["floor"]), "ceiling": INF, "tops": tops, "frames": frames, "run_up": []})
	print("first guess score %.2f" % a.first_score)
	while not a.step():
		pass
	print("best score %.2f after %d evals, %d ms" % [a.best_score, a.evals, Time.get_ticks_msec() - t0])
	for s: Variant in a.best:
		var ch: Dictionary = a.best[s]
		var n: Dictionary = nodes[int(s)]
		if n["type"] == "cp":
			print("  %2d gate %s  %s%s%s" % [int(s), str(n["pos"]), "flipped " if ch["flip"] else "front   ", "SPLIT-S in  " if ch["split_s"] else "", "POWER LOOP out" if ch["loop_over"] else ""])
		else:
			print("  %2d flag %s  keep %s%s" % [int(s), str(n["pos"]), ch["mark"], "  360" if ch["orbit"] else ""])
	print("flag yaws ", a.flag_yaws)
	if name == "owner_ursa":
		var b: RefCounted = A.new()
		b.ctx = a.ctx
		b._guide = (load("res://racemod/guide.gd") as GDScript).new()
		var own: Dictionary = {}
		for s2: int in nodes.size():
			if nodes[s2]["type"] == "cp":
				own[s2] = {"flip": false, "split_s": s2 in [1, 3], "loop_over": s2 == 2}
			else:
				own[s2] = {"mark": "right", "orbit": false}
		print("owner's line scores %.2f" % b._score(own))
		var pts: PackedVector3Array = b._guide.get("loop_points")
		print("  flat turning %.0f deg" % A.flat_turning(pts))
		var mine: Dictionary = a.best
		b._score(mine)
		print("planner's line flat turning %.0f deg" % A.flat_turning(b._guide.get("loop_points")))
		b.free_guide()
	quit()
