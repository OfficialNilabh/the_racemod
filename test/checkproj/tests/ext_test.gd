extends SceneTree
func _init() -> void:
	var M: Script = load("res://racemod/map_load.gd")
	var m: GLTFDocumentExtension = M.new()
	GLTFDocument.register_gltf_document_extension(m, true)
	var n: Node = Node.new()
	n.name = "ZG"
	var th: Thread = Thread.new()
	m.set("gamestate", n)
	var go := func() -> void:
		print("same thread? ", OS.get_thread_caller_id() == OS.get_main_thread_id())
		print("in thread ", m.get("gamestate"), " valid ", is_instance_valid(m.get("gamestate")))
		var d: GLTFDocument = GLTFDocument.new()
		var s: GLTFState = GLTFState.new()
		DirAccess.make_dir_recursive_absolute("user://the_racemod")
		var f: FileAccess = FileAccess.open("user://the_racemod/a.gltf", FileAccess.WRITE)
		f.store_string('{"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"name":"a"}]}')
		f.close()
		print("load ", d.append_from_file(ProjectSettings.globalize_path("user://the_racemod/a.gltf"), s), " ", s.base_path)
	th.start(go)
	th.wait_to_finish()
	quit()
