extends Node3D
# The leaderboards of the courts, things of the level and not a screen (owner 2026-12-25: "make it like a board for
# smaller courts and a full on modelled banner for the big field. with matching fonts it should look like it belongs in
# the level and is not another UI", "each court should have a board that displays the leader board"): one stands on every
# court all the time. The one of the court in use shows the track in use, the others the track last picked there.
#   LB1  a printed banner laced into a truss goalpost with a race clock on top: the big fields
#   LB2  name plates in a framed board on two posts (hung from the roof in the hall), the clock in its bottom row
# Both are modelled and baked by drone-gates/build/gk_board.py. The print is drawn here once whenever it changes, in the
# lettering of the gates, and laid on the cloth / the plates as a lit surface with its folds, grime and gloss
# (board_print.gdshader). Only the clock of the court in use changes while flying: 240 x 20 lamps (board_led.gdshader).

const Game = preload("res://racemod/game.gd")
const UI = preload("res://racemod/ui.gd")
const Icons = preload("res://racemod/icons.gd")
const PrintShader = preload("res://racemod/board_print.gdshader")
const LedShader = preload("res://racemod/board_led.gdshader")

const DIR: String = "res://racemod/board/"
# size: the print in metres. pixels: its picture. centre: how high its middle stands over the ground as modelled.
# stretch: the piece of the legs, over the ground, that takes up the difference to the real ground.
# head, band, row0, row: rows of the layout in pixels of a 1280 x 720 picture (LB2: the rails of the model).
const KINDS: Dictionary = {
	"LB1": {"size": Vector2(10.4, 5.85), "pixels": Vector2i(2048, 1152), "centre": 5.6, "stretch": Vector2(0.6, 2.375),
			"head": 150.0, "band": 234.0, "row0": 242.0, "row": 77.0, "legs": 5.405, "weave": "Weave", "weave_size": 0.06},
	"LB2": {"size": Vector2(5.4, 3.0375), "pixels": Vector2i(1600, 900), "centre": 3.77, "stretch": Vector2(0.25, 1.951),
			"head": 110.0, "band": 194.0, "row0": 200.0, "row": 67.0, "legs": 1.62, "weave": "Plastic", "weave_size": 0.3},
}
const BANNER_FROM: float = 10.0
const LEDS: Vector2i = Vector2i(240, 20)
# The top five; the player gets the sixth row when not among them (owner 2026-12-17).
const ROWS: int = 6
const LEADER_ROWS: int = 5
const COL1: float = 150.0
const COL2: float = 905.0

# The inks of the gates (drone-gates/build/cloth/prints.py).
const INK: Color = Color8(17, 15, 32)
const WHITE: Color = Color8(247, 247, 243)
const PINK: Color = Color8(255, 26, 148)
const YELLOW: Color = Color8(255, 212, 0)
const MINE: Color = Color8(255, 206, 231)
const CROWNS: Array = [Color8(236, 172, 0), Color8(150, 156, 170), Color8(192, 104, 40)]
const LAMP: Color = Color(1.0, 0.62, 0.08)
const LAMP_WHITE: Color = Color(0.95, 0.95, 1.0)
const LAMP_GOOD: Color = Color(0.15, 1.0, 0.25)
const LAMP_BAD: Color = Color(1.0, 0.12, 0.08)

var main: Node

# One board as it stands on its court.
class Stand extends RefCounted:
	var spot: Dictionary = {}
	var kind: String = ""
	var holder: Node3D                       # null until it stands
	var sheet: ShaderMaterial
	var lamps: ImageTexture
	var lamp_text: String = ""
	var picture: ImageTexture
	var key: String = ""                     # what its print shows

