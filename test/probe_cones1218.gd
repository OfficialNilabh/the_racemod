extends Node
# In-game check of the rebuilt marker cones (C14b-e, half height, normal-map ridges): catalog sizes + a close shot of
# Ursa's cone lines. Shots + log in test/shots_cones1218/. Saves nothing.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_cones1218/"
var _lines: PackedStringArray = PackedStringArray()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()

func _log(t: String) -> void:
	_lines.append(t)
	print("[probe] ", t)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	img.save_jpg(OUT + label + ".jpg", 0.9)
	_log("shot " + label)

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod").get_node_or_null("Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var w: float = 0.0
	while int(mod.get("_attached_to")) == 0 and w < 150.0:
		await _wait(0.5)
		w += 0.5
	await _wait(2.0)
	var catalog: RefCounted = mod.get("catalog")
	for id: String in ["C14b", "C14c", "C14d", "C14e"]:
		_log("%s aabb %s" % [id, catalog.aabb(id)])
	mod.call("select_track", "builtin_multigp_gq_2025_spring")
	await _wait(3.0)
	var track: Dictionary = (mod.get("course") as Node3D).get("track")
	var cones: Array = track.get("cones", [])
	_log("Ursa cones %d" % cones.size())
	gs.call("set_paused", false)
	var ov: Control = mod.get("overview")
	var c: Vector3 = Vector3(float(cones[60]["pos"][0]), float(cones[60]["pos"][1]), float(cones[60]["pos"][2]))
	ov.call("fly_to", c + Vector3(1.2, 0.6, 1.2), c, 50.0, true)
	await _wait(1.5)
	await _shot("cones_close")
	ov.call("fly_to", c + Vector3(4.0, 2.5, 4.0), c, 50.0, true)
	await _wait(1.5)
	await _shot("cones_wide")
	_log("DONE")
	get_tree().quit()
