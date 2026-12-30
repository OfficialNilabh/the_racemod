extends Node
# The race in the game's replay (Space, or a saved replay), owner 2026-12-19 and 2026-12-30: "issues with replay system i want
# the other things like race gate lighting up and splits and lap time to play along with the replay". At every moment of the
# recording it shows what the pilot saw then: the track that was loaded, its next gate lit (the start gate while waiting for
# the clock, chequered at the finish), the flags of the stretch, the racing line ahead, the timer and the lap, the splits
# against the best time of that day, the laps so far, the finish time with its difference for three seconds, the ghost, and
# the gate and finish sounds. A video exported from the replay has it all too (Race times, Racing line: switches in the side
# bar). Nothing of the live race is touched: these are gate lights of its own, the live ones are held dark meanwhile.
#
# What was flown comes from laps.gd, on the wall clock the game stamps on every sample of its recording. A replay saved to a
# file gets its races appended after the game's own data (the game reads only up to its end): MAGIC, packed size, size, then
# zstd of JSON {"v": 1, "runs": [...], "loads": [...], "tracks": [...]}, times in seconds of the wall clock. Files saved
# before that have none; for those the old race_log.json (Ver 1.0.1) is looked up while it is still there.

const Game = preload("res://racemod/game.gd")
const UI = preload("res://racemod/ui.gd")
const Checkpoint = preload("res://racemod/checkpoint.gd")
const Osd = preload("res://racemod/race_osd.gd")

const SECTION: String = "#section"         # = laps.gd SECTION_SUFFIX
const MAGIC: String = "ZRRUNS01"
const MAX_BYTES: int = 16 << 20
const OLD_LOG: String = "user://racemod/data/race_log.json"
const OLD_LOG_DAYS: float = 14.0
const FINISH_S: float = 3.0                # as long as the game shows a finish time
const JUMP_S: float = 0.25                 # further in one picture than this is a seek, not playing
const LAP_ROWS: int = 5
const SPLIT_ROWS: int = 6
const FLAG_PITCH: float = 1.35             # the gate sound at a flag (flags.gd)
const GOOD: Color = Color(0.35, 1.0, 0.5)
const BAD: Color = Color(1.0, 0.38, 0.32)
const DIM: Color = Color(0.72, 0.76, 0.84)

var main: Node
var laps: Node

var on: bool = false
# {unix, run, load, track, next, lap, started, finish, passed, elapsed, splits, drone, done}; "track" "" = no race then
var state: Dictionary = {}

# --- the recording that is open ---
var _node: Node                            # the game's replay
var _rt: Object                            # its samples (ReplayTrack)
var _runs: Array = []                      # as laps.gd keeps them, by start
var _loads: Array = []
var _run_at: PackedFloat64Array = PackedFloat64Array()
var _load_at: PackedFloat64Array = PackedFloat64Array()
var _finishes: Array = []                  # the finished runs, by the moment they ended
var _finish_at: PackedFloat64Array = PackedFloat64Array()
var _sounds: Array = []                    # [player node, pitch] at _sound_at
var _sound_at: PackedFloat64Array = PackedFloat64Array()
var _laps_of: Dictionary = {}              # course -> [[moment, ms, practice, first lap after a break]]
var _legs: Dictionary = {}                 # "run|passes" -> {flag slot: moment it was flown round}

var _t: float = -1.0
var _dirty: bool = true
var _course_key: String = "?"
var _have_course: bool = false
var _swapped: bool = false                 # another course than the player's stands there now
var _restore: Dictionary = {}
var _gates: Array = []
var _gates_root: Node3D
var _lit: Array = []
var _osd: Variant = null                   # freed with the game's replay, so not typed
var _export_osd: Variant = null
var _row: Variant = null
var _panel_key: String = ""
var _panel: Dictionary = {}


func _init() -> void:
	name = "ZRReplay"
	process_priority = 10                  # after the game's replay has set its picture, also each one of a video


func setup(p_main: Node, p_laps: Node) -> void:
	main = p_main
	laps = p_laps
	if FileAccess.file_exists(OLD_LOG) and Time.get_unix_time_from_system() - float(FileAccess.get_modified_time(OLD_LOG)) > OLD_LOG_DAYS * 86400.0:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(OLD_LOG))


func _process(_delta: float) -> void:
	if main == null or main.course == null or not is_instance_valid(main.course):
		return
	var node: Node = laps._replay_node()
	if node == null:
		if on:
			_close()
		return
	if not on:
		_open(node)
	var rt: Variant = node.get("_track")
	if rt == null or int(rt.get("count")) < 1:
		return
	if not is_same(rt, _rt):
		_bind(rt)
	var t: float = float(node.call("replay_time"))
	if t != _t or _dirty:
		_tick(t)
	_place()


# ---------------------------------------------------------------------------------------------------- open, close

func _open(node: Node) -> void:
	on = true
	_node = node
	_t = -1.0
	_dirty = true
	state = {}
	main.hud.visible = false
	main.flags.update_race(false, 0, false)
	main.course.set_line_visible(false)
	main.ghost.replay_start()
	_hold_live(true)
	var cover: Node = node.get_node_or_null("%ExportCover")
	if cover != null:
		_osd = Osd.new()
		cover.get_parent().add_child(_osd)
		cover.get_parent().move_child(_osd, cover.get_index())
	_add_switches(node)
	var button: BaseButton = node.get_node_or_null("%ExportButton") as BaseButton
	if button != null:
		button.pressed.connect(_exported)