var _font: Font
var _viewport: SubViewport
var _sheet: Control
var _stands: Dictionary = {}                 # zone id -> Stand
var _todo: Array = []                        # zones whose board is still to be put up, one a frame
var _active: String = ""                     # the court in use
var _kits: Dictionary = {}                   # kind -> {pieces, body, files}: loaded once
var _asked: Dictionary = {}                  # path -> true: asked for in the background
var _body: StaticBody3D
var _seen: VisibleOnScreenNotifier3D
var _led_image: Image
var _glyphs: Dictionary = {}
var _pilot: String = ""
var _next_update: int = 0
var _wanted: Array = []                      # zones whose print has to be drawn
var _job: Dictionary = {}                    # the one being drawn: {zone, kind, lines, name, label, list, full}
var _task: int = -1                          # the worker making the smaller sizes; it has to be collected, or the game falls over when it closes


func _init() -> void:
	name = "ZRBoard"


func setup(p_main: Node) -> void:
	main = p_main
	_font = lettering()
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(2, 2)
	_viewport.disable_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	_sheet = Control.new()
	_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet.draw.connect(_draw_sheet)
	_viewport.add_child(_sheet)
	_body = StaticBody3D.new()
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	_seen = VisibleOnScreenNotifier3D.new()
	add_child(_seen)
	_led_image = Image.create_empty(LEDS.x, LEDS.y, true, Image.FORMAT_RGB8)
	for zone: String in main.tracks.zones:
		var spot: Variant = main.tracks.zone(zone).get("board")
		if not (spot is Dictionary) or (spot as Dictionary).is_empty():
			continue
		var stand: Stand = Stand.new()
		stand.spot = spot
		stand.kind = "LB1" if float(spot.get("width", 4.0)) >= BANNER_FROM and bool(spot.get("post", false)) else "LB2"
		_stands[zone] = stand
		_todo.append(zone)
		_loaded(stand.kind)


# The body of all boards: the ground and the cursor are found past it.
func body_rid() -> RID:
	return _body.get_rid() if _body != null else RID()


# The lettering of the gates is Impact, slanted 12 degrees. Every Windows has it; elsewhere Anton stands in.
static func lettering() -> Font:
	var base: Font = null
	var path: String = OS.get_system_font_path("Impact")
	if path.to_lower().contains("impact"):
		var file: FontFile = FontFile.new()
		if file.load_dynamic_font(path) == OK:
			file.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
			file.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
			base = file
	if base == null:
		base = load(DIR + "Anton-Regular.ttf")
	var out: FontVariation = FontVariation.new()
	out.base_font = base
	out.variation_transform = Transform2D(Vector2(1.0, 0.2147), Vector2(0.0, 1.0), Vector2.ZERO)
	out.fallbacks = [ThemeDB.fallback_font]
	return out


# ---------------------------------------------------------------------------------------------------- the model

static func _files(kind: String) -> PackedStringArray:
	return PackedStringArray([DIR + kind + ".gltf", DIR + kind + "_BaseColor.png", DIR + kind + "_Normal.png", DIR + kind + "_ORM.png",
			DIR + kind + "_PrintNormal.png", DIR + kind + "_PrintShade.png", DIR + kind + "_Header.png", DIR + str(KINDS[kind].weave) + "_Normal.png"])


# Everything of a kind is loaded in the background; true once it is there.
func _loaded(kind: String) -> bool:
	var done: bool = true
	for path: String in _files(kind):
		if not _asked.has(path):
			_asked[path] = ResourceLoader.load_threaded_request(path) == OK
		if bool(_asked[path]) and ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			done = false
	return done


func _kit(kind: String) -> Dictionary:
	if _kits.has(kind):
		return _kits[kind]
	var held: Dictionary = {}
	for path: String in _files(kind):
		held[path] = ResourceLoader.load_threaded_get(path) if bool(_asked.get(path, false)) else load(path)
	var body: StandardMaterial3D = StandardMaterial3D.new()
	body.albedo_texture = held[DIR + kind + "_BaseColor.png"]
	body.normal_enabled = true
	body.normal_texture = held[DIR + kind + "_Normal.png"]
	var orm: Texture2D = held[DIR + kind + "_ORM.png"]
	body.ao_enabled = true
	body.ao_texture = orm
	body.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	body.roughness_texture = orm
	body.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	body.metallic = 1.0
	body.metallic_texture = orm
	body.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	body.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var pieces: Dictionary = {}
	var scene: PackedScene = held[DIR + kind + ".gltf"]
	if scene != null:
		var root: Node = scene.instantiate()
		for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
			pieces[str(mi.name)] = mi.mesh
		root.free()
	_kits[kind] = {"pieces": pieces, "body": body, "files": held}
	return _kits[kind]


