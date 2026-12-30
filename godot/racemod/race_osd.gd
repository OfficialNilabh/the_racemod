extends Control
# The race on top of the game's replay, and in the videos exported from it (owner 2026-12-30: "i want the other things like
# race gate lighting up and splits and lap time to play along with the replay"): the timer and the laps the way the game's own
# OSD writes them, and the splits panel of hud.gd at the top right. Drawn here in one go, not built of labels, so it is as
# sharp in a 4K video as on the screen. replay.gd says what to write.

const UI = preload("res://racemod/ui.gd")

# The game's OSD (ingame/osd.gd): its letters and its grid of 30 rows, on the middle 4:3 of the picture.
const OSD_FONT: String = "res://ingame/osd_font.gd"
const ROWS: int = 30
const GLYPH: Vector2 = Vector2(12, 18)
const ROW_TIMER: int = 1
const ROW_LAP: int = 2
const ROW_FINISH: int = 19

const PANEL_W: float = 250.0
const MARGIN: float = 24.0
const PAD: float = 10.0

var k: float = 1.0                 # size of the panel: 1 on the screen, the height of the video / 1080 in a video
var _top: Control
var _side: Control
var _texts: Dictionary = {}
var _panel: Dictionary = {}
var _panel_key: String = "?"
var _letters: RefCounted


func _init() -> void:
	name = "ZRRaceOsd"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(OSD_FONT):
		var script: Script = load(OSD_FONT) as Script
		if script != null and script.can_instantiate():
			var made: Variant = script.new()
			if made is RefCounted and made.has_method("region") and made.has_method("set_pixel_scale") and made.has_method("has_glyph") \
					and made.get("fill") is Texture2D and made.get("border") is Texture2D:
				_letters = made
	_top = _part(_draw_top)
	_side = _part(_draw_side)


func _part(paint: Callable) -> Control:
	var c: Control = Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.draw.connect(paint)
	add_child(c)
	return c


# The picture this lies on.
func place(rect: Rect2, factor: float) -> void:
	if position == rect.position and size == rect.size and k == factor:
		return
	position = rect.position
	size = rect.size
	k = factor
	_top.queue_redraw()
	_side.queue_redraw()


# texts: {timer, lap, finish, diff, diff_color}, "" for what is not on. panel: {title, gold, rows}, {} for none; key says
# whether it is another one than before. rows: "-" for a line across, else cells [text, size, colour, width (0 = the
# rest), right-aligned].
func write(texts: Dictionary, panel: Dictionary, key: String) -> void:
	if texts != _texts:
		_texts = texts
		_top.queue_redraw()
	if key != _panel_key:
		_panel_key = key
		_panel = panel
		_side.queue_redraw()


func _draw_top() -> void:
	if size.y <= 0.0 or _texts.is_empty():
		return
	var cell: Vector2 = GLYPH * (size.y / float(ROWS) / GLYPH.y)
	var cols: int = maxi(1, floori(minf(size.x, size.y * 4.0 / 3.0) / cell.x + 0.001))
	var px: float = maxf(get_viewport().get_final_transform().get_scale().x, 0.01) if is_inside_tree() else 1.0
	var left: float = floorf((size.x - float(cols) * cell.x) * 0.5 * px) / px
	if _letters != null:
		_letters.call("set_pixel_scale", cell.y / GLYPH.y * px)
	for line: Array in [[ROW_TIMER, _texts.get("timer", ""), Color.WHITE], [ROW_LAP, _texts.get("lap", ""), Color.WHITE],
			[ROW_FINISH, _texts.get("finish", ""), Color.WHITE], [ROW_FINISH + 1, _texts.get("diff", ""), _texts.get("diff_color", Color.WHITE)]]:
		var text: String = str(line[1]).to_upper()
		if text == "":
			continue
		var at: Vector2 = Vector2(left + float(floori(float(cols - text.length()) / 2.0)) * cell.x, float(line[0]) * cell.y)
		if _letters == null:
			# Another version of the game without this font: its menu font, outlined.
			var font: Font = _menu_font()
			var fs: int = maxi(8, int(cell.y * 0.8))
			var w: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			var base: Vector2 = Vector2((size.x - w) * 0.5, at.y + font.get_ascent(fs))
			_top.draw_string_outline(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(2, int(cell.y * 0.12)), Color.BLACK)
			_top.draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, line[2])
			continue
		for i: int in text.length():
			var key: String = text[i]
			if not bool(_letters.call("has_glyph", key)):
				continue
			var a: Vector2 = ((at + Vector2(float(i) * cell.x, 0.0)) * px).round() / px
			var b: Vector2 = ((at + Vector2(float(i + 1) * cell.x, cell.y)) * px).round() / px
			var from: Rect2 = _letters.call("region", key)
			_top.draw_texture_rect_region(_letters.get("border"), Rect2(a, b - a), from)
			_top.draw_texture_rect_region(_letters.get("fill"), Rect2(a, b - a), from, line[2])


