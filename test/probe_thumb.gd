extends Node
# Pictures of the race map without the menu, for the map's card on the title screen: test/line_qa/<run>/thumb/*.jpg
#   python tools/qa_line_run.py --run thumb --mode thumb --script test/probe_thumb.gd
var cfg: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	_run.call_deferred()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _run() -> void:
	var out: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(out + "thumb")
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
	await _wait(1.0)
	gs.call("set_paused", true)
	await _wait(0.8)
	get_tree().root.get_node("IngameMain").get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(1.0)
	var o: Control = mod.get("overview")
	o.set("solid", false)
	# id, position, looked at, fov
	var shots: Array = [
		["a", "builtin_fai_twg_2025_chengdu", Vector3(60, 45, 30), Vector3(4, 14, -34), 55.0],
		["b", "builtin_fai_twg_2025_chengdu", Vector3(-62, 38, 12), Vector3(8, 14, -30), 55.0],
		["c", "builtin_multigp_champs_2026", Vector3(95, 45, -10), Vector3(160, 6, -75), 55.0],
		["d", "builtin_fai_twg_2025_chengdu", Vector3(120, 95, 130), Vector3(-30, 5, -20), 50.0],
		["e", "builtin_fai_twg_2025_chengdu", Vector3(18, 24, 12), Vector3(6, 16, -40), 65.0],
		["f", "builtin_fai_twg_2025_chengdu", Vector3(45, 27, -75), Vector3(-10, 14, -15), 60.0],
		["g", "builtin_multigp_champs_2023", Vector3(40, 30, 80), Vector3(-6, 14, 38), 60.0],
	]
	for sky: String in ["sunny", "cloudy_sunny"]:
		mod.call("_apply_sky", sky)
		for s: Array in shots:
			if str((mod.get("course").get("track") as Dictionary).get("id")) != str(s[1]):
				mod.call("select_track", s[1])
			o.call("fly_to", s[2], s[3], s[4], true)
			await _wait(0.6)
			await RenderingServer.frame_post_draw
			var img: Image = (o.get("viewport") as SubViewport).get_texture().get_image()
			img.save_jpg(out + "thumb/%s_%s.jpg" % [s[0], sky], 0.92)
	var f: FileAccess = FileAccess.open(out + "done_thumb.json", FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	get_tree().quit()