func _put(holder: Node3D, label: String, mesh: Mesh, material: Material) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = label
	mi.mesh = mesh
	mi.material_override = material
	holder.add_child(mi)
	return mi


# Puts one court's board up. Its spot: { "pos": [x,y,z] (the middle of the print), "yaw": deg (the way it faces), "width": m, "post": bool }.
# The frame with its legs is one mesh, cut to the ground it stands on.
func _stand_up(stand: Stand) -> void:
	var kind: String = stand.kind
	var k: Dictionary = KINDS[kind]
	var kit: Dictionary = _kit(kind)
	var pieces: Dictionary = kit["pieces"]
	var files: Dictionary = kit["files"]
	var size: Vector2 = k.size
	var s: float = 1.0 if kind == "LB1" else float(stand.spot.get("width", size.x)) / size.x
	var at: Transform3D = Transform3D(Basis(Vector3.UP, deg_to_rad(float(stand.spot.get("yaw", 0.0)))), Game.vec3(stand.spot.get("pos")))
	var holder: Node3D = Node3D.new()
	holder.transform = at.scaled_local(Vector3.ONE * s)
	stand.holder = holder
	add_child(holder)
	_solid(at, Vector3.ZERO, Vector3(size.x + 0.14, size.y + 0.14, 0.12) * s)
	var frame: SurfaceTool = SurfaceTool.new()
	var add: Callable = func(name_: String, mesh: Mesh, xf: Transform3D) -> void:
		if mesh != null:
			frame.append_from(mesh, 0, xf)
	for name_: String in ["panel", "top"]:
		add.call(name_, pieces.get(name_), Transform3D.IDENTITY)
	var hung: bool = not bool(stand.spot.get("post", false))
	for side: float in [-1.0, 1.0]:
		var foot: Vector3 = at * Vector3(side * float(k.legs) * s, 0, -0.151 * s if kind == "LB2" else 0.0)
		var letter: String = "L" if side < 0.0 else "R"
		if hung:
			# In the hall there is no room for posts: the same post upside down, from the roof to the lowest rail, base plate and all.
			var roof: float = (_roof(foot) - foot.y) / s
			var y1: float = -float(k.centre)
			var tall: float = size.y * 0.5 - 0.1 - y1                            # the post as modelled
			var want: float = roof + size.y * 0.42                               # from the roof to below the lowest rail
			# After _leg() its foot lies (want - tall) lower; turned over, that end meets the roof.
			add.call("", _leg(pieces.get("post" + letter), Vector2(y1 + 0.25, y1 + tall), want - tall), Transform3D(Basis(Vector3(0, 0, 1), PI), Vector3(0, roof + y1 - (want - tall), 0)))
			continue
		# How much further down than modelled the ground is, in the model's own metres.
		var more: float = clampf((foot.y - main.course.ground_at(foot, foot.y)) / s - float(k.centre), -1.6, 6.0)
		var y0: float = -float(k.centre)
		var span: Vector2 = Vector2(y0, y0) + (k.stretch as Vector2)
		for name_: String in ["tower" + letter, "post" + letter, "cable"]:
			if name_ != "cable" or side > 0.0:
				add.call(name_, _leg(pieces.get(name_), span, more), Transform3D.IDENTITY)
		for name_: String in ["foot" + letter, "pad" + letter]:
			add.call(name_, pieces.get(name_), Transform3D(Basis.IDENTITY, Vector3(0, -more, 0)))
		var low: float = y0 - more
		var top: float = size.y * 0.5 + (0.4 if kind == "LB1" else -0.1)
		var thick: Vector3 = Vector3(0.29, 0, 0.29) if kind == "LB1" else Vector3(0.12, 0, 0.12)
		_solid(at, Vector3(side * float(k.legs), (low + top) * 0.5, 0.0 if kind == "LB1" else -0.151) * s, Vector3(thick.x, top - low, thick.z) * s)
		if kind == "LB1":
			_solid(at, Vector3(side * 5.405, low + 0.24, 0), Vector3(0.9, 0.48, 1.24))
	if kind == "LB1":
		_solid(at, Vector3(0, size.y * 0.5 + 0.235, 0), Vector3(11.0, 0.29, 0.29))
		_solid(at, Vector3(0, size.y * 0.5 + 0.49, 0.25), Vector3(8.07, 0.74, 0.02))
	_put(holder, "frame", frame.commit(), kit["body"])
	stand.sheet = ShaderMaterial.new()
	stand.sheet.shader = PrintShader
	stand.sheet.set_shader_parameter("folds", files[DIR + kind + "_PrintNormal.png"])
	stand.sheet.set_shader_parameter("shade", files[DIR + kind + "_PrintShade.png"])
	stand.sheet.set_shader_parameter("weave", files[DIR + str(k.weave) + "_Normal.png"])
	stand.sheet.set_shader_parameter("size", size)
	stand.sheet.set_shader_parameter("weave_size", k.weave_size)
	_put(holder, "print", pieces.get("print"), stand.sheet)
	var led: ShaderMaterial = ShaderMaterial.new()
	led.shader = LedShader
	stand.lamps = ImageTexture.create_from_image(_led_image)
	led.set_shader_parameter("lamps", stand.lamps)
	led.set_shader_parameter("count", Vector2(LEDS))
	_put(holder, "led", pieces.get("led"), led).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# The court in use has changed (or its track).
