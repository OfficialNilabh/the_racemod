extends SceneTree
func _init() -> void:
	var I: GDScript = load("res://racemod/icons.gd")
	var shapes: Dictionary = I.get("SHAPES")
	for k: String in ["magnet", "zoom", "hand", "ortho"]:
		var svg: String = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"24\" height=\"24\" viewBox=\"0 0 24 24\">" + str(shapes[k]).replace("S d", I.get("STROKE") + " d").replace("S cx", I.get("STROKE") + " cx").replace("S x", I.get("STROKE") + " x") + "</svg>"
		var img: Image = Image.new()
		var err: int = img.load_svg_from_string(svg, 4.0)
		var used: int = 0
		for y: int in img.get_height():
			for x: int in img.get_width():
				if img.get_pixel(x, y).a > 0.5:
					used += 1
		print(k, " err ", err, " px ", used)
	quit()
