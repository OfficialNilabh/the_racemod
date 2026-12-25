extends Node
# Lap times, practice tools and the replay link of the race mod (owner 2026-12-19: "can do 3, 4, 7, 8 integrate the
# already existing replay system to include the race mods stuff"):
#   3 - best lap and best 3 consecutive laps (kept per track and layout in user://racemod/data/laps.json, Ranked only),
#   4 - the lap history of this session (HUD panel in flight, Laps panel on the race page),
#   7 - practice tools: G puts the drone back in the last gate passed (that run is no longer timed), and section
#       practice flies gates A..B over and over with its own timer (race page, Laps panel); B ends a test flight
#       started in the builder and goes back there (main.back_to_builder),
#   8 - the game's replay (Space): every race run is logged with the wall clock the game's replay recorder stamps
#       on its samples (user://racemod/data/race_log.json), so a replay - live or opened from a saved file - shows the
#       track it was flown on, the gate that was next, the racing line ahead, the timer, splits, laps and ghost of
#       that moment. The live race is never touched: the replay lights its own copy of the gates.
# Follows the game's TrackHandler by reading it (no game file is changed). The last pass of a run is taken from the
# run the handler posts to our LocalApi (main.gd), because the handler clears its timings in the same call.

const Game = preload("res://racemod/game.gd")
const Checkpoint = preload("res://racemod/checkpoint.gd")
const Guide = preload("res://racemod/guide.gd")

const LAPS_PATH: String = "user://racemod/data/laps.json"
const LOG_PATH: String = "user://racemod/data/race_log.json"
const LOG_KEEP_S: float = 14.0 * 86400.0     # runs older than this leave the log
const LOG_MAX: int = 600
const SESSION_MAX: int = 200
const SECTION_SUFFIX: String = "#section"
const SECTION_RESET_MS: int = 700            # pause on the section's last gate before flying it again
const CONTINUE_MS: int = 40                  # a new run this close to the last pass is the next lap of a finished race

var main: Node

# --- live race ---
var _track: String = ""            # the handler's loaded track id being followed ("" none)
var _gates: int = 0                # timed openings per lap
var _laps: int = 0
var _started: int = -1             # handler _race_started_at (ticks ms) of the run followed, -1 none
var _seen: int = 0                 # timings of that run already read
var _lap_start: int = -1           # ticks of the last start / finish line pass
var _last_pass: int = -1
var _streak: int = 0               # laps flown without a break (reset, track change) share a streak number
var _assisted: bool = false        # this run used "back to last gate": not timed
var _run: Dictionary = {}          # race log entry of the run being flown
var session: Array = []            # this track's laps this session: {ms, unix, streak, assisted}
var session_track: String = ""

# --- section practice ---
var section: Dictionary = {}       # {track, from, to, n, best, last} while flying a section (from/to: lap order index)
var _section_done_at: int = -1

# --- stores ---
var _stats: Dictionary = {}        # track id -> {layout, best_lap {ms, date, vehicle}, best3 {ms, date, vehicle, laps}, sections {}}
var _log: Array = []

# --- replay ---
var replay_on: bool = false
var replay_state: Dictionary = {}  # see _replay_tick
var _replay_gates: Array = []
var _replay_root: Node3D
var _replay_track: String = ""     # track shown for the replay
var _replay_restore: Dictionary = {}   # course track to put back when the replay closes ({} = unchanged)
var _held: Array = []              # live checkpoints held dark during the replay


func _init() -> void:
	name = "ZRLaps"
	process_priority = 10


func setup(p_main: Node) -> void:
	main = p_main
	var s: Variant = Game.read_json(LAPS_PATH)
	if s is Dictionary:
		_stats = s
	var l: Variant = Game.read_json(LOG_PATH)
	if l is Array:
		_log = l


static func unix_of(ticks: int) -> float:
	return Time.get_unix_time_from_system() - float(Time.get_ticks_msec() - ticks) / 1000.0


# ---------------------------------------------------------------------------------------------------- live race

func _physics_process(_delta: float) -> void:
	if main == null or main.course == null or not is_instance_valid(main.course):
		return
	if _replay_node() != null:
		return
	var handler: Node = Game.track_handler()
	if handler == null:
		return
	var has: bool = bool(handler.call("has_track"))
	var id: String = str(handler.call("loaded_track_id")) if has else ""
	if id != _track:
		_end_run("cleared", -1)
		_track = id
		_started = -1
		_seen = 0
		_lap_start = -1
		_last_pass = -1
		_assisted = false
		_streak += 1
		var active: Variant = handler.get("_active_track")
		_gates = (active.gates as Array).size() if active is Dictionary else 0
		var dyn: Variant = handler.call("loaded_race_track")
		_laps = int(dyn.get("laps", 1)) if dyn is Dictionary else 1
		if not id.ends_with(SECTION_SUFFIX) and id != "" and id != session_track:
			session_track = id
			session.clear()
		if not id.ends_with(SECTION_SUFFIX):
			section = {}
	if id == "" or _gates <= 0:
		return
	if id.ends_with(SECTION_SUFFIX):
		_section_tick(handler)
		return
	var started: Variant = handler.get("_race_started_at")
	if started == null:
		if _started != -1:
			# Cleared without a finish (respawn, End race, a new start): the laps' streak is broken.
			_end_run("reset", -1)
			_started = -1
			_seen = 0
			_lap_start = -1
			_assisted = false
			_streak += 1
		return
	if int(started) != _started:
		var carry: bool = _started != -1 and _last_pass >= 0 and absi(int(started) - _last_pass) <= CONTINUE_MS
		if _started != -1 and not carry:
			_end_run("reset", -1)
			_streak += 1
			_lap_start = -1
		_started = int(started)
		_seen = 1 if carry else 0     # the new run's first entry is the finish pass already counted
		_assisted = false
		_begin_run(id, carry)
	var timings: Variant = handler.get("_gate_timings")
	if timings is Array:
		_read(timings as Array)


