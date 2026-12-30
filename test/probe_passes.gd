extends Node
# Does the race count every pass of every built-in track? The drone is carried along the racing line, one lap from the pad and through
# the first pass again, in the game's own race; the passes counted are compared with the race order.
#   tools/clean_run.py --run passes --mode passes --script test/probe_passes.gd [--set ids=part,of,ids --set mirror=1 --set pace=40]
# Writes test/line_qa/<run>/log_<mode>.txt. The start of the game's race writes nothing: no run is finished.
var cfg: Dictionary = {}
var _lines: PackedStringArray = PackedStringArray()
var _pts: PackedVector3Array = PackedVector3Array()
var _s: PackedFloat32Array = PackedFloat32Array()
var _at: float = 0.0
var _i: int = 0
var _pace: float = 0.0
var _on: bool = false
var _player: RigidBody3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -1000
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _log(text: String) -> void:
	_lines.append(text)
	print("[passes] ", text)
	var f: FileAccess = FileAccess.open("D:/ClaudeProjects/zone-racemod/test/line_qa/%s/log_%s.txt" % [cfg["run"], cfg["mode"]], FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()


func _physics_process(delta: float) -> void:
	if not _on or _player == null:
		return
	_at = minf(_at + _pace * delta, _s[_s.size() - 1])
	while _i < _s.size() - 2 and _s[_i + 1] <= _at:
		_i += 1
	var d: Vector3 = _pts[_i + 1] - _pts[_i]
	var u: float = (_at - _s[_i]) / maxf(_s[_i + 1] - _s[_i], 1e-6)
	_player.global_position = _pts[_i] + d * u
	_player.linear_velocity = d.normalized() * _pace
	_player.angular_velocity = Vector3.ZERO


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
	await _wait(1.5)
	var ig: Node = get_tree().root.get_node("IngameMain")
	var tracks: RefCounted = mod.get("tracks")
	var course: Node3D = mod.get("course")
	var set_: Dictionary = cfg["set"]
	(tracks.get("prefs") as Dictionary)["ai_line"] = false
	mod.call("set_pref", "ghost", false)
	mod.call("set_pref", "race_laps", 0)
	mod.call("set_pref", "mirror", str(set_.get("mirror", "0")) == "1")
	var bad: int = 0
	var n: int = 0
	for t: Dictionary in tracks.call("all_tracks"):
		var id: String = str(t["id"])
		if not id.begins_with("builtin_"):
			continue
		var wanted: bool = not set_.has("ids")
		for part: String in str(set_.get("ids", "")).split(",", false):
			wanted = wanted or id.contains(part)
		if not wanted:
			continue
		gs.call("set_paused", true)
		await _wait(0.2)
		mod.call("select_track", id)
		await _wait(0.4)
		var guide: Node3D = course.get("guide")
		var loop: PackedVector3Array = guide.get("loop_points")
		var gates: int = (course.call("checkpoints") as Array).size()
		_pts = (guide.get("run_points") as PackedVector3Array).duplicate()
		for p: Vector3 in loop:
			if _pts.is_empty() or _pts[_pts.size() - 1].distance_to(p) > 1e-4:
				_pts.append(p)
		for k: int in mini(loop.size(), 400):                # on through the first pass again: the lap's end
			if _pts[_pts.size() - 1].distance_to(loop[k]) > 1e-4:
				_pts.append(loop[k])
		_s = PackedFloat32Array([0.0])
		for k: int in range(1, _pts.size()):
			_s.append(_s[k - 1] + _pts[k].distance_to(_pts[k - 1]))
		var lap: float = float(guide.get("lap_length"))
		_pace = minf(float(set_.get("pace", "40")), lap / 3.0)
		var laps: Variant = course.track.get("laps", 3)
		course.track["laps"] = 3                              # so that no race ends here
		mod.call("start_race")
		course.track["laps"] = laps
		await _wait(0.4)
		var th: Node = ig.get_node("TrackHandler")
		(th.get("_gate_timings") as Array).clear()           # of the track before: the handler clears it at the first pass
		_player = ig.get_node("%Player") as RigidBody3D
		_player.set("manually_armed", true)
		_at = 0.0
		_i = 0
		_on = true
		var most: int = 0
		var t0: int = Time.get_ticks_msec()
		while _at < _s[_s.size() - 1] - 0.01 and Time.get_ticks_msec() - t0 < 90000:
			await get_tree().process_frame
			most = maxi(most, (th.get("_gate_timings") as Array).size())
			if most > gates:
				break
		_on = false
		n += 1
		var ok: bool = most >= gates + 1
		if not ok:
			bad += 1
		_log("%s %s: %d of %d passes counted, lap %.0f m at %.0f m/s" % ["ok  " if ok else "FAIL", id, most, gates + 1, lap, _pace])
	mod.call("set_pref", "mirror", false)
	_log("DONE %d tracks, %d where the race stopped counting" % [n, bad])
	var out: FileAccess = FileAccess.open("D:/ClaudeProjects/zone-racemod/test/line_qa/%s/done_%s.json" % [cfg["run"], cfg["mode"]], FileAccess.WRITE)
	out.store_string("{}")
	out.close()
	get_tree().quit()
