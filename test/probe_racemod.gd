extends Node
# In-game check of the race mod, run through tools\run_game_script.ps1 -Graphics.
# Loads the map "the_racemod" offline, walks through the Racing page, the editor and a race, and saves
# screenshots + a log to D:/ClaudeProjects/zone-racemod/test/shots/. Names no game class.

const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots/"

var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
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
	_n += 1
	var path: String = OUT + "%02d_%s.jpg" % [_n, label]
	img.save_jpg(path, 0.9)
	_log("shot %s %s" % [path, str(img.get_size())])


func _mod() -> Node:
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	return boot.get_node_or_null("Mod") if boot != null else null


func _fps(seconds: float) -> float:
	var t0: int = Time.get_ticks_usec()
	var frames: int = 0
	while Time.get_ticks_usec() - t0 < int(seconds * 1000000.0):
		await get_tree().process_frame
		frames += 1
	return float(frames) / (float(Time.get_ticks_usec() - t0) / 1000000.0)


var _saved: Dictionary = {}
var _ghosts_before: Array = []


# The test flies fake laps and flips preferences: put the player's own files back afterwards.
func _keep(path: String) -> void:
	_saved[path] = FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null


func _restore() -> void:
	for path: String in _saved:
		if _saved[path] == null:
			if FileAccess.file_exists(path):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		else:
			var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
			if f != null:
				f.store_buffer(_saved[path])
				f.close()