func use(zone: String) -> void:
	_active = zone if _stands.has(zone) else ""
	if _active != "":
		var stand: Stand = _stands[zone]
		var size: Vector2 = KINDS[stand.kind].size
		_seen.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(float(stand.spot.get("yaw", 0.0)))), Game.vec3(stand.spot.get("pos")))
		_seen.aabb = AABB(Vector3(-size.x * 0.5 - 0.5, -size.y * 0.5 - 0.5, -0.4), Vector3(size.x + 1.0, size.y + 2.0, 0.8))
		if _todo.has(zone):
			_todo.erase(zone)
			_todo.push_front(zone)
	look_over()


# Which boards show something else than they should? They are drawn again, the one in use first.
func look_over() -> void:
	_pilot = Game.pilot_name()
	for zone: String in _stands:
		_check(zone)


func _check(zone: String) -> void:
	var stand: Stand = _stands[zone]
	if stand.holder == null:
		return
	var track: Dictionary = _track_of(zone)
	main.online.want(track, zone == _active)
	var key: String = "%s|%s|%s|%s|%s|%s" % [track.get("id", ""), track.get("name", ""), _rows(track), _label(zone, track), zone == _active, _pilot]
	if key == stand.key:
		return
	stand.key = key
	_wanted.erase(zone)
	if zone == _active:
		_wanted.push_front(zone)
	else:
		_wanted.append(zone)
		# The clock of a court nobody races on: the best time.
		_lamps(stand, _best(main.board_records(track)))


# The track a court's board is about: the one in use, else the shipped one last picked there, else the court's first.
func _track_of(zone: String) -> Dictionary:
	if zone == _active and not main.course.track.is_empty():
		return main.course.track
	var picked: String = main.picked_on(zone)
	var first: Dictionary = {}
	for t: Dictionary in main.tracks.tracks_for(zone):
		if bool(t.get("builtin", false)):
			if str(t.get("id")) == picked:
				return t
			if first.is_empty():
				first = t
	return first