func _close() -> void:
	on = false
	state = {}
	_node = null
	_rt = null
	_osd = null
	_export_osd = null
	_row = null
	_panel_key = ""
	_free_gates()
	main.flags.update_race(false, 0, false)
	_runs = []
	_loads = []
	_finishes = []
	_sounds = []
	_laps_of = {}
	_legs = {}
	if _swapped:
		_swapped = false
		if _restore.is_empty():
			main.course.clear()
		else:
			main.course.show_track(_restore)
			main.course.dynamic_track()      # the edge lights of its flags again, for the live gates
		_restore = {}
		var handler: Node = Game.track_handler()
		if handler != null and bool(handler.call("has_track")) and not bool(handler.call("race_running")):
			handler.call("reset")            # the game put a running race back to its start while the other course stood here
	_course_key = "?"
	main.ghost.replay_end()
	_line_clock(-1.0)
	main.course.guide.reset_follow()
	_hold_live(false)


# The live race's gate lights go dark while a replay plays (they keep their state and come back after).
func _hold_live(dark: bool) -> void:
	var handler: Node = Game.track_handler()
	var active: Variant = handler.get("_active_track") if handler != null else null
	var next: Node = null
	for g: Variant in (active as Dictionary).get("gates", []) if active is Dictionary else []:
		if is_instance_valid(g) and g is Node and (g as Node).has_method("set_hold"):
			(g as Node).call("set_hold", dark)
			if ((g as Node).get("_on_passed") as Callable).is_valid():
				next = g
	if next != null and not dark:
		next.call("set_hold", false)        # last: another gate may share its flag's edge light


# Two switches in the replay's side bar, under the ones for the video.
func _add_switches(node: Node) -> void:
	var rows: Node = node.get_node_or_null("%VideoRows")
	if rows == null or rows.get_parent() == null:
		return
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "ZRRaceSwitches"
	row.visible = false
	for spec: Array in [["replay_times", "Race times", "The timer, laps and splits of the race, here and in the exported video"],
			["replay_line", "Racing line", "The racing line ahead of the drone, here and in the exported video"]]:
		if row.get_child_count() > 0:
			var gap: Control = Control.new()
			gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(gap)
		var box: HBoxContainer = HBoxContainer.new()
		box.add_theme_constant_override("separation", 12)
		var label: Label = Label.new()
		label.text = str(spec[1])
		box.add_child(label)
		var button: CheckButton = CheckButton.new()
		button.name = str(spec[0])
		button.focus_mode = Control.FOCUS_NONE
		button.tooltip_text = str(spec[2])
		button.set_pressed_no_signal(_wanted(str(spec[0])))
		button.toggled.connect(func(pressed: bool) -> void:
			main.tracks.prefs[str(spec[0])] = pressed
			main.tracks.save_prefs()
			_dirty = true)
		box.add_child(button)
		row.add_child(box)
	rows.get_parent().add_child(row)
	rows.get_parent().move_child(row, rows.get_index() + 1)
	_row = row


# The line starts as it is in flight, until it is switched here.
func _wanted(pref: String) -> bool:
	return bool(main.tracks.prefs.get(pref, main.tracks.prefs.get("line", true) if pref == "replay_line" else true))


# ---------------------------------------------------------------------------------------------------- the recording

func _bind(rt: Object) -> void:
	_rt = rt
	_t = -1.0
	_dirty = true
	_course_key = "?"
	_legs = {}
	var unix: PackedFloat64Array = rt.get("unix")
	var from: float = unix[0]
	var to: float = unix[unix.size() - 1]
	var path: String = str(_node.get("_shown_file"))
	var found: Dictionary = laps.flown() if path == "" else read_file(path)
	if path != "" and found.is_empty():
		found = _old_log()
	var inside: Callable = func(e: Dictionary) -> bool: return float(e["stop"]) >= from and float(e["start"]) <= to
	var by_start: Callable = func(a: Dictionary, b: Dictionary) -> bool: return float(a["start"]) < float(b["start"])
	_runs = (found.get("runs", []) as Array).filter(inside)
	_loads = (found.get("loads", []) as Array).filter(inside)
	_runs.sort_custom(by_start)
	_loads.sort_custom(by_start)
	_run_at = PackedFloat64Array()
	_load_at = PackedFloat64Array()
	_finishes = []
	_finish_at = PackedFloat64Array()
	_sounds = []
	_sound_at = PackedFloat64Array()
	_laps_of = {}
	for i: int in _loads.size():
		var ready: Dictionary = _loads[i]
		_load_at.append(float(ready["start"]))
		# An own track may have been changed between two races: each time it stood ready is looked at by itself.
		ready["key"] = "%s|%d" % [_course_id(str(ready["track"])), i if ready.has("course") or ready.has("form") else -1]
	for run: Dictionary in _runs:
		_run_at.append(float(run["start"]))
		_note(run)
	if is_instance_valid(_row):
		_row.visible = not _loads.is_empty() or not _runs.is_empty()


