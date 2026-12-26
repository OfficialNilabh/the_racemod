extends Node
# The gizmo's blue up arrow (2026-12-26): a normal gate becomes a tower and back, what stands on it goes along, one undo
# takes the whole drag back, moving and turning a tower keeps its height. Nothing is saved.
var OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_lift/"
var _lines: PackedStringArray = PackedStringArray()
var _n: int = 0
var _fails: int = 0
var editor: Control
var overview: Control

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
	f.store_string("\n".join(_lines))
	f.close()

func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
	_log(("ok    " if ok else "FAIL  ") + what)

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	_n += 1
	img.save_jpg(OUT + "%02d_%s.jpg" % [_n, label], 0.9)

func _item(i: int) -> Dictionary:
	return (editor.get("track") as Dictionary)["items"][i]

func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

func _y(i: int) -> float:
	return float((_item(i)["pos"] as Array)[1])

# Grabs the arrow `key`, moves the pointer to `by` metres along `dir` from there in steps, lets go.
func _pull(key: String, dir: Vector3, by: float, shot: String = "") -> void:
	editor.call("_place_gizmo")
	var gz: Dictionary = editor.get("_gizmo")
	var c: Vector3 = gz["centre"]
	var from: Vector3 = c + dir * float(gz["radius"]) * 0.8
	overview.set("pointer_override", overview.call("unproject", from))
	var h: Dictionary = editor.call("_handle_at_pointer")
	_check(str(h.get("key")) == key, "the pointer picks the %s arrow: %s" % [key, str(h.get("key"))])
	editor.call("_use_handle", h)
	for k: int in 12:
		overview.set("pointer_override", overview.call("unproject", from + dir * by * float(k + 1) / 12.0))
		editor.call("_update_drag")
		await get_tree().process_frame
	if shot != "":
		await _shot(shot)
	editor.call("_drop")
	await _wait(0.3)

