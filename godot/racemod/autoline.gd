extends RefCounted
# Auto line (owner 2026-12-17: "i just wanna select the order and it should automatically find the best possible path
# with the known drone movements", "look into the most common racer movements and incorporate the smart system",
# "for advanced setting i should be able to set the entry and exit type and the move + direction").
#
# The track maker only puts gates and flags in order. For every pass whose choices are left to it (route entry
# "auto": [...]), this picks:
#   gates  dir    which way it is flown            ("flip")
#          entry  straight in, or a split-S: over the top the other way, a half loop down behind it, through it
#          exit   straight out, or a power loop: through it, a half loop up and back over the top
#   flags  side   kept on the left or the right    ("mark")
#          move   a 180 round it, or a full 360     ("orbit")
# Consecutive passes combine: a power loop out of a gate into a split-S into the gate beside it is the helix; a gate,
# a flag 180 and the same gate is the keyhole. Hurdles (over), stack levels, dive and launch gates, flat turnarounds
# and gates facing back are the line's own rules (guide.gd) and need no choice here.
#
# Best = pilot moves first (owner's choice): the simulated drone's lap time (kinetic.gd) plus a penalty for every
# degree the line turns flat, so a split-S or power loop beats a flat U-turn round a gate (pilots use gravity in
# them, the way the split-S is "the drone racing hairpin"), and a flag side that saves turning wins. A missed gate or
# a turn against the next gate's way rules a choice out.
#
# Search: a first guess from the flow of the course (each gate flown the way the course runs through it, each flag
# kept on the inside of its turn, no vertical moves), then each pass's options in turn, keeping what lowers the score,
# then pairs of neighbouring gates together (the helix needs both halves at once), until nothing improves.
#
# Usage (frame-sliced so the editor stays responsive):
#   var a = AutoLine.new(); a.setup(ctx); while not a.step(): await ...; a.best -> {slot: {flip, split_s, loop_over,
#   mark, orbit}}; a.best_score, a.first_score, a.evals.
# ctx: {guide_script, kinetic_script, spawn, spawn_dir, nodes (course.path_nodes()), route, hint, floor, ceiling,
#       tops, frames, run_up}

const FLAT_PENALTY: float = 0.4        # seconds per 180 degrees of flat turning (pilot moves first)
const AGAINST_PENALTY: float = 1.5      # seconds per guide warning (a flag turn against its gate)
const CUT_PENALTY: float = 3.0          # seconds per flag the line turns less than 20 deg into (a player could cut it)
const FLAT_LEVEL: float = 0.8           # a stretch counts as flat while 80 % or more of its direction is level
# Line QA 2026-12-21: a beginner's flat 4-gate box got power loops on 3 of its 4 gates, a 5 cm move re-planned a
# slalom with new loops, and free flags were spun round 170-180 degrees. Owner: "loops only where nothing flatter
# works". A vertical move costs a little on its own (it must win clearly), a change of what is on file must win by
# STICKY (a small edit keeps the plan it had), and a flag's side that needs the flag turned past square costs too.
const VERTICAL_PENALTY: float = 0.25    # seconds per split-S / power loop
const STICKY: float = 0.25              # seconds the final plan must beat the one on file by
const SEARCH_EPS: float = 0.01          # seconds a search step must win by (numerical noise only)
const FLAG_TURN_PENALTY: float = 0.6    # seconds per free flag the side would turn more than 90 degrees
# Line QA r4 2026-12-21 (b08: moving gate 1 by 1 m switched on a power loop at gate 0): the loop plan's return leg flew
# back through gate 1's opening the wrong way, so it never had to go round gate 1 and stayed cheap while the flat plan
# paid for the detour. A plan whose line flies through a gate the wrong way (one the lap flies the other way) pays.
const WRONG_WAY_PENALTY: float = 1.5    # seconds per wrong-way pass through a gate's opening

