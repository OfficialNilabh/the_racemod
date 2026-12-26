extends SceneTree
# Menu camera without the game: a view for every built-in track, and the flights between them in library order and at random.
# Prints times and the least room (map and track pieces) of every flight; writes the views for plots.
const Nav = preload("res://racemod/camera_nav.gd")
const Game = preload("res://racemod/game.gd")

func _init() -> void:
	var root: String = ProjectSettings.globalize_path("res://").path_join("../../godot/racemod/")
	var nav: RefCounted = Nav.new()
	var t0: int = Time.get_ticks_usec()
	print("open ", nav.open(root + "map/nav.bin"), " ", (Time.get_ticks_usec() - t0) / 1000, " ms")
	var zones: Dictionary = Game.read_json(root + "map/zones.json")["zones"]
	var gates: Dictionary = {}
	var cat: Variant = Game.read_json(root + "gates/catalog.json")["gates"]
	for g: Variant in cat:
		if g is Dictionary:
			gates[g["id"]] = g
		else:
			gates[g] = cat[g]
	var views: Array = []
	var slow: int = 0
	for f: String in Game.read_json(root + "tracks/index.json"):
		var t: Dictionary = Game.read_json(root + "tracks/" + f)
		var z: Dictionary = zones[t["zone"]]
		var lo: Vector3 = Game.vec3(z["bounds"]["min"])
		var hi: Vector3 = Game.vec3(z["bounds"]["max"])
		var c: Vector3 = Vector3((lo.x + hi.x) * 0.5, float(z["ground_y"]), (lo.z + hi.z) * 0.5)
		var pts: PackedVector3Array = PackedVector3Array()
		var boxes: Array = []
		for it: Dictionary in t["items"]:
			var p: Vector3 = Game.vec3(it["pos"]) + c
			var a: Array = gates[it["gate"]]["aabb"]
			var b: Basis = Basis(Vector3.UP, deg_to_rad(float(it["yaw"]))) * Basis(Vector3.RIGHT, deg_to_rad(float(it.get("pitch", 0.0))))
			boxes.append([Transform3D(b, p), AABB(Vector3(a[0], a[1], a[2]), Vector3(a[3] - a[0], a[4] - a[1], a[5] - a[2]))])
			for k: int in 8:
				pts.append((boxes[-1][0] as Transform3D) * (boxes[-1][1] as AABB).get_endpoint(k))
		pts.append(Game.vec3(t["spawn"]["pos"]) + c)
		var faces: Array = []
		var known: Dictionary = {}
		for r: Dictionary in t["route"]:
			var it: Dictionary = t["items"][int(r["item"])]
			var ops: Array = gates[it["gate"]].get("openings", [])
			var op: Dictionary = r["plane"] if r.get("plane") is Dictionary else (ops[mini(int(r.get("opening", 0)), ops.size() - 1)] if not ops.is_empty() else {"center": [1.5, 1.8, 0], "normal": [0, 0, -1], "size": [1.7, 2.2]})
			var xf: Transform3D = boxes[int(r["item"])][0]
			var mid: Vector3 = xf * Game.vec3(op["center"])
			if not known.has(mid.snapped(Vector3.ONE * 0.05)):
				known[mid.snapped(Vector3.ONE * 0.05)] = true
				faces.append([mid, (xf.basis * Game.vec3(op["normal"])).normalized(), Vector2(op["size"][0], op["size"][1]).length() * 0.35])
		var side: Vector3 = Game.vec3(z["camera"]["pos"]) - Game.vec3(z["camera"]["look_at"])
		var hint: float = {"5inch": 3.0, "micro": 1.524, "whoop": 0.3048}[t["class"]]
		t0 = Time.get_ticks_usec()
		var v: Dictionary = nav.best_view(pts, faces, float(z["ground_y"]), atan2(side.x, side.z), 55.0, 16.0 / 9.0, Rect2(-0.68, -0.78, 1.15, 1.62), 2.0 + hint * 3.0, z.has("ceiling"), Vector3(0.3, 0.6, 0.4))
		var ms: float = (Time.get_ticks_usec() - t0) / 1000.0
		slow = maxi(slow, int(ms))
		if v.is_empty():
			print("NO VIEW ", t["id"], " ", t["zone"])
			continue
		var front: float = nav._front(faces, v["pos"], atan2(v["pos"].x - v["look"].x, v["pos"].z - v["look"].z), (v["pos"] - v["look"]).normalized())
		var off: Vector3 = v["pos"] - v["look"]
		v.merge({"id": t["id"], "zone": t["zone"], "boxes": boxes, "ms": ms, "turn": rad_to_deg(wrapf(atan2(off.x, off.z) - atan2(side.x, side.z), -PI, PI)), "lean": rad_to_deg(asin(off.y / off.length())), "dist": off.length()})
		views.append(v)
		v["front"] = front
		if true:
			print("%-42s %-8s front %.2f seen %.2f fov %.0f dist %.1f turn %.0f lean %.0f room %.1f  %.1f ms" % [t["id"], t["zone"], front, v["seen"], v["fov"], v["dist"], v["turn"], v["lean"], nav.clear(v["pos"]), ms])
	print("views ", views.size(), " slowest ", slow, " ms")
	var worst: Array = []
	var times: Array = []
	var pairs: Array = []
	for i: int in views.size():
		pairs.append([i, (i + 1) % views.size()])
	seed(3)
	for k: int in 260:
		pairs.append([randi() % views.size(), randi() % views.size()])
	var out: Array = []
	for pr: Array in pairs:
		if pr[0] == pr[1]:
			continue
		var a: Dictionary = views[pr[0]]
		var b: Dictionary = views[pr[1]]
		t0 = Time.get_ticks_usec()
		nav.put_pieces(b["boxes"])
		var t1: int = Time.get_ticks_usec()
		var way: PackedVector3Array = nav.path(a["pos"], b["pos"])
		times.append([(Time.get_ticks_usec() - t0) / 1000.0, (t1 - t0) / 1000.0, a["id"], b["id"]])
		var least: float = 99.0
		var at: Vector3 = Vector3.ZERO
		var length: float = 0.0
		for i: int in way.size() - 1:
			length += way[i].distance_to(way[i + 1])
			for s: int in 6:
				var u: float = float(s) / 6.0
				var p: Vector3 = way[i].lerp(way[i + 1], u) if way.size() < 4 else way[i].cubic_interpolate(way[i + 1], way[maxi(i - 1, 0)], way[mini(i + 2, way.size() - 1)], u)
				var r: float = nav.clear(p)
				if r < least:
					least = r
					at = p
		nav.lift_pieces()
		worst.append([least, a["zone"], b["zone"], a["id"], b["id"], at, length / (a["pos"] as Vector3).distance_to(b["pos"])])
		var flat: Array = []
		for p: Vector3 in way:
			flat.append([snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)])
		out.append({"a": a["id"], "b": b["id"], "way": flat})
	worst.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	times.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	for w: Array in worst.slice(0, 14):
		print("room %.2f  %s -> %s  %s -> %s at %s, %.2f x straight" % w)
	for w: Array in times.slice(0, 5):
		print("%.1f ms (pieces %.1f)  %s -> %s" % w)
	print("flights ", worst.size(), " median time ", times[times.size() / 2][0], " ms, under 0.5 m: ", worst.filter(func(w: Array) -> bool: return w[0] < 0.5).size())
	var f2: FileAccess = FileAccess.open(root + "../../map_kowloon/out/flights.json", FileAccess.WRITE)
	f2.store_string(JSON.stringify({"flights": out, "views": views.map(func(v: Dictionary) -> Dictionary: return {"id": v["id"], "zone": v["zone"], "pos": Game.arr3(v["pos"]), "look": Game.arr3(v["look"]), "fov": v["fov"]})}))
	quit()
