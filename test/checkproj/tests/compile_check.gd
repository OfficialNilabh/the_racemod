extends SceneTree
# Compiles every racemod script (parse + type errors), prints FAIL lines.
func _init() -> void:
	var bad: int = 0
	for f: String in DirAccess.get_files_at("res://racemod"):
		if f.ends_with(".gd"):
			var s: GDScript = load("res://racemod/" + f)
			if s == null or not s.can_instantiate():
				print("FAIL ", f)
				bad += 1
	print("compile check: %d failing" % bad)
	quit()