func _read(timings: Array) -> void:
	while _seen < timings.size():
		var k: int = _seen
		_seen += 1
		_pass(k, _started + int(timings[k]))


func _pass(k: int, at: int) -> void:
	if not _run.is_empty():
		(_run["passes"] as Array).append(at - int(_run["t0"]))
	if k % _gates == 0:
		if _lap_start >= 0 and at > _lap_start:
			_lap_done(at - _lap_start, unix_of(at))
		_lap_start = at
	_last_pass = at


# The run the handler posts at its end (main.gd LocalApi), before it clears its timings: the last passes are read
# from it. Returns whether the run used a practice tool (then it is not a record).
func on_run_end(track_id: String, data: Dictionary) -> bool:
	var assisted: bool = _assisted
	if track_id != _track or _started < 0:
		return assisted
	var times: Variant = data.get("gate_times_ms", [])
	if times is Array:
		_read(times as Array)
	var dnf: bool = bool(data.get("is_dnf", false))
	_end_run("reset" if dnf else "finish", _last_pass)
	if dnf:
		_started = -1
		_seen = 0
		_lap_start = -1
		_streak += 1
	return assisted


func _begin_run(id: String, carry: bool) -> void:
	var t: Dictionary = main.tracks.get_track(main.tracks.base_id(id))
	_run = {"track": id, "name": str(t.get("name", id)), "gates": _gates, "laps": _laps, "t0": _started,
			"start": snappedf(unix_of(_started), 0.001), "passes": [0] if carry else [], "carry": carry,
			"vehicle": Game.vehicle_id(), "ranked": main.tracks.ranked(t)}


func _end_run(how: String, at: int) -> void:
	if _run.is_empty():
		return
	var run: Dictionary = _run
	_run = {}
	# Nothing flown (a carried-on run holds only the finish pass it started on).
	if (run["passes"] as Array).size() <= (1 if bool(run.get("carry", false)) else 0):
		return
	run.erase("t0")
	run["end"] = how
	run["stop"] = snappedf(unix_of(at) if at >= 0 else Time.get_unix_time_from_system(), 0.001)
	run["assisted"] = _assisted
	_log.append(run)
	var now: float = Time.get_unix_time_from_system()
	while not _log.is_empty() and (_log.size() > LOG_MAX or float((_log[0] as Dictionary).get("stop", 0.0)) < now - LOG_KEEP_S):
		_log.pop_front()
	Game.write_json(LOG_PATH, _log)


func _lap_done(ms: int, unix: float) -> void:
	var lap: Dictionary = {"ms": ms, "unix": unix, "streak": _streak, "assisted": _assisted}
	session.append(lap)
	if session.size() > SESSION_MAX:
		session.pop_front()
	if _assisted or not main.tracks.ranked(main.tracks.get_track(main.tracks.base_id(_track))):
		return
	var st: Dictionary = stats(_track)
	var changed: bool = false
	var vehicle: String = Game.vehicle_id()
	var date: String = Time.get_datetime_string_from_system(false, true).left(16)
	var best: Dictionary = st.get("best_lap", {})
	if best.is_empty() or ms < int(best.get("ms", 0)):
		st["best_lap"] = {"ms": ms, "date": date, "vehicle": vehicle}
		changed = true
	var three: Array = consecutive(3)
	if not three.is_empty():
		var sum: int = 0
		for l: Dictionary in three:
			sum += int(l["ms"])
		var b3: Dictionary = st.get("best3", {})
		if b3.is_empty() or sum < int(b3.get("ms", 0)):
			st["best3"] = {"ms": sum, "date": date, "vehicle": vehicle, "laps": three.map(func(l: Dictionary) -> int: return int(l["ms"]))}
			changed = true
	if changed:
		_save_stats(_track, st)


# The last n laps of this session when they were flown one after another without a break or a practice tool.
func consecutive(n: int) -> Array:
	if session.size() < n:
		return []
	var tail: Array = session.slice(session.size() - n)
	var streak: int = int(tail[0]["streak"])
	for l: Dictionary in tail:
		if int(l["streak"]) != streak or bool(l["assisted"]):
			return []
	return tail


# Best n consecutive laps of this session (sum, start index) or [] when there is no run of n.
func session_best_consecutive(n: int) -> Array:
	var best: Array = []
	for i: int in range(0, session.size() - n + 1):
		var ok: bool = true
		var sum: int = 0
		for j: int in range(i, i + n):
			var l: Dictionary = session[j]
			if bool(l["assisted"]) or int(l["streak"]) != int(session[i]["streak"]):
				ok = false
				break
			sum += int(l["ms"])
		if ok and (best.is_empty() or sum < int(best[0])):
			best = [sum, i]
	return best


func session_best_lap() -> int:
	var best: int = 0
	for l: Dictionary in session:
		if not bool(l["assisted"]) and (best == 0 or int(l["ms"]) < best):
			best = int(l["ms"])
	return best


# Kept bests of a track, only while its layout is the one they were flown on.
func stats(id: String) -> Dictionary:
	var t: Dictionary = main.tracks.get_track(main.tracks.base_id(id))
	if t.is_empty():
		return {}
	var layout: String = main.tracks.layout_hash(t)
	var st: Variant = _stats.get(id, {})
	if not (st is Dictionary) or str((st as Dictionary).get("layout", "")) != layout:
		return {"layout": layout}
	return (st as Dictionary).duplicate(true)


