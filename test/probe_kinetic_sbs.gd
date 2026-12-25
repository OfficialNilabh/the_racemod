extends Node
# Side by side for the owner (2026-12-17: "do a side by side for one race with most amount of loops and other
# movements"): the guide line and the kinetic line (racemod/kinetic.gd) of one track, filmed by the same chase camera
# following a drone round one lap at the kinetic drone's real speed.
#   pass A  guide line shown; the drone flies the guide line, kept level with the kinetic drone (same share of the lap)
#   pass B  kinetic line shown; the drone flies it as simulated
# Frames: test/kinetic/sbs/a_####.jpg, b_####.jpg (the menu camera's own viewport, no UI), plus kinetic_<id>.json.
# env ZR_SBS_TRACK = track id (default builtin_fai_wdrc_2024_hangzhou), ZR_SBS_FRAMES = cap on frames per pass.

const OUT: String = "D:/ClaudeProjects/zone-racemod/test/kinetic/sbs/"
const FPS: float = 30.0

var _lines: PackedStringArray = PackedStringArray()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(OUT)
	for f: String in DirAccess.get_files_at(OUT):
		DirAccess.remove_absolute(OUT + f)
	_run.call_deferred()


func _log(text: String) -> void:
	_lines.append(text)
	print("[sbs] ", text)
	var f: FileAccess = FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout


func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_current_screen(DisplayServer.get_primary_screen())
	await _wait(0.3)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod").get_node_or_null("Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	await _wait(1.5)
	var ingame: Node = get_tree().root.get_node("IngameMain")
	var pause: Node = ingame.get_node("%PauseMenu")
	var course: Node3D = mod.get("course")
	var overview: Control = mod.get("overview")
	var player: Node3D = ingame.get_node("%Player")
	pause.call("open_page", "Racing")
	var pick: String = OS.get_environment("ZR_SBS_TRACK")
	if pick == "":
		pick = "builtin_fai_wdrc_2024_hangzhou"
	mod.call("select_track", pick)
	await _wait(2.5)
	var guide: Node3D = course.get("guide")
	var pts: PackedVector3Array = guide.get("loop_points")
	var loop_s: PackedFloat32Array = guide.get("loop_s")
	var gate_s: PackedFloat32Array = guide.get("gate_s")
	var lap: float = float(guide.get("lap_length"))
	var hint: float = float(course.call("scale_hint"))

	# The openings as the line flies them (as test/checkproj/tests/kinetic_test.gd does).
	var cps: Array = []
	for node: Dictionary in course.call("path_nodes"):
		if str(node.get("type", "cp")) == "cp":
			cps.append(node)
	var gates: Array = []
	for c: int in mini(cps.size(), gate_s.size()):
		var k: int = 0
		while k < loop_s.size() - 1 and loop_s[k] < gate_s[c]:
			k += 1
		var tan: Vector3 = (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
		var gd: Vector3 = (cps[c]["dir"] as Vector3).normalized()
		if gd.dot(tan) < 0.0:
			gd = -gd
		gates.append({"pos": pts[k], "dir": gd, "half": (cps[c].get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5})
	var K: GDScript = load("res://racemod/kinetic.gd")
	var r: Dictionary = K.fly(pts, gates, hint)
	var kin: PackedVector3Array = r["points"]
	var speeds: PackedFloat32Array = r["speeds"]
	_log("%s: guide lap %.1f m, %d gates; kinetic lap %.2f s, top %.1f m/s, %d tries, missed %s" % [pick, lap, gates.size(),
			float(r["lap_time"]), float(r["top_speed"]), int(r.get("attempts", 1)), str(r["missed"])])
	var meta: FileAccess = FileAccess.open(OUT + "meta.json", FileAccess.WRITE)
	meta.store_string(JSON.stringify({"track": pick, "name": str(mod.get("tracks").call("get_track", pick).get("name", pick)),
			"lap_time": r["lap_time"], "top_speed": r["top_speed"], "guide_lap": lap, "gates": gates.size(),
			"speeds": Array(speeds), "fps": FPS, "samples_per_s": float(kin.size()) / maxf(float(r["lap_time"]), 0.01)}))
	meta.close()

	var per_s: float = float(kin.size()) / maxf(float(r["lap_time"]), 0.01)
	var frames: int = int(float(r["lap_time"]) * FPS)
	if OS.get_environment("ZR_SBS_FRAMES") != "":
		frames = mini(frames, int(OS.get_environment("ZR_SBS_FRAMES")))
	var vp: SubViewport = overview.get("viewport")
	# The drone, as a bright ball the size of a 5-inch quad (the player model is not drawn in the menu view).
	var marker: MeshInstance3D = MeshInstance3D.new()
	var ball: SphereMesh = SphereMesh.new()
	ball.radius = 0.22 * hint / 3.0
	ball.height = ball.radius * 2.0
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.45, 0.05)
	ball.material = mat
	marker.mesh = ball
	course.add_child(marker)
	for pass_name: String in ["a", "b"]:
		if pass_name == "b":
			guide.call("show_lap", kin)
		var eye: Vector3 = Vector3.INF
		var look_at: Vector3 = Vector3.INF
		var last_s: float = 0.0
		for i: int in frames:
			var ki: int = clampi(int(float(i) / FPS * per_s), 0, kin.size() - 2)
			var here: Vector3
			var fwd: Vector3
			if pass_name == "a":
				# Level with the kinetic drone: the guide's point nearest to where it is now (searched a little
				# ahead only, so a lap that passes the same spot twice does not jump), so both reach every gate together.
				var s: float = float(guide.call("_nearest_s", kin[ki], maxf(last_s - 0.5, 0.0), minf(last_s + 6.0 * hint / 3.0 + 1.0, lap)))
				last_s = maxf(last_s, s)
				here = guide.call("point_at", s)
				fwd = ((guide.call("point_at", fposmod(s + 1.0, lap)) as Vector3) - here).normalized()
			else:
				here = kin[ki]
				fwd = (kin[mini(ki + 4, kin.size() - 1)] - here).normalized()
			if fwd.length() < 0.5:
				fwd = Vector3.FORWARD
			var flat: Vector3 = Vector3(fwd.x, 0.0, fwd.z)
			flat = flat.normalized() if flat.length() > 0.2 else Vector3.FORWARD
			var want_eye: Vector3 = here - flat * 9.0 * hint / 3.0 + Vector3.UP * 4.0 * hint / 3.0
			var want_look: Vector3 = here + flat * 3.0 * hint / 3.0
			eye = want_eye if eye == Vector3.INF else eye.lerp(want_eye, 0.12)
			look_at = want_look if look_at == Vector3.INF else look_at.lerp(want_look, 0.2)
			overview.call("fly_to", eye, look_at, 62.0, true)
			player.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP if absf(fwd.y) < 0.95 else Vector3.BACK), here)
			marker.global_position = here
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img: Image = vp.get_texture().get_image()
			if img.get_width() > 960:
				img.resize(960, int(960.0 * img.get_height() / img.get_width()), Image.INTERPOLATE_BILINEAR)
			img.save_jpg(OUT + "%s_%04d.jpg" % [pass_name, i], 0.9)
		_log("pass %s: %d frames" % [pass_name, frames])
	_log("DONE")
	get_tree().quit()
