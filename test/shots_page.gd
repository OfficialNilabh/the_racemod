extends Node
# Screenshots for the GitHub page (docs/img), from the real game with the mod.
#   python tools/qa_line_run.py --run page --mode page --script test/shots_page.gd
var cfg: Dictionary = {}
var OUT: String = ""
var mod: Node
var course: Node3D
var gs: Node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/shots/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 120
	if gs != null and mod != null:
		# no controller in a test: the display would say DISARMED over every picture
		for k: String in ["armed", "arm_hint"]:
			(gs.get("OSD_VALUES") as Dictionary)[k] = ""

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _save(label: String, view: Viewport = null) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = (view if view != null else get_tree().root).get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1920 * img.get_height() / img.get_width(), Image.INTERPOLATE_LANCZOS)
	img.save_png(OUT + label + ".png")
	print("[page] ", label)

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	gs = get_tree().root.get_node("ZGamestate")
	get_tree().root.get_node("ZSettings").set("FPS_DEBUG", false)      # in memory only
	mod = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.5)
	await _wait(1.5)
	mod.call("_apply_sky", "sunny")
	_hide_tools()
	course = mod.get("course")
	var pause: Node = get_tree().root.get_node("IngameMain").get_node("%PauseMenu")
	var page: Control = mod.get("page")
	var editor: Control = mod.get("editor")
	gs.call("set_paused", true)
	await _wait(0.8)
	pause.call("open_page", "Racing")
	await _wait(1.0)
	mod.call("set_pref", "line", true)
	if str(cfg["set"].get("only", "")) != "race":
		# the menu: a big track, and the list open
		mod.call("select_track", "builtin_multigp_champs_2025")
		await _wait(3.0)
		await _save("racing_page")
		mod.call("select_track", "builtin_mambo_left_or_right_intermediate")
		await _wait(3.0)
		page.call("_open_popup", page.get("_track_popup"))
		await _wait(0.8)
		await _save("track_list")
		page.call("_open_popup", null)
		await _wait(0.4)
		# the builder with a piece in hand
		mod.call("open_editor", false, "builtin_mambo_left_or_right_intermediate")
		await _wait(2.0)
		editor.call("set_order_numbers", true)
		await _wait(1.0)
		await _save("builder")
		editor.set("selected", 6)
		editor.call("_refresh_selection")
		editor.call("focus_selected")
		await _wait(1.5)
		await _save("builder_piece")
		editor.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(1.0)
		# free cameras in the level
		var sub: SubViewport = SubViewport.new()
		sub.size = Vector2i(1920, 1080)
		sub.world_3d = course.get_world_3d()
		sub.msaa_3d = Viewport.MSAA_4X
		sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(sub)
		var cam: Camera3D = Camera3D.new()
		sub.add_child(cam)
		cam.current = true
		var views: Array = [
			["hero_left", "builtin_mambo_left_or_right_intermediate", Vector3(-9.0, 2.2, 6.5), Vector3(5.0, 3.2, -1.0), 62.0],
			["hero_towers", "builtin_mambo_two_towers_beginner", Vector3(-15.5, 2.0, 4.5), Vector3(0.0, 4.2, 0.0), 62.0],
			["slalom", "builtin_mambo_sabbath_slalom_beginner", Vector3(24.0, 4.5, 12.5), Vector3(-4.0, 1.0, -1.0), 58.0],
		]
		for v: Array in views:
			mod.call("select_track", v[1])
			await _wait(1.5)
			course.call("set_line_visible", true)
			var c: Vector3 = Vector3(14.925, 16.625, -27.729)
			cam.fov = v[4]
			cam.look_at_from_position(c + v[2], c + v[3])
			await _wait(1.0)
			await _save(v[0], sub)
		# tracks of the other courts: the camera of the menu, without the menu
		for id: String in ["builtin_multigp_gq_2025_spring", "builtin_racegow_2025_s5t8", "builtin_multigp_champs_2025", "builtin_racegow_2026_s6t3"]:
			mod.call("select_track", id)
			await _wait(4.0)
			var ov: Control = mod.get("overview")
			var own: Camera3D = null
			for n: Node in ov.find_children("*", "Camera3D", true, false):
				own = n as Camera3D
			if own != null:
				cam.global_transform = own.global_transform
				cam.fov = own.fov
				cam.keep_aspect = own.keep_aspect
				await _wait(0.6)
				await _save("court_" + id.trim_prefix("builtin_"), sub)
		sub.queue_free()
	# in the race: the drone held on the racing line, the game's own picture with its display
	var player: Node3D = get_tree().root.get_node("IngameMain").get_node("%Player") as Node3D
	for spec: Array in [["builtin_mambo_left_or_right_intermediate", 0.25], ["builtin_mambo_two_towers_beginner", 0.2], ["builtin_multigp_gq_2025_spring", 0.2], ["builtin_mambo_sabbath_slalom_beginner", 0.3]]:
		mod.call("select_track", spec[0])
		await _wait(1.0)
		mod.call("start_race")
		await _wait(1.5)
		var L: PackedVector3Array = PackedVector3Array((course.get("guide") as Node).get("run_points"))
		var at: int = int(L.size() * float(spec[1]))
		var pos: Vector3 = L[at]
		var dir: Vector3 = (L[mini(at + 24, L.size() - 1)] - pos).normalized()
		var aim: Basis = Basis.looking_at(Vector3(dir.x, 0, dir.z).normalized()).rotated(Vector3(dir.x, 0, dir.z).normalized().cross(Vector3.UP).normalized(), deg_to_rad(-28.0))
		for k: int in 240:
			await get_tree().physics_frame
			player.set("linear_velocity", dir * 14.0)
			player.set("angular_velocity", Vector3.ZERO)
			player.global_transform = Transform3D(aim, pos)
		await _save("fpv_" + str(spec[0]).trim_prefix("builtin_"))
		gs.call("set_paused", true)
		await _wait(0.6)
		pause.call("open_page", "Racing")
		await _wait(0.4)
	var f: FileAccess = FileAccess.open("D:/ClaudeProjects/zone-racemod/test/line_qa/%s/done_%s.json" % [cfg["run"], cfg["mode"]], FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	get_tree().quit()


# The game's own frame-rate graph and chat line.
func _hide_tools() -> void:
	for n: Node in get_tree().root.find_children("*", "CanvasItem", true, false):
		var s: Script = n.get_script()
		var p: String = s.resource_path if s != null else ""
		if n is LineEdit and (n as LineEdit).placeholder_text.begins_with("Type to chat"):
			(n as CanvasItem).visible = false
			print("[page] hidden ", n.get_path())
		if p.contains("fps") or p.contains("perf") or p.contains("frame") or str(n.name).to_lower().contains("fps") or str(n.name).to_lower().contains("frametime"):
			(n as CanvasItem).visible = false
			print("[page] hidden ", n.get_path(), " ", p)
