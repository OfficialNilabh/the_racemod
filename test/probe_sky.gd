extends Node
# Skies, a gate outside the three zones, the track maker's preview camera, and the line in previews.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/sky/"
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
	var pause: Node = get_tree().root.get_node("IngameMain").get_node("%PauseMenu")
	pause.call("open_page", "Racing")
	mod.call("select_track", "builtin_multigp_gq_2026")
	await _wait(2.0)
	var course: Node3D = mod.get("course")
	_log("menu preview: line visible=%s" % str((course.get("guide") as Node3D).visible))
	var we0: WorldEnvironment = get_tree().root.get_node("IngameMain/Map").get_node("Environment/WorldEnvironment")
	var e0: Environment = we0.environment
	_log("env: tonemap %d white %.2f exposure %.2f bg_energy %.2f ambient src %d energy %.2f sky_contrib %.2f fog %s density %.4f light_energy %.2f glow %s ssao %s" % [e0.tonemap_mode, e0.tonemap_white, e0.tonemap_exposure, e0.background_energy_multiplier, e0.ambient_light_source, e0.ambient_light_energy, e0.ambient_light_sky_contribution, str(e0.fog_enabled), e0.fog_density, (get_tree().root.get_node("IngameMain/Map/Environment/DirectionalLight3D") as DirectionalLight3D).light_energy, str(e0.glow_enabled), str(e0.ssao_enabled)])
	var overview0: Control = mod.get("overview")
	for sky: Array in mod.get("SKIES"):
		mod.call("set_pref", "sky", str(sky[0]))
		await _wait(1.2)
		var light: DirectionalLight3D = get_tree().root.get_node("IngameMain/Map").get_node_or_null("Environment/DirectionalLight3D")
		_log("sky %s: sun dir %s energy %.2f colour %s bg %.2f ambient %.2f" % [str(sky[0]), str(-light.global_transform.basis.z) if light else "-", light.light_energy if light else 0.0, str(light.light_color) if light else "-", we0.environment.background_energy_multiplier, we0.environment.ambient_light_energy])
		await _shot("sky_" + str(sky[0]))
		overview0.call("fly_to", Vector3(-60, 6, 40), Vector3(0, 8, -40), 60.0, true)
		await _wait(0.6)
		await _shot("horizon_" + str(sky[0]))
		mod.call("frame_zone", true)
	mod.call("set_pref", "sky", "cloudy_sunny")
	if OS.get_cmdline_user_args().has("--skies-only"):
		var f0: FileAccess = FileAccess.open(prefs, FileAccess.WRITE)
		if f0 != null and saved.size() > 0:
			f0.store_buffer(saved)
			f0.close()
		_log("DONE")
		get_tree().quit()
		return
	# Editor: a gate on the lawn west of the field (outside every zone).
	mod.call("open_editor", true)
	await _wait(1.5)
	var editor: Control = mod.get("editor")
	var overview: Control = mod.get("overview")
	overview.call("fly_to", Vector3(-112, 25, 25), Vector3(-112, 0, 0), 55.0, true)
	await _wait(0.8)
	editor.call("_begin_new", "C02", true)
	overview.set("pointer_override", overview.call("unproject", Vector3(-112, 0, 0)))
	await _wait(0.3)
	editor.call("_update_drag")
	var d: Dictionary = editor.get("_drag")
	_log("gate on the lawn outside the zones: valid=%s pos=%s" % [str(d.get("valid")), str(d.get("pos"))])
	editor.call("_drop")
	overview.set("pointer_override", null)
	await _wait(0.5)
	await _shot("editor_outside_zone")
	# Preview camera from the current view.
	overview.call("fly_to", Vector3(-95, 12, 30), Vector3(-112, 0, 0), 50.0, true)
	await _wait(0.5)
	var shot: Dictionary = overview.call("current_shot")
	(editor.get("track") as Dictionary)["preview"] = {"pos": [shot["pos"].x, shot["pos"].y, shot["pos"].z], "look": [shot["look"].x, shot["look"].y, shot["look"].z], "fov": 50.0}
	editor.set("selected", -1)
	editor.call("_refresh_selection")
	await _wait(0.3)
	await _shot("editor_preview_panel")
	editor.call("save")
	var id: String = str((editor.get("track") as Dictionary)["id"])
	mod.call("close_editor", id, false)
	await _wait(1.5)
	var cam: Camera3D = overview.get("camera")
	_log("menu camera after closing: at %s (preview set at %s)" % [str(cam.global_position.snappedf(0.1)), str((shot["pos"] as Vector3).snappedf(0.1))])
	await _shot("menu_with_preview_cam")
	# Clean up the test track.
	mod.get("tracks").call("delete_user_track", id)
	var f: FileAccess = FileAccess.open(prefs, FileAccess.WRITE)
	if f != null and saved.size() > 0:
		f.store_buffer(saved)
		f.close()
	_log("DONE")
	get_tree().quit()
