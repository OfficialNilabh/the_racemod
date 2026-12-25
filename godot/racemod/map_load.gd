extends GLTFDocumentExtension
# Makes the race map lighter while the game loads it (owner 2026-12-25: "the mod should work on low grade hardware with no
# major performance hits during race"). Only this map; every other map loads as ever.
#
# Textures: the game's "Texture quality" picks smaller files for its own maps, but a custom map always came in at full
# size (1 GB on the graphics card, on top of the game's own 1.5 GB). Here its steps count for the race map too: the
# largest steps of a texture's own mipmap chain are left out, so nothing is scaled or compressed again.
# Distance models: a custom map is drawn at full detail however far away it is. The engine makes simplified versions here
# (meshoptimizer, as its editor does for the game's own models) and picks among them by their size on the screen
# (main.gd _apply_detail: how many pixels a simplification may be off).

const Game = preload("res://racemod/game.gd")
# Longest side a texture keeps at each of the game's texture qualities.
const LONGEST: Dictionary = {"50": 4352, "25": 2176, "12.5": 1088}

# Set by main.gd: the map loads on a thread of the game's, where nodes must not be looked up. Static, because the engine
# works with a copy of the extension for every file it reads.
static var gamestate: Node
var _limit: int = 0
var _left_out: int = 0


func _import_preflight(state: GLTFState, _extensions: PackedStringArray) -> Error:
	if not Game.is_racemod_folder(str(state.base_path).trim_suffix("/").get_file()):
		return ERR_SKIP
	_limit = int(LONGEST.get(_quality(), 0))
	_left_out = 0
	return OK


func _quality() -> String:
	return str(gamestate.get("map_texture_quality")) if is_instance_valid(gamestate) else "100"


# An image left empty here is read by the engine as usual.
func _parse_image_data(_state: GLTFState, data: PackedByteArray, mime: String, ret_image: Image) -> Error:
	if _limit <= 0 or mime != "image/ktx2":
		return OK
	var full: Image = Image.new()
	if full.load_ktx_from_buffer(data) != OK or full.is_empty() or not full.has_mipmaps():
		return OK
	var w: int = full.get_width()
	var h: int = full.get_height()
	var step: int = 0
	# Block-compressed pictures keep sides that are whole blocks of four.
	while maxi(w, h) > _limit and w % 8 == 0 and h % 8 == 0 and step < full.get_mipmap_count() - 1:
		w /= 2
		h /= 2
		step += 1
	if step > 0:
		var rest: PackedByteArray = full.get_data().slice(full.get_mipmap_offset(step))
		var small: Image = Image.create_from_data(w, h, true, full.get_format(), rest)
		if small != null and not small.is_empty():
			_left_out += data.size() - rest.size()
			full = small
	ret_image.copy_from(full)
	return OK


func _import_post_parse(state: GLTFState) -> Error:
	var t: int = Time.get_ticks_msec()
	var meshes: Array = state.get_meshes()
	var job: Callable = func(i: int) -> void:
		var im: ImporterMesh = (meshes[i] as GLTFMesh).mesh
		if im != null and im.get_surface_count() > 0 and im.get_surface_lod_count(0) == 0:
			im.generate_lods(25.0, 60.0, [])
	var task: int = WorkerThreadPool.add_group_task(job, meshes.size(), -1, true, "race map distance models")
	WorkerThreadPool.wait_for_group_task_completion(task)
	print("[racemod] map: distance models for %d meshes in %d ms, %d MB of textures left out (quality %s)" % [meshes.size(), Time.get_ticks_msec() - t, _left_out / 1000000, _quality()])
	return OK