var ctx: Dictionary = {}
var slots: Array = []                   # route slots the search may change: {slot, kind, fields, node}
var current: Dictionary = {}            # slot -> choice {flip, split_s, loop_over, mark, orbit}
var best: Dictionary = {}
var best_score: float = INF
var first_score: float = INF
var evals: int = 0
var done: bool = false
var _queue: Array = []                  # pending candidate assignments for this round
var _round: int = 0
var _improved: bool = false
var _guide: Node3D = null
var _on_file: Dictionary = {}           # the plan on file when the search started, and its score
var _on_file_score: float = INF
var flag_yaws: Dictionary = {}          # free-standing flag item -> yaw (degrees): its spine faces the way in


# Fields the planner owns on a route entry, by kind. A route entry without "auto" keeps everything it has (every
# shipped track); a pass added in the editor starts with all of its fields on auto.
static func fields_for(entry: Dictionary) -> Array:
	return ["side", "move"] if entry.has("mark") else ["dir", "entry", "exit"]


static func choice_of(entry: Dictionary) -> Dictionary:
	if entry.has("mark"):
		return {"mark": str(entry.get("mark", "left")), "orbit": bool(entry.get("orbit", false))}
	return {"flip": bool(entry.get("flip", false)), "split_s": bool(entry.get("split_s", false)), "loop_over": bool(entry.get("loop_over", false))}


func setup(c: Dictionary) -> void:
	ctx = c
	slots.clear()
	current.clear()
	var route: Array = ctx["route"]
	var nodes: Array = ctx["nodes"]
	for k: int in route.size():
		var entry: Variant = route[k]
		if not (entry is Dictionary):
			continue
		var node_i: int = -1
		for i: int in nodes.size():
			if int((nodes[i] as Dictionary).get("slot", -1)) == k and str(nodes[i].get("type")) != "via":
				node_i = i
				break
		if node_i < 0:
			continue
		current[k] = choice_of(entry)
		var auto: Array = entry.get("auto", []) if entry.get("auto") is Array else []
		var fields: Array = []
		for f: Variant in auto:
			if str(f) in fields_for(entry):
				fields.append(str(f))
		var nd: Dictionary = nodes[node_i]
		var sl: Dictionary = {"slot": k, "kind": "mark" if entry.has("mark") else "cp", "fields": fields, "node": node_i}
		if entry.has("mark"):
			# A flag is rounded on its pole (spine) side, never round its free edge (owner 2026-12-17): a flag on a
			# gate's corner hangs the way the gate holds it, so its side follows from where the line comes from.
			if bool(nd.get("mounted", false)) and "side" in fields:
				fields.erase("side")
				var nn: int = nodes.size()
				var a_in: Vector3 = (nd["pos"] as Vector3) - (nodes[(node_i - 1 + nn) % nn]["pos"] as Vector3)
				a_in.y = 0.0
				if a_in.length() > 0.05:
					var right: Vector3 = a_in.normalized().cross(Vector3.UP)
					current[k]["mark"] = "right" if (nd.get("cloth", Vector3.RIGHT) as Vector3).dot(right) > 0.0 else "left"
		else:
			var d: Vector3 = nd["dir"]
			sl["raw_dir"] = -d if bool(entry.get("flip", false)) else d
			# Vertical moves only through an ordinary upright gate: not over a hurdle, not into a dive or launch gate.
			if str(nd.get("kind", "gate")) != "gate" or absf(d.y) > 0.5:
				fields.erase("entry")
				fields.erase("exit")
			# Dive and launch gates are flown one way only; plane passes (RaceGOW cells) keep their face.
			if absf(d.y) > 0.5 or entry.get("plane") is Dictionary:
				fields.erase("dir")
		if not fields.is_empty():
			slots.append(sl)
	_guide = (ctx["guide_script"] as GDScript).new()
	_guide.set("measure_only", true)
	# What is on file now (the plan of the last run, or a new pass's defaults) against the course's own flow: the
	# better one is the start, and the plan on file stays unless something beats it clearly.
	# Line QA r2 2026-12-21: STICKY used to apply to every step of the search, so a change worth less than it was never
	# taken and pairs of such changes were never found, while the plan could still jump. Now the search starts from the
	# better of the two and takes every real improvement; only the FINAL plan has to beat the one on file by STICKY
	# (_finish).
	var on_file: Dictionary = current.duplicate(true)
	var on_file_score: float = _score(on_file)
	_on_file = on_file.duplicate(true)
	_on_file_score = on_file_score
	_first_guess()
	first_score = _score(current)
	if on_file_score <= first_score:
		current = on_file
		first_score = on_file_score
	best = current.duplicate(true)
	best_score = first_score
	done = slots.is_empty()
	_round = 0
	_queue.clear()
	if not done:
		_fill_round()


