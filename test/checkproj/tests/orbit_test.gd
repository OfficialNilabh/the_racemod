extends SceneTree
# The player turns, pans and zooms the menu's view at every built-in track (views from camera_test.gd, map_kowloon/out/flights.json):
# the camera must not pass through anything and must not leap.
const Nav = preload("res://racemod/camera_nav.gd")
const Overview = preload("res://racemod/overview.gd")
const Game = preload("res://racemod/game.gd")

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	var root: String = ProjectSettings.globalize_path("res://").path_join("../../godot/racemod/")
	var nav: RefCounted = Nav.new()
	nav.open(root + "map/nav.bin")
	var zones: Dictionary = Game.read_json(root + "map/zones.json")["zones"]
	var o: Control = Overview.new()
	o.size = Vector2(1920, 1080)
	get_root().add_child(o)
	o.set_process(false)
	o.nav = nav
	o.solid = true
	o.set_active(true)
	var dt: float = 1.0 / 120.0
	var rows: Array = []
	for v: Dictionary in Game.read_json(root + "../../map_kowloon/out/flights.json")["views"]:
		var z: Dictionary = zones[v["zone"]]
		var lo: Vector3 = Game.vec3(z["bounds"]["min"])
		var hi: Vector3 = Game.vec3(z["bounds"]["max"])
		o.set_limits(lo - Vector3(5, 0, 5), hi + Vector3(5, 0, 5), 1.0, 220.0)
		o.fly_to(Game.vec3(v["pos"]), Game.vec3(v["look"]), float(v["fov"]), true)
		var last: Vector3 = o._pos
		var asked: float = 0.0
		var got: float = 0.0
		var most: float = 0.0
		var through: int = 0
		var least: float = 99.0
		var stuck: int = 0
		var at_through: int = -1
		var at_most: int = -1
		var note: String = ""
		for k: int in 900:
			var natural: float = 0.0
			if k < 400:
				o.orbit(Vector2(2.5, 0.0))
				natural = deg_to_rad(1.0) * o._dist
			elif k < 460:
				o.orbit(Vector2(0.0, -1.2))
				natural = deg_to_rad(0.48) * o._dist
			elif k < 700:
				o.orbit(Vector2(-4.0, 0.0))
				natural = deg_to_rad(1.6) * o._dist
			elif k < 760:
				if k % 10 == 0:
					o.zoom(1.0)
				natural = o._dist * 0.15
			elif k < 820:
				o.pan(Vector2(6.0, 3.0))
				natural = o._dist * 0.02
			elif k < 860:
				if k % 10 == 0:
					o.zoom(-1.0)
				natural = o._dist * 0.15
			o._process(dt)
			var p: Vector3 = o._pos
			var step: float = p.distance_to(last)
			if k >= 1 and nav.room(last, p, 0.1) <= 0.0:
				through += 1
				if through == 1:
					at_through = k
			if step - natural > most:
				most = step - natural
				at_most = k
				note = "%s -> %s, shown %.1f of %.1f, target %s" % [last, p, o._shown, o._dist, o._target]
			least = minf(least, nav.clear(p))
			if k < 400:
				asked += natural
				got += step
				if step < natural * 0.1:
					stuck += 1
			last = p
		rows.append([most, through, least, stuck, v["zone"], "%s  leap at %d, through at %d  %s" % [v["id"], at_most, at_through, note], o._dist])
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	for r: Array in rows.slice(0, 30):
		print("leap %.2f m, through %d, room %.2f, stood still %d of 400 frames  %s %s" % r.slice(0, 6))
	rows.sort_custom(func(a: Array, b: Array) -> bool: return a[3] > b[3])
	for r: Array in rows.slice(0, 12):
		print("still: leap %.2f m, through %d, room %.2f, stood still %d of 400 frames  %s %s" % r.slice(0, 6))
	print("places ", rows.size(), ", through things ", rows.filter(func(r: Array) -> bool: return r[1] > 0).size(), ", stood still over 100 frames ", rows.filter(func(r: Array) -> bool: return r[3] > 100).size())
	quit()
