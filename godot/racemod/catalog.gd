extends RefCounted
# Gate catalogue: what can be placed (res://racemod/gates/catalog.json), plus cached scenes, collision shapes,
# icons and the ghost material used while placing.

const Game = preload("res://racemod/game.gd")
const CATALOG_PATH: String = "res://racemod/gates/catalog.json"
const GHOST_SHADER: Shader = preload("res://racemod/ghost.gdshader")

const CLASS_LABEL: Dictionary = {"5inch": "5 inch", "micro": "3 inch", "whoop": "Whoop", "diy": "DIY"}
const CLASS_ORDER: Array = ["5inch", "micro", "whoop", "diy"]
# Physics layer the placed objects are on besides the world layer, so the editor can pick them alone.
const ITEM_LAYER: int = 1 << 19

# How much sunlight comes through to the side facing away from the sun, by family: thin cloth glows, printed covers over
# a frame less; steel, foam, boards and air-filled PVC not at all. Without it a pink flag is plum from its shaded side.
# These take no shadows (they still cast them): cloth a few mm thick shadows its own far side up close and not from
# further away, which showed as a step in the colour that moved with the camera.
const LIGHT_THROUGH: Dictionary = {"Race gate sets": 0.6, "Pipe-and-banner gates": 0.6, "Stack modules, towers and ladders": 0.6,
		"Dive, launch, hurdle and combination gates": 0.6, "Pop-up gates and cubes": 0.6, "Rod arches and tunnel": 0.6,
		"Ring, hoop and keyhole gates": 0.6, "Flags, poles and cones": 0.6, "Box-frame show gates": 0.5, "Truss gates": 0.5,
		"Hub-corner light gates": 0.4, "Neon and LED frame gates": 0.4}

var gates: Dictionary = {}
var order: Array = []
var families: Array = []

var _scenes: Dictionary = {}
var _shapes: Dictionary = {}
var _icons: Dictionary = {}
var _ghost_materials: Dictionary = {}


var lattice: Dictionary = {}


func load_catalog() -> bool:
	var data: Variant = Game.read_json(CATALOG_PATH)
	if not (data is Dictionary) or not (data.get("gates") is Array):
		push_warning("[racemod] gate catalogue missing: " + CATALOG_PATH)
		return false
	for entry: Variant in data["gates"]:
		if not (entry is Dictionary) or not entry.has("id"):
			continue
		var id: String = str(entry["id"])
		gates[id] = entry
		order.append(id)
		var family: String = str(entry.get("family", "Other"))
		if not families.has(family):
			families.append(family)
	# Shared cube frames: kits, joint classes and each lattice piece's edges (course.gd draws them; plain data so
	# another engine can read the same file).
	if data.get("lattice") is Dictionary:
		lattice = data["lattice"]
	return not gates.is_empty()


func has(id: String) -> bool:
	return gates.has(id)


func info(id: String) -> Dictionary:
	return gates.get(id, {})


func kind(id: String) -> String:
	return str(info(id).get("kind", "gate"))


func openings(id: String) -> Array:
	var o: Variant = info(id).get("openings", [])
	if o is Array and not (o as Array).is_empty():
		return o
	if one_sided(id):
		return flag_openings(id)
	return o if o is Array else []


# Pieces passed like a one-sided gate beside them (or gone round): flags, and poles (owner 2026-12-18).
func one_sided(id: String) -> bool:
	return kind(id) in ["flag", "pole"]


# Owner 2026-12-18: "make a flag into an one sided gate the passing direction is towards the cloth", with a drawing: a
# square opening right beside the cloth's free edge, as tall as the cloth (its top down to its bottom), about 0.8 as
# wide as tall, the race-order dot in its middle. Flown along the model's -Z (towards the cloth's front, like a gate's
# opening); F flips it. Measured from the model's cloth (the vertices off the pole), the box as a fallback.
var _flag_openings: Dictionary = {}


func flag_openings(id: String) -> Array:
	if _flag_openings.has(id):
		return _flag_openings[id]
	var cloth: Rect2 = flag_cloth(id)
	var h: float = maxf(cloth.size.y, 0.3)
	var w: float = h * 0.8
	var out: Array = [{"center": [cloth.end.x + w * 0.5, cloth.position.y + h * 0.5, 0.0], "normal": [0.0, 0.0, -1.0],
			"up": [0.0, 1.0, 0.0], "size": [w, h], "shape": "rect", "flag": true}]
	_flag_openings[id] = out
	return out


