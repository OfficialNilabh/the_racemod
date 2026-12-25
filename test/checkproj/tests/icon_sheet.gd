extends SceneTree
# Renders some mod icons big, for review: test/icon_sheet.png
const Icons = preload("res://racemod/icons.gd")
func _init() -> void:
	var names: Array = ["trash_bag", "flame", "crown", "crown_solid", "line"]
	var sheet: Image = Image.create(names.size() * 140, 140, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.1, 0.45, 0.58))
	for k: int in names.size():
		var tex: Texture2D = Icons.get_icon(str(names[k]), 120)
		var img: Image = tex.get_image()
		img.decompress()
		img.convert(Image.FORMAT_RGBA8)
		img.clear_mipmaps()
		sheet.blend_rect(img, Rect2i(0, 0, img.get_width(), img.get_height()), Vector2i(k * 140 + 10, 10))
	sheet.save_png("res://../icon_sheet.png")
	print("SHEET ok")
	quit()