# "": an own track, which has no leaderboard at all.
func _label(zone: String, track: Dictionary) -> String:
	if not bool(track.get("builtin", false)):
		return ""
	return "LEADERBOARD" if zone != _active or main.tracks.ranked(track) else "PRACTICE"


func _solid(stand: Transform3D, at: Vector3, size: Vector3) -> void:
	var cs: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.transform = stand * Transform3D(Basis.IDENTITY, at)
	_body.add_child(cs)
	main.keep_clear([[cs.transform, AABB(-size * 0.5, size)]])


# A leg made longer by `more` between two heights; what is below moves down with the ground, what is above stays.
static func _leg(from: Mesh, span: Vector2, more: float) -> Mesh:
	if from == null:
		return null
	var out: ArrayMesh = ArrayMesh.new()
	var arrays: Array = from.surface_get_arrays(0)
	var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for q: int in v.size():
		v[q].y -= more * clampf((span.y - v[q].y) / (span.y - span.x), 0.0, 1.0)
	arrays[Mesh.ARRAY_VERTEX] = v
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


func _roof(from: Vector3) -> float:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + Vector3(0, 12, 0), 1, [_body.get_rid()] as Array[RID])
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	return float(hit["position"].y) if not hit.is_empty() else from.y + 2.4


# ---------------------------------------------------------------------------------------------------- what it shows

func _process(_delta: float) -> void:
	if main == null or main.course == null:
		return
	if not _todo.is_empty():
		var zone: String = _todo[0]
		if _loaded((_stands[zone] as Stand).kind):
			_todo.pop_front()
			_stand_up(_stands[zone])
			_check(zone)
		return
	if _job.is_empty() and not _wanted.is_empty():
		_draw_print(_wanted.pop_front())
	var now: int = Time.get_ticks_msec()
	if now < _next_update or _active == "":
		return
	_next_update = now + 100
	if Game.pilot_name() != _pilot:
		look_over()
	else:
		_check(_active)
	if _seen.is_on_screen():
		_clock(_stands[_active], main.shown_id(), now)


# The rows of a print: [place, pilot, time, is the player]. An own track has none.
func _rows(track: Dictionary) -> Array:
	var out: Array = []
	var records: Array = main.board_records(track)
	var own: int = -1
	for i: int in records.size():
		if main.own_record(records[i]):
			own = i
			break
	for i: int in mini(records.size(), LEADER_ROWS):
		out.append([int(records[i].get("rank", i + 1)), str(records[i].get("pilot", "Pilot")), stamp(int(records[i].get("time_ms", 0))), i == own])
	if own < 0:
		out.append([0, _pilot, "00:00:00", true])           # not timed yet (owner 2026-12-17)
	elif own >= LEADER_ROWS:
		out.append([int(records[own].get("rank", own + 1)), _pilot, stamp(int(records[own].get("time_ms", 0))), true])
	return out


static func stamp(ms: int) -> String:
	return "%d:%06.3f" % [ms / 60000, float(ms % 60000) / 1000.0]


# Draws one print, off screen, and hands the picture over with its smaller sizes, so it stays calm from afar.
func _draw_print(zone: String) -> void:
	var stand: Stand = _stands[zone]
	var track: Dictionary = _track_of(zone)
	var label: String = _label(zone, track)
	_job = {"zone": zone, "kind": stand.kind, "name": str(track.get("name", "")), "label": label, "lines": _rows(track) if label != "" else [], "full": zone == _active,
			"laps": int(track.get("laps", 3)) if int(track.get("laps", 3)) != int(track.get("own_laps", track.get("laps", 3))) else 0}
	var px: Vector2i = KINDS[stand.kind].pixels
	_viewport.size = px
	_sheet.queue_redraw()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	if not is_inside_tree():
		return
	var rd: RenderingDevice = RenderingServer.get_rendering_device()
	var rid: RID = RenderingServer.texture_get_rd_texture(_viewport.get_texture().get_rid()) if rd != null else RID()
	if rid.is_valid() and rd.texture_get_data_async(rid, 0, _picture_data.bind(px)) == OK:
		return
	_picture_image(_viewport.get_texture().get_image())


