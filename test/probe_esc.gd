extends Node
# Checks the Escape key inside the track editor: it must leave the editor (not close the pause menu).
const OUT: String = "D:/ClaudeProjects/zone-racemod/test/esc_log.txt"
var _lines: PackedStringArray = PackedStringArray()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()

func _log(text: String) -> void:
	_lines.append(text)
	var f: FileAccess = FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()

func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, false, true).timeout

func _esc() -> void:
	for pressed: bool in [true, false]:
		var ev: InputEventKey = InputEventKey.new()
		ev.keycode = KEY_ESCAPE
		ev.physical_keycode = KEY_ESCAPE
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await get_tree().process_frame
		await get_tree().process_frame

func _run() -> void:
	var prefs: String = "user://racemod/data/prefs.json"
	var had: bool = FileAccess.file_exists(prefs)
	await _wait(2.0)
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod/Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	var waited: float = 0.0
	while int(mod.get("_attached_to")) == 0 and waited < 150.0:
		await _wait(0.5)
		waited += 0.5
	await _wait(1.0)
	var pause: Node = get_tree().root.get_node("IngameMain").get_node("%PauseMenu")
	pause.call("open_page", "Racing")
	await _wait(1.0)
	var editor: Control = mod.get("editor")
	var page: Control = mod.get("page")
	mod.call("open_editor", true)
	await _wait(1.0)
	_log("editor open: %s paused: %s" % [str(editor.visible), str(gs.get("is_paused"))])
	editor.call("_begin_new", "C01", true)
	await _wait(0.3)
	await _esc()
	await _wait(0.3)
	_log("after Esc 1 (cancels the gate in hand): editor=%s drag_empty=%s paused=%s" % [str(editor.visible), str((editor.get("_drag") as Dictionary).is_empty()), str(gs.get("is_paused"))])
	await _esc()
	await _wait(0.5)
	_log("after Esc 2 (leaves the editor): editor=%s page=%s paused=%s menu=%s" % [str(editor.visible), str(page.visible), str(gs.get("is_paused")), str((pause.get_node("Menu") as Control).visible)])
	await _esc()
	await _wait(0.5)
	_log("after Esc 3 (closes the pause menu): paused=%s page=%s" % [str(gs.get("is_paused")), str(page.visible)])
	if not had and FileAccess.file_exists(prefs):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(prefs))
	_log("DONE")
	get_tree().quit()
