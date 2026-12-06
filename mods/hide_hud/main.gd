extends Node
## Hide HUD: a key (Insert unless the player picks another) hides the HUD and shows it again.
## Settings > Hide HUD (settings_ui.gd) picks the key and which parts of the HUD go.
##
## How things are hidden: every part is put on a canvas visibility layer (HIDE_BIT) that the
## screen does not draw (the root viewport's canvas_cull_mask). The game is never fighting it:
## it keeps switching its own parts on and off (the hotbar every frame, the mic icon when you
## talk, the crosshair when there is something to aim at), and that still works, it just isn't
## drawn. The game's inventory.hud_hidden flag is not used: it also blocks banana boxes, the
## rubbish bucket and letters. Nothing runs per frame, and nothing at all while the HUD shows: the
## screen layers are looked up when the key is pressed (one search of the scene, about 25 ms
## in a loaded world), and only while the HUD is hidden does the mod listen for new ones.
##
## The parts (PARTS) come from every screen layer (CanvasLayer) in the window, the world's and the
## ones mods add at the root alike, sorted by the script that made them (part_of()). Menus are never
## touched: the game's sit on high layers (pause 140, saves and settings 150) and work as usual
## while the HUD is hidden, as do layers someone is typing into or looking through (the chat box,
## the console, prompts, the photo camera and telescope views).
##
## Other mods: a layer no game script made is a mod's. It goes with "Other mods' HUD" unless it is
## a menu: anything holding a button, text field, slider or list (_is_menu()) is left alone, also
## when it gains one later. Loose controls a mod puts straight in the window, outside any layer,
## are sorted the same way when the key is pressed. Not reached: mod overlays on layer 100 or
## higher (taken for menus), overlays with a button in them, and words or pictures a mod draws in
## the 3D world.
## Three parts are not screen layers:
## - The minimap (world/ui/world_map_hud.gd) is one layer with the full map (M), above the menu
##   cutoff. It is hidden on its own, and its expanded_changed signal shows the layer while the full
##   map is open.
## - Overhead speech (world/ai/overhead_dialogue.gd) is three quads in the world: their render
##   layers are cleared, so no camera draws them.
## - The blue outline on usable things (world/ui/interact_outline.gd) is one shared overlay
##   material: its shader is swapped for one that draws nothing, and back.
##
## The key goes through the game's input router (Mods.claim_input, hook api 1): it is never taken
## while a text field has focus, and a clash with another mod's claim on the same key is logged.

const ID := "hide_hud"
const DEFAULT_KEY := "Insert"
const SETTINGS_FILE := "settings.cfg"
const SETTINGS_PAGE := "res://world/ui/settings_page.gd"
const OVERHEAD := "res://world/ai/overhead_dialogue.gd"
const OUTLINE := "res://world/ui/interact_outline.gd"
## A canvas visibility layer nothing else uses; the root viewport stops drawing it.
const HIDE_BIT := 1 << 19
## Screen layers at or above this are menus and covers (pause 140, saves and settings 150, the
## wake-up scene 121, the loading cover): never hidden.
const MENU_LAYER := 100
## The photo camera's and telescope's views (layer 60): what the player is looking through.
const VIEW_LAYER := 60
## Layers made by these scripts are interactive or asked for: never hidden.
const KEEP_SCRIPTS := ["command_console.gd", "chat_box.gd", "play_mode_prompt.gd", "quality_prompt.gd"]
const KEEP_NAMES := ["LoadingCover", "PonyCreatorLayer", "PopulationWindowLayer", "LetterTyping"]
const CAPTION_SCRIPT := "speech_caption.gd"
const TUTORIAL_SCRIPTS := ["arrival_tutorial.gd", "spa_guide.gd"]
const DEBUG_SCRIPTS := ["debug_fps.gd", "render_profiler.gd", "pony_measure.gd", "weather.gd"]
## Every game script whose screen layers part_of() knows; any other layer is a mod's.
const GAME_LAYER_SCRIPTS := ["control_card.gd", "wrist_hotbar.gd", "interaction_hints.gd", "voice_hud.gd",
	"overhead_dialogue.gd", "interactor.gd", "arrival_tutorial.gd", "spa_guide.gd", "debug_fps.gd",
	"render_profiler.gd", "pony_measure.gd", "weather.gd"]
## How many levels of plain nodes are looked through for loose controls.
const LOOSE_DEPTH := 4
## Controls a player works with: a layer holding one is a menu.
const MENU_CONTROLS := ["BaseButton", "LineEdit", "TextEdit", "Slider", "SpinBox", "ItemList", "Tree", "TabBar"]

