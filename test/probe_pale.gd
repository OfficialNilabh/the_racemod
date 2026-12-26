extends Node
# The racing line on the courts with a light floor, in the bright and in the dusk sky: menu picture and the drone's view in an AI replay.
#   python tools/qa_line_run.py --run pale --mode pale --script test/probe_pale.gd
const TRACKS: Array = ["builtin_dis_utt15_2026", "builtin_racegow_2025_s5t3", "builtin_racegow_2025_s5t5", "builtin_racegow_2026_s5t7", "builtin_dis_utt8_2024"]
var cfg: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 90

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_jpg(path, 0.9)

func _run() -> void:
	var out: String = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/shots/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(out)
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
	await _wait(2.0)
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var ai: Node = mod.get("ai")
	for id: String in TRACKS:
		var k: String = id.trim_prefix("builtin_")
		gs.call("set_paused", true)
		await _wait(0.4)
		ingame.get_node("%PauseMenu").call("open_page", "Racing")
		mod.call("select_track", id)
		await _wait(5.0)
		for sky: String in ["sunny", "industrial_sunset"]:
			mod.call("_apply_sky", sky)
			await _wait(1.0)
			await _shot(out + "%s_menu_%s.jpg" % [k, sky])
		if str(ai.call("start")) != "":
			continue
		var replay: Node = null
		for i: int in 240:
			await _wait(0.25)
			var r: Variant = ingame.get("_replay")
			if r != null and is_instance_valid(r) and r.get("_track") != null:
				replay = r
				break
		if replay == null:
			continue
		for sky: String in ["sunny", "industrial_sunset"]:
			mod.call("_apply_sky", sky)
			replay.call("_seek", 0.0)
			replay.call("_toggle_play")
			await _wait(3.5)
			replay.call("_toggle_play")
			await _wait(0.3)
			await _shot(out + "%s_race_%s.jpg" % [k, sky])
		if ingame.has_method("close_replay"):
			ingame.call("close_replay")
		elif replay.has_signal("closed"):
			replay.emit_signal("closed")
		await _wait(1.0)
	var f: FileAccess = FileAccess.open(out + "../done_pale.json", FileAccess.WRITE)
	f.store_string("{}")
	f.close()
	get_tree().quit()