# The cloth in the flag's own x-y plane: x from the pole to the free edge, y from the cloth's bottom to its top.
func flag_cloth(id: String) -> Rect2:
	var box: AABB = aabb(id)
	var top: float = box.end.y
	var lo_y: float = INF
	var hi_y: float = -INF
	var hi_x: float = -INF
	var pole_r: float = 0.07
	for entry: Array in mesh_entries(id):
		var mesh: Mesh = entry[0]
		var xf: Transform3D = entry[1]
		for s: int in mesh.get_surface_count():
			var verts: PackedVector3Array = mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			for v: Vector3 in verts:
				var p: Vector3 = xf * v
				# Off the pole and above any foot: the cloth.
				if p.x < pole_r or p.y < top * 0.08:
					continue
				lo_y = minf(lo_y, p.y)
				hi_y = maxf(hi_y, p.y)
				hi_x = maxf(hi_x, p.x)
	if hi_x == -INF or hi_y - lo_y < 0.2:
		return Rect2(0.0, top * 0.19, box.end.x, top * 0.81)
	return Rect2(0.0, lo_y, hi_x, hi_y - lo_y)


# The cloth's outline for the race highlight (flag_outline.gdshader): the cloth's triangles (vertices off the pole, as
# flag_cloth) laid flat on the flag's x-y plane, rasterised and turned into a distance-to-the-free-edge texture.
# {"rect": Rect2 of the texture in the flag's x-y plane, "sdf": ImageTexture (R = metres from the cloth's free edge
# inside the cloth, <= 0 outside), "line": band width (m), "z": half the cloth's depth with its folds, "mesh": the cloth
# 1 cm off its surface, UV = the texture}. {} when the model has no cloth.
var _flag_outlines: Dictionary = {}