func _save_stats(id: String, st: Dictionary) -> void:
	var old: Variant = _stats.get(id, {})
	if old is Dictionary and str((old as Dictionary).get("layout", "")) != str(st.get("layout", "")) and not (old as Dictionary).is_empty():
		_stats["%s@%s" % [id, str((old as Dictionary).get("layout", "")).left(8)]] = old
	_stats[id] = st
	Game.write_json(LAPS_PATH, _stats)


static func _t(ms: int) -> String:
	return "%.3f s" % (float(ms) / 1000.0)


# ---------------------------------------------------------------------------------------------------- practice tools

func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo or not key.keycode in [KEY_G, KEY_B]:
		return
	if Game.is_paused() or _replay_node() != null or _chat_open():
		return
	if key.keycode == KEY_G:
		back_to_last_gate()
	elif main.testing():
		get_viewport().set_input_as_handled()
		main.back_to_builder()


func _chat_open() -> bool:
	var ig: Node = Game.ingame()
	var chat: Node = ig.get_node_or_null("%ChatInput") if ig != null else null
	return chat != null and chat.has_method("is_editing") and bool(chat.call("is_editing"))


# G: the drone goes back into the last opening it passed, nose along the way it was flown, still; the race goes on
# but this run is no longer timed (practice). Before the first gate it is a plain respawn on the start pad.
func back_to_last_gate() -> void:
	var handler: Node = Game.track_handler()
	if handler == null or not bool(handler.call("has_track")):
		return
	var started: Variant = handler.get("_race_started_at")
	if started == null:
		Game.respawn_player()
		return
	var next: int = int(handler.get("_next_gate_idx"))
	var frames: Array = _frames_for(str(handler.call("loaded_track_id")))
	if frames.is_empty():
		return
	var idx: int = (next - 1 + frames.size()) % frames.size()
	var drone: Transform3D = _g_spot(frames, idx, _line_s_for(str(handler.call("loaded_track_id")), frames, idx))
	_teleport(drone)
	# No gate counts off the respawn itself (checkpoint.on_teleported; the drone's "teleported" signal does it too).
	if is_inside_tree():
		get_tree().call_group("zr_checkpoint", "on_teleported")
	# The race view's lit window starts again at this gate (the "teleported" signal does this too; belt and braces).
	if main != null and main.course != null and is_instance_valid(main.course):
		main.course.guide.reset_follow()
	if not str(handler.call("loaded_track_id")).ends_with(SECTION_SUFFIX):
		_assisted = true
		if not _run.is_empty():
			_run["assisted"] = true


# Line QA r4 2026-12-22 (JDL 2024 R2 Misato flies an opening and then the same opening back; IO 2025 Main Stage flies one
# gate twice the same way): the drone is put back a little past the gate's plane, clear of every timed opening's trigger
# (none of them within half a metre of its plane, inside its reach).
# Builder r5 2026-12-22: the spot must also leave the next gate ahead (whoop gates a few tenths apart).
# Builder r6 2026-12-22 (line QA r6: the spot was found by stepping straight out along the gate's normal FLATTENED, so an
# opening flown up or down - RaceGOW s5t4 g6/g12, s5t7 g7/g10 - fell back to world +Z: the drone sat 0.6 m off behind a
# lattice pipe facing 145-175 degrees the wrong way, on s5t7 g7 past gates 8 and 9; on climb gates (style_dive / sprint)
# the straight steps went on to 1.6 m, inside the gate's own body; whoop spots sat 0.4 m off a 0.3 m gate's line with
# the nose up to 60 degrees off it): the spot is now a point ON the racing line a little past the crossing of the gate
# just passed, the nose along the line there (or, where the line runs straight up or down, along where it heads
# next), and each candidate is checked with the drone's own size against every body (the gate's own frame included),
# the ground, the next gate (before it along the line, outside its wait zone and trigger boxes), a straight from the
# gate's centre (not put through anything) and the other triggers. The best candidate by those checks wins, in the
# order of G_LINE_STEPS; only where every spot past the gate fails, one just before it (that gate is no longer live).
const G_CLEAR: float = 0.5
const G_LINE_STEPS: Array = [0.6, 0.9, 0.45, 1.2, 0.3, 1.6, 2.0, 0.2, 0.15, 0.1, 0.05]
const G_BEFORE_STEPS: Array = [0.6, 0.45, 0.9, 0.3, 0.2, 1.2, 1.6, 2.0]
const G_AHEAD: float = 0.15          # metres along the line the spot keeps short of the next gate's crossing
const G_BODY: float = 0.1            # the drone's size counted round the next gate's trigger boxes
# Builder r6 2026-12-22 (in-game G test, RaceGOW 5 Track 3: G at gate 2 put the drone 1.4 cm above gate 3's wait zone,
# the line on from there runs inside that zone, and flown on at once - no hover - the first step carried the drone into
# it before its wait could end: gate 3 was never counted): the edge of that zone (checkpoint.gd CLEAR_Z and the frame
# reach) is kept this far off on every side (was 0.04 m, along the normal only).
const G_WAIT_EDGE: float = 0.1
const G_AIR: float = 0.03            # air round the drone's size (guide.drone_radius) in the body check
# Fault weights of a candidate spot (the least total wins; ties go by G_LINE_STEPS order).
const GF_BODY: int = 10000           # the drone would overlap a body (a gate's frame, a pipe, the map)
const GF_GROUND: int = 3000          # under or touching the ground
const GF_NEXT: int = 1000            # past the next gate, or inside its wait zone / trigger boxes
const GF_BACK: int = 300             # the line comes back right past the same spot later (taken for being there)
const GF_WALL: int = 120             # put through something: the straight from the gate's centre is blocked
const GF_ZONE: int = 60              # in the next gate's wait zone, but the line on gets clear of it before the gate
const GF_BEFORE: int = 100           # before the gate just passed (no longer live: flown through again for nothing)
const GF_FAR_BACK: int = 100         # ... and more than a metre before it
const GF_TRIGGER: int = 30           # within G_CLEAR of another timed opening's plane (all wait after a teleport)
# Builder r7 2026-12-22 (line QA r7: 33 spots past the next gate's plane - beyond 0.6 m of it they were not counted, and
# being a few tenths off the plane of the gate just passed weighed more): past the next gate's plane at any distance in
# its reach, and more than being near another opening's plane.
const GF_PAST: int = 40              # past the next gate's plane, inside its reach (the line still leads there)


