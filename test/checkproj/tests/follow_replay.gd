extends SceneTree
# Line QA r4: replays flights (tools/qa_line_tracker_check.py writes follow_flights.json) through the real
# guide.gd tracker: per call reset_follow() where G was pressed, then set_progress(next, true, drone); records
# guide._follow_s. Writes follow_answers.json.

func _init() -> void:
	var f: FileAccess = FileAccess.open("res://follow_flights.json", FileAccess.READ)
	var data: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	var G: GDScript = load("res://racemod/guide.gd")
	var out: Array = []
	for ln: Dictionary in data["lines"]:
		var g: Node3D = G.new()
		var pts: PackedVector3Array = PackedVector3Array()
		for q: Array in ln["P"]:
			pts.append(Vector3(q[0], q[1], q[2]))
		var ss: PackedFloat32Array = PackedFloat32Array()
		for v: float in ln["S"]:
			ss.append(v)
		var gs: PackedFloat32Array = PackedFloat32Array()
		for v: float in ln["G"]:
			gs.append(v)
		g.loop_points = pts
		g.loop_s = ss
		g.gate_s = gs
		g.lap_length = float(ln["lap"])
		g.set("_hint", float(ln["hint"]))
		var answers: Array = []
		for fl: Array in ln["flights"]:
			g.set("_follow_key", Vector2i(-9, -9))
			g.set("_follow_s", -1e9)
			g.set("_follow_p", Vector3.ZERO)
			g.set("_follow_dir", Vector3.ZERO)
			g.set("_follow_reset", false)
			var row: Array = []
			for c: Array in fl:
				if int(c[4]) == 1:
					g.reset_follow()
				g.set_progress(int(c[3]), true, Vector3(c[0], c[1], c[2]))
				row.append(float(g.get("_follow_s")))
			answers.append(row)
		out.append(answers)
		g.free()
	var w: FileAccess = FileAccess.open("res://follow_answers.json", FileAccess.WRITE)
	w.store_string(JSON.stringify({"lines": out}))
	w.close()
	print("follow replay: ", out.size(), " lines")
	quit()
