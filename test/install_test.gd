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

func _run() -> void:
	await _wait(5.0)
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
		if str(map.name) == "the_racemod":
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
	var races: Dictionary = {}
	for id: String in ["builtin_multigp_gq_2026", "builtin_racegow_2025_s5t1"]:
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