func _picture_data(data: PackedByteArray, px: Vector2i) -> void:
	if data.size() == px.x * px.y * 4:
		_picture_image(Image.create_from_data(px.x, px.y, false, Image.FORMAT_RGBA8, data))
	else:
		_picture_image(_viewport.get_texture().get_image())


func _picture_image(image: Image) -> void:
	_collect()
	var full: bool = bool(_job.get("full", true))
	_task = WorkerThreadPool.add_task(func() -> void:
		image.convert(Image.FORMAT_RGBA8)
		image.generate_mipmaps()
		var out: Image = image
		if not full:                                                     # a court nobody is on: half the size is enough
			out = Image.create_from_data(image.get_width() / 2, image.get_height() / 2, true, Image.FORMAT_RGBA8, image.get_data().slice(image.get_mipmap_offset(1)))
		_picture_done.call_deferred(out), false, "leaderboard print")


func _collect() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


func _exit_tree() -> void:
	_collect()


func _picture_done(image: Image) -> void:
	_collect()
	if not is_inside_tree() or _job.is_empty():
		return
	var stand: Stand = _stands[_job["zone"]]
	_job = {}
	if stand.picture != null and Vector2i(stand.picture.get_size()) == image.get_size():
		stand.picture.update(image)
	else:
		stand.picture = ImageTexture.create_from_image(image)
		stand.sheet.set_shader_parameter("picture", stand.picture)
	if _wanted.is_empty():
		_viewport.size = Vector2i(2, 2)
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _draw_sheet() -> void:
	if _job.is_empty():
		return
	var kind: String = _job["kind"]
	var k: Dictionary = KINDS[kind]
	var f: float = float((k.pixels as Vector2i).x) / 1280.0
	_sheet.draw_set_transform(Vector2.ZERO, 0.0, Vector2(f, f))
	_sheet.draw_rect(Rect2(0, 0, 1280, 720), WHITE)
	var header: Texture2D = (_kit(kind)["files"] as Dictionary)[DIR + kind + "_Header.png"]
	if header != null:
		_sheet.draw_texture_rect(header, Rect2(0, 0, 1280, k.head), false)
	var lines: Array = _job["lines"]
	_sheet.draw_rect(Rect2(0, k.head, 1280, float(k.band) - float(k.head)), INK)
	var mid: float = (float(k.head) + float(k.band)) * 0.5
	var big: float = (float(k.band) - float(k.head)) * 0.66
	var right: String = "LEADERBOARD" if str(_job["label"]) == "LEADERBOARD" else "PRACTICE"
	if int(_job["laps"]) > 0:                    # raced over another number of laps than the track has
		right = "%d-LAP %s" % [int(_job["laps"]), right]
	var w: float = _font.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, int(big)).x
	_write(right, 1280.0 - 36.0 - w, mid, big, YELLOW, w + 10.0)
	var room: float = 1280.0 - 36.0 * 2 - 60.0 - w
	_write(_short(str(_job["name"]).to_upper(), big, room), 36.0, mid, big, WHITE, room)
	var h: float = k.row
	for i: int in ROWS:
		var y: float = float(k.row0) + h * float(i)
		if kind == "LB1" and i > 0:
			_sheet.draw_rect(Rect2(36, y - 1.0, 1208, 2), Color(INK, 0.9))
		if i >= lines.size():
			continue
		var line: Array = lines[i]
		var place: int = line[0]
		var c: float = y + h * 0.5
		if bool(line[3]):
			_sheet.draw_rect(Rect2(0, y + 1.0, 1280, h - 2.0), MINE)
		var icon: float = h * 0.86
		if place >= 1 and place <= 3:
			var crown: Texture2D = Icons.get_icon("crown_solid", int(icon * f))
			var tint: Color = CROWNS[place - 1]
			_sheet.draw_texture_rect(crown, Rect2(COL1 * 0.5 - icon * 0.5, c - icon * 0.5, icon, icon), false, Color(tint.r / 0.89, tint.g / 0.89, tint.b / 0.89))
			_centred(str(place), COL1 * 0.5 - 2.0, c + icon * 0.13, h * 0.36, INK)
		elif place > LEADER_ROWS:
			_sheet.draw_texture_rect(Icons.get_icon("trash_bag", int(icon * f)), Rect2(COL1 * 0.5 - icon * 0.5, c - icon * 0.5, icon, icon), false)
			_centred(str(place), COL1 * 0.5 - 2.0, c + icon * 0.16, h * 0.34, WHITE)
		else:
			_centred("##" if place == 0 else str(place), COL1 * 0.5, c, h * 0.70, INK)
		_write(str(line[1]).to_upper(), COL1 + 26.0, c, h * 0.70, INK, COL2 - COL1 - 52.0)
		var tw: float = _font.get_string_size(str(line[2]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(h * 0.70)).x
		_write(str(line[2]), 1280.0 - 44.0 - tw, c, h * 0.70, INK, tw + 10.0)
	if lines.is_empty():
		var y0: float = float(k.row0) + h * 0.5
		_write("PRACTICE", COL1 + 26.0, y0 + h, h * 0.78, PINK, COL2 - COL1)
		_write("ANY DRONE", COL1 + 26.0, y0 + h * 2.0, h * 0.62, INK, COL2 - COL1 - 52.0)
		_write("NO LEADERBOARD ON OWN TRACKS", COL1 + 26.0, y0 + h * 3.0, h * 0.62, INK, COL2 - COL1 - 52.0)


# A long track name for the board: first without its brackets, then without its last part, before the letters get small.
func _short(text: String, px: float, room: float) -> String:
	var limit: float = room * 1.25
	var wide: Callable = func(t: String) -> bool: return _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x > limit
	if wide.call(text) and text.contains(" ("):
		text = text.get_slice(" (", 0).strip_edges()
	if wide.call(text):
		text = text.replace("UNIVERSAL TIME TRIAL TRACK", "UTT")          # as in the names of the newer ones
	while wide.call(text) and text.rfind(" - ") > 0:
		text = text.left(text.rfind(" - ")).strip_edges()
	return text


# One line of lettering, its capitals centred on y; made smaller when it would be wider than `room`.
func _write(text: String, x: float, y: float, px: float, color: Color, room: float) -> void:
	var w: float = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x
	if w > room:
		px *= room / w
	_font.draw_string(_sheet.get_canvas_item(), Vector2(x, y + px * 0.395), text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px), color)