func free_guide() -> void:
	if _guide != null:
		_guide.free()
		_guide = null


# One candidate per call (one guide build and one simulated lap, ~40 ms on a 200 m lap). True when finished.
func step() -> bool:
	if done:
		return true
	if _queue.is_empty():
		_round += 1
		if not _improved or _round >= 3:
			_finish()
			return true
		_improved = false
		_fill_round()
		if _queue.is_empty():
			_finish()
			return true
	var cand: Dictionary = _queue.pop_front()
	var trial: Dictionary = best.duplicate(true)
	for k: Variant in cand:
		trial[k] = cand[k]
	var s: float = _score(trial)
	if s < best_score - SEARCH_EPS:
		best_score = s
		best = trial
		_improved = true
	return false


func _finish() -> void:
	done = true
	# A small edit keeps the plan it had unless the new one is clearly better (lap seconds).
	if not _on_file.is_empty() and _on_file_score < INF and _on_file_score <= best_score + STICKY:
		best = _on_file.duplicate(true)
		best_score = _on_file_score
	var line_cloth: Dictionary = _line_cloths()
	free_guide()
	# Free-standing flags turn so their cloth points to the side the line passes them: a flag's opening is the square
	# beside its cloth's free edge (owner 2026-12-18, catalog.flag_openings), and the line goes through it. (Builder r6
	# 2026-12-22, owner: "for the slalom part the flags are pointing outwards but the race line goes the opposite way" -
	# this turned the cloth away from the line, the owner's 2026-12-17 rule from before the flag opening.)
	var nodes: Array = ctx["nodes"]
	var n: int = nodes.size()
	for i: int in n:
		var nd: Dictionary = nodes[i]
		if str(nd.get("type")) != "mark" or bool(nd.get("mounted", true)) or not best.has(int(nd.get("slot", -1))):
			continue
		var cloth: Vector3 = Vector3.ZERO
		# Builder r7 2026-12-22 (line QA r7: turned along the way in from the previous node, cloths stood ~45 degrees to
		# the flown path or pointed back into a hairpin's U): square to the planned line where it passes the flag, on
		# the side it passes. A 360 (any way round crosses) and a line that does not come by keep the old rule.
		var keep_within: float = 0.25
		if line_cloth.has(i):
			cloth = line_cloth[i]
			keep_within = 0.94      # already within 20 degrees of it: left as placed
		else:
			var h: Vector3 = (nd["pos"] as Vector3) - _anchor(nodes, (i - 1 + n) % n)
			h.y = 0.0
			if h.length() < 0.05:
				continue
			var right: Vector3 = h.normalized().cross(Vector3.UP)
			cloth = -right if str(best[int(nd["slot"])]["mark"]) == "right" else right
		# Already pointing to the line's side (give or take 75 degrees, or 20 off the line's own): left as placed.
		if nd.get("cloth") is Vector3 and (nd["cloth"] as Vector3).dot(cloth) > keep_within:
			continue
		flag_yaws[int(nd.get("item", -1))] = snappedf(rad_to_deg(atan2(-cloth.z, cloth.x)), 0.1)