func _run() -> void:
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node_or_null("ZGamestate")
	var boot: Node = get_tree().root.get_node_or_null("ZRaceMod")
	var mod: Node = boot.get_node_or_null("Mod") if boot != null else null
	var prefs_text: String = FileAccess.get_file_as_string("user://racemod/data/prefs.json")
	var before: PackedStringArray = DirAccess.get_files_at("user://racemod/My Tracks")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	await _wait(4.0)
	overview = mod.get("overview")
	mod.call("open_editor", false, "builtin_multigp_gq_2026")
	await _wait(2.5)
	editor = mod.get("editor")
	editor.call("set_tool", "move")
	# A plain 7x6 gate on its own, and one with a flag or gate on it.
	var gi: int = -1
	var stack: int = -1
	var items: Array = (editor.get("track") as Dictionary)["items"]
	for i: int in items.size():
		if not (editor.get("TOWER_OF") as Dictionary).has(str(items[i]["gate"])) or int(items[i].get("on", -1)) >= 0 or float(items[i].get("lift", 0.0)) > 0.0:
			continue
		if (editor.call("_on_chain", i) as Array).is_empty():
			gi = i if gi < 0 else gi
		else:
			stack = i if stack < 0 else stack
	_log("plain gate %d, gate with things on it %d of %d" % [gi, stack, items.size()])
	for which: int in [gi, stack]:
		if which < 0:
			continue
		var name_: String = "plain" if which == gi else "stack"
		editor.set("selected", which)
		editor.call("_refresh_selection")
		var gp: Vector3 = _v(_item(which)["pos"])
		overview.call("fly_to", gp + Vector3(7.0, 6.0, 9.0), gp + Vector3(0, 2.0, 0), 55.0, true)
		await _wait(1.0)
		editor.call("_place_gizmo")
		await _shot(name_ + "_arrow")
		var gid: String = str(_item(which)["gate"])
		var chain: Array = editor.call("_on_chain", which)
		var ys: Array = chain.map(func(i: int) -> float: return _y(i))
		await _pull("lift", Vector3.UP, 2.4, name_ + "_lifting")
		_check(absf(float(_item(which).get("lift", 0.0)) - 2.471) < 0.002, "2.4 m up snaps to two gates high: %.3f, %s -> %s" % [float(_item(which).get("lift", 0.0)), gid, str(_item(which)["gate"])])
		_check(absf(_y(which) - gp.y - 2.471) < 0.002, "the gate stands %.3f m higher" % (_y(which) - gp.y))
		for k: int in chain.size():
			_check(absf(_y(chain[k]) - ys[k] - 2.471) < 0.002, "what stands on it went along: %s" % str(_item(chain[k])["gate"]))
		await _shot(name_ + "_tower")
		# Turning and moving it keep the height.
		editor.call("rotate_selected", 45.0)
		await _wait(0.2)
		_check(absf(_y(which) - gp.y - 2.471) < 0.002, "Q / E keep the height: %.3f" % (_y(which) - gp.y))
		editor.call("_place_gizmo")
		var gz: Dictionary = editor.get("_gizmo")
		var c: Vector3 = gz["centre"]
		var r: float = float(gz["radius"]) * float(editor.get("RING_R"))
		overview.set("pointer_override", overview.call("unproject", c + Vector3(r, 0, 0).rotated(Vector3.UP, 0.4)))
		editor.call("_use_handle", editor.call("_handle_at_pointer"))
		overview.set("pointer_override", overview.call("unproject", c + Vector3(r, 0, 0).rotated(Vector3.UP, 1.2)))
		editor.call("_update_drag")
		editor.call("_drop")
		await _wait(0.3)
		_check(absf(_y(which) - gp.y - 2.471) < 0.002, "the ring keeps the height: %.3f" % (_y(which) - gp.y))
		var ax: Vector3 = ((editor.get("_gizmo") as Dictionary)["axes"][0] as Dictionary)["dir"]
		await _pull("x", ax, 1.5, name_ + "_moving")
		var p: Vector3 = _v(_item(which)["pos"])
		_check(Vector2(p.x - gp.x, p.z - gp.z).length() > 0.8 and absf(p.y - gp.y - 2.471) < 0.06, "an arrow moved it %.2f m, height over its old foot %.3f" % [Vector2(p.x - gp.x, p.z - gp.z).length(), p.y - gp.y])
		for k: int in 4:
			editor.call("undo")
		await _wait(0.2)
		_check(str(_item(which)["gate"]) == gid and absf(_y(which) - gp.y) < 0.002, "four undos bring the normal gate back: %s %.3f" % [str(_item(which)["gate"]), _y(which) - gp.y])
		editor.set("selected", which)
		editor.call("_refresh_selection")
		# To the top and back down to the ground.
		await _pull("lift", Vector3.UP, 9.0, name_ + "_top")
		_check(absf(float(_item(which).get("lift", 0.0)) - 4.942) < 0.002, "it stops at three gates high: %.3f" % float(_item(which).get("lift", 0.0)))
		await _wait(0.3)
		overview.call("fly_to", gp + Vector3(9.0, 8.0, 12.0), gp + Vector3(0, 4.0, 0), 55.0, true)
		await _wait(0.8)
		await _pull("lift", Vector3.UP, -8.0)
		_check(not _item(which).has("lift") and absf(_y(which) - gp.y) < 0.002 and str(_item(which)["gate"]) == gid, "pulled down it is the normal gate again: %s %.3f" % [str(_item(which)["gate"]), _y(which) - gp.y])
		# Esc in the middle of a drag leaves it as it was.
		editor.call("_place_gizmo")
		var g2: Dictionary = editor.get("_gizmo")
		overview.set("pointer_override", overview.call("unproject", (g2["centre"] as Vector3) + Vector3.UP * float(g2["radius"]) * 0.8))
		editor.call("_use_handle", editor.call("_handle_at_pointer"))
		overview.set("pointer_override", overview.call("unproject", (g2["centre"] as Vector3) + Vector3.UP * 3.0))
		editor.call("_update_drag")
		editor.call("_cancel_drag")
		editor.call("_refresh_selection")
		_check(not _item(which).has("lift") and editor.get("_turn_fx") == null, "a cancelled drag leaves the gate alone")
	# The banner under a raised gate: never sunk into the grass, and only the gate itself is a way through or a click.
	if gi >= 0:
		editor.set("selected", gi)
		editor.call("_refresh_selection")
		editor.call("set_lift", gi, 0.0)
		var g0: Vector3 = _v(_item(gi)["pos"])
		overview.call("fly_to", g0 + Vector3(5.0, 3.0, 7.0), g0 + Vector3(0, 1.6, 0), 55.0, true)
		await _wait(1.0)
		await _pull("lift", Vector3.UP, 0.42)
		_check(absf(float(_item(gi).get("lift", 0.0)) - 0.65) < 0.002, "a small pull gives the lowest raised gate: %.3f" % float(_item(gi).get("lift", 0.0)))
		await _shot("banner_low")
		editor.call("set_lift", gi, 0.5)
		_check(not _item(gi).has("lift"), "one step down from there is the normal gate")
		editor.call("set_lift", gi, 0.25)
		_check(absf(float(_item(gi).get("lift", 0.0)) - 0.65) < 0.002, "one step up is the lowest raised gate")
		editor.call("set_lift", gi, 2.471)
		await _wait(0.4)
		var top: Vector3 = _v(_item(gi)["pos"])
		var dots: Array = (editor.call("_connect_dots") as Array).filter(func(d: Dictionary) -> bool: return int(d["item"]) == gi)
		_check(dots.size() == 1 and absf((dots[0]["pos"] as Vector3).y - top.y - 0.92) < 0.05, "one way through a raised gate, in the gate: %d" % dots.size())
		var hit := func(y: float) -> bool:
			var at: Vector3 = top + Vector3.UP * y
			var side: Vector3 = Basis(Vector3.UP, deg_to_rad(float(_item(gi).get("yaw", 0.0)))) * Vector3(0, 0, 12)
			return not (editor.call("_ray_item", at + side, -side.normalized(), [gi]) as Dictionary).is_empty()
		_check(hit.call(1.0) and hit.call(-0.4), "the gate and its banner can be clicked")
		_check(not hit.call(-1.6) and not hit.call(4.0), "the poles under it and the air over it can not")
		overview.call("fly_to", g0 + Vector3(4.5, 2.6, 6.5), g0 + Vector3(0, 2.4, 0), 55.0, true)
		await _wait(1.0)
		editor.set("selected", -1)
		editor.call("_refresh_selection")
		await _shot("banner")
		editor.set("selected", gi)
		editor.call("set_lift", gi, 0.0)
	for tid: String in ["C04a", "C04b", "C29b", "C24e", "C17"]:
		var n: int = (mod.get("catalog").call("openings", tid) as Array).size()
		_check(n == (2 if tid == "C17" else 1), "%s: %d way(s) through, none under it" % [tid, n])
	# A piece that is no 7x6 gate has no up arrow.
	var other: int = -1
	for i: int in ((editor.get("track") as Dictionary)["items"] as Array).size():
		if not editor.call("_can_lift", str(_item(i)["gate"])) and int(_item(i).get("on", -1)) < 0:
			other = i
			break
	if other >= 0:
		editor.set("selected", other)
		editor.call("_refresh_selection")
		_check((editor.get("_gizmo") as Dictionary).get("axes", []).size() == 2, "%s keeps its two arrows" % str(_item(other)["gate"]))
	overview.set("pointer_override", null)
	editor.set("dirty", false)
	mod.call("close_editor", "", false)
	await _wait(1.0)
	var f: FileAccess = FileAccess.open("user://racemod/data/prefs.json", FileAccess.WRITE)
	f.store_string(prefs_text)
	f.close()
	for fn: String in DirAccess.get_files_at("user://racemod/My Tracks"):
		if not before.has(fn):
			DirAccess.remove_absolute("user://racemod/My Tracks/" + fn)
			_log("removed new track file " + fn)
	_log("DONE fails %d" % _fails)
	FileAccess.open(OUT + "done", FileAccess.WRITE).close()
	get_tree().quit()
