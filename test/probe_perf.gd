extends Node
# What a race costs: the drone is led along the racing line in a real race (gates counted, clock running), always the
# same way, while frame times, graphics time and the race mod's own scripts are measured; then the same stretch with
# parts of the mod switched off.
#   python tools/qa_line_run.py --run perf_fast --mode perf --script test/probe_perf.gd [--gpu 1 --cores 4]
#          [--set tex=12.5 --set shadows=0 --set scale=75 --set tracks=a,b --set parts=0 --set shots=1 --set height=1080]
var cfg: Dictionary = {}
var opt: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _t0: int = 0
var gs: Node
var mod: Node
var ingame: Node
var handler: Node
var player: Node3D
# flight
var _pts: PackedVector3Array
var _s: PackedFloat32Array
var _cp_i: PackedInt32Array
var _next: int = 0
var _drive: bool = false
var _d: float = 0.0
var _speed: float = 14.0
var _passes: Array = []
# time between the first and the last node of a physics step / a frame
var _first: Node
var _phys_us: int = 0
var _phys_n: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t0 = Time.get_ticks_msec()
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	opt = cfg.get("set", {})
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(OUT + "shots")
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = int(opt.get("cap", 200))   # the PC goes down under full load
	if player != null and _drive:
		_place()

func _log(text: String) -> void:
	_lines.append("%7.1f %s" % [float(Time.get_ticks_msec() - _t0) / 1000.0, text])
	var f: FileAccess = FileAccess.open(OUT + "log_perf.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _physics_process(delta: float) -> void:
	if not _drive:
		return
	_d += _speed * delta
	_place()
	# The gate is counted where the line goes through it.
	if _next < _cp_i.size() and _d >= _s[_cp_i[_next]]:
		_next += 1
		var t: int = Time.get_ticks_usec()
		handler.call("_on_gate_passed")
		_passes.append([Time.get_ticks_usec(), float(Time.get_ticks_usec() - t) / 1000.0, "next gate %s, lap %s of %s" % [str(handler.get("_next_gate_idx")), str(handler.get("_current_lap")), str(mod.get("course").get("track").get("laps"))]])
	if _d >= _s[_s.size() - 1]:
		_d = 0.0
		_next = 1

func _place() -> void:
	var i: int = clampi(_s.bsearch(_d), 1, _s.size() - 1)
	var k: float = clampf((_d - _s[i - 1]) / maxf(_s[i] - _s[i - 1], 1e-5), 0.0, 1.0)
	var p: Vector3 = _pts[i - 1].lerp(_pts[i], k)
	var j: int = clampi(_s.bsearch(minf(_d + 2.0, _s[_s.size() - 1])), 1, _s.size() - 1)
	var dir: Vector3 = _pts[j] - p
	if dir.length() < 0.05:
		return
	dir.y = clampf(dir.y, -dir.length() * 0.7, dir.length() * 0.7)
	var b: Basis = Basis.looking_at(dir.normalized(), Vector3.UP)
	b = b * Basis(Vector3.RIGHT, -deg_to_rad(float(player.get("_camera_holder").get("QUAD_CAM_ANGLE")) if player.get("_camera_holder") != null else 25.0))
	player.global_transform = Transform3D(b.orthonormalized(), p)

func _lead(id: String) -> bool:
	_drive = false
	gs.call("set_paused", true)
	await _wait(0.3)
	mod.call("select_track", id)
	await _wait(1.2)
	var course: Node3D = mod.get("course")
	var guide: Node3D = course.get("guide")
	_pts = guide.get("loop_points")
	if _pts.size() < 10:
		return false
	_s = PackedFloat32Array([0.0])
	for i: int in range(1, _pts.size()):
		_s.append(_s[i - 1] + _pts[i - 1].distance_to(_pts[i]))
	_cp_i = PackedInt32Array()
	var from: int = 0
	for cp: Dictionary in course.call("checkpoints"):
		var o: Vector3 = (cp["xf"] as Transform3D).origin
		var best: int = from
		var near: float = 1e9
		for i: int in range(from, _pts.size()):
			var dd: float = _pts[i].distance_to(o)
			if dd < near - 0.01:
				near = dd
				best = i
			elif near < 1.2 and dd > near + 6.0:
				break
		_cp_i.append(best)
		from = mini(best + 1, _pts.size() - 1)
	_restart()
	return true

func _restart() -> void:
	mod.call("start_race")
	_d = 0.0
	_next = 0
	(player as RigidBody3D).freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	(player as RigidBody3D).freeze = true

func _stat(list: Array, part: float) -> float:
	if list.is_empty():
		return 0.0
	var a: Array = list.duplicate()
	a.sort()
	return snappedf(float(a[int((a.size() - 1) * part)]), 0.01)

# The same stretch from the start of the race, frame by frame.
func _measure(seconds: float) -> Dictionary:
	_restart()
	_drive = true
	await _wait(0.25)
	var vps: Array = [get_tree().root.get_viewport_rid(), (ingame.get_node("%SubViewport") as SubViewport).get_viewport_rid()]
	for v: RID in vps:
		RenderingServer.viewport_set_measure_render_time(v, true)
	var ms: Array = []
	var gpu: Array = []
	var cpu: Array = []
	var prims: Array = []
	var calls: Array = []
	var late: Array = []
	var at: PackedInt64Array = PackedInt64Array()
	_passes.clear()
	var before: int = Time.get_ticks_usec()
	var t0: int = before
	while Time.get_ticks_usec() - t0 < int(seconds * 1e6):
		await get_tree().process_frame
		var now: int = Time.get_ticks_usec()
		ms.append(float(now - before) / 1000.0)
		at.append(now)
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vps[0]) + RenderingServer.viewport_get_measured_render_time_gpu(vps[1]))
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vps[0]) + RenderingServer.viewport_get_measured_render_time_cpu(vps[1]) + RenderingServer.get_frame_setup_time_cpu())
		prims.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)) / 1000.0)
		calls.append(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)))
		before = now
	_drive = false
	var mid: float = _stat(ms, 0.5)
	for i: int in ms.size():
		if float(ms[i]) > maxf(mid * 2.0, mid + 6.0):
			var near: float = 1e9
			for p: Array in _passes:
				var dt: float = float(at[i] - int(p[0])) / 1000.0
				if dt >= -1.0 and dt < near:
					near = dt
			late.append("%.1f ms at %.2f s%s" % [ms[i], float(at[i] - t0) / 1e6, (" (%.0f ms after a gate)" % near) if near < 120.0 else ""])
	var pass_ms: Array = _passes.map(func(p: Array) -> float: return p[1])
	return {"fps": snappedf(1000.0 * ms.size() / ms.reduce(func(a: float, b: float) -> float: return a + b, 0.0), 0.1), "ms": mid, "ms_99": _stat(ms, 0.99), "worst": _stat(ms, 1.0),
		"gpu": _stat(gpu, 0.5), "gpu_99": _stat(gpu, 0.99), "rcpu": _stat(cpu, 0.5), "ktris": _stat(prims, 0.5), "ktris_max": _stat(prims, 1.0), "calls": _stat(calls, 0.5),
		"passes": _passes.size(), "pass_ms": _stat(pass_ms, 0.5), "pass_max": _stat(pass_ms, 1.0), "hz": Engine.physics_ticks_per_second, "late": late.slice(0, 12), "late_n": late.size()}