# Builder r7 2026-12-22: for each free-standing flag the plan goes round (not a 360), the way its cloth should point to
# face the planned line: from the pole to the middle of the stretch where the line passes nearest it (within 10 m of
# line around its node), laid square to the line there. {node index: Vector3 (flat, unit)}; a flag the line passes on
# the other side than its mark, or more than 8 m off, is left out.
func _line_cloths() -> Dictionary:
	var out: Dictionary = {}
	if _guide == null:
		return out
	var nodes: Array = _nodes_for(best)
	_guide.build(ctx["spawn"], ctx["spawn_dir"], nodes, float(ctx["hint"]), float(ctx["floor"]), float(ctx["ceiling"]),
			ctx.get("tops", []), ctx.get("frames", []), ctx.get("run_up", []))
	var pts: PackedVector3Array = _guide.get("loop_points")
	var ns: PackedFloat32Array = _guide.get("node_s")
	var lap: float = float(_guide.get("lap_length"))
	var m: int = pts.size()
	if m < 8 or ns.size() != nodes.size() or lap <= 0.0:
		return out
	var cum: PackedFloat32Array = PackedFloat32Array()
	cum.resize(m)
	cum[0] = 0.0
	for k: int in range(1, m):
		cum[k] = cum[k - 1] + pts[k].distance_to(pts[k - 1])
	for i: int in nodes.size():
		var nd: Dictionary = nodes[i]
		if str(nd.get("type")) != "mark" or bool(nd.get("mounted", true)) or bool(nd.get("orbit", false)) or not best.has(int(nd.get("slot", -1))):
			continue
		var pole: Vector3 = nd["pos"]
		var flat_d: Callable = func(k: int) -> float:
			var q: Vector3 = pts[posmod(k, m)]
			return Vector2(q.x - pole.x, q.z - pole.z).length()
		var best_k: int = -1
		var best_d: float = INF
		for k2: int in m:
			var ds: float = absf(cum[k2] - ns[i])
			if minf(ds, lap - ds) > 10.0:
				continue
			var dk: float = flat_d.call(k2)
			if dk < best_d:
				best_d = dk
				best_k = k2
		if best_k < 0 or best_d > 8.0:
			continue
		# A wide turn keeps about the same distance all round: its middle.
		var thr: float = best_d + maxf(0.05, 0.03 * best_d)
		var lo: int = best_k
		var hi: int = best_k
		while hi - lo < m and float(flat_d.call(lo - 1)) <= thr:
			lo -= 1
		while hi - lo < m and float(flat_d.call(hi + 1)) <= thr:
			hi += 1
		# ... within 9 m of line of the flag's node (its own pass, not one round the next element).
		var in_win: Callable = func(k: int) -> bool:
			var dsk: float = absf(cum[posmod(k, m)] - ns[i])
			return minf(dsk, lap - dsk) <= 9.0
		while lo < hi and not bool(in_win.call(lo)):
			lo += 1
		while hi > lo and not bool(in_win.call(hi)):
			hi -= 1
		var c: int = posmod((lo + hi) / 2, m)
		var t: Vector3 = pts[posmod(c + 2, m)] - pts[posmod(c - 2, m)]
		t.y = 0.0
		if t.length() < 1e-4:
			continue
		var right: Vector3 = t.normalized().cross(Vector3.UP)
		var v: Vector3 = pts[c] - pole
		v.y = 0.0
		var sg: float = 1.0 if v.dot(right) > 0.0 else -1.0
		# The line passes it on the side its mark says (pole on the pilot's left for "left").
		if (sg > 0.0) != (str(best[int(nd["slot"])]["mark"]) == "left"):
			continue
		out[i] = right * sg
	return out


# Rough share done: rounds run (at most 4, usually 2) and this round's queue worked off.
var _round_size: int = 1


func progress() -> float:
	var in_round: float = 1.0 - float(_queue.size()) / float(maxi(_round_size, 1))
	return clampf((float(_round) + in_round) / 3.0, 0.0, 0.99)


# ---------------------------------------------------------------------------------------------------- candidates

