extends Node3D
# The track that stands in the level: gate models with colliders, the start pad, the racing line
# and the path cones. It stays in place whether the player is in the menu, the editor, free flight or a race;
# the game's TrackHandler only gets light checkpoint triggers (checkpoint.gd) built from it.

const Game = preload("res://racemod/game.gd")
const Guide = preload("res://racemod/guide.gd")

const CHECKPOINT_TYPE: String = "zr_cp"
const SHAPE_CODE: Dictionary = {"rect": 1, "round": 2, "arch": 3}
const CONE_IDS: Array = ["C14b", "C14c"]
const FLAG_OUTLINE_SHADER: Shader = preload("res://racemod/flag_outline.gdshader")

var catalog: RefCounted
var tracks: RefCounted
var track: Dictionary = {}
var guide: Node3D

var _items: Node3D
# Instanced drawing of every item (one MultiMesh per mesh of each model) and the shared cube-cell frames.
var _vis: Node3D
var _cones: MultiMeshInstance3D
# Placed cones (track "cones") get one MultiMesh per cone type and mesh part, children of _cones.
var _cone_parts: Array = []
var _pad: Node3D
var _item_nodes: Array = []
# Race highlights of the flags in the race order (item index -> outline node), made when a race loads.
var _flag_outlines: Dictionary = {}
var _pad_on: bool = false
# Colliders of map parts hidden for the editor's view into a room (its roof): never placed on, never hit.
var hidden_bodies: Array[RID] = []
# The leaderboard's body: pieces are not set down on it and the cursor points past it.
var board_body: RID
var _cones_on: bool = true
var _line_on: bool = true
var _hidden_item: int = -1


func setup(p_catalog: RefCounted, p_tracks: RefCounted) -> void:
	catalog = p_catalog
	tracks = p_tracks
	name = "ZRCourse"
	_vis = Node3D.new()
	_vis.name = "ItemsDrawn"
	add_child(_vis)
	add_to_group("zr_course")
	_items = Node3D.new()
	_items.name = "Items"
	add_child(_items)
	_cones = MultiMeshInstance3D.new()
	_cones.name = "PathCones"
	_cones.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_cones)
	guide = Guide.new()
	guide.name = "Guide"
	guide.map_probe = map_blocked
	add_child(guide)
	_pad = _make_pad()
	add_child(_pad)


# ---------------------------------------------------------------------------------------------------- geometry

func zone_id() -> String:
	return str(track.get("zone", "large"))


func scale_hint() -> float:
	# Roughly "one gate width" for the zone's drone class: sizes the line, the pad and the labels.
	return clampf(tracks.class_grid(tracks.class_of(track), false), 0.3, 3.0)


# yaw: turn about the vertical; pitch: tip about the piece's own side axis after that (RaceGOW building blocks lie
# down or point any of the six ways: owner 2026-12-18 "stack pole to pole in any 90 degrees direction").
static func item_transform(item: Dictionary) -> Transform3D:
	var basis: Basis = Basis(Vector3.UP, deg_to_rad(float(item.get("yaw", 0.0))))
	var pitch: float = float(item.get("pitch", 0.0))
	if pitch != 0.0:
		basis = basis * Basis(Vector3.RIGHT, deg_to_rad(pitch))
	return Transform3D(basis, Game.vec3(item.get("pos")))


# World-space frame of one route entry: origin at the centre of the opening, +Z along the direction of flight.
func checkpoint_frame(entry: Dictionary) -> Dictionary:
	var items: Array = track.get("items", [])
	var index: int = int(entry.get("item", -1))
	if index < 0 or index >= items.size():
		return {}
	var item: Dictionary = items[index]
	var opening: Dictionary
	if entry.get("plane") is Dictionary:
		opening = entry["plane"]
	else:
		var openings: Array = catalog.openings(str(item.get("gate")))
		if openings.is_empty():
			return {}
		opening = openings[clampi(int(entry.get("opening", 0)), 0, openings.size() - 1)]
	return _opening_frame(entry, index, item, opening)


func _opening_frame(entry: Dictionary, index: int, item: Dictionary, opening: Dictionary) -> Dictionary:
	var xf: Transform3D = item_transform(item)
	var centre: Vector3 = Game.vec3(opening.get("center"))
	var n_local: Vector3 = Game.vec3(opening.get("normal"), Vector3(0, 0, -1))
	var up_local: Vector3 = Game.vec3(opening.get("up"), Vector3.UP)
	if bool(item.get("mirror", false)):
		# A mirrored structure (mirror-track mode): its mesh is mirrored left-right in its own space.
		centre.x = -centre.x
		n_local.x = -n_local.x
		up_local.x = -up_local.x
	var normal: Vector3 = (xf.basis * n_local).normalized()
	var up: Vector3 = (xf.basis * up_local).normalized()
	if bool(entry.get("flip", false)):
		normal = -normal
	if absf(normal.dot(up)) > 0.99:
		up = Vector3.UP if absf(normal.y) < 0.9 else Vector3.FORWARD
	var x_axis: Vector3 = up.cross(normal).normalized()
	up = normal.cross(x_axis).normalized()
	var size: Array = opening.get("size", [1.5, 1.5])
	return {
		"xf": Transform3D(Basis(x_axis, up, normal), xf * centre),
		"pos": xf * centre, "dir": normal, "item": index, "flag": bool(opening.get("flag", false)),
		"size": Vector2(float(size[0]), float(size[1])),
		# + 10: the checkpoint counts whichever way it is crossed.
		"shape": int(SHAPE_CODE.get(str(opening.get("shape", "rect")), 1)) + (10 if bool(entry.get("either", false)) else 0),
	}


# The other faces of the pass at this place (its plane's "also", see tracks.gd): [[frame, size]]. The checkpoint made
# there counts a flight through any of them.
func more_faces(at: Transform3D) -> Array:
	var out: Array = []
	for entry: Variant in track.get("route", []):
		if is_mark(entry) or is_off(entry) or not ((entry as Dictionary).get("plane") is Dictionary) or not (entry["plane"].get("also") is Array):
			continue
		var frame: Dictionary = checkpoint_frame(entry)
		if frame.is_empty() or (frame["pos"] as Vector3).distance_to(at.origin) > 0.01 or (frame["dir"] as Vector3).dot(at.basis.z.normalized()) < 0.99:
			continue
		for more: Dictionary in entry["plane"]["also"]:
			var f: Dictionary = _opening_frame(entry, int(entry["item"]), track["items"][int(entry["item"])], more)
			out.append([f["xf"], f["size"]])
		break
	return out


