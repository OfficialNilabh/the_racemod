extends Node
# Builder r5 (2026-12-22): saves the racing line's inputs (course.line_context, without the scripts) of every track,
# and of the perf probe's editor ops (test/line_qa/r5/probe_perf.gd, edit copies, discarded), so the guide can be
# timed and compared headless (test/checkproj/tests/states_ab.gd). Writes work/r5b/ctx/<label>.txt (zstd var text:
# {"ctx", "gates", "drawn", "label"}). Saves no track; tools/qa_line_probe_run.py puts user data back.
const OUT: String = "D:/ClaudeProjects/zone-racemod/work/r5b/ctx/"
const EDIT_TRACKS: Array = ["builtin_jdl_2025_r1_kitahama", "builtin_multigp_io_2025_main_stage", "builtin_multigp_champs_2025",
	"builtin_jdl_2025_r2_misato", "builtin_multigp_gq_2026", "builtin_multigp_io_2026_main_stage", "builtin_racegow_2025_s5t3",
	"builtin_multigp_gq_2024_spring", "builtin_jdl_2024_r1_kitahama"]

var _mod: Node
var _course: Node3D
var _lines: PackedStringArray = PackedStringArray()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	_go.call_deferred()


func _log(t: String) -> void:
	_lines.append(t)
	print("[ctx] ", t)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _dump(label: String) -> void:
	var ctx: Dictionary = _course.call("line_context")
	var c2: Dictionary = {}
	for k: String in ["spawn", "spawn_dir", "nodes", "hint", "floor", "ceiling", "tops", "frames", "run_up"]:
		c2[k] = ctx.get(k)
	var gates: Array = []
	var route: Array = ctx.get("route", [])
	for slot: int in route.size():
		var e: Variant = route[slot]
		if not (e is Dictionary) or (e as Dictionary).has("mark") or bool((e as Dictionary).get("off", false)):
			continue
		var fr: Dictionary = _course.call("checkpoint_frame", e)
		if fr.is_empty():
			continue
		gates.append({"xf": fr["xf"], "size": fr["size"], "either": bool((e as Dictionary).get("either", false)), "slot": slot})
	var rec: Dictionary = {"label": label, "ctx": c2, "gates": gates, "drawn": bool(_course.call("curve_on"))}
	var f: FileAccess = FileAccess.open_compressed(OUT + label + ".txt", FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_string(var_to_str(rec))
	f.close()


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
	var prefs: Dictionary = tracks.get("prefs")
	prefs["ai_line"] = false
	var ai: Variant = _mod.get("ai")
	if ai != null and (ai as Object).has_method("cancel"):
		(ai as Object).call("cancel")
	gs.call("set_paused", false)
	var all: Array = tracks.call("all_tracks")
	var n: int = 0
	for t: Dictionary in all:
		var id: String = str(t.get("id"))
		_mod.call("select_track", id)
		await get_tree().process_frame
		await get_tree().process_frame
		if str(_mod.call("shown_id")) != id:
			_log("FAIL select " + id)
			continue
		_dump(id)
		n += 1
	_log("tracks dumped %d of %d" % [n, all.size()])
	gs.call("set_paused", true)
	await _wait(1.0)
	for id2: String in EDIT_TRACKS:
		await _edit_track(id2)
	_log("DONE")
	get_tree().quit()


func _op(ed: Control, label: String, fn: Callable) -> void:
	ed.set("_autosave_wait", 1.0e9)
	await get_tree().process_frame
	var t: int = Time.get_ticks_usec()
	fn.call()
	var sync_ms: float = float(Time.get_ticks_usec() - t) / 1000.0
	ed.set("_autosave_wait", 1.0e9)
	await _wait(0.3)
	_dump(label)
	_log("%s sync %.0f ms" % [label, sync_ms])


func _edit_track(id: String) -> void:
	if id.contains("gq_2025_spring") or id.contains("gq_2025_summer") or id.begins_with("user_"):
		_log("REFUSED " + id)
		return
	var tr0: RefCounted = _mod.get("tracks")
	var t0: Dictionary = tr0.call("get_track", id)
	_mod.call("select_zone", str(t0.get("zone", "large")))
	_mod.call("select_track", id)
	await _wait(0.5)
	_mod.call("open_editor", false, id)
	await _wait(2.0)
	var ed: Control = _mod.get("editor")
	if ed == null or not ed.visible:
		_log("FAIL open editor " + id)
		return
	var t: Dictionary = ed.get("track")
	var route: Array = t.get("route", [])
	var items: Array = t.get("items", [])
	var n: int = route.size()
	var gslot: int = -1
	var fslot: int = -1
	for k: int in n:
		var e: Dictionary = route[(n / 2 + k) % n]
		if e.has("mark"):
			if fslot < 0:
				fslot = (n / 2 + k) % n
		elif gslot < 0 and int(e.get("item", -1)) >= 0:
			gslot = (n / 2 + k) % n
	var p0: String = "edit__" + id + "__"
	_dump(p0 + "00_open")
	if gslot >= 0:
		var gi: int = int((route[gslot] as Dictionary)["item"])
		var p: Array = (items[gi] as Dictionary).get("pos", [0, 0, 0])
		await _op(ed, p0 + "01_move", func() -> void: ed.call("_set_place", gi, Vector2(float(p[0]) + 1.0, float(p[2]))))
		await _op(ed, p0 + "02_undo", func() -> void: ed.call("undo"))
		await _op(ed, p0 + "03_flip", func() -> void: ed.call("_flip_slot", gslot))
		await _op(ed, p0 + "04_undo", func() -> void: ed.call("undo"))
		await _op(ed, p0 + "05_dirback", func() -> void: ed.call("_choose_move", gslot, "dir", "back"))
		await _op(ed, p0 + "06_dirauto", func() -> void: ed.call("_choose_move", gslot, "dir", "auto"))
		await _op(ed, p0 + "07_splits", func() -> void: ed.call("_choose_move", gslot, "entry", "split_s"))
		await _op(ed, p0 + "08_entryauto", func() -> void: ed.call("_choose_move", gslot, "entry", "auto"))
	if fslot >= 0:
		await _op(ed, p0 + "09_flag360", func() -> void: ed.call("_choose_move", fslot, "move", "360"))
		await _op(ed, p0 + "10_flagside", func() -> void: ed.call("_choose_move", fslot, "side", "left" if str((route[fslot] as Dictionary).get("side", "right")) == "right" else "right"))
		await _op(ed, p0 + "11_flagauto", func() -> void: ed.call("_choose_move", fslot, "move", "auto"))
	ed.call("_cancel_drag")
	ed.set("dirty", true)
	_mod.call("close_editor", "", false)
	for i2: int in 3:
		await get_tree().process_frame
	await _wait(1.0)