func _options(sl: Dictionary) -> Array:
	var base: Dictionary = best[sl["slot"]]
	var out: Array = []
	if sl["kind"] == "mark":
		for side: String in (["left", "right"] if "side" in sl["fields"] else [str(base["mark"])]):
			# A 360 round a flag only where the track maker chose it (owner 2026-12-18: "why does it keep doing loops
			# after passing a flag and going into the next"): on auto the move is the plain turn.
			for orbit: bool in ([false] if "move" in sl["fields"] else [bool(base["orbit"])]):
				out.append({"mark": side, "orbit": orbit})
	else:
		for flip: bool in ([false, true] if "dir" in sl["fields"] else [bool(base["flip"])]):
			for sp: bool in ([false, true] if "entry" in sl["fields"] else [bool(base["split_s"])]):
				for lo: bool in ([false, true] if "exit" in sl["fields"] else [bool(base["loop_over"])]):
					if _move_fits(sl, flip, sp and "entry" in sl["fields"], lo and "exit" in sl["fields"]):
						out.append({"flip": flip, "split_s": sp, "loop_over": lo})
	return out


# Pilots split-S into a gate only when they come at it from the side it is flown out of (the course turns back at
# it), and power loop out of one only when the next element lies back on the side it was entered from. A gate just
# beside counts either way (the helix between side-by-side gates).
func _move_fits(sl: Dictionary, flip: bool, split_s: bool, loop_over: bool) -> bool:
	if not split_s and not loop_over:
		return true
	var nodes: Array = ctx["nodes"]
	var n: int = nodes.size()
	var i: int = int(sl["node"])
	var here: Vector3 = nodes[i]["pos"]
	var d: Vector3 = (sl["raw_dir"] as Vector3) * (-1.0 if flip else 1.0)
	d.y = 0.0
	d = d.normalized()
	var slack: float = 0.3 * float(ctx["hint"])
	var beside: float = 1.5 * float(ctx["hint"])
	# The neighbour must lie back the way the pass turns round to (within 60 degrees of straight back), or right
	# beside it (the helix). A gate round a 90 degree corner is a flat turn (line QA 2026-12-21: box of 4 gates).
	if split_s:
		var v: Vector3 = _anchor(nodes, (i - 1 + n) % n) - here
		v.y = 0.0
		if not (v.dot(d) > 0.5 * v.length() or (absf(v.dot(d)) <= slack and v.length() <= beside)):
			return false
	if loop_over:
		var w: Vector3 = _anchor(nodes, (i + 1) % n) - here
		w.y = 0.0
		if not (w.dot(d) < -0.5 * w.length() or (absf(w.dot(d)) <= slack and w.length() <= beside)):
			return false
	return true


func _fill_round() -> void:
	# Each pass on its own ...
	for sl: Dictionary in slots:
		for o: Dictionary in _options(sl):
			if o != best[sl["slot"]]:
				_queue.append({sl["slot"]: o})
	# ... then neighbouring gates together: out of one and into the next (helix, power loop into a split-S).
	for i: int in slots.size() - 1:
		var a: Dictionary = slots[i]
		var b: Dictionary = slots[i + 1]
		if a["kind"] != "cp" or b["kind"] != "cp" or int(b["slot"]) != int(a["slot"]) + 1:
			continue
		for oa: Dictionary in _options(a):
			for ob: Dictionary in _options(b):
				if oa == best[a["slot"]] or ob == best[b["slot"]]:
					continue        # single changes were tried above
				if not (bool(oa["loop_over"]) or bool(ob["split_s"])):
					continue        # pairs only for the vertical combinations
				_queue.append({a["slot"]: oa, b["slot"]: ob})
	_round_size = _queue.size()