static func is_mark(entry: Variant) -> bool:
	return entry is Dictionary and entry.has("mark")


# A pass disconnected in the editor (Delete on its gate point, owner 2026-12-18): it keeps its place and number in the
# race order but is not flown, timed or drawn until it is connected again.
static func is_off(entry: Variant) -> bool:
	return entry is Dictionary and bool((entry as Dictionary).get("off", false))


func checkpoints() -> Array:
	var out: Array = []
	for entry: Variant in track.get("route", []):
		if is_mark(entry) or is_off(entry):
			continue
		var frame: Dictionary = checkpoint_frame(entry)
		if not frame.is_empty():
			out.append(frame)
	return out


# The race order as the racing line sees it: timed openings ("cp") and turn marks ("mark": a flag or pole to go
# round on the given side; untimed, like the real rule "pass the flag on its left").
# Each node carries "slot" (its route index); the track maker's shaping points ("via", track "line_shape") follow
# the route entry they were set after, in the order they were set.
# pure_auto: the automatic line alone (no drawn curve, no shaping points), which the editor fits a drawn curve to.
func path_nodes(pure_auto: bool = false) -> Array:
	var out: Array = []
	var items: Array = track.get("items", [])
	var route: Array = track.get("route", [])
	var shape: Array = track.get("line_shape", []) if track.get("line_shape") is Array and not pure_auto else []
	# Drawn curve (track "line_curve"): the line is the track maker's Bezier through the gates and the shaping
	# points, each with its two handles ("h_in" / "h_out" on route entries in the opening's own frame, "in" / "out"
	# on shaping points in world space).
	var drawn: bool = curve_on() and not pure_auto
	# A flag's turn is drawn by shaping points ("arc": false) only while it still has some after it.
	var shaped: Dictionary = {}
	for sp: Variant in shape:
		if sp is Dictionary:
			shaped[int((sp as Dictionary).get("after", -1))] = true
	for slot: int in route.size():
		var entry: Variant = route[slot]
		if is_off(entry):
			pass
		elif is_mark(entry):
			var index: int = int(entry.get("item", -1))
			if index >= 0 and index < items.size():
				var item: Dictionary = items[index]
				var top: float = catalog.aabb(str(item.get("gate"))).end.y
				var flag_xf: Transform3D = item_transform(item)
				# cloth: the way the flag's cloth hangs off its pole (the model's +x); a free-standing flag is passed on the side
				# its cloth points to (its opening is beside the free edge, owner 2026-12-18). mounted: on a gate's corner (turned by the gate, not by the line).
				out.append({"type": "mark", "pos": flag_xf.origin, "top": top, "side": str(entry.get("mark", "left")), "slot": slot,
						"arc": bool(entry.get("arc", true)) or not shaped.has(slot), "orbit": bool(entry.get("orbit", false)),
						"item": index, "cloth": Vector3(flag_xf.basis.x.x, 0.0, flag_xf.basis.x.z).normalized(),
						"mounted": int(item.get("on", -1)) >= 0})
		else:
			var frame: Dictionary = checkpoint_frame(entry)
			if not frame.is_empty():
				frame["type"] = "cp"
				# The line's own place in the opening: a smaller opening round it, for everything the line is laid by.
				if entry.get("plane") is Dictionary and entry["plane"].get("line") is Array:
					var aim: Dictionary = (entry["plane"] as Dictionary).duplicate()
					aim["center"] = aim["line"]
					var to: Vector3 = _opening_frame(entry, int(entry["item"]), items[int(entry["item"])], aim)["pos"]
					var q: Vector3 = (frame["xf"] as Transform3D).affine_inverse() * to
					var half: Vector2 = (frame["size"] as Vector2) * 0.5
					if absf(q.x) < half.x and absf(q.y) < half.y:
						frame["pos"] = to
						frame["xf"] = Transform3D((frame["xf"] as Transform3D).basis, to)
						frame["size"] = Vector2(half.x - absf(q.x), half.y - absf(q.y)) * 2.0
				# Counts whichever way it is crossed: the racing line picks the way that suits the flow.
				frame["either"] = bool(entry.get("either", false))
				frame["kind"] = catalog.kind(str((track.get("items", [])[int(entry.get("item", 0))] as Dictionary).get("gate")))
				# Vertical moves set in the editor: a split-S into this pass, a power loop out of it.
				frame["split_s"] = bool(entry.get("split_s", false))
				frame["loop_over"] = bool(entry.get("loop_over", false))
				frame["slot"] = slot
				if drawn:
					frame["h_in"] = handle_world(frame["xf"], entry.get("h_in"))
					frame["h_out"] = handle_world(frame["xf"], entry.get("h_out"))
				out.append(frame)
		for k: int in shape.size():
			var sp: Variant = shape[k]
			if sp is Dictionary and int((sp as Dictionary).get("after", -1)) == slot and (sp as Dictionary).get("pos") is Array:
				var via: Dictionary = {"type": "via", "pos": Game.vec3(sp["pos"]), "slot": slot, "shape": k}
				if drawn:
					via["h_in"] = Game.vec3(sp["in"]) if sp.get("in") is Array else null
					via["h_out"] = Game.vec3(sp["out"]) if sp.get("out") is Array else null
				out.append(via)
	if drawn:
		for node: Dictionary in out:
			node["curve"] = true
	return out


func curve_on() -> bool:
	return bool(track.get("line_curve", false))


# A gate's curve handle: stored in its opening's frame (so it turns and moves with the gate), used in world space.
static func handle_world(xf: Transform3D, local: Variant) -> Variant:
	if not (local is Array) or (local as Array).size() != 3:
		return null
	return xf.basis * Game.vec3(local)


static func handle_local(xf: Transform3D, world: Vector3) -> Array:
	return Game.arr3(xf.basis.transposed() * world)