## [id, name, caption, hidden by default], in the order the settings page lists them.
const PARTS := [
	["hotbar", "Hotbar", "The item slots at the bottom of the screen.", true],
	["hotbar_messages", "Hotbar messages", "\"insufficient funds!\" and other notes above the hotbar.", false],
	["minimap", "Minimap", "The small map in the corner. The full map (M) still opens.", true],
	["crosshair", "Crosshair", "The dot in the middle of the screen.", true],
	["prompts", "Button prompts", "The controls card in the bottom right: pick up, open, flight and carry controls.", true],
	["stamina", "Wing stamina", "The stamina line while flying.", true],
	["throw", "Throw meter", "The ring by the crosshair while you wind up a throw.", true],
	["mic", "Mic icon", "The microphone while you hold the talk key.", true],
	["tutorial", "Tutorial hints", "The first-day tutorial and the spa guide.", true],
	["debug", "FPS counter and debug tools", "The FPS counter and the developer overlays.", true],
	["subtitles", "Speech subtitles", "What ponies say, at the bottom of the screen.", false],
	["voice", "Your voice text", "\"transcribing...\" and then the words you said.", false],
	["overhead", "Overhead speech", "The words above a pony's head when you look at her.", false],
	["outline", "Item highlight", "The blue outline on things you can use.", false],
	["other", "Other mods' HUD", "Other mods' screen overlays, like Watch Party's remote card. Their menus always work.", false],
]

## Draws nothing: every vertex lands outside the screen. Keeps the instance uniform the outline
## sets on each mesh.
const NOTHING_SHADER := "shader_type spatial;\nrender_mode unshaded, shadows_disabled;\ninstance uniform float outline_amount = 1.0;\nvoid vertex() { POSITION = vec4(2.0, 2.0, 2.0, 1.0); }\n"

var hidden := false
## Hide the HUD by itself once each world has loaded.
var start_hidden := false
## Settings files from before 1.1.0's release saved every switch, defaults included; those are not
## read back, so a default changed since then still applies.
const SETTINGS_VERSION := 2
## Part id -> true when it goes with the HUD.
var hide_parts := {}
## The key's name, as OS.find_keycode_from_string reads it ("Insert", "F7", "H").
var key_name := DEFAULT_KEY
var _claimed := ""
## Hidden canvas item -> its visibility_layer before.
var _items := {}
## Screen layers watched for new parts while hidden.
var _watched: Array = []
## Whether the scene's node_added is being listened to (only while the HUD is hidden).
var _listening := false
## Overhead speech nodes seen so far, and the quads hidden (quad -> its render layers before).
var _overheads: Array = []
var _quads := {}
var _outline_shader: Shader
var _nothing: Shader
var _map_hidden := false
var _last_apply_us := 0
var _ui: RefCounted


func _ready() -> void:
	for part: Array in PARTS: hide_parts[part[0]] = part[3]
	_load_settings()
	_claim()
	get_tree().root.canvas_cull_mask &= ~HIDE_BIT
	Mods.on_node(OVERHEAD, _on_overhead)
	Mods.world_closed.connect(func(_game: Node) -> void: _show())
	Mods.world_ready.connect(_on_world_ready)
	_ui = preload("res://mods/hide_hud/settings_ui.gd").new(self)
	Mods.on_node(SETTINGS_PAGE, _ui.attach)


## Switched off: the HUD comes back and the screen draws every layer again.
func _exit_tree() -> void:
	_show()
	if _ui != null: _ui.call("detach_all")
	if not _claimed.is_empty(): Mods.release_input(ID, _claimed)
	if is_inside_tree(): get_tree().root.canvas_cull_mask |= HIDE_BIT


# --- The key -------------------------------------------------------------------------------------

func _claim() -> void:
	if not _claimed.is_empty(): Mods.release_input(ID, _claimed)
	_claimed = "key:" + key_name
	Mods.claim_input(ID, _claimed, _on_key, 0, "show or hide the HUD")


## A new key from the settings page (a physical keycode).
func set_key(code: int) -> void:
	var text := OS.get_keycode_string(code)
	if text.is_empty() or OS.find_keycode_from_string(text) != code: return
	key_name = text
	_claim()
	_save_settings()
	print("[hide_hud] key is now %s" % key_name)


func key_code() -> int:
	return OS.find_keycode_from_string(key_name)


