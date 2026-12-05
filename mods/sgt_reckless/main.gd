extends Node
## Sgt. Reckless entry script: moves her into worlds made before the mod, and puts her cutie mark
## on the map.
##
## She herself is data: merge/world/characters/background/catalog.json lists her scene and
## merge/world/population/default_assignments.json gives her Ponyville. That covers a world made
## with the mod on. Every other world keeps its own population.json (pony_population_config.gd
## takes default_assignments.json only once), so once per world she is assigned Ponyville through
## the game's own config script (load_file, assign, save_file). That she was offered is remembered
## in Mods.state("sgt_reckless").added, so if the player moves or removes her in Settings > World >
## Who lives where, she stays where the player put her.

const ID := "sgt_reckless"
const PONY := "sgt_reckless"
const HOME := "ponyville"
const CONFIG := preload("res://world/population/pony_population_config.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const MAP_DATA := "res://world/ui/pony_map_data.gd"
const MAP_ICON := preload("res://mods/sgt_reckless/marks/map_icon.png")
const IDENTITY := preload("res://mods/sgt_reckless/sgt_reckless.tres")
## How long to wait for the world's population (physics frames, about 20 s).
const TRIES := 1200


func _ready() -> void:
	_add_map_icon()
	Mods.world_ready.connect(_on_world_ready)
	# A mod switched on mid-game has missed world_ready.
	if Mods.game != null: _on_world_ready(Mods.game)


func _on_world_ready(game: Node) -> void:
	for attempt in TRIES:
		if not is_instance_valid(game) or not game.is_inside_tree(): return
		if _settle(game): return
		if not await SHUTDOWN.frame(self): return


## True once this world is settled (or cannot be), false to try again next frame.
func _settle(game: Node) -> bool:
	# Without the world memory there is nowhere to remember that she was offered.
	if game.get("world_context") == null: return false
	var population: Node = game.get("population") as Node
	if population == null or not is_instance_valid(population): return false
	var path := str(population.get("config_path"))
	if path.is_empty() or not FileAccess.file_exists(path): return false
	var state: Dictionary = Mods.state(ID)
	var done: Array = state.get("added", []) if state.get("added") is Array else []
	if PONY in done: return true
	var catalogue := CONFIG.catalogue()
	if not catalogue.has(PONY): return true
	var config: RefCounted = CONFIG.new()
	if not config.call("load_file", path):
		push_warning("[sgt_reckless] could not read %s: %s" % [path, str(config.get("error"))])
		return true
	# The population keeps the catalogue it read at setup; a pack mounted later must add to it.
	var available: Variant = population.get("available")
	if available is Dictionary and not (available as Dictionary).has(PONY): (available as Dictionary)[PONY] = catalogue[PONY]
	var assignments: Dictionary = config.get("assignments")
	if not assignments.has(PONY):
		config.call("assign", PONY, HOME)
		if not config.call("save_file", path):
			push_warning("[sgt_reckless] could not move her in: %s" % str(config.get("error")))
			return true
		# Re-read now instead of at the population's 3-second check; it also puts back the
		# player's own Who-lives-where choices.
		if population.has_method("choices_changed"): population.call("choices_changed")
		print("[sgt_reckless] Sgt. Reckless moved into %s" % HOME)
	done.append(PONY)
	state["added"] = done
	Mods.save_changed()
	return true


## Her cutie mark on the map: one 96 px cell added below the game's icon sheet.
func _add_map_icon() -> void:
	var data := load(MAP_DATA) as Script
	if data == null: return
	data.call("load_icons")
	var icons: Variant = data.get("icons")
	var atlas: Variant = data.get("atlas")
	if not icons is Dictionary or not atlas is Texture2D or (icons as Dictionary).has(PONY): return
	var sheet := (atlas as Texture2D).get_image()
	var cell := MAP_ICON.get_image()
	if sheet == null or cell == null: return
	if sheet.is_compressed(): sheet.decompress()
	if cell.is_compressed(): cell.decompress()
	cell.convert(sheet.get_format())
	var top := sheet.get_height()
	var grown := Image.create_empty(sheet.get_width(), top + cell.get_height(), false, sheet.get_format())
	grown.blit_rect(sheet, Rect2i(Vector2i.ZERO, sheet.get_size()), Vector2i.ZERO)
	grown.blit_rect(cell, Rect2i(Vector2i.ZERO, cell.get_size()), Vector2i(0, top))
	data.set("atlas", ImageTexture.create_from_image(grown))
	var coat: Color = IDENTITY.coat_fill
	(icons as Dictionary)[PONY] = {"name": IDENTITY.display_name, "coat": [coat.r, coat.g, coat.b, 1.0],
		"rect": [0, top, cell.get_width(), cell.get_height()], "blank": false}