# The cloth itself, lifted 1 cm off its own surface on both sides, for the highlight: the band lies in the folds
# (owner 2026-12-23: "the flags open edge is too straight make it follow the folds"). UV = place in the sdf texture.
# At the free edge it also stands 1 cm out, over the cloth's own edge.
func _outline_mesh(tris: PackedVector3Array, origin: Vector2, size: Vector2, dist: PackedFloat32Array, nx: int, cell: float) -> ArrayMesh:
	var normal: Dictionary = {}                          # rounded place + side of the cloth -> summed normal
	var keys: Array = []
	for t: int in range(0, tris.size(), 3):
		var n: Vector3 = (tris[t + 2] - tris[t]).cross(tris[t + 1] - tris[t])      # clockwise = front face
		for k: int in 3:
			var key: Array = [(tris[t + k] * 5000.0).round(), n.z > 0.0]
			keys.append(key)
			normal[key] = (normal.get(key, Vector3.ZERO) as Vector3) + n
	var verts: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	for i: int in tris.size():
		var v: Vector3 = tris[i]
		var at: int = clampi(int((v.y - origin.y) / cell) * nx + int((v.x - origin.x) / cell), 0, dist.size() - 1)
		verts.append(v + (normal[keys[i]] as Vector3).normalized() * 0.01 + (Vector3(0.01, 0, 0) if dist[at] < 1.5 else Vector3.ZERO))
		uvs.append(Vector2((v.x - origin.x) / size.x, 1.0 - (v.y - origin.y) / size.y))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func flag_outline(id: String) -> Dictionary:
	if _flag_outlines.has(id):
		return _flag_outlines[id]
	var out: Dictionary = {}
	_flag_outlines[id] = out
	var top: float = aabb(id).end.y
	var pole_r: float = 0.07
	var tris: Array = []            # [Vector2, Vector2, Vector2] per cloth triangle
	var solid: PackedVector3Array = PackedVector3Array()   # the same triangles in space
	var z_max: float = 0.0
	var lo: Vector2 = Vector2(INF, INF)
	var hi: Vector2 = Vector2(-INF, -INF)
	for entry: Array in mesh_entries(id):
		var mesh: Mesh = entry[0]
		var xf: Transform3D = entry[1]
		for s: int in mesh.get_surface_count():
			var arrays: Array = mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var count: int = idx.size() if not idx.is_empty() else verts.size()
			for t: int in range(0, count - 2, 3):
				var p: Array = []
				var at: PackedVector3Array = PackedVector3Array()
				var cloth: bool = true
				for k: int in 3:
					var v: Vector3 = xf * verts[idx[t + k] if not idx.is_empty() else t + k]
					if v.x < pole_r or v.y < top * 0.08:
						cloth = false
						break
					p.append(Vector2(v.x, v.y))
					at.append(v)
					z_max = maxf(z_max, absf(v.z))
				if not cloth:
					continue
				tris.append(p)
				solid.append_array(at)
				for q: Vector2 in p:
					lo = lo.min(q)
					hi = hi.max(q)
	if tris.is_empty() or hi.x - lo.x < 0.02 or hi.y - lo.y < 0.1:
		return out
	var w: float = hi.x - lo.x
	var cell: float = clampf(minf(w, hi.y - lo.y) / 40.0, 0.004, 0.02)
	var pad: int = 2
	var nx: int = int(ceil(w / cell)) + pad * 2
	var ny: int = int(ceil((hi.y - lo.y) / cell)) + pad * 2
	var origin: Vector2 = lo - Vector2(pad, pad) * cell
	var inside: PackedByteArray = PackedByteArray()
	inside.resize(nx * ny)
	for p: Array in tris:
		var a: Vector2 = p[0]
		var b: Vector2 = p[1]
		var c: Vector2 = p[2]
		var area: float = (b - a).cross(c - a)
		if absf(area) < 1e-10:
			continue
		var i0: int = maxi(int(floor((minf(a.x, minf(b.x, c.x)) - origin.x) / cell)), 0)
		var i1: int = mini(int(ceil((maxf(a.x, maxf(b.x, c.x)) - origin.x) / cell)), nx - 1)
		var j0: int = maxi(int(floor((minf(a.y, minf(b.y, c.y)) - origin.y) / cell)), 0)
		var j1: int = mini(int(ceil((maxf(a.y, maxf(b.y, c.y)) - origin.y) / cell)), ny - 1)
		for j: int in range(j0, j1 + 1):
			for i: int in range(i0, i1 + 1):
				var q: Vector2 = origin + Vector2(i + 0.5, j + 0.5) * cell
				var w0: float = (b - a).cross(q - a) / area
				var w1: float = (c - b).cross(q - b) / area
				var w2: float = (a - c).cross(q - c) / area
				if w0 >= -1e-6 and w1 >= -1e-6 and w2 >= -1e-6:
					inside[j * nx + i] = 1
	# The cloth runs from the pole to its free edge: fill rows from the pole side, so ties, cords and the triangles
	# left out at the pole do not notch the outline.
	var left: int = nx
	for k: int in nx * ny:
		if inside[k] == 1:
			left = mini(left, k % nx)
	# Only rows that already reach near the pole (the feather's curved top runs away from it: left as it is).
	var near: int = maxi(2, int((nx - pad * 2) * 0.25))
	var at_pole: Array = []
	at_pole.resize(ny)
	for j: int in ny:
		var f0: int = -1
		for i: int in nx:
			if inside[j * nx + i] == 1:
				f0 = i
				break
		at_pole[j] = f0 >= 0 and f0 - left <= near
	for j: int in ny:
		# A short gap at a cord or tie between rows that reach the pole is cloth too.
		if not bool(at_pole[j]):
			var up: bool = false
			var down: bool = false
			for k: int in range(1, maxi(6, ny / 8)):
				up = up or (j + k < ny and bool(at_pole[j + k]))
				down = down or (j - k >= 0 and bool(at_pole[j - k]))
			if up and down:
				at_pole[j] = true
	for j: int in ny:
		var first: int = -1
		var right: int = -1
		for i: int in nx:
			if inside[j * nx + i] == 1:
				right = i
				if first < 0:
					first = i
		if first < 0:
			continue
		var from: int = left if bool(at_pole[j]) else first
		for i: int in range(from, right + 1):
			inside[j * nx + i] = 1
	# Owner 2026-12-19 (sketch): only the cloth's FREE edge lights up - the side away from the pole, from the top tip
	# down to the bottom outer corner - like a gate's edge; not the curved top, the foot or the pole side. The band
	# measures the distance to the outside cells right of each row's last cloth cell (the free edge) only.
	var big: float = 1e6
	var dist: PackedFloat32Array = PackedFloat32Array()
	dist.resize(nx * ny)
	for k: int in nx * ny:
		dist[k] = big
	for j: int in ny:
		var last: int = -1
		for i: int in nx:
			if inside[j * nx + i] == 1:
				last = i
		if last >= 0:
			for i: int in range(last + 1, nx):
				dist[j * nx + i] = 0.0
	# Distance (cells) from every cell to the nearest free-edge cell: two-pass chamfer.
	for j: int in ny:
		for i: int in nx:
			var k: int = j * nx + i
			if dist[k] == 0.0:
				continue
			var m: float = dist[k]
			if i > 0: m = minf(m, dist[k - 1] + 1.0)
			if j > 0: m = minf(m, dist[k - nx] + 1.0)
			if i > 0 and j > 0: m = minf(m, dist[k - nx - 1] + 1.4142)
			if i < nx - 1 and j > 0: m = minf(m, dist[k - nx + 1] + 1.4142)
			dist[k] = m
	for j: int in range(ny - 1, -1, -1):
		for i: int in range(nx - 1, -1, -1):
			var k: int = j * nx + i
			if dist[k] == 0.0:
				continue
			var m: float = dist[k]
			if i < nx - 1: m = minf(m, dist[k + 1] + 1.0)
			if j < ny - 1: m = minf(m, dist[k + nx] + 1.0)
			if i < nx - 1 and j < ny - 1: m = minf(m, dist[k + nx + 1] + 1.4142)
			if i > 0 and j < ny - 1: m = minf(m, dist[k + nx - 1] + 1.4142)
			dist[k] = m
	var img: Image = Image.create(nx, ny, false, Image.FORMAT_RF)
	for j: int in ny:
		for i: int in nx:
			# Image rows run top-down, the plane's y up. Half a cell in: the edge sits between the last inside cell
			# and the first outside one. The mesh ends where the cloth ends, so no "outside" is needed here.
			img.set_pixel(i, ny - 1 - j, Color(maxf(dist[j * nx + i] - 0.5, 0.0) * cell, 0, 0))
	out["rect"] = Rect2(origin, Vector2(nx, ny) * cell)
	out["sdf"] = ImageTexture.create_from_image(img)
	out["line"] = clampf(0.15 * w, 0.015, 0.07)
	out["z"] = z_max
	out["mesh"] = _outline_mesh(solid, origin, Vector2(nx, ny) * cell, dist, nx, cell)
	return out