# Flags rounded once on the launch run, from the start pad to the first gate (real tracks' run-up).
func run_up_nodes() -> Array:
	var out: Array = []
	var items: Array = track.get("items", [])
	for entry: Variant in track.get("run_up", []) if track.get("run_up") is Array else []:
		var index: int = int((entry as Dictionary).get("item", -1)) if entry is Dictionary else -1
		if index < 0 or index >= items.size():
			continue
		out.append({"type": "mark", "pos": item_transform(items[index]).origin, "side": str(entry.get("mark", "left"))})
	return out


# (x, top, z) of every structure in the track, so loops of the racing line clear them.
func structure_tops() -> Array:
	var out: Array = []
	for item: Variant in track.get("items", []):
		if not (item is Dictionary):
			continue
		var origin: Vector3 = item_transform(item).origin
		var box: AABB = catalog.aabb(str((item as Dictionary).get("gate")))
		out.append(Vector3(origin.x, origin.y + box.end.y, origin.z))
	return out


# What the racing line must keep clear of: every gate's frame (its box in the gate's plane, minus its openings) and
# every flag or pole. A gate standing on its own that the race never flies (one the line only circles) is solid; the
# other gates of a stack or a side-by-side row stay open, as pilots go through them on the way.
func structure_frames() -> Array:
	var out: Array = []
	var items: Array = track.get("items", [])
	var flown: Dictionary = {}
	for entry: Variant in track.get("route", []):
		if entry is Dictionary and not (entry as Dictionary).has("mark") and not is_off(entry):
			flown[int((entry as Dictionary).get("item", -1))] = true
	# Flags passed in the race order (through the opening beside the cloth's free edge): the line gives way that way.
	var passed: Dictionary = {}
	for entry: Variant in track.get("route", []):
		if entry is Dictionary and (entry as Dictionary).has("mark") and not bool((entry as Dictionary).get("orbit", false)):
			passed[int((entry as Dictionary).get("item", -1))] = true
	var linked: Dictionary = {}
	for i: int in items.size():
		if not (items[i] is Dictionary):
			continue
		for key: String in ["beside", "on"]:
			var other: int = int((items[i] as Dictionary).get(key, -1))
			if other >= 0 and other < items.size() and not (catalog.kind(str((items[other] as Dictionary).get("gate"))) in ["flag", "pole"]) \
					and not (catalog.kind(str((items[i] as Dictionary).get("gate"))) in ["flag", "pole"]):
				linked[i] = true
				linked[other] = true
	for index: int in items.size():
		var item: Variant = items[index]
		if not (item is Dictionary):
			continue
		var gid: String = str((item as Dictionary).get("gate"))
		var kind: String = catalog.kind(gid)
		var xf: Transform3D = item_transform(item)
		var box: AABB = catalog.aabb(gid)
		if kind in ["flag", "pole", "pylon"]:
			# The whole footprint, not just the pole: a feather flag's cloth reaches 0.42 m out from its pole
			# (owner 2026-12-17: "dont let the race line overlap like its on the flag").
			var mid: Vector3 = xf * Vector3(box.get_center().x, 0.0, box.get_center().z)
			out.append({"pole": xf.origin, "top": xf.origin.y + box.end.y, "bottom": xf.origin.y + maxf(box.position.y, 0.0),
					"centre": Vector3(mid.x, xf.origin.y, mid.z), "radius": 0.5 * Vector2(box.size.x, box.size.z).length()})
			if kind == "flag" and passed.has(index) and int((item as Dictionary).get("on", -1)) < 0:
				(out[-1] as Dictionary)["out"] = Vector2(xf.basis.x.x, xf.basis.x.z).normalized()
			continue
		if not (kind in ["gate", "hurdle"]):
			continue
		var holes: Array = []
		var flat: bool = true
		var openings: Array = catalog.openings(gid)
		for k: int in openings.size():
			var o: Variant = openings[k]
			var n: Vector3 = Game.vec3((o as Dictionary).get("normal"), Vector3(0, 0, -1))
			if absf(n.z) < 0.7:
				flat = false
			if not flown.has(index) and not linked.has(index):
				continue
			var c: Vector3 = Game.vec3((o as Dictionary).get("center"))
			var sz: Array = (o as Dictionary).get("size", [1.0, 1.0])
			if bool((item as Dictionary).get("mirror", false)):
				c.x = -c.x
			holes.append([c.x, c.y, float(sz[0]) * 0.5, float(sz[1]) * 0.5])
		if flat:
			out.append({"xf": xf, "box": box, "holes": holes})
	return out


func spawn_transform() -> Transform3D:
	var spawn: Variant = track.get("spawn", {})
	if spawn is Dictionary and spawn.has("pos"):
		return Game.spawn_transform(Game.vec3(spawn["pos"]), float(spawn.get("yaw", 0.0)))
	return tracks.zone_spawn(zone_id())


# Puts the start pad a few metres in front of the first gate, on the ground, looking at it.
func auto_spawn() -> void:
	var cps: Array = checkpoints()
	if cps.is_empty():
		var xf: Transform3D = tracks.zone_spawn(zone_id())
		track["spawn"] = {"pos": Game.arr3(xf.origin), "yaw": rad_to_deg(xf.basis.get_euler().y), "auto": true}
		return
	var first: Dictionary = cps[0]
	var dir: Vector3 = first["dir"]
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else Vector3(0, 0, -1)
	# Owner 2026-12-16: the quad starts 5 to 10 m in front of the start gate, facing it (less in the small rooms).
	var hint: float = scale_hint()
	var back: float = 7.0 if hint >= 2.0 else (5.0 if hint >= 1.0 else maxf(hint * 4.0, 1.0))
	var pos: Vector3 = (first["pos"] as Vector3) - dir * back
	pos = clamp_to_zone(pos)
	pos.y = ground_at(pos) + 0.08 + scale_hint() * 0.04
	track["spawn"] = {"pos": Game.arr3(pos), "yaw": snappedf(rad_to_deg(atan2(-dir.x, -dir.z)), 0.01), "auto": true}


# Tracks may use the whole map: anything inside the site fence. The zones only say which size of drone a track is
# made for and where its camera starts.
func clamp_to_zone(pos: Vector3) -> Vector3:
	var lo: Vector3 = tracks.map_min()
	var hi: Vector3 = tracks.map_max()
	return Vector3(clampf(pos.x, lo.x, hi.x), pos.y, clampf(pos.z, lo.z, hi.z))


