extends Node
# The Zone race mod. Lives under the scene root for the whole session and does nothing until the map
# "the_racemod" has loaded; then it adds its Racing page, the track editor and the track itself to that level.
# It replaces no game file: it only adds nodes to the running scene and uses the game's own TrackHandler for
# timing, laps, sounds and the OSD.

const Game = preload("res://racemod/game.gd")
const UI = preload("res://racemod/ui.gd")
const Catalog = preload("res://racemod/catalog.gd")
const Tracks = preload("res://racemod/tracks.gd")
const Course = preload("res://racemod/course.gd")
const Overview = preload("res://racemod/overview.gd")
const RacePage = preload("res://racemod/race_page.gd")
const Editor = preload("res://racemod/editor.gd")
const Checkpoint = preload("res://racemod/checkpoint.gd")
const Ghost = preload("res://racemod/ghost.gd")
const Board = preload("res://racemod/board.gd")
const Hud = preload("res://racemod/hud.gd")
const Online = preload("res://racemod/online.gd")
const Flags = preload("res://racemod/flags.gd")
const Laps = preload("res://racemod/laps.gd")
const MapLoad = preload("res://racemod/map_load.gd")

const VERSION: String = "1.0.3"


# Stands in for a PackedScene in TrackHandler.GateTypes.
class CheckpointFactory extends RefCounted:
	func instantiate() -> Node3D:
		var node: Node3D = Node3D.new()
		node.set_script(Checkpoint)
		return node


# Stands in for the game's web API inside TrackHandler on this map: the times are kept on this PC, and a Ranked run on a
# track of the mod goes on to the game's server (online.gd).
class LocalApi extends RefCounted:
	var request_dump: Variant = null
	var owner_mod: Node

	func post_race_run(track_id: Variant, data: Variant, _callback: Variant = null) -> int:
		if not (data is Dictionary) or not is_instance_valid(owner_mod):
			return OK
		# Lap times and the race log read the run's last passes here (the handler clears them in the same call); a
		# run flown with a practice tool ("back to last gate") or a section is not a record.
		var assisted: bool = false
		if owner_mod.laps != null and is_instance_valid(owner_mod.laps):
			assisted = bool(owner_mod.laps.on_run_end(str(track_id), data))
		if str(track_id).ends_with(Laps.SECTION_SUFFIX):
			return OK
		if not assisted and owner_mod.online != null and is_instance_valid(owner_mod.online):
			owner_mod.online.send(str(track_id), data)
		if not bool(data.get("is_dnf", false)) and not assisted:
			var splits: Variant = data.get("gate_times_ms", [])
			owner_mod.race_finished(str(track_id), int(data.get("time_ms", 0)), (splits as Array).duplicate() if splits is Array else [])
		return OK


var catalog: RefCounted
var tracks: RefCounted
var course: Node3D
var ghost: Node3D
var board: Node3D
var hud: CanvasLayer
var flags: Node3D
var laps: Node
var online: Node
var overview: Control
var page: Control
var editor: Control

var zone_id: String = "large"
var track_id: String = ""

var _attached_to: int = 0
var _failed_for: int = 0
var _pause_menu: Control
var _native_page: Control
var _menu: Control
var _backdrop: Control
var _cutaway: Dictionary = {}
var _selected_by_zone: Dictionary = {}
var _placed_key: String = ""
var _view_on: bool = false
var _was_paused: bool = true
var _scan_at: int = 0
var _lock_key: String = ""
var _lock_ui: String = "?"
var _cam_drag: int = 0
var _loaded_library: bool = false
var _map_load: GLTFDocumentExtension
# The free air of the map for the menu camera (camera_nav.gd); read once.
var _nav: RefCounted


# Quitting mid-race gives the held wind / Aero v2 back first, so the game never saves them switched off.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		restore_fair_settings()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_map_load = MapLoad.new()
	GLTFDocument.register_gltf_document_extension(_map_load, true)
	Game.tidy_user_folder()
	print("[racemod] race mod %s ready; active on the custom map \"%s\"" % [VERSION, Game.MAP_NAME])


func _exit_tree() -> void:
	if _map_load != null:
		GLTFDocument.unregister_gltf_document_extension(_map_load)
		_map_load = null


func _process(_delta: float) -> void:
	var ingame: Node = Game.ingame()
	if ingame == null:
		if not is_instance_valid(MapLoad.gamestate):
			MapLoad.gamestate = Game.gamestate()
		if _attached_to != 0:
			_detach()
		_pin_map_card()
		return
	var id: int = ingame.get_instance_id()
	if _attached_to != id:
		if _attached_to != 0:
			_detach()
		if _failed_for == id or not Game.is_racemod_map():
			return
		if Game.map_node() == null or not Game.loading_done():
			return
		if not _attach():
			_failed_for = id
			return
		_attached_to = id
	_update()


# ---------------------------------------------------------------------------------------------------- title screen

const Nav = preload("res://racemod/camera_nav.gd")
const MAP_THUMB: String = "res://racemod/map_thumb.jpg"
var _pin_at: int = 0
var _thumb: Texture2D


# In the game's offline map list the mod's map is one folder among many, far down an alphabetical list. Put its
# card first and give it a picture and a description, so it can be found. The list rebuilds itself now and then,
# hence the repeat.
func _pin_map_card() -> void:
	var now: int = Time.get_ticks_msec()
	if now < _pin_at:
		return
	_pin_at = now + 400
	var scene: Node = get_tree().current_scene
	if scene == null:
		return
	var container: Node = scene.find_child("MapContainer", true, false)
	if container == null:
		return
	for card: Node in container.get_children():
		var map: Variant = card.get("_custom_map")
		if not (map is Dictionary) or not Game.is_racemod_folder(str(map.get("name"))) or str(map.get("map_id")) != Game.CUSTOM_MAP_ID:
			continue
		if card.get_index() != 0:
			container.move_child(card, 0)
		if card.has_meta("zr_dressed"):
			return
		card.set_meta("zr_dressed", true)
		var description: Label = card.get_node_or_null("%Description") as Label
		if description != null:
			description.text = "Race Mod: Ver %s" % VERSION
		var thumb: TextureRect = card.get_node_or_null("%Thumbnail") as TextureRect
		if thumb != null:
			if _thumb == null:
				_thumb = _load_thumb()
			if _thumb != null:
				thumb.texture = _thumb
				var over: CanvasItem = card.get_node_or_null("%ThumbnailText") as CanvasItem
				if over != null:
					over.visible = false
		return


func _load_thumb() -> Texture2D:
	if ResourceLoader.exists(MAP_THUMB):
		var res: Variant = load(MAP_THUMB)
		if res is Texture2D:
			return res
	if FileAccess.file_exists(MAP_THUMB):
		var image: Image = Image.new()
		if image.load_jpg_from_buffer(FileAccess.get_file_as_bytes(MAP_THUMB)) == OK:
			return ImageTexture.create_from_image(image)
	return null


# ---------------------------------------------------------------------------------------------------- attach

