extends Node3D
# Flags in a race (owner 2026-12-18: "there is no sound when the player passes the flag and no indicator too add
# those the player might be prompted to just skip them"). Each turn flag of the stretch being flown shows a pass
# panel like a gate's light: from the pole out to the side the race goes round it, across the way the line flies
# by; the panel itself is invisible on a flag with a cloth, whose cloth edge lights up instead (owner 2026-12-19). Flying through it plays the gate sound (a little higher) and turns its panel off. No on-screen
# text for a flag passed or missed (owner 2026-12-21: "no need for flag missed and other notify like that"): a flag
# left unrounded just goes dark when the next gate is passed. Flags stay untimed: the gates keep the race's timing
# and order.

const Game = preload("res://racemod/game.gd")
const Checkpoint = preload("res://racemod/checkpoint.gd")

# Gap between the pole and the panel (the cloth hangs there), the panel's smallest and largest width, and how far
# it reaches above the flag's top - at 5 inch scale (scale hint 3); smaller classes scale down (owner 2026-12-19
# "some small flags are not active": a whoop's line rounds a mini flag 15 cm off its pole, inside the old 20 cm gap,
# and never crossed the panel).
const GAP: float = 0.2
const MIN_W: float = 3.0
const MAX_W: float = 7.0
const OVER_TOP: float = 1.5

var main: Node
var _panels: Dictionary = {}       # route slot -> pass panel (a checkpoint node)
var _cp_slots: Array = []          # route slots of the timed gates, in TrackHandler's order
var _key: int = 0
var _stretch: Vector2i = Vector2i(-99, 0)
var _pending: Dictionary = {}
var _on_way: Array = []            # route slots of the stretch's flags


func _init() -> void:
	name = "ZRFlags"


func setup(p_main: Node) -> void:
	main = p_main


# Every frame from main: racing = the mod's track is loaded in TrackHandler; next_gate / started as TrackHandler has
# them.
func update_race(racing: bool, next_gate: int, started: bool) -> void:
	if not racing:
		_clear()
		return
	var course: Node3D = main.course
	# Every change of a track builds its line again (this ran the whole track through JSON every frame, 0.2 ms).
	var key: int = hash([course.track.get("id"), course.guide.get("builds"), course.guide.get("version")])
	if key != _key:
		if not _build():
			return
		_key = key
		_stretch = Vector2i(-99, 0)
	var now: Vector2i = Vector2i(next_gate, 1 if started else 0)
	if now == _stretch:
		return
	_stretch = now
	_activate(next_gate, started)


func _clear() -> void:
	for p: Variant in _panels.values():
		if is_instance_valid(p):
			(p as Node).queue_free()
	_panels.clear()
	_cp_slots.clear()
	_pending.clear()
	_on_way.clear()
	_key = 0
	_stretch = Vector2i(-99, 0)


func _build() -> bool:
	var course: Node3D = main.course
	var specs: Array = panel_specs(course)
	if specs.is_empty() and (course.guide.get("node_s") as PackedFloat32Array).size() != course.path_nodes().size():
		return false
	_clear()
	for nd: Dictionary in course.path_nodes():
		if str(nd.get("type", "cp")) == "cp":
			_cp_slots.append(int(nd.get("slot", -1)))
	for sp: Dictionary in specs:
		var panel: Node3D = Node3D.new()
		panel.set_script(Checkpoint)
		panel.transform = sp["xf"]
		panel.scale = Vector3(float(sp["w"]), float(sp["h"]), 1.0)
		# Owner 2026-12-19: in a race the flag's cloth edge lights up instead of the rectangle (course.flag_outline);
		# poles and flags without a cloth keep the panel's band.
		panel.set("outline", course.call("flag_outline", int(sp["item"])))
		panel.set("lights_only", main.laps != null and main.laps.in_replay())
		add_child(panel)
		_panels[int(sp["slot"])] = panel
	return true


# The pass panel of every flag on the shown course: {slot, item, xf (unscaled, +z = the way it is flown), w, h,
# s (where on the lap the line passes it)}. The race (above) and the test pilot (test/ai/ai_run.gd) use the same panels.
static func panel_specs(course: Node3D) -> Array:
	var out: Array = []
	var guide: Node3D = course.guide
	var nodes: Array = course.path_nodes()
	var node_s: PackedFloat32Array = guide.get("node_s")
	if node_s.size() != nodes.size():
		return out
	var hint: float = float(course.call("scale_hint"))
	var k: float = clampf(hint / 3.0, 0.08, 1.0)
	var gap: float = GAP * k
	var min_w: float = maxf(MIN_W * k, 0.5)
	var max_w: float = maxf(MAX_W * k, 1.5)
	var cps_before: int = 0
	for i: int in nodes.size():
		var nd: Dictionary = nodes[i]
		if str(nd.get("type", "cp")) == "cp":
			cps_before += 1
			continue
		if str(nd.get("type", "cp")) != "mark" or node_s[i] < 0.0:
			continue
		var s: float = _closest_s(guide, nd["pos"], node_s[i], hint, cps_before - 1)
		var at: Vector3 = guide.call("point_at", s)
		var t: Vector3 = (guide.call("point_at", s + 0.6) as Vector3) - (guide.call("point_at", s - 0.6) as Vector3)
		t.y = 0.0
		if t.length() < 1e-3:
			continue
		t = t.normalized()
		var pole: Vector3 = nd["pos"]
		var out_dir: Vector3 = at - pole
		out_dir.y = 0.0
		var reach: float = out_dir.length()
		if reach < 0.25:
			# Kept on the pilot's left = flown past on its right.
			out_dir = t.cross(Vector3.UP) * (1.0 if str(nd.get("side", "left")) == "left" else -1.0)
		out_dir = out_dir.normalized()
		var across: Vector3 = (t - out_dir * t.dot(out_dir))
		if across.length() < 1e-3:
			continue
		across = across.normalized()
		var w: float = clampf(maxf(reach * 2.0, min_w), min_w, max_w)
		var bottom: float = course.ground_at(pole, pole.y + 0.5)
		# Up past the flag's top, and past where the line goes by (a flag between two high gates is still passed
		# on its side, above it).
		var top_y: float = maxf(pole.y + float(nd.get("top", 2.5)) + OVER_TOP * k, at.y + OVER_TOP * k)
		var h: float = maxf(top_y - bottom, 1.0)
		out.append({"slot": int(nd.get("slot", -1)), "item": int(nd.get("item", -1)), "s": s, "w": w, "h": h,
			"xf": Transform3D(Basis(Vector3.UP.cross(across), Vector3.UP, across), Vector3(pole.x, bottom + h * 0.5, pole.z) + out_dir * (gap + w * 0.5))})
	return out