func stack(id: String) -> Dictionary:
	var s: Variant = info(id).get("stack")
	return s if s is Dictionary else {}


func flag_mounts(id: String) -> Array:
	var m: Variant = info(id).get("flag_mounts", [])
	return m if m is Array else []


func aabb(id: String) -> AABB:
	var a: Variant = info(id).get("aabb")
	if a is Array and (a as Array).size() >= 6:
		var lo: Vector3 = Vector3(float(a[0]), float(a[1]), float(a[2]))
		var hi: Vector3 = Vector3(float(a[3]), float(a[4]), float(a[5]))
		return AABB(lo, hi - lo)
	return AABB(Vector3(-0.5, 0.0, -0.5), Vector3(1.0, 1.0, 1.0))


func scene(id: String) -> PackedScene:
	if _scenes.has(id):
		return _scenes[id]
	var path: String = str(info(id).get("scene", ""))
	var packed: PackedScene = null
	if path != "" and ResourceLoader.exists(path):
		packed = load(path) as PackedScene
	if packed == null:
		push_warning("[racemod] gate scene missing: %s (%s)" % [id, path])
	_scenes[id] = packed
	_light_through(id, packed)
	return packed


func _light_through(id: String, packed: PackedScene) -> void:
	var amount: float = float(LIGHT_THROUGH.get(str(info(id).get("family", "")), 0.0))
	if packed == null or amount <= 0.0 or kind(id) in ["cone", "pole", "pylon"]:
		return
	var node: Node = packed.instantiate()
	for mi: MeshInstance3D in mesh_instances(node):
		for s: int in mi.mesh.get_surface_count() if mi.mesh != null else 0:
			var mat: BaseMaterial3D = mi.mesh.surface_get_material(s) as BaseMaterial3D
			if mat != null:
				mat.backlight_enabled = true
				mat.backlight = Color(amount, amount, amount)
				mat.disable_receive_shadows = true
	node.free()