func _attach() -> bool:
	if not _loaded_library:
		catalog = Catalog.new()
		if not catalog.load_catalog():
			return false
		_loaded_library = true
	tracks = Tracks.new()
	if not tracks.setup(catalog):
		return false
	_pause_menu = Game.pause_menu()
	var handler: Node = Game.track_handler()
	var map: Node3D = Game.map_node()
	if _pause_menu == null or handler == null or map == null:
		return false
	_native_page = _pause_menu.get_node_or_null("%Racing") as Control
	_menu = _pause_menu.get_node_or_null("Menu") as Control
	_backdrop = _pause_menu.get_node_or_null("Backdrop") as Control
	if _native_page == null or _menu == null:
		push_warning("[racemod] the pause menu changed; the race mod is not attached")
		return false

	# Racing through the game's own TrackHandler: our checkpoint as a gate type, and times kept locally.
	var gate_types: Variant = handler.get("GateTypes")
	if not (gate_types is Dictionary):
		push_warning("[racemod] TrackHandler.GateTypes is missing; the race mod is not attached")
		return false
	gate_types[Course.CHECKPOINT_TYPE] = CheckpointFactory.new()
	var game_api: Variant = handler.get("api")
	var api: LocalApi = LocalApi.new()
	api.owner_mod = self
	handler.set("api", api)

	# The level side.
	course = Course.new()
	course.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF       # a piece dragged in the builder stays under the pointer
	course.setup(catalog, tracks)
	tracks.game_fields = Callable(course, "game_fields")
	map.add_child(course)
	ghost = Ghost.new()
	ghost.setup(self)
	ghost.enabled = bool(tracks.prefs.get("ghost", true))
	map.add_child(ghost)
	online = Online.new()
	online.setup(self, game_api if game_api is Object else null)
	map.add_child(online)
	board = Board.new()
	board.setup(self)
	map.add_child(board)
	course.board_body = board.body_rid()
	hud = Hud.new()
	hud.setup(self)
	map.add_child(hud)
	flags = Flags.new()
	flags.setup(self)
	map.add_child(flags)
	laps = Laps.new()
	laps.setup(self)
	map.add_child(laps)
	_find_cutaways(map)
	_add_lights(map)
	_apply_detail(Game.ingame().get_node_or_null("%SubViewport") as SubViewport)

	# The menu side. The view goes behind the menu, the pages in front of it and behind the prompt.
	if _nav == null:
		var nav: RefCounted = Nav.new()
		if nav.open():
			_nav = nav
		else:
			push_warning("[racemod] no camera map in the pack: the menu camera glides straight")
	overview = Overview.new()
	overview.nav = _nav
	_pause_menu.add_child(overview)
	_pause_menu.move_child(overview, 0)
	_apply_detail(overview.viewport)
	page = RacePage.new()
	editor = Editor.new()
	var prompt: Node = _pause_menu.get_node_or_null("%Prompt")
	for control: Control in [page, editor]:
		_pause_menu.add_child(control)
		if prompt != null:
			_pause_menu.move_child(control, prompt.get_index())
	page.build(self)
	editor.build(self)
	page.visible = false

	# The game's own Racing page stays (its nav button opens ours) but shows nothing.
	_native_page.set("has_races", true)
	_native_page.modulate = Color(1, 1, 1, 0)
	_mute(_native_page)
	# Its list asks the game's server for this map's tracks every time it is shown; there are none to fetch.
	var native_list: Control = _native_page.get_node_or_null("%TrackList") as Control
	if native_list != null:
		native_list.visible = false
	var fly: Node = _pause_menu.get_node_or_null("%Fly")
	if fly != null:
		(fly as BaseButton).pressed.connect(_fly_pressed)
	var drone_page: Node = _pause_menu.get_node_or_null("%DronePage")
	if drone_page != null and drone_page.has_signal("fly_pressed"):
		drone_page.connect("fly_pressed", _fly_pressed)

	_apply_sky(str(SKIES[randi() % SKIES.size()][0]))
	zone_id = str(tracks.prefs.get("zone", "large"))
	if not tracks.zones.has(zone_id):
		zone_id = tracks.zones.keys()[0]
	_select_default_track()
	page.refresh()
	frame_zone(true)
	_placed_key = ""
	_place_player()
	print("[racemod] attached: %d gates in the catalogue, zones %s" % [catalog.order.size(), str(tracks.zones.keys())])
	return true


func _detach() -> void:
	# The nodes we added belong to the scene that is gone (or going): just forget them.
	_attached_to = 0
	restore_fair_settings()
	course = null
	ghost = null
	board = null
	hud = null
	laps = null
	online = null
	overview = null
	page = null
	editor = null
	_pause_menu = null
	_native_page = null
	_menu = null
	_backdrop = null
	_cutaway.clear()
	_view_on = false
	_cam_drag = 0
	_lock_key = ""
	_lock_ui = "?"


