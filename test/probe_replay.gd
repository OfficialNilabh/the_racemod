extends Node
# In-game check of the race in the game's replay (racemod/replay.gd, owner 2026-12-30). The drone is carried along the racing
# line in the game's own race the way the owner flies: many starts, most given up after a few seconds, 1-lap races finished and
# flown on, another court, an own track that is changed before the replay is opened, a section. What the race showed is noted
# at every picture; then the game's replay is put to hundreds of those moments and has to show the same: the race, the lit gate,
# the lit flags, the lap, the timer, the finish time. The same again from a saved replay file, and a real video with sound.
#   map_kowloon/.venv/Scripts/python.exe tools/clean_run.py --run replay --mode replay --script test/probe_replay.gd [--set video=0]
# Writes test/line_qa/<run>/log_<mode>.txt, shots/ and videos/.
const A: String = "builtin_cdra_2024_25_qualifier"
const B: String = "builtin_dis_utt11_2025"
const TRIES: int = 500

var cfg: Dictionary = {}
var out: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _fails: int = 0
var _mod: Node
var _ig: Node
var _th: Node
var _gs: Node
var _laps: Node
var _course: Node3D
var _player: RigidBody3D
var _pts: PackedVector3Array = PackedVector3Array()
var _s: PackedFloat32Array = PackedFloat32Array()
var _at: float = 0.0
var _i: int = 0
var _pace: float = 0.0
var _on: bool = false
var _notes: Array = []                       # what the race showed: [unix, signature, timer, finish text, difference]
var _noting: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -1000
	process_priority = 1000
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	out = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	for d: String in ["shots", "videos"]:
		DirAccess.make_dir_recursive_absolute(out + d)
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _log(text: String) -> void:
	_lines.append(text)
	print("[replay] ", text)
	var f: FileAccess = FileAccess.open(out + "log_%s.txt" % cfg["mode"], FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
	_log(("ok    " if ok else "FAIL  ") + what)


func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_jpg(out + "shots/" + label + ".jpg", 0.92)


func _physics_process(delta: float) -> void:
	if not _on or _player == null:
		return
	_at = minf(_at + _pace * delta, _s[_s.size() - 1])
	while _i < _s.size() - 2 and _s[_i + 1] <= _at:
		_i += 1
	var d: Vector3 = _pts[_i + 1] - _pts[_i]
	var u: float = (_at - _s[_i]) / maxf(_s[_i + 1] - _s[_i], 1e-6)
	_player.global_transform = Transform3D(Basis.looking_at(d.normalized(), Vector3.UP) if absf(d.normalized().y) < 0.99 else _player.global_basis, _pts[_i] + d * u)
	_player.linear_velocity = d.normalized() * _pace
	_player.angular_velocity = Vector3.ZERO


func _process(_delta: float) -> void:
	Engine.max_fps = 120
	if _noting and _ig.get("_replay") == null:
		var osd: Dictionary = _gs.get("OSD_VALUES")
		_notes.append([Time.get_unix_time_from_system(), _live(), str(osd.get("race_timer", "")), str(osd.get("race_completed", "")), str(osd.get("pb_diff", ""))])


# What the race shows: "" for no race, else [race, started, lap, lit gates, chequered, lit flags] as a text.
func _live() -> String:
	var active: Variant = _th.get("_active_track")
	if not (active is Dictionary):
		return ""
	var started: bool = _th.get("_race_started_at") != null
	return _signature(str(_th.call("loaded_track_id")), started, int(_th.get("_current_lap")) if started and _th.get("_current_lap") != null else 0, active["gates"], _mod.get("flags"))


func _signature(id: String, started: bool, lap: int, gates: Array, flags: Node) -> String:
	var lit: Array = []
	var finish: bool = false
	for k: int in gates.size():
		var g: Node = gates[k]
		if (g.get("_light") as Node3D).visible:
			lit.append((g as Node3D).global_position.snapped(Vector3.ONE * 0.05))
			var edge: Variant = g.get("outline")
			var face: MeshInstance3D = (edge as Node).get_child(0) if edge != null and is_instance_valid(edge) else g.get("_front")
			finish = bool((face.material_override as ShaderMaterial).get_shader_parameter("finish"))
			if not face.is_visible_in_tree():
				lit.append("dark")
	var dark: Array = []
	for slot: Variant in flags.get("_pending"):
		dark.append(int(slot))
	dark.sort()
	return "%s|%s|%d|%s|%s|%s" % [id, started, lap, lit, finish, dark]


# From the start pad along the line, `dist` metres; returns when they are flown.
func _fly(pace: float, dist: float) -> void:
	var guide: Node3D = _course.get("guide")
	_pts = (guide.get("run_points") as PackedVector3Array).duplicate()
	for lap: int in 5:
		for p: Vector3 in guide.get("loop_points"):
			if _pts.is_empty() or _pts[_pts.size() - 1].distance_to(p) > 1e-4:
				_pts.append(p)
	_s = PackedFloat32Array([0.0])
	for k: int in range(1, _pts.size()):
		_s.append(_s[k - 1] + _pts[k].distance_to(_pts[k - 1]))
	_pace = pace
	_at = 0.0
	_i = 0
	_player = _ig.get_node("%Player") as RigidBody3D
	_player.set("manually_armed", true)
	_on = true
	while _at < dist:
		await get_tree().process_frame
	_on = false


func _again() -> void:
	_ig.call("respawn")
	await _wait(0.35)


func _start(id: String) -> void:
	_gs.call("set_paused", true)
	await _wait(0.1)
	if str(_mod.get("track_id")) != id:
		_mod.call("select_track", id)
		await _wait(0.3)
	_mod.call("start_race")
	await _wait(0.5)


func _lap() -> float:
	return float((_course.get("guide") as Node3D).get("lap_length"))


func _run_up() -> float:
	return float((_course.get("guide") as Node3D).get("run_up_length"))


func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	_gs = get_tree().root.get_node("ZGamestate")
	_mod = get_tree().root.get_node("ZRaceMod/Mod")
	_gs.set("selected_map_id", "5")
	_gs.set("selected_custom_map_name", "the_racemod")
	_gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(_mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(2.0)
	_ig = get_tree().root.get_node("IngameMain")
	_th = _ig.get_node("TrackHandler")
	_laps = _mod.get("laps")
	_course = _mod.get("course")
	var tracks: RefCounted = _mod.get("tracks")
	for pref: String in ["replay_line", "replay_times"]:
		(tracks.get("prefs") as Dictionary).erase(pref)
	_mod.call("set_pref", "leaderboards", true)
	_mod.call("set_pref", "race_laps", 0)
	_mod.call("set_pref", "mirror", false)
	_mod.call("set_pref", "ghost", true)
	_mod.call("set_pref", "line", true)
	for id: String in [A, A + "~1lap", B + "~1lap"]:
		tracks.call("clear_records", id)
	_noting = true
	# --- the owner's way: start after start
	await _start(A)
	for k: int in 8:
		await _fly(9.0 + float(k % 3), _run_up() + _lap() * [0.02, 0.1, 0.25, 0.4, 0.05, 0.6, 0.15, 0.3][k])
		await _again()
	# --- one lap: done, flown on, done again faster, given up
	_mod.call("set_pref", "race_laps", 1)
	await _start(A)
	_check(str(_th.call("loaded_track_id")) == A + "~1lap", "1-lap race loaded: %s" % _th.call("loaded_track_id"))
	await _fly(11.0, _run_up() + _lap() * 1.4)
	await _again()
	await _fly(13.0, _run_up() + _lap() * 2.3)
	await _again()
	_check((tracks.call("records", A + "~1lap") as Array).size() == 3 and (tracks.call("records", A) as Array).is_empty(), "three 1-lap times, none for the 3-lap race: %d, %d" % [(tracks.call("records", A + "~1lap") as Array).size(), (tracks.call("records", A) as Array).size()])
	# --- another court
	await _start(B)
	await _fly(5.0, _run_up() + _lap() * 0.3)
	await _again()
	await _fly(6.0, _run_up() + _lap() * 1.2)
	# --- an own track, changed after it was flown
	_gs.call("set_paused", true)
	var own: Dictionary = tracks.call("edit_copy", tracks.call("get_track", A))
	own["name"] = "Replay probe"
	tracks.call("save_user_track", own)
	await _start(str(own["id"]))
	await _fly(10.0, _run_up() + _lap() * 0.45)
	_gs.call("set_paused", true)
	await _wait(0.2)
	_th.call("clear_current_track")
	var changed: Dictionary = (tracks.call("get_track", own["id"]) as Dictionary).duplicate(true)
	for item: Dictionary in changed["items"]:
		item["pos"][0] = float(item["pos"][0]) + 3.0
	tracks.call("save_user_track", changed)
	# --- a section of the first track, two times
	_mod.call("select_track", A)
	await _wait(0.3)
	_check(bool(_laps.call("start_section", 1, 3)), "section 2 to 4 started")
	await _wait(0.5)
	var from_s: float = float((_course.get("guide").get("gate_s") as PackedFloat32Array)[1])
	for k: int in 2:
		var guide: Node3D = _course.get("guide")
		_player.global_position = guide.call("point_at", from_s - 2.0)
		await _fly_part(from_s - 2.0, float((guide.get("gate_s") as PackedFloat32Array)[3]) + 1.0, 8.0)
		await _wait(1.2)
	# --- and a race under way when the replay is opened
	await _start(A)
	await _fly(12.0, _run_up() + _lap() * 0.5)
	_noting = false
	_log("noted %d pictures, %d runs, %d loads" % [_notes.size(), (_laps.get("runs") as Array).size(), (_laps.get("loads") as Array).size()])
	var course_before: String = str(tracks.call("layout_hash", _course.track)) + str(_course.track.get("id"))
	_log("open: " + str(_ig.call("open_replay")))
	var replay: Node = await _opened()
	replay.set("export_dir_override", out + "videos")
	await _compare(replay, "live")
	await _pictures(replay)
	var side: Node = replay.get_node_or_null("%VideoRows").get_parent().get_node_or_null("ZRRaceSwitches")
	_check(side != null and side.visible, "switches in the side bar")
	# --- a replay file
	for f: String in DirAccess.get_files_at(out + "videos"):
		DirAccess.remove_absolute(out + "videos/" + f)
	replay.get_node("%FileKindButton").button_pressed = true
	await _wait(0.2)
	await _shot("sidebar_file")
	replay.get_node("%ExportButton").pressed.emit()
	await _wait(0.5)
	var file: String = str(replay.get("_last_output_path"))
	var rp: Node = _laps.get("replay")
	var races: Dictionary = rp.call("read_file", file)
	_check(not races.is_empty(), "races in %s: %d runs, %d loads" % [file.get_file(), (races.get("runs", []) as Array).size(), (races.get("loads", []) as Array).size()])
	replay.get_node("%FileKindButton").button_pressed = false
	if str((cfg["set"] as Dictionary).get("video", "1")) == "1":
		await _video(replay)
	replay.call("_on_browser_picked", file)
	await _wait(0.5)
	while replay.get("_build_thread") != null:
		await _wait(0.1)
	await _wait(0.5)
	_check(str(replay.get("_shown_file")) == file, "the saved replay is shown")
	await _compare(replay, "file")
	await _shot("file")
	# --- closed again
	_ig.call("close_replay")
	await _wait(1.0)
	_check(not bool(_laps.call("in_replay")) and _mod.get("hud").visible, "closed: the race's own times are back")
	_check(str(tracks.call("layout_hash", _course.track)) + str(_course.track.get("id")) == course_before, "the player's course stands again")
	_check(get_tree().root.find_child("ZRReplayGates", true, false) == null, "the replay's gates are gone")
	_noting = true
	await _wait(0.2)
	_noting = false
	_log("race after it: " + str(_notes[-1][1]))
	_check(str(_notes[-1][1]).contains("|false|0|[(") and not str(_notes[-1][1]).contains("dark"), "the start gate of the live race is lit")
	await _shot("after")
	await _fly(12.0, _run_up() + _lap() * 0.3)
	_check((_th.get("_gate_timings") as Array).size() >= 2, "and the race counts: %d passes" % (_th.get("_gate_timings") as Array).size())
	await _shot("after_flown")
	_th.call("clear_current_track")
	tracks.call("delete_user_track", own["id"])
	_log("DONE  fails %d" % _fails)
	var done: FileAccess = FileAccess.open(out + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	done.store_string("{}")
	done.close()
	get_tree().quit()


func _fly_part(from: float, to: float, pace: float) -> void:
	var guide: Node3D = _course.get("guide")
	_pts = PackedVector3Array()
	_s = PackedFloat32Array()
	var at: float = from
	while at <= to + 1.0:
		_pts.append(guide.call("point_at", at))
		_s.append(at - from)
		at += 0.2
	_pace = pace
	_at = 0.0
	_i = 0
	_on = true
	while _at < to - from:
		await get_tree().process_frame
	_on = false


func _opened() -> Node:
	for i: int in 200:
		await _wait(0.1)
		var r: Variant = _ig.get("_replay")
		if r != null and is_instance_valid(r) and r.get("_track") != null:
			await _wait(0.3)
			return r
	_check(false, "the replay did not open")
	return null


# The replay at a note's moment; false when the recording has nothing there.
func _seek(replay: Node, unix: float) -> bool:
	var rt: Object = replay.get("_track")
	var all: PackedFloat64Array = rt.get("unix")
	var i: int = all.bsearch(unix, false) - 1
	if i < 0 or unix - all[i] > 0.05:
		return false
	var times: PackedFloat64Array = rt.get("times")
	if i + 1 < times.size() and times[i] + unix - all[i] >= times[i + 1]:
		return false                          # in a pause the recording leaves out: the next picture is from after it
	replay.call("_seek", times[i] + unix - all[i])
	return true


func _compare(replay: Node, label: String) -> void:
	var rp: Node = _laps.get("replay")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	var seen: Dictionary = {}
	var bad: int = 0
	var bad_time: int = 0
	var bad_done: int = 0
	var worst: float = 0.0
	var n: int = 0
	var tries: int = 0
	var slow: int = 0
	var ghosts: int = 0
	while n < TRIES and tries < 6000:
		tries += 1
		var k: int = rng.randi_range(8, _notes.size() - 9)
		var note: Array = _notes[k]
		var steady: bool = true
		for j: int in range(k - 8, k + 9):
			steady = steady and str(_notes[j][1]) == str(note[1]) and absf(float(_notes[j][0]) - float(note[0])) < 0.3
		if not steady or not _seek(replay, float(note[0])):
			continue
		var t0: int = Time.get_ticks_usec()
		await get_tree().process_frame
		await get_tree().process_frame
		slow = maxi(slow, Time.get_ticks_usec() - t0)
		n += 1
		var st: Dictionary = rp.get("state")
		var got: String = "" if str(st.get("track", "")) == "" else _signature(str(st["track"]), bool(st["started"]), int(st["lap"]), rp.get("_gates"), _mod.get("flags"))
		seen[str(note[1])] = true
		var model: Variant = _mod.get("ghost").get("_model")
		if model != null and is_instance_valid(model) and model.visible:
			ghosts += 1
		if got != str(note[1]):
			bad += 1
			if bad <= 8:
				_log("  at %.2f (%s)\n     race   %s\n     replay %s" % [float(note[0]) - float(_notes[0][0]), label, note[1], got])
		var texts: Dictionary = rp.get("_osd").get("_texts")
		if str(note[1]) != "" and bool(st["started"]):
			var off: float = absf(float(str(texts.get("timer", "0")).trim_suffix("s")) - float(str(note[2]).trim_suffix("s")))
			worst = maxf(worst, off)
			if off > 0.035:
				bad_time += 1
		var diff: String = str(note[4]).replace("[color=red]", "").replace("[color=green]", "").replace("[/color]", "")
		if diff == "-" + str(note[3]):          # the game's way to say there was no best time yet
			diff = ""
		var ended: Array = (rp.get("_finishes") as Array).filter(func(r: Dictionary) -> bool: return float(r["stop"]) <= float(note[0]))
		if str(note[1]) != "" and not ended.is_empty() and rp.call("_course_id", str(ended[-1]["track"])) != rp.call("_course_id", str(st.get("track", ""))):
			continue                             # the game leaves the time of another track standing for its three seconds
		if str(note[1]) != "" and (str(texts.get("finish", "")) != str(note[3]) or str(texts.get("diff", "")) != diff):
			bad_done += 1
			if bad_done <= 5:
				_log("  finish at %.2f: race '%s' '%s', replay '%s' '%s'" % [float(note[0]) - float(_notes[0][0]), note[3], diff, texts.get("finish", ""), texts.get("diff", "")])
	_check(n >= TRIES and bad == 0, "%s: %d moments, %d different states, %d not as they were flown" % [label, n, seen.size(), bad])
	_check(bad_time == 0, "%s: timer within %.3f s, %d further off" % [label, worst, bad_time])
	_check(bad_done <= n / 100, "%s: finish times, %d not as they were shown" % [label, bad_done])
	_log("      longest step %.1f ms, the ghost flew along at %d of them" % [float(slow) / 1000.0, ghosts])


# A few moments to look at.
func _pictures(replay: Node) -> void:
	var want: Dictionary = {"waiting": "|false|0|", "lap1": "%s|true|1|" % A, "finish_gate": "|true|", "flown_on": "", "small_court": B + "~1lap|true"}
	for label: String in want:
		for k: int in range(_notes.size() - 1, 0, -1):
			var text: String = str(_notes[k][1])
			var fits: bool = text.contains(str(want[label]))
			if label == "finish_gate":
				fits = fits and text.contains("|true|[") and text.contains("]|true|") or text.contains("|true|[]")
			elif label == "flown_on":
				fits = str(_notes[k][3]) != "" and str(_notes[k][4]) != ""
			elif label == "lap1":
				fits = fits and not text.ends_with("|[]")
			if fits and _seek(replay, float(_notes[maxi(k - 25, 0)][0])):
				await _wait(0.6)
				await _shot("replay_" + label)
				break


func _video(replay: Node) -> void:
	var rp: Node = _laps.get("replay")
	var ends: PackedFloat64Array = rp.get("_finish_at")
	var rt: Object = replay.get("_track")
	var unix: PackedFloat64Array = rt.get("unix")
	var i: int = unix.bsearch(ends[mini(1, ends.size() - 1)], false) - 1
	var t: float = (rt.get("times") as PackedFloat64Array)[i]
	replay.set("_mark_in", t - 4.0)
	replay.set("_mark_out", t + 4.5)
	for w: int in 100:
		if replay.get("_probe_thread") == null:
			break
		await _wait(0.2)
	(replay.get_node("%ResolutionButton") as OptionButton).select(0)
	(replay.get_node("%FpsButton") as OptionButton).select(2)
	replay.call("_update_labels")
	await _wait(0.2)
	await _shot("sidebar_video")
	var due: PackedStringArray = PackedStringArray()
	for hit: Array in rp.call("_hits", t - 4.0, 8.5):
		due.append("%.3f %s %.2f" % [hit[0], (hit[1] as AudioStream).resource_path.get_file(), hit[2]])
	_log("      sounds due in the video: " + ", ".join(due))
	replay.get_node("%ExportButton").pressed.emit()
	var exporter: Object = replay.get("_exporter")
	_check(exporter != null, "video export started")
	var t0: int = Time.get_ticks_msec()
	while replay.get("_exporter") != null and Time.get_ticks_msec() - t0 < 240000:
		await _wait(0.2)
	_log("      finish in the video at %.2f s, export took %.1f s: %s" % [4.0, float(Time.get_ticks_msec() - t0) / 1000.0, (replay.get_node("%ResultLabel") as Label).text])
	_check(str(replay.get("_last_output_path")).get_extension() != "zonereplay", "video written: " + str(replay.get("_last_output_path")).get_file())
	replay.set("_mark_in", -1.0)
	replay.set("_mark_out", -1.0)