# Where G puts the drone after gate idx of frames: line = [s of gate idx, s of the next gate (> the first), guide] on the
# shown racing line, or [] when there is none to go by.
static func _g_spot(frames: Array, idx: int, line: Array) -> Transform3D:
	var xf: Transform3D = (frames[idx] as Dictionary)["xf"]
	var nxt: Dictionary = frames[(idx + 1) % frames.size()]
	if line.size() < 3:
		return _g_plain(xf, nxt)
	var best: int = 1 << 30
	var best_s: float = NAN
	var best_p: Vector3 = Vector3.ZERO
	for c: Array in _g_candidates(frames, idx, line, true):
		if int(c[2]) < best:
			best = int(c[2])
			best_s = float(c[0])
			best_p = c[1]
	if is_nan(best_s):
		return _g_plain(xf, nxt)
	var guide: Node3D = line[2]
	return Transform3D(_g_nose(guide, best_s, float(guide.get("lap_length")), xf, nxt), best_p)


# The candidate spots on the line for G after gate idx, in order of preference: [s, point, fault total (GF_*)]. first_ok:
# stop at the first without faults.
static func _g_candidates(frames: Array, idx: int, line: Array, first_ok: bool) -> Array:
	var xf: Transform3D = (frames[idx] as Dictionary)["xf"]
	var nxt: Dictionary = frames[(idx + 1) % frames.size()]
	var out: Array = []
	var s_k: float = float(line[0])
	var s_n: float = float(line[1])
	var guide: Node3D = line[2]
	var lap: float = float(guide.get("lap_length"))
	var hint: float = float(guide.get("_hint"))
	var course: Node = guide.get_parent()
	var space: PhysicsDirectSpaceState3D = guide.get_world_3d().direct_space_state if guide.is_inside_tree() else null
	var ball: PhysicsShapeQueryParameters3D = null
	var ray: PhysicsRayQueryParameters3D = null
	var r: float = float(Guide.drone_radius(hint)) + G_AIR
	if space != null:
		var sphere: SphereShape3D = SphereShape3D.new()
		sphere.radius = r
		ball = PhysicsShapeQueryParameters3D.new()
		ball.shape = sphere
		ball.collide_with_areas = false
		ball.collision_mask = 0xFFFFFFFF
		ray = PhysicsRayQueryParameters3D.new()
		ray.collide_with_areas = false
		ray.collision_mask = 0xFFFFFFFF
	var player: Node = Game.player()
	# The way the line goes through the next gate.
	var t_n: Vector3 = (guide.call("point_at", fposmod(s_n + 0.05, lap)) as Vector3) - (guide.call("point_at", fposmod(s_n - 0.05, lap)) as Vector3)
	t_n = t_n.normalized() if t_n.length() > 1e-5 else (nxt["xf"] as Transform3D).basis.z
	var cands: Array = []
	for d: float in G_LINE_STEPS:
		if d <= s_n - s_k - G_AHEAD:
			cands.append(s_k + d)
	for d: float in G_BEFORE_STEPS:
		cands.append(s_k - d)
	for s: float in cands:
		var q: Vector3 = guide.call("point_at", fposmod(s, lap))
		var f: int = 0
		if s < s_k:
			f += GF_BEFORE + (GF_FAR_BACK if s < s_k - 1.0 else 0)
		if space != null:
			ball.transform = Transform3D(Basis(), q)
			for h: Dictionary in space.intersect_shape(ball, 8):
				if not _is_player(h.get("collider"), player):
					f += GF_BODY
					break
		if course != null and course.has_method("ground_at") and q.y - float(course.call("ground_at", q, q.y + 0.05)) < r:
			f += GF_GROUND
		# Builder r7 2026-12-22 (line QA r7: RaceGOW 5 Track 5 G at gate 11 counted gate 12 early - every spot after gate
		# 11 sat in gate 12's wait zone, so the one taken lay before gate 10, and gate 10 is gate 12's opening: flying
		# on through it counted 12; on the lattice tracks the before-spots also sat past the next gate's plane). A spot
		# in the next gate's wait zone will do where the line on from it gets clear of that zone before the gate (the
		# wait ends there; GF_ZONE: still after a spot clear of it, before one behind the gate just passed); a spot whose
		# way on crosses the next gate's opening before the gate itself does not.
		if not _next_clear(q, nxt):
			f += GF_ZONE if _line_clears(guide, lap, s, s_n, nxt) else GF_NEXT
		if s < s_k and _line_crosses(guide, lap, s, s_k, nxt):
			f += GF_NEXT
		if _past_next(q, nxt, t_n):
			f += GF_PAST
		if s > s_k:
			# (Not where the line comes back right past the same spot later on: the drone would be taken for being there.)
			var s_far: float = float(guide.call("_nearest_s", q, s + 0.3, s_k + 3.0))
			if s_far > s + 0.3 + 1e-3 and (guide.call("point_at", fposmod(s_far, lap)) as Vector3).distance_to(q) < 0.05:
				f += GF_BACK
		if space != null and _blocked(space, ray, xf.origin, q, player):
			f += GF_WALL
		if not _clear_all(q, frames):
			f += GF_TRIGGER
		out.append([s, q, f])
		if f == 0 and first_ok:
			break
	return out