func in_zone(pos: Vector3, margin: float = 0.0) -> bool:
	var lo: Vector3 = tracks.map_min()
	var hi: Vector3 = tracks.map_max()
	return pos.x >= lo.x - margin and pos.x <= hi.x + margin and pos.z >= lo.z - margin and pos.z <= hi.z + margin


# The roof over a point in one of the map's roofed places (NAN in the open): there the ground is looked for under the
# roof, not from the sky.
func _room_top(pos: Vector3) -> float:
	for id: String in tracks.zones:
		if is_finite(tracks.zone_ceiling(id)) and tracks.outside_zone(id, pos) <= 0.0:
			return tracks.zone_ceiling(id)
	return NAN


func item_bodies() -> Array[RID]:
	var out: Array[RID] = []
	for node: Variant in _item_nodes:
		if node != null and is_instance_valid(node):
			var body: StaticBody3D = (node as Node3D).get_node_or_null("Visual/Body") as StaticBody3D
			if body != null:
				out.append(body.get_rid())
	if board_body.is_valid():
		out.append(board_body)
	return out


# Height of the map surface under a point (gates are ignored), or the zone's ground level.
func ground_at(pos: Vector3, from_y: float = NAN) -> float:
	var ground: float = tracks.zone_ground(zone_id())
	if not is_inside_tree():
		return ground
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return ground
	# Start just under a room's ceiling, or above whatever the cursor pointed at, or high above the map: a roof is
	# never taken for the ground of a room.
	var top: float = from_y
	if is_nan(top):
		top = _room_top(pos)
	if is_nan(top):
		top = tracks.map_max().y
	else:
		top -= 0.05
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		Vector3(pos.x, top, pos.z), Vector3(pos.x, minf(ground, tracks.map_min().y) - 2.0, pos.z), 1, item_bodies() + hidden_bodies)
	var hit: Dictionary = space.intersect_ray(query)
	return float(hit["position"].y) if not hit.is_empty() else ground


# Does the straight from a to b run into the map itself (fence, wall, roof - not the track's pieces, the drone or a
# trigger)? Both ways along it, so a one-sided wire-mesh panel is found from either side. For the racing line.
func map_blocked(a: Vector3, b: Vector3) -> bool:
	if not is_inside_tree():
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return false
	for pair: Array in [[a, b], [b, a]]:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(pair[0], pair[1], 0xFFFFFFFF, hidden_bodies)
		query.collide_with_areas = false
		for attempt: int in 6:
			var hit: Dictionary = space.intersect_ray(query)
			if hit.is_empty():
				break
			var body: Object = hit.get("collider")
			if body is StaticBody3D and not (body as Node).has_meta("item"):
				return true
			# A track piece (the line has its own rules for those), a drone, anything that moves: look past it.
			var ex: Array[RID] = query.exclude
			ex.append(hit.get("rid"))
			query.exclude = ex
	return false


# ---------------------------------------------------------------------------------------------------- display

func show_track(p_track: Dictionary) -> void:
	track = p_track
	# A track without a start spot of its own (a real one that had none, or one whose author left it automatic)
	# starts in front of its first gate.
	if not track.is_empty() and bool((track.get("spawn", {}) as Dictionary).get("auto", true)):
		auto_spawn()
	rebuild()


func clear() -> void:
	track = {}
	rebuild()


# Counts the times the pieces were laid out anew (the editor keeps what it worked out from them until then).
var stamp: int = 0


func rebuild() -> void:
	stamp += 1
	for child: Node in _items.get_children():
		_items.remove_child(child)
		child.queue_free()
	_item_nodes.clear()
	for node: Variant in _flag_outlines.values():
		if is_instance_valid(node):
			(node as Node).queue_free()
	_flag_outlines.clear()
	var items: Array = track.get("items", [])
	for i: int in items.size():
		var item: Dictionary = items[i]
		var id: String = str(item.get("gate"))
		var holder: Node3D = Node3D.new()
		holder.name = "Item%d" % i
		holder.transform = item_transform(item)
		holder.set_meta("item", i)
		var mirrored: bool = bool(item.get("mirror", false))
		# The holder keeps the item's collision (picking, placing on it); its meshes are drawn instanced (_redraw).
		var visual: Node3D = Node3D.new()
		visual.name = "Visual"
		holder.add_child(visual)
		catalog.add_collision(id, visual, mirrored).set_meta("item", i)
		# A tower gate's stand on the ground under it (editor "Height"), only when it does not stand on another gate.
		var lift: float = float(item.get("lift", 0.0))
		if lift > 0.0 and int(item.get("on", -1)) < 0 and catalog.gates.has("ZTB"):
			var stand: Node3D = Node3D.new()
			stand.name = "Stand"
			stand.position = Vector3(0, -lift, 0)
			holder.add_child(stand)
			catalog.add_collision("ZTB", stand, mirrored).set_meta("item", i)
		_items.add_child(holder)
		_item_nodes.append(holder)
	_redraw([_hidden_item] if _hidden_item >= 0 else [])
	refresh_route(true)


# ---------------------------------------------------------------------------------------------------- instanced drawing
# Every copy of a model is one instance in a MultiMesh per mesh of that model, so hundreds of gates cost a handful of
# draw calls. Cube cells (MCK cubes, RaceGOW cells) are not drawn as models: their edges and nodes form one shared
# frame (owner 2026-12-17: "split the racegow bits into parts that stack and the joints are dynamic and update",
# MCK cubes "stackable on all sides and no doubling"): every edge once as a member part, every node as the joint its
# edges need (nine joint classes, turned to fit).

# Kits, pieces and joint classes come from the catalogue (catalog.json "lattice", written by tools/build_catalog.py):
# kits {hx, h, z0, post, rail, joint, feet}, pieces {id: {kit, segs: [[a, b, foam]]}} in the piece's own frame.
# Joint classes in the parts' own axes (Godot: Blender x, z, -y): end, coupling, elbow, corner3, tee, cross, way4,
# way5, way6.
const JOINT_ARMS: Array = [
	[Vector3i(0, 1, 0)],
	[Vector3i(0, 1, 0), Vector3i(0, -1, 0)],
	[Vector3i(1, 0, 0), Vector3i(0, -1, 0)],
	[Vector3i(1, 0, 0), Vector3i(0, 0, -1), Vector3i(0, -1, 0)],
	[Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(1, 0, 0)],
	[Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(1, 0, 0), Vector3i(-1, 0, 0)],
	[Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(1, 0, 0), Vector3i(0, 0, -1)],
	[Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, -1), Vector3i(0, 0, 1), Vector3i(0, -1, 0)],
	[Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)],
]
static var _rots: Array = []