func _centred(text: String, x: float, y: float, px: float, color: Color) -> void:
	_write(text, x - _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x * 0.5, y, px, color, 1000.0)


# ---------------------------------------------------------------------------------------------------- the clock

# In a race: the running time and, after every gate, lap, gate and the gap to the best run. Otherwise the best time.
func _clock(stand: Stand, id: String, now: int) -> void:
	var handler: Node = Game.track_handler()
	var racing: bool = handler != null and bool(handler.call("has_track")) and str(handler.call("loaded_track_id")) == id
	var started: Variant = handler.get("_race_started_at") if racing else null
	var records: Array = main.tracks.records(id)
	var best: Array = records[0].get("splits", []) if not records.is_empty() else []
	var replay: Dictionary = {}
	if main.laps.in_replay():                 # the race that is replayed, at that moment
		replay = main.laps.replay.clock()
		started = now - int(replay["ms"]) if not replay.is_empty() else null
		best = replay.get("best", [])
	if started == null:
		_lamps(stand, _best(main.board_records(main.course.track)))
		return
	var ms: int = now - int(started)
	var out: Array = [["%d:%04.1f" % [ms / 60000, floorf(float(ms % 60000) / 100.0) / 10.0], LAMP, 0]]
	var timings: Array = replay["timings"] if not replay.is_empty() else handler.get("_gate_timings")
	if timings.size() > 1:
		var gates: int = maxi(main.course.checkpoints().size(), 1)
		var i: int = timings.size() - 1
		var text: String = "L%d G%d" % [i / gates + 1, i % gates + 1]
		if i < best.size():
			var gap: int = int(timings[i]) - int(best[i])
			out.append([text + " %s%.2f" % ["+" if gap > 0 else "-", absf(float(gap)) / 1000.0], LAMP_BAD if gap > 0 else LAMP_GOOD, -1])
		else:
			out.append([text, LAMP_WHITE, -1])
	_lamps(stand, out)


