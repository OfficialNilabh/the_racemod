extends SceneTree
# Builder r5 (2026-12-22): ai_run.line_score (the in-game port of tools/qa_line_metrics.py) run on QA's recorded
# lines (test/line_qa/<run>/tracks and ai), with the recorded physics probes standing in for the level's, so its
# counts can be set beside the metric's (summary.json).
#   godot --headless --path test/checkproj -s tests/score_port.gd -- <qa run dir> <out.json> [id filter]

static func _v3(a: Variant) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func _node(n: Dictionary) -> Dictionary:
	var o: Dictionary = {}
	for k: Variant in n:
		var v: Variant = n[k]
		if k == "xf" and v is Dictionary:
			o[k] = Transform3D(Basis(_v3(v["x"]), _v3(v["y"]), _v3(v["z"])), _v3(v["o"]))
		elif k in ["pos", "dir"] and v is Array:
			o[k] = _v3(v)
		elif k == "size" and v is Array:
			o[k] = Vector2(float(v[0]), float(v[1]))
		else:
			o[k] = v
	return o


static func _mm(p: Vector3) -> Vector3:
	return Vector3(snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001))


# The recorded probes of the lap and the run-up, looked up by point (to the millimetre).
static func _phys(d: Dictionary, lap: PackedVector3Array, run: PackedVector3Array) -> Dictionary:
	var at: Dictionary = {}
	var ray_hit: Dictionary = {}
	var ball_hit: Dictionary = {}
	var ground: Dictionary = {}
	for part: String in ["run", "lap"]:
		var pts: PackedVector3Array = lap if part == "lap" else run
		var g: Array = d.get(part + "_ground", [])
		for i: int in pts.size():
			var key: Vector3 = _mm(pts[i])
			at[key] = [part, i]
			if g.size() == pts.size():
				ground[key] = float(g[i])
		for h: Dictionary in d.get(part + "_ray", []):
			ray_hit[str(part, int(h["i"]))] = 1 if int(h.get("item", -1)) >= 0 else 2
		for h2: Dictionary in d.get(part + "_ball", []):
			if int(h2.get("item", -1)) >= 0:
				ball_hit[str(part, int(h2["i"]))] = true
	var fl: float = float(d.get("floor", 0.0))
	return {
		"ray": func(a: Vector3, b: Vector3) -> int:
			var w: Array = at.get(_mm(b), ["", -1])
			return int(ray_hit.get(str(w[0], int(w[1])), 0)),
		"ball": func(p: Vector3) -> bool:
			var w: Array = at.get(_mm(p), ["", -1])
			return ball_hit.has(str(w[0], int(w[1]))),
		"ground": func(p: Vector3) -> float: return float(ground.get(_mm(p), fl)),
	}


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var dir: String = args[0]
	var filt: String = args[2] if args.size() > 2 else ""
	var ai_run: Script = load("res://racemod/ai_run.gd")
	var rows: Dictionary = {}
	for f: String in DirAccess.get_files_at(dir + "/tracks"):
		if not f.ends_with(".json") or (filt != "" and not f.contains(filt)):
			continue
		var tid: String = f.trim_suffix(".json")
		var row: Dictionary = {}
		var built: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + "/tracks/" + f))
		var nodes: Array = []
		for n: Variant in built["nodes"]:
			nodes.append(_node(n))
		var ceiling: float = INF
		if str(built.get("zone", "")) == "small" and built.get("zone_bounds") is Dictionary:
			ceiling = float(built["zone_bounds"]["max"][1])
		var max_top: float = -INF
		for it: Variant in built.get("items", []):
			if it is Dictionary and (it as Dictionary).has("o") and (it as Dictionary).has("box"):
				max_top = maxf(max_top, float(it["o"][1]) + float(it["box"][4]))
		if max_top == -INF:
			max_top = float(built.get("floor", 0.0)) + 2.5
		var gs: PackedFloat32Array = PackedFloat32Array(built["gate_s"])
		var ns: PackedFloat32Array = PackedFloat32Array(built["node_s"])
		var ctx: Dictionary = ai_run.call("score_context", nodes, float(built["hint"]), float(built["floor"]), ceiling, max_top, gs, ns, float(built["lap_length"]))
		for src: String in ["tracks", "ai"]:
			var path: String = dir + "/" + src + "/" + f
			if not FileAccess.file_exists(path):
				continue
			var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
			var lap: PackedVector3Array = PackedVector3Array()
			for p: Variant in d["lap"]:
				lap.append(_v3(p))
			var dns: PackedFloat32Array = PackedFloat32Array(d["node_s"])
			var run: PackedVector3Array = PackedVector3Array()
			for p2: Variant in d.get("run", []):
				run.append(_v3(p2))
			var sc: Dictionary = ai_run.call("line_score", lap, dns, ctx, _phys(d, lap, run), run)
			row[src] = {"from": d.get("line_from", ""), "score": sc["score"], "counts": sc["counts"], "kink_max": sc["kink_max"]}
		rows[tid] = row
	var fo: FileAccess = FileAccess.open(args[1], FileAccess.WRITE)
	fo.store_string(JSON.stringify(rows, " "))
	fo.close()
	print("score_port: %d tracks" % rows.size())
	quit()