# The 24 turns of a cube (signed axis permutations, no mirror).
static func _cube_turns() -> Array:
	if not _rots.is_empty():
		return _rots
	var axes: Array = [Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1)]
	for a: int in 3:
		for b: int in 3:
			if b == a:
				continue
			for sa: float in [1.0, -1.0]:
				for sb: float in [1.0, -1.0]:
					var x: Vector3 = axes[a] * sa
					var y: Vector3 = axes[b] * sb
					_rots.append(Basis(x, y, x.cross(y)))
	return _rots


var _ready_kits: Dictionary = {}


func _lattice_ready(kit_id: String) -> bool:
	if _ready_kits.has(kit_id):
		return _ready_kits[kit_id]
	var kit: Dictionary = (catalog.lattice.get("kits", {}) as Dictionary).get(kit_id, {})
	var ok: bool = not kit.is_empty()
	for k: int in 9:
		if ok and not catalog.gates.has("%s%d" % [kit["joint"], k]):
			ok = false
	if ok:
		ok = catalog.gates.has(str(kit["post"])) or catalog.gates.has(str(kit["post"]) + "W")
	_ready_kits[kit_id] = ok
	return ok


func _joint_arms() -> Array:
	var data: Variant = catalog.lattice.get("joint_arms")
	if not (data is Array):
		return JOINT_ARMS
	var out: Array = []
	for cls: Variant in data:
		var arms: Array = []
		for a: Variant in cls:
			arms.append(Vector3i(int(a[0]), int(a[1]), int(a[2])))
		out.append(arms)
	return out


# Joints are told apart by their place from the first piece (the same wherever on the map the lattice stands).
var _lattice_from: Vector3 = Vector3(INF, 0, 0)


static func _qk(v: Vector3) -> String:
	return "%d,%d,%d" % [roundi(v.x * 200.0), roundi(v.y * 200.0), roundi(v.z * 200.0)]


func _redraw(hidden: Array) -> void:
	for child: Node in _vis.get_children():
		_vis.remove_child(child)
		child.queue_free()
	var batches: Dictionary = {}          # "id|m" -> Array[Transform3D]
	var add := func(id: String, mirrored: bool, xf: Transform3D) -> void:
		var key: String = id + ("|m" if mirrored else "")
		if not batches.has(key):
			batches[key] = []
		(batches[key] as Array).append(xf)
	var items: Array = track.get("items", [])
	var nodes: Dictionary = {}
	var edges: Dictionary = {}
	_lattice_from = Vector3(INF, 0, 0)
	for i: int in items.size():
		if hidden.has(i):
			continue
		var item: Dictionary = items[i]
		var id: String = str(item.get("gate"))
		var mirrored: bool = bool(item.get("mirror", false))
		var xf: Transform3D = item_transform(item)
		var piece: Variant = (catalog.lattice.get("pieces", {}) as Dictionary).get(id)
		if piece is Dictionary and _lattice_ready(str(piece.get("kit", ""))):
			_add_piece(item, piece, xf, nodes, edges)
		else:
			add.call(id, mirrored, xf)
		var lift: float = float(item.get("lift", 0.0))
		if lift > 0.0 and int(item.get("on", -1)) < 0 and catalog.gates.has("ZTB"):
			add.call("ZTB", mirrored, xf * Transform3D(Basis.IDENTITY, Vector3(0, -lift, 0)))
	# Members: authored along +Y from one node centre to the next.
	for key: String in edges:
		var e: Dictionary = edges[key]
		var a: Vector3 = e["a"]
		var b: Vector3 = e["b"]
		var y: Vector3 = b - a
		var nb: Basis = e["basis"]
		var x: Vector3 = nb.x if absf(nb.x.normalized().dot(y.normalized())) < 0.7 else nb.z
		x = (x - y.normalized() * x.dot(y.normalized())).normalized()
		var z: Vector3 = x.cross(y.normalized())
		# Parts are authored at the kit's own edge length: no stretching.
		add.call(str(e["part"]), false, Transform3D(Basis(x, y.normalized(), z), a))
	# Joints: the class whose arms, turned, are exactly the node's.
	var classes: Array = _joint_arms()
	for key: String in nodes:
		var n: Dictionary = nodes[key]
		var nb: Basis = n["basis"]
		var arms: Dictionary = n["arms"]
		var want: Array = []
		for ak: String in arms:
			var loc: Vector3 = nb.inverse() * (arms[ak] as Vector3)
			var v: Vector3i = Vector3i(roundi(loc.x), roundi(loc.y), roundi(loc.z))
			if not want.has(v):
				want.append(v)
		var found: bool = false
		for c: int in classes.size():
			if (classes[c] as Array).size() != want.size():
				continue
			for r: Basis in _cube_turns():
				var ok: bool = true
				for arm: Vector3i in classes[c]:
					var t: Vector3 = r * Vector3(arm)
					if not want.has(Vector3i(roundi(t.x), roundi(t.y), roundi(t.z))):
						ok = false
						break
				if ok:
					add.call("%s%d" % [n["joint"], c], false, Transform3D(nb * r, n["pos"]))
					found = true
					break
			if found:
				break
	for key: String in batches:
		var parts: PackedStringArray = key.split("|")
		var xfs: Array = batches[key]
		for entry: Array in catalog.mesh_entries(parts[0], parts.size() > 1):
			var mm: MultiMesh = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = entry[0]
			mm.instance_count = xfs.size()
			var local: Transform3D = entry[1]
			for k: int in xfs.size():
				mm.set_instance_transform(k, (xfs[k] as Transform3D) * local)
			var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.cast_shadow = entry[2]
			if entry[3] != null:
				mmi.material_override = entry[3]
			_vis.add_child(mmi)


