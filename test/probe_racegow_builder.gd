extends Node
# Showcase of the RaceGOW lattice builder (owner 2026-12-17: "show case the race gow track builder and its grid based
# system"). In the whoop room: a new track, the room's 1 ft grid, 24 in lattice cells placed cell by cell on it (upper
# cells turn into the bottomless top cell), then passes picked face by face with the editor's own face picker
# (add_face_pass, the same call as the "Fly in / Fly out" buttons), the racing line, and a camera orbit.
# Frames in test/shots_rg/ (f_0000.jpg ...), log in test/shots_rg/log.txt, the track saved to the player's tracks.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/shots_rg/"

var _lines: PackedStringArray = PackedStringArray()
var _frame: int = 0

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

# One video frame (30 fps); `hold` repeats it.
func _frames(hold: int = 1) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_tree().root.get_texture().get_image()
	if img.get_width() > 1920:
		img.resize(1920, 1080, Image.INTERPOLATE_LANCZOS)
	for i: int in hold:
		img.save_jpg(OUT + "f_%04d.jpg" % _frame, 0.9)
		_frame += 1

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
	await _wait(1.5)
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	var overview: Control = mod.get("overview")
	var editor: Control = mod.get("editor")
	var catalog: RefCounted = mod.get("catalog")
	var tracks: Node = mod.get("tracks")
	var course: Node3D = mod.get("course")
	if not catalog.get("gates").has("RGC") or not catalog.get("gates").has("RGCT"):
		_log("FAIL the lattice cells RGC / RGCT are not in the catalog")
		get_tree().quit()
		return
	pause.call("open_page", "Racing")
	await _wait(1.0)
	mod.set("zone_id", "small")
	mod.call("open_editor", true)
	await _wait(2.0)
	var track: Dictionary = editor.get("track")
	track["name"] = "RaceGOW builder showcase"
	var grid: float = float(tracks.call("zone_grid", "small", false))
	var pitch: float = float((catalog.call("stack", "RGC") as Dictionary).get("top", 0.6096))
	var ground: float = float(tracks.call("zone_ground", "small"))
	var c0: Vector3 = tracks.call("zone_center", "small")
	# Cells on whole grid steps: the 24 in cell is two 1 ft grid steps wide.
	var cell: float = snappedf(pitch, grid)
	# The 3 x 2 cell footprint centred in the room (6 x 6 x 3 m): the camera stays inside its walls.
	# Snapped the way the editor snaps a dropped cell: centres between the bold 24 in lines (odd grid steps from the
	# room's corner), so the cell edges sit on the bold lines.
	var zlo: Vector3 = tracks.call("zone_min", "small")
	var want: Vector3 = c0 - Vector3(pitch, 0.0, pitch * 0.5)
	var origin: Vector3 = Vector3(zlo.x + (roundf((want.x - zlo.x - grid) / (2.0 * grid)) * 2.0 + 1.0) * grid, ground,
			zlo.z + (roundf((want.z - zlo.z - grid) / (2.0 * grid)) * 2.0 + 1.0) * grid)
	_log("grid %.4f m, cell pitch %.4f m (stack top %.4f), origin %s" % [grid, cell, pitch, str(origin.snappedf(0.01))])
	var focus: Vector3 = origin + Vector3(cell, pitch * 0.9, cell * 0.5)
	var drone_btn: Button = editor.get("_drone_button")
	if drone_btn != null:
		drone_btn.button_pressed = false
	overview.call("fly_to", focus + Vector3(1.9, 1.5, -2.0), focus, 62.0, true)
	await _wait(0.6)
	await _frames(30)
	# The lattice: ground row A B C / D E F, then A2 C2 E2 on top, C3 on C2 (a tower).
	var plan: Array = [
		["A", 0, 0, 0, ""], ["B", 1, 0, 0, ""], ["C", 2, 0, 0, ""],
		["D", 0, 1, 0, ""], ["E", 1, 1, 0, ""], ["F", 2, 1, 0, ""],
		["A2", 0, 0, 1, "A"], ["C2", 2, 0, 1, "C"], ["E2", 1, 1, 1, "E"], ["C3", 2, 0, 2, "C2"],
	]
	var index: Dictionary = {}
	for p: Array in plan:
		var on: int = int(index.get(str(p[4]), -1))
		var gid: String = "RGC" if on < 0 else "RGCT"
		var pos: Vector3 = origin + Vector3(float(p[1]) * cell, float(p[3]) * pitch, float(p[2]) * cell)
		(track["items"] as Array).append({"gate": gid, "pos": [pos.x, pos.y, pos.z], "yaw": 0.0, "on": on})
		index[str(p[0])] = (track["items"] as Array).size() - 1
		editor.set("selected", index[str(p[0])])
		editor.call("_after_edit", true)
		await _wait(0.15)
		await _frames(12)
	_log("placed %d cells: %s" % [plan.size(), str(index)])
	# Passes, face by face, with the editor's face picker.
	var passes: Array = [
		["A", "West", "in"], ["C", "East", "out"], ["C2", "East", "in"], ["A2", "West", "out"],
		["D", "West", "in"], ["F", "East", "out"], ["C3", "Top", "in"], ["C3", "South", "out"],
	]
	for ps: Array in passes:
		editor.set("selected", index[str(ps[0])])
		editor.call("_refresh_selection")
		var ok: bool = editor.call("add_face_pass", str(ps[1]), str(ps[2]))
		_log("pass %d: %s %s face, fly %s -> %s" % [(track["route"] as Array).size(), str(ps[0]), str(ps[1]), str(ps[2]), "ok" if ok else "FAIL"])
		await _wait(0.2)
		await _frames(18)
	var guide: Node3D = course.get("guide")
	_log("route %d passes, lap %.2f m, %d line points" % [(track["route"] as Array).size(), float(guide.get("lap_length")), (guide.get("loop_points") as PackedVector3Array).size()])
	for w: Variant in guide.get("warnings"):
		_log("guide warning: " + str(w))
	await _frames(30)
	# Orbit round the finished lattice.
	editor.set("selected", -1)
	editor.call("_refresh_selection")
	for k: int in 240:
		var a: float = TAU * float(k) / 240.0
		var eye: Vector3 = focus + Vector3(cos(a) * 2.1, 1.3 + sin(a * 2.0) * 0.35, sin(a) * 1.9)
		overview.call("fly_to", eye, focus, 62.0, true)
		await get_tree().process_frame
		await _frames(1)
	var saved: bool = editor.call("save")
	_log("saved to the player's tracks: %s" % str(saved))
	_log("frames %d" % _frame)
	_log("DONE")
	get_tree().quit()