# The course's own flow: each gate the way the course runs through it, each flag on the inside of its turn.
func _first_guess() -> void:
	var nodes: Array = ctx["nodes"]
	var n: int = nodes.size()
	for sl: Dictionary in slots:
		var i: int = int(sl["node"])
		var here: Vector3 = nodes[i]["pos"]
		var prev: Vector3 = _anchor(nodes, (i - 1 + n) % n)
		var next: Vector3 = _anchor(nodes, (i + 1) % n)
		var ch: Dictionary = current[sl["slot"]]
		if sl["kind"] == "cp":
			var flow: Vector3 = next - prev
			# The node already carries the entry's flip; its unflipped way is the gate's own front.
			var raw_dir: Vector3 = -(nodes[i]["dir"] as Vector3) if bool(ch["flip"]) else nodes[i]["dir"]
			if "dir" in sl["fields"]:
				ch["flip"] = raw_dir.dot(flow) < 0.0
			if "entry" in sl["fields"]:
				ch["split_s"] = false
			if "exit" in sl["fields"]:
				ch["loop_over"] = false
		else:
			var a: Vector3 = here - prev
			var b: Vector3 = next - here
			if "side" in sl["fields"]:
				ch["mark"] = "left" if a.cross(b).y > 0.0 else "right"

			if "move" in sl["fields"]:
				ch["orbit"] = false


static func _anchor(nodes: Array, i: int) -> Vector3:
	return (nodes[i] as Dictionary)["pos"]


# ---------------------------------------------------------------------------------------------------- scoring

func _nodes_for(choice: Dictionary) -> Array:
	var out: Array = []
	var route: Array = ctx["route"]
	for nd: Dictionary in ctx["nodes"]:
		var o: Dictionary = nd.duplicate()
		var k: int = int(nd.get("slot", -1))
		if str(nd.get("type")) != "via" and choice.has(k):
			var ch: Dictionary = choice[k]
			if str(nd.get("type")) == "cp":
				var was: bool = bool((route[k] as Dictionary).get("flip", false))
				if bool(ch["flip"]) != was:
					o["dir"] = -(nd["dir"] as Vector3)
				o["split_s"] = bool(ch["split_s"])
				o["loop_over"] = bool(ch["loop_over"])
			else:
				o["side"] = str(ch["mark"])
				o["orbit"] = bool(ch["orbit"])
		out.append(o)
	return out