# One lattice piece into the shared frame: its edges (once each, the first piece's foam) and the arms they give its
# nodes; a RaceGOW piece standing on the floor puts every bottom post in a four-way foot.
func _add_piece(item: Dictionary, piece: Dictionary, xf: Transform3D, nodes: Dictionary, edges: Dictionary) -> void:
	var kit: Dictionary = (catalog.lattice["kits"] as Dictionary)[str(piece["kit"])]
	var z0: float = float(kit["z0"])
	var bottoms: Array = []
	var mirrored: bool = bool(item.get("mirror", false))
	if not is_finite(_lattice_from.x):
		_lattice_from = xf.origin
	for sg: Variant in piece.get("segs", []):
		var la: Vector3 = Game.vec3(sg[0])
		var lb: Vector3 = Game.vec3(sg[1])
		if mirrored:
			la.x = -la.x
			lb.x = -lb.x
		var a: Vector3 = xf * la
		var b: Vector3 = xf * lb
		# Upright or level in the world (pieces can be tipped over).
		var vertical: bool = absf(b.y - a.y) > 0.01
		var ka: String = _qk(a - _lattice_from)
		var kb: String = _qk(b - _lattice_from)
		var key: String = (ka + "|" + kb) if ka < kb else (kb + "|" + ka)
		if not edges.has(key):
			var base: String = str(kit["post"] if vertical else kit["rail"])
			var part: String = base + str(sg[2])
			edges[key] = {"a": a, "b": b, "part": part if catalog.gates.has(part) else base, "basis": xf.basis}
		for end: Array in [[a, ka, b - a, la], [b, kb, a - b, lb]]:
			if not nodes.has(end[1]):
				nodes[end[1]] = {"pos": end[0], "basis": xf.basis, "arms": {}, "joint": kit["joint"]}
			var d: Vector3 = (end[2] as Vector3).normalized()
			(nodes[end[1]]["arms"] as Dictionary)[_qk(d)] = d
			# The foot of a post standing on the floor: its node is the lower end, at the kit's floor height.
			var p: Vector3 = end[0]
			if vertical and d.y > 0.5 and p.y - ground_at(p, p.y + 0.3) < z0 + 0.02:
				bottoms.append(end[1])
	if bool(kit.get("feet", false)) and not bottoms.is_empty():
		# Level axes of the piece (its side axis stays level when it is tipped over).
		var fx: Vector3 = Vector3(xf.basis.x.x, 0.0, xf.basis.x.z).normalized()
		var fz: Vector3 = fx.cross(Vector3.UP)
		for kp: String in bottoms:
			for d: Vector3 in [fx, -fx, fz, -fz]:
				(nodes[kp]["arms"] as Dictionary)[_qk(d)] = d


# What the racing line is built from, for the auto line's trials (autoline.gd): plain data, safe on a worker thread.
func line_context() -> Dictionary:
	var spawn: Transform3D = spawn_transform()
	var ceiling: float = tracks.zone_ceiling(zone_id())
	return {"guide_script": guide.get_script(), "kinetic_script": load("res://racemod/kinetic.gd"),
		"spawn": spawn.origin, "spawn_dir": -spawn.basis.z, "nodes": path_nodes(curve_on()), "route": (track.get("route", []) as Array).duplicate(true),
		"hint": scale_hint(), "floor": ground_at(spawn.origin, spawn.origin.y + 0.5), "ceiling": ceiling, "tops": structure_tops(),
		"frames": structure_frames(), "run_up": run_up_nodes(), "flag_poles": flag_poles()}


# Race order slot -> pole of each flag passed like a gate (a one-sided opening): the flag the line should turn into.
func flag_poles() -> Dictionary:
	var out: Dictionary = {}
	var items: Array = track.get("items", [])
	var route: Array = track.get("route", [])
	for slot: int in route.size():
		var e: Variant = route[slot]
		if not (e is Dictionary) or (e as Dictionary).has("mark"):
			continue
		var index: int = int((e as Dictionary).get("item", -1))
		if index >= 0 and index < items.size() and catalog.one_sided(str((items[index] as Dictionary).get("gate"))):
			out[slot] = item_transform(items[index]).origin
	return out


# Everything derived from the route: start pad, line, cones. Cheap enough to call on every edit.
# whole: the track is shown afresh, not edited: a line laid out before is taken as it is (guide.build_kept).
func refresh_route(whole: bool = false) -> void:
	var cps: Array = checkpoints()
	var hint: float = scale_hint()

	var spawn: Transform3D = spawn_transform()
	_pad.transform = Transform3D(spawn.basis, Vector3(spawn.origin.x, ground_at(spawn.origin, spawn.origin.y + 0.5) + 0.01, spawn.origin.z))
	_pad.scale = Vector3.ONE * hint
	_pad.visible = _pad_on and not track.is_empty()

	if cps.size() >= 2 or (cps.size() == 1 and path_nodes().size() >= 2):
		var ceiling: float = tracks.zone_ceiling(zone_id())
		var lay: Callable = guide.build_kept if whole else guide.build
		guide.line_of = tracks.lap_free(str(track.get("id", ""))) if bool(track.get("builtin", false)) else ""
		lay.call(spawn.origin, -spawn.basis.z, path_nodes(), hint, ground_at(spawn.origin, spawn.origin.y + 0.5), ceiling, structure_tops(), structure_frames(), run_up_nodes())
	else:
		guide.clear()
	guide.set_pale(bool(tracks.zone(zone_id()).get("pale", false)))
	guide.visible = _line_on
	_rebuild_cones()


# The start pad marker shows in the menu view and the editor, not in flight.
func set_pad_visible(on: bool) -> void:
	_pad_on = on
	_pad.visible = on and not track.is_empty()


func set_line_visible(on: bool) -> void:
	_line_on = on
	guide.visible = on


func set_cones_visible(on: bool) -> void:
	_cones_on = on
	_rebuild_cones()


func hide_item(index: int) -> void:
	hide_items([index] if index >= 0 else [])


# Hides these items (the editor shows them as a ghost while they are moved); [] shows all again.
func hide_items(indices: Array) -> void:
	_hidden_item = int(indices[0]) if not indices.is_empty() else -1
	_redraw(indices)


