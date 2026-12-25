extends Node
# What the picture of the race map costs on the graphics card, part by part: the drone stands at some places on the
# line of a race and parts are switched off one after another (graphics time, middle of 30 frames).
#   python tools/qa_line_run.py --run w1 --mode weight --script test/probe_weight.gd --gpu 2 --cores 4 --set tex=12.5 --set shadows=0 --set scale=50
var cfg: Dictionary = {}
var opt: Dictionary = {}
var OUT: String = ""
var _pin: Transform3D
var player: Node3D
var _on: bool = false
var vps: Array = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	opt = cfg.get("set", {})
	OUT = "D:/ClaudeProjects/zone-racemod/test/line_qa/%s/" % cfg["run"]
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = int(opt.get("cap", 200))
	if _on:
		player.global_transform = _pin

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _gpu(frames: int = 30) -> float:
	for i: int in 8:
		await get_tree().process_frame
	var a: Array = []
	for i: int in frames:
		await get_tree().process_frame
		a.append(RenderingServer.viewport_get_measured_render_time_gpu(vps[0]) + RenderingServer.viewport_get_measured_render_time_gpu(vps[1]))
	a.sort()
	return float(a[a.size() / 2])

var _pf: FileAccess
func _step(text: String) -> void:
	if _pf == null:
		_pf = FileAccess.open(OUT + "steps.txt", FileAccess.WRITE)
	_pf.store_line("%d %s" % [Time.get_ticks_msec(), text])
	_pf.flush()

func _shot(label: String) -> void:
	await RenderingServer.frame_post_draw
	(player.get_viewport() as Viewport).get_texture().get_image().save_png(OUT + label + ".png")

