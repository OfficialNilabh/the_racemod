extends Node
func _ready() -> void:
	var img: Image = Image.new()
	var err: int = img.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M4 12h16" stroke="#fff" stroke-width="2"/></svg>', 2.0)
	print("[probe] svg err=", err, " size=", img.get_size(), " px=", img.get_pixel(24, 24) if err == OK else Color())
	var t: Resource = load("res://menus/icons/toggle_on.svg")
	print("[probe] toggle_on=", t, " ", (t as Texture2D).get_size() if t is Texture2D else Vector2.ZERO)
	for p: String in ["res://menus/icons/arrow_back_36dp_E3E3E3_FILL1_wght400_GRAD0_opsz40.png", "res://menus/icons/upload_36dp_E3E3E3_FILL0_wght400_GRAD0_opsz40.png", "res://menus/icons/reset.svg", "res://menus/icons/play_arrow_36dp_E3E3E3_FILL0_wght400_GRAD0_opsz40.png", "res://textures/menu/icons/eye.png"]:
		var r: Resource = load(p)
		print("[probe] ", p.get_file(), " -> ", (r as Texture2D).get_size() if r is Texture2D else "missing")
	get_tree().quit()