func icon(id: String) -> Texture2D:
	if _icons.has(id):
		return _icons[id]
	var path: String = str(info(id).get("icon", ""))
	var tex: Texture2D = null
	if path != "" and ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_icons[id] = tex
	return tex


# A visual instance of the gate (no collision). Falls back to a plain box of the catalogue size, so a missing
# model never breaks a track.
func instantiate(id: String, mirrored: bool = false) -> Node3D:
	var packed: PackedScene = scene(id)
	if packed != null:
		var node: Node3D = packed.instantiate() as Node3D
		if node != null:
			if mirrored:
				for mi: MeshInstance3D in mesh_instances(node):
					if mi.mesh != null:
						mi.mesh = mirrored_mesh(id + "/" + str(mi.name), mi.mesh)
			return node
	var box: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	var bounds: AABB = aabb(id)
	mesh.size = bounds.size
	box.mesh = mesh
	box.position = bounds.get_center()
	var holder: Node3D = Node3D.new()
	holder.add_child(box)
	return holder


# The model's meshes for instanced drawing (owner 2026-12-17: "use instances where possible i should be able to put
# 100s of gates and stuff without losing a lot of fps"): [[mesh with its materials, transform in the model, cast
# shadow setting, material override]] per mesh of the model, cached per id (mirrored copies apart).
var _mesh_entries: Dictionary = {}


func mesh_entries(id: String, mirrored: bool = false) -> Array:
	var key: String = id + ("|m" if mirrored else "")
	if _mesh_entries.has(key):
		return _mesh_entries[key]
	var out: Array = []
	var packed: PackedScene = scene(id)
	if packed != null:
		var node: Node3D = instantiate(id, mirrored)
		for mi: MeshInstance3D in mesh_instances(node):
			if mi.mesh == null or not mi.visible:
				continue
			var mesh: Mesh = mi.mesh
			var overridden: bool = false
			for s: int in mesh.get_surface_count():
				if mi.get_surface_override_material(s) != null:
					overridden = true
			if overridden:
				mesh = mesh.duplicate()
				for s: int in mesh.get_surface_count():
					var m: Material = mi.get_surface_override_material(s)
					if m != null:
						mesh.surface_set_material(s, m)
			out.append([mesh, _transform_in(mi, node), mi.cast_shadow, mi.material_override])
		node.free()
	_mesh_entries[key] = out
	return out


static func mesh_instances(node: Node, out: Array = []) -> Array:
	if node is MeshInstance3D:
		out.append(node)
	for child: Node in node.get_children():
		mesh_instances(child, out)
	return out


var _mirrored: Dictionary = {}


# The mesh mirrored left-right in its own space (x -> -x), with the triangle winding turned so faces still point
# out. A real mirrored copy instead of a negative scale, which physics does not accept.
func mirrored_mesh(key: String, mesh: Mesh) -> Mesh:
	if _mirrored.has(key):
		return _mirrored[key]
	var out: ArrayMesh = ArrayMesh.new()
	for surface: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(surface)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i: int in verts.size():
			verts[i].x = -verts[i].x
		arrays[Mesh.ARRAY_VERTEX] = verts
		if arrays[Mesh.ARRAY_NORMAL] != null:
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for i: int in normals.size():
				normals[i].x = -normals[i].x
			arrays[Mesh.ARRAY_NORMAL] = normals
		if arrays[Mesh.ARRAY_TANGENT] != null:
			var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
			for i: int in range(0, tangents.size(), 4):
				tangents[i] = -tangents[i]
				tangents[i + 3] = -tangents[i + 3]
			arrays[Mesh.ARRAY_TANGENT] = tangents
		if arrays[Mesh.ARRAY_INDEX] != null:
			var index: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			for i: int in range(0, index.size(), 3):
				var t: int = index[i + 1]
				index[i + 1] = index[i + 2]
				index[i + 2] = t
			arrays[Mesh.ARRAY_INDEX] = index
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(surface))
	_mirrored[key] = out
	return out


