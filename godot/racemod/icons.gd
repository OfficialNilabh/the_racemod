extends RefCounted
# Icons for the mod's buttons (owner 2026-12-17: "swap some named buttons into icon buttons with hover tool tips to
# reduce clutter"). The game's own menu icons are used where it has one (back arrow, upload, reset, play);
# the rest are simple line icons in the same style (24 px grid, 2 px round strokes, the game's #E3E3E3),
# written as SVG here and drawn by the game at start: vector shapes, no image files.

const GAME: Dictionary = {
	"back": "res://menus/icons/arrow_back_36dp_E3E3E3_FILL1_wght400_GRAD0_opsz40.png",
	"export": "res://menus/icons/upload_36dp_E3E3E3_FILL0_wght400_GRAD0_opsz40.png",
	"reset": "res://menus/icons/reset.svg",
	"play": "res://menus/icons/play_arrow_36dp_E3E3E3_FILL0_wght400_GRAD0_opsz40.png",
}

const STROKE: String = "fill=\"none\" stroke=\"#E3E3E3\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\""
const FILL: String = "fill=\"#E3E3E3\""

# Each entry: the inside of a 24 x 24 SVG. "S" is replaced by the stroke style, "F" by the fill style.
const SHAPES: Dictionary = {
	"save": "<path S d=\"M5 3h11l3 3v13a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z\"/><path S d=\"M7 3v5h8V3\"/><circle S cx=\"12\" cy=\"15\" r=\"2.2\"/>",
	"undo": "<path S d=\"M9 14 4 9l5-5\"/><path S d=\"M4 9h10.5a5.5 5.5 0 0 1 0 11H11\"/>",
	"redo": "<path S d=\"M15 14l5-5-5-5\"/><path S d=\"M20 9H9.5a5.5 5.5 0 0 0 0 11H13\"/>",
	"rotate": "<path S d=\"M19.5 13.5A7.6 7.6 0 1 1 17.4 6.6\"/><path S d=\"M19.5 3.5v4.4h-4.4\"/><circle F cx=\"12\" cy=\"12\" r=\"1.8\"/>",
	"move": "<path S d=\"M12 3v18M3 12h18\"/><path S d=\"M9 6l3-3 3 3M9 18l3 3 3-3M6 9l-3 3 3 3M18 9l3 3-3 3\"/>",
	# owner 2026-12-17: a line that curls round once, a drone at its end
	"line": "<path S d=\"M3 2.5C3 8 5 11.4 10 11.8c4 .3 6.4-1.2 6.4-3.6 0-2.2-2-3.3-4.6-3.1-3.2.3-5.2 2.8-5.2 6.4 0 3.6 2.4 6.2 6.6 7.2\"/><g transform=\"translate(19.2 19.3) scale(0.56)\"><path S d=\"M-4.4-4.4l8.8 8.8M4.4-4.4l-8.8 8.8\"/><circle S cx=\"-4.4\" cy=\"-4.4\" r=\"2.5\"/><circle S cx=\"4.4\" cy=\"-4.4\" r=\"2.5\"/><circle S cx=\"-4.4\" cy=\"4.4\" r=\"2.5\"/><circle S cx=\"4.4\" cy=\"4.4\" r=\"2.5\"/><rect F x=\"-2.2\" y=\"-2.2\" width=\"4.4\" height=\"4.4\" rx=\"1\"/></g>",
	"help": "<circle S cx=\"12\" cy=\"12\" r=\"9\"/><path S d=\"M9.6 9.4a2.5 2.5 0 1 1 3.6 2.3c-.7.3-1.2 1-1.2 1.7v.5\"/><circle F cx=\"12\" cy=\"17.2\" r=\"1.1\"/>",
	"copy": "<rect S x=\"8.5\" y=\"8.5\" width=\"12\" height=\"12\" rx=\"2\"/><path S d=\"M15.5 8.5V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v7.5a2 2 0 0 0 2 2h2.5\"/>",
	"delete": "<path S d=\"M4 7h16M10 11v6M14 11v6M6 7l1 12a2 2 0 0 0 2 2h6a2 2 0 0 0 2-2l1-12M9 7V4h6v3\"/>",
	"turn_left": "<path S d=\"M4.5 13.5a7.6 7.6 0 1 0 2.1-6.9\"/><path S d=\"M4.5 3.5v4.4h4.4\"/>",
	"turn_right": "<path S d=\"M19.5 13.5a7.6 7.6 0 1 1-2.1-6.9\"/><path S d=\"M19.5 3.5v4.4h-4.4\"/>",
	"flip": "<path S d=\"M7 3.5 3.5 7 7 10.5M3.5 7h14M17 13.5l3.5 3.5-3.5 3.5M20.5 17h-14\"/>",
	"up": "<path S d=\"M12 19.5v-15M5.5 11 12 4.5l6.5 6.5\"/>",
	"down": "<path S d=\"M12 4.5v15M5.5 13l6.5 6.5 6.5-6.5\"/>",
	"close": "<path S d=\"M6 6l12 12M18 6 6 18\"/>",
	"folder": "<path S d=\"M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z\"/>",
	"cones": "<path S d=\"M10.4 4h3.2l4.6 14.5H5.8z\"/><path S d=\"M3 20.5h18M8.3 11.5h7.4\"/>",
	"ghost": "<path S d=\"M5 20.5V10a7 7 0 0 1 14 0v10.5l-2.3-1.8-2.4 1.8-2.3-1.8-2.3 1.8-2.4-1.8z\"/><circle F cx=\"9.5\" cy=\"10.5\" r=\"1.3\"/><circle F cx=\"14.5\" cy=\"10.5\" r=\"1.3\"/>",
	# owner 2026-12-18: "add in a way to favorite tracks"
	# a folder with a plus: sort a track into your own categories (owner 2026-12-25)
	"folder_add": "<path S d=\"M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z\"/><path S d=\"M12 10.5v6M9 13.5h6\"/>",
	"star": "<path S d=\"M12 3.3l2.6 5.5 6 .8-4.4 4.1 1.1 6L12 16.8l-5.3 2.9 1.1-6-4.4-4.1 6-.8z\"/>",
	"star_solid": "<path F d=\"M12 3.3l2.6 5.5 6 .8-4.4 4.1 1.1 6L12 16.8l-5.3 2.9 1.1-6-4.4-4.1 6-.8z\"/>",
	"splits": "<circle S cx=\"12\" cy=\"13.5\" r=\"7.5\"/><path S d=\"M12 9.5v4l2.6 2.4M9.5 2.5h5M12 2.5V6\"/>",
	"mirror": "<path S d=\"M12 2.5v3M12 9v2.5M12 15v2.5M12 20.5v1\"/><path F d=\"M9.5 7 3 17h6.5z\"/><path S d=\"M14.5 7 21 17h-6.5z\"/>",
	"crown": "<path F d=\"M3.2 18 2 7.2l5.6 4.6L12 4.2l4.4 7.6L22 7.2 20.8 18z\"/><path S d=\"M3.5 21h17\"/>",
	"crown_solid": "<path F d=\"M2.6 20 1.4 6.4l6.1 5.2L12 3.4l4.5 8.2 6.1-5.2L21.4 20z\"/>",
	"trash_bag": "<path fill=\"#5A5D66\" d=\"M10.5 8.3C7.9 10.4 5.6 14.7 5 19.4L3.3 21.5c-.3.5 0 1 .6 1h16.2c.6 0 .9-.5.6-1L19 19.4c-.6-4.7-2.9-9-5.5-11.1z\"/><path fill=\"#40434A\" d=\"M10.3 7.7 7.1 5.3c-.6-.9-.1-2.1 1-2.6l5.3-1.5c1.2-.3 2 .4 1.8 1.5L14.2 7.7z\"/><path fill=\"none\" stroke=\"#8D919B\" stroke-width=\"1.1\" stroke-linecap=\"round\" d=\"M8.7 3.4c1.2-.1 2.6-.6 4-1.1\"/><rect fill=\"#A9ADB6\" x=\"9.8\" y=\"7.2\" width=\"4.8\" height=\"1.5\" rx=\".75\"/><path fill=\"none\" stroke=\"#8D919B\" stroke-width=\"1.1\" stroke-linecap=\"round\" d=\"M8.4 13.4c-1 2-1.2 4.2-.3 6M12.4 10.8v4.4M15.8 12.3c.8 1.6 1 3.4.8 5M6.8 21.2c3.4-.6 7-.6 10.4 0\"/>",
	"search": "<circle S cx=\"10.5\" cy=\"10.5\" r=\"6.5\"/><path S d=\"M20 20l-4.8-4.8\"/>",
	"edit": "<path S d=\"M4 20h4.2L19.5 8.7a2 2 0 0 0 0-2.8L18.1 4.5a2 2 0 0 0-2.8 0L4 15.8z\"/><path S d=\"M13.5 6.5l4 4\"/>",
	"chevron_up": "<path S d=\"M6 15l6-6 6 6\"/>",
	"chevron_down": "<path S d=\"M6 9l6 6 6-6\"/>",
	"add": "<path S d=\"M12 5v14M5 12h14\"/>",
	"drone": "<circle S cx=\"6\" cy=\"6\" r=\"3\"/><circle S cx=\"18\" cy=\"6\" r=\"3\"/><circle S cx=\"6\" cy=\"18\" r=\"3\"/><circle S cx=\"18\" cy=\"18\" r=\"3\"/><path S d=\"M8.2 8.2l7.6 7.6M15.8 8.2l-7.6 7.6\"/><rect F x=\"9.6\" y=\"9.6\" width=\"4.8\" height=\"4.8\" rx=\"1\"/>",
	"orbit": "<circle S cx=\"12\" cy=\"12\" r=\"8\"/><path S d=\"M17 3.6l2.6 2.6-3.4 1.4\"/><circle F cx=\"12\" cy=\"12\" r=\"2\"/>",
	"swap_side": "<path S d=\"M12 3v18\"/><path S d=\"M8 8 4 12l4 4M16 8l4 4-4 4\"/>",
	"camera": "<path S d=\"M4 8a2 2 0 0 1 2-2h2l1.5-2h5L16 6h2a2 2 0 0 1 2 2v9a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z\"/><circle S cx=\"12\" cy=\"12.5\" r=\"3.5\"/>",
	# Blender's view controls (owner 2026-12-18): drag to zoom, drag to move, orthographic grid.
	"magnet": "<path S d=\"M5 3h4.5v8a2.5 2.5 0 0 0 5 0V3H19v8a7 7 0 0 1-14 0z\"/><path S d=\"M5 7.5h4.5M14.5 7.5H19\"/>",
	"zoom": "<circle S cx=\"10.5\" cy=\"10.5\" r=\"6.5\"/><path S d=\"M15.3 15.3 21 21M10.5 7.6v5.8M7.6 10.5h5.8\"/>",
	"hand": "<path S d=\"M8 13V6a1.5 1.5 0 0 1 3 0v6M11 11.5V4.5a1.5 1.5 0 0 1 3 0v7.5M14 11.5V6a1.5 1.5 0 0 1 3 0v7M17 10a1.5 1.5 0 0 1 3 0v4.5A6.5 6.5 0 0 1 13.5 21h-1.3a6 6 0 0 1-4.6-2.2l-3.3-4.1a1.5 1.5 0 0 1 2.3-1.9L8 14.5\"/>",
	"ortho": "<rect S x=\"4\" y=\"4\" width=\"16\" height=\"16\" rx=\"1\"/><path S d=\"M9.3 4v16M14.7 4v16M4 9.3h16M4 14.7h16\"/>",
	# Track builder tabs and tools (2026-12-21).
	"numbers": "<path S d=\"M3.5 8 6 6v12M3.5 18h5M10.5 8.5c0-1.6 1.2-2.5 2.6-2.5s2.6.9 2.6 2.4c0 2.6-5.2 4.8-5.2 9.6h5.4\"/><path S d=\"M18 6h3.5l-2.2 3.6c1.6 0 2.7 1.2 2.7 2.8 0 1.8-1.3 3.1-3 3.1\"/>",
	"list": "<path S d=\"M9 6h11M9 12h11M9 18h11\"/><circle F cx=\"4.5\" cy=\"6\" r=\"1.3\"/><circle F cx=\"4.5\" cy=\"12\" r=\"1.3\"/><circle F cx=\"4.5\" cy=\"18\" r=\"1.3\"/>",
	"warning": "<path S d=\"M12 3.5 21.5 20h-19z\"/><path S d=\"M12 9.5v5\"/><circle F cx=\"12\" cy=\"17.2\" r=\"1.1\"/>",
	"info": "<circle S cx=\"12\" cy=\"12\" r=\"9\"/><path S d=\"M12 11v6\"/><circle F cx=\"12\" cy=\"7.6\" r=\"1.1\"/>",
	"share": "<circle S cx=\"18\" cy=\"5.5\" r=\"2.5\"/><circle S cx=\"6\" cy=\"12\" r=\"2.5\"/><circle S cx=\"18\" cy=\"18.5\" r=\"2.5\"/><path S d=\"M8.2 10.8l7.6-4.1M8.2 13.2l7.6 4.1\"/>",
	"paste": "<path S d=\"M9 4h6v3H9z\"/><path S d=\"M15 5.5h2.5a1.5 1.5 0 0 1 1.5 1.5v12.5a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 5 19.5V7a1.5 1.5 0 0 1 1.5-1.5H9\"/><path S d=\"M9 12h6M9 16h4\"/>",
	"array": "<rect S x=\"3\" y=\"8\" width=\"4.5\" height=\"8\" rx=\"1\"/><rect S x=\"9.75\" y=\"8\" width=\"4.5\" height=\"8\" rx=\"1\"/><rect S x=\"16.5\" y=\"8\" width=\"4.5\" height=\"8\" rx=\"1\"/>",
	"bookmark": "<path S d=\"M6.5 3.5h11v17L12 16l-5.5 4.5z\"/>",
	"reverse": "<path S d=\"M4 8h13l-3.5-3.5M20 16H7l3.5 3.5\"/>",
	"fpv": "<path S d=\"M3 9.5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-4l-3-2.5-3 2.5H5a2 2 0 0 1-2-2z\"/>",
	"prefab": "<path S d=\"M12 3 20 7.5v9L12 21l-8-4.5v-9z\"/><path S d=\"M4 7.5 12 12l8-4.5M12 12v9\"/>",
	# Beginner-clear symbols (owner 2026-12-21): the start / finish flag, fly it again (repeat +), remove a pass (minus),
	# duplicate (stack +), previous / next.
	"start_flag": "<path S d=\"M5 21V3.5\"/><path S d=\"M5 4h14v9H5\"/><path F d=\"M5 4h3.5v3H5zM12 4h3.5v3H12zM8.5 7H12v3H8.5zM15.5 7H19v3h-3.5zM5 10h3.5v3H5zM12 10h3.5v3H12z\"/>",
	"repeat_add": "<path S d=\"M17 3.5 20 6.5l-3 3\"/><path S d=\"M20 6.5H8.5A4.5 4.5 0 0 0 4 11v1\"/><path S d=\"M7 20.5 4 17.5l3-3\"/><path S d=\"M4 17.5h7\"/><path S d=\"M17 13v8M13 17h8\"/>",
	"remove_circle": "<circle S cx=\"12\" cy=\"12\" r=\"9\"/><path S d=\"M7.5 12h9\"/>",
	"duplicate": "<rect S x=\"8.5\" y=\"8.5\" width=\"12\" height=\"12\" rx=\"2\"/><path S d=\"M15.5 8.5V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v7.5a2 2 0 0 0 2 2h2.5\"/><path S d=\"M14.5 11.5v6M11.5 14.5h6\"/>",
	"chevron_left": "<path S d=\"M15 6l-6 6 6 6\"/>",
	"chevron_right": "<path S d=\"M9 6l6 6-6 6\"/>",
	# Kinds of piece in the builder's list, the colour swap and the tick on a chosen colour (owner 2026-12-23).
	"type_all": "<rect S x=\"4\" y=\"4\" width=\"6.5\" height=\"6.5\" rx=\"1.2\"/><rect S x=\"13.5\" y=\"4\" width=\"6.5\" height=\"6.5\" rx=\"1.2\"/><rect S x=\"4\" y=\"13.5\" width=\"6.5\" height=\"6.5\" rx=\"1.2\"/><rect S x=\"13.5\" y=\"13.5\" width=\"6.5\" height=\"6.5\" rx=\"1.2\"/>",
	"type_gate": "<path S d=\"M3.5 20.5v-16h17v16\"/><path S d=\"M8 20.5V9h8v11.5\"/>",
	"type_stack": "<path S d=\"M6 21.5v-19h12v19M6 12h12\"/><path S d=\"M9.2 9.2V5.5h5.6v3.7M9.2 21.5v-6.3h5.6v6.3\"/>",
	"type_flag": "<path S d=\"M7 21.5V8c0-3.4 2-5.5 5.5-5.5H16v13l-9 2.6\"/>",
	"type_pole": "<path S d=\"M7 3v18M4.5 21h5\"/><path S d=\"M15.6 11h1.8l2.8 8.5h-7.4z\"/><path S d=\"M11.8 21h9.4\"/>",
	"type_round": "<circle S cx=\"12\" cy=\"10.5\" r=\"8\"/><circle S cx=\"12\" cy=\"10.5\" r=\"4.6\"/><path S d=\"M8.5 18v3.5M15.5 18v3.5\"/>",
	"type_cube": "<path S d=\"M12 2.8 20 7v10l-8 4.2L4 17V7z\"/><path S d=\"M4 7l8 4.2L20 7M12 11.2v10\"/>",
	"type_dive": "<path S d=\"M4 21.5v-13h16v13\"/><path S d=\"M12 2.5v14M8.5 13l3.5 3.5 3.5-3.5\"/>",
	"type_metal": "<path S d=\"M3 21V3h18v18M7.5 21V7.5h9V21\"/><path fill=\"none\" stroke=\"#E3E3E3\" stroke-width=\"1.3\" stroke-linejoin=\"round\" d=\"M3 3l4.5 4.5L12 3l4.5 4.5L21 3M3 12l4.5-4.5M3 12l4.5 4.5L3 21M21 12l-4.5-4.5M21 12l-4.5 4.5L21 21\"/>",
	"type_air": "<path S d=\"M3 21v-8a9 9 0 0 1 18 0v8h-5v-8a4 4 0 0 0-8 0v8z\"/><path S d=\"M3.4 11.5l4.8 1M20.6 11.5l-4.8 1M12 4v5\"/>",
	"invert": "<circle S cx=\"12\" cy=\"12\" r=\"8.5\"/><path F d=\"M12 3.5a8.5 8.5 0 0 1 0 17z\"/>",
	"check": "<path S d=\"M5.5 12.5l4.2 4.2 8.8-9.2\"/>",
	"check_dark": "<path fill=\"none\" stroke=\"#14141C\" stroke-width=\"2.6\" stroke-linecap=\"round\" stroke-linejoin=\"round\" d=\"M5.5 12.5l4.2 4.2 8.8-9.2\"/>",
}