func _run() -> void:
	_keep("user://racemod/data/times.json")
	_keep("user://racemod/data/prefs.json")
	_ghosts_before = Array(DirAccess.get_files_at("user://racemod/data/ghosts")) if DirAccess.dir_exists_absolute("user://racemod/data/ghosts") else []
	await _wait(2.0)
	# Landscape main monitor, whatever the game last used.
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_current_screen(DisplayServer.get_primary_screen())
	await _wait(0.3)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)
	_log("window %s on screen %d" % [str(DisplayServer.window_get_size()), DisplayServer.window_get_current_screen()])
	var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
	var steam: Node = get_tree().root.get_node_or_null("ZSteam")
	_log("steam owns game: %s" % str(steam.get("OWNS_GAME") if steam != null else null))
	var mod: Node = _mod()
	_log("mod node: %s" % str(mod))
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
	_log("attached after %.1f s: %s" % [waited, str(int(mod.get("_attached_to")) != 0)])
	if int(mod.get("_attached_to")) == 0:
		await _shot("not_attached")
		_log("FAIL not attached")
		get_tree().quit()
		return
	await _wait(1.5)
	await _shot("drone_page")

	var pause: Node = get_tree().root.get_node("IngameMain").get_node("%PauseMenu")
	var tracks: RefCounted = mod.get("tracks")
	var catalog: RefCounted = mod.get("catalog")
	var course: Node3D = mod.get("course")
	_log("zones: %s" % str(tracks.zones.keys()))
	for zone_id: String in tracks.zones:
		var names: Array = []
		for t: Dictionary in tracks.tracks_for(zone_id):
			names.append("%s(%d gates, %d items)" % [str(t.get("name")), (t.get("route") as Array).size(), (t.get("items") as Array).size()])
		_log("tracks %s: %s" % [zone_id, str(names)])

	# ---- Racing page, three sizes
	pause.call("open_page", "Racing")
	await _wait(2.5)
	await _shot("racing_large")
	_log("fps racing page large: %.0f" % await _fps(1.5))
	for zone_id: String in ["medium", "small", "large"]:
		mod.call("select_zone", zone_id)
		await _wait(3.0)
		await _shot("racing_" + zone_id)
		var list: Array = tracks.tracks_for(zone_id)
		if list.size() > 1:
			mod.call("select_track", str(list[1].get("id")))
			await _wait(1.0)
			await _shot("racing_%s_track2" % zone_id)
			mod.call("select_track", str(list[0].get("id")))
	var page: Control = mod.get("page")

	# ---- review 3: drawer, stepping through tracks, export + auto-import, drone lock
	page.call("_open_popup", page.get("_sort_popup"))
	await _wait(0.8)
	await _shot("sort_popup")
	page.call("_open_popup", page.get("_track_popup"))
	await _wait(0.8)
	await _shot("track_popup")
	page.call("close_drawer")
	var seen: Array = []
	for i: int in tracks.all_tracks().size():
		mod.call("step_track", 1)
		seen.append(str(mod.get("track_id")))
		await _wait(2.2)
		await _shot("track_" + str(mod.get("track_id")).replace("builtin_", ""))
	_log("step through all tracks: %s" % str(seen))
	await _wait(1.5)
	await _shot("after_stepping")
	var exported: String = tracks.export_track(tracks.get_track(str(mod.get("track_id"))))
	var dropped: String = ProjectSettings.globalize_path("user://racemod/My Tracks/_probe_import.json")
	var count_before: int = tracks.all_tracks().size()
	DirAccess.copy_absolute(exported, dropped)
	await _wait(2.5)
	_log("exported %s; copy dropped into the tracks folder: %d -> %d tracks" % [exported.get_file(), count_before, tracks.all_tracks().size()])
	page.call("_open_popup", page.get("_track_popup"))
	await _wait(0.5)
	await _shot("list_with_import")
	page.call("close_drawer")
	DirAccess.remove_absolute(dropped)
	DirAccess.remove_absolute(exported)
	await _wait(2.5)
	_log("file removed again: %d tracks" % tracks.all_tracks().size())
	var zsettings: Node = get_tree().root.get_node("ZSettings")
	var own_before: String = JSON.stringify(zsettings.get("VEHICLE_SETTINGS"))
	var quad: Node3D = get_tree().root.get_node("IngameMain").get_node("%Player")
	for zone_id: String in ["small", "large"]:
		mod.call("select_zone", zone_id)
		await _wait(0.6)
		if (course.get("track") as Dictionary).is_empty():
			_log("drone lock %s: no track" % zone_id)
			continue
		var want: Dictionary = tracks.drone_of(course.get("track"))
		gs.call("set_paused", false)
		await _wait(0.8)
		var live: Dictionary = quad.call("get_vehicle_settings")
		_log("drone lock %s: selected=%s wanted=%s weight=%s/%s thrust=%s/%s" % [zone_id, str(gs.get("selected_vehicle_id")), str(want["vehicle"]), str(live.get("weight")), str(want["specs"].get("weight")), str(live.get("thrust")), str(want["specs"].get("thrust"))])
		get_tree().root.get_node("IngameMain").call("switch_vehicle", "5in_freestyle" if str(want["vehicle"]) != "5in_freestyle" else "5in_racer")
		await _wait(0.5)
		_log("drone lock %s: after a switch attempt selected=%s" % [zone_id, str(gs.get("selected_vehicle_id"))])
		gs.call("set_paused", true)
		await _wait(0.6)
	_log("pilot's own saved tuning untouched: %s" % str(own_before == JSON.stringify(zsettings.get("VEHICLE_SETTINGS"))))
	pause.call("open_page", "Drone")
	await _wait(0.8)
	await _shot("drone_page_locked")
	pause.call("open_page", "Racing")
	await _wait(0.5)

	# ---- editor: new track on the large field, place by "mouse"
	mod.call("select_zone", "large")
	await _wait(1.0)
	mod.call("open_editor", true)
	await _wait(2.5)
	await _shot("editor_empty")
	_log("new track: drone panel open=%s editable=%s" % [str((mod.get("editor").get("_drone_panel") as Control).visible), str(not bool((mod.get("editor").get("track") as Dictionary).get("created", true)))])
	(mod.get("editor").get("_drone_button") as Button).button_pressed = false
	var editor: Control = mod.get("editor")
	var overview: Control = mod.get("overview")
	var size: Vector2 = get_tree().root.get_visible_rect().size
	var spots: Array = [Vector2(0.45, 0.55), Vector2(0.55, 0.45), Vector2(0.68, 0.5), Vector2(0.6, 0.66)]
	var ids: Array = ["C26", "C01S", "C20e", "C02"]
	for i: int in ids.size():
		if not catalog.has(str(ids[i])):
			_log("catalogue has no %s" % str(ids[i]))
			continue
		editor.call("_begin_new", str(ids[i]), true)
		overview.set("pointer_override", size * (spots[i] as Vector2))
		await _wait(0.35)
		editor.call("_update_drag")
		var drag: Dictionary = editor.get("_drag")
		_log("ghost %s valid=%s snap=%s pos=%s" % [str(ids[i]), str(drag.get("valid")), str(drag.get("snap")), str(drag.get("pos"))])
		if i == 1:
			await _shot("editor_ghost")
		editor.call("_drop")
		await _wait(0.2)
	# a stack module onto the first 5x5 gate, a flag onto a corner, and one on a bad spot
	if catalog.has("C01S") and catalog.has("C01"):
		# A plain 5x5 gate goes on top of the stack module (the module carries, the gate sits).
		var items: Array = (editor.get("track") as Dictionary)["items"]
		var base: int = -1
		for i: int in items.size():
			if str(items[i].get("gate")) == "C01S":
				base = i
		if base >= 0:
			var base_pos: Vector3 = Vector3(float(items[base]["pos"][0]), float(items[base]["pos"][1]) + 1.0, float(items[base]["pos"][2]))
			editor.call("_begin_new", "C01", true)
			overview.set("pointer_override", overview.call("unproject", base_pos))
			await _wait(0.35)
			editor.call("_update_drag")
			var d2: Dictionary = editor.get("_drag")
			_log("stack ghost valid=%s snap=%s on=%s pos=%s" % [str(d2.get("valid")), str(d2.get("snap")), str(d2.get("on")), str(d2.get("pos"))])
			await _shot("editor_stack_ghost")
			editor.call("_drop")
			await _wait(0.2)
			if catalog.has("C13a"):
				editor.call("_begin_new", "C13a", true)
				var mount: Array = catalog.flag_mounts("C01S")[0]
				var base_xf: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(float(items[base].get("yaw", 0.0)))), Vector3(float(items[base]["pos"][0]), float(items[base]["pos"][1]), float(items[base]["pos"][2])))
				overview.set("pointer_override", overview.call("unproject", base_xf * Vector3(float(mount[0]), float(mount[1]) - 0.2, float(mount[2]))))
				await _wait(0.35)
				editor.call("_update_drag")
				var d3: Dictionary = editor.get("_drag")
				_log("flag ghost valid=%s snap=%s on=%s pos=%s" % [str(d3.get("valid")), str(d3.get("snap")), str(d3.get("on")), str(d3.get("pos"))])
				await _shot("editor_flag_ghost")
				editor.call("_drop")
				await _wait(0.2)
	editor.call("_begin_new", "C02" if catalog.has("C02") else str(catalog.order[0]), true)
	overview.set("pointer_override", size * Vector2(0.62, 0.12))
	await _wait(0.35)
	editor.call("_update_drag")
	_log("far ghost valid=%s" % str((editor.get("_drag") as Dictionary).get("valid")))
	await _shot("editor_bad_ghost")
	editor.call("_cancel_drag")
	overview.set("pointer_override", null)
	editor.set("selected", 0)
	editor.call("_refresh_selection")
	await _wait(0.5)
	await _shot("editor_selected")
	_log("editor: line visible=%s" % str((course.get("guide") as Node3D).visible))
	_log("editor track: %d items, %d route" % [((editor.get("track") as Dictionary)["items"] as Array).size(), ((editor.get("track") as Dictionary)["route"] as Array).size()])
	overview.call("zoom", 6.0)
	await _wait(1.2)
	await _shot("editor_zoomed")
	editor.call("cycle_snap")
	await _wait(0.4)
	await _shot("editor_fine_grid")
	editor.call("cycle_snap")
	editor.call("cycle_snap")
	# leave without saving (test track is not kept)
	editor.set("dirty", false)
	editor.call("request_exit")
	await _wait(1.0)

	# ---- editor in the small room (cut-away view)
	mod.call("select_zone", "small")
	await _wait(1.0)
	mod.call("open_editor", false)
	await _wait(3.0)
	await _shot("editor_small")
	editor.set("dirty", false)
	editor.call("request_exit")
	await _wait(1.0)

	# ---- the three review points of 2026-12-15: no numbers, line only in a race, respawn at the active track
	var guide: Node3D = course.get("guide")
	pause.call("open_page", "Racing")
	mod.call("select_zone", "large")
	await _wait(1.0)
	_log("menu view: line visible=%s, Label3D nodes=%d" % [str(guide.visible), course.find_children("*", "Label3D", true, false).size()])
	mod.call("select_zone", "small")
	await _wait(1.0)
	_log("selected small: respawn=%s default=%s" % [str((gs.get("respawn_transform") as Transform3D).origin), str((gs.get("default_respawn") as Transform3D).origin)])
	gs.call("set_paused", false)
	await _wait(1.0)
	var drone: Node3D = get_tree().root.get_node("IngameMain").get_node("%Player")
	_log("closed with Escape/Resume: player=%s line visible=%s" % [str(drone.global_position), str(guide.visible)])
	drone.global_position += Vector3(2.0, 1.0, -2.0)
	await _wait(0.3)
	get_tree().root.get_node("IngameMain").call("respawn")
	await _wait(0.5)
	_log("after respawn (R): player=%s" % str(drone.global_position))
	gs.call("set_paused", true)
	await _wait(0.8)

	# ---- free flight from the side bar's Fly button
	mod.call("select_zone", "medium")
	await _wait(0.8)
	pause.call("open_page", "Racing")
	await _wait(0.5)
	(pause.get_node("%Fly") as Button).pressed.emit()
	await _wait(1.5)
	_log("fly: paused=%s has_track=%s player=%s" % [str(gs.get("is_paused")), str(get_tree().root.get_node("IngameMain/TrackHandler").call("has_track")), str((get_tree().root.get_node("IngameMain").get_node("%Player") as Node3D).global_position)])
	await _shot("free_flight_medium")
	gs.call("set_paused", true)
	await _wait(0.8)

	# ---- race on each zone's first track
	var handler: Node = get_tree().root.get_node("IngameMain/TrackHandler")
	var player: Node3D = get_tree().root.get_node("IngameMain").get_node("%Player")
	for zone_id: String in ["small", "medium", "large"]:
		mod.call("select_zone", zone_id)
		await _wait(0.8)
		if not bool(course.call("can_race")):
			_log("race %s: no track of this size, skipped" % zone_id)
			continue
		mod.call("start_race")
		await _wait(2.0)
		_log("race %s: has_track=%s gates=%d player=%s" % [zone_id, str(handler.call("has_track")), (course.call("checkpoints") as Array).size(), str(player.global_position)])
		var play: Node = pause.find_child("PlayButton", true, false)
		await _shot("race_start_" + zone_id)
		_log("race %s: line visible=%s" % [zone_id, str(guide.visible)])
		_log("fps race %s: %.0f" % [zone_id, await _fps(1.5)])
		# Carry the drone through every checkpoint, the way a flight would cross them.
		var cps: Array = course.call("checkpoints")
		var passed_before: int = int(handler.get("_gates_passed"))
		var laps: int = int((course.get("track") as Dictionary).get("laps", 3))
		for lap: int in laps:
			for i: int in cps.size():
				await _carry(player, cps[i])
		await _carry(player, cps[0])
		await _wait(0.3)
		_log("race %s: gates passed %d -> %d, best now %d ms, osd=%s" % [zone_id, passed_before, int(handler.get("_gates_passed")), tracks.best_ms(str((course.get("track") as Dictionary).get("id"))), str(gs.get("OSD_VALUES").get("race_completed", ""))])
		await _shot("race_done_" + zone_id)
		gs.call("set_paused", true)
		await _wait(0.8)
	pause.call("open_page", "Racing")
	await _wait(1.5)
	# Fill the board of the large track with a few more runs to see the list (the times file is put back after).
	for ms: int in [41234, 39870, 44012, 38455, 47300]:
		tracks.add_record(str((course.get("track") as Dictionary).get("id")), ms, 3)
	tracks.clear_records("probe_dummy")
	page.call("refresh")
	await _wait(0.6)
	var board: Control = page.get("_board")
	_log("board visible=%s rows=%d" % [str(board.is_visible_in_tree()), (page.get("_board_list") as Node).get_child_count()])
	await _shot("racing_after_races")
	# ---- review 4: splits, ghost, scoreboard in the level, mirror
	var shown: String = str(mod.call("shown_id"))
	var recs: Array = tracks.records(shown)
	_log("splits of the best run: %d values" % ((recs[0] as Dictionary).get("splits", []) as Array).size() if not recs.is_empty() else "no records")
	var ghost: Node3D = mod.get("ghost")
	_log("ghost saved: %d floats, file=%s" % [(ghost.get("_play") as PackedFloat32Array).size(), str(FileAccess.file_exists("user://racemod/data/ghosts/" + shown.validate_filename() + ".ghost"))])
	var board3d: Node3D = mod.get("board")
	_log("board in level: visible=%s at %s" % [str(board3d.visible), str(board3d.global_position)])
	var bpos: Vector3 = board3d.global_position
	var fwd: Vector3 = board3d.global_transform.basis.z
	overview.call("fly_to", bpos + fwd * 22.0 + Vector3(0, 2, 0), bpos, 45.0, true)
	await _wait(1.0)
	await _shot("board_in_level")
	mod.call("frame_zone", true)
	var before: Array = _centre_of(course.get("track"))
	mod.call("set_pref", "mirror", true)
	await _wait(1.5)
	var after: Array = _centre_of(course.get("track"))
	_log("mirror: id=%s centre before %s after %s; extent before %s after %s" % [str((course.get("track") as Dictionary).get("id")), str(before[0]), str(after[0]), str(before[1]), str(after[1])])
	await _shot("mirrored")
	mod.call("set_pref", "mirror", false)
	await _wait(1.0)
	_restore()
	for f: String in DirAccess.get_files_at("user://racemod/data/ghosts"):
		if not _ghosts_before.has(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path("user://racemod/data/ghosts/" + f))
	_log("DONE")
	get_tree().quit()


func _centre_of(track: Dictionary) -> Array:
	var lo: Vector3 = Vector3(INF, 0, INF)
	var hi: Vector3 = Vector3(-INF, 0, -INF)
	for item: Dictionary in track.get("items", []):
		var p: Array = item["pos"]
		lo = Vector3(minf(lo.x, float(p[0])), 0, minf(lo.z, float(p[2])))
		hi = Vector3(maxf(hi.x, float(p[0])), 0, maxf(hi.z, float(p[2])))
	return [((lo + hi) * 0.5).snappedf(0.01), (hi - lo).snappedf(0.01)]


# Moves the player through one checkpoint over a few physics frames.
func _carry(player: Node3D, cp: Dictionary) -> void:
	var pos: Vector3 = cp["pos"]
	var dir: Vector3 = cp["dir"]
	for step: float in [-0.6, -0.14, 0.12, 0.6]:
		player.global_position = pos + dir * step
		if "linear_velocity" in player:
			player.set("linear_velocity", dir * 2.0)
		await get_tree().physics_frame
		await get_tree().physics_frame
		await get_tree().physics_frame
