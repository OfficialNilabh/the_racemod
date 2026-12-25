extends Node
# Leaderboard probe (owner 2026-12-17): numbered crowns, top 10 + trash-bag row, gold Ranked theme vs practice, stadium top 5,
# HUD. Demo records are put in memory only (times.json is never written) and the old ones restored.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_board/"

var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	for f: String in DirAccess.get_files_at(OUT):
		DirAccess.remove_absolute(OUT + f)
	_run.call_deferred()

func _log(text: String) -> void:
	_lines.append(text)
	print("[probe] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f != null:
		f.store_string("\n".join(_lines))
		f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	_n += 1
	img.save_jpg(OUT + "%02d_%s.jpg" % [_n, label], 0.9)
	_log("shot %02d %s" % [_n, label])

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)
	var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	var mod: Node = boot.get_node_or_null("Mod") if boot != null else null
	if mod == null or gs == null:
		_log("FAIL mod not loaded")
		get_tree().quit()
		return
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	if int(mod.get("_attached_to")) == 0:
		_log("FAIL not attached")
		get_tree().quit()
		return
	var tr: RefCounted = mod.get("tracks")
	var gsets: Node = get_tree().root.get_node("ZSettings")
	var page: Control = mod.get("page")
	var board: Node = mod.get("board")
	var pause: Node = get_tree().root.get_node("IngameMain").get_node("%PauseMenu")
	var G: GDScript = load("res://racemod/game.gd")
	var me: String = G.pilot_name()
	var tid: String = "builtin_multigp_io_2026_main_stage"
	var times: Dictionary = tr.get("_times")
	var had: Variant = times.get(tid)
	var own_lb: bool = bool(tr.get("prefs").get("leaderboards", true))
	var names: Array = ["NOVA", "KESTREL", "BLADE", "ORBIT", "TORQUE", "VAPOR", "RIPPLE", "ZENITH", "FLUX", "GLINT", "MANTIS"]
	var demo: Array = []
	for k: int in names.size():
		demo.append({"time_ms": 41000 + k * 830, "laps": 3, "pilot": names[k], "date": "2026-12-17 12:00", "splits": [], "vehicle": "5in_racer"})
	demo.append({"time_ms": 41000 + 11 * 830 + 400, "laps": 3, "pilot": me, "date": "2026-12-17 12:00", "splits": [], "vehicle": "5in_racer"})
	times[tid] = demo
	_log("pilot %s, demo rows %d (player 12th)" % [me, demo.size()])
	mod.call("set_pref", "leaderboards", true)
	mod.call("select_track", tid)
	gs.call("set_paused", true)
	await _wait(1.0)
	pause.call("open_page", "Racing")
	page.call("refresh")
	await _wait(1.5)
	await _shot("ranked_board")
	await _save_viewport(board, "stadium_ranked")
	# Practice via the crown switch itself (toast too).
	var sw: CheckButton = page.get("_ranked")
	sw.button_pressed = false
	await _wait(0.4)
	await _shot("practice_board_toast")
	await _wait(1.5)
	await _save_viewport(board, "stadium_practice")
	sw.button_pressed = true
	await _wait(2.5)
	await _shot("ranked_again")
	# The player without a time: the "## name 00:00:00" row.
	times[tid] = demo.slice(0, 11)
	page.call("refresh")
	await _wait(1.5)
	await _shot("ranked_no_own_time")
	await _save_viewport(board, "stadium_no_own_time")
	# HUD in a race, ranked then practice.
	times[tid] = demo
	mod.call("start_race")
	await _wait(0.5)
	gs.call("set_paused", false)
	await _wait(2.0)
	await _shot("hud_ranked")
	gs.call("set_paused", true)
	await _wait(0.5)
	pause.call("open_page", "Racing")
	await _wait(0.5)
	sw.button_pressed = false
	await _wait(0.5)
	mod.call("start_race")
	await _wait(0.5)
	gs.call("set_paused", false)
	await _wait(2.0)
	await _shot("hud_practice")
	# Restore.
	if had == null:
		times.erase(tid)
	else:
		times[tid] = had
	mod.call("set_pref", "leaderboards", own_lb)
	_log("restored")
	_log("DONE")
	get_tree().quit()

func _save_viewport(board: Node, label: String) -> void:
	var vp: SubViewport = board.get("_viewport")
	if vp == null:
		_log("no stadium viewport")
		return
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	_n += 1
	img.save_jpg(OUT + "%02d_%s.jpg" % [_n, label], 0.9)
	_log("shot %02d %s (stadium screen)" % [_n, label])
