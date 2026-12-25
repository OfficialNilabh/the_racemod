extends SceneTree
# Prints the world segments of every RGV item of a track (course.item_transform), in lattice units, to check the
# pole placement of tools/rg_lattice_track.py.
func _init() -> void:
	var f: String = OS.get_cmdline_user_args()[0]
	var t: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(f))
	var C: GDScript = load("res://racemod/course.gd")
	var out: PackedStringArray = []
	for it: Dictionary in t["items"]:
		var xf: Transform3D = C.item_transform(it)
		var a: Vector3 = xf * Vector3(-0.3048, 0.0138, -0.3048)
		var b: Vector3 = xf * Vector3(-0.3048, 0.6234, -0.3048)
		out.append("%s -> %s" % [str((a - Vector3(0, 0.0138, 0)) / 0.6096).replace(" ", ""), str((b - Vector3(0, 0.0138, 0)) / 0.6096).replace(" ", "")])
	print("\n".join(out))
	quit()
