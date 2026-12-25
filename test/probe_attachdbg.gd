extends Node
# Why does the race mod not attach? Prints the attach preconditions for 90 s.

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _run() -> void:
	await get_tree().create_timer(2.0, true, false, true).timeout
	var gs: Node = get_tree().root.get_node("ZGamestate")
	var mod: Node = get_tree().root.get_node("ZRaceMod").get_node_or_null("Mod")
	gs.set("selected_map_id", "5")
	gs.set("selected_custom_map_name", "the_racemod")
	gs.set("selected_level", null)
	get_tree().change_scene_to_file.call_deferred("res://ingame/ingame_main.tscn")
	for i: int in 30:
		await get_tree().create_timer(3.0, true, false, true).timeout
		var ig: Node = get_tree().root.get_node_or_null("IngameMain")
		var screen: Node = ig.get_node_or_null("%LoadingScreen") if ig else null
		print("[dbg] t=%d ig=%s map=%s loading_visible=%s map_id=%s name=%s level=%s attached=%s failed=%s catalog=%s tracks=%s" % [
			i * 3, ig != null, (ig.get_node_or_null("Map") != null) if ig else false, screen.get("visible") if screen else "-",
			gs.get("selected_map_id"), gs.get("selected_custom_map_name"), gs.get("selected_level"),
			mod.get("_attached_to"), mod.get("_failed_for"), mod.get("catalog"), mod.get("tracks")])
		if int(mod.get("_attached_to")) != 0:
			break
	var cat: Variant = mod.get("catalog")
	if cat != null:
		print("[dbg] catalog order ", (cat.get("order") as Array).size())
	var tr: Variant = mod.get("tracks")
	if tr != null:
		print("[dbg] zones ", tr.get("zones").keys(), " builtin ", (tr.get("_builtin") as Dictionary).size())
	get_tree().quit()