func _mem() -> Dictionary:
	return {"video_mb": roundi(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6), "textures_mb": roundi(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1e6),
		"buffers_mb": roundi(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1e6), "ram_mb": roundi(Performance.get_monitor(Performance.MEMORY_STATIC) / 1e6)}

# Two whole ranked races (the second one faster: new best, new ghost): what each gate, lap end and finish takes, and the
# picture right after it. Only in the clean installation (tools/clean_run.py), it saves times.
func _finish() -> Array:
	var out: Array = []
	if not OS.get_user_data_dir().contains("clean_appdata"):
		return ["not in the owner's data"]
	mod.get("tracks").get("prefs")["leaderboards"] = true
	mod.get("tracks").get("prefs")["race_laps"] = 0
	var keep: float = _speed
	for race: int in 2:
		var laps: int = int(mod.get("course").get("track").get("laps", 3))
		var n: int = _cp_i.size()
		_speed = 22.0 + 8.0 * race
		_restart()
		_passes.clear()
		_drive = true
		var frames: Array = []
		var before: int = Time.get_ticks_usec()
		while _passes.size() < laps * n + 1 + (n if race == 1 else 0):
			await get_tree().process_frame
			var now: int = Time.get_ticks_usec()
			frames.append([now, float(now - before) / 1000.0])
			before = now
		for i: int in 20:
			await get_tree().process_frame
			var now: int = Time.get_ticks_usec()
			frames.append([now, float(now - before) / 1000.0])
			before = now
		_drive = false
		var mid: float = _stat(frames.map(func(a: Array) -> float: return a[1]), 0.5)
		var gates: Array = []
		var after_gate: Array = []
		for k: int in _passes.size():
			var p: Array = _passes[k]
			var worst: float = 0.0
			for f: Array in frames:
				if int(f[0]) >= int(p[0]) and int(f[0]) < int(p[0]) + 60000:
					worst = maxf(worst, f[1])
			if k % n == 0:
				out.append("race %d %s: call %.2f ms, longest picture after it %.1f ms (middle %.1f)" % [race + 1, "start" if k == 0 else ("FINISH" if k == laps * n else "lap %d" % (k / n)), p[1], worst, mid])
			else:
				gates.append(p[1])
				if float(p[1]) > 2.0:
					out.append("  slow gate call %d (gate %d): %.1f ms, %s" % [k, k % n, p[1], p[2]])
				after_gate.append(worst)
		out.append("race %d other gates: call middle %.2f max %.2f ms, longest picture after a gate middle %.1f max %.1f" % [race + 1, _stat(gates, 0.5), _stat(gates, 1.0), _stat(after_gate, 0.5), _stat(after_gate, 1.0)])
		await _wait(1.0)
	_speed = keep
	mod.get("tracks").get("prefs")["leaderboards"] = false
	return out

