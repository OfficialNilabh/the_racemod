extends Node
# Headless check of the title screen: the mod's map card must be first in the offline list, with its picture.
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/title_log.txt"
var _lines: PackedStringArray = PackedStringArray()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

func _log(text: String) -> void:
	_lines.append(text)
	var f: FileAccess = FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _run() -> void:
	await get_tree().create_timer(3.0).timeout
	var scene: Node = get_tree().current_scene
	_log("scene: %s" % str(scene.scene_file_path if scene != null else "none"))
	if scene != null and scene.has_method("_go"):
		scene.call("_go", "offline")
	await get_tree().create_timer(2.5).timeout
	var container: Node = scene.find_child("MapContainer", true, false) if scene != null else null
	if container == null:
		_log("FAIL no MapContainer")
	else:
		var names: Array = []
		for card: Node in container.get_children():
			var map: Variant = card.get("_custom_map")
			names.append(str(map.get("name")) if map is Dictionary else "?")
		_log("cards: %d, first five: %s" % [names.size(), str(names.slice(0, 5))])
		var first: Node = container.get_child(0)
		var thumb: TextureRect = first.get_node_or_null("%Thumbnail") as TextureRect
		_log("first card: name=%s description=%s picture=%s" % [str((first.get_node("%MapName") as Label).text), str((first.get_node("%Description") as Label).text), str(thumb != null and thumb.texture != null)])
	_log("DONE")
	get_tree().quit()
