extends Node

# The Zone race mod loader. The game's override.cfg lists this file as an autoload:
#     [autoload]
#     ZRaceMod="*res://mods/zracemod_boot.gd"
# It mounts mods\thezone_racemod.pck (only new files under res://racemod, nothing of the game is replaced) and
# starts res://racemod/main.gd. The mod itself only does something on the custom map "the_racemod".
# mods\thezone_racemod_update.pck, when it is there, holds the files that changed since the big pack was made (an update
# is a small download). It is mounted first: neither pack replaces a file that is already there, so the update's win.
# Off switch: an empty file named RACEMOD_DISABLED next to this one.
# Names no game class or autoload, so it loads on any game version.

const PACK: String = "thezone_racemod.pck"
const UPDATE: String = "thezone_racemod_update.pck"
const MAIN: String = "res://racemod/main.gd"


func _ready() -> void:
	var dir: String = OS.get_executable_path().get_base_dir().path_join("mods")
	if FileAccess.file_exists(dir.path_join("RACEMOD_DISABLED")):
		print("[racemod] disabled")
		return
	var pack: String = dir.path_join(PACK)
	if not FileAccess.file_exists(pack):
		push_warning("[racemod] %s not found" % pack)
		return
	var update: String = dir.path_join(UPDATE)
	if FileAccess.file_exists(update) and not ProjectSettings.load_resource_pack(update, false):
		push_warning("[racemod] could not mount %s" % update)
	if not ProjectSettings.load_resource_pack(pack, false):
		push_warning("[racemod] could not mount %s" % pack)
		return
	var script: Variant = load(MAIN)
	if not (script is Script):
		push_warning("[racemod] %s did not load" % MAIN)
		return
	var mod: Node = Node.new()
	mod.name = "Mod"
	mod.set_script(script)
	add_child(mod)
