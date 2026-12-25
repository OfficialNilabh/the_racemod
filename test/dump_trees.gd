extends Node
# Dumps scene trees of the current game build to a text file (structure only; nothing is added to the tree).
const OUT: String = "D:/ClaudeProjects/zone-racemod/ref/trees.txt"

func _ready() -> void:
	_go.call_deferred()

func _line(n: Node, depth: int, lines: PackedStringArray) -> void:
	var s: String = "  ".repeat(depth) + n.name + " [" + n.get_class() + "]"
	if n.unique_name_in_owner:
		s += " %"
	var sc: Variant = n.get_script()
	if sc != null:
		s += " script=" + str(sc.resource_path)
	if n.scene_file_path != "":
		s += " scene=" + n.scene_file_path
	if n is Control:
		var c: Control = n
		s += " min=" + str(c.custom_minimum_size) + " hf=" + str(c.size_flags_horizontal) + " vf=" + str(c.size_flags_vertical) + " vis=" + str(c.visible)
		if c.theme_type_variation != &"":
			s += " variation=" + str(c.theme_type_variation)
		if "text" in c:
			s += " text=" + JSON.stringify(str(c.get("text")).left(40))
		if c is Container or c is ColorRect or c is Panel:
			s += " anchors=" + str([c.anchor_left, c.anchor_top, c.anchor_right, c.anchor_bottom]) + " off=" + str([c.offset_left, c.offset_top, c.offset_right, c.offset_bottom])
		if c.material != null:
			s += " material=" + str(c.material.get_class())
	if n is Node3D:
		s += " pos=" + str((n as Node3D).position)
	if n is CanvasLayer:
		s += " layer=" + str((n as CanvasLayer).layer)
	lines.append(s)
	for ch: Node in n.get_children():
		_line(ch, depth + 1, lines)

func _go() -> void:
	var lines: PackedStringArray = PackedStringArray()
	for path: String in ["res://menus/pause_menu/pause_menu.tscn", "res://ingame/ingame_main.tscn", "res://menus/pause_menu/racing/racing.tscn", "res://menus/pause_menu/racing/race_tracks_row.tscn", "res://menus/pause_menu/racing/leaderboard_view.tscn", "res://gates/gp_gate.tscn", "res://custommaps/handler/custom_map_root.tscn", "res://custommaps/handler/env_dynamic.tscn"]:
		lines.append("=== " + path)
		var ps: Variant = load(path)
		if ps == null:
			lines.append("  (load failed)")
			continue
		var inst: Node = ps.instantiate()
		_line(inst, 0, lines)
		inst.free()
	var f: FileAccess = FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	print("[probe] dumped")
	get_tree().quit()
