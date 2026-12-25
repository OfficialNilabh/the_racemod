extends Node
# Screenshots of every built-in track's racing line from above (editor view, nothing saved).
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/lines/"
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
	await _wait(1.0)
	var tracks: RefCounted = mod.get("tracks")
	var overview: Control = mod.get("overview")
	var editor: Control = mod.get("editor")
	var course: Node3D = mod.get("course")
	for zone_id: String in ["large", "medium"]:
		for t: Dictionary in tracks.tracks_for(zone_id):
			mod.call("select_track", str(t["id"]))
			await _wait(0.5)
			mod.call("open_editor", false)
			await _wait(0.8)
			# Straight down on the track's own box.
			var lo: Vector3 = Vector3(INF, 0, INF)
			var hi: Vector3 = Vector3(-INF, 0, -INF)
			for item: Dictionary in (course.get("track") as Dictionary)["items"]:
				var p: Array = item["pos"]
				lo = Vector3(minf(lo.x, float(p[0])), 0, minf(lo.z, float(p[2])))
				hi = Vector3(maxf(hi.x, float(p[0])), 0, maxf(hi.z, float(p[2])))
			var c: Vector3 = (lo + hi) * 0.5
			var span: float = maxf(hi.x - lo.x, (hi.z - lo.z) * 1.7) + 6.0
			overview.call("fly_to", c + Vector3(0, span * 0.95, 0.01), c, 55.0, true)
			for panel: String in ["_sel_panel", "_drone_panel"]:
				(editor.get(panel) as Control).visible = false
			await _wait(1.2)
			await RenderingServer.frame_post_draw
			var img: Image = get_tree().root.get_texture().get_image()
			img.save_jpg(OUT + str(t["id"]).replace("builtin_", "") + ".jpg", 0.9)
			var nodes: Array = course.call("path_nodes")
			var marks: int = 0
			for n: Dictionary in nodes:
				if str(n.get("type")) == "mark":
					marks += 1
			_log("%s: %d nodes (%d turns), lap %.1f m" % [str(t["id"]), nodes.size(), marks, float((course.get("guide") as Node3D).get("lap_length"))])
			(editor.get("_sel_panel") as Control).visible = true
			editor.set("dirty", false)
			editor.call("request_exit")
			await _wait(0.5)
	var f: FileAccess = FileAccess.open(prefs, FileAccess.WRITE)
	if f != null and saved.size() > 0:
		f.store_buffer(saved)
		f.close()
	_log("DONE")
	get_tree().quit()
