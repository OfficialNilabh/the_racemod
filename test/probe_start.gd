extends Node
# The first seconds after the race map has loaded, frame by frame (weak cards: the driver gives up when one picture takes
# over two seconds). Works without the mod too (tools/clean_run.py --no-mod).
var cfg: Dictionary = {}
var opt: Dictionary = {}
var OUT: String = ""
var _f: FileAccess
var _last: int = 0
var _t0: int = 0
var _watch: bool = false
var _slow: int = 0
var _first: int = 0
var _note: String = ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	opt = cfg.get("set", {})
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	_t0 = Time.get_ticks_usec()
	_f = FileAccess.open(OUT + "frames.txt", FileAccess.WRITE)
	_run.call_deferred()

func _put(text: String) -> void:
	_f.store_line("%8.0f %s" % [float(Time.get_ticks_usec() - _t0) / 1000.0, text])
	_f.flush()

func _process(_delta: float) -> void:
	Engine.max_fps = 60
	var now: int = Time.get_ticks_usec()
	if _watch:
		var ms: float = float(now - _last) / 1000.0
		var ig: Node = get_tree().root.get_node_or_null("IngameMain")
		var g: String = ""
		if ig != null:
			var sv: Viewport = ig.get_node("%SubViewport")
			RenderingServer.viewport_set_measure_render_time(sv.get_viewport_rid(), true)
			g = " gpu %.0f" % RenderingServer.viewport_get_measured_render_time_gpu(sv.get_viewport_rid())
		if ms > 60.0:
			_put("frame %.0f ms%s tris %d k, textures %d MB %s" % [ms, g, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1e6, _note])
	_last = now

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var zs: Node = get_tree().root.get_node("ZSettings")
	zs.set("TEXTURE_QUALITY", str(opt.get("tex", "100")))
	zs.set("RENDER_RESOLUTION", str(opt.get("scale", "100")))
	zs.set("SHADOWS", str(opt.get("shadows", "1")) == "1")
	await _wait(1.0)
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	_watch = true
	_put("load; quality %s %s" % [str(gs.get("map_texture_quality")), RenderingServer.get_video_adapter_name()])
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	await _wait(3.0)
	var ingame: Node = get_tree().root.get_node_or_null("IngameMain")
	while ingame == null or bool(ingame.get_node("LoadingScreen").get("visible")):
		await get_tree().process_frame
		ingame = get_tree().root.get_node_or_null("IngameMain")
	_put("loading screen gone; quality %s" % str(gs.get("map_texture_quality")))
	await _wait(8.0)
	_put("alive")
	var f: FileAccess = FileAccess.open(OUT + "done_start.json", FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	get_tree().quit()
