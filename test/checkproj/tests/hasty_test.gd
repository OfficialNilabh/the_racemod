extends SceneTree
# The player turns, zooms and pans while the camera is still flying to the next track (views from camera_test.gd): the camera must
# not leap (one step far bigger than the ones round it), not pass through anything, and not end up right at the middle of the view.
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
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var dt: float = 1.0 / 90.0
	var leaps: int = 0
	var worst: float = 0.0
	var through: int = 0
	var dives: int = 0
	var runs: int = 0
	var views: Array = Game.read_json(root + "../../map_kowloon/out/flights.json")["views"]
	for turn: int in 8:
		for i: int in views.size():
			var v: Dictionary = views[i]
			var z: Dictionary = zones[v["zone"]]
			o.set_limits(Game.vec3(z["bounds"]["min"]) - Vector3(5, 0, 5), Game.vec3(z["bounds"]["max"]) + Vector3(5, 0, 5), 1.0, 220.0)
			o.fly_to(Game.vec3(v["pos"]), Game.vec3(v["look"]), float(v["fov"]), false)
			var wanted: float = o._goal_dist
			var begin: int = rng.randi_range(5, 130)
			var kind: int = rng.randi_range(0, 3)
			var drag: Vector2 = Vector2(rng.randf_range(-6.0, 6.0), rng.randf_range(-1.0, 1.0))
			var steps: Array = []
			var at: Array = [o._pos]
			var hit: bool = false
			for k: int in begin + 170:
				if k >= begin and k < begin + 90:
					if kind == 0 or kind == 3:
						o.orbit(drag)
					if kind == 1 and k % 9 == 0:
						o.zoom(1.0 if drag.x > 0.0 else -1.0)
					if kind == 2:
						o.pan(drag)
					if kind == 3 and k % 14 == 0:
						o.zoom(-1.0)
				o._process(dt)
				var a: Vector3 = at[-1]
				var b: Vector3 = o.camera.global_position
				steps.append(a.distance_to(b))
				if not hit and k > 0 and maxf(a.y, b.y) < 97.9 and a.distance_to(b) > 0.001 and nav.room(a, b, 0.02) <= 0.0:
					hit = true
					print("  through: %s frame %d (began %d, kind %d) %s  %s -> %s  step %.2f clear %.2f %.2f before %.2f  flying %s t %s dist %.1f shown %.1f" % [("line clear %.2f of %d points, least %.2f" % [_line(o, nav), (o._flight.get("pts", []) as PackedVector3Array).size(), _least(o, nav)]) if o.is_flying() else "", k, begin, kind, v["id"], a, b, a.distance_to(b), nav.clear(a), nav.clear(b), nav.clear(at[maxi(at.size() - 2, 0)]), o.is_flying(), str(o._flight.get("t", "")).left(5) + "/" + str(o._flight.get("time", "")).left(5), o._dist, o._shown])
				at.append(b)
			runs += 1
			through += int(hit)
			if kind == 0 and o._goal_dist < wanted * 0.45:
				dives += 1
			for k: int in range(1, steps.size() - 1):
				var spike: float = steps[k] - 2.0 * maxf(steps[k - 1], steps[k + 1])
				if spike > 0.5:
					leaps += 1
					print("  leap %.2f m at frame %d (began %d, kind %d) %s  steps %s  at %s" % [steps[k], k, begin, kind, v.get("id", v["zone"]), str(steps.slice(maxi(k - 3, 0), k + 4)), str(at.slice(k - 1, k + 4))])
					if false:
						worst = steps[k]
						print("  leap %.2f m at frame %d (began %d, kind %d) %s" % [steps[k], k, begin, kind, v.get("id", v["zone"])])
	print("runs %d: leaps %d (worst %.2f m), through things %d, dives %d" % [runs, leaps, worst, through, dives])
	quit()

func _line(o: Control, nav: RefCounted) -> float:
	var best: float = 99.0
	var out: float = 0.0
	var pts: PackedVector3Array = o._flight["pts"]
	for i: int in pts.size() - 1:
		var q: Vector3 = Geometry3D.get_closest_point_to_segment(o._pos, pts[i], pts[i + 1])
		if q.distance_to(o._pos) < best:
			best = q.distance_to(o._pos)
			out = nav.clear(q)
	return out

func _least(o: Control, nav: RefCounted) -> float:
	var out: float = 99.0
	for p: Vector3 in o._flight["pts"]:
		out = minf(out, nav.clear(p))
	return out