# Owner 2026-12-19: "for the flags instead of the indicator being a rectangle highlight the cloth edge of the flag like
# the edges of the gates (only in racing in track builder keep it a rectangle)". A flag item's race highlight: a band
# along the inside of its cloth's outline (catalog.flag_outline), hidden until a checkpoint or a flag pass panel
# (flags.gd) switches it on. null for anything that is not a flag with a cloth. Group "zr_flag_outline", meta
# "openings" = the world centres of the item's flag openings, so a checkpoint can find its flag.
func flag_outline(index: int) -> Node3D:
	if _flag_outlines.has(index) and is_instance_valid(_flag_outlines[index]):
		return _flag_outlines[index]
	var items: Array = track.get("items", [])
	if index < 0 or index >= items.size():
		return null
	var item: Dictionary = items[index]
	var id: String = str(item.get("gate"))
	if catalog.kind(id) != "flag":
		return null
	var data: Dictionary = catalog.flag_outline(id)
	if data.is_empty():
		return null
	var xf: Transform3D = item_transform(item)
	var mirrored: bool = bool(item.get("mirror", false))
	if mirrored:
		xf.basis = xf.basis * Basis.from_scale(Vector3(-1.0, 1.0, 1.0))
	var node: Node3D = Node3D.new()
	node.name = "FlagOutline%d" % index
	node.transform = xf
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = data["mesh"]                              # the cloth's own shape, folds and all, both sides
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = FLAG_OUTLINE_SHADER
	mat.set_shader_parameter("sdf", data["sdf"])
	mat.set_shader_parameter("line", float(data["line"]))
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mi)
	var centres: Array = []
	for o: Variant in catalog.flag_openings(id):
		var c: Vector3 = Game.vec3((o as Dictionary).get("center"))
		centres.append(item_transform(item) * (Vector3(-c.x, c.y, c.z) if mirrored else c))
	node.set_meta("openings", centres)
	node.visible = false
	add_child(node)
	node.add_to_group("zr_flag_outline")
	_flag_outlines[index] = node
	return node


# Switches a flag outline on or off (and chequers it on the race's last pass).
static func show_flag_outline(node: Node3D, on: bool, finish: bool = false) -> void:
	if node == null or not is_instance_valid(node):
		return
	node.visible = on
	for mi: Node in node.get_children():
		if mi is MeshInstance3D:
			((mi as MeshInstance3D).material_override as ShaderMaterial).set_shader_parameter("finish", finish)


func item_node(index: int) -> Node3D:
	return _item_nodes[index] if index >= 0 and index < _item_nodes.size() else null


func refresh_cones() -> void:
	_rebuild_cones()


# Track "cone_spacing": metres between path cones; 0 or missing = one grid step. A track with placed cones
# ("cones", copied from the reference) shows those unless cone_spacing is set: -1 = the placed ones.
static func cone_spacing_of(t: Dictionary) -> float:
	var placed: bool = t.get("cones") is Array and not (t["cones"] as Array).is_empty()
	if not t.has("cone_spacing"):
		return -1.0 if placed else 0.0
	var v: float = float(t.get("cone_spacing", 0.0))
	return v if v >= 0.0 or placed else 0.0


func _rebuild_cones() -> void:
	_cones.multimesh = null
	for part: Node in _cone_parts:
		if is_instance_valid(part):
			part.queue_free()
	_cone_parts.clear()
	if not _cones_on:
		return
	var spacing: float = cone_spacing_of(track)
	if spacing < 0.0:
		_place_cones()
		return
	if guide.gate_s.size() < 2:
		return
	# A lattice structure is flown in three dimensions inside one spot: a ground trail of cones says nothing there.
	for entry: Variant in track.get("route", []):
		if entry is Dictionary and entry.get("plane") is Dictionary:
			return
	var cone_id: String = ""
	for id: String in CONE_IDS:
		if catalog.has(id) and catalog.scene(id) != null:
			cone_id = id
			break
	if cone_id == "":
		return
	var source: Node3D = catalog.instantiate(cone_id)
	var meshes: Array = catalog.mesh_instances(source)
	if meshes.is_empty():
		source.free()
		return
	var mi: MeshInstance3D = meshes[0]
	var local: Transform3D = catalog._transform_in(mi, source)
	var hint: float = scale_hint()
	# One saucer cone every grid step (or the track's own spacing) along the ground track of the line, clear of
	# the gates.
	var marks: PackedVector3Array = guide.ground_marks(spacing if spacing > 0.0 else maxf(hint, 0.6), maxf(hint * 0.8, 0.5))
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mi.mesh
	mm.instance_count = marks.size()
	for i: int in marks.size():
		var p: Vector3 = marks[i]
		p.y = ground_at(p)
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p) * local)
	_cones.multimesh = mm
	source.free()


# The track's own cones, as they stand on the reference course (colour = cone type), set on the ground.
func _place_cones() -> void:
	var by_id: Dictionary = {}
	for c: Variant in track.get("cones", []):
		if c is Dictionary and c.get("pos") is Array:
			var id: String = str((c as Dictionary).get("id", CONE_IDS[0]))
			if not by_id.has(id):
				by_id[id] = []
			(by_id[id] as Array).append(Game.vec3(c["pos"]))
	for id: String in by_id:
		var use: String = id if catalog.has(id) and catalog.scene(id) != null else CONE_IDS[0]
		if not catalog.has(use) or catalog.scene(use) == null:
			continue
		var source: Node3D = catalog.instantiate(use)
		var points: Array = by_id[id]
		for mi: MeshInstance3D in catalog.mesh_instances(source):
			var local: Transform3D = catalog._transform_in(mi, source)
			var mm: MultiMesh = MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mi.mesh
			mm.instance_count = points.size()
			for i: int in points.size():
				var p: Vector3 = points[i]
				p.y = ground_at(p)
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p) * local)
			var part: MultiMeshInstance3D = MultiMeshInstance3D.new()
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			part.multimesh = mm
			_cones.add_child(part)
			_cone_parts.append(part)
		source.free()