# One static body with the gate's real surface as collider, shapes shared between all copies of a gate.
# A small part of the work of getting this model ready to be shown (file, meshes, collision shapes); true when all is done.
# Called while nothing moves (main._warm_up), so showing the track later costs next to nothing.
var _asked: Dictionary = {}


func warm(id: String, mirrored: bool = false) -> bool:
	var path: String = str(info(id).get("scene", ""))
	if path == "":
		return true
	if not _scenes.has(id):
		if not _asked.has(id):
			_asked[id] = ResourceLoader.exists(path) and ResourceLoader.load_threaded_request(path) == OK
			return not _asked[id]
		if not _asked[id]:
			return true
		if ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return false
		var held: Resource = ResourceLoader.load_threaded_get(path)          # held until scene() has it
		scene(id)
		return held == null
	var key: String = id + ("|m" if mirrored else "")
	if not _mesh_entries.has(key):
		mesh_entries(id, mirrored)
		return false
	if not _shapes.has(key):
		_make_shapes(id, null, mirrored)
	return true


func add_collision(id: String, visual: Node3D, mirrored: bool = false) -> StaticBody3D:
	var shape_key: String = id + ("|m" if mirrored else "")
	if not _shapes.has(shape_key):
		_make_shapes(id, visual, mirrored)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1 | ITEM_LAYER
	body.collision_mask = 0
	for pair: Array in _shapes[shape_key]:
		var cs: CollisionShape3D = CollisionShape3D.new()
		cs.shape = pair[0]
		cs.transform = pair[1]
		body.add_child(cs)
	visual.add_child(body)
	return body


func _make_shapes(id: String, visual: Node3D, mirrored: bool) -> void:
	var list: Array = []
	# The item's visual may be an empty holder (its meshes are drawn instanced): read the shapes from the model.
	var src: Node3D = visual
	var temp: bool = visual == null or mesh_instances(visual).is_empty()
	if temp:
		src = instantiate(id, mirrored)
	for mi: MeshInstance3D in mesh_instances(src):
		if mi.mesh == null:
			continue
		var shape: Shape3D = mi.mesh.create_trimesh_shape()
		if shape != null:
			list.append([shape, _transform_in(mi, src)])
	if temp:
		src.free()
	_shapes[id + ("|m" if mirrored else "")] = list


static func _transform_in(node: Node3D, ancestor: Node) -> Transform3D:
	var result: Transform3D = Transform3D.IDENTITY
	var current: Node = node
	while current is Node3D and current != ancestor:
		result = (current as Node3D).transform * result
		current = current.get_parent()
	return result


func ghost_material(color: Color) -> ShaderMaterial:
	var key: String = color.to_html()
	if _ghost_materials.has(key):
		return _ghost_materials[key]
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = GHOST_SHADER
	mat.set_shader_parameter("tint", color)
	_ghost_materials[key] = mat
	return mat


# A see-through copy of the gate, used as the placement preview.
func ghost(id: String, color: Color) -> Node3D:
	var node: Node3D = instantiate(id)
	tint_ghost(node, color)
	return node


func tint_ghost(node: Node3D, color: Color) -> void:
	var mat: ShaderMaterial = ghost_material(color)
	for mi: MeshInstance3D in mesh_instances(node):
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# Ids for the palette, optionally limited to one drone class, grouped by family in catalogue order.
func palette(class_filter: String) -> Array:
	var groups: Array = []
	for family: String in families:
		var ids: Array = []
		for id: String in order:
			var entry: Dictionary = gates[id]
			if str(entry.get("family", "Other")) != family:
				continue
			# DIY gates suit any class, so they show under every class filter.
			var gate_class: String = str(entry.get("class", ""))
			if class_filter != "" and gate_class != class_filter and gate_class != "diy":
				continue
			ids.append(id)
		if not ids.is_empty():
			groups.append({"family": family, "ids": ids})
	return groups


func first_of_kind(wanted: String, class_filter: String = "") -> String:
	for id: String in order:
		var entry: Dictionary = gates[id]
		if str(entry.get("kind", "")) != wanted:
			continue
		if class_filter != "" and str(entry.get("class", "")) != class_filter:
			continue
		return id
	return ""
