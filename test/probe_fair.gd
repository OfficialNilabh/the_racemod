extends Node
# Fair-settings probe (owner 2026-12-17): wind and Aero v2 held off during a race and given back after; HUD drone panel.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_fair/"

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
	var own_wind: Variant = gsets.get("WIND_SPEED_KPH")
	var own_aero: Variant = gsets.get("AERO_V2_BETA")
	gsets.set("WIND_SPEED_KPH", 20)
	gsets.set("AERO_V2_BETA", true)
	gs.call("set_paused", false)
	await _wait(1.0)
	_log("free flight: wind %s aero %s" % [gsets.get("WIND_SPEED_KPH"), gsets.get("AERO_V2_BETA")])
	mod.call("select_track", "builtin_multigp_io_2026_main_stage")
	await _wait(1.0)
	mod.call("start_race")
	await _wait(0.5)
	gs.call("set_paused", false)
	await _wait(2.0)
	_log("racing: wind %s aero %s" % [gsets.get("WIND_SPEED_KPH"), gsets.get("AERO_V2_BETA")])
	gsets.set("WIND_SPEED_KPH", 35)
	await _wait(0.5)
	_log("after /set wind 35 mid-race: wind %s" % gsets.get("WIND_SPEED_KPH"))
	await _shot("race_hud_drone")
	var pause: Node = get_tree().root.get_node("IngameMain").get_node("%PauseMenu")
	var handler: Node = get_tree().root.get_node("IngameMain").find_child("TrackHandler", true, false)
	if handler == null:
		for n: Node in get_tree().get_nodes_in_group("track_handler"):
			handler = n
	_log("handler %s" % str(handler))
	if handler != null:
		handler.call("clear_current_track")
	await _wait(1.0)
	_log("race ended: wind %s aero %s" % [gsets.get("WIND_SPEED_KPH"), gsets.get("AERO_V2_BETA")])
	# Open track (maker's lock off, in memory only), Ranked off: any drone, nothing held, no times.
	var G: GDScript = load("res://racemod/game.gd")
	var own_ranked: bool = bool(tr.get("prefs").get("leaderboards", true))
	mod.call("set_pref", "leaderboards", false)
	var tid: String = "builtin_multigp_io_2026_main_stage"
	var trk: Dictionary = tr.get_track(tid)
	trk["drone_lock"] = false
	gsets.set("WIND_SPEED_KPH", 20)
	gs.call("set_paused", true)
	G.select_vehicle("2.5in_freestyle")
	await _wait(1.0)
	mod.call("select_track", "builtin_multigp_gq_2025_spring")
	await _wait(0.5)
	mod.call("select_track", tid)
	await _wait(1.0)
	mod.call("start_race")
	await _wait(0.5)
	gs.call("set_paused", false)
	await _wait(2.0)
	_log("open unranked: vehicle %s wind %s" % [G.vehicle_id(), gsets.get("WIND_SPEED_KPH")])
	var n_before: int = tr.records(tid).size()
	mod.call("race_finished", tid, 45678, [0, 1000])
	_log("open unranked finish: records %d -> %d" % [n_before, tr.records(tid).size()])
	await _shot("race_hud_open")
	gs.call("set_paused", true)
	await _wait(0.5)
	pause.call("open_page", "Racing")
	await _wait(1.0)
	await _shot("racing_page_open")
	mod.call("set_pref", "leaderboards", true)
	await _wait(0.5)
	_log("ranked on: race still loaded %s" % str(handler.call("has_track")))
	mod.call("start_race")
	await _wait(0.5)
	gs.call("set_paused", false)
	await _wait(2.0)
	_log("open ranked: vehicle %s wind %s" % [G.vehicle_id(), gsets.get("WIND_SPEED_KPH")])
	await _shot("race_hud_open_ranked")
	gs.call("set_paused", true)
	await _wait(0.5)
	pause.call("open_page", "Racing")
	await _wait(1.0)
	await _shot("racing_page_open_ranked")
	mod.call("set_pref", "leaderboards", own_ranked)
	handler.call("clear_current_track")
	trk.erase("drone_lock")
	await _wait(0.5)
	pause.call("open_page", "Racing")
	mod.call("open_editor", true)
	await _wait(2.0)
	var editor: Control = mod.get("editor")
	await _shot("editor_drone_locked")
	var box: Node = editor.get("_drone_box")
	for c: Node in box.get_children():
		if c is CheckButton:
			(c as CheckButton).button_pressed = false
			break
	await _wait(0.5)
	await _shot("editor_drone_open")
	editor.set("dirty", false)
	mod.call("close_editor", "", false)
	await _wait(1.0)
	gsets.set("WIND_SPEED_KPH", own_wind)
	gsets.set("AERO_V2_BETA", own_aero)
	_log("DONE")
	get_tree().quit()
