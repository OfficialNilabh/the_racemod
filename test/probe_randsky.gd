extends Node
# Loads the race map three times and logs which sky it got; checks there is no sky switch on the Racing page.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/randsky.txt"
var _lines: PackedStringArray = PackedStringArray()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

func _log(t: String) -> void:
	_lines.append(t)
	var f: FileAccess = FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout

func _run() -> void:
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	for i: int in 3:
		gs.set("selected_map_id", "5")
		gs.set("selected_custom_map_name", "the_racemod")
		gs.set("selected_level", null)
		get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
		await _wait(3.0)
		var waited: float = 0.0
		while int(mod.get("_attached_to")) == 0 and waited < 150.0:
			await _wait(0.5)
			waited += 0.5
		await _wait(0.5)
		var we: WorldEnvironment = get_tree().root.get_node("IngameMain/Map").get_node("Environment/WorldEnvironment")
		var mat: PanoramaSkyMaterial = we.environment.sky.sky_material as PanoramaSkyMaterial
		var page: Control = mod.get("page")
		var sky_button: bool = false
		for b: Node in page.find_children("*", "Button", true, false):
			if str((b as Button).text).begins_with("Sky"):
				sky_button = true
		_log("load %d: sky %s, sky switch on the page: %s" % [i + 1, mat.panorama.resource_path.get_file() if mat else "?", str(sky_button)])
	_log("DONE")
	get_tree().quit()