static func _mute(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		(node as Control).focus_mode = Control.FOCUS_NONE
	for child: Node in node.get_children():
		_mute(child)


func _find_cutaways(map: Node) -> void:
	_cutaway.clear()
	var all: Array = []
	_collect(map, all)
	for id: String in tracks.zones:
		var prefix: String = str(tracks.zones[id].get("cutaway", ""))
		var nodes: Array = []
		if prefix != "":
			for node: Node in all:
				if node is Node3D and String(node.name).begins_with(prefix):
					nodes.append(node)
		_cutaway[id] = nodes


static func _collect(node: Node, out: Array) -> void:
	for child: Node in node.get_children():
		out.append(child)
		_collect(child, out)


# How many pixels of the picture a distance model (map_load.gd) may be off, by the game's texture quality; the pixels
# are those really drawn (render resolution).
const DETAIL_PX: Dictionary = {"100": 1.0, "50": 1.5, "25": 2.5, "12.5": 4.0}


func _apply_detail(view: SubViewport) -> void:
	var gs: Node = Game.gamestate()
	if view == null or gs == null:
		return
	var px: float = float(DETAIL_PX.get(str(gs.get("map_texture_quality")), 1.0)) / clampf(view.scaling_3d_scale, 0.25, 1.0)
	view.mesh_lod_threshold = maxf(view.mesh_lod_threshold, px)


func _add_lights(map: Node3D) -> void:
	# Rooms without daylight get the lights the map's zone file asks for.
	var holder: Node3D = Node3D.new()
	holder.name = "ZRLights"
	map.add_child(holder)
	for id: String in tracks.zones:
		var lights: Variant = tracks.zones[id].get("lights", [])
		if not (lights is Array):
			continue
		for spec: Variant in lights:
			if not (spec is Dictionary):
				continue
			var light: OmniLight3D = OmniLight3D.new()
			light.position = Game.vec3(spec.get("pos"))
			light.light_energy = float(spec.get("energy", 1.5))
			light.omni_range = float(spec.get("range", 6.0))
			var c: Variant = spec.get("color", [1, 1, 1])
			if c is Array and (c as Array).size() >= 3:
				light.light_color = Color(float(c[0]), float(c[1]), float(c[2]))
			light.shadow_enabled = false
			holder.add_child(light)


# ---------------------------------------------------------------------------------------------------- per frame

func _update() -> void:
	if _pause_menu == null or not is_instance_valid(_pause_menu) or not is_instance_valid(course):
		_detach()
		return
	var paused: bool = Game.is_paused()
	var editing: bool = editor.visible
	var on_page: bool = paused and not editing and _native_page.visible
	if page.visible != on_page:
		page.visible = on_page
		if on_page:
			page.refresh()
	var view: bool = paused and (on_page or editing)
	if view != _view_on:
		_view_on = view
		overview.set_active(view)
		if _backdrop != null:
			_backdrop.visible = not view
		course.set_pad_visible(view)
		_apply_cutaway()
		if view:
			frame_zone(false)
		else:
			_cam_drag = 0
	if _menu.visible == editing:
		_menu.visible = not editing
	if editing and not paused:
		# The editor only exists inside the pause menu.
		editor.close()

	# A track file dropped into the tracks folder shows up by itself.
	if on_page and Time.get_ticks_msec() >= _scan_at:
		_scan_at = Time.get_ticks_msec() + 1500
		if tracks.scan_user():
			_library_changed()
			if tracks.news != "":
				page.call("_show_toast", tracks.news, tracks.news_good)
	if on_page and not editing:
		_warm_up()
	# In the game's replay the line, the flags and the gate lights are replay.gd's, and the course may be another one.
	if laps != null and laps.in_replay():
		_was_paused = paused
		return
	_enforce_drone(paused)

	# Leaving the menu any way other than Fly (Escape, Resume) with another track selected: start there too.
	if not paused and _was_paused:
		var closing: Node = Game.track_handler()
		if closing != null and not bool(closing.call("has_track")):
			_place_player()
	_was_paused = paused

	# Racing line: only in a race (the stretch ahead), never on the menu's view of the level. The editor shows the
	# whole lap, because there it is the only picture of the order the gates are flown in.
	var handler: Node = Game.track_handler()
	var racing: bool = handler != null and bool(handler.call("has_track"))
	var line_on: bool = bool(tracks.prefs.get("line", true))
	var in_race: bool = racing and not view and line_on
	ghost.enabled = bool(tracks.prefs.get("ghost", true))
	# The racing line follows the player's switch in a race AND in the menu preview (owner 2026-12-17: "the raceline
	# toggle should disable the race line in preview"); the editor always shows it.
	course.set_line_visible(((view and (line_on or editing)) or in_race) and not course.track.is_empty())
	# Flags of the stretch being flown: pass panel, sound and HUD call (flags.gd).
	var flag_race: bool = racing and race_id(str(handler.call("loaded_track_id"))) == shown_id()
	var flag_next: Variant = handler.get("_next_gate_idx") if flag_race else null
	var course_next: int = laps.course_next(int(flag_next)) if flag_next != null and laps != null and laps.section_active() else (int(flag_next) if flag_next != null else 0)
	flags.update_race(flag_race, course_next, flag_race and bool(handler.call("race_running")))
	if view or not racing:
		course.guide.set_preview(true)
	else:
		course.guide.set_preview(false)
		var next_gate: Variant = handler.get("_next_gate_idx")
		var started: bool = bool(handler.call("race_running"))
		var drone: Node3D = Game.player()
		var at: int = int(next_gate) if next_gate != null else 0
		if laps != null and laps.section_active():
			at = laps.course_next(at)
		_watch_teleports(drone)
		course.guide.set_progress(at, started, drone.global_position if drone != null else null)


# Line QA r4: the game's drone emits "teleported" on every respawn (G back to the gate via laps.gd, R, a crash reset,
# T flip-over): the race view's tracker then finds the drone afresh in its stretch (guide.reset_follow).
var _teleport_player: Node = null


func _watch_teleports(drone: Node) -> void:
	if drone == _teleport_player or drone == null or not drone.has_signal("teleported"):
		return
	_teleport_player = drone
	var cb: Callable = Callable(self, "_on_drone_teleported")
	if not drone.is_connected("teleported", cb):
		drone.connect("teleported", cb)


func _on_drone_teleported() -> void:
	if course != null and is_instance_valid(course) and course.guide != null:
		course.guide.reset_follow()
	# Line QA r4 2026-12-22: no gate counts off the respawn itself (checkpoint.on_teleported).
	if is_inside_tree():
		get_tree().call_group("zr_checkpoint", "on_teleported")


func _apply_cutaway() -> void:
	var hidden: Array[RID] = []
	for id: String in _cutaway:
		var hide: bool = _view_on and id == zone_id
		for node: Variant in _cutaway[id]:
			if is_instance_valid(node):
				(node as Node3D).visible = not hide
				if hide:
					for body: Node in (node as Node).find_children("*", "StaticBody3D", true, false):
						hidden.append((body as StaticBody3D).get_rid())
	if course != null:
		course.hidden_bodies = hidden


# ---------------------------------------------------------------------------------------------------- selection

# Flies the menu camera to the shown track: to the track maker's own shot, or to a free spot all of the track is seen from.
func frame_zone(instant: bool) -> void:
	var zone: Dictionary = tracks.zone(zone_id)
	var cam: Dictionary = zone.get("camera", {})
	var lo: Vector3 = tracks.zone_min(zone_id)
	var hi: Vector3 = tracks.zone_max(zone_id)
	var span: float = maxf(hi.x - lo.x, hi.z - lo.z)
	var margin: Vector3 = Vector3(span * 0.25, 0.0, span * 0.25)
	var ground: float = tracks.zone_ground(zone_id)
	var roofed: bool = is_finite(tracks.zone_ceiling(zone_id))
	var editing: bool = editor != null and editor.visible
	overview.solid = not editing
	overview.room_box = AABB(lo, hi - lo) if roofed else AABB()
	if zone.has("roof"):
		# A canopy high over an open court: only the builder's flat views leave it out.
		overview.room_box = AABB(lo, Vector3(hi.x - lo.x, float(zone["roof"]) - lo.y, hi.z - lo.z))
	overview.pieces = _piece_boxes()
	if editing:
		# Gates may go anywhere on the map: so may the editor's camera.
		var mlo: Vector3 = tracks.map_min()
		var mhi: Vector3 = tracks.map_max()
		overview.set_limits(Vector3(mlo.x, minf(lo.y, mlo.y), mlo.z), Vector3(mhi.x, lo.y + 30.0, mhi.z), 0.4, maxf(span * 2.2 + 4.0, 260.0))
	else:
		overview.set_limits(lo - margin, Vector3(hi.x, ground + (minf(hi.y, ground + 30.0) - ground) * 0.5, hi.z) + margin, maxf(span * 0.03, 0.4), span * 2.2 + 4.0)
	# The track maker's own preview shot, in the menu.
	var shot: Variant = course.track.get("preview")
	if shot is Dictionary and not editing:
		var sp: Vector3 = Game.vec3(shot.get("pos"))
		var sl: Vector3 = Game.vec3(shot.get("look"))
		overview.set_limits(Vector3(minf(lo.x, sl.x), minf(lo.y, sl.y), minf(lo.z, sl.z)) - margin, Vector3(maxf(hi.x, sl.x), maxf(hi.y, sl.y + 5.0), maxf(hi.z, sl.z)) + margin, 0.3, maxf(span * 2.2 + 4.0, sp.distance_to(sl) * 1.5))
		overview.fly_to(sp, sl, float(shot.get("fov", 55.0)), instant)
		return
	var pos: Vector3 = Game.vec3(cam.get("pos"), tracks.zone_center(zone_id) + Vector3(span * 0.4, span * 0.6, span * 0.8))
	var look: Vector3 = Game.vec3(cam.get("look_at"), tracks.zone_center(zone_id))
	var fov: float = 55.0
	var points: PackedVector3Array = _frame_points(editing)
	var view: Dictionary = {}
	if _nav != null:
		var side: Vector3 = pos - look
		var wide: float = overview.size.x / maxf(overview.size.y, 1.0) if overview.size.x > 0.0 else 16.0 / 9.0
		var hint: float = clampf(tracks.class_grid(tracks.class_of(course.track), false), 0.3, 3.0)
		view = _nav.best_view(points, _frame_faces(), ground, atan2(side.x, side.z), fov, wide, VIEW_EDITOR if editing else VIEW_PAGE, 2.0 + hint * 3.0, roofed, _sun())
	if view.is_empty():
		# No camera map (or no free spot at all): the place's own angle, as close as the track allows.
		var box: AABB = AABB(points[0], Vector3.ZERO)
		for p: Vector3 in points:
			box = box.expand(p)
		var away: Vector3 = (pos - look).normalized()
		look = Vector3(box.get_center().x, ground, box.get_center().z)
		pos = look + away * maxf(box.size.length() * 0.5, 4.0) / tan(deg_to_rad(fov) * 0.5)
	else:
		pos = view["pos"]
		look = view["look"]
		fov = float(view["fov"])
	overview.fly_to(pos, look, fov, instant)


# The part of the picture (-1..1 to the right and up) a track is fitted into: between the game's side bar, the panels at the
# right and the bar at the bottom. In the builder the same room on both sides.
const VIEW_PAGE: Rect2 = Rect2(-0.68, -0.70, 1.15, 1.52)
const VIEW_EDITOR: Rect2 = Rect2(-0.62, -0.72, 1.24, 1.50)


# The openings of the race order, each once: [middle, normal, half its size].
func _frame_faces() -> Array:
	var out: Array = []
	var known: Dictionary = {}
	for f: Dictionary in course.checkpoints():
		var key: Vector3 = (f["pos"] as Vector3).snapped(Vector3.ONE * 0.05)
		if not known.has(key):
			known[key] = true
			out.append([f["pos"], f["dir"], (f["size"] as Vector2).length() * 0.35])
	return out


# Where the sunlight comes from.
func _sun() -> Vector3:
	var map: Node3D = Game.map_node()
	var light: DirectionalLight3D = map.get_node_or_null("Environment/DirectionalLight3D") as DirectionalLight3D if map != null else null
	return light.global_transform.basis.z if light != null else Vector3.ZERO


# What has to be in the picture: the corners of the track's pieces and its start pad; round the pad alone (or the middle of
# the place) while there is no track yet.
func _frame_points(editing: bool) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	for item: Variant in course.track.get("items", []):
		var box: AABB = catalog.aabb(str((item as Dictionary).get("gate")))
		var xf: Transform3D = Course.item_transform(item)
		for i: int in 8:
			out.append(xf * box.get_endpoint(i))
	var pad: Vector3 = course.spawn_transform().origin if not course.track.is_empty() else tracks.zone_center(zone_id)
	if out.is_empty():
		var h: Vector2 = tracks.zone_half(zone_id)
		var r: float = minf(maxf(h.x, h.y), tracks.class_grid(tracks.class_of(course.track), false) * 6.0) if editing else maxf(h.x, h.y)
		for side: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			out.append(pad + Vector3(side.x * r, 0, side.y * r).rotated(Vector3.UP, tracks.zone_yaw(zone_id)))
	# The ring of the start pad too.
	var ring: float = clampf(tracks.class_grid(tracks.class_of(course.track), false) * 1.2, 0.2, 1.2)
	for side: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		out.append(pad + side * ring)
	return out


# The pieces of the shown track as boxes: the camera flies round them.
func _piece_boxes() -> Array:
	var out: Array = []
	for item: Variant in course.track.get("items", []):
		out.append([Course.item_transform(item), catalog.aabb(str((item as Dictionary).get("gate")))])
	return out


func select_zone(id: String) -> void:
	if not tracks.zones.has(id):
		return
	zone_id = id
	tracks.prefs["zone"] = id
	tracks.save_prefs()
	_select_default_track()
	_apply_cutaway()
	frame_zone(false)
	page.refresh()


func _select_default_track() -> void:
	var list: Array = tracks.tracks_for(zone_id)
	var wanted: String = picked_on(zone_id)
	var found: Dictionary = {}
	for t: Dictionary in list:
		if str(t.get("id")) == wanted:
			found = t
	if found.is_empty() and not list.is_empty():
		found = list[0]
	_show(found)


func select_track(id: String) -> void:
	var t: Dictionary = tracks.get_track(id)
	if t.is_empty():
		return
	if str(t.get("zone")) != zone_id:
		zone_id = str(t.get("zone"))
		_apply_cutaway()
	_show(t)
	frame_zone(false)
	page.refresh_selection()


func _show(t: Dictionary) -> void:
	# Changing the track ends a race in progress on the old one.
	var handler: Node = Game.track_handler()
	if handler != null and bool(handler.call("has_track")) and race_id(str(handler.call("loaded_track_id"))) != str(tracks.label_of(t).get("id", "")):
		handler.call("clear_current_track")
	track_id = str(t.get("id", ""))
	_selected_by_zone[zone_id] = track_id
	if track_id != "":
		tracks.prefs["track_" + zone_id] = track_id
		tracks.save_prefs()
	course.set_cones_visible(bool(tracks.prefs.get("cones", true)))
	if t.is_empty():
		course.clear()
	else:
		course.show_track(tracks.raced(t, catalog))
	ghost.set_track(shown_id())
	_place_board()
	# The active track's start pad is the respawn point from now on, whichever way the menu is left.
	Game.set_respawn(_spawn())


func set_pref(key: String, value: Variant) -> void:
	tracks.prefs[key] = value
	tracks.save_prefs()
	if key == "cones":
		course.set_cones_visible(bool(value))
	elif key == "ghost":
		ghost.enabled = bool(value)
	elif key == "mirror":
		# The mirrored track is a track of its own for times and ghost; the race in progress ends.
		var handler: Node = Game.track_handler()
		if handler != null and bool(handler.call("has_track")):
			handler.call("clear_current_track")
		var t: Dictionary = tracks.get_track(track_id)
		if not t.is_empty():
			_show(t)
			_placed_key = ""
		page.refresh()
	elif key == "race_laps":
		# Another number of laps is a race of its own too, on the same course: nothing is built again.
		var handler3: Node = Game.track_handler()
		if handler3 != null and bool(handler3.call("has_track")):
			handler3.call("clear_current_track")
		var base: Dictionary = tracks.get_track(track_id)
		if not base.is_empty() and not course.track.is_empty():
			tracks.set_laps(course.track, tracks.laps_now(base))
			ghost.set_track(shown_id())
			_place_board()
		page.refresh_laps()
	elif key == "leaderboards":
		# Ranked changes the drone and whether times count: a run in progress ends, so no time flown with another drone
		# can be saved as a ranked one.
		var handler2: Node = Game.track_handler()
		if handler2 != null and bool(handler2.call("has_track")) and not course.track.is_empty():
			handler2.call("clear_current_track")
		page.refresh()


# ---------------------------------------------------------------------------------------------------- sky

# The game's own HDR skies (those its baked maps use), instead of the plain cloud picture unbaked maps get.
# One of these is picked at random each time the map loads (the owner's choice of three; no way to pick one).
const SKIES: Array = [["cloudy_sunny", "Cloudy"], ["sunny", "Sunny"], ["industrial_sunset", "Dusk"]]
const DEFAULT_SKY: String = "cloudy_sunny"
const SKY_MEAN: float = 0.55
var _sky_cache: Dictionary = {}


static func sky_label(id: String) -> String:
	for entry: Array in SKIES:
		if str(entry[0]) == id:
			return str(entry[1])
	return id


func next_sky(id: String) -> String:
	for i: int in SKIES.size():
		if str(SKIES[i][0]) == id:
			return str(SKIES[(i + 1) % SKIES.size()][0])
	return DEFAULT_SKY


func _apply_sky(id: String) -> void:
	var map: Node3D = Game.map_node()
	var we: WorldEnvironment = map.get_node_or_null("Environment/WorldEnvironment") as WorldEnvironment if map != null else null
	if we == null or we.environment == null:
		return
	var path: String = "res://materials2_compiled/skybox/%s_4k.hdr" % id
	if not ResourceLoader.exists(path):
		push_warning("[racemod] sky missing: " + path)
		return
	var tex: Texture2D = load(path) as Texture2D
	if tex == null:
		return
	var env: Environment = we.environment
	var mat: PanoramaSkyMaterial = PanoramaSkyMaterial.new()
	mat.panorama = tex
	if env.sky == null:
		env.sky = Sky.new()
	env.sky.sky_material = mat
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.sky_rotation = Vector3.ZERO
	# The sun: light from where the sky's sun is, in its colour, as bright as that sky's sun is.
	var sun: Variant = _sky_sun(id, tex)
	var light: DirectionalLight3D = map.get_node_or_null("Environment/DirectionalLight3D") as DirectionalLight3D
	if light != null and sun is Dictionary:
		var dir: Vector3 = sun["dir"]
		light.global_transform = Transform3D(Basis.looking_at(-dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD), light.global_position)
		var c: Color = sun["color"]
		var top: float = maxf(c.r, maxf(c.g, c.b))
		light.light_color = Color(c.r / top, c.g / top, c.b / top) if top > 0.0 else Color(1, 1, 1)
		light.light_energy = clampf(0.35 + sun["elevation"] * 1.6, 0.35, 1.3)
	if sun is Dictionary:
		# Every sky at one brightness on screen: its own average light level scaled to the same mean, and the light
		# it throws on the ground (ambient) a little under that, so the field keeps its shading.
		var energy: float = clampf(SKY_MEAN / maxf(float(sun["mean"]), 0.01), 0.12, 1.2)
		env.background_energy_multiplier = energy
		env.ambient_light_energy = energy * 0.55


# Brightest spot of the panorama (on a small copy): its direction and colour. Null when the texture can't be read.
func _sky_sun(id: String, tex: Texture2D) -> Variant:
	if _sky_cache.has(id):
		return _sky_cache[id]
	var img: Image = tex.get_image()
	if img == null:
		return null
	if img.is_compressed() and img.decompress() != OK:
		return null
	img.resize(256, 128, Image.INTERPOLATE_BILINEAR)
	var best: float = -1.0
	var at: Vector2i = Vector2i.ZERO
	var total: float = 0.0
	# Upper half only: the sun is in the sky.
	for y: int in 64:
		for x: int in 256:
			var c: Color = img.get_pixel(x, y)
			var lum: float = c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
			total += minf(lum, 8.0)
			if lum > best:
				best = lum
				at = Vector2i(x, y)
	var mean: float = total / (256.0 * 64.0)
	var u: float = (float(at.x) + 0.5) / 256.0
	var v: float = (float(at.y) + 0.5) / 128.0
	var phi: float = (u - 0.5) * TAU
	var theta: float = v * PI
	var dir: Vector3 = Vector3(-sin(phi) * sin(theta), cos(theta), cos(phi) * sin(theta)).normalized()
	var result: Dictionary = {"dir": dir, "color": img.get_pixel(at.x, at.y), "elevation": maxf(dir.y, 0.0), "mean": mean}
	_sky_cache[id] = result
	return result


# The id the shown track's times and ghost are kept under (a mirrored track and another number of laps have their own).
# The track a loaded race belongs to (a practice section flies "<id>#section").
static func race_id(loaded: String) -> String:
	return loaded.trim_suffix(Laps.SECTION_SUFFIX)


func shown_id() -> String:
	return str(course.track.get("id", "")) if course != null else ""


# Every court has its scoreboard, where the map's zone file says; this one is in use now.
func _place_board() -> void:
	board.use(zone_id)


# The track last picked on a court.
func picked_on(zone: String) -> String:
	return str(_selected_by_zone.get(zone, tracks.prefs.get("track_" + zone, "")))


# Something the mod put up on the map for good: the menu camera goes round it.
func keep_clear(boxes: Array) -> void:
	if _nav != null:
		_nav.keep_clear(boxes)


# ---------------------------------------------------------------------------------------------------- flying

func _spawn() -> Transform3D:
	if course.track.is_empty():
		return tracks.zone_spawn(zone_id)
	return course.spawn_transform()


# Moves the drone to the active track's start pad, once per change of track. After that the respawn point is the
# player's again (S saves a spot of their own) until another track is selected.
func _place_player() -> void:
	var key: String = zone_id + "|" + track_id + "|" + JSON.stringify(course.track.get("spawn", {}))
	if key == _placed_key:
		return
	_placed_key = key
	Game.set_respawn(_spawn())
	Game.respawn_player()


# The editor moved or turned the start pad (owner 2026-12-17: "it should also affect the drone rotation"): the drone
# goes onto the pad, facing the way it now points, and starts there.
func pad_changed() -> void:
	_place_player()


# "Fly" in the side bar and on the Drone page: free flight, started from the selected track's start pad when the
# selection changed since the last flight.
func _fly_pressed() -> void:
	if _attached_to == 0:
		return
	var handler: Node = Game.track_handler()
	if handler != null and bool(handler.call("has_track")):
		return
	_place_player()


func start_race() -> void:
	test_run = {}
	if not course.can_race():
		return
	var handler: Node = Game.track_handler()
	if handler == null:
		return
	Game.set_respawn(_spawn())
	_placed_key = zone_id + "|" + track_id + "|" + JSON.stringify(course.track.get("spawn", {}))
	var race: Dictionary = course.dynamic_track()
	online.dress(race, course.track)
	handler.call("load_dynamic_track", race)
	ghost.prepare(str(tracks.drone_of(course.track).get("vehicle", "")) if tracks.race_locked(course.track) else Game.vehicle_id())
	Game.set_paused(false)


# ---- test flights out of the builder ("Fly from here", "Save and race"; owner 2026-12-25: "there should also be a
# button prompt for how to exit fly from here"): B, or the button on the Racing page, goes back to the builder as it was.
var test_run: Dictionary = {}      # {track, view, selected, tool}; ends with the race that was started


func begin_test(back: Dictionary) -> void:
	test_run = back.duplicate()
	test_run["track"] = track_id


func testing() -> bool:
	if test_run.is_empty() or course == null or str(test_run.get("track", "")) != track_id or track_id == "":
		return false
	var handler: Node = Game.track_handler()
	return handler != null and bool(handler.call("has_track")) and race_id(str(handler.call("loaded_track_id"))) == shown_id()


func back_to_builder() -> void:
	if not testing():
		return
	var back: Dictionary = test_run
	test_run = {}
	Game.set_paused(true)
	if _pause_menu.has_method("open_page"):
		_pause_menu.call("open_page", "Racing")
	open_editor(false, str(back["track"]), "", "", true)
	# The menu's view is switched on now (it frames the whole track), then put back where it was.
	_update()
	editor.come_back(back)


func race_finished(id: String, time_ms: int, splits: Array = []) -> void:
	if time_ms <= 0:
		return
	var laps: int = tracks.laps_of(id)
	# Practice (leaderboards off, and every own or edited track) keeps no times or ghost.
	if not tracks.ranked(tracks.get_track(tracks.base_id(id))):
		_page_changed()
		return
	ghost.run_finished(id, time_ms, tracks.best_ms(id))
	tracks.add_record(id, time_ms, laps, splits)
	# A respawn loads the race again from this record: the next finish is measured against the time just flown.
	var handler: Node = Game.track_handler()
	var race: Variant = handler.get("_dynamic_track") if handler != null else null
	if race is Dictionary and str(race.get("id", "")) == id:
		var pb: Variant = race.get("personal_best")
		if not (pb is Dictionary) or time_ms < int(pb.get("time_ms", 0)):
			race["personal_best"] = {"time_ms": time_ms}
	_page_changed()


# The times a board shows: the game's online leaderboard of a shipped track, or the ones kept on this PC without a connection.
func board_records(track: Dictionary) -> Array:
	var rows: Variant = online.rows(track) if online != null else null
	return rows if rows is Array else tracks.records(str(track.get("id", "")))


# The pilot's best time on a track as it is raced now (mirrored, 1 or 3 laps), here or online; 0 for none.
func best_of(shipped: Dictionary) -> int:
	var track: Dictionary = tracks.label_of(shipped)
	var here: int = tracks.best_ms(str(track.get("id", "")))
	var there: int = online.best_ms(track) if online != null else 0
	return mini(here, there) if here > 0 and there > 0 else maxi(here, there)


func own_record(rec: Dictionary) -> bool:
	return bool(rec["own"]) if rec.has("own") else str(rec.get("pilot", "")) == Game.pilot_name()


# New rows from the game's server.
func online_changed() -> void:
	if board != null and is_instance_valid(board):
		board.look_over()
	if page != null and is_instance_valid(page) and page.is_visible_in_tree():
		page.online_changed()


# The menu page builds itself anew whenever it opens; in flight nobody sees it, and its rows cost a visible hitch at the
# finish line.
func _page_changed() -> void:
	if page != null and is_instance_valid(page) and page.is_visible_in_tree():
		page.refresh.call_deferred()


# ---------------------------------------------------------------------------------------------------- editor

# new_track: an empty track. Otherwise the track `id` (default: the selected one) is edited as a copy named
# "<name>_Edit" (owner 2026-12-17), so the original, its times and ghost stay as they are.
func open_editor(new_track: bool, id: String = "", place: String = "", cls: String = "", in_place: bool = false) -> void:
	test_run = {}
	var handler: Node = Game.track_handler()
	if handler != null and bool(handler.call("has_track")):
		handler.call("clear_current_track")
	var t: Dictionary
	var source: Dictionary = tracks.get_track(id if id != "" else track_id)
	if new_track and place != "" and tracks.zones.has(place):
		zone_id = place
	if new_track or source.is_empty():
		t = tracks.new_track(zone_id, cls)
	elif in_place and not bool(source.get("builtin", false)):
		# The player's own track edited as it is (owner 2026-12-21: editing always forked a copy).
		t = source.duplicate(true)
		if str(source.get("id")) != track_id:
			select_track(str(source.get("id")))
	else:
		t = tracks.edit_copy(source)
		if str(source.get("id")) != track_id:
			select_track(str(source.get("id")))
	editor.open(t)
	frame_zone(false)


# An unsaved track the editor kept (editor.gd autosave) opened again as it was.
func open_draft(path: String = "") -> void:
	var t: Dictionary = editor.draft_track(path)
	if t.is_empty():
		return
	# Opened in its own place (the Racing page may be showing another one).
	var z: String = str(t.get("zone", zone_id))
	if z != zone_id and tracks.zones.has(z):
		zone_id = z
		_apply_cutaway()
	var handler: Node = Game.track_handler()
	if handler != null and bool(handler.call("has_track")):
		handler.call("clear_current_track")
	editor.open(t)
	editor.call("_mark_dirty")
	editor.call("_set_status", "Restored the unsaved changes")
	frame_zone(false)


func close_editor(saved_id: String, race: bool) -> void:
	editor.close()
	overview.set_ortho(false)
	var keep: String = saved_id if saved_id != "" else track_id
	var t: Dictionary = tracks.get_track(keep)
	if t.is_empty():
		_select_default_track()
	else:
		# The track may now stand in another place than when the editor opened (tracks have no size).
		select_track(keep)
	frame_zone(false)
	page.refresh()
	if race:
		start_race()


func ask_delete_selected() -> void:
	var t: Dictionary = tracks.get_track(track_id)
	if t.is_empty() or bool(t.get("builtin", false)):
		return
	var remove: Callable = func() -> void:
		tracks.delete_user_track(track_id)
		tracks.clear_records(track_id)
		_selected_by_zone.erase(zone_id)
		_select_default_track()
		page.refresh()
	var prompt: Node = _pause_menu.get_node_or_null("%Prompt")
	if prompt == null:
		remove.call()
		return
	prompt.call("ask", {
		"title": "Delete track", "text": "Delete \"%s\" and its times? This cannot be undone." % str(t.get("name", "Track")),
		"stay": "Keep it", "choices": [{"text": "Delete", "primary": true, "do": remove}],
	}, func() -> void: pass)


# ---------------------------------------------------------------------------------------------------- library

# While the menu's camera rests: the next track in the list, on the side the player is going, then the one behind is got
# ready, one small part a picture.
var _way: int = 1
var _warm_for: String = ""
var _warm_ids: Array = []
var _warm_from: int = 0


func _warm_up() -> void:
	if overview == null or overview.is_flying():
		_warm_from = Time.get_ticks_msec() + 120
		return
	if Time.get_ticks_msec() < _warm_from:
		return
	var mirrored: bool = bool(tracks.prefs.get("mirror", false))
	var stamp: String = "%s|%s|%d" % [track_id, str(mirrored), _way]
	if stamp != _warm_for:
		_warm_for = stamp
		_warm_ids = []
		var all: Array = page.step_pool()
		for i: int in all.size():
			if str(all[i].get("id")) != track_id:
				continue
			for by: int in [_way, -_way]:
				for item: Variant in (all[posmod(i + by, all.size())] as Dictionary).get("items", []):
					var id: String = str((item as Dictionary).get("gate"))
					if not _warm_ids.has(id):
						_warm_ids.append(id)
	if not _warm_ids.is_empty() and catalog.warm(str(_warm_ids[0]), mirrored):
		_warm_ids.pop_front()


# The next (+1) or previous (-1) track: through the series the drawer is sorted by, else through every track.
func step_track(by: int) -> void:
	var all: Array = page.step_pool()
	if all.is_empty():
		return
	var at: int = -1
	for i: int in all.size():
		if str(all[i].get("id")) == track_id:
			at = i
	var next: Dictionary = all[posmod(at + by, all.size())] if at >= 0 else all[0]
	select_track(str(next.get("id")))
	_way = by


func _library_changed() -> void:
	var current: Dictionary = tracks.get_track(track_id)
	if current.is_empty():
		_select_default_track()
	else:
		_show(current)
	frame_zone(false)
	page.refresh()


# The file of the player's own track, shown in My Tracks: the one to send. (A track saved by an earlier version gets what the
# game without the mod needs first.)
func export_selected() -> void:
	var t: Dictionary = tracks.get_track(track_id)
	if t.is_empty() or bool(t.get("builtin", false)):
		return
	if not tracks.save_user_track(t.duplicate(true)):
		page.show_status("Could not write the track's file")
		return
	show_file(track_id)


func show_file(id: String) -> void:
	var path: String = str(tracks.get_track(id).get("_file", ""))
	if path != "":
		OS.shell_show_in_file_manager(ProjectSettings.globalize_path(path))


# A track as the file that runs in both games, anywhere (the tools' way to the tracks for the game without the mod).
func export_track(t: Dictionary, to: String) -> bool:
	return Game.write_json(to, tracks.file_of(t))


func open_tracks_folder() -> void:
	DirAccess.make_dir_recursive_absolute(tracks.USER_DIR)
	OS.shell_open(tracks.tracks_folder())


# ---------------------------------------------------------------------------------------------------- drone lock

# A track fixes its drone: which one, and its flight values (set once, in the editor, when the track is made).
# Owner 2026-12-16: the player picks any drone and flies freely; only while a race is flown is the drone the
# track's and the choice locked. Leaving the race (Fly) gives the player's own drone back.
# The player's own saved tuning is never written: the values are put on the live drone only.
var _own_vehicle: String = ""


var _drone_stamp: Array = []


func _enforce_drone(paused: bool) -> void:
	var p: Node3D = Game.player()
	if p == null:
		return
	var handler: Node = Game.track_handler()
	var racing: bool = handler != null and bool(handler.call("has_track")) and not course.track.is_empty() 			and race_id(str(handler.call("loaded_track_id"))) == shown_id()
	# In flight nothing changes from one frame to the next: the drone still carries this track's lock (or none), so the
	# values are not worked out again.
	var stamp: Array = [racing, course.track.get("id"), course.guide.get("builds"), tracks.leaderboards_on(), Game.vehicle_id()]
	if not paused and stamp == _drone_stamp:
		var now: Variant = p.get("_SETTINGS")
		if now is Dictionary and str((now as Dictionary).get("zr_lock", "")) == _lock_key:
			_hold_fair_settings(true, p)
			return
	_drone_stamp = stamp
	var drone: Dictionary = tracks.drone_of(course.track) if racing else {}
	var id: String = str(drone.get("vehicle", ""))
	# Practice: nothing is locked or held, on any track (owner 2026-12-25).
	if racing and not tracks.race_locked(course.track):
		drone = {}
		id = ""
	var physics_open: bool = false
	var physics_page: Control = _pause_menu.get_node_or_null("%Physics") as Control
	if physics_page != null:
		physics_open = physics_page.visible
	# The game's drone settings page shows its rows again every time it opens.
	var ui_key: String = id + ("|settings" if physics_open else "")
	if paused and ui_key != _lock_ui:
		_lock_ui = ui_key
		_lock_drone_menus(id, drone.get("specs", {}))
	# Wind and Aero v2 are off everywhere on the race map: races, open tracks, practice and free flight alike (owner
	# 2026-12-21: "leave wind and Aero v2 too in fact disable them for the race mod").
	_hold_fair_settings(true, p)
	if drone.is_empty():
		if _lock_key != "":
			_lock_key = ""
			if _own_vehicle != "" and _own_vehicle != Game.vehicle_id():
				Game.select_vehicle(_own_vehicle)
			elif p.get("_SETTINGS") != null:
				p.call("reload_vehicle")
			_own_vehicle = ""
		return
	if _lock_key == "" and _own_vehicle == "":
		_own_vehicle = Game.vehicle_id()
	Game.select_vehicle(id)
	var live: Variant = p.get("_SETTINGS")
	if not (live is Dictionary):
		return
	var specs: Dictionary = drone["specs"]
	var key: String = "%s|%s|%d" % [str(course.track.get("id")), id, specs.hash()]
	if str(live.get("zr_lock", "")) == key:
		return
	var values: Variant = live.get("adjustable_settings")
	if values is Dictionary:
		for spec: String in specs:
			values[spec] = specs[spec]
		values["weight"] = maxf(float(values.get("weight", 1.0)), 1.0)
		p.set("mass", float(values["weight"]) / 1000.0)
	live["zr_lock"] = key
	_lock_key = key
	# The native flight model (Aero v2) keeps its own copy of the drone.
	var settings: Node = Game.settings()
	var native: Variant = p.get("_native")
	if settings != null and bool(settings.get("AERO_V2_BETA")) and native != null:
		native.call("load_vehicle", live, Game.vehicle(id).get("adjustable_settings", {}))


# Game settings that change how the drone flies, outside its own values (owner 2026-12-17: "they can change drone
# settings but only cam and rates nothing that changes drone performance"): wind (/set wind_speed) and the Aero v2 flight
# model (/set aero_v2_beta). Both are held off on the race map (owner 2026-12-21: off for the whole race mod, not only
# while a race is flown) and given back when the map is left or the game quits; a /set on the map is undone on the next
# frame. Physics rate, latency and signal simulation are left alone (they only make it harder).
var _own_wind: Variant = null
var _own_aero: Variant = null


func _hold_fair_settings(racing: bool, p: Node) -> void:
	var settings: Node = Game.settings()
	if settings == null:
		return
	if racing:
		if int(settings.get("WIND_SPEED_KPH")) != 0:
			if _own_wind == null:
				_own_wind = settings.get("WIND_SPEED_KPH")
			settings.set("WIND_SPEED_KPH", 0)
		if bool(settings.get("AERO_V2_BETA")):
			if _own_aero == null:
				_own_aero = true
			settings.set("AERO_V2_BETA", false)
			if p.has_method("aero_v2_changed"):
				p.call("aero_v2_changed")
		return
	restore_fair_settings(p)


func restore_fair_settings(p: Node = null) -> void:
	var settings: Node = Game.settings()
	if settings == null:
		return
	if _own_wind != null:
		settings.set("WIND_SPEED_KPH", _own_wind)
		_own_wind = null
	if _own_aero != null:
		settings.set("AERO_V2_BETA", bool(_own_aero))
		_own_aero = null
		if p != null and is_instance_valid(p) and p.has_method("aero_v2_changed"):
			p.call("aero_v2_changed")
		# The game saves all its settings whenever any is changed (rates, camera, keys...), so a save made on the race
		# map wrote Aero v2 off: written back on now that it is the player's own again (wind is never saved).
		if settings.has_method("save_to_disk"):
			settings.call("save_to_disk")


# Greys out the drone choice while a race is flown and shows the track's flight values read-only where the game edits
# them (owner 2026-12-17: "the player should be able to change everything like cam angle and their rates and other
# stuff just the drone stats remain lock"). Camera angle, field of view, fisheye (the Lens rows), rates and controls stay
# the player's own. The game's rows edit the player's saved values directly, so they are made unfocusable: setting
# their text from here never writes anything.
func _lock_drone_menus(id: String, specs: Dictionary = {}) -> void:
	var locked: bool = id != ""
	var lists: Array = []
	var drone_page: Node = _pause_menu.get_node_or_null("%DronePage")
	if drone_page != null:
		var list: Node = drone_page.get_node_or_null("%VehicleList")
		if list != null:
			lists.append(list)
			var note: Label = list.get_node_or_null("ZRLockNote") as Label
			if note == null:
				note = UI.label("", &"HintLabel", 14)
				note.name = "ZRLockNote"
				note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				list.add_child(note)
			note.visible = locked
			note.text = "Racing: this track flies the %s with these flight values (locked):\n%s\nCamera, rates and controls are still yours; wind and Aero v2 are off on the race map. To fly any drone, switch Ranked off on the Racing page (practice) or press Fly to leave the race." % [Game.vehicle_name(id), Game.specs_line(specs)]
	var ingame: Node = Game.ingame()
	var quick: Node = ingame.get_node_or_null("%QuickBar") if ingame != null else null
	if quick != null and quick.get_node_or_null("%DroneList") != null:
		lists.append(quick.get_node("%DroneList"))
	for list: Node in lists:
		for button: Node in list.get_children():
			if button is BaseButton and button.has_meta("vehicle_id"):
				(button as BaseButton).disabled = locked and str(button.get_meta("vehicle_id")) != id
	var physics: Node = _pause_menu.get_node_or_null("%Physics")
	if physics == null:
		return
	if not locked:
		var old_note: Node = physics.find_child("ZRLockNote", true, false)
		if old_note != null:
			old_note.queue_free()
		if physics.has_method("reload"):
			physics.call("reload")      # the player's own values, editable again
		return
	for rows_name: String in ["%FrameRows", "%DragRows"]:
		var rows: Node = physics.get_node_or_null(rows_name)
		if rows == null:
			continue
		var inputs: Variant = rows.get("_inputs")
		if inputs is Dictionary:
			for key: Variant in inputs:
				var field: LineEdit = (inputs as Dictionary)[key] as LineEdit
				if field == null:
					continue
				field.editable = false
				field.focus_mode = Control.FOCUS_NONE
				field.mouse_filter = Control.MOUSE_FILTER_IGNORE
				field.modulate = Color(1, 1, 1, 0.75)
				if specs.has(str(key)):
					field.text = Game._num(float(specs[str(key)]))
		if rows.get_parent() != null and rows.get_parent().get_parent() is Control:
			(rows.get_parent().get_parent() as Control).visible = (rows as Node).get_child_count() > 0
	var preset: Control = physics.get_node_or_null("%PresetButton") as Control
	if preset != null:
		preset.visible = false
	# The note goes in the FRAME section's column (Frame VBox > TitleRow, Card > FrameRows), under its title.
	var frame_rows: Node = physics.get_node_or_null("%FrameRows")
	var section: Node = frame_rows.get_parent().get_parent() if frame_rows != null and frame_rows.get_parent() != null else null
	if section is BoxContainer:
		var note2: Label = section.get_node_or_null("ZRLockNote") as Label
		if note2 == null:
			note2 = UI.label("", &"HintLabel", 14)
			note2.name = "ZRLockNote"
			note2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			section.add_child(note2)
			section.move_child(note2, mini(1, section.get_child_count() - 1))
		note2.text = "Locked by this track while you race: every pilot flies the same drone. Roll / pitch / yaw authority %s / %s / %s. The camera values below stay yours." % [
			Game._num(float(specs.get("pid_authority_roll", 0.0))), Game._num(float(specs.get("pid_authority_pitch", 0.0))),
			Game._num(float(specs.get("pid_authority_yaw", 0.0)))]


# ---------------------------------------------------------------------------------------------------- camera input

func _over_ui(solid: Array) -> bool:
	if UI.on_widget(_pause_menu.get_viewport()):
		return true
	var mouse: Vector2 = _pause_menu.get_global_mouse_position()
	for c: Control in solid:
		if not c.is_visible_in_tree():
			continue
		var local: Vector2 = c.get_global_transform().affine_inverse() * mouse
		if Rect2(Vector2.ZERO, c.size).has_point(local):
			return true
	# The pause menu's side bar.
	var side: Control = _menu.get_node_or_null("SideNav") as Control
	if side != null and side.is_visible_in_tree():
		var local_side: Vector2 = side.get_global_transform().affine_inverse() * mouse
		if Rect2(Vector2.ZERO, side.size).has_point(local_side):
			return true
	return false


# On the Racing page the level view can be turned and zoomed with the mouse (the editor handles its own input).
func _input(event: InputEvent) -> void:
	if _attached_to == 0 or page == null or not is_instance_valid(page) or not page.visible or not _view_on:
		return
	if event is InputEventMouseMotion:
		if _cam_drag == 1:
			overview.orbit((event as InputEventMouseMotion).relative)
		elif _cam_drag == 2:
			overview.pan((event as InputEventMouseMotion).relative)
		elif _cam_drag == 3:
			overview.dolly(((event as InputEventMouseMotion).relative.x - (event as InputEventMouseMotion).relative.y) * 0.04)
		return
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event
	if not mb.pressed:
		if mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
			_cam_drag = 0
		return
	if _over_ui(page.solid_controls()):
		return
	if page.drawer_open() and mb.button_index == MOUSE_BUTTON_LEFT:
		page.close_drawer()
	match mb.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			overview.zoom(1.0)
		MOUSE_BUTTON_WHEEL_DOWN:
			overview.zoom(-1.0)
		MOUSE_BUTTON_LEFT:
			_cam_drag = 1
		MOUSE_BUTTON_RIGHT:
			# Right-drag moves the view forward and back (owner 2026-12-18).
			_cam_drag = 3
		MOUSE_BUTTON_MIDDLE:
			# Blender: middle-drag orbits, Shift + middle-drag moves, Ctrl + middle-drag zooms.
			_cam_drag = 2 if mb.shift_pressed else (3 if mb.ctrl_pressed else 1)