func _make_pad() -> Node3D:
	# Start pad marker: a flat disc with an arrow along the take-off direction (-Z). Unit size = 1 grid step.
	var pad: Node3D = Node3D.new()
	pad.name = "StartPad"
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.1, 0.95, 0.45, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var disc: MeshInstance3D = MeshInstance3D.new()
	var ring: TorusMesh = TorusMesh.new()
	ring.inner_radius = 0.26
	ring.outer_radius = 0.32
	ring.rings = 32
	ring.ring_segments = 6
	disc.mesh = ring
	disc.scale = Vector3(1, 0.15, 1)
	disc.material_override = mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pad.add_child(disc)
	var arrow: MeshInstance3D = MeshInstance3D.new()
	var prism: PrismMesh = PrismMesh.new()
	prism.size = Vector3(0.3, 0.42, 0.012)
	arrow.mesh = prism
	arrow.rotation = Vector3(-PI * 0.5, 0, 0)
	arrow.position = Vector3(0, 0.006, -0.05)
	arrow.material_override = mat
	arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pad.add_child(arrow)
	return pad


# ---------------------------------------------------------------------------------------------------- racing

static func _vec9(xf: Transform3D, scl: Vector3) -> Array:
	var e: Vector3 = xf.basis.orthonormalized().get_euler()
	return [xf.origin.x, xf.origin.y, xf.origin.z, e.x, e.y, e.z, scl.x, scl.y, scl.z]


func can_race() -> bool:
	return checkpoints().size() >= 2


# What a track needs to be a race of the game itself, with the game's own gates (owner 2026-12-25: "both the mod and un
# moded game should be able to run an export. the vanilla should just ignore the extra data"). An exported file carries
# these fields next to the mod's own: the game reads these, the mod reads the others.
# `gp_gate` is the game's gate that stands on the ground (1.967 m high, opening 1.57 x 1.52 m): used for an upright,
# about square opening of 5 inch size that stands on the ground or on another such gate. `custom_gate` is the floating frame of the
# game's editor (2 x 2 m), for all the others: flags, dives, cubes in the air. Both are flown towards their +Z.
const GP_HIGH: float = 1.9665
const GP_WIDE: float = 2.4087
const GP_OPEN: float = 1.569
const GP_FIT: float = 1.472                 # An opening this high (it reaches a little into the frame) = scale 1.

func game_fields(of: Dictionary) -> Dictionary:
	var shown: Dictionary = track
	track = of
	var cps: Array = checkpoints()
	var spawn: Array = _vec9(spawn_transform(), Vector3.ONE)
	var ground: float = tracks.zone_ground(zone_id())
	track = shown
	var order: Array = range(cps.size())
	order.sort_custom(func(a: int, b: int) -> bool: return cps[a]["pos"].y < cps[b]["pos"].y or (cps[a]["pos"].y == cps[b]["pos"].y and a < b))
	var solid: Array = []                    # [base, scale, sideways, slot] of the standing gates
	var stands: Dictionary = {}
	for i: int in order:
		var cp: Dictionary = cps[i]
		var size: Vector2 = cp["size"]
		var x: Vector3 = (cp["xf"] as Transform3D).basis.x
		if bool(cp["flag"]) or int(cp["shape"]) % 10 != int(SHAPE_CODE["rect"]) or (cp["xf"] as Transform3D).basis.y.y < 0.995 or absf(size.x / size.y - 1.08) > 0.13:
			continue
		var s: float = size.y / GP_FIT
		if s < 0.9:
			continue                             # a whoop or micro gate: the big frame is too thick at that size
		var base: Vector3 = (cp["pos"] as Vector3) - Vector3(0.0, size.y * 0.5, 0.0)
		var held: bool = absf(base.y - ground) < 0.12 * s
		var free: bool = true
		for g: Array in solid:
			var d: Vector3 = base - (g[0] as Vector3)
			var flat: float = Vector2(d.x, d.z).length()
			if flat < 0.25 * s and absf(d.y - GP_HIGH * float(g[1])) < 0.12 * s:
				held = true
			elif absf(d.y) < GP_HIGH * s * 0.9 and flat < (GP_WIDE + GP_OPEN) * 0.5 * maxf(s, float(g[1])) * 0.98:
				# The other frame would stand in this opening (or it is the same one, passed twice). Gates in a row are fine.
				free = free and absf(x.dot(g[2])) > 0.9 and absf(d.dot(cp["dir"])) > 0.6 * s
		if held and free:
			solid.append([base, s, x])
			stands[i] = [base, s]
	var gates: Array = []
	for i: int in cps.size():
		var xf: Transform3D = cps[i]["xf"]
		if stands.has(i):
			gates.append({"type": "gp_gate", "transform": _vec9(Transform3D(xf.basis, stands[i][0]), Vector3.ONE * float(stands[i][1]))})
		else:
			gates.append({"type": "custom_gate", "transform": _vec9(xf, Vector3(cps[i]["size"].x * 0.5, cps[i]["size"].y * 0.5, 1.0))})
	for v: Array in [spawn] + gates.map(func(g: Dictionary) -> Array: return g["transform"]):
		for k: int in v.size():
			v[k] = snappedf(float(v[k]), 0.0001)
	return {"map_id": Game.MAP_NAME, "vehicle_id": str(tracks.drone_of(of).get("vehicle", "")), "author_time_ms": 0,
			"data": {"version": "1", "spawn_point": spawn, "gates": gates}}


# The record the game's TrackHandler.load_dynamic_track() expects.
func dynamic_track() -> Dictionary:
	var gates: Array = []
	for cp: Dictionary in checkpoints():
		var size: Vector2 = cp["size"]
		var code: int = int(cp["shape"])
		# + 100: a flag passed like a one-sided gate; its checkpoint lights the cloth's edge (flag_outline) instead of
		# a rectangle (owner 2026-12-19, racing only - the editor keeps the rectangle).
		if bool(cp.get("flag", false)) and flag_outline(int(cp.get("item", -1))) != null:
			code += 100
		gates.append({"type": CHECKPOINT_TYPE, "transform": _vec9(cp["xf"], Vector3(size.x, size.y, float(code)))})
	var best: int = tracks.best_ms(str(track.get("id")))
	return {
		"id": str(track.get("id")), "name": str(track.get("name", "Track")), "laps": maxi(int(track.get("laps", 3)), 1),
		"medals": [], "hidden": false, "vehicle_id": "",
		"personal_best": {"time_ms": best} if best > 0 else null,
		"world_record": null,
		"data": {"version": "1", "spawn_point": _vec9(spawn_transform(), Vector3.ONE), "gates": gates},
	}