# The laps, the finish and the gate sounds of a run.
func _note(run: Dictionary) -> void:
	var start: float = float(run["start"])
	var passes: Array = run["passes"]
	var carry: bool = bool(run["carry"])
	var over: bool = str(run.get("end", "")) == "finish" and not passes.is_empty()
	var course: String = _course_id(str(run["track"]))
	var section: bool = str(run["track"]).ends_with(SECTION)
	if not section and not _laps_of.has(course):
		_laps_of[course] = []
	var g: int = maxi(int(run["gates"]), 1)
	for k: int in passes.size():
		var at: float = start + float(passes[k]) / 1000.0
		if not section and k >= g and k % g == 0:
			(_laps_of[course] as Array).append([at, int(passes[k]) - int(passes[k - g]), _practice(run, int(passes[k])), k == g and not carry])
		if k == 0 and carry:
			continue                       # the finish line of the run before
		var kind: String = "GatePassed"
		if over and not section and k == passes.size() - 1:
			var pb: int = int(run.get("pb", -1))
			kind = "NewPB" if pb == 0 or _total(run) <= pb else "FinishPassed"
		_sound_at.append(at)
		_sounds.append([kind, 0.9 + 0.2 * fposmod(at * 7.31, 1.0)])
	if over and not section:
		_finishes.append(run)
		_finish_at.append(float(run["stop"]))


# Had the drone been put back to a gate (G) by then?
static func _practice(run: Dictionary, ms: int) -> bool:
	return bool(run.get("assisted", false)) and ms >= int(run.get("practice_from", 0))


# The time of a finished run.
static func _total(run: Dictionary) -> int:
	var passes: Array = run["passes"]
	return int(run["ms"]) if int(run.get("ms", 0)) > 0 else int(passes[-1]) - int(passes[0])


func _course_id(track: String) -> String:
	return main.tracks.lap_free(track.trim_suffix(SECTION))


# Wall clock at a moment of the recording (the recorder stamps every sample with it), and back.
func _unix_at(t: float) -> float:
	var i: int = int(_rt.call("index_at", t))
	return (_rt.get("unix") as PackedFloat64Array)[i] + (t - (_rt.get("times") as PackedFloat64Array)[i])


func _sample_at(unix: float) -> int:
	var all: PackedFloat64Array = _rt.get("unix")
	return clampi(all.bsearch(unix, false) - 1, 0, all.size() - 1)


# The last of a list that had started by then, if it was still going on.
static func _going(list: Array, starts: PackedFloat64Array, unix: float) -> Dictionary:
	var i: int = starts.bsearch(unix, false) - 1
	return list[i] if i >= 0 and unix <= float(list[i]["stop"]) else {}


# What the race stood at then, in the terms of the game's TrackHandler: after p passes the next opening is p % gates (the
# first pass of a carried-on run, at 0, is the finish line the run before ended on).
func _work_out(unix: float) -> Dictionary:
	var run: Dictionary = _going(_runs, _run_at, unix)
	var ready: Dictionary = _going(_loads, _load_at, unix)
	var out: Dictionary = {"unix": unix, "run": run, "load": ready, "track": str(run.get("track", ready.get("track", ""))), "next": 0, "lap": 0,
			"started": false, "finish": false, "passed": 0, "elapsed": 0, "splits": [], "done": {}}
	if str(out["track"]) == "":
		return out
	if run.is_empty():
		out["next"] = int(ready.get("from", 0))
	else:
		var passes: Array = run["passes"]
		var g: int = maxi(int(run["gates"]), 1)
		var elapsed: int = maxi(int(round((unix - float(run["start"])) * 1000.0)), 0)
		var p: int = 0
		var hi: int = passes.size()
		while p < hi:
			var mid: int = (p + hi) / 2
			if int(passes[mid]) <= elapsed:
				p = mid + 1
			else:
				hi = mid
		out["elapsed"] = elapsed
		out["passed"] = p
		out["started"] = p > 0
		out["next"] = p % g + int(run.get("from", 0))
		out["lap"] = 0 if p == 0 else (p - 1) / g + 1
		out["finish"] = p > 0 and p % g == 0 and int(out["lap"]) >= int(run["laps"])
		out["splits"] = passes.slice(0, p).map(func(v: int) -> int: return v - int(passes[0]))
	var f: int = _finish_at.bsearch(unix, false) - 1
	if f >= 0 and unix - _finish_at[f] < FINISH_S and _course_id(str(_finishes[f]["track"])) == _course_id(str(out["track"])):
		out["done"] = {"ms": _total(_finishes[f]), "pb": int(_finishes[f].get("pb", -1))}
	return out


func _tick(t: float) -> void:
	var jumped: bool = _t < 0.0 or t < _t or t - _t > JUMP_S
	var before: float = float(state.get("unix", 0.0))
	_t = t
	_dirty = false
	state = _work_out(_unix_at(t))
	state["drone"] = (_rt.get("positions") as PackedVector3Array)[int(_rt.call("index_at", t))]
	if str(state["track"]) != "":
		_show_course(state["load"] if not (state["load"] as Dictionary).is_empty() else state["run"])
	var shown: bool = str(state["track"]) != "" and _have_course
	var started: bool = shown and bool(state["started"])
	_light(shown)
	main.flags.update_race(shown, int(state["next"]), started)
	var leg: Dictionary = _leg(state["run"], int(state["passed"])) if started else {}
	main.flags.replay_dark(leg, float(state["unix"]))
	var line: bool = shown and _wanted("replay_line")
	main.course.set_line_visible(line)
	if line:
		if jumped:
			main.course.guide.reset_follow()
		main.course.guide.set_preview(false)
		main.course.guide.set_progress(int(state["next"]), started, state["drone"])
		_line_clock(t)
	main.ghost.replay_pose(str(state["track"]), _ghost_time() if started else -1.0)
	_write()
	if not jumped and before > 0.0:
		_play(before, float(state["unix"]), leg)