# The nose for a spot at s on the line: along the line there, flat; where the line runs (nearly) straight up or down,
# along where it heads next; failing that the gate's way, then the way to the next gate.
static func _g_nose(guide: Node3D, s: float, lap: float, xf: Transform3D, nxt: Dictionary) -> Basis:
	var here: Vector3 = guide.call("point_at", fposmod(s, lap))
	var t: Vector3 = (guide.call("point_at", fposmod(s + 0.1, lap)) as Vector3) - (guide.call("point_at", fposmod(s - 0.1, lap)) as Vector3)
	var h: Vector3 = Vector3(t.x, 0.0, t.z)
	if t.length() < 1e-4 or h.length() < 0.35 * t.length():
		h = Vector3.ZERO
		for k: float in [0.3, 0.6, 1.0, 1.5, 2.5, 4.0]:
			var a: Vector3 = (guide.call("point_at", fposmod(s + k, lap)) as Vector3) - here
			var af: Vector3 = Vector3(a.x, 0.0, a.z)
			if af.length() > 0.2 and af.length() > 0.35 * a.length():
				h = af
				break
	if h.length() < 1e-4:
		return _flat_nose(xf, nxt)
	return Basis(Vector3.UP, atan2(-h.x, -h.z))


static func _flat_nose(xf: Transform3D, nxt: Dictionary) -> Basis:
	var h: Vector3 = Vector3(xf.basis.z.x, 0.0, xf.basis.z.z)
	if h.length() < 0.3:
		var to: Vector3 = (nxt["xf"] as Transform3D).origin - xf.origin
		h = Vector3(to.x, 0.0, to.z)
	if h.length() < 1e-3:
		h = Vector3(0, 0, 1)
	return Basis(Vector3.UP, atan2(-h.x, -h.z))


# No line to go by (a track still being built): out along the gate's own way (up or down for a level opening).
static func _g_plain(xf: Transform3D, nxt: Dictionary) -> Transform3D:
	return Transform3D(_flat_nose(xf, nxt), xf.origin + xf.basis.z.normalized() * 0.6)


