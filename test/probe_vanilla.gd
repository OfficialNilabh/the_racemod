extends Node
# The RaceGOW 6 races in the game WITHOUT the mod (owner 2026-12-25: "the races should run on vanilla the zone"): through the game's own Racing page, flown
# through its own gates, all laps.  The server address points nowhere for the test, so nothing leaves the PC.
# mode vanilla: the three of the zip, through the menu, all laps, pictures.  mode sweep: every file in the folder, one lap each, no menu.
#   python tools/clean_run.py --run vanilla --mode vanilla --script test/probe_vanilla.gd --no-mod --races D:/ClaudeProjects/zone-racemod/vanilla/races
#   ... --mode sweep ... --races D:/ClaudeProjects/zone-racemod/test/line_qa/export/races --timeout 1500
# The files and the racing lines flown come from test/probe_export.gd.
var cfg: Dictionary = {}
var OUT: String = ""
var _lines: PackedStringArray = PackedStringArray()
var _fails: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(OUT + "shots")
	get_tree().root.get_node("ZSettings").set("API_SERVER_URL", "http://127.0.0.1:9")
	_run.call_deferred()

func _process(_d: float) -> void:
	Engine.max_fps = 120

func _log(text: String) -> void:
	_lines.append(text)
	print("[vanilla] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log_%s.txt" % cfg["mode"], FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
	_log(("ok   " if ok else "FAIL ") + what)

func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout

func _shot(label: String, view: Viewport = null) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = (view if view != null else get_tree().root).get_texture().get_image()
	img.resize(1600, 900, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + "shots/%s.jpg" % label, 0.92)

func _v(a: Variant) -> Vector3:
	return Vector3(a[0], a[1], a[2])

# The map in the game's own ONLINE list, with the server's own record of it: does the game take the unpacked map as downloaded? Asks no server.
func _online_card() -> void:
	var rec: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/line_qa/online/done_look.json")) as Dictionary)["map"][1]
	var card: Node = (load("res://menus/server_browser_item2.tscn") as PackedScene).instantiate()
	card.call("set_lobby", {"id": "x", "name": "the_racemod by MAMBO", "type": "custom", "map_type": "custom", "map_id": rec["id"], "host": "", "players_online": 0, "thumbnail_url": "", "map": rec})
	get_tree().root.add_child(card)
	await _wait(0.5)
	var acts: Array = card.get("_actions")
	var one: Dictionary = acts[0] if not acts.is_empty() else {}
	_check(one.get("action") == Callable(card, "_play"), "online the game offers %s for %s: %s" % [
			"PLAY" if one.get("action") == Callable(card, "_play") else "a download of " + str(one.get("text", "?")), card.get("map_name"), DirAccess.get_directories_at(OS.get_executable_path().get_base_dir().path_join("custom_maps"))])
	card.queue_free()

# With a connection the game's list has the 70 online races of the map: ours must not stand in it a second time.
func _once(starter: Node) -> void:
	var online: Array = (JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/line_qa/online/done_look.json")) as Dictionary)["races the_racemod-1071"][1]
	var ours: Array = starter.call("_list", "the_racemod-1071")
	var all: Array = starter.get_script().Api.merged(ours, online)
	var names: Dictionary = {}
	for r: Dictionary in all:
		names[r["name"]] = true
	_check(all.size() == online.size() and names.size() == all.size() and all.slice(0, ours.size()).all(func(r: Dictionary) -> bool: return int(r["id"]) > 0 and str(r["name"]).begins_with("RaceGOW 6")),
			"with a connection: %d races, each once, the %d of the zip first and with the online leaderboard" % [all.size(), ours.size()])
	_check(starter.get_script().Api.merged(ours, [{"name": ours[0]["name"], "laps": 1, "data": {}}]).size() == ours.size() + 1, "a different race of the same name stays")

func _run() -> void:
	await _wait(2.0)
	await _online_card()
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	_check(get_tree().root.get_node_or_null("ZRaceMod") == null, "the race mod is not loaded")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://zone_races_times.json"))
	var starter: Node = get_tree().root.get_node("ZRaces")
	starter.set("_times", {})
	starter.set("_seen", "")
	var gs: Node = get_tree().root.get_node("ZGamestate")
	gs.set("selected_map_id", "5")
	var folder: String = "the_racemod"
	for d: String in DirAccess.get_directories_at(OS.get_executable_path().get_base_dir().path_join("custom_maps")):
		if d.begins_with("the_racemod"):
			folder = d
	gs.set("selected_custom_map_name", cfg["set"].get("map", folder))
	_once(starter)
	_check(gs.call("race_track_map_id") == "the_racemod-1071", "the game asks its server for the races of %s" % gs.call("race_track_map_id"))
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while get_tree().root.get_node_or_null("IngameMain/TrackHandler") == null or get_tree().root.find_child("hp1_hoop*", true, false) == null:
		await _wait(0.25)
	await _wait(5.0)
	var main: Node = get_tree().root.get_node("IngameMain")
	var th: Node = main.get_node("TrackHandler")
	var player: Node3D = main.get_node("%Player") as Node3D
	var menu: Node = get_tree().root.find_child("PauseMenu*", true, false)
	if menu == null:
		for n: Node in get_tree().root.find_children("*", "", true, false):
			if n.has_method("open_page") and n.has_method("_light_nav"):
				menu = n
	gs.call("set_paused", true)
	await _wait(1.0)
	var nav: Button = menu.get_node("%Nav/Racing") as Button
	_check(nav.is_visible_in_tree(), "\"Racing\" is in the game's pause menu")
	var page: Node = menu.get_node("%Racing")
	var lines: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("D:/ClaudeProjects/zone-racemod/test/line_qa/export/lines.json"))
	var space: PhysicsDirectSpaceState3D = player.get_world_3d().direct_space_state
	var sub: SubViewport = SubViewport.new()
	sub.size = Vector2i(1600, 900)
	sub.world_3d = player.get_world_3d()
	sub.msaa_3d = Viewport.MSAA_4X
	sub.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(sub)
	var cam: Camera3D = Camera3D.new()
	sub.add_child(cam)
	cam.fov = 60
	if str(cfg["mode"]) == "sweep":
		await _sweep(th, player, lines, space)
		return
	var many: int = DirAccess.get_files_at("D:/ClaudeProjects/zone-racemod/vanilla/races").size()
	for i: int in many:
		gs.call("set_paused", true)
		await _wait(0.5)
		nav.pressed.emit()
		page.call("show_list")
		await _wait(1.0)
		var rows: Array = page.get_node("%TracksContainer").get_children()
		if i == 0:
			_check(rows.size() == many, "%d races in the list" % rows.size())
			await _shot("page_list")
		(rows[i].get_node("PanelContainer") as Control).grab_focus()
		rows[i].emit_signal("clicked")
		await _wait(0.8)
		var det: Node = page.get("_details")
		var tr: Dictionary = det.get("_track")
		_check(lines.has(tr["name"]), "opened \"%s\"" % tr["name"])
		var L: Dictionary = lines[tr["name"]]
		(det.get_node("%StartRaceButton") as Button).pressed.emit()
		await _wait(1.0)
		_check(th.call("has_track") and not gs.get("is_paused"), "\"Start race\" loads it")
		_check(player.global_position.distance_to(_v(tr["data"]["spawn_point"])) < 1.0, "the drone stands at the start, %.2f m off, looking along the course" % player.global_position.distance_to(_v(tr["data"]["spawn_point"])))
		await _shot("%d_start" % i)
		# RaceGOW is flown with whoops 10 to 12 cm wide, its pipes stand a hand above the floor: a 5 inch does not fit there.
		var wide: float = 0.14 if str(tr["name"]).contains("RaceGOW") else 0.4
		var hit: String = _touch(L["loop"], player, space, wide * 0.5)
		_check(hit == "", "a %.2f m drone on the race line touches nothing %s" % [wide, hit])
		# fly it
		var path: PackedVector3Array = PackedVector3Array()
		for p: Array in L["run"]:
			path.append(_v(p))
		for lap: int in int(tr["laps"]) + 1:
			for p: Array in L["loop"]:
				path.append(_v(p))
		var seen: int = 0
		var time: String = ""
		var at: int = 0
		var pos: Vector3 = path[0]
		var frames: int = 0
		while at < path.size() - 1 and time == "":
			await get_tree().physics_frame
			var left: float = 14.0 / Engine.physics_ticks_per_second
			while left > 0.0 and at < path.size() - 1:
				var d: float = pos.distance_to(path[at + 1])
				if d > left:
					pos = pos.move_toward(path[at + 1], left)
					left = 0.0
				else:
					pos = path[at + 1]
					left -= d
					at += 1
			player.set("linear_velocity", Vector3.ZERO)
			player.global_position = pos
			seen = maxi(seen, int(th.get("_gates_passed")))
			time = str(gs.get("OSD_VALUES").get("race_completed", ""))
			frames += 1
			if frames == 260:
				await _shot("%d_flying" % i)
		var want: int = int(tr["laps"]) * (tr["data"]["gates"] as Array).size() + 1
		_check(time != "", "flown at 14 m/s: %d of %d gate passes before the finish, time %s" % [seen, want - 1, time if time != "" else "none"])
		await _wait(0.6)
		# pictures from outside
		var lo: Vector3 = path[0]
		var hi: Vector3 = lo
		for p: Vector3 in path:
			lo = lo.min(p)
			hi = hi.max(p)
		var mid: Vector3 = (lo + hi) / 2.0
		var span: float = maxf(hi.x - lo.x, (hi.z - lo.z) * 1.6)
		sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		cam.look_at_from_position(mid + Vector3(-span * 0.35, span * 0.38 + 2.0, span * 0.62), Vector3(mid.x, 17.6, mid.z))
		cam.current = true
		await _wait(0.8)
		await _shot("%d_outside" % i, sub)
		sub.render_target_update_mode = SubViewport.UPDATE_DISABLED
		gs.call("set_paused", true)
		nav.pressed.emit()
		page.call("open_track", tr)
		await _wait(0.8)
		var board: Array = (page.get("_details") as Node).get("_leaderboard")
		_check(board.size() == 1 and absf(float(board[0]["time_ms"]) / 1000.0 - float(time)) < 0.01, "the race's leaderboard shows %s" % [board])
		await _shot("%d_board" % i)
		th.call("clear_current_track")
	_check(FileAccess.file_exists("user://zone_races_times.json"), "times kept: %s" % FileAccess.get_file_as_string("user://zone_races_times.json").replace("\n", " "))
	_log("DONE, %d failed" % _fails)
	var f: FileAccess = FileAccess.open(OUT + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	get_tree().quit()


# What a small drone's body (0.4 m) touches on its way along the points, "" = nothing.
func _touch(points: Array, player: Node3D, space: PhysicsDirectSpaceState3D, radius: float = 0.2) -> String:
	var ball: SphereShape3D = SphereShape3D.new()
	ball.radius = radius
	var hits: int = 0
	var what: Dictionary = {}
	for p: Array in points:
		var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
		q.shape = ball
		q.transform.origin = _v(p)
		q.exclude = [(player as CollisionObject3D).get_rid()]
		var h: Array = space.intersect_shape(q, 1)
		if not h.is_empty():
			hits += 1
			var path: String = str((h[0]["collider"] as Node).get_path())
			what[path.get_slice("/", path.get_slice_count("/") - 3) if not path.contains("DynamicTrack") else path.get_slice("DynamicTrack/", 1).get_slice("/", 0)] = true
	return "" if hits == 0 else "%d of %d points: %s" % [hits, points.size(), what.keys()]


# Every race of the folder: loaded as the page does it, one lap flown along the mod's racing line at 60 m/s.
func _sweep(th: Node, player: Node3D, lines: Dictionary, space: PhysicsDirectSpaceState3D) -> void:
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var races: Array = get_tree().root.get_node("ZRaces").call("_list", "the_racemod")
	_check(races.size() == lines.size(), "%d races in the list" % races.size())
	gs.call("set_paused", false)
	var flown: int = 0
	var clear: int = 0
	for r: Dictionary in races:
		var one: Dictionary = r.duplicate(true)
		one["laps"] = 1
		gs.get("OSD_VALUES")["race_completed"] = ""
		th.call("load_dynamic_track", one)
		for _k: int in 4:
			await get_tree().physics_frame
		var L: Dictionary = lines[r["name"]]
		var path: PackedVector3Array = PackedVector3Array()
		for p: Array in L["run"] + L["loop"] + L["loop"]:
			path.append(_v(p))
		var hit: String = _touch(L["loop"], player, space)
		var pos: Vector3 = path[0]
		var at: int = 0
		var best: int = 0
		while at < path.size() - 1 and str(gs.get("OSD_VALUES").get("race_completed", "")) == "":
			await get_tree().physics_frame
			var left: float = 60.0 / Engine.physics_ticks_per_second
			while left > 0.0 and at < path.size() - 1:
				var d: float = pos.distance_to(path[at + 1])
				if d > left:
					pos = pos.move_toward(path[at + 1], left)
					left = 0.0
				else:
					pos = path[at + 1]
					left -= d
					at += 1
			player.set("linear_velocity", Vector3.ZERO)
			player.global_position = pos
			best = maxi(best, int(th.get("_gates_passed")))
		var done: bool = str(gs.get("OSD_VALUES").get("race_completed", "")) != ""
		flown += int(done)
		clear += int(hit == "")
		if not done or hit != "":
			var gates: Array = r["data"]["gates"]
			_log("%s %s: %s%s" % ["     " if done else "STOP ", L["id"], "" if done else "stuck after %d of %d gates (next: %s) " % [best, gates.size(), gates[best % gates.size()]["type"]], "line touches %s" % hit if hit != "" else ""])
		th.call("clear_current_track")
	_check(flown == races.size(), "%d of %d races flown to the finish" % [flown, races.size()])
	_log("%d of %d with a clear line" % [clear, races.size()])
	_log("DONE, %d failed" % _fails)
	var f: FileAccess = FileAccess.open(OUT + "done_%s.json" % cfg["mode"], FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	get_tree().quit()
