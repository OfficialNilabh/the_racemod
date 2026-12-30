extends Node
# The game's online leaderboards for the tracks that ship with the mod (owner 2026-12-26: "the game should think the mods
# tracks as its map wise track so the leaderboard and other things work", "only during competitive"). Each of them stands on
# the game's server as a race of this map, under its own name, so the same board is there with and without the mod.
# A Ranked run is posted exactly as the game posts its own races, with the drone the track locks; its medals, the pilot's best
# and the record come back from there. Practice, own and edited tracks, mirrored tracks and runs flown with a practice tool
# are never sent. No connection, no Steam or a track the server doesn't have: the times kept on this PC are shown.
# Another number of laps than the track's own is a race of its own there, "<name> (1 lap)", where it has been put up (owner
# 2026-12-31: every track); more of them need no change here.

const Game = preload("res://racemod/game.gd")
# The map as it was uploaded to the game's map list.
const MAP_ID: String = "the_racemod-1071"
const LIST_AGE: int = 120000               # ms after which the list of races is asked for again (in the menu only)
const BOARD_AGE: int = 45000
const AGAIN: int = 20000                   # ... after a failure
const PACE: int = 250                      # between two boards

var main: Node
var api: Object                            # the game's own z_api
var signed_in: Callable = _has_ticket

var _races: Dictionary = {}                # name -> the server's race
var _list_at: int = -1
var _list_state: String = ""               # "", "asking", "ok", "failed"
var _boards: Dictionary = {}               # the server's race id -> {"rows", "at", "state"}
var _same: Dictionary = {}                 # track id + race id -> do the gates stand where the server has them
var _wanted: Array = []                    # ids of the tracks whose boards are to be asked for, the shown one first
var _next: int = 0
var _off: bool = false


func setup(p_main: Node, p_api: Object) -> void:
	main = p_main
	api = p_api
	name = "ZROnline"
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Test runs never talk to the game's server.
	_off = OS.get_environment("ZR_NO_ONLINE") != ""


static func _has_ticket() -> bool:
	var steam: Node = Game.root().get_node_or_null("ZSteam")
	return steam != null and str(steam.get("SESSION_TICKET")) != ""


static func _me() -> String:
	var steam: Node = Game.root().get_node_or_null("ZSteam")
	return str(steam.get("USER_ID")) if steam != null else ""


func on() -> bool:
	return not _off and api != null and api.has_method("get_leaderboard") and api.has_method("post_race_run") and bool(signed_in.call())


func _process(_delta: float) -> void:
	# In flight nothing is asked for: only the board a finished run stands on (sent()).
	if not Game.is_paused() or not on():
		return
	var now: int = Time.get_ticks_msec()
	if _list_state != "asking" and (_list_at < 0 or now - _list_at > (LIST_AGE if _list_state == "ok" else AGAIN)):
		_ask_list()
	if _list_state != "ok" and _races.is_empty():
		return
	while now >= _next and not _wanted.is_empty():
		var race: Dictionary = race_of(_track(_wanted.pop_front()))
		if not race.is_empty() and _ask_board(int(race["id"]), false):
			_next = now + PACE


# ---------------------------------------------------------------------------------------------------- what the server has

func _ask_list() -> void:
	_list_state = "asking"
	_list_at = Time.get_ticks_msec()
	if api.call("get_race_tracks", MAP_ID, "owned", _got_list) != OK:
		_list_state = "failed"


func _got_list(err: Variant, list: Variant) -> void:
	_list_at = Time.get_ticks_msec()
	if err != null or not (list is Array):
		_list_state = "failed"
		return
	_list_state = "ok"
	_races.clear()
	for race: Variant in list:
		if race is Dictionary and (race.get("id") is float or race.get("id") is int):
			# An old race taken out of the list is hidden, but its owner still gets it: the one on show under that name counts.
			var known: Variant = _races.get(str(race.get("name")))
			if known == null or not bool(race.get("hidden", false)):
				_races[str(race.get("name"))] = race
	main.online_changed()


# The shipped track raced under this id, over that id's number of laps; {} for a mirrored one.
func _track(id: String) -> Dictionary:
	var track: Dictionary = main.tracks.get_track(main.tracks.lap_free(id))
	if track.is_empty():
		return {}
	var out: Dictionary = track.duplicate()
	main.tracks.set_laps(out, main.tracks.laps_of(id))
	return out


# What a track's race is called on the server.
func _name_there(track: Dictionary) -> String:
	var id: String = str(track.get("id", ""))
	var laps: int = int(track.get("laps", 3))
	return str(track.get("name", "")) + ("" if id == main.tracks.lap_free(id) else " (%d lap%s)" % [laps, "" if laps == 1 else "s"])


# The race on the server a track is, {} when there is none (or its gates stand elsewhere there).
func race_of(track: Dictionary) -> Dictionary:
	var id: String = str(track.get("id", ""))
	if not bool(track.get("builtin", false)) or main.tracks.is_mirror_id(id) or not on():
		return {}
	var race: Dictionary = _races.get(_name_there(track), {})
	if race.is_empty() or int(race.get("laps", 0)) != int(track.get("laps", 3)):
		return {}
	var key: String = "%s|%d" % [id, int(race["id"])]
	if not _same.has(key):
		_same[key] = _gates_same(track, race)
	return race if _same[key] else {}


