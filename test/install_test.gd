extends Node
# A player's first start with the zip just unpacked (tools/install_test.py): title screen, custom maps, Play, Racing page,
# two tracks, a ranked race on each, its time on the board.  Pictures and a log in test/line_qa/install/.
var OUT: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/install/"
var _lines: PackedStringArray = PackedStringArray()
var _t0: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_t0 = Time.get_ticks_msec()
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 90

func _log(text: String) -> void:
	_lines.append("%7.1f %s" % [float(Time.get_ticks_msec() - _t0) / 1000.0, text])
	var f: FileAccess = FileAccess.open(OUT + "log_install.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_jpg(OUT + label + ".jpg", 0.88)

func _finish(res: Dictionary) -> void:
	_log("DONE " + JSON.stringify(res))
	var f: FileAccess = FileAccess.open(OUT + "done_install.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(res))
	f.close()
	get_tree().quit()

func _items(node: Node, out: Array) -> Array:
	var s: Script = node.get_script()
	if s != null and s.resource_path.ends_with("custom_map_list_item.gd"):
		out.append(node)
	for c: Node in node.get_children():
		_items(c, out)
	return out

# The map in the game's own ONLINE list, with the server's own record of it: does the game take the unpacked map as downloaded? Asks no server.
func _online_card() -> void:
	if not FileAccess.file_exists("D:/ClaudeProjects/zone-racemod/test/line_qa/online/done_look.json"):
		_log("not checked: the map in the online list (no copy of the server's record here)")
		return
	var rec: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/line_qa/online/done_look.json")) as Dictionary)["map"][1]
	var card: Node = (load("res://menus/server_browser_item2.tscn") as PackedScene).instantiate()
	card.call("set_lobby", {"id": "x", "name": "the_racemod by MAMBO", "type": "custom", "map_type": "custom", "map_id": rec["id"], "host": "", "players_online": 0, "thumbnail_url": "", "map": rec})
	get_tree().root.add_child(card)
	await _wait(0.5)
	var acts: Array = card.get("_actions")
	var one: Dictionary = acts[0] if not acts.is_empty() else {}
	_log("%s online the game offers %s for %s: %s" % ["ok  " if one.get("action") == Callable(card, "_play") else "FAIL",
			"PLAY" if one.get("action") == Callable(card, "_play") else "a download of " + str(one.get("text", "?")), card.get("map_name"), DirAccess.get_directories_at(OS.get_executable_path().get_base_dir().path_join("custom_maps"))])
	card.queue_free()

func _run() -> void:
	await _wait(5.0)
	await _online_card()
	_log("game folder %s, user data %s" % [OS.get_executable_path().get_base_dir(), OS.get_user_data_dir()])
	await _shot("1_first_start")
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var mod: Node = get_tree().root.get_node_or_null("ZRaceMod/Mod")
	if mod == null:
		_finish({"error": "the mod did not start"})
		return
	get_tree().current_scene.call("_go", "offline")
	await _wait(3.0)
	await _shot("2_maps")
	var item: Node = null
	for it: Node in _items(get_tree().root, []):
		var map: Variant = it.get("_custom_map")
		_log("listed: %s" % str(map.name))
		if str(map.name).begins_with("the_racemod"):
			item = it
	if item == null:
		_finish({"error": "the map is not in the list"})
		return
	(item.get_node("%PlayButton") as BaseButton).pressed.emit()
	var t: int = Time.get_ticks_msec()
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.25)
		if Time.get_ticks_msec() - t > 180000:
			await _shot("not_loaded")
			_finish({"error": "the map did not load"})
			return
	_log("in the map after %.1f s" % (float(Time.get_ticks_msec() - t) / 1000.0))
	await _wait(3.0)
	await _shot("3_in_map")
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var ingame: Node = get_tree().root.get_node("IngameMain")
	gs.call("set_paused", true)
	await _wait(1.0)
	await _shot("4_pause")
	ingame.get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(3.0)
	await _shot("5_racing")
	var files: Array = []
	for f: String in DirAccess.get_files_at(OS.get_executable_path().get_base_dir().path_join("mods")):
		files.append(f)
	_log("version %s, mods %s" % [(mod.get_script() as Script).get_script_constant_map().get("VERSION"), files])
	# The track files that run are the ones in the repo.
	var same: int = 0
	var dir: String = "D:/ClaudeProjects/zone-racemod/godot/racemod/tracks/"
	for f: String in DirAccess.get_files_at(dir):
		if FileAccess.get_md5(dir + f) == FileAccess.get_md5("res://racemod/tracks/" + f):
			same += 1
		else:
			_log("FAIL not the newest: " + f)
	_log("%d track files are the newest" % same)
	var races: Dictionary = {}
	for id: String in ["builtin_multigp_gq_2026", "builtin_racegow_2025_s5t4", "builtin_racegow_2025_s5t5"]:
		gs.call("set_paused", true)
		await _wait(0.5)
		mod.call("select_track", id)
		await _wait(4.0)
		await _shot("6_" + id)
		# A whole ranked race, the drone put into one opening after the other (the AI pilot is not in the mod any more).
		mod.call("set_pref", "leaderboards", true)
		mod.call("start_race")
		await _wait(1.5)
		var handler: Node = ingame.get_node("TrackHandler")
		var player: RigidBody3D = ingame.get_node("%Player")
		player.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		player.freeze = true
		var cps: Array = mod.get("course").call("checkpoints")
		var laps: int = int(mod.get("course").get("track").get("laps", 3))
		var board: Node = mod.get("board")
		var stand: Object = (board.get("_stands") as Dictionary)[str(board.get("_active"))]
		for k: int in cps.size() * laps + 1:
			player.global_position = ((cps[k % cps.size()] as Dictionary)["xf"] as Transform3D).origin
			handler.call("_on_gate_passed")
			await _wait(0.12)
			if k == cps.size() + 1:
				_log("clock in the race: %s" % stand.get("lamp_text"))
				await _shot("7_" + id)
		await _wait(2.5)
		var list: Array = mod.get("tracks").call("records", id)
		races[id] = {"times": list.size(), "best_ms": int(list[0]["time_ms"]) if not list.is_empty() else 0, "board": stand.get("key"), "print": stand.get("picture") != null,
				"boards": (board.get("_stands") as Dictionary).values().filter(func(q: Object) -> bool: return q.get("holder") != null and q.get("picture") != null).size()}
		_log(str(races[id]))
		player.freeze = false
	_finish({"map": true, "races": races})
