extends Node
# Graphics memory step by step: title screen, race map without the mod, the mod attached, tracks looked at.
#   python tools/qa_line_run.py --run mem --mode mem --script test/probe_mem.gd [--set tex=12.5]
var cfg: Dictionary = {}
var opt: Dictionary = {}
var out: Array = []

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	cfg = JSON.parse_string(FileAccess.get_file_as_string(OS.get_environment("ZR_QA_CFG")))
	opt = cfg.get("set", {})
	_run.call_deferred()

func _process(_delta: float) -> void:
	Engine.max_fps = 100

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _mem(what: String) -> void:
	out.append("%-44s video %5.0f MB  textures %5.0f  buffers %4.0f" % [what, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6, Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1e6, Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1e6])

func _run() -> void:
	await _wait(3.0)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	await _wait(1.0)
	_mem("title screen")
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	var zs: Node = get_tree().root.get_node("ZSettings")
	zs.set("TEXTURE_QUALITY", str(opt.get("tex", "100")))
	gs.set("map_texture_quality", str(opt.get("tex", "100")))
	mod.process_mode = Node.PROCESS_MODE_DISABLED
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	await _wait(3.0)
	var ingame: Node = get_tree().root.get_node_or_null("IngameMain")
	while ingame == null or bool(ingame.get_node("LoadingScreen").get("visible")):
		await _wait(0.5)
		ingame = get_tree().root.get_node_or_null("IngameMain")
	await _wait(3.0)
	_mem("race map loaded, mod off")
	var big: Array = []
	var seen: Dictionary = {}
	for n: Node in ingame.find_children("*", "", true, false):
		if n is SubViewport:
			big.append("%s %s mode %d msaa %d own_world %s" % [n.get_path(), str((n as SubViewport).size), (n as SubViewport).render_target_update_mode, (n as SubViewport).msaa_3d, (n as SubViewport).own_world_3d])
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
			var me: Mesh = (n as MeshInstance3D).mesh
			for s: int in me.get_surface_count():
				var m: Material = (n as MeshInstance3D).get_active_material(s)
				if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
					for p: Dictionary in RenderingServer.get_shader_parameter_list((m as ShaderMaterial).shader.get_rid()):
						var v: Variant = (m as ShaderMaterial).get_shader_parameter(str(p["name"]))
						if v is Texture2D and not seen.has((v as Texture2D).get_rid()):
							var t: Texture2D = v
							seen[t.get_rid()] = t.get_class() + " " + str(t.get_size()) + " f%d " % (int(t.call("get_format")) if t.has_method("get_format") else -1) + t.resource_path
	var sum: float = 0.0
	for r: RID in seen:
		var im: Image = RenderingServer.texture_2d_get(r)
		var b: int = im.get_data_size() if im != null else 0
		sum += b
		if b > 15000000:
			big.append("%6.1f MB %s" % [b / 1e6, seen[r]])
	out.append("textures on the map's materials: %d, %.0f MB" % [seen.size(), sum / 1e6])
	out.append_array(big)
	mod.process_mode = Node.PROCESS_MODE_INHERIT
	while int(mod.get("_attached_to")) == 0:
		await _wait(0.25)
	await _wait(2.0)
	_mem("mod attached")
	gs.call("set_paused", true)
	await _wait(0.5)
	ingame.get_node("%PauseMenu").call("open_page", "Racing")
	await _wait(3.0)
	_mem("menu open")
	var k: int = 0
	for t: Dictionary in mod.get("tracks").call("all_tracks"):
		k += 1
		if k % 12 != 0:
			continue
		mod.call("select_track", str(t["id"]))
		await _wait(1.0)
		_mem("track " + str(t["id"]))
	var f: FileAccess = FileAccess.open("D:/ClaudeProjects/zone-racemod/test/line_qa/%s/done_mem.json" % cfg["run"], FileAccess.WRITE)
	f.store_string("\n".join(out))
	f.close()
	get_tree().quit()