# The arrows on the line run with the recording, so they run evenly in a video however long a picture of it takes.
func _line_clock(t: float) -> void:
	var mat: ShaderMaterial = main.course.guide.get("_material") as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("clock", t)


func run_time_s() -> float:
	if not bool(state.get("started", false)):
		return 0.0
	return float(int(state["elapsed"]) - int(((state["run"] as Dictionary)["passes"] as Array)[0])) / 1000.0


# The best run flies along, unless it is the very run that is shown.
func _ghost_time() -> float:
	var run: Dictionary = state["run"]
	if str(state["track"]).ends_with(SECTION):
		return -1.0
	if str(run.get("end", "")) == "finish" and _total(run) == main.tracks.best_ms(str(state["track"])):
		return -1.0
	return run_time_s()


# For the clock of the court's board (board.gd): {} while no race runs.
func clock() -> Dictionary:
	if not bool(state.get("started", false)):
		return {}
	return {"ms": int(round(run_time_s() * 1000.0)), "timings": state["splits"], "best": (state["run"] as Dictionary).get("best", [])}


# ---------------------------------------------------------------------------------------------------- the course

func _show_course(entry: Dictionary) -> void:
	var id: String = _course_id(str(entry["track"]))
	var key: String = str(entry.get("key", id + "|-1"))
	if key == _course_key:
		return
	_course_key = key
	_free_gates()
	var want: Dictionary = _course_of(entry, id)
	_have_course = not want.is_empty()
	if not _have_course:
		return
	var now: Dictionary = main.course.track
	if not now.is_empty() and main.tracks.lap_free(str(now.get("id", ""))) == id and _course_hash(now) == _course_hash(want):
		return
	if not _swapped:
		_swapped = true
		_restore = now
	main.course.show_track(want)


# The gates and the way through them, whatever the number of laps.
func _course_hash(track: Dictionary) -> String:
	var t: Dictionary = track.duplicate()
	t["laps"] = 0
	return main.tracks.layout_hash(t)


# The track as it was flown: an own one as it stood then, a shipped one from the library; a file brings the track along for
# where the library has it differently now, or not at all.
func _course_of(entry: Dictionary, id: String) -> Dictionary:
	var course: Variant = entry.get("course")
	if course is Dictionary:
		return course
	var here: Dictionary = main.tracks.race_of(id, main.catalog)
	var form: Variant = entry.get("form")
	if not (form is Dictionary) or (not here.is_empty() and _course_hash(main.tracks.get_track(main.tracks.base_id(id))) == str(entry.get("layout", ""))):
		return here
	var out: Dictionary = main.tracks._clean((form as Dictionary).duplicate(true))
	if out.is_empty():
		return here
	out["builtin"] = false
	out["id"] = id
	if main.tracks.is_mirror_id(id) and not bool(entry.get("as_is", false)):
		out["id"] = main.tracks.base_id(id)
		out = main.tracks.mirrored(out, main.catalog)
	return out


# The replay's own gate lights, built from the shown course.
func _light(shown: bool) -> void:
	var want: Array = [shown, int(state["next"]), bool(state["finish"])]
	if want == _lit:
		return
	_lit = want
	if shown and _gates.is_empty():
		_build_gates()
	for g: Node in _gates:
		g.call("set_inactive")              # all before the next one: two gates may share one flag's edge light
	if shown and not _gates.is_empty():
		var next: Node = _gates[posmod(int(want[1]), _gates.size())]
		next.call("set_finish", bool(want[2]))
		next.call("set_active", Callable())


func _build_gates() -> void:
	var map: Node3D = Game.map_node()
	if map == null:
		return
	_gates_root = Node3D.new()
	_gates_root.name = "ZRReplayGates"
	map.add_child(_gates_root)
	var dyn: Dictionary = main.course.dynamic_track()
	for item: Dictionary in (dyn["data"] as Dictionary)["gates"]:
		var v: Array = item["transform"]
		var gate: Node3D = Node3D.new()
		gate.set_script(Checkpoint)
		gate.set("lights_only", true)
		gate.position = Vector3(float(v[0]), float(v[1]), float(v[2]))
		gate.rotation = Vector3(float(v[3]), float(v[4]), float(v[5]))
		gate.scale = Vector3(float(v[6]), float(v[7]), float(v[8]))
		_gates_root.add_child(gate)
		_gates.append(gate)


func _free_gates() -> void:
	_gates.clear()
	_lit = []
	if _gates_root != null and is_instance_valid(_gates_root):
		_gates_root.get_parent().remove_child(_gates_root)
		_gates_root.free()
	_gates_root = null


