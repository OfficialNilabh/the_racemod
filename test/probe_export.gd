extends Node
# One export file for the game with and without the mod (owner 2026-12-25). In the game WITH the mod: every track is exported the way the button does it,
# read back by the mod and compared with the original (nothing lost, the game's fields gone again).  The files and the racing lines stay in
# test/line_qa/export/ for test/probe_vanilla.gd; the six tracks made of nothing but gates (RaceGOW 6) also go to vanilla/races/ for the zip (tools/make_zip.py --vanilla).
#   python tools/qa_line_run.py --run export --mode export --script test/probe_export.gd
var cfg: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _fails: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(OUT + "races")
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 120

func _log(text: String) -> void:
	_lines.append(text)
	print("[export] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log_export.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
	_log(("ok   " if ok else "FAIL ") + what)

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _points(a: Variant) -> Array:
	var out: Array = []
	for p: Vector3 in a:
		out.append([snappedf(p.x, 0.001), snappedf(p.y, 0.001), snappedf(p.z, 0.001)])
	return out

# A track as text without the things that belong to one player's copy.
func _bare(t: Dictionary) -> String:
	var c: Dictionary = t.duplicate(true)
	for k: String in ["_file", "builtin", "created", "order", "version", "id"]:
		c.erase(k)
	return JSON.stringify(c, "", true)

func _write(path: String, text: String) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _run() -> void:
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(1.0)
	gs.call("set_paused", true)
	await _wait(0.8)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(1.0)
	var course: Node3D = mod.get("course")
	var tracks: RefCounted = mod.get("tracks")
	for f: String in DirAccess.get_files_at(OUT + "races"):
		DirAccess.remove_absolute(OUT + "races/" + f)
	var lines: Dictionary = {}
	var kinds: Dictionary = {}
	var bad: int = 0
	var n: int = 0
	for t: Dictionary in tracks.call("all_tracks"):
		if not bool(t.get("builtin", false)):
			continue
		var id: String = str(t["id"])
		mod.call("select_track", id)
		await _wait(0.35)
		mod.call("export_track", t, OUT + "races/" + id + ".json")
		var text: String = FileAccess.get_file_as_string(OUT + "races/" + id + ".json")
		var file: Dictionary = JSON.parse_string(text)
		var back: Dictionary = tracks.call("_read", OUT + "races/" + id + ".json")
		var same: bool = not back.is_empty() and _bare(back) == _bare(t) and tracks.call("layout_hash", back) == tracks.call("layout_hash", t)
		var clean: bool = not (back.has("data") or back.has("map_id") or back.has("vehicle_id") or back.has("author_time_ms"))
		var passes: int = (course.call("checkpoints") as Array).size()
		var gates: Array = file["data"]["gates"]
		if not same or not clean or gates.size() != passes:
			bad += 1
			_log("FAIL %s: same %s, fields gone %s, %d gates for %d passes" % [id, same, clean, gates.size(), passes])
		for g: Dictionary in gates:
			kinds[g["type"]] = int(kinds.get(g["type"], 0)) + 1
		var guide: Node3D = course.get("guide")
		lines[str(file["name"])] = {"id": id, "run": _points(guide.get("run_points")), "loop": _points(guide.get("loop_points"))}
		if id.begins_with("builtin_racegow_2026_s6t"):
			DirAccess.make_dir_recursive_absolute("D:/ClaudeProjects/zone-racemod/vanilla/races")
			_write("D:/ClaudeProjects/zone-racemod/vanilla/races/%s.json" % str(file["name"]).validate_filename(), text)
		n += 1
	_check(bad == 0, "%d tracks exported and read back by the mod, %d not the same" % [n, bad])
	_check(lines.size() == n, "%d different names" % lines.size())
	_log("gates of the game in them: %s" % [kinds])
	_write(OUT + "lines.json", JSON.stringify(lines))
	_log("DONE, %d failed" % _fails)
	_write(OUT + "done_%s.json" % cfg["mode"], "{}")
	get_tree().quit()