# q is past the next gate's plane, the way the line goes through it, inside the reach of its opening. (Every
# candidate lies on the line before that gate's crossing, so the line still leads through it from there; this only
# prefers spots that do not look past it.)
static func _past_next(q: Vector3, nxt: Dictionary, t_n: Vector3) -> bool:
	var nxf: Transform3D = nxt["xf"]
	var lq: Vector3 = nxf.affine_inverse() * q
	var half: Vector2 = (nxt.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5
	var z: float = lq.z if t_n.dot(nxf.basis.z) >= 0.0 else -lq.z
	return absf(lq.x) <= half.x + 0.3 and absf(lq.y) <= half.y + 0.3 and z > 0.0


static func _is_player(o: Variant, player: Node) -> bool:
	if player == null or not (o is Node):
		return false
	return o == player or player.is_ancestor_of(o as Node)


# Something solid (not the drone) between a and b, looked for both ways (one-sided meshes).
static func _blocked(space: PhysicsDirectSpaceState3D, ray: PhysicsRayQueryParameters3D, a: Vector3, b: Vector3, player: Node) -> bool:
	if a.distance_to(b) < 1e-4:
		return false
	var none: Array[RID] = []
	for dir: int in 2:
		ray.from = a if dir == 0 else b
		ray.to = b if dir == 0 else a
		ray.exclude = none
		for attempt: int in 3:
			var h: Dictionary = space.intersect_ray(ray)
			if h.is_empty():
				break
			if not _is_player(h.get("collider"), player):
				return true
			var ex: Array[RID] = ray.exclude
			ex.append(h.get("rid"))
			ray.exclude = ex
	return false


# p is clear of every timed opening's trigger (none within G_CLEAR of its plane, inside its reach).
static func _clear_all(p: Vector3, frames: Array) -> bool:
	for f: Variant in frames:
		var fd: Dictionary = f
		var q: Vector3 = (fd["xf"] as Transform3D).affine_inverse() * p
		var half: Vector2 = (fd.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5
		if absf(q.z) < G_CLEAR and absf(q.x) <= half.x + 0.3 and absf(q.y) <= half.y + 0.3:
			return false
	return true


# A drone put at p can still pass the next gate: outside the zone its wait-until-clear watches (checkpoint.gd
# CLEAR_Z, with what it flies while that is checked) and outside its trigger boxes with the drone's size, so the next
# crossing is a whole new entry.
static func _next_clear(p: Vector3, nxt: Dictionary) -> bool:
	var q: Vector3 = (nxt["xf"] as Transform3D).affine_inverse() * p
	var half: Vector2 = (nxt.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5
	if absf(q.x) <= half.x + 0.3 + G_WAIT_EDGE and absf(q.y) <= half.y + 0.3 + G_WAIT_EDGE \
			and absf(q.z) < Checkpoint.CLEAR_Z + G_WAIT_EDGE:
		return false
	var both: bool = int(nxt.get("shape", 1)) % 100 >= 10
	var z_lo: float = Checkpoint.START_Z - Checkpoint.THICKNESS * 0.5 - G_BODY
	var z_hi: float = (Checkpoint.END_Z if both else Checkpoint.START_Z) + Checkpoint.THICKNESS * 0.5 + G_BODY
	return not (absf(q.x) <= half.x + G_BODY and absf(q.y) <= half.y + G_BODY and q.z > z_lo and q.z < z_hi)


# The line from s on gets clear of the next gate's wait zone (checkpoint.gd CLEAR_Z and the frame reach) before it
# reaches that gate's crossing at s_n: by G_LINE_CLEAR, and further out than the spot itself (in-game G test b19,
# RaceGOW 5 Track 4 gate 10: a spot 8 cm inside the margin, on a line that only closes in on the gate, lost it).
const G_LINE_CLEAR: float = 0.04


static func _zone_out(q: Vector3, half: Vector2) -> float:
	return maxf(absf(q.z) - Checkpoint.CLEAR_Z, maxf(absf(q.x) - half.x - 0.3, absf(q.y) - half.y - 0.3))


static func _line_clears(guide: Node3D, lap: float, s: float, s_n: float, nxt: Dictionary) -> bool:
	var inv: Transform3D = (nxt["xf"] as Transform3D).affine_inverse()
	var half: Vector2 = (nxt.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5
	var need: float = maxf(G_LINE_CLEAR, _zone_out(inv * (guide.call("point_at", fposmod(s, lap)) as Vector3), half) + 0.02)
	var u: float = s + 0.05
	while u < s_n - 0.05:
		if _zone_out(inv * (guide.call("point_at", fposmod(u, lap)) as Vector3), half) >= need:
			return true
		u += 0.05
	return false


# The line from s to s_k (a spot before the gate just passed) flies through the next gate's opening on the way.
static func _line_crosses(guide: Node3D, lap: float, s: float, s_k: float, nxt: Dictionary) -> bool:
	var inv: Transform3D = (nxt["xf"] as Transform3D).affine_inverse()
	var half: Vector2 = (nxt.get("size", Vector2(1.5, 1.5)) as Vector2) * 0.5
	var a: Vector3 = inv * (guide.call("point_at", fposmod(s, lap)) as Vector3)
	var u: float = s
	while u < s_k + 0.05:
		u += 0.05
		var b: Vector3 = inv * (guide.call("point_at", fposmod(u, lap)) as Vector3)
		if (a.z > 0.0) != (b.z > 0.0) and absf(a.z - b.z) > 1e-6:
			var t: float = a.z / (a.z - b.z)
			if absf(lerpf(a.x, b.x, t)) <= half.x + G_BODY and absf(lerpf(a.y, b.y, t)) <= half.y + G_BODY:
				return true
		a = b
	return false


# [s of gate idx, s of the next gate, guide] on the shown racing line for the handler's openings (a section flies a
# slice of them), [] when the line does not match them.
func _line_s_for(loaded: String, frames: Array, idx: int) -> Array:
	if main == null or main.course == null or not is_instance_valid(main.course):
		return []
	var guide: Node3D = main.course.guide
	if guide == null:
		return []
	var gs: PackedFloat32Array = guide.get("gate_s")
	var lap: float = float(guide.get("lap_length"))
	var cps: int = main.course.checkpoints().size()
	if gs.size() != cps or cps < 2 or lap <= 0.0 or (guide.get("loop_points") as PackedVector3Array).size() < 4:
		return []
	var a: int = idx
	if loaded.ends_with(SECTION_SUFFIX):
		if section.is_empty():
			return []
		a = int(section["from"]) + idx
	elif loaded != main.shown_id() or frames.size() != cps:
		return []
	var s_k: float = gs[a % cps]
	var s_n: float = gs[(a + 1) % cps]
	if s_n <= s_k:
		s_n += lap
	return [s_k, s_n, guide]


func _teleport(xf: Transform3D) -> void:
	var gs: Node = Game.gamestate()
	var p: Node3D = Game.player()
	if gs == null or p == null:
		return
	var keep: Variant = gs.get("respawn_transform")
	gs.set("respawn_transform", xf)
	if p.has_method("respawn"):
		p.call("respawn")
	gs.set("respawn_transform", keep)


# The timed openings of the track the handler flies, in its order (a section flies a slice of the shown track).
func _frames_for(loaded: String) -> Array:
	var cps: Array = main.course.checkpoints()
	if loaded == main.shown_id():
		return cps
	if loaded.ends_with(SECTION_SUFFIX) and not section.is_empty():
		var out: Array = []
		for i: int in range(int(section["from"]), int(section["to"]) + 1):
			out.append(cps[i % cps.size()])
		return out
	return []


# Section practice: the shown track's openings from..to (lap order, 0 = start gate; to may be the lap's count =
# back through the start gate) flown over and over from a pad a few metres before the first, each pass timed.
func start_section(from: int, to: int) -> bool:
	var handler: Node = Game.track_handler()
	var cps: Array = main.course.checkpoints()
	var n: int = cps.size()
	if handler == null or n < 2 or from < 0 or to <= from or to > n or to - from >= n:
		return false
	main.test_run = {}
	var dyn: Dictionary = main.course.dynamic_track()
	var gates: Array = (dyn["data"] as Dictionary)["gates"]
	var sub: Array = []
	for i: int in range(from, to + 1):
		sub.append(gates[i % n])
	var id: String = main.shown_id()
	var key: String = "%d-%d" % [from, to]
	var kept: Dictionary = (stats(id).get("sections", {}) as Dictionary).get(key, {})
	section = {"track": id, "from": from, "to": to, "n": sub.size(), "best": int(kept.get("ms", 0)), "last": 0,
			"session_best": 0, "count": 0}
	var spawn: Transform3D = _section_spawn((cps[from] as Dictionary)["xf"], from)
	var sec: Dictionary = dyn.duplicate(true)
	sec["id"] = id + SECTION_SUFFIX
	sec["name"] = "%s  ·  gates %d-%d" % [str(dyn.get("name", "")), from + 1, (to % n) + 1]
	sec["laps"] = 1
	sec["personal_best"] = null
	(sec["data"] as Dictionary)["gates"] = sub
	(sec["data"] as Dictionary)["spawn_point"] = main.course._vec9(spawn, Vector3.ONE)
	Game.set_respawn(spawn)
	handler.call("load_dynamic_track", sec)
	_section_done_at = -1
	Game.set_paused(false)
	return true


func _section_spawn(gate: Transform3D, from: int) -> Transform3D:
	if from == 0:
		return main.course.spawn_transform()
	var fwd: Vector3 = gate.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3(0, 0, 1)
	var pos: Vector3 = gate.origin - fwd * 6.0
	pos.y = main.course.ground_at(pos, pos.y + 2.0) + 0.05
	return Transform3D(Basis(Vector3.UP, atan2(-fwd.x, -fwd.z)), pos)


func section_active() -> bool:
	var handler: Node = Game.track_handler()
	return not section.is_empty() and handler != null and bool(handler.call("has_track")) \
			and str(handler.call("loaded_track_id")) == str(section["track"]) + SECTION_SUFFIX


# The course's opening index of the handler's next gate (sections fly a slice).
func course_next(handler_next: int) -> int:
	if section.is_empty():
		return handler_next
	var n: int = maxi(main.course.checkpoints().size(), 1)
	return (int(section["from"]) + handler_next) % n


func _section_tick(handler: Node) -> void:
	if section.is_empty():
		return
	var started: Variant = handler.get("_race_started_at")
	var timings: Variant = handler.get("_gate_timings")
	if _section_done_at >= 0:
		if Time.get_ticks_msec() - _section_done_at >= SECTION_RESET_MS:
			_section_done_at = -1
			handler.call("reset")      # back onto the section's pad, the section loaded again
		return
	if started == null or not (timings is Array) or (timings as Array).size() < int(section["n"]):
		return
	var ms: int = int((timings as Array)[int(section["n"]) - 1])
	section["last"] = ms
	section["count"] = int(section["count"]) + 1
	var sb: int = int(section["session_best"])
	section["session_best"] = ms if sb == 0 or ms < sb else sb
	var best: int = int(section["best"])
	if main.tracks.ranked(main.course.track) and (best == 0 or ms < best):
		section["best"] = ms
		var st: Dictionary = stats(str(section["track"]))
		var secs: Dictionary = st.get("sections", {})
		secs["%d-%d" % [int(section["from"]), int(section["to"])]] = {"ms": ms, "date": Time.get_datetime_string_from_system(false, true).left(16), "vehicle": Game.vehicle_id()}
		st["sections"] = secs
		_save_stats(str(section["track"]), st)
	_section_done_at = Time.get_ticks_msec()


# ---------------------------------------------------------------------------------------------------- replay

func _replay_node() -> Node:
	var ig: Node = Game.ingame()
	if ig == null:
		return null
	var r: Variant = ig.get("_replay")
	return r as Node if r is Node and is_instance_valid(r) else null


func _process(_delta: float) -> void:
	if main == null or main.course == null or not is_instance_valid(main.course):
		return
	var replay: Node = _replay_node()
	if replay == null:
		if replay_on:
			_replay_close()
		return
	var rt: Variant = replay.get("_track")
	if rt == null or int(rt.get("count")) < 1:
		return
	if not replay_on:
		replay_on = true
		_hold_live(true)
	_replay_tick(replay, rt)


# Wall clock of the replay's playhead (the recorder stamps every sample with it).
static func _replay_unix(replay: Node, rt: Object) -> float:
	var t: float = float(replay.call("replay_time"))
	var i: int = int(rt.call("index_at", t))
	var times: PackedFloat64Array = rt.get("times")
	var unix: PackedFloat64Array = rt.get("unix")
	if i < 0 or i >= unix.size():
		return 0.0
	return unix[i] + (t - times[i])


# The logged run (or the one being flown) that the wall-clock moment falls in, else {}.
func run_at(unix: float) -> Dictionary:
	var cands: Array = []
	if not _run.is_empty():
		var live: Dictionary = _run.duplicate()
		live["stop"] = Time.get_unix_time_from_system()
		cands.append(live)
	for i: int in range(_log.size() - 1, -1, -1):
		var r: Dictionary = _log[i]
		if float(r.get("stop", 0.0)) < unix - 2.0:
			break
		cands.append(r)
	var best: Dictionary = {}
	for r: Dictionary in cands:
		var start: float = float(r.get("start", 0.0))
		# A run is shown from a little before its start gate (the run-up) until its end.
		if unix >= start - 8.0 and unix <= float(r.get("stop", 0.0)) + 1.0:
			if best.is_empty() or start > float(best.get("start", 0.0)):
				best = r
	return best


func _replay_tick(replay: Node, rt: Object) -> void:
	var unix: float = _replay_unix(replay, rt)
	var run: Dictionary = run_at(unix)
	var state: Dictionary = {"unix": unix, "run": run}
	if run.is_empty():
		_show_replay_gates("", -1, false)
		replay_state = state
		return
	var id: String = str(run["track"])
	_show_track_for_replay(id)
	var g: int = maxi(int(run.get("gates", 1)), 1)
	var laps: int = maxi(int(run.get("laps", 1)), 1)
	var elapsed: int = int(round((unix - float(run["start"])) * 1000.0))
	var passes: Array = run.get("passes", [])
	var p: int = 0
	while p < passes.size() and int(passes[p]) <= elapsed:
		p += 1
	# Handler semantics: after p passes the next opening is p % g (a carried-on run's first pass, at 0, is the finish
	# line the run before ended on).
	var next: int = p % g
	var lap: int = 0 if p == 0 else (p - 1) / g + 1
	var finish: bool = next == 0 and lap >= laps
	state["track"] = id
	state["elapsed"] = elapsed
	state["passed"] = p
	state["next"] = next
	state["lap"] = lap
	state["started"] = p > 0
	state["splits"] = passes.slice(0, p).map(func(v: Variant) -> int: return int(v) - int(passes[0]))
	state["drone"] = (replay.call("quad_transform_at", float(replay.call("replay_time"))) as Transform3D).origin
	replay_state = state
	if id.ends_with(SECTION_SUFFIX):
		_show_replay_gates("", -1, false)
	else:
		_show_replay_gates(id, next, finish)


func replay_run_time_s() -> float:
	if replay_state.get("run", {}).is_empty() or not bool(replay_state.get("started", false)):
		return 0.0
	var passes: Array = (replay_state["run"] as Dictionary).get("passes", [])
	return maxf(0.0, float(int(replay_state.get("elapsed", 0)) - (int(passes[0]) if not passes.is_empty() else 0)) / 1000.0)


# Laps finished in the replayed run up to the playhead (ms each).
func replay_laps() -> Array:
	var run: Dictionary = replay_state.get("run", {})
	if run.is_empty():
		return []
	var g: int = maxi(int(run.get("gates", 1)), 1)
	var passes: Array = run.get("passes", [])
	var p: int = int(replay_state.get("passed", 0))
	var out: Array = []
	var k: int = g
	while k < p:
		out.append(int(passes[k]) - int(passes[k - g]))
		k += g
	return out


func _show_track_for_replay(id: String) -> void:
	var target: String = id.trim_suffix(SECTION_SUFFIX)
	if target == _replay_track:
		return
	_replay_track = target
	_free_replay_gates()
	if target == main.shown_id():
		return
	# Back on the track that was shown before the replay?
	if not _replay_restore.is_empty() and str(_replay_restore.get("id", "")) == target:
		main.course.show_track(_replay_restore)
		_replay_restore = {}
		return
	var t: Dictionary = main.tracks.get_track(main.tracks.base_id(target))
	if t.is_empty():
		return
	if _replay_restore.is_empty():
		_replay_restore = main.course.track.duplicate(true)
	if main.tracks.is_mirror_id(target):
		main.course.show_track(main.tracks.mirrored(t, main.catalog))
	else:
		main.course.show_track(t.duplicate(true))


# The replay's own gate lights: built from the shown course, lit by the replayed run's state.
func _show_replay_gates(id: String, next: int, finish: bool) -> void:
	if id == "" or next < 0:
		for g: Node in _replay_gates:
			(g as Node).call("set_inactive")
		return
	if _replay_gates.is_empty():
		_build_replay_gates()
	for i: int in _replay_gates.size():
		var g: Node = _replay_gates[i]
		g.call("set_finish", finish and i == next)
		if i == next:
			g.call("set_active", Callable())
		else:
			g.call("set_inactive")


func _build_replay_gates() -> void:
	_free_replay_gates()
	var map: Node3D = Game.map_node()
	if map == null:
		return
	_replay_root = Node3D.new()
	_replay_root.name = "ZRReplayGates"
	map.add_child(_replay_root)
	var dyn: Dictionary = main.course.dynamic_track()
	for item: Dictionary in (dyn["data"] as Dictionary)["gates"]:
		var v: Array = item["transform"]
		var node: Node3D = Node3D.new()
		node.set_script(Checkpoint)
		node.position = Vector3(float(v[0]), float(v[1]), float(v[2]))
		node.rotation = Vector3(float(v[3]), float(v[4]), float(v[5]))
		node.scale = Vector3(float(v[6]), float(v[7]), float(v[8]))
		_replay_root.add_child(node)
		# Replay lights only: no trigger may fire.
		for c: Node in node.get_children():
			if c is Area3D:
				(c as Area3D).monitoring = false
		_replay_gates.append(node)


func _free_replay_gates() -> void:
	for g: Node in _replay_gates:
		if is_instance_valid(g):
			g.call("set_inactive")
	_replay_gates.clear()
	if _replay_root != null and is_instance_valid(_replay_root):
		_replay_root.get_parent().remove_child(_replay_root)
		_replay_root.free()
	_replay_root = null


# The live race's gate lights go dark while a replay plays (they keep their state and come back after).
func _hold_live(on: bool) -> void:
	if on:
		_held.clear()
		var handler: Node = Game.track_handler()
		var active: Variant = handler.get("_active_track") if handler != null else null
		if active is Dictionary:
			for g: Variant in (active as Dictionary).get("gates", []):
				if g is Node and is_instance_valid(g) and (g as Node).has_method("set_hold"):
					(g as Node).call("set_hold", true)
					_held.append(g)
	else:
		for g: Variant in _held:
			if is_instance_valid(g):
				(g as Node).call("set_hold", false)
		_held.clear()


func _replay_close() -> void:
	replay_on = false
	replay_state = {}
	_free_replay_gates()
	if not _replay_restore.is_empty():
		main.course.show_track(_replay_restore)
		_replay_restore = {}
	_replay_track = ""
	_hold_live(false)


func in_replay() -> bool:
	return replay_on