# When each flag between two gates was flown round, from the path that was flown: {slot: moment}. `passed` gates of the run
# are behind the drone. Worked out once a stretch.
func _leg(run: Dictionary, passed: int) -> Dictionary:
	var key: String = "%f|%d|%s" % [float(run["start"]), passed, _course_key]
	if _legs.has(key):
		return _legs[key]
	var out: Dictionary = {}
	_legs[key] = out
	var panels: Array = main.flags.replay_panels()
	if panels.is_empty():
		return out
	var passes: Array = run["passes"]
	var start: float = float(run["start"])
	var a: int = _sample_at(start + float(passes[passed - 1]) / 1000.0)
	var b: int = _sample_at(start + float(passes[passed]) / 1000.0 if passed < passes.size() else float(run["stop"]))
	var points: PackedVector3Array = _rt.get("positions")
	var cuts: PackedByteArray = _rt.get("cuts")
	var unix: PackedFloat64Array = _rt.get("unix")
	for panel: Array in panels:
		var inv: Transform3D = (panel[1] as Transform3D).affine_inverse()
		var w: float = float(panel[2]) * 0.5 + 0.1
		var h: float = float(panel[3]) * 0.5 + 0.1
		var was: Vector3 = inv * points[a]
		var i: int = a
		while i < b:
			var from: int = i
			i = mini(i + 4, b)
			var p: Vector3 = inv * points[i]
			if was.z < 0.0 and p.z >= 0.0:
				var at: Vector3 = was.lerp(p, was.z / (was.z - p.z))
				if absf(at.x) <= w and absf(at.y) <= h and not cuts.slice(from + 1, i + 1).has(1):
					out[panel[0]] = unix[i]
					break
			was = p
	return out


# ---------------------------------------------------------------------------------------------------- times on the picture

func _place() -> void:
	if not is_instance_valid(_osd):
		return
	var ig: Node = Game.ingame()
	var game_osd: Control = ig.get_node_or_null("%OSD") as Control if ig != null else null
	var cover: Control = _node.get_node_or_null("%ExportCover") as Control
	var area: Rect2 = Rect2(game_osd.position, game_osd.size) if game_osd != null and game_osd.size.y > 1.0 else (cover.get_rect() if cover != null else Rect2())
	_osd.place(area, clampf(minf(area.size.x / 1000.0, area.size.y / 760.0), 0.6, 1.0))


func _write() -> void:
	var texts: Dictionary = {}
	var shown: bool = str(state["track"]) != "" and _wanted("replay_times")
	var run: Dictionary = state["run"]
	if shown:
		texts["timer"] = "%.2fs" % run_time_s()
		if bool(state["started"]) and not str(state["track"]).ends_with(SECTION):
			texts["lap"] = "LAP %d / %d" % [clampi(int(state["lap"]), 1, int(run["laps"])), int(run["laps"])]
		var done: Dictionary = state["done"]
		if not done.is_empty():
			texts["finish"] = "%.3fs" % (float(int(done["ms"])) / 1000.0)
			if int(done["pb"]) > 0:
				var gap: int = int(done["ms"]) - int(done["pb"])
				texts["diff"] = ("+" if gap > 0 else "") + "%.3fs" % (float(gap) / 1000.0)
				texts["diff_color"] = Color.RED if gap > 0 else Color.GREEN
	var known: Array = _laps_of.get(_course_id(str(state["track"])), [])
	var laps_done: int = 0
	while laps_done < known.size() and float(known[laps_done][0]) <= float(state["unix"]):
		laps_done += 1
	var key: String = "%s|%s|%s|%d|%d|%s" % [shown, state["track"], run.get("start", 0.0), int(state["passed"]), laps_done, _practice(run, int(state["elapsed"]))]
	if key != _panel_key:
		_panel_key = key
		_panel = _panel_now(known.slice(0, laps_done)) if shown else {}
	for osd: Variant in [_osd, _export_osd]:
		if is_instance_valid(osd):
			osd.write(texts, _panel, key)


# The panel of hud.gd at that moment: the last gates with the time each took and how far the run was ahead or behind.
func _panel_now(known: Array) -> Dictionary:
	var run: Dictionary = state["run"]
	var section: bool = str(state["track"]).ends_with(SECTION)
	var rows: Array = []
	var title: String = "SPLITS"
	var g: int = maxi(int(run.get("gates", 1)), 1)
	var n: int = maxi(_gates.size(), 1)
	var from: int = int(run.get("from", 0))
	var splits: Array = state["splits"]
	if section:
		var ready: Dictionary = state["load"]
		title = "SECTION   gate %d  >  gate %d" % [int(ready.get("from", from)) + 1, int(ready.get("to", from + g - 1)) % n + 1]
	elif bool(state["started"]):
		title = "SPLITS   lap %d / %d" % [clampi(int(state["lap"]), 1, int(run["laps"])), int(run["laps"])]
	if splits.size() < 2:
		rows.append([["Clock running" if bool(state["started"]) else "Waiting for the first gate", 14, DIM, 0.0, false]])
	var best: Array = run.get("best", [])
	for k: int in range(maxi(1, splits.size() - SPLIT_ROWS), splits.size()):
		var at_lap: bool = not section and k % g == 0
		var gap: Array = ["", 15, DIM, 62.0, true]
		if k < best.size():
			var ms: int = int(splits[k]) - int(best[k])
			gap = [("+" if ms > 0 else "-") + ("%.2f" % (absf(float(ms)) / 1000.0)), 15, BAD if ms > 0 else GOOD, 62.0, true]
		rows.append([["Lap %d" % (k / g) if at_lap else "Gate %d" % ((from + k % g) % n + 1), 15, DIM, 70.0, false],
				[UI.time_text(int(splits[k]) - int(splits[k - 1])), 15, Color.WHITE, 0.0, true], gap])
	if _practice(run, int(state["elapsed"])):
		rows.append([["Practice: put back to a gate", 13, DIM, 0.0, false]])
	if not known.is_empty() and not section:
		var fastest: int = 0
		var three: int = 0
		var row: int = 0
		for i: int in known.size():
			var ms: int = int(known[i][1])
			if bool(known[i][2]):
				row = 0
				continue
			row = 1 if bool(known[i][3]) else row + 1
			fastest = ms if fastest == 0 else mini(fastest, ms)
			if row >= 3:
				var sum: int = ms + int(known[i - 1][1]) + int(known[i - 2][1])
				three = sum if three == 0 else mini(three, sum)
		rows.append("-")
		rows.append([["LAPS", 14, UI.ACCENT, 70.0, false], ["so far  %d" % known.size(), 13, DIM, 0.0, true]])
		for i: int in range(maxi(0, known.size() - LAP_ROWS), known.size()):
			var ms: int = int(known[i][1])
			var practice: bool = bool(known[i][2])
			var first: bool = ms == fastest and not practice
			rows.append([["Lap %d" % (i + 1), 15, DIM, 70.0, false], [UI.time_text(ms), 15, UI.GOLD if first else Color.WHITE, 0.0, true],
					["practice" if practice else ("best" if first else "+%.2f" % (float(ms - fastest) / 1000.0)), 13, DIM if practice else (GOOD if first else BAD), 62.0, true]])
		if fastest > 0:
			rows.append([["Best lap", 14, DIM, 120.0, false], [UI.time_text(fastest), 14, Color.WHITE, 0.0, true]])
		if three > 0:
			rows.append([["Best 3 in a row", 14, DIM, 120.0, false], [UI.time_text(three), 14, Color.WHITE, 0.0, true]])
	return {"title": title, "gold": bool(run.get("ranked", false)), "rows": rows}