func _best(records: Array) -> Array:
	if records.is_empty():
		return [["0:00.0", LAMP, 0]]
	return [["BEST", LAMP_WHITE, 0], [stamp(int(records[0].get("time_ms", 0))), LAMP, -1]]


# parts: [text, colour, side]: side 0 from the left, -1 up to the right end.
func _lamps(stand: Stand, parts: Array) -> void:
	var text: String = str(parts)
	if stand.lamps == null or text == stand.lamp_text:
		return
	stand.lamp_text = text
	_led_image.clear_mipmaps()
	_led_image.fill(Color.BLACK)
	for part: Array in parts:
		var w: int = 0
		for ch: String in str(part[0]):
			w += _glyph(ch, part[1]).get_width() + 2
		var x: int = 4 if int(part[2]) == 0 else LEDS.x - 2 - w
		for ch: String in str(part[0]):
			var g: Image = _glyph(ch, part[1])
			_led_image.blit_rect(g, Rect2i(Vector2i.ZERO, g.get_size()), Vector2i(x, 3))
			x += g.get_width() + 2
	_led_image.generate_mipmaps()
	stand.lamps.update(_led_image)


# 5 x 7 lamps per letter, twice as large; rows from the top, one bit per lamp.
const LETTERS: Dictionary = {
	"0": [14, 17, 19, 21, 25, 17, 14], "1": [4, 12, 4, 4, 4, 4, 14], "2": [14, 17, 1, 2, 4, 8, 31], "3": [31, 2, 4, 2, 1, 17, 14],
	"4": [2, 6, 10, 18, 31, 2, 2], "5": [31, 16, 30, 1, 1, 17, 14], "6": [6, 8, 16, 30, 17, 17, 14], "7": [31, 1, 2, 4, 8, 8, 8],
	"8": [14, 17, 17, 14, 17, 17, 14], "9": [14, 17, 17, 15, 1, 2, 12], "B": [30, 17, 17, 30, 17, 17, 30], "E": [31, 16, 16, 30, 16, 16, 31],
	"G": [14, 17, 16, 23, 17, 17, 15], "L": [16, 16, 16, 16, 16, 16, 31], "S": [15, 16, 16, 14, 1, 1, 30], "T": [31, 4, 4, 4, 4, 4, 4],
	"+": [0, 4, 4, 31, 4, 4, 0], "-": [0, 0, 0, 31, 0, 0, 0],
}
const NARROW: Dictionary = {":": [0, 1, 1, 0, 1, 1, 0], ".": [0, 0, 0, 0, 0, 1, 1], " ": [0, 0, 0, 0, 0, 0, 0]}


func _glyph(ch: String, color: Color) -> Image:
	var key: String = ch + color.to_html()
	if _glyphs.has(key):
		return _glyphs[key]
	var thin: bool = not LETTERS.has(ch)
	var rows: Array = NARROW.get(ch, NARROW[" "]) if thin else LETTERS[ch]
	var cols: int = 1 if thin else 5
	var out: Image = Image.create_empty(cols * 2, 14, false, Image.FORMAT_RGB8)
	for y: int in 7:
		for x: int in cols:
			if int(rows[y]) >> (cols - 1 - x) & 1:
				out.fill_rect(Rect2i(x * 2, y * 2, 2, 2), color)
	_glyphs[key] = out
	return out
