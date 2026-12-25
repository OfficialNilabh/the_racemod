extends SceneTree
static func v(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
func _init() -> void:
	var dir: String = "D:/ClaudeProjects/zone-racemod/test/audit/"
	var only: String = OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else ""
	var buckets: Dictionary = {}
	var tot_v: int = 0
	var tot_f: int = 0
	for f: String in DirAccess.get_files_at(dir):
		if not f.ends_with(".json") or f.begins_with("_") or (only != "" and not f.contains(only)):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + f))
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
		var g: Node3D = load("res://racemod/guide.gd").new()
		var ceiling: float = 3.05 if str(d["zone"]) == "small" else INF
		g.build(v(d["spawn"]), v(d["spawn_dir"]), nodes, float(d["hint"]), float(d["floor"]), ceiling, tops, [], [])
		var tr: Dictionary = g.flag_turns(nodes)
		for ni: Variant in tr:
			var dg: float = float(tr[ni])
			var bk: String = "under 20" if dg < 20.0 else ("20-90" if dg < 90.0 else ("90-200" if dg <= 200.0 else "over 200"))
			buckets[bk] = int(buckets.get(bk, 0)) + 1
		var vert: int = 0
		var flat: int = 0
		for w: Dictionary in g.debug_ways:
			if not w.has("arc"):
				continue
			var pts: PackedVector3Array = w["arc"]
			if pts.size() < 24:
				continue
			var lo: float = INF
			var hi: float = -INF
			var a: Vector3 = pts[0]
			var far: float = 0.0
			for p: Vector3 in pts:
				lo = minf(lo, p.y)
				hi = maxf(hi, p.y)
				far = maxf(far, Vector2(p.x - a.x, p.z - a.z).length())
			# A loop: the arc comes back near where it started.
			if (pts[pts.size() - 1] - a).length() > 0.6 * maxf(far, hi - lo):
				continue
			if hi - lo > 0.8 * far:
				vert += 1
			else:
				flat += 1
		tot_v += vert
		tot_f += flat
		if vert + flat > 0:
			print("%-40s vertical loops %d  flat round %d" % [f.replace("builtin_", "").replace(".json", ""), vert, flat])
		g.free()
	print("TOTAL vertical %d flat %d" % [tot_v, tot_f])
	print("flag turns on the guide line: ", buckets)
	quit()