# ---------------------------------------------------------------------------------------------------- sound

# While it plays at its own speed: the gates and flags passed since the last picture, with the replay's own sound switch.
func _play(before: float, now: float, leg: Dictionary) -> void:
	if not bool(_node.get("_playing")) or bool(_node.call("is_exporting")) or not get_window().has_focus():
		return
	var button: BaseButton = _node.get_node_or_null("%SoundCheckbox") as BaseButton
	if button != null and not button.button_pressed:
		return
	var i: int = _sound_at.bsearch(before, false)
	while i < _sound_at.size() and _sound_at[i] <= now:
		Game.race_sound(str(_sounds[i][0]), float(_sounds[i][1]))
		i += 1
	for slot: Variant in leg:
		if float(leg[slot]) > before and float(leg[slot]) <= now:
			Game.race_sound("GatePassed", FLAG_PITCH)


# ---------------------------------------------------------------------------------------------------- export

# After the game's own handler of the export button: the file it saved gets the races, the video its times and sounds.
func _exported() -> void:
	if not is_instance_valid(_node) or _rt == null:
		return
	var path: String = str(_node.get("_last_output_path"))
	if path.get_extension() == "zonereplay" and path != str(_node.get("_shown_file")) and FileAccess.file_exists(path):
		append_to_file(path)
	var video: Variant = _node.get("_exporter")
	if not (video is Object) or not bool(video.call("is_running")):
		return
	var frame: SubViewport = video.get("_frame") as SubViewport
	if frame != null:
		_export_osd = Osd.new()
		frame.add_child(_export_osd)
		_export_osd.place(Rect2(Vector2.ZERO, Vector2(frame.size)), float(mini(frame.size.x, frame.size.y)) / 1080.0)
	var motor: Variant = video.get("_sound_thread")
	if motor is Thread:
		var hits: Array = _hits(float(video.get("_start")), float(video.get("frames_total")) / maxf(float(video.get("_fps")), 1.0))
		if not hits.is_empty():
			var thread: Thread = Thread.new()
			if thread.start(_mix.bind(motor, str(video.get("_sound_path")), video.get("_sound_cancelled"), hits)) == OK:
				video.set("_sound_thread", thread)
	_panel_key = ""
	_dirty = true


# The race sounds of a stretch of the recording: [seconds into it, stream, pitch].
func _hits(from: float, length: float) -> Array:
	var out: Array = []
	var handler: Node = Game.track_handler()
	if handler == null:
		return out
	var streams: Dictionary = {}
	for kind: String in ["GatePassed", "FinishPassed", "NewPB"]:
		var player: AudioStreamPlayer = handler.get_node_or_null(kind) as AudioStreamPlayer
		if player != null and player.stream != null:
			streams[kind] = player.stream
	var times: PackedFloat64Array = _rt.get("times")
	var unix: PackedFloat64Array = _rt.get("unix")
	var add: Callable = func(at: float, kind: String, pitch: float) -> void:
		var i: int = _sample_at(at)
		var t: float = times[i] + clampf(at - unix[i], 0.0, 0.05) - from
		if streams.has(kind) and t >= 0.0 and t < length and at >= unix[0]:
			out.append([t, streams[kind], pitch])
	for i: int in _sounds.size():
		add.call(_sound_at[i], str(_sounds[i][0]), float(_sounds[i][1]))
	# The flags stand on the courses: each course that was flown is put up for a moment.
	var a: float = _unix_at(from)
	var b: float = _unix_at(from + length)
	for run: Dictionary in _runs:
		if float(run["stop"]) < a or float(run["start"]) > b:
			continue
		var ready: Dictionary = _going(_loads, _load_at, float(run["start"]) + 0.001)
		_show_course(ready if not ready.is_empty() else run)
		if not _have_course:
			continue
		var g: int = maxi(int(run["gates"]), 1)
		for p: int in range(1, (run["passes"] as Array).size() + 1):
			main.flags.update_race(true, p % g + int(run.get("from", 0)), true)
			var leg: Dictionary = _leg(run, p)
			for slot: Variant in leg:
				add.call(float(leg[slot]), "GatePassed", FLAG_PITCH)
	return out


