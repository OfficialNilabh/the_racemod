extends Node
# Builder r5 (2026-12-22): the drawn-line refit's inputs (editor.gd refit_capture) on the edits QA r5 timed slow - F on
# champs 2025 slot 12 and io 2026 slot 6 (line_stress), a flag's side on gq 2026 and kitahama 2025 (perf, drawn) - with
# the editor's synchronous time per op, so _refit_stretch can be timed and compared headless
# (test/checkproj/tests/refit_ab.gd). Writes work/r5b/refit/<label>.txt (zstd var text). Edit copies only, discarded.
const OUT: String = "D:/ClaudeProjects/zone-racemod/work/r5b/refit/"
const CASES: Array = [
	["builtin_multigp_champs_2025", "flip", [12, 2, 13]],
	["builtin_multigp_io_2026_main_stage", "flip", [6, 7, 13, 18]],
	["builtin_multigp_gq_2026", "flagside", []],
	["builtin_jdl_2025_r1_kitahama", "flagside", []],
	["builtin_cdra_qualifier_2025_27", "flip", [2, 5]],
]

var _mod: Node
var _course: Node3D
var _lines: PackedStringArray = PackedStringArray()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	_go.call_deferred()


func _log(t: String) -> void:
	_lines.append(t)
	print("[refit] ", t)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _go() -> void:
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	_mod = get_tree().root.get_node("ZRaceMod").get_node_or_null("Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(_mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	await _wait(3.0)
	_course = _mod.get("course")
	var tracks: RefCounted = _mod.get("tracks")
	(tracks.get("prefs") as Dictionary)["ai_line"] = false
	gs.call("set_paused", true)
	await _wait(1.0)
	for c: Array in CASES:
		await _case(str(c[0]), str(c[1]), c[2])
	_log("DONE")
	get_tree().quit()


func _save(label: String, ed: Control, ms: float) -> void:
	var cap: Array = ed.get("refit_capture")
	var tot: float = 0.0
	for r: Dictionary in cap:
		tot += float(r["ms"])
	_log("%s: op %.0f ms, %d stretches re-laid, refit %.0f ms %s" % [label, ms, cap.size(), tot, str(cap.map(func(r: Dictionary) -> String: return "%.0f%s" % [float(r["ms"]), "" if bool(r["ok"]) else "!"]))])
	var f: FileAccess = FileAccess.open_compressed(OUT + label + ".txt", FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_string(var_to_str({"label": label, "op_ms": ms, "cap": cap}))
	f.close()
	cap.clear()


func _case(id: String, kind: String, slots: Array) -> void:
	if id.contains("gq_2025_spring") or id.contains("gq_2025_summer") or id.begins_with("user_"):
		_log("REFUSED " + id)
		return
	var t0: Dictionary = (_mod.get("tracks") as RefCounted).call("get_track", id)
	_mod.call("select_zone", str(t0.get("zone", "large")))
	_mod.call("select_track", id)
	await _wait(0.5)
	_mod.call("open_editor", false, id)
	await _wait(2.0)
	var ed: Control = _mod.get("editor")
	if ed == null or not ed.visible:
		_log("FAIL open editor " + id)
		return
	ed.set("_autosave_wait", 1.0e9)
	ed.call("_curve_ensure")
	await _wait(2.0)
	ed.set("refit_capture_on", true)
	(ed.get("refit_capture") as Array).clear()
	var route: Array = (ed.get("track") as Dictionary).get("route", [])
	var label0: String = id.trim_prefix("builtin_")
	if kind == "flip":
		for g: int in slots:
			if g >= route.size() or (route[g] as Dictionary).has("mark"):
				continue
			ed.set("_autosave_wait", 1.0e9)
			var t: int = Time.get_ticks_usec()
			ed.call("_flip_slot", g)
			var ms: float = float(Time.get_ticks_usec() - t) / 1000.0
			_save("%s_flip%d" % [label0, g], ed, ms)
			await _wait(0.5)
			ed.call("undo")
			await _wait(0.5)
			(ed.get("refit_capture") as Array).clear()
	else:
		var n: int = route.size()
		var fslot: int = -1
		for k: int in n:
			if (route[(n / 2 + k) % n] as Dictionary).has("mark"):
				fslot = (n / 2 + k) % n
				break
		if fslot >= 0:
			for mv: Array in [["move", "360"], ["side", "left" if str((route[fslot] as Dictionary).get("side", "right")) == "right" else "right"]]:
				ed.set("_autosave_wait", 1.0e9)
				var t2: int = Time.get_ticks_usec()
				ed.call("_choose_move", fslot, mv[0], mv[1])
				var ms2: float = float(Time.get_ticks_usec() - t2) / 1000.0
				_save("%s_flag%d_%s" % [label0, fslot, mv[0]], ed, ms2)
				await _wait(0.5)
	ed.set("refit_capture_on", false)
	ed.call("_cancel_drag")
	ed.set("dirty", true)
	_mod.call("close_editor", "", false)
	for i2: int in 3:
		await get_tree().process_frame
	await _wait(1.0)
