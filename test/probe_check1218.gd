extends Node
# In-game check of the 2026-12-18 batch: Ranked crown fire, tall flag width, and on the owner's Sagittarius copy the
# race-order dots, Delete (disconnect, numbers kept), Shift + Delete (renumber) and point-into-gate merge. Everything
# happens in memory: the editor is closed without saving, the leaderboard pref is put back.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_1218/"
const TRACK: String = "user_1797537933_0341"

var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	for f: String in DirAccess.get_files_at(OUT):
		DirAccess.remove_absolute(OUT + f)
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

func _shot(label: String, crop: Rect2i = Rect2i()) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if crop.size.x > 0:
		img = img.get_region(crop)
		img.resize(crop.size.x * 4, crop.size.y * 4, Image.INTERPOLATE_NEAREST)
	elif img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	_n += 1
	img.save_jpg(OUT + "%02d_%s.jpg" % [_n, label], 0.92)
	_log("shot %02d %s" % [_n, label])

func _route_str(track: Dictionary) -> String:
	var parts: Array = []
	for e: Dictionary in track.get("route", []):
		var s: String = ("%d:%s" % [e["item"], e["mark"]]) if e.has("mark") else ("%d%s" % [e["item"], "<" if e.get("flip", false) else ">"])
		parts.append(s + ("(off)" if e.get("off", false) else ""))
	return " ".join(parts)

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)
	var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	var mod: Node = boot.get_node_or_null("Mod") if boot != null else null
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
	if int(mod.get("_attached_to")) == 0:
		_log("FAIL not attached")
		get_tree().quit()
		return
	var tr: RefCounted = mod.get("tracks")
	var page: Control = mod.get("page")
	var pause: Node = get_tree().root.get_node("IngameMain").get_node("%PauseMenu")
	var path: String = OS.get_user_data_dir() + "/racemod/tracks/%s.json" % TRACK
	var mtime0: int = FileAccess.get_modified_time(path)
	var own_lb: bool = bool(tr.get("prefs").get("leaderboards", true))

	# 1. Ranked crown fire.
	mod.call("set_pref", "leaderboards", true)
	gs.call("set_paused", true)
	await _wait(1.0)
	pause.call("open_page", "Racing")
	page.call("refresh")
	await _wait(1.5)
	await _shot("ranked_page")
	var fire: Control = page.get("_board_fire")
	if fire != null:
		var r: Rect2 = fire.get_global_rect().grow(18.0)
		for k: int in 3:
			await _shot("crown_fire_zoom_%d" % k, Rect2i(r))
			await _wait(0.13)
		_log("fire visible %s rect %s" % [fire.is_visible_in_tree(), str(fire.get_global_rect())])

	# 2. The owner's Sagittarius copy in the editor, line tool.
	var t: Dictionary = tr.call("get_track", TRACK)
	if t.is_empty():
		_log("FAIL no track " + TRACK)
	else:
		mod.call("select_zone", str(t.get("zone", "large")))
		mod.call("select_track", TRACK)
		await _wait(0.8)
		mod.call("open_editor", false, TRACK)
		await _wait(2.0)
		var ed: Control = mod.get("editor")
		var course: Node3D = mod.get("course")
		var ov: Control = mod.get("overview")
		ed.call("set_tool", "line")
		await _wait(0.8)
		await _shot("line_tool_dots")
		var track: Dictionary = ed.get("track")
		var n_route: int = (track["route"] as Array).size()
		var cps0: int = course.call("checkpoints").size()
		_log("route %d entries, %d timed: %s" % [n_route, cps0, _route_str(track)])

		# 3. Tall vs short flag, side by side near the start pad.
		var spawn: Transform3D = course.call("spawn_transform")
		var base: Vector3 = spawn.origin + spawn.basis.x * 3.0
		var items: Array = track["items"]
		items.append({"gate": "ZPXT", "pos": [base.x, base.y - 0.3, base.z], "yaw": 0.0, "on": -1})
		items.append({"gate": "ZPX", "pos": [base.x + 1.4, base.y - 0.3, base.z], "yaw": 0.0, "on": -1})
		items.append({"gate": "ZCXT", "pos": [base.x - 1.4, base.y - 0.3, base.z], "yaw": 0.0, "on": -1})
		course.call("rebuild")
		ed.call("set_tool", "move")
		ov.call("fly_to", base + Vector3(0.0, 2.6, 7.5), base + Vector3(0.0, 2.4, 0.0), 50.0, true)
		await _wait(1.2)
		await _shot("flags_tall_short")
		var cat: RefCounted = mod.get("catalog")
		_log("aabb ZPXT %s  ZPX %s" % [str(cat.call("aabb", "ZPXT")), str(cat.call("aabb", "ZPX"))])
		items.resize(items.size() - 3)
		course.call("rebuild")
		mod.call("frame_zone", true)
		ed.call("set_tool", "line")
		await _wait(1.0)

		# 4. Delete on a gate point: disconnected, numbers kept.
		var route: Array = track["route"]
		var slot: int = -1
		for k: int in range(1, route.size()):
			if not (route[k] as Dictionary).has("mark"):
				slot = k
				break
		ed.call("_line_cut_gate", slot, false)
		await _wait(0.8)
		_log("Delete slot %d: route %d entries (was %d), timed %d (was %d): %s" % [slot, route.size(), n_route,
				course.call("checkpoints").size(), cps0, _route_str(track)])
		_log("line points %d" % (course.get("guide").get("loop_points") as PackedVector3Array).size())
		await _shot("gate_disconnected")

		# 5. A race-line point dropped on that gate's dot: merged back in where the point was.
		var off_entry: Dictionary = route[slot]
		var dot: Dictionary = {}
		for d: Dictionary in ed.call("_connect_dots"):
			if not d.has("pad") and not d.has("mark") and int(d["item"]) == int(off_entry["item"]) and int(d.get("opening", 0)) == int(off_entry.get("opening", 0)):
				dot = d
		var shape: Array = track.get("line_shape", [])
		if not shape.is_empty() and not dot.is_empty():
			var k: int = 0
			for i: int in shape.size():
				if int((shape[i] as Dictionary).get("after", -1)) == slot - 1:
					k = i
					break
			var sp_after: int = int((shape[k] as Dictionary).get("after", -1))
			ed.call("_line_merge", k, Game_vec3((shape[k] as Dictionary)["pos"]), dot)
			await _wait(0.8)
			_log("merged point %d (after %d): route %d entries, timed %d: %s" % [k, sp_after, route.size(),
					course.call("checkpoints").size(), _route_str(track)])
			await _shot("point_merged")
		else:
			_log("merge skipped: shape %d dot %s" % [shape.size(), str(not dot.is_empty())])

		# 6. Shift + Delete: out of the order, the later ones move up.
		ed.call("_line_cut_gate", slot, true)
		await _wait(0.8)
		_log("Shift+Delete slot %d: route %d entries, timed %d: %s" % [slot, route.size(), course.call("checkpoints").size(), _route_str(track)])
		await _shot("gate_removed_renumbered")

		ed.set("dirty", false)
		mod.call("close_editor", "", false)
		await _wait(1.0)
	_log("track file untouched: %s" % str(FileAccess.get_modified_time(path) == mtime0))
	mod.call("set_pref", "leaderboards", own_lb)
	_log("done")
	get_tree().quit()

static func Game_vec3(a: Variant) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