# On a thread: waits for the game's own sound file (the motors), then puts the race sounds into it.
static func _mix(motor: Thread, path: String, cancelled: Array, hits: Array) -> int:
	var error: int = int(motor.wait_to_finish())
	if error != OK or cancelled[0]:
		return error
	const RATE: int = 48000
	const HEAD: int = 44
	var file: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE)
	if file == null:
		return OK                          # the video is worth more than its gate sounds
	var ends: int = file.get_length()
	# As loud next to the motors as in flight: there twice the game's volume against once, here the motors are at -3 dB.
	var gain: float = 2.0 * db_to_linear(-3.0)
	var rate: float = AudioServer.get_mix_rate() / (float(RATE) * maxf(AudioServer.playback_speed_scale, 0.01))
	for hit: Array in hits:
		if cancelled[0]:
			file.close()
			return ERR_SKIP
		var stream: AudioStream = hit[1]
		var pitch: float = hit[2]
		var play: AudioStreamPlayback = stream.instantiate_playback()
		if play == null:
			continue
		play.start(0.0)
		var frames: PackedVector2Array = play.mix_audio(pitch * rate, int(clampf(stream.get_length() / pitch, 0.05, 4.0) * float(RATE)))
		var at: int = HEAD + int(float(hit[0]) * float(RATE)) * 4
		var count: int = mini(frames.size(), (ends - at) / 4)
		if count <= 0:
			continue
		var peak: float = 0.0
		for f: Vector2 in frames:
			peak = maxf(peak, maxf(absf(f.x), absf(f.y)))
		var level: float = minf(gain, 0.9 / maxf(peak, 0.001)) * 32767.0
		file.seek(at)
		var block: PackedByteArray = file.get_buffer(count * 4)
		for i: int in count:
			block.encode_s16(i * 4, clampi(block.decode_s16(i * 4) + int(frames[i].x * level), -32768, 32767))
			block.encode_s16(i * 4 + 2, clampi(block.decode_s16(i * 4 + 2) + int(frames[i].y * level), -32768, 32767))
		file.seek(at)
		file.store_buffer(block)
	file.close()
	return OK


# ---------------------------------------------------------------------------------------------------- replay files

func append_to_file(path: String) -> void:
	if (_runs.is_empty() and _loads.is_empty()) or not read_file(path).is_empty():
		return
	var raw: PackedByteArray = JSON.stringify(_file_data(), "", false, true).to_utf8_buffer()
	if raw.size() > MAX_BYTES:
		return
	var packed: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	var file: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_buffer(MAGIC.to_ascii_buffer())
	file.store_32(packed.size())
	file.store_32(raw.size())
	file.store_buffer(packed)
	file.close()


func _file_data() -> Dictionary:
	var unix: PackedFloat64Array = _rt.get("unix")
	var end: float = unix[unix.size() - 1] + 1.0
	var runs_out: Array = []
	var last_best: Variant = null
	for run: Dictionary in _runs:
		var r: Dictionary = run.duplicate()
		r.erase("t0")
		r["stop"] = minf(float(r["stop"]), end)
		if r.get("best", []) == last_best:
			r["best"] = null               # the same as the run before
		else:
			last_best = r.get("best", [])
		runs_out.append(r)
	var loads_out: Array = []
	var tracks_out: Array = []
	var known: Dictionary = {}
	for ready: Dictionary in _loads:
		var l: Dictionary = {"track": ready["track"], "start": ready["start"], "stop": minf(float(ready["stop"]), end)}
		for key: String in ["from", "to"]:
			if ready.has(key):
				l[key] = ready[key]
		var which: String = str(ready["key"])
		if not known.has(which):
			known[which] = tracks_out.size()
			tracks_out.append(_track_out(ready))
		l["n"] = known[which]
		loads_out.append(l)
	return {"v": 1, "runs": runs_out, "loads": loads_out, "tracks": tracks_out}


func _track_out(ready: Dictionary) -> Dictionary:
	if ready.get("form") is Dictionary:    # out of another replay file
		return {"form": ready["form"], "layout": ready.get("layout", ""), "as_is": ready.get("as_is", false)}
	var as_is: bool = ready.get("course") is Dictionary
	var track: Dictionary = ready["course"] if as_is else main.tracks.get_track(main.tracks.base_id(_course_id(str(ready["track"]))))
	if track.is_empty():
		return {}
	var out: Dictionary = main.tracks._file_form(track)
	for key: String in ["author", "based_on", "notes"]:
		out.erase(key)
	return {"form": out, "layout": _course_hash(track), "as_is": as_is}


