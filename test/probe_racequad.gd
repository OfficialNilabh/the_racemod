extends Node
# In-game check of the racing quad (owner 2026-12-30: "for the racing quad go with 463g for weight and up the thrust until the T - W ratio is
# 15:1"): in Ranked every 5 inch race flies it, on the live drone and in what the engine pushes at full throttle; the other drones,
# Practice and free flight keep their own values; the fingerprints best times hang on are written down to compare two versions.
#   map_kowloon/.venv/Scripts/python.exe tools/clean_run.py --run quad --mode quad --script test/probe_racequad.gd
# Writes test/line_qa/<run>/log_<mode>.txt and hashes.json.
var Game: GDScript                       # the mod's game.gd: its pack is mounted after this script is read
var cfg: Dictionary = {}
var out: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _fails: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	out = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	_run.call_deferred()


func _process(_delta: float) -> void:
	Engine.max_fps = 90


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _note(what: String) -> void:
	_lines.append("      " + what)
	var f: FileAccess = FileAccess.open(out + "log_%s.txt" % cfg["mode"], FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()


func _check(ok: bool, what: String) -> void:
	_fails += 0 if ok else 1
	_lines.append(("ok    " if ok else "FAIL  ") + what)
	var f: FileAccess = FileAccess.open(out + "log_%s.txt" % cfg["mode"], FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()


# [weight in g by the body's mass, thrust in g by the engine at full throttle standing still, both by the drone's values]
func _live(p: Node) -> Array:
	if not (p.get("_SETTINGS") is Dictionary):
		return [0.0, 0.0, 0.0, 0.0]
	var s: Dictionary = (p.get("_SETTINGS") as Dictionary)["adjustable_settings"]
	var v: Vector3 = p.get("linear_velocity")
	p.set("linear_velocity", Vector3.ZERO)
	var push: float = float(p.call("get_thrust_at_rpm", 22.2 * 1400.0)) / 9.8 * 1000.0
	p.set("linear_velocity", v)
	return [roundf(float(p.get("mass")) * 1000.0), roundf(push), float(s["weight"]), float(s["thrust"])]


func _run() -> void:
	await _wait(2.0)
	Game = load("res://racemod/game.gd")
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(2.0)
	var ig: Node = get_tree().root.get_node("IngameMain")
	var tracks: RefCounted = mod.get("tracks")
	var hashes: Dictionary = {}
	for t: Dictionary in tracks.call("all_tracks"):
		hashes[str(t["id"])] = tracks.call("layout_hash", t)
	var f: FileAccess = FileAccess.open(out + "hashes.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(hashes, "\t", true))
	f.close()
	mod.call("set_pref", "race_laps", 0)
	mod.call("set_pref", "mirror", false)
	_note("fingerprints written")
	gs.set("selected_vehicle_id", "5in_racer")
	var p: Node = ig.get_node("%Player")
	p.call("reload_vehicle")
	gs.call("set_paused", false)
	for k: int in 40:
		await _wait(0.25)
		if p.get("_SETTINGS") is Dictionary:
			break
	_note("player %s, settings %s" % [p, p.get("_SETTINGS") is Dictionary])
	var free: Array = _live(p)
	_check(free[2] == 480.0 and free[3] == 6000.0, "free flight with the 5 inch racer before: %s" % [free])
	mod.call("set_pref", "leaderboards", true)
	var n: Dictionary = {}
	var bad: int = 0
	for t: Dictionary in tracks.call("all_tracks"):
		gs.call("set_paused", true)
		mod.call("select_track", str(t["id"]))
		mod.call("start_race")
		await _wait(0.15)
		p = ig.get_node("%Player")
		var id: String = Game.call("vehicle_id")
		var stock: Dictionary = Game.call("vehicle_specs", id)
		var want: Array = [463.0, 6945.0] if id == "5in_racer" else [float(stock["weight"]), float(stock["thrust"])]
		var got: Array = _live(p)
		n[id] = int(n.get(id, 0)) + 1
		if not (got[0] == want[0] and absf(got[1] - want[1]) < 2.0 and got[2] == want[0] and got[3] == want[1]) or (id == "5in_racer" and absf(got[1] / got[0] - 15.0) > 0.01):
			bad += 1
			_check(false, "%s, %s: %s instead of %s" % [t["id"], id, got, want])
		if str(t["id"]) in ["builtin_multigp_gq_2026", "builtin_mambo_training_beginner"]:
			var hud: Node = mod.get("hud").get("_drone_stats")
			_check(str(hud.get("text")).contains("463 g") and str(hud.get("text")).contains("6945 g") and str(hud.get("text")).ends_with("15.0"), "the HUD says: %s" % hud.get("text"))
	_check(bad == 0, "Ranked, drones of all tracks %s, %d wrong; last one live %s" % [n, bad, _live(p)])
	gs.call("set_paused", true)
	mod.call("select_track", "builtin_multigp_gq_2026")
	mod.call("start_race")
	await _wait(1.0)
	_check(_live(ig.get_node("%Player"))[0] == 463.0, "Ranked: %s" % [_live(ig.get_node("%Player"))])
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_jpg(out + "ranked.jpg", 0.92)
	ig.get_node("TrackHandler").call("clear_current_track")
	await _wait(0.6)
	_check(_live(ig.get_node("%Player")) == free, "free flight after it: %s" % [_live(ig.get_node("%Player"))])
	mod.call("set_pref", "leaderboards", false)
	gs.call("set_paused", true)
	mod.call("start_race")
	await _wait(0.6)
	_check(_live(ig.get_node("%Player")) == free, "Practice keeps the pilot's own drone: %s" % [_live(ig.get_node("%Player"))])
	mod.call("set_pref", "leaderboards", true)
	var fresh: Dictionary = tracks.call("default_drone_class", "5inch")
	_check(float(fresh["specs"]["weight"]) == 463.0 and float(fresh["specs"]["thrust"]) == 6945.0 and float(fresh["specs"]["top_speed"]) == 200.0, "a new 5 inch track starts with it")
	_check(true, "DONE  fails %d" % _fails)
	var done: FileAccess = FileAccess.open(out + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	done.store_string("{}")
	done.close()
	get_tree().quit()