# Where the line passes closest to the pole between the gates before and after the flag (owner 2026-12-19 "some
# small flags are not active"): a flag whose turn the track's shaping points draw has its place in the race order at
# the next point, sometimes metres from where the line rounds it, and its panel stood where the drone never flew.
# Never on a gate's own crossing (AI pilot audit 2026-12-19: a flag mounted beside a gate had its panel in the gate's
# opening; both are crossed in the same physics step, and the panel turned active only after it had been flown through):
# at least a drone's length after the gate before and before the gate after.
# after_gate: the gate before the flag in race order (-1 = the lap's last gate, -2 = find it from s_mark). The race
# lights the flag after that gate (AI pilot audit 2026-12-19: CDRA 2025-27's flag 0.7 m beside gate 3 had its place
# along the line just before the gate, and its panel stood where it was flown through before it turned active).
static func _closest_s(guide: Node3D, pole: Vector3, s_mark: float, hint: float = 3.0, after_gate: int = -2) -> float:
	var pts: PackedVector3Array = guide.get("loop_points")
	var ls: PackedFloat32Array = guide.get("loop_s")
	var gs: PackedFloat32Array = guide.get("gate_s")
	if pts.size() != ls.size() or pts.size() < 2 or gs.is_empty():
		return s_mark
	var lap: float = ls[ls.size() - 1]
	var s0: float = -INF
	var s1: float = INF
	for g: float in gs:
		if g <= s_mark + 1e-3 and g > s0:
			s0 = g
		if g > s_mark + 1e-3 and g < s1:
			s1 = g
	if is_inf(s0):
		s0 = gs[gs.size() - 1] - lap
	if is_inf(s1):
		s1 = gs[0] + lap
	if after_gate >= 0 and after_gate < gs.size():
		s0 = gs[after_gate]
		s1 = gs[after_gate + 1] if after_gate + 1 < gs.size() else gs[0] + lap
	elif after_gate == -1:
		s0 = gs[gs.size() - 1] - lap
		s1 = gs[0]
	var keep: float = minf(maxf(0.4 * hint, 0.3), (s1 - s0) * 0.3)
	s0 += keep
	s1 -= keep
	var best: float = INF
	var best_s: float = s_mark
	for j: int in pts.size():
		var sj: float = ls[j]
		for shift: float in [0.0, -lap, lap]:
			if sj + shift >= s0 and sj + shift <= s1:
				var d: float = Vector2(pts[j].x - pole.x, pts[j].z - pole.z).length()
				if d < best:
					best = d
					best_s = sj
	return best_s


func _activate(next_gate: int, started: bool) -> void:
	_pending.clear()
	_on_way.clear()
	for p: Variant in _panels.values():
		(p as Node).call("set_inactive")
	var n: int = _cp_slots.size()
	if n < 1 or not started:
		return
	var route_n: int = (main.course.track.get("route", []) as Array).size()
	var prev: int = int(_cp_slots[(next_gate - 1 + n) % n])
	var next: int = int(_cp_slots[posmod(next_gate, n)])
	var s: int = (prev + 1) % route_n
	var guard: int = 0
	while s != next and guard < route_n:
		if _panels.has(s):
			_pending[s] = true
			_on_way.append(s)
			(_panels[s] as Node).call("set_active", _on_flag.bind(s))
		s = (s + 1) % route_n
		guard += 1


func _on_flag(slot: int) -> void:
	if not _pending.has(slot):
		return
	_pending.erase(slot)
	if _panels.has(slot):
		(_panels[slot] as Node).call("set_inactive")
	Game.race_sound("GatePassed", randf_range(1.3, 1.4))


# The flags of the stretch in the game's replay (replay.gd): [[route slot, frame, width, height]].
func replay_panels() -> Array:
	var out: Array = []
	for slot: int in _on_way:
		var panel: Node3D = _panels[slot]
		var size: Vector2 = panel.get("size")
		out.append([slot, panel.global_transform, size.x, size.y])
	return out


# There a flag goes dark when the recording flies round it, and lights up again when it is wound back. flown: {route slot:
# when that was}.
func replay_dark(flown: Dictionary, now: float) -> void:
	for slot: int in _on_way:
		var lit: bool = not flown.has(slot) or float(flown[slot]) > now
		if lit == _pending.has(slot):
			continue
		if lit:
			_pending[slot] = true
			(_panels[slot] as Node).call("set_active", _on_flag.bind(slot))
		else:
			_pending.erase(slot)
			(_panels[slot] as Node).call("set_inactive")
