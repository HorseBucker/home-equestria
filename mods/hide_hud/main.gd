extends Node
## Hide HUD: Insert hides the HUD and shows it again.
##
## It hides the HUD the way the game does for its own cutscenes (world/life/arrival_wake.gd
## _hide_hud, luna_dream.gd): every screen layer (CanvasLayer) in the world that is showing goes
## hidden and the inventory's hud_hidden flag keeps the hotbar down. Menus are not touched: they sit
## on high layers (pause 140, saves and settings 150) and show their own layer when they open, so
## they work as usual while the HUD is hidden. Layers someone is typing into or reading on purpose
## (the chat box, the console, prompts, the photo camera and telescope views) are left alone too.
## Speech stays: a layer that holds a speech caption (world/ui/speech_caption.gd: pony speech from
## overhead_dialogue.gd and voice_hud.gd) keeps showing its text: the captions, and voice_hud.gd's
## status label ("transcribing...", then what the player said). Only its pictures (the mic icon)
## are hidden.
##
## The map (world/ui/world_map_hud.gd) is one layer for the minimap and the full map (M), above the
## menu cutoff: the minimap is hidden with the HUD, and the full map still opens with M while it is
## hidden: while the HUD is hidden the map's own expanded_changed signal shows the layer while the
## full map is open and hides it again when it closes.
##
## The key goes through the game's input router (Mods.claim_input, hook api 1): it is never taken
## while a text field has focus, and a clash with another mod's claim on Insert is logged. Nothing
## runs per frame: a layer is only looked at when the key is pressed or a new layer appears while
## the HUD is hidden.

const ID := "hide_hud"
const KEY := "key:Insert"
## Screen layers at or above this are menus and covers (pause 140, saves and settings 150, the
## wake-up scene 121, the loading cover): never hidden.
const MENU_LAYER := 100
## The photo camera's and telescope's views (layer 60): what the player is looking through.
const VIEW_LAYER := 60
## Layers made by these scripts are interactive or asked for: never hidden.
const KEEP_SCRIPTS := ["command_console.gd", "chat_box.gd", "play_mode_prompt.gd", "quality_prompt.gd"]
const KEEP_NAMES := ["LoadingCover", "PonyCreatorLayer", "PopulationWindowLayer", "LetterTyping"]
## Speech subtitles: never hidden.
const CAPTION_SCRIPT := "speech_caption.gd"

var hidden := false
var _layers: Array[CanvasLayer] = []
## The other parts of a layer that keeps its subtitles (the mic icon), hidden one by one.
var _parts: Array[CanvasItem] = []
var _inventory_flag := false
var _map_hidden := false


func _ready() -> void:
	Mods.claim_input(ID, KEY, _on_key, 0, "show or hide the HUD")
	Mods.on_node("class:CanvasLayer", _on_layer)
	Mods.world_closed.connect(func(_game: Node) -> void: _show())


## Switched off: the HUD comes back.
func _exit_tree() -> void:
	_show()
	Mods.release_input(ID, KEY)


func _on_key(_event: InputEvent) -> bool:
	var game: Node = Mods.game
	# Only in a world, and not under the loading cover: elsewhere Insert is someone else's.
	if not is_instance_valid(game) or game.has_node("LoadingCover"): return false
	if hidden: _show()
	else: _hide(game)
	return true


func _hide(game: Node) -> void:
	hidden = true
	for node: Node in game.find_children("*", "CanvasLayer", true, false):
		_hide_layer(node as CanvasLayer)
	var inventory: Variant = game.get("inventory")
	if is_instance_valid(inventory) and "hud_hidden" in inventory:
		_inventory_flag = bool(inventory.get("hud_hidden"))
		inventory.set("hud_hidden", true)
	var map := _map()
	if map != null and map.visible and not bool(map.get("expanded")):
		map.visible = false
		_map_hidden = true
		if map.has_signal("expanded_changed") and not map.is_connected("expanded_changed", _on_map_expanded):
			map.connect("expanded_changed", _on_map_expanded)
	print("[hide_hud] HUD hidden (%d layers, %d parts%s; subtitles kept)" % [_layers.size(), _parts.size(), ", minimap" if _map_hidden else ""])


func _show() -> void:
	if not hidden: return
	hidden = false
	for layer: CanvasLayer in _layers:
		if is_instance_valid(layer): layer.visible = true
	_layers.clear()
	for part: CanvasItem in _parts:
		if is_instance_valid(part): part.visible = true
	_parts.clear()
	var game: Node = Mods.game
	var inventory: Variant = game.get("inventory") if is_instance_valid(game) else null
	if is_instance_valid(inventory) and "hud_hidden" in inventory: inventory.set("hud_hidden", _inventory_flag)
	var map := _map()
	if map != null:
		if map.is_connected("expanded_changed", _on_map_expanded): map.disconnect("expanded_changed", _on_map_expanded)
		if _map_hidden: map.visible = true
	_map_hidden = false
	print("[hide_hud] HUD shown")


## The world map layer, or null.
func _map() -> CanvasLayer:
	var game: Node = Mods.game
	var map: Variant = game.get("world_map") if is_instance_valid(game) else null
	return map as CanvasLayer if is_instance_valid(map) else null


## The full map opened or closed while the HUD is hidden: show it only while it is open.
func _on_map_expanded(open: bool) -> void:
	var map := _map()
	if hidden and _map_hidden and map != null: map.visible = open


## A layer that appears while the HUD is hidden (a hint, a tutorial card) stays hidden too.
func _on_layer(layer: Node) -> void:
	if hidden and layer is CanvasLayer: _hide_layer.call_deferred(layer)


func _hide_layer(layer: CanvasLayer) -> void:
	if not is_instance_valid(layer) or not layer.visible or layer in _layers or not _is_hud(layer): return
	if _has_caption(layer):
		# Subtitles stay; the rest of the layer goes.
		for child: Node in layer.get_children():
			if child is CanvasItem and (child as CanvasItem).visible and not _is_caption(child) and not _is_text(child) and not child in _parts:
				(child as CanvasItem).visible = false
				_parts.append(child)
		return
	layer.visible = false
	_layers.append(layer)


func _has_caption(layer: CanvasLayer) -> bool:
	for child: Node in layer.get_children():
		if _is_caption(child): return true
	return false


## Words on the screen (the voice status and transcript): kept with the subtitles.
func _is_text(node: Node) -> bool:
	return node is Label or node is RichTextLabel


func _is_caption(node: Node) -> bool:
	var script: Script = node.get_script()
	return script != null and script.resource_path.get_file() == CAPTION_SCRIPT


func _is_hud(layer: CanvasLayer) -> bool:
	if layer.layer >= MENU_LAYER or layer.layer == VIEW_LAYER: return false
	var path := str(layer.get_path())
	for name: String in KEEP_NAMES:
		if path.contains(name): return false
	for node: Node in [layer, layer.get_parent()]:
		var script: Script = node.get_script() if node != null else null
		if script != null and script.resource_path.get_file() in KEEP_SCRIPTS: return false
	return true
