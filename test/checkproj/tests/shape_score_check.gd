extends SceneTree
# Line QA r4: ai_run.shape_score (the in-game "is the AI line worse than the built one" score) on dumped laps, printed
# per line as kinks/tight/zigzag/oblique so tools can compare with qa_line_metrics.py. Args: <run> <src>

func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var dir: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/%s/" % [args[0], args[1] if args.size() > 1 else "tracks"]
	var AI: GDScript = load("res://racemod/ai_run.gd")
	var out: Dictionary = {}
	for f: String in DirAccess.get_files_at(dir):
		if not f.ends_with(".json"):
			continue
		var d: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir + f))
		var lap: PackedVector3Array = PackedVector3Array()
		for q: Array in d.get("lap", []):
			lap.append(Vector3(q[0], q[1], q[2]))
		if lap.size() < 8:
			continue
		var gates: Array = []
		for nd: Dictionary in d.get("nodes", []):
			if str(nd.get("type")) != "cp" or not nd.has("size"):
				continue
			var dv: Array = nd["dir"]
			var pv: Array = nd["pos"]
			var sz: Array = nd["size"]
			gates.append({"pos": Vector3(pv[0], pv[1], pv[2]), "dir": Vector3(dv[0], dv[1], dv[2]), "half": Vector2(sz[0], sz[1]) * 0.5})
		var sc: Dictionary = AI.shape_score(lap, gates, float(d["hint"]))
		out[f.trim_suffix(".json")] = sc
	var w: FileAccess = FileAccess.open("res://shape_scores.json", FileAccess.WRITE)
	w.store_string(JSON.stringify(out))
	w.close()
	quit()