static var _cache: Dictionary = {}


# The icon `name` drawn `px` pixels square (the game's icons keep their own size; buttons cap it with icon_max_width).
static func get_icon(icon_name: String, px: int = 48) -> Texture2D:
	var key: String = "%s@%d" % [icon_name, px]
	if _cache.has(key):
		return _cache[key]
	var tex: Texture2D = null
	if GAME.has(icon_name) and ResourceLoader.exists(str(GAME[icon_name])):
		tex = load(str(GAME[icon_name])) as Texture2D
	if tex == null and SHAPES.has(icon_name):
		var body: String = str(SHAPES[icon_name]).replace("<path S ", "<path " + STROKE + " ").replace("<circle S ", "<circle " + STROKE + " ").replace("<rect S ", "<rect " + STROKE + " ")
		body = body.replace("<path F ", "<path " + FILL + " ").replace("<circle F ", "<circle " + FILL + " ").replace("<rect F ", "<rect " + FILL + " ")
		var svg: String = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"24\" height=\"24\" viewBox=\"0 0 24 24\">%s</svg>" % body
		var img: Image = Image.new()
		if img.load_svg_from_string(svg, float(px) / 24.0) == OK:
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	if tex == null:
		push_warning("[racemod] icon missing: " + icon_name)
	_cache[key] = tex
	return tex
