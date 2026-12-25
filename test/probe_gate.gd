extends Node
# Close look at the next gate in a race, twice 0.3 s apart, to see what moves; and whether the start pad shows.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/gate/"
var _lines: PackedStringArray = PackedStringArray()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()

func _log(t: String) -> void:
	_lines.append(t)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout

func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_jpg(OUT + name + ".jpg", 0.9)

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_current_screen(DisplayServer.get_primary_screen())
	await _wait(0.3)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)
	var prefs: String = "user://racemod/data/prefs.json"
	var saved: PackedByteArray = FileAccess.get_file_as_bytes(prefs) if FileAccess.file_exists(prefs) else PackedByteArray()
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	await _wait(1.0)
	var course: Node3D = mod.get("course")
	var pad: Node3D = course.get("_pad")
	# Fly straight from the title-screen state (Drone page, never the Racing page).
	gs.call("set_paused", false)
	await _wait(1.0)
	_log("free flight before opening Racing: start pad visible=%s" % str(pad.is_visible_in_tree()))
	gs.call("set_paused", true)
	mod.call("select_track", "builtin_multigp_gq_2026")
	await _wait(0.8)
	mod.call("set_pref", "line", true)
	mod.call("start_race")
	await _wait(1.5)
	_log("in race: start pad visible=%s" % str(pad.is_visible_in_tree()))
	var cps: Array = course.call("checkpoints")
	var cp: Dictionary = cps[0]
	var player: Node3D = get_tree().root.get_node("IngameMain").get_node("%Player")
	var dir: Vector3 = cp["dir"]
	var eye: Vector3 = (cp["pos"] as Vector3) - dir * 5.0
	for i: int in 3:
		player.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), eye)
		player.set("linear_velocity", Vector3.ZERO)
		player.set("angular_velocity", Vector3.ZERO)
		await _wait(0.3)
		await _shot("gate_%d" % i)
	mod.call("set_pref", "line", false)
	await _wait(0.3)
	player.global_transform = Transform3D(Basis.looking_at(dir, Vector3.UP), eye)
	await _wait(0.2)
	await _shot("gate_no_line")
	gs.call("set_paused", true)
	var f: FileAccess = FileAccess.open(prefs, FileAccess.WRITE)
	if f != null and saved.size() > 0:
		f.store_buffer(saved)
		f.close()
	_log("DONE")
	get_tree().quit()