func _run() -> void:
	await _wait(2.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	var zs: Node = get_tree().root.get_node("ZSettings")
	zs.set("TEXTURE_QUALITY", str(opt.get("tex", "100")))
	zs.set("RENDER_RESOLUTION", str(opt.get("scale", "100")))
	zs.set("SHADOWS", str(opt.get("shadows", "1")) == "1")
	gs.set("map_texture_quality", str(opt.get("tex", "100")))
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.25)
	_step("attached")
	await _wait(3.0)
	var ingame: Node = get_tree().root.get_node("IngameMain")
	player = ingame.get_node("%Player") as Node3D
	var sv: SubViewport = ingame.get_node("%SubViewport") as SubViewport
	vps = [get_tree().root.get_viewport_rid(), sv.get_viewport_rid()]
	for v: RID in vps:
		RenderingServer.viewport_set_measure_render_time(v, true)
	mod.get("tracks").get("prefs")["leaderboards"] = false
	mod.get("tracks").get("prefs")["ai_line"] = false
	var course: Node3D = mod.get("course")
	var map: Node3D = course.get_parent() as Node3D
	var groups: Dictionary = {}
	for n: Node in map.find_children("*", "MeshInstance3D", true, false):
		if course.is_ancestor_of(n) or not str(n.name).begins_with("hp1_"):
			continue
		var key: String = "rest"
		for k: String in ["build", "paint", "things", "city", "far", "leaves", "bark", "rooms", "rail", "wire", "glow", "glass", "clear", "sign", "grass", "soft", "granite", "stone", "bed", "litter", "cp_", "kerb", "street", "turf", "paver", "track", "bowl", "hedge", "marks"]:
			if str(n.name).begins_with("hp1_" + k):
				key = k
				break
		if key in ["grass", "soft", "granite", "stone", "bed", "kerb", "street", "turf", "paver", "track", "bowl", "marks", "litter"]:
			key = "ground"
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(n)
	var out: Dictionary = {"gpu": RenderingServer.get_video_adapter_name(), "view": "%s x%.2f msaa %d" % [str(sv.size), sv.scaling_3d_scale, sv.msaa_3d], "groups": {}}
	for k: String in groups:
		out["groups"][k] = (groups[k] as Array).size()
	var we: WorldEnvironment = map.get_node("Environment/WorldEnvironment") as WorldEnvironment
	var env: Environment = we.environment
	out["env"] = "ssao %s ssr %s glow %s fog %s vol %s sdfgi %s adj %s tonemap %d compositor %s" % [env.ssao_enabled, env.ssr_enabled, env.glow_enabled, env.fog_enabled, env.volumetric_fog_enabled, env.sdfgi_enabled, env.adjustment_enabled, env.tonemap_mode, str(we.compositor)]
	var lights: Array = map.find_children("*", "Light3D", true, false)
	out["lights"] = lights.map(func(l: Light3D) -> String: return "%s %s e%.2f shadow %s vis %s" % [l.get_class(), l.name, l.light_energy, l.shadow_enabled, l.is_visible_in_tree()])
	var sun: DirectionalLight3D = map.get_node("Environment/DirectionalLight3D") as DirectionalLight3D
	out["sun"] = "mode %d dist %.0f atlas %s" % [sun.directional_shadow_mode, sun.directional_shadow_max_distance, str(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size"))]
	var post: CanvasItem = ingame.get_node_or_null("%PostProcessingShader") as CanvasItem
	var fused: Dictionary = {}
	if str(opt.get("fuse", "0")) == "1":
		var tf: int = Time.get_ticks_msec()
		var nv: Vector2i = Vector2i.ZERO
		for n: Node in map.find_children("*", "MeshInstance3D", true, false):
			if course.is_ancestor_of(n) or not str(n.name).begins_with("hp1_") or not ((n as MeshInstance3D).mesh is ArrayMesh):
				continue
			var am: ArrayMesh = (n as MeshInstance3D).mesh
			var sm: ShaderMaterial = am.surface_get_material(0) as ShaderMaterial
			if am.get_surface_count() != 1 or (sm != null and "depth_prepass_alpha" in sm.shader.code):
				continue
			var ar: Array = am.surface_get_arrays(0)
			var only: Array = []
			only.resize(Mesh.ARRAY_MAX)
			only[Mesh.ARRAY_VERTEX] = ar[Mesh.ARRAY_VERTEX]
			only[Mesh.ARRAY_INDEX] = ar[Mesh.ARRAY_INDEX]
			var st: SurfaceTool = SurfaceTool.new()
			st.create_from_arrays(only)
			st.deindex()
			st.index()
			st.optimize_indices_for_cache()
			var fm: ArrayMesh = st.commit()
			nv += Vector2i((ar[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), fm.surface_get_array_len(0))
			fused[am] = fm
		out["fused"] = "%d meshes, corners %d -> %d, %d ms" % [fused.size(), nv.x, nv.y, Time.get_ticks_msec() - tf]
		_step(out["fused"])
	var rows: Array = []
	for id: String in str(opt.get("tracks", "builtin_multigp_gq_2026,builtin_fai_twg_2025_chengdu,builtin_multigp_io_2025_main_stage")).split(","):
		_on = false
		_step("pause")
		gs.call("set_paused", true)
		await _wait(0.3)
		_step("select " + id)
		mod.call("select_track", id)
		await _wait(1.5)
		var pts: PackedVector3Array = course.get("guide").get("loop_points")
		_step("start race")
		mod.call("start_race")
		(player as RigidBody3D).freeze = true
		for part: float in [0.05, 0.45, 0.75]:
			var i: int = int(pts.size() * part)
			var j: int = mini(i + maxi(int(pts.size() * 0.02), 2), pts.size() - 1)
			var dir: Vector3 = pts[j] - pts[i]
			dir.y = 0.0
			_pin = Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP) * Basis(Vector3.RIGHT, -deg_to_rad(25.0)), pts[i] + Vector3.UP * 0.3)
			_on = true
			await _wait(0.4)
			var row: Dictionary = {"at": "%s %.2f" % [id.trim_prefix("builtin_"), part]}
			_step("place %.2f" % part)
			row["all"] = await _gpu()
			_step("all %.1f" % row["all"])
			row["ktris"] = roundi(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)) / 1000.0)
			if str(opt.get("shots", "0")) == "1":
				Engine.time_scale = 0.0                       # the racing line runs along by itself: stop it for the pair
				await get_tree().process_frame
				await _shot("%s_%d_lod" % [id.trim_prefix("builtin_"), int(part * 100.0)])
			var px: float = sv.mesh_lod_threshold
			row["px"] = px
			sv.mesh_lod_threshold = 0.0
			row["no distance models"] = await _gpu(16)
			row["ktris_full"] = roundi(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)) / 1000.0)
			if str(opt.get("shots", "0")) == "1":
				await _shot("%s_%d_full" % [id.trim_prefix("builtin_"), int(part * 100.0)])
				Engine.time_scale = 1.0
			if not fused.is_empty():
				for am: ArrayMesh in fused:
					am.shadow_mesh = fused[am]
				row["no distance models, fused"] = await _gpu(16)
				for am: ArrayMesh in fused:
					am.shadow_mesh = null
			sv.mesh_lod_threshold = px
			if sun.shadow_enabled:
				for n: Node3D in groups["ground"]:
					(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				row["-ground shadows"] = await _gpu(16)
				row["ktris_g"] = roundi(float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)) / 1000.0)
				for n: Node3D in groups["ground"]:
					(n as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			_step("full %.1f" % row["no distance models"])
			row["calls"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
			for k: String in (groups if str(opt.get("groups", "1")) == "1" else {}):
				for n: Node3D in groups[k]:
					n.visible = false
				row["-" + k] = await _gpu(16)
				for n: Node3D in groups[k]:
					n.visible = true
			for l: Light3D in lights:
				if l != sun and l is DirectionalLight3D:
					l.visible = false
			row["-fill lights"] = await _gpu(16)
			for l: Light3D in lights:
				if l != sun and l is DirectionalLight3D:
					l.visible = true
			var was: bool = sun.shadow_enabled
			if was and str(opt.get("modes", "1")) == "1":
				sun.shadow_enabled = false
				row["-shadows"] = await _gpu(16)
				sun.shadow_enabled = true
				var mode: int = sun.directional_shadow_mode
				sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
				row["2 splits"] = await _gpu(16)
				sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
				sun.directional_shadow_max_distance = 50.0
				row["1 split 50 m"] = await _gpu(16)
				sun.directional_shadow_mode = mode
				sun.directional_shadow_max_distance = 100.0
			if sv.msaa_3d != 0 and str(opt.get("modes", "1")) == "1":
				var m: int = sv.msaa_3d
				sv.msaa_3d = Viewport.MSAA_DISABLED
				row["-msaa"] = await _gpu(16)
				sv.msaa_3d = m
			course.visible = false
			row["-gates"] = await _gpu(16)
			course.visible = true
			map.visible = false
			row["-all 3D"] = await _gpu(16)
			map.visible = true
			if post != null:
				var pm: Material = post.material
				post.material = null
				row["-post shader"] = await _gpu(16)
				post.material = pm
			_step("row done")
			rows.append(row)
			var f0: FileAccess = FileAccess.open(OUT + "part_weight.json", FileAccess.WRITE)
			f0.store_string(JSON.stringify(rows))
			f0.close()
	out["memory"] = "video %d MB textures %d buffers %d" % [Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1e6, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1e6]
	out["rows"] = rows
	var f: FileAccess = FileAccess.open(OUT + "done_weight.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	get_tree().quit()