## "Start with the HUD hidden": once the loading cover is gone, the HUD goes as if the key was pressed.
func _on_world_ready(game: Node) -> void:
	if not start_hidden: return
	var until := Time.get_ticks_msec() + 300000
	while is_instance_valid(game) and game.has_node("LoadingCover") and Time.get_ticks_msec() < until:
		await get_tree().create_timer(0.5).timeout
	await get_tree().create_timer(0.5).timeout
	if start_hidden and not hidden and is_instance_valid(game) and game == Mods.game and not game.has_node("LoadingCover"):
		_hide(game)


func set_start_hidden(on: bool) -> void:
	start_hidden = on
	_save_settings()
	print("[hide_hud] start with the HUD hidden: %s" % on)


func _on_key(_event: InputEvent) -> bool:
	var game: Node = Mods.game
	# Only in a world, and not under the loading cover: elsewhere the key is someone else's.
	if not is_instance_valid(game) or game.has_node("LoadingCover"): return false
	if hidden: _show()
	else: _hide(game)
	return true


# --- Hiding and showing --------------------------------------------------------------------------

func _hide(game: Node) -> void:
	hidden = true
	_apply(game)
	var counts := {}
	for item: Variant in _items:
		var part := str((item as Node).get_meta(&"hide_hud_part", "?")) if is_instance_valid(item) else "?"
		counts[part] = int(counts.get(part, 0)) + 1
	print("[hide_hud] HUD hidden in %.1f ms: %s%s%s%s" % [_last_apply_us / 1000.0, counts, ", minimap" if _map_hidden else "",
		", %d overhead quads" % _quads.size() if not _quads.is_empty() else "", ", outline" if _nothing != null and _outline_material() != null and _outline_material().shader == _nothing else ""])


func _show() -> void:
	if not hidden: return
	hidden = false
	_restore()
	print("[hide_hud] HUD shown")


## A part's setting changed: saved, and redone at once while the HUD is hidden.
func set_part(id: String, hide: bool) -> void:
	if not hide_parts.has(id): return
	hide_parts[id] = hide
	_save_settings()
	print("[hide_hud] %s: %s" % [id, "hidden with the HUD" if hide else "kept"])
	if hidden and is_instance_valid(Mods.game):
		_restore()
		_apply(Mods.game)


func _apply(_game: Node) -> void:
	var started := Time.get_ticks_usec()
	for layer: Node in get_tree().root.find_children("*", "CanvasLayer", true, false): _hide_layer(layer as CanvasLayer)
	_hide_loose(get_tree().root)
	if not _listening:
		get_tree().node_added.connect(_on_node_added)
		_listening = true
	_last_apply_us = Time.get_ticks_usec() - started
	if hide_parts.minimap: _hide_map()
	if hide_parts.overhead:
		for node: Variant in _overheads:
			if is_instance_valid(node): _hide_overhead(node as Node)
	if hide_parts.outline: _hide_outline()


func _restore() -> void:
	for item: Variant in _items.keys():
		if is_instance_valid(item): _show_item(item)
	_items.clear()
	if _listening:
		get_tree().node_added.disconnect(_on_node_added)
		_listening = false
	for layer: Variant in _watched:
		if is_instance_valid(layer): _unwatch(layer as CanvasLayer)
	_watched.clear()
	_show_map()
	for quad: Variant in _quads:
		if is_instance_valid(quad): (quad as VisualInstance3D).layers = int(_quads[quad])
	_quads.clear()
	for node: Variant in _overheads:
		if is_instance_valid(node) and (node as Node).child_entered_tree.is_connected(_on_overhead_child):
			(node as Node).child_entered_tree.disconnect(_on_overhead_child)
	var material := _outline_material()
	if material != null and _nothing != null and material.shader == _nothing: material.shader = _outline_shader


# --- Screen layers -------------------------------------------------------------------------------

## While the HUD is hidden: a screen layer that appears (a hint, a tutorial card, a mod's overlay)
## is sorted like the rest once it is ready. Not listened to while the HUD shows, so the mod costs
## nothing then.
func _on_node_added(node: Node) -> void:
	if node is CanvasLayer: _hide_layer.call_deferred(node)


func _hide_layer(layer: CanvasLayer) -> void:
	if not is_instance_valid(layer) or not layer.is_inside_tree() or layer in _watched or not _is_hud(layer): return
	if _is_mods(layer) and _is_menu(layer): return
	_watched.append(layer)
	layer.child_entered_tree.connect(_on_layer_child.bind(layer))
	for child: Node in layer.get_children(): _hide_part(layer, child)


