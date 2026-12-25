extends SceneTree
# Builder r6 2026-12-22: ai_run.bumpiness / no_bumpier on line QA dumps (built lap from <built>/tracks, flown lap from
# <ai>/ai), to compare with work/r6_tie/bump2.py. Args: -- <built_run> <ai_run>
const QA: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/"

func _lap(path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var d: Variant = JSON.parse_string(f.get_as_text())
	return d if d is Dictionary else {}


func _pts(a: Array) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for p: Variant in a:
		out.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	return out


func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var built_run: String = args[0] if args.size() > 0 else "b14"
	var ai_run: String = args[1] if args.size() > 1 else "r6"
	var AI: GDScript = load("res://racemod/ai_run.gd")
	var t0: int = Time.get_ticks_msec()
	var n: int = 0
	var worst_ms: int = 0
	for f: String in DirAccess.get_files_at(QA + ai_run + "/ai"):
		var a: Dictionary = _lap(QA + ai_run + "/ai/" + f)
		if a.is_empty() or not bool(a.get("flown", false)):
			continue
		var b: Dictionary = _lap(QA + built_run + "/tracks/" + f)
		if b.is_empty():
			continue
		var hint: float = float(a["hint"])
		var t1: int = Time.get_ticks_msec()
		var ma: Dictionary = AI.bumpiness(_pts(a["lap"]), hint)
		var mb: Dictionary = AI.bumpiness(_pts(b["lap"]), hint)
		worst_ms = maxi(worst_ms, Time.get_ticks_msec() - t1)
		print("%-40s built %s | flown %s | %s" % [str(a["id"]).trim_prefix("builtin_"), str(mb), str(ma), "no bumpier" if AI.no_bumpier(ma, mb, hint) else "BUMPIER"])
		n += 1
	print("bump check: %d lines, %d ms, worst pair %d ms" % [n, Time.get_ticks_msec() - t0, worst_ms])
	quit()
