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
##
## She knows a human on sight (ext/player_bonds.gd, a script extension of the game's player bonds).
## An extension only reaches what loads the game script after the mod loader applies it, and
## another mod's extension applied first (Sit Anywhere's desktop_player.gd, through the carry
## code) can load player_bonds.gd early: the world's bonds object was then the game's own, and she
## met Anon as an unknown creature (2026-12-05, game 0.3.3.2 with the bundled mods). So when a world
## starts, the live bonds object is switched to her extension in place, its data carried over.

const ID := "sgt_reckless"
const PONY := "sgt_reckless"
const HOME := "ponyville"
const CONFIG := preload("res://world/population/pony_population_config.gd")
const SHUTDOWN := preload("res://world/shutdown_waits.gd")
const MAP_DATA := "res://world/ui/pony_map_data.gd"
const MAP_ICON := preload("res://mods/sgt_reckless/marks/map_icon.png")
const PICTURES := "res://world/ui/population/pictures.gd"
const IDENTITY := preload("res://mods/sgt_reckless/sgt_reckless.tres")
const BONDS := "res://world/relationships/player_bonds.gd"
## A method only her extension has.
const OURS := "_reckless_name_line"
## How long to wait for the world's population (physics frames, about 20 s).
const TRIES := 1200


func _ready() -> void:
	_add_map_icon()
	Mods.world_starting.connect(func(game: Node, _is_new: bool) -> void: _bind_bonds(game))
	Mods.world_ready.connect(_on_world_ready)
	# A mod switched on mid-game has missed world_ready.
	if Mods.game != null: _on_world_ready(Mods.game)


func _on_world_ready(game: Node) -> void:
	_bind_bonds(game)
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


## The world's player bonds object running her extension (see the top). True when it does.
func _bind_bonds(game: Node) -> bool:
	if not is_instance_valid(game): return false
	var context: Variant = game.get("world_context")
	if not context is Node or not is_instance_valid(context): return false
	var bonds: Variant = (context as Node).get("player_bonds")
	if not bonds is Node or not is_instance_valid(bonds): return false
	if (bonds as Node).has_method(OURS): return true
	# What the game path holds now: her extension, unless the loader could not apply it.
	var ours := load(BONDS) as Script
	if ours == null or not ours.get_script_method_list().any(func(m: Dictionary) -> bool: return str(m.name) == OURS):
		push_warning("[sgt_reckless] her player bonds extension is not loaded; she will meet Anon like any pony")
		return false
	# set_script() drops the script's variables: carry them across (her script adds none).
	var kept := {}
	for property: Dictionary in (bonds as Node).get_property_list():
		if int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE: kept[property.name] = (bonds as Node).get(property.name)
	(bonds as Node).set_script(ours)
	for key: String in kept: (bonds as Node).set(key, kept[key])
	var ok := (bonds as Node).has_method(OURS)
	print("[sgt_reckless] the world's player bonds %s her extension (another mod loaded the game's first)" % ("now run" if ok else "could not take"))
	return ok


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
	# Settings > World > Who lives where draws a resident without a photo as a coat disc with her
	# mark cut from this sheet, but reads the sheet from its file (world/ui/population/pictures.gd
	# _atlas), where her cell is not: give it the grown sheet too, so her disc shows her mark the
	# right way up, as the map does.
	var pictures := load(PICTURES) as Script
	if pictures != null:
		var sheet_for_cards := grown.duplicate() as Image
		if sheet_for_cards.get_format() != Image.FORMAT_RGBA8: sheet_for_cards.convert(Image.FORMAT_RGBA8)
		pictures.set("_atlas", sheet_for_cards)
		if pictures.get("_atlas") != sheet_for_cards: push_warning("[sgt_reckless] Who lives where cannot show her cutie mark in this game version")
	var coat: Color = IDENTITY.coat_fill
	(icons as Dictionary)[PONY] = {"name": IDENTITY.display_name, "coat": [coat.r, coat.g, coat.b, 1.0],
		"rect": [0, top, cell.get_width(), cell.get_height()], "blank": false}