func _score(choice: Dictionary) -> float:
	evals += 1
	var nodes: Array = _nodes_for(choice)
	_guide.build(ctx["spawn"], ctx["spawn_dir"], nodes, float(ctx["hint"]), float(ctx["floor"]), float(ctx["ceiling"]),
			ctx.get("tops", []), ctx.get("frames", []), ctx.get("run_up", []))
	var pts: PackedVector3Array = _guide.get("loop_points")
	if pts.size() < 8:
		return INF
	var gates: Array = []
	for nd: Dictionary in nodes:
		if str(nd.get("type")) == "cp":
			gates.append({"pos": nd["pos"], "dir": nd["dir"], "half": (nd.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5})
	var fly: Dictionary = (ctx["kinetic_script"] as GDScript).fly(pts, gates, float(ctx["hint"]))
	if fly.is_empty() or not (fly.get("missed", []) as Array).is_empty():
		return INF
	var warns: int = (_guide.get("warnings") as Array).size()
	# Owner 2026-12-18: the line turns into every flag from its entry side (20 deg or more). Only the planner's own
	# choices (route fields marked "auto": new passes the track maker has not set) feel this - built-in tracks carry no
	# "auto" and keep the sides on file (those match the real race lines 163 of 165; the rule alone 108 of 165).
	var cuts: int = 0
	# Flags passed like gates count too (their poles, as the editor's warning measures them).
	var poles: Dictionary = {}
	var by_slot: Dictionary = ctx.get("flag_poles", {})
	for ni: int in nodes.size():
		var nd: Dictionary = nodes[ni]
		if str(nd.get("type")) == "cp" and by_slot.has(int(nd.get("slot", -1))):
			poles[ni] = by_slot[int(nd["slot"])]
	var turns: Dictionary = _guide.call("flag_turns", nodes, poles)
	for ni: Variant in turns:
		if float(turns[ni]) < float(_guide.get("FLAG_TURN_MIN")):
			cuts += 1
	var vertical: int = 0
	var spun: int = 0
	for k: Variant in choice:
		var ch: Dictionary = choice[k]
		if bool(ch.get("split_s", false)):
			vertical += 1
		if bool(ch.get("loop_over", false)):
			vertical += 1
	for ni2: int in nodes.size():
		var nd2: Dictionary = nodes[ni2]
		if str(nd2.get("type")) == "mark" and not bool(nd2.get("mounted", true)) and nd2.get("cloth") is Vector3 and _is_auto_side(int(nd2.get("slot", -1))):
			var h: Vector3 = (nd2["pos"] as Vector3) - _anchor(nodes, (ni2 - 1 + nodes.size()) % nodes.size())
			h.y = 0.0
			if h.length() > 0.05:
				var right: Vector3 = h.normalized().cross(Vector3.UP)
				var want: Vector3 = -right if str(nd2.get("side", "left")) == "right" else right
				if (nd2["cloth"] as Vector3).dot(want) < 0.0:
					spun += 1
	var wrong: int = wrong_way_passes(pts, gates, ctx.get("frames", []))
	return float(fly["lap_time"]) + FLAT_PENALTY * flat_turning(pts) / 180.0 + AGAINST_PENALTY * float(warns) + CUT_PENALTY * float(cuts) \
			+ VERTICAL_PENALTY * float(vertical) + FLAG_TURN_PENALTY * float(spun) + WRONG_WAY_PENALTY * float(wrong)


# Times the closed line passes through a gate's opening against every way the lap flies that gate (gates: {pos, dir}).
# Gates the lap never flies (no planned way) do not count.
static func wrong_way_passes(pts: PackedVector3Array, gates: Array, frames: Array) -> int:
	var count: int = 0
	var n: int = pts.size()
	for fv: Variant in frames:
		var fd: Dictionary = fv
		if fd.has("pole") or not fd.has("holes"):
			continue
		var xf: Transform3D = fd["xf"]
		var inv: Transform3D = xf.affine_inverse()
		var holes: Array = fd["holes"]
		var ways: Array = []
		for g: Dictionary in gates:
			var q: Vector3 = inv * (g["pos"] as Vector3)
			if absf(q.z) > 0.3:
				continue
			for h: Variant in holes:
				var hh: Array = h
				if absf(q.x - float(hh[0])) <= float(hh[2]) and absf(q.y - float(hh[1])) <= float(hh[3]):
					ways.append((g["dir"] as Vector3).normalized())
					break
		if ways.is_empty():
			continue
		for i: int in n - 1:
			var a: Vector3 = inv * pts[i]
			var b: Vector3 = inv * pts[i + 1]
			if (a.z > 0.0) == (b.z > 0.0) or absf(a.z - b.z) < 1e-6:
				continue
			var t: float = a.z / (a.z - b.z)
			var x: float = lerpf(a.x, b.x, t)
			var y: float = lerpf(a.y, b.y, t)
			var inside: bool = false
			for h2: Variant in holes:
				var hh2: Array = h2
				if absf(x - float(hh2[0])) <= float(hh2[2]) and absf(y - float(hh2[1])) <= float(hh2[3]):
					inside = true
					break
			if not inside:
				continue
			var way: Vector3 = pts[i + 1] - pts[i]
			var against: bool = true
			for w: Variant in ways:
				if way.dot(w as Vector3) >= 0.0:
					against = false
					break
			if against:
				count += 1
	return count


func _is_auto_side(slot: int) -> bool:
	for sl: Dictionary in slots:
		if int(sl["slot"]) == slot:
			return "side" in (sl["fields"] as Array)
	return false


# Degrees the line turns while flying level (vertical moves turn in the vertical plane and do not count).
static func flat_turning(pts: PackedVector3Array) -> float:
	var total: float = 0.0
	var n: int = pts.size()
	var stride: int = 3
	var prev_h: Vector2 = Vector2.ZERO
	for i: int in range(0, n - stride, stride):
		var t: Vector3 = pts[i + stride] - pts[i]
		var l: float = t.length()
		if l < 1e-5:
			continue
		var h: Vector2 = Vector2(t.x, t.z)
		if h.length() / l < FLAT_LEVEL:
			prev_h = Vector2.ZERO
			continue
		if prev_h != Vector2.ZERO:
			total += absf(rad_to_deg(prev_h.angle_to(h)))
		prev_h = h
	return total