## A part added to a hidden layer later (a tutorial banner, a voice caption). A mod's layer that
## turns into a menu (its buttons are added after it appears) is given back whole.
func _on_layer_child(child: Node, layer: CanvasLayer) -> void:
	if not hidden: return
	if _is_mods(layer) and (_is_menu(child) or _is_menu_control(child)):
		_release_layer.call_deferred(layer)
		return
	_hide_part(layer, child)


func _unwatch(layer: CanvasLayer) -> void:
	var watch := _on_layer_child.bind(layer)
	if layer.child_entered_tree.is_connected(watch): layer.child_entered_tree.disconnect(watch)


func _release_layer(layer: CanvasLayer) -> void:
	if not is_instance_valid(layer): return
	_unwatch(layer)
	_watched.erase(layer)
	for item: Variant in _items.keys():
		if is_instance_valid(item) and layer.is_ancestor_of(item as Node): _show_item(item)


func _hide_part(layer: CanvasLayer, child: Node) -> void:
	if not child is CanvasItem or _items.has(child): return
	# The hotbar's one control holds the slots and, above them, the message line.
	if _script_file(layer.get_parent()) == "wrist_hotbar.gd" and not child is Label:
		for piece: Node in child.get_children():
			if piece is CanvasItem: _hide_item(piece, "hotbar_messages" if piece is Label else "hotbar")
		return
	_hide_item(child, part_of(layer, child))


func _hide_item(item: CanvasItem, part: String) -> void:
	if _items.has(item) or not bool(hide_parts.get(part, true)): return
	_items[item] = item.visibility_layer
	item.set_meta(&"hide_hud_part", part)
	item.visibility_layer = HIDE_BIT


func _show_item(item: Object) -> void:
	(item as CanvasItem).visibility_layer = int(_items[item])
	(item as Node).remove_meta(&"hide_hud_part")
	_items.erase(item)


## Controls a mod put straight in the window, outside any screen layer (they draw on the window's
## own canvas): its HUD unless it is a menu. Looked for in the top LOOSE_DEPTH levels of plain nodes
## (the root, the world's node, Mods and each mod's node); the 3D world and the screen layers are
## not walked into.
func _hide_loose(root: Window) -> void:
	if not bool(hide_parts.get("other", true)): return
	var level: Array[Node] = [root]
	for depth in LOOSE_DEPTH:
		var next: Array[Node] = []
		for node: Node in level:
			for child: Node in node.get_children():
				if child is Control: _hide_loose_control(child as Control)
				elif not (child is CanvasItem or child is CanvasLayer or child is Node3D or child is Viewport): next.append(child)
		level = next


func _hide_loose_control(control: Control) -> void:
	if not control.is_visible_in_tree() or _is_menu(control) or _is_menu_control(control): return
	if _script_file(control) in KEEP_SCRIPTS or _script_file(control.get_parent()) in KEEP_SCRIPTS: return
	_hide_item(control, "other")


## A layer (or control) that holds anything a player works with: a menu, never hidden.
func _is_menu(node: Node) -> bool:
	for kind: String in MENU_CONTROLS:
		if not node.find_children("*", kind, true, false).is_empty(): return true
	return false


func _is_menu_control(node: Node) -> bool:
	for kind: String in MENU_CONTROLS:
		if node.is_class(kind): return true
	return false


## A layer none of the game's HUD scripts made: a mod's.
func _is_mods(layer: CanvasLayer) -> bool:
	if layer.name == "ThrowMeter": return false
	return not (_script_file(layer) in GAME_LAYER_SCRIPTS or _script_file(layer.get_parent()) in GAME_LAYER_SCRIPTS)


## Which part of the HUD a layer's child is, from the script that made the layer.
func part_of(layer: CanvasLayer, child: Node) -> String:
	if _is_caption(child): return "subtitles"
	var own := _script_file(layer)
	var maker := _script_file(layer.get_parent())
	if layer.name == "ThrowMeter": return "throw"
	if own == "control_card.gd": return "prompts"
	if maker == "wrist_hotbar.gd": return "hotbar"
	if maker == "interaction_hints.gd":
		if _script_file(child) == "desktop_crosshair.gd": return "crosshair"
		# The wing stamina line is the layer's one Label; the rest is the old prompt row.
		return "stamina" if child is Label else "prompts"
	if maker == "voice_hud.gd": return "voice" if child is Label or child is RichTextLabel else "mic"
	if maker in TUTORIAL_SCRIPTS: return "tutorial"
	if own in DEBUG_SCRIPTS or maker in DEBUG_SCRIPTS: return "debug"
	return "other"


