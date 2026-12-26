extends Node
# In-game check of laps.gd (owner 2026-12-19: "can do 3, 4, 7, 8 integrate the already existing replay system to
# include the race mods stuff"). Flies a track by calling the TrackHandler's gate callback with the drone teleported
# into each opening: a full race and two more laps (best lap, best 3 in a row, race log), "back to last gate" (G),
# a practice section, and the game's replay (open, seek into the run, close). The owner's racemod files (times,
# layouts, prefs, laps, race log, the test track's ghost) are copied aside first and put back at the end.
# Log + shots in test/shots_laps/.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_laps/"
const TRACK: String = "builtin_mambo_sabbath_slalom_beginner"
const KEEP: Array = ["times.json", "layouts.json", "prefs.json", "laps.json", "race_log.json"]
var _lines: PackedStringArray = PackedStringArray()
var _fails: int = 0
var _mod: Node
var _handler: Node
var _backup: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()


func _log(t: String) -> void:
	_lines.append(t)
	print("[probe] ", t)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
	_log(("ok    " if ok else "FAIL  ") + what)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + label + ".jpg", 0.9)
	_log("shot " + label)


func _save_aside(ghost_path: String) -> void:
	for f: String in KEEP:
		var p: String = "user://racemod/" + f
		_backup[p] = FileAccess.get_file_as_bytes(p) if FileAccess.file_exists(p) else null
	_backup[ghost_path] = FileAccess.get_file_as_bytes(ghost_path) if FileAccess.file_exists(ghost_path) else null


func _put_back() -> void:
	for p: String in _backup:
		var data: Variant = _backup[p]
		if data == null:
			if FileAccess.file_exists(p):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
		else:
			var f: FileAccess = FileAccess.open(p, FileAccess.WRITE)
			f.store_buffer(data)
			f.close()
	_log("owner files put back: %d" % _backup.size())


func _player() -> Node3D:
	return get_tree().root.get_node("IngameMain").get_node("%Player") as Node3D


# One gate pass: the drone into the opening, then the handler's own callback.
func _pass(frames: Array, i: int, gap: float) -> void:
	var xf: Transform3D = (frames[i % frames.size()] as Dictionary)["xf"]
	var p: Node3D = _player()
	p.global_position = xf.origin
	_handler.call("_on_gate_passed")
	await _wait(gap)