func _gates_same(track: Dictionary, race: Dictionary) -> bool:
	var data: Variant = race.get("data")
	var theirs: Variant = data.get("gates") if data is Dictionary else null
	var ours: Array = main.course.game_fields(track)["data"]["gates"]
	if not (theirs is Array) or theirs.size() != ours.size():
		return false
	for i: int in ours.size():
		var a: Array = ours[i]["transform"]
		var b: Variant = theirs[i].get("transform") if theirs[i] is Dictionary else null
		if not (b is Array) or b.size() != a.size() or theirs[i].get("type") != ours[i]["type"]:
			return false
		for k: int in a.size():
			if absf(float(a[k]) - float(b[k])) > 0.02:
				return false
	return true


# ---------------------------------------------------------------------------------------------------- boards

# This track's board will be needed; `first`: it is the one on show.
func want(track: Dictionary, first: bool = false) -> void:
	var id: String = str(track.get("id", ""))
	if not bool(track.get("builtin", false)) or main.tracks.is_mirror_id(id):
		return
	if first:
		_wanted.erase(id)
		_wanted.push_front(id)
	elif not _wanted.has(id):
		_wanted.append(id)


func _ask_board(id: int, fresh: bool) -> bool:
	var board: Dictionary = _boards.get_or_add(id, {"at": -1, "state": ""})
	var age: int = Time.get_ticks_msec() - int(board["at"])
	if board["state"] == "asking" or (not fresh and int(board["at"]) >= 0 and age < (BOARD_AGE if board["state"] == "ok" else AGAIN)):
		return false
	board["state"] = "asking"
	board["at"] = Time.get_ticks_msec()
	if api.call("get_leaderboard", id, "race", _got_board.bind(id)) != OK:
		board["state"] = "failed"
	return true


func _got_board(err: Variant, list: Variant, id: int) -> void:
	var board: Dictionary = _boards[id]
	board["at"] = Time.get_ticks_msec()
	if err != null or not (list is Array):
		board["state"] = "failed"
		return
	board["state"] = "ok"
	var out: Array = []
	for row: Variant in list:
		if row is Dictionary and (row.get("time_ms") is float or row.get("time_ms") is int):
			var own: bool = str(row.get("user_id", "")) == _me()
			out.append({"pilot": Game.pilot_name() if own else str(row.get("name", "Pilot")), "own": own, "time_ms": int(row["time_ms"]), "rank": int(row["rank"]) if row.get("rank") != null else out.size() + 1})
	if out != board.get("rows"):
		board["rows"] = out
		main.online_changed()


# The rows of a track's online board as records {pilot, time_ms, rank}, fastest first; null while there is none to show.
func rows(track: Dictionary) -> Variant:
	var race: Dictionary = race_of(track)
	if race.is_empty():
		return null
	var board: Dictionary = _boards.get(int(race["id"]), {})
	if not board.has("rows"):
		return null
	var out: Array = (board["rows"] as Array).duplicate()
	# The pilot's own best when the server's list ends before it.
	var best: Variant = race.get("personal_best")
	if best is Dictionary and not out.any(func(r: Dictionary) -> bool: return r["own"]):
		out.append({"pilot": Game.pilot_name(), "own": true, "time_ms": int(best.get("time_ms", 0)), "rank": maxi(int(best.get("rank", 0)), out.size() + 1)})
	return out


func best_ms(track: Dictionary) -> int:
	var best: Variant = race_of(track).get("personal_best")
	return int(best.get("time_ms", 0)) if best is Dictionary else 0


# ---------------------------------------------------------------------------------------------------- races

# Medals, the pilot's best and the record of a track that is about to be raced, for the game's own finish.
func dress(record: Dictionary, track: Dictionary) -> void:
	if not main.tracks.ranked(track):
		return
	var race: Dictionary = race_of(track)
	if race.is_empty():
		return
	if race.get("medals") is Array:
		record["medals"] = race["medals"]
	record["world_record"] = race.get("world_record")
	var best: Variant = race.get("personal_best")
	var ours: Variant = record.get("personal_best")
	if best is Dictionary and int(best.get("time_ms", 0)) > 0 and (not (ours is Dictionary) or int(best["time_ms"]) < int(ours["time_ms"])):
		record["personal_best"] = best


# A Ranked run, finished or broken off, as the game itself reports one.
func send(id: String, data: Dictionary) -> void:
	var track: Dictionary = _track(id)
	if not main.tracks.ranked(track):
		return
	var race: Dictionary = race_of(track)
	if race.is_empty():
		return
	var run: Dictionary = data.duplicate(true)
	# The game writes down the player's saved tuning; flown was the track's.
	var player: Node = Game.player()
	var live: Variant = player.get("_SETTINGS") if player != null else null
	if live is Dictionary and live.get("adjustable_settings") is Dictionary:
		run["vehicle_settings"] = (live["adjustable_settings"] as Dictionary).duplicate()
	api.call("post_race_run", int(race["id"]), run, _sent.bind(int(race["id"]), bool(run.get("is_dnf", false))))


func _sent(err: Variant, _answer: Variant, id: int, dnf: bool) -> void:
	# An answer without anything in it, which is what comes for a run, is an error to z_api.
	if err != null and str(err) != "Invalid response":
		push_warning("[racemod] the game's server did not take the run: %s" % err)
	elif not dnf:
		_list_at = -1                      # the pilot's best and the record
		_ask_board(id, true)