func _script_file(node: Node) -> String:
	var script: Script = node.get_script() as Script if node != null else null
	return script.resource_path.get_file() if script != null else ""


func _is_caption(node: Node) -> bool:
	return _script_file(node) == CAPTION_SCRIPT


func _is_hud(layer: CanvasLayer) -> bool:
	if layer.layer >= MENU_LAYER or layer.layer == VIEW_LAYER: return false
	var path := str(layer.get_path())
	for keep: String in KEEP_NAMES:
		if path.contains(keep): return false
	for node: Node in [layer, layer.get_parent()]:
		if _script_file(node) in KEEP_SCRIPTS: return false
	return true


# --- The minimap ---------------------------------------------------------------------------------

## The world map layer, or null.
func _map() -> CanvasLayer:
	var game: Node = Mods.game
	var map: Variant = game.get("world_map") if is_instance_valid(game) else null
	return map as CanvasLayer if is_instance_valid(map) else null


func _hide_map() -> void:
	var map := _map()
	if map == null or not map.visible or bool(map.get("expanded")): return
	map.visible = false
	_map_hidden = true
	if map.has_signal("expanded_changed") and not map.is_connected("expanded_changed", _on_map_expanded):
		map.connect("expanded_changed", _on_map_expanded)


func _show_map() -> void:
	var map := _map()
	if map != null:
		if map.is_connected("expanded_changed", _on_map_expanded): map.disconnect("expanded_changed", _on_map_expanded)
		if _map_hidden: map.visible = true
	_map_hidden = false


## The full map opened or closed while the HUD is hidden: show it only while it is open.
func _on_map_expanded(open: bool) -> void:
	var map := _map()
	if hidden and _map_hidden and map != null: map.visible = open


# --- Overhead speech -----------------------------------------------------------------------------

func _on_overhead(node: Node) -> void:
	_overheads = _overheads.filter(func(n: Variant) -> bool: return is_instance_valid(n))
	if not node in _overheads: _overheads.append(node)
	if hidden and hide_parts.overhead: _hide_overhead(node)


func _hide_overhead(node: Node) -> void:
	if not is_instance_valid(node): return
	if not node.child_entered_tree.is_connected(_on_overhead_child): node.child_entered_tree.connect(_on_overhead_child)
	for child: Node in node.get_children(): _hide_quad(child)


## Its quads are made when it first speaks.
func _on_overhead_child(child: Node) -> void:
	if hidden and hide_parts.overhead: _hide_quad(child)


func _hide_quad(node: Node) -> void:
	if not node is VisualInstance3D or _quads.has(node): return
	_quads[node] = (node as VisualInstance3D).layers
	(node as VisualInstance3D).layers = 0


# --- The blue outline ----------------------------------------------------------------------------

func _outline_material() -> ShaderMaterial:
	if not ResourceLoader.exists(OUTLINE): return null
	var script: Script = load(OUTLINE)
	return script.call("material") as ShaderMaterial if script != null and script.has_method("material") else null


func _hide_outline() -> void:
	var material := _outline_material()
	if material == null: return
	if _nothing == null:
		_nothing = Shader.new()
		_nothing.code = NOTHING_SHADER
	if material.shader != _nothing:
		_outline_shader = material.shader
		material.shader = _nothing


# --- Settings ------------------------------------------------------------------------------------

func _settings_path() -> String:
	return Mods.data_folder(ID).path_join(SETTINGS_FILE)


func _load_settings() -> void:
	var file := ConfigFile.new()
	if file.load(_settings_path()) != OK: return
	var text := str(file.get_value("key", "name", DEFAULT_KEY))
	if OS.find_keycode_from_string(text) != KEY_NONE: key_name = text
	start_hidden = bool(file.get_value("start", "hidden", false))
	if int(file.get_value("meta", "version", 1)) < SETTINGS_VERSION: return
	for id: String in hide_parts.keys():
		hide_parts[id] = bool(file.get_value("hide", id, hide_parts[id]))


func _save_settings() -> void:
	var file := ConfigFile.new()
	file.set_value("meta", "version", SETTINGS_VERSION)
	file.set_value("key", "name", key_name)
	file.set_value("start", "hidden", start_hidden)
	# Only the switches the player changed, so a later change of default reaches the rest.
	for part: Array in PARTS:
		if bool(hide_parts[part[0]]) != bool(part[3]): file.set_value("hide", part[0], hide_parts[part[0]])
	DirAccess.make_dir_recursive_absolute(_settings_path().get_base_dir())
	file.save(_settings_path())