func _draw_side() -> void:
	if _panel.is_empty():
		return
	var gold: bool = bool(_panel["gold"])
	var font: Font = _menu_font()
	var rows: Array = [[[str(_panel["title"]), 15, UI.GOLD if gold else UI.ACCENT, 0.0, false]]] + (_panel["rows"] as Array)
	var h: float = PAD * 2.0
	for row: Variant in rows:
		h += _row_height(font, row)
	var w: float = PANEL_W * k
	var x: float = size.x - (MARGIN + PANEL_W) * k
	var y: float = MARGIN * k
	var box: StyleBoxFlat = UI.flat(Color(0.02, 0.025, 0.04, 0.62), maxi(1, roundi(8.0 * k)), Color(UI.GOLD, 0.8) if gold else Color(1, 1, 1, 0.08), maxi(1, roundi((2.0 if gold else 1.0) * k)))
	_side.draw_style_box(box, Rect2(x, y, w, h * k))
	y += PAD * k
	for row: Variant in rows:
		var rh: float = _row_height(font, row) * k
		if row is String:
			_side.draw_rect(Rect2(x + PAD * k, y + rh * 0.5, w - PAD * 2.0 * k, maxf(1.0, k)), Color(1, 1, 1, 0.16))
			y += rh
			continue
		var cells: Array = row
		var fixed: float = 0.0
		for c: Array in cells:
			fixed += float(c[3])
		var rest: float = PANEL_W - PAD * 2.0 - fixed - 8.0 * float(cells.size() - 1)
		var cx: float = x + PAD * k
		for c: Array in cells:
			var cw: float = (float(c[3]) if float(c[3]) > 0.0 else rest) * k
			var fs: int = maxi(6, roundi(float(c[1]) * k))
			var text: String = str(c[0])
			if text != "":
				var wide: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				while wide > cw + 1.0 and fs > 6:         # a long time in a narrow column
					fs -= 1
					wide = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				_side.draw_string(font, Vector2(cx + (cw - wide if bool(c[4]) else 0.0), y + (rh + font.get_ascent(fs) - font.get_descent(fs)) * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c[2])
			cx += cw + 8.0 * k
		y += rh


# The letters of the game's menus and of hud.gd; the replay's own screen has others.
static func _menu_font() -> Font:
	var theme_: Theme = ThemeDB.get_project_theme()
	if theme_ != null and theme_.has_font(&"font", &"Label"):
		return theme_.get_font(&"font", &"Label")
	return theme_.default_font if theme_ != null and theme_.default_font != null else ThemeDB.fallback_font


static func _row_height(font: Font, row: Variant) -> float:
	if row is String:
		return 9.0
	var most: int = 12
	for c: Array in row:
		most = maxi(most, int(c[1]))
	return font.get_height(most) + 2.0
