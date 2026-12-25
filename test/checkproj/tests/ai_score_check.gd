extends SceneTree
# Line QA r4 builder 2026-12-22: ai_run.line_score (the QA-style score the AI line is accepted by) against the r4 dumps.
# Writes <out>: {"<src>/<id>": {score, counts}} for every dump in test/line_qa/<run>/tracks and /ai, map physics left
# out (compare with tools/qa_line_metrics.py without through_* / clips_structure / runup_* / unstable).
# Args (after --): <run> <out json>

const QA: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/"


static func _v(a: Variant) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var run: String = args[0] if args.size() > 0 else "r4"
	var out_path: String = args[1] if args.size() > 1 else OS.get_cache_dir() + "/ai_score_check.json"
	var only: String = args[2] if args.size() > 2 else ""
	var ai_run: GDScript = load("res://racemod/ai_run.gd")
	var out: Dictionary = {}
	var t0: int = Time.get_ticks_msec()
	for src: String in ["tracks", "ai"]:
		var dir: String = QA + run + "/" + src + "/"
		for f: String in DirAccess.get_files_at(dir):
			if not f.ends_with(".json") or (only != "" and not f.contains(only)):
				continue
			var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + f))
			if (d.get("lap", []) as Array).size() < 4:
				continue
			var nodes: Array = []
			for nd: Dictionary in d["nodes"]:
				var o: Dictionary = nd.duplicate()
				o["pos"] = _v(nd["pos"])
				if nd.has("xf"):
					var x: Dictionary = nd["xf"]
					o["xf"] = Transform3D(Basis(_v(x["x"]), _v(x["y"]), _v(x["z"])), _v(x["o"]))
				if nd.has("size"):
					o["size"] = Vector2(float(nd["size"][0]), float(nd["size"][1]))
				if nd.has("item"):
					o["item"] = int(nd["item"])
				nodes.append(o)
			var hint: float = float(d["hint"])
			var ceiling: float = INF
			if str(d.get("zone")) == "small" and d.get("zone_bounds") is Dictionary:
				ceiling = float(d["zone_bounds"]["max"][1])
			var max_top: float = -INF
			for it: Dictionary in d.get("items", []):
				max_top = maxf(max_top, float(it["o"][1]) + float(it["box"][4]))
			if max_top == -INF:
				max_top = float(d.get("floor", 0.0)) + 2.5
			var lap: PackedVector3Array = PackedVector3Array()
			var ground: Dictionary = {}
			var lg: Array = d.get("lap_ground", [])
			for i: int in (d["lap"] as Array).size():
				var p: Vector3 = _v(d["lap"][i])
				lap.append(p)
				if i < lg.size():
					ground[p] = float(lg[i])
			var ns: PackedFloat32Array = PackedFloat32Array()
			for v: Variant in d.get("node_s", []):
				ns.append(float(v) if v != null else -1.0)
			var ctx: Dictionary = ai_run.score_context(nodes, hint, float(d.get("floor", 0.0)), ceiling, max_top, PackedFloat32Array(), ns, 0.0)
			var fl: float = float(d.get("floor", 0.0))
			var phys: Dictionary = {"ground": func(p: Vector3) -> float: return float(ground.get(p, fl))}
			var t1: int = Time.get_ticks_msec()
			var sc: Dictionary = ai_run.line_score(lap, ns, ctx, phys)
			print("%s/%s %d ms" % [src, str(d["id"]), Time.get_ticks_msec() - t1])
			out[src + "/" + str(d["id"])] = {"score": sc["score"], "counts": sc["counts"], "kink_max": sc["kink_max"], "ms": Time.get_ticks_msec() - t1, "from": str(d.get("line_from", ""))}
	var fw: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	fw.store_string(JSON.stringify(out, " "))
	fw.close()
	print("scored %d lines in %.1f s -> %s" % [out.size(), (Time.get_ticks_msec() - t0) / 1000.0, out_path])
	quit()
