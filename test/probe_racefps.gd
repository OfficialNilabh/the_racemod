extends Node
# Races on the park as a pilot sees them: the AI flies a track, the game's replay shows the flight from the drone, frame times are taken, pictures made.
#   python tools/qa_line_run.py --run racefps --mode fps --script test/probe_racefps.gd
const TRACKS: Array = ["builtin_multigp_gq_2026", "builtin_multigp_champs_2026", "builtin_fai_twg_2025_chengdu", "builtin_multigp_champs_2023", "builtin_multigp_io_2025_main_stage", "builtin_multigp_gq_2025_summer", "builtin_cdra_qualifier_2025_27", "builtin_dis_utt9_2024", "builtin_racegow_2025_s5t1", "builtin_racegow_2025_s5t3"]
var cfg: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _t0: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t0 = Time.get_ticks_msec()
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(OUT + "shots")
	_run.call_deferred()

# No more frames than needed: the PC went down under full load on 2026-12-25.
func _process(_delta: float) -> void:
	Engine.max_fps = 200

func _log(text: String) -> void:
	_lines.append("%7.1f %s" % [float(Time.get_ticks_msec() - _t0) / 1000.0, text])
	var f: FileAccess = FileAccess.open(OUT + "log_fps.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(2.0)
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var ai: Node = mod.get("ai")
	var rows: Array = []
	for id: String in TRACKS:
		if not is_instance_valid(ingame) or float(Time.get_ticks_msec() - _t0) / 1000.0 > float(cfg.get("budget_s", 520.0)):
			break
		gs.call("set_paused", true)
		await _wait(0.4)
		mod.call("select_track", id)
		await _wait(0.8)
		var why: String = str(ai.call("start"))
		if why != "":
			_log("%s: AI could not start: %s" % [id, why])
			continue
		var replay: Node = null
		for k: int in 240:
			await _wait(0.25)
			var r: Variant = ingame.get("_replay")
			if r != null and is_instance_valid(r) and r.get("_track") != null:
				replay = r
				break
		if replay == null:
			_log("%s: no replay" % id)
			continue
		var last: Dictionary = ai.get("last")
		await _wait(0.8)
		replay.call("_seek", 0.0)
		replay.call("_toggle_play")
		await _wait(0.5)
		var times: PackedFloat32Array = PackedFloat32Array()
		# What a frame costs, at a held frame rate (the clocks are lower then, so this is on the safe side).
		var gpu: PackedFloat32Array = PackedFloat32Array()
		var cpu: PackedFloat32Array = PackedFloat32Array()
		var vps: Array = [get_tree().root.get_viewport_rid(), (ingame.get_node("%SubViewport") as SubViewport).get_viewport_rid()]
		for v: RID in vps:
			RenderingServer.viewport_set_measure_render_time(v, true)
		var before: int = Time.get_ticks_usec()
		var t0: int = before
		var shot: int = 0
		while Time.get_ticks_usec() - t0 < 14000000:
			await get_tree().process_frame
			var now: int = Time.get_ticks_usec()
			times.append(float(now - before) / 1000.0)
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vps[0]) + RenderingServer.viewport_get_measured_render_time_gpu(vps[1]))
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vps[0]) + RenderingServer.viewport_get_measured_render_time_cpu(vps[1]) + RenderingServer.get_frame_setup_time_cpu() + Performance.get_monitor(Performance.TIME_PROCESS) * 0.0)
			before = now
			if shot < 2 and now - t0 > 4000000 + 6000000 * shot:
				await RenderingServer.frame_post_draw
				var img: Image = get_tree().root.get_texture().get_image()
				img.resize(1280, 720, Image.INTERPOLATE_LANCZOS)
				img.save_jpg(OUT + "shots/%s_%d.jpg" % [id.trim_prefix("builtin_"), shot], 0.88)
				shot += 1
				before = Time.get_ticks_usec()
				await get_tree().process_frame
				before = Time.get_ticks_usec()
		var sorted: Array = Array(times)
		sorted.sort()
		var sum: float = 0.0
		for t: float in sorted:
			sum += t
		var row: Dictionary = {"id": id, "fps": snappedf(1000.0 * sorted.size() / sum, 1), "p99_fps": snappedf(1000.0 / float(sorted[int(sorted.size() * 0.99)]), 1), "worst_ms": snappedf(sorted[-1], 0.1), "gpu_ms": _mid(gpu, 0.5), "gpu_ms_99": _mid(gpu, 0.99), "cpu_ms": _mid(cpu, 0.5), "cpu_ms_99": _mid(cpu, 0.99), "clean": last.get("clean"), "laps": last.get("laps_s")}
		rows.append(row)
		_log(JSON.stringify(row))
		replay.call("_seek", 0.0)
		if ingame.has_method("close_replay"):
			ingame.call("close_replay")
		elif replay.has_signal("closed"):
			replay.emit_signal("closed")
		await _wait(1.0)
		if is_instance_valid(replay) and ingame.get("_replay") == replay:
			_log("replay still open: %s" % str(replay.get_method_list().map(func(m: Dictionary) -> String: return m["name"]).filter(func(n: String) -> bool: return "close" in n or "exit" in n or "leave" in n)))
	var f: FileAccess = FileAccess.open(OUT + "done_fps.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(rows, "\t"))
	f.close()
	get_tree().quit()

func _mid(list: PackedFloat32Array, part: float) -> float:
	var a: Array = Array(list)
	a.sort()
	return snappedf(float(a[int((a.size() - 1) * part)]), 0.01)