# The mod's own scripts in the running race: what one call takes, in microseconds.
func _scripts() -> Dictionary:
	_restart()
	_drive = true
	await _wait(2.5)
	var out: Dictionary = {}
	var todo: Array = [["ghost", "_physics_process"], ["laps", "_physics_process"], ["ai", "_physics_process"], ["laps", "_process"], ["hud", "_process"], ["board", "_process"], ["overview", "_process"], ["page", "_process"], ["editor", "_process"], ["flags", "_process"]]
	for pair: Array in todo:
		var n: Node = mod.get(pair[0]) as Node
		if n == null or not n.has_method(pair[1]):
			continue
		var list: Array = []
		for r: int in 60:
			await get_tree().process_frame
			var t: int = Time.get_ticks_usec()
			for k: int in 5:
				n.call(pair[1], 0.002)
			list.append(float(Time.get_ticks_usec() - t) / 5.0)
		out["%s.%s" % pair] = _stat(list, 0.5)
	var up: Array = []
	for r: int in 60:
		await get_tree().process_frame
		var t: int = Time.get_ticks_usec()
		mod.call("_process", 0.002)
		up.append(float(Time.get_ticks_usec() - t))
	out["mod._process"] = _stat(up, 0.5)
	var guide: Node3D = mod.get("course").get("guide")
	for what: String in ["follow line", "flags", "drone lock"]:
		var list: Array = []
		for r: int in 40:
			await get_tree().process_frame
			var t: int = Time.get_ticks_usec()
			match what:
				"follow line": guide.call("set_progress", int(handler.get("_next_gate_idx")), true, player.global_position)
				"flags": mod.get("flags").call("update_race", true, int(handler.get("_next_gate_idx")), true)
				"drone lock": mod.call("_enforce_drone", false)
			list.append(float(Time.get_ticks_usec() - t))
		out["  of it: " + what] = _stat(list, 0.5)
	var phys: Array = []
	for r: int in 60:
		await get_tree().process_frame
		var t: int = Time.get_ticks_usec()
		handler.call("_physics_process", 0.002)
		phys.append(float(Time.get_ticks_usec() - t))
	out["(game) TrackHandler._physics_process"] = _stat(phys, 0.5)
	_drive = false
	return out

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	gs = get_tree().root.get_node("ZGamestate")
	mod = get_tree().root.get_node("ZRaceMod/Mod")
	var zs: Node = get_tree().root.get_node("ZSettings")
	zs.set("TEXTURE_QUALITY", str(opt.get("tex", "100")))
	zs.set("RENDER_RESOLUTION", str(opt.get("scale", "100")))
	zs.set("SHADOWS", str(opt.get("shadows", "1")) == "1")
	gs.set("map_texture_quality", str(opt.get("tex", "100")))
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", str(opt.get("map", "the_racemod")))
	gs.set("selected_level", null)
	var t_load: int = Time.get_ticks_msec()
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.25)
	var out: Dictionary = {"gpu": RenderingServer.get_video_adapter_name(), "threads": OS.get_processor_count(), "options": opt, "load_s": snappedf(float(Time.get_ticks_msec() - t_load) / 1000.0, 0.1)}
	await _wait(2.0)
	ingame = get_tree().root.get_node("IngameMain")
	handler = ingame.get_node("TrackHandler")
	player = ingame.get_node("%Player") as Node3D
	mod.get("tracks").get("prefs")["leaderboards"] = false
	mod.get("tracks").get("prefs")["ai_line"] = false
	mod.get("tracks").get("prefs")["race_laps"] = 0
	var sv: SubViewport = ingame.get_node("%SubViewport") as SubViewport
	out["window"] = str(DisplayServer.window_get_size())
	out["view"] = "%s x%.2f msaa %d" % [str(sv.size), sv.scaling_3d_scale, sv.msaa_3d]
	out["memory"] = _mem()
	_log(JSON.stringify(out))
	var rows: Array = []
	var seconds: float = float(opt.get("seconds", "10"))
	for id: String in str(opt.get("tracks", "builtin_multigp_gq_2026,builtin_fai_twg_2025_chengdu,builtin_multigp_io_2025_main_stage")).split(","):
		if not await _lead(id):
			_log("%s: no line" % id)
			continue
		await _wait(0.5)
		var row: Dictionary = {"id": id}
		row["race"] = await _measure(seconds)
		_log("%s race %s" % [id, JSON.stringify(row["race"])])
		if str(opt.get("shots", "0")) == "1":
			_restart()
			_drive = true
			await _wait(3.0)
			await RenderingServer.frame_post_draw
			var img: Image = get_tree().root.get_texture().get_image()
			img.resize(1280, int(1280.0 * img.get_height() / img.get_width()), Image.INTERPOLATE_LANCZOS)
			img.save_jpg(OUT + "shots/%s.jpg" % id.trim_prefix("builtin_"), 0.9)
			_drive = false
		row["again"] = await _measure(seconds)
		if opt.has("boards"):                    # the leaderboards of all courts: with and without, in turn
			for k: int in 3:
				for on: bool in [false, true]:
					(mod.get("board") as Node3D).visible = on
					(mod.get("board") as Node).process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
					var m: Dictionary = await _measure(seconds)
					_log("boards %s: %.2f ms on the card, %.0f calls, %.1f ktris, %.1f fps" % ["on " if on else "off", float(m["gpu"]), float(m["calls"]), float(m["ktris"]), float(m["fps"])])
		if str(opt.get("parts", "1")) == "1":
			var course: Node3D = mod.get("course")
			var guide: Node3D = course.get("guide")
			var nodes: Array = ["ghost", "hud", "laps", "flags", "board", "overview", "page", "editor"]
			# scripts of the mod off
			for n: String in nodes:
				(mod.get(n) as Node).process_mode = Node.PROCESS_MODE_DISABLED
			mod.process_mode = Node.PROCESS_MODE_DISABLED
			(mod.get("hud") as CanvasItem).visible = false if mod.get("hud") is CanvasItem else true
			row["no_scripts"] = await _measure(seconds)
			guide.visible = false
			row["no_scripts_no_line"] = await _measure(seconds)
			course.visible = false
			(mod.get("board") as Node3D).visible = false if mod.get("board") is Node3D else true
			row["map_only"] = await _measure(seconds)
			var map_node: Node3D = course.get_parent() as Node3D
			map_node.visible = false
			row["nothing"] = await _measure(minf(seconds, 5.0))
			map_node.visible = true
			course.visible = true
			guide.visible = true
			if mod.get("board") is Node3D:
				(mod.get("board") as Node3D).visible = true
			mod.process_mode = Node.PROCESS_MODE_INHERIT
			for n: String in nodes:
				(mod.get(n) as Node).process_mode = Node.PROCESS_MODE_ALWAYS if n in ["page", "editor", "overview", "ai"] else Node.PROCESS_MODE_INHERIT
			row["scripts_us"] = await _scripts()
		if str(opt.get("finish", "0")) == "1":
			row["finish"] = await _finish()
			_log("finish " + JSON.stringify(row["finish"]))
		row["memory"] = _mem()
		rows.append(row)
		_log(JSON.stringify(row))
	out["rows"] = rows
	var f: FileAccess = FileAccess.open(OUT + "done_perf.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	get_tree().quit()
