extends Node
# The mod's tracks on the game's online leaderboards (godot/racemod/online.gd): the live lists are read, runs are only caught, never sent.
#   python tools/qa_line_run.py --run onlinemod --mode online --script test/probe_online.gd
var cfg: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _fails: int = 0

class Spy extends RefCounted:
	var real: Object
	var runs: Array = []
	func get_race_tracks(m: String, h: String, cb: Callable) -> int:
		return real.call("get_race_tracks", m, h, cb)
	func get_leaderboard(id: int, t: String, cb: Callable) -> int:
		return real.call("get_leaderboard", id, t, cb)
	func post_race_run(id: int, data: Variant, cb: Callable) -> int:
		runs.append([id, data])
		cb.call("Invalid response", null)
		return OK

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(OUT + "shots")
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 120

func _log(text: String) -> void:
	_lines.append(text)
	print("[online] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log_online.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
	_log(("ok   " if ok else "FAIL ") + what)

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_jpg(OUT + "shots/%s.jpg" % label, 0.92)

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
	var online: Node = mod.get("online")
	_check(not online.call("on"), "a test run is kept off the server")
	var spy: Spy = Spy.new()
	spy.real = online.get("api")
	online.set("api", spy)
	online.set("_off", false)
	mod.call("set_pref", "leaderboards", true)
	gs.call("set_paused", true)
	await _wait(0.8)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	mod.call("select_track", "builtin_multigp_gq_2026")
	await _wait(8.0)
	var tracks: RefCounted = mod.get("tracks")
	var course: Node3D = mod.get("course")
	var all: Array = (tracks.call("all_tracks") as Array).filter(func(t: Dictionary) -> bool: return bool(t.get("builtin", false)))
	var t0: int = Time.get_ticks_usec()
	var missing: Array = all.filter(func(t: Dictionary) -> bool: return (online.call("race_of", t) as Dictionary).is_empty()).map(func(t: Dictionary) -> String: return t["name"])
	_check(online.get("_list_state") == "ok" and missing.is_empty(), "%d of %d tracks stand on the server with the same gates, %.1f ms to compare; without: %s" % [all.size() - missing.size(), all.size(), float(Time.get_ticks_usec() - t0) / 1000.0, missing])
	_log("boards read: %d" % (online.get("_boards") as Dictionary).size())
	var rows: Variant = online.call("rows", course.get("track"))
	_check(rows is Array and not (rows as Array).is_empty(), "rows of the track on show: %s" % [rows])
	await _shot("page")
	var api: Object = (get_tree().root.get_node("IngameMain/TrackHandler") as Node).get("api")
	var id: String = "builtin_multigp_gq_2026"
	var data: Dictionary = {"time_ms": 61000, "type": "race", "is_dnf": false, "gates_passed": 3, "gate_times_ms": [0, 1000, 2000], "vehicle_id": "5in_racer", "vehicle_settings": {"thrust": 1}, "rates": {}}
	mod.call("start_race")
	await _wait(1.5)
	var rec: Dictionary = (get_tree().root.get_node("IngameMain/TrackHandler") as Node).get("_dynamic_track")
	_check((rec["medals"] as Array).size() == 4 and rec["world_record"] is Dictionary and rec["personal_best"] is Dictionary, "the race knows its medals %s, the record and the best" % [(rec["medals"] as Array).map(func(m: Dictionary) -> String: return "%s %d" % [m["id"], m["time_ms"]])])
	api.call("post_race_run", id, data.duplicate(true), Callable())
	_check(spy.runs.size() == 1, "a Ranked run goes to the server")
	if spy.runs.size() == 1:
		_check(spy.runs[0][0] is int and float(spy.runs[0][1]["vehicle_settings"].get("thrust", 0)) == 6945.0, "as race %s, with the locked drone (thrust %s)" % [spy.runs[0][0], spy.runs[0][1]["vehicle_settings"].get("thrust")])
	var broken: Dictionary = data.duplicate(true)
	broken["is_dnf"] = true
	api.call("post_race_run", id, broken, Callable())
	_check(spy.runs.size() == 2 and spy.runs[1][1]["is_dnf"], "a run broken off too, as the game does")
	api.call("post_race_run", id + "#section", data.duplicate(true), Callable())
	_check(spy.runs.size() == 2, "a flown section does not")
	mod.call("set_pref", "leaderboards", false)
	await _wait(0.3)
	api.call("post_race_run", id, data.duplicate(true), Callable())
	_check(spy.runs.size() == 2, "a practice run does not")
	mod.call("set_pref", "leaderboards", true)
	# One lap: a race of its own on the server, of every track that isn't one lap long anyway (owner 2026-12-31).
	var one: Array = all.filter(func(t: Dictionary) -> bool: return int(t["laps"]) != 1 and not (online.call("race_of", online.call("_track", str(t["id"]) + "~1lap")) as Dictionary).is_empty()).map(func(t: Dictionary) -> String: return t["id"])
	_check(one.size() == all.filter(func(t: Dictionary) -> bool: return int(t["laps"]) != 1).size(), "1 lap online: %d tracks" % one.size())
	# The old races of RaceGOW 5 Track 4 and 5 (95, 96: gates in the wrong order) are hidden; their owner still gets them in the list.
	for t: Dictionary in all:
		if str(t["name"]) in ["RaceGOW 5 Track 4", "RaceGOW 5 Track 5"]:
			_check(int((online.call("race_of", t) as Dictionary).get("id", 0)) in [171, 172], "%s is race %s" % [t["name"], (online.call("race_of", t) as Dictionary).get("id")])
	var three: int = spy.runs[0][0]
	gs.call("set_paused", true)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	mod.call("set_pref", "race_laps", 1)
	mod.call("select_track", id)
	await _wait(4.0)
	var race1: Dictionary = online.call("race_of", course.get("track"))
	_check(str(mod.call("shown_id")) == id + "~1lap" and int(race1.get("laps", 0)) == 1 and int(race1.get("id", three)) != three, "1 lap on show is race %s, %s" % [race1.get("id"), race1.get("name")])
	_log("     rows %s, tips %s" % [online.call("rows", course.get("track")), (mod.get("page").get("_laps_buttons") as Array).map(func(b: Button) -> String: return b.tooltip_text)])
	await _shot("page_1lap")
	mod.call("start_race")
	await _wait(1.0)
	api.call("post_race_run", str(mod.call("shown_id")), data.duplicate(true), Callable())
	_check(spy.runs.size() == 3 and spy.runs[2][0] == int(race1["id"]), "its run goes to that race")
	gs.call("set_paused", true)
	mod.call("select_track", "builtin_racegow_2025_s5t4")
	await _wait(0.5)
	api.call("post_race_run", str(mod.call("shown_id")), data.duplicate(true), Callable())
	_check(spy.runs.size() == 4 and spy.runs[3][0] == 160, "one lap of RaceGOW 5 Track 4 goes to race %s" % spy.runs[-1][0])
	spy.runs.pop_back()
	mod.call("set_pref", "mirror", true)
	mod.call("select_track", id)
	await _wait(0.5)
	api.call("post_race_run", str(mod.call("shown_id")), data.duplicate(true), Callable())
	_check(spy.runs.size() == 3 and str(mod.call("shown_id")).ends_with("~mirror~1lap"), "one mirrored lap too")
	mod.call("set_pref", "race_laps", 0)
	spy.runs.pop_back()
	mod.call("set_pref", "mirror", true)
	gs.call("set_paused", true)
	mod.call("select_track", id)
	await _wait(0.5)
	api.call("post_race_run", str(mod.call("shown_id")), data.duplicate(true), Callable())
	_check(spy.runs.size() == 2 and str(mod.call("shown_id")) != id, "a mirrored track does not (%s)" % mod.call("shown_id"))
	_check(online.call("rows", course.get("track")) == null, "and shows the times of this PC")
	mod.call("set_pref", "mirror", false)
	online.set("signed_in", func() -> bool: return false)
	mod.call("select_track", id)
	await _wait(0.6)
	_check(online.call("rows", course.get("track")) == null and (mod.call("board_records", course.get("track")) as Array).size() >= 1, "without Steam the times of this PC are shown")
	await _shot("page_offline")
	online.set("signed_in", func() -> bool: return true)
	# the board on the court, with the server's rows
	mod.get("page").set("visible", false)
	await _wait(1.5)
	var b: Node3D = mod.get("board")
	var spot: Dictionary = (b.get("_stands") as Dictionary)["tennis1"].get("spot")
	var at_: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(float(spot["yaw"]))), Vector3(spot["pos"][0], spot["pos"][1], spot["pos"][2]))
	var w: float = float(spot["width"])
	mod.get("overview").call("fly_to", at_ * Vector3(0.2 * w, 0, 0.95 * w), at_.origin, 50.0, true)
	await _wait(1.5)
	await _shot("board")
	_log("DONE, %d failed" % _fails)
	var f: FileAccess = FileAccess.open(OUT + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	get_tree().quit()
