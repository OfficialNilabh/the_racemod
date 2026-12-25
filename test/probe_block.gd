extends Node
# What is left of the time a click on another track takes, part by part (second visit, everything loaded).
#   python tools/qa_line_run.py --run block --mode block --script test/probe_block.gd
var cfg: Dictionary = {}

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 90

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _run() -> void:
	await _wait(2.0)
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
	await _wait(2.0)
	var tracks: RefCounted = mod.get("tracks")
	var course: Node3D = mod.get("course")
	var guide: Node3D = course.get("guide")
	var sums: Dictionary = {}
	var add := func(key: String, t: int) -> void:
		if not sums.has(key):
			sums[key] = []
		(sums[key] as Array).append(float(Time.get_ticks_usec() - t) / 1000.0)
	for lap: int in 2:
		sums.clear()
		var i: int = 0
		for tr: Dictionary in tracks.call("all_tracks"):
			i += 1
			if i % 3 != 0:
				continue
			var id: String = str(tr["id"])
			var t: int = Time.get_ticks_usec()
			mod.call("select_track", id)
			add.call("select_track", t)
			await get_tree().process_frame
			t = Time.get_ticks_usec(); tracks.call("save_prefs"); add.call("save_prefs", t)
			var copy: Dictionary = (course.get("track") as Dictionary).duplicate(true)
			t = Time.get_ticks_usec(); course.call("show_track", copy); add.call("show_track", t)
			t = Time.get_ticks_usec(); course.call("refresh_route", true); add.call("  refresh_route", t)
			t = Time.get_ticks_usec(); course.call("_rebuild_cones"); add.call("    cones", t)
			t = Time.get_ticks_usec(); course.call("path_nodes"); add.call("    path_nodes", t)
			t = Time.get_ticks_usec(); course.call("structure_frames"); add.call("    structure_frames", t)
			t = Time.get_ticks_usec(); course.call("structure_tops"); add.call("    structure_tops", t)
			var m: ArrayMesh = ArrayMesh.new()
			t = Time.get_ticks_usec(); guide.call("_add_strip", m, guide.get("loop_points"), guide.get("loop_s"), true); add.call("    strip", t)
			t = Time.get_ticks_usec(); course.call("_redraw", []); add.call("  redraw", t)
			t = Time.get_ticks_usec(); mod.get("ghost").call("set_track", "x"); mod.get("ghost").call("set_track", mod.call("shown_id")); add.call("ghost", t)
			t = Time.get_ticks_usec(); mod.call("_place_board"); add.call("board", t)
			t = Time.get_ticks_usec(); mod.call("frame_zone", false); add.call("frame_zone", t)
			t = Time.get_ticks_usec(); mod.get("page").call("refresh_selection"); add.call("refresh_selection", t)
			await _wait(0.1)
	var out: Array = []
	for k: String in sums:
		var a: Array = sums[k]
		a.sort()
		out.append("%-20s median %6.1f  p90 %6.1f  max %6.1f" % [k, a[a.size() / 2], a[int(a.size() * 0.9)], a[-1]])
	var f: FileAccess = FileAccess.open("D:/ClaudeProjects/zone-racemod/test/line_qa/%s/done_block.json" % cfg["run"], FileAccess.WRITE)
	f.store_string("\n".join(out))
	f.close()
	get_tree().quit()