# The races in a replay file, {} when it has none.
func read_file(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 17:
		return {}
	file.seek(13)
	var ends: int = file.get_32()          # where the game's own data stops
	var rest: int = file.get_length() - ends
	if rest < 16 or rest > MAX_BYTES:
		return {}
	file.seek(ends)
	var tail: PackedByteArray = file.get_buffer(rest)
	file.close()
	var magic: PackedByteArray = MAGIC.to_ascii_buffer()
	var at: int = tail.find(magic[0])
	while at >= 0 and tail.slice(at, at + magic.size()) != magic:
		at = tail.find(magic[0], at + 1)
	if at < 0 or at + 16 > tail.size():
		return {}
	var packed: int = tail.decode_u32(at + 8)
	var size: int = tail.decode_u32(at + 12)
	if packed < 1 or at + 16 + packed > tail.size() or size < 2 or size > MAX_BYTES:
		return {}
	var raw: PackedByteArray = tail.slice(at + 16, at + 16 + packed).decompress(size, FileAccess.COMPRESSION_ZSTD)
	var json: JSON = JSON.new()
	if raw.is_empty() or json.parse(raw.get_string_from_utf8()) != OK:
		return {}
	var data: Variant = json.data
	if not (data is Dictionary) or not (data.get("v") is float) or int(data["v"]) != 1:
		return {}
	return _checked(data)


# Only what has the right shape gets through: a replay file may come from anyone.
func _checked(data: Dictionary) -> Dictionary:
	var out: Dictionary = {"runs": [], "loads": []}
	var best: Array = []
	for r: Variant in data["runs"] if data.get("runs") is Array else []:
		var run: Dictionary = _checked_run(r)
		if run.is_empty():
			continue
		if (r as Dictionary).get("best") is Array:
			best = _whole(r["best"])
		run["best"] = best
		out["runs"].append(run)
	var tracks_in: Array = data["tracks"] if data.get("tracks") is Array else []
	for l: Variant in data["loads"] if data.get("loads") is Array else []:
		if not (l is Dictionary) or not (l.get("track") is String) or not _span_ok(l):
			continue
		var ready: Dictionary = {"track": l["track"], "start": float(l["start"]), "stop": float(l["stop"])}
		for key: String in ["from", "to"]:
			if l.get(key) is float and is_finite(l[key]):
				ready[key] = clampi(int(l[key]), 0, 5000)
		var n: int = int(l["n"]) if l.get("n") is float and absf(l["n"]) < 1e6 else -1
		if n >= 0 and n < tracks_in.size() and tracks_in[n] is Dictionary and tracks_in[n].get("form") is Dictionary:
			ready["form"] = tracks_in[n]["form"]
			ready["layout"] = str(tracks_in[n].get("layout", ""))
			ready["as_is"] = tracks_in[n].get("as_is") is bool and tracks_in[n]["as_is"]
		out["loads"].append(ready)
	return out if not out["runs"].is_empty() or not out["loads"].is_empty() else {}


static func _span_ok(e: Dictionary) -> bool:
	return e.get("start") is float and e.get("stop") is float and is_finite(e["start"]) and is_finite(e["stop"]) and e["stop"] >= e["start"]


static func _whole(list: Array) -> Array:
	var out: Array = []
	for v: Variant in list:
		if not (v is float or v is int) or not is_finite(float(v)) or absf(float(v)) > 1e9 or out.size() >= 5000:
			return []
		out.append(int(v))
	return out


static func _checked_run(r: Variant) -> Dictionary:
	if not (r is Dictionary) or not (r.get("track") is String) or not (r.get("passes") is Array) or not _span_ok(r):
		return {}
	for key: String in ["gates", "laps"]:
		if not (r.get(key) is float) or not is_finite(r[key]):
			return {}
	var passes: Array = _whole(r["passes"])
	for k: int in range(1, passes.size()):
		if int(passes[k]) < int(passes[k - 1]):
			return {}
	var number: Callable = func(key: String, otherwise: int) -> int:
		return clampi(int(r[key]), -1, 1 << 30) if r.get(key) is float and is_finite(r[key]) else otherwise
	return {"track": r["track"], "name": str(r.get("name", "")), "gates": clampi(int(r["gates"]), 1, 5000), "laps": clampi(int(r["laps"]), 1, 1000),
			"from": maxi(number.call("from", 0), 0), "start": float(r["start"]), "stop": float(r["stop"]), "passes": passes,
			"carry": r.get("carry") is bool and r["carry"], "ranked": r.get("ranked") is bool and r["ranked"], "assisted": r.get("assisted") is bool and r["assisted"],
			"practice_from": number.call("practice_from", 0), "ms": number.call("ms", 0), "end": str(r.get("end", "")), "pb": number.call("pb", -1), "best": []}


# Ver 1.0.1 kept the runs of two weeks in a file, and no more than that they were flown: a race is taken to have stood ready
# from eight seconds before a run to as long after it, and all the time between two runs of a track that follow soon.
func _old_log() -> Dictionary:
	var list: Variant = Game.read_json(OLD_LOG)
	if not (list is Array):
		return {}
	var out: Dictionary = {"runs": [], "loads": []}
	for r: Variant in list:
		var run: Dictionary = _checked_run(r)
		if run.is_empty() or str(run["track"]).ends_with(SECTION):
			continue
		var records: Array = main.tracks.records(str(run["track"]))
		run["best"] = records[0].get("splits", []) if not records.is_empty() else []
		out["runs"].append(run)
		var last: Dictionary = out["loads"][-1] if not out["loads"].is_empty() else {}
		if str(last.get("track", "")) == str(run["track"]) and float(run["start"]) - float(last["stop"]) < 60.0:
			last["stop"] = maxf(float(last["stop"]), float(run["stop"]) + 8.0)
		else:
			out["loads"].append({"track": run["track"], "start": float(run["start"]) - 8.0, "stop": float(run["stop"]) + 8.0})
	return out if not out["runs"].is_empty() else {}