func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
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
	var ingame: Node = get_tree().root.get_node("IngameMain")
	_handler = ingame.get_node("TrackHandler")
	var tracks: RefCounted = _mod.get("tracks")
	var laps: Node = _mod.get("laps")
	var course: Node3D = _mod.get("course")
	_check(laps != null, "laps node attached")
	_save_aside(str(tracks.call("_ghost_path", TRACK)))
	tracks.prefs["leaderboards"] = true
	tracks.prefs["mirror"] = false
	_mod.call("select_track", TRACK)
	await _wait(1.0)
	if str(_mod.call("shown_id")) != TRACK:
		_log("FAIL  could not select " + TRACK + "; shown " + str(_mod.call("shown_id")))
		_put_back()
		get_tree().quit()
		return
	var frames: Array = course.call("checkpoints")
	var g: int = frames.size()
	var nlaps: int = int(course.track.get("laps", 3))
	_log("track %s: %d gates, %d laps" % [TRACK, g, nlaps])
	var records_before: int = (tracks.call("records", TRACK) as Array).size()

	# --- 1: a full race, then two more laps on the rolling start, then a respawn
	gs.call("set_paused", false)
	_mod.call("start_race")
	await _wait(1.0)
	for k: int in nlaps * g + 1:
		await _pass(frames, k, 0.12 + 0.01 * float(k % 3))
	await _wait(0.3)
	var rec_after: int = (tracks.call("records", TRACK) as Array).size()
	_check(rec_after == mini(records_before + 1, 10) or rec_after == records_before + 1, "race finish recorded (%d -> %d)" % [records_before, rec_after])
	for k: int in range(1, 2 * g + 1):
		await _pass(frames, k, 0.12)
	await _wait(0.3)
	var sess: Array = laps.get("session")
	_check(sess.size() == nlaps + 2, "session laps %d (want %d): %s" % [sess.size(), nlaps + 2, str(sess.map(func(l: Dictionary) -> int: return int(l["ms"])))])
	var st: Dictionary = laps.call("stats", TRACK)
	_check(st.has("best_lap"), "best lap kept: %s" % str(st.get("best_lap", {})))
	_check(st.has("best3"), "best 3 in a row kept: %s" % str(st.get("best3", {})))
	await _shot("1_hud_laps")
	ingame.call("respawn")
	await _wait(0.5)
	var log_runs: Array = laps.get("_log")
	_log("race log runs: %d, last two: %s" % [log_runs.size(), str(log_runs.slice(maxi(0, log_runs.size() - 2)).map(func(r: Dictionary) -> String: return "%s %d passes carry=%s" % [r.get("end"), (r.get("passes") as Array).size(), str(r.get("carry"))]))])
	_check(log_runs.size() >= 2 and str((log_runs[-2] as Dictionary).get("end")) == "finish" and str((log_runs[-1] as Dictionary).get("end")) == "reset", "race log: a finished run then the carried-on run ended by the respawn")
	_check(FileAccess.file_exists("user://racemod/data/race_log.json"), "race log written")

	# --- 2: back to the last gate (G) makes the run practice
	_mod.call("start_race")
	await _wait(0.8)
	for k: int in 3:
		await _pass(frames, k, 0.15)
	_player().global_position += Vector3(0, 20, 0)
	laps.call("back_to_last_gate")
	await _wait(0.4)
	var want: Vector3 = ((frames[2] as Dictionary)["xf"] as Transform3D).origin
	_check(_player().global_position.distance_to(want) < 2.0, "back to gate 3: drone %.2f m from it" % _player().global_position.distance_to(want))
	_check(bool(laps.get("_assisted")), "run marked practice")
	await _shot("2_back_to_gate")
	var before: int = (tracks.call("records", TRACK) as Array).size()
	for k: int in range(3, nlaps * g + 1):
		await _pass(frames, k, 0.03)
	await _wait(0.3)
	_check((tracks.call("records", TRACK) as Array).size() == before, "practice run not recorded")

	# --- 3: section practice gates 2..4
	_check(bool(laps.call("start_section", 1, 3)), "section 2-4 started")
	await _wait(0.8)
	_check(str(_handler.call("loaded_track_id")).ends_with("#section"), "section loaded: " + str(_handler.call("loaded_track_id")))
	for k: int in range(1, 4):
		await _pass(frames, k, 0.2)
	await _wait(0.1)
	await _shot("3_section")
	await _wait(1.0)
	var sec: Dictionary = laps.get("section")
	_check(int(sec.get("count", 0)) == 1 and int(sec.get("last", 0)) > 0, "section timed: %s" % str(sec))
	_check(_handler.get("_race_started_at") == null, "section put back on its pad (reset)")

	# --- 4: the replay shows the race mod's state
	_mod.call("start_race")
	await _wait(1.0)
	for k: int in 2 * g:
		await _pass(frames, k, 0.35)
	await _wait(0.5)
	var msg: String = str(ingame.call("open_replay"))
	_log("open_replay: " + msg)
	var replay: Node = null
	for i: int in 100:
		await _wait(0.1)
		replay = ingame.get("_replay")
		if replay != null and replay.get("_track") != null:
			break
	_check(replay != null and replay.get("_track") != null, "replay open with its track built")
	if replay != null and replay.get("_track") != null:
		var dur: float = float(replay.get("_track").call("duration"))
		replay.call("_seek", dur - 0.35 * float(g) - 0.6)
		await _wait(0.3)
		var rs: Dictionary = laps.get("replay_state")
		_check(bool(laps.call("in_replay")), "laps follows the replay")
		_check(not (rs.get("run", {}) as Dictionary).is_empty(), "replayed run found: track %s, passed %s, next %s, lap %s" % [rs.get("track"), rs.get("passed"), rs.get("next"), rs.get("lap")])
		var gates: Array = laps.get("_replay_gates")
		var lit: int = 0
		for n: Variant in gates:
			if is_instance_valid(n) and (n as Node).get("_light") != null and ((n as Node).get("_light") as Node3D).visible:
				lit += 1
		_check(gates.size() == g and lit == 1, "replay gates %d, lit %d" % [gates.size(), lit])
		var held: Array = laps.get("_held")
		_check(not held.is_empty() and bool((held[0] as Node).get("hold")), "live gates held dark (%d)" % held.size())
		await _shot("4_replay")
		replay.call("_seek", 0.5)
		await _wait(0.3)
		rs = laps.get("replay_state")
		_log("replay at 0.5 s: run %s next %s" % [str(not (rs.get("run", {}) as Dictionary).is_empty()), rs.get("next")])
		await _shot("5_replay_early")
		var f0: int = Engine.get_process_frames()
		ingame.call("close_replay")
		await _wait(0.6)
		var hud0: Node = _mod.get("hud")
		_log("after close: frames %d, hud processing %s can_process %s mode %d in_tree %s, laps in_replay %s" % [Engine.get_process_frames() - f0,
			str(hud0.is_processing()), str(hud0.can_process()), hud0.process_mode, str(hud0.is_inside_tree()), str(laps.call("in_replay"))])
		hud0.call("_process", 0.016)
		_log("after a manual hud _process: title '%s' drone %s" % [str((hud0.get("_title") as Label).text), str((hud0.get("_drone_panel") as Control).visible)])
		_check(not bool(laps.call("in_replay")) and (laps.get("_replay_gates") as Array).is_empty(), "replay closed, its gates gone")
		var live_lit: int = 0
		var active: Variant = _handler.get("_active_track")
		if active is Dictionary:
			for n: Variant in (active as Dictionary).get("gates", []):
				if bool((n as Node).get("hold")):
					live_lit -= 100
				elif ((n as Node).get("_light") as Node3D).visible:
					live_lit += 1
		_check(live_lit == 1, "live race lights back (lit %d)" % live_lit)
		var hud: Node = _mod.get("hud")
		_log("hud after replay: visible %s title '%s' drone %s key '%s' in_replay %s paused %s has_track %s loaded %s shown %s" % [
			str(hud.get("visible")), str((hud.get("_title") as Label).text), str((hud.get("_drone_panel") as Control).visible),
			str(hud.get("_key")), str(laps.call("in_replay")), str(gs.call("is_paused") if gs.has_method("is_paused") else gs.get("is_paused")),
			str(_handler.call("has_track")), str(_handler.call("loaded_track_id")), str(_mod.call("shown_id"))])
		await _shot("6_after_replay")

	_handler.call("clear_current_track")
	_put_back()
	_log("DONE  fails %d" % _fails)
	await _wait(0.5)
	get_tree().quit()
