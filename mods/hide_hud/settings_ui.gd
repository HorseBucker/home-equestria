extends RefCounted
## Settings > More > "Hide HUD": the mod's own page in the settings sidebar, under Updates.
##
## Built like the Show Eyes page (mods/show_eyes/settings_ui.gd): the game's settings tabs are a
## fixed list (autoload/settings.gd TABS), so this page is a set of rows inside the Updates tab's
## list; opening it shows the Updates tab with only these rows and this title. Its sidebar button is
## named like the mod, so the Mod Manager's row for Hide HUD gets a Settings button that opens it.
## The page's internals are read with get()/has_method(); if a game update changes them the page is
## not added, and the mod keeps the saved choices.
##
## Several mods can add a page this way. Each lists a "leave" callable in the page's
## LEAVE_META array, and entering one page first leaves every other mod page, so their rows never
## mix.
##
## Top row: the key, rebound like the game's own key rows (press, then press the new key; Esc
## cancels). Below: one switch per part of the HUD (main.gd PARTS); on = hidden with the HUD.

const STYLE := preload("res://world/ui/menu_style.gd")
const HOST_TAB := "Updates"
const TITLE := "Hide HUD"
const ICON := "image"
const HID_META := &"hide_hud_hid"
const LEAVE_META := &"mod_page_leaves"
## The game's key list (the Controls map draws it), for the key row's warning.
const CONTROLS_MAP := "res://world/ui/controls_map/controls_map.gd"
## Keys the game reads directly that the Controls map leaves out.
const OTHER_GAME_KEYS := {KEY_F1: "debug tools", KEY_F2: "debug tools", KEY_F3: "debug tools",
	KEY_F4: "debug tools", KEY_F9: "debug tools", KEY_F10: "the FPS counter", KEY_F11: "debug tools"}


## Takes the next key press while the key row waits for one; a child of the settings page, so it
## hears the press before the page and the menus do.
class Catcher extends Node:
	var done: Callable
	func _input(event: InputEvent) -> void:
		var key := event as InputEventKey
		if key == null or not key.pressed or key.echo: return
		get_viewport().set_input_as_handled()
		var code: int = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		done.call(code)


## The mod's entry node (main.gd).
var mod: Node
## page -> {root, button, key, key_note, switches, showing, catcher}
var _built: Dictionary = {}


func _init(owner: Node) -> void:
	mod = owner


## Mods.on_node: a settings page appeared. Its lists are built after it enters the tree and again
## on a relayout, so the rows are (re)added whenever it is shown or resized.
func attach(page: Node) -> void:
	if not page is Control: return
	var patch := _patch.bind(page)
	if not (page as Control).visibility_changed.is_connected(patch): (page as Control).visibility_changed.connect(patch)
	if not (page as Control).resized.is_connected(patch): (page as Control).resized.connect(patch)
	page.tree_exiting.connect(func() -> void: _built.erase(page), CONNECT_ONE_SHOT)
	var leaves: Array = page.get_meta(LEAVE_META, [])
	leaves.append(_leave.bind(page))
	page.set_meta(LEAVE_META, leaves)
	patch.call_deferred()


## The mod is being switched off: its rows and button go.
func detach_all() -> void:
	for page: Variant in _built.keys():
		var row: Dictionary = _built[page]
		if is_instance_valid(page) and bool(row.get("showing")): _leave(page)
		if is_instance_valid(page):
			var order: Variant = page.get("_tab_order")
			if order is Array and row.get("button") in order: (order as Array).erase(row.button)
			var leaves: Array = page.get_meta(LEAVE_META, [])
			page.set_meta(LEAVE_META, leaves.filter(func(c: Callable) -> bool: return c.get_object() != self))
		for key: String in ["root", "button", "catcher"]:
			if is_instance_valid(row.get(key)): (row[key] as Node).queue_free()
	_built.clear()


func _host(page: Node) -> int:
	if not is_instance_valid(page): return -1
	for method: String in ["_tab_index", "_show_tab", "_button"]:
		if not page.has_method(method): return -1
	for property: String in ["_lists", "_tabs", "_tab_title", "_tab_order", "_row_idle", "font_size"]:
		if page.get(property) == null: return -1
	var index: int = page.call("_tab_index", HOST_TAB)
	var lists: Array = page.get("_lists"); var tabs: Array = page.get("_tabs")
	if index < 0 or index >= lists.size() or index >= tabs.size() or not tabs[index] is Button: return -1
	return index


func _patch(page: Node) -> void:
	var index := _host(page)
	if index < 0: return
	var list: VBoxContainer = (page.get("_lists") as Array)[index]
	var row: Dictionary = _built.get(page, {})
	if is_instance_valid(row.get("root")) and (row.root as Node).get_parent() == list: return
	var showing := bool(row.get("showing", false))
	var built := _build(page, list)
	built.button = row.get("button") if is_instance_valid(row.get("button")) else _add_button(page, index)
	built.showing = false
	_built[page] = built
	(built.root as Control).visible = false
	if showing: _enter(page)
	_refresh(page)


## The sidebar button, under Updates (and under any other mod's page already there).
func _add_button(page: Node, index: int) -> Button:
	var updates: Button = (page.get("_tabs") as Array)[index]
	var side := updates.get_parent()
	var button: Button = page.call("_button", side, TITLE, _enter.bind(page))
	button.theme_type_variation = updates.theme_type_variation
	button.toggle_mode = true
	button.alignment = updates.alignment
	button.clip_text = true
	button.custom_minimum_size = updates.custom_minimum_size
	button.add_theme_font_size_override("font_size", int(page.get("font_size")) - 2)
	if page.has_method("_icon_texture"):
		var icon: Variant = page.call("_icon_texture", ICON)
		if icon is Texture2D: button.icon = icon
	button.expand_icon = false
	side.move_child(button, side.get_child_count() - 1)
	var order: Array = page.get("_tab_order")
	order.append(button)
	# Any of the game's tabs leaves this page.
	for tab: Variant in page.get("_tabs"):
		if tab is Button: (tab as Button).pressed.connect(func() -> void: if bool(_built.get(page, {}).get("showing")): _leave(page))
	return button


## Shows the page: the Updates tab with only these rows, this title and this button lit.
func _enter(page: Node) -> void:
	var row: Dictionary = _built.get(page, {})
	var index := _host(page)
	if row.is_empty() or index < 0: return
	# Another mod's page first gives its rows back.
	for leave: Variant in page.get_meta(LEAVE_META, []):
		if leave is Callable and (leave as Callable).is_valid() and (leave as Callable).get_object() != self: (leave as Callable).call()
	page.call("_show_tab", index)
	var list: VBoxContainer = (page.get("_lists") as Array)[index]
	for child: Node in list.get_children():
		if child == row.root or not child is CanvasItem: continue
		if (child as CanvasItem).visible:
			child.set_meta(HID_META, true)
			(child as CanvasItem).visible = false
	(row.root as Control).visible = true
	row.showing = true
	((page.get("_tabs") as Array)[index] as Button).set_pressed_no_signal(false)
	(row.button as Button).set_pressed_no_signal(true)
	(page.get("_tab_title") as Label).text = TITLE
	_refresh(page)


## Back to the game's tabs (or another mod's page): the Updates rows come back, these hide.
func _leave(page: Node) -> void:
	var row: Dictionary = _built.get(page, {})
	if row.is_empty() or not bool(row.get("showing")): return
	row.showing = false
	_stop_catching(page)
	if is_instance_valid(row.get("button")): (row.button as Button).set_pressed_no_signal(false)
	if not is_instance_valid(row.get("root")): return
	(row.root as Control).visible = false
	for child: Node in (row.root as Node).get_parent().get_children():
		if child.has_meta(HID_META):
			child.remove_meta(HID_META)
			(child as CanvasItem).visible = true


func _card(page: Node, parent: Node) -> VBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", page.get("_row_idle"))
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	parent.add_child(card)
	var stack := VBoxContainer.new(); stack.add_theme_constant_override("separation", 4); card.add_child(stack)
	return stack


## One row: the name and a caption on the left; the caller adds its control on the right. The
## caption label is the line's "caption" meta.
func _line(page: Node, stack: VBoxContainer, title: String, caption: String) -> HBoxContainer:
	var fs: int = page.get("font_size")
	var line := HBoxContainer.new(); line.add_theme_constant_override("separation", 12); stack.add_child(line)
	var texts := VBoxContainer.new(); texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER; texts.add_theme_constant_override("separation", 1); line.add_child(texts)
	var name_label := STYLE.label(title, "", fs); name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	texts.add_child(name_label)
	var note := STYLE.label(caption, "Faint", fs - 5); note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	texts.add_child(note)
	line.set_meta(&"caption", note)
	return line


func _build(page: Node, list: VBoxContainer) -> Dictionary:
	var fs: int = page.get("font_size")
	var root := VBoxContainer.new()
	root.name = "HideHudSettings"
	root.add_theme_constant_override("separation", 6)
	list.add_child(root)
	# The key, like the game's own key rows.
	var key_line := _line(page, _card(page, root), "Key", "Press it in the world to hide the HUD, and again to bring it back.")
	var key: Button = page.call("_button", key_line, "", _catch.bind(page))
	key.theme_type_variation = "Key"
	key.custom_minimum_size = Vector2(fs * 7, fs * 2.0)
	key.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# Start hidden: one switch like the parts below.
	var start_line := _line(page, _card(page, root), "Start with the HUD hidden", "Hide the HUD as soon as a world loads. Press the key to bring it back.")
	var start := _switch(page, start_line, func(on: bool) -> void: mod.call("set_start_hidden", on); _refresh(page))
	var heading := STYLE.label("WHEN THE HUD IS HIDDEN, HIDE", "Faint", maxi(12, fs - 7))
	var gap := Control.new(); gap.custom_minimum_size.y = 8
	root.add_child(gap)
	root.add_child(heading)
	var switches := {}
	for part: Array in mod.get("PARTS"):
		var id := str(part[0])
		var line := _line(page, _card(page, root), str(part[1]), str(part[2]))
		switches[id] = _switch(page, line, func(on: bool) -> void: mod.call("set_part", id, on); _refresh(page))
	if page.has_method("_note"): page.call("_note", root, "Menus, the full map, the inventory and the briefcase always work. Changes show at once. Saved on this computer, for every world.")
	return {"root": root, "key": key, "key_note": key_line.get_meta(&"caption"), "switches": switches, "start": start}


## A switch with its state word ("Hidden" / "Shown", "On" / "Off") at the end of a row.
func _switch(page: Node, line: HBoxContainer, changed: Callable) -> CheckButton:
	var fs: int = page.get("font_size")
	var state := STYLE.label("", "Muted", fs - 2); state.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(state)
	var switch := CheckButton.new(); switch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	switch.focus_mode = Control.FOCUS_ALL; switch.set_meta("no_lift", true)
	switch.set_meta(&"state", state)
	switch.toggled.connect(changed)
	line.add_child(switch)
	return switch


# --- The key -------------------------------------------------------------------------------------

func _catch(page: Node) -> void:
	var row: Dictionary = _built.get(page, {})
	if row.is_empty(): return
	_stop_catching(page)
	var catcher := Catcher.new()
	catcher.name = "HideHudKeyCatcher"
	catcher.done = _caught.bind(page)
	page.add_child(catcher)
	row.catcher = catcher
	(row.key as Button).text = "Press a key"
	(row.key_note as Label).text = "Press the key you want. Esc cancels."


func _caught(code: int, page: Node) -> void:
	_stop_catching.call_deferred(page)
	if code != KEY_ESCAPE and code != KEY_NONE: mod.call("set_key", code)
	_refresh.call_deferred(page)


func _stop_catching(page: Node) -> void:
	var row: Dictionary = _built.get(page, {})
	if is_instance_valid(row.get("catcher")): (row.catcher as Node).queue_free()
	row.erase("catcher")


## What the game itself does with a key, for the key row's caption: the Controls map's list (a
## fixed keycode, or a Settings action that follows its binding) and the debug keys.
func _game_uses(code: int) -> PackedStringArray:
	var uses := PackedStringArray()
	var callouts: Array = []
	if ResourceLoader.exists(CONTROLS_MAP):
		var script: Script = load(CONTROLS_MAP)
		callouts = script.get_script_constant_map().get("KEYBOARD_CALLOUTS", []) if script != null else []
	for callout: Variant in callouts:
		if not callout is Array or (callout as Array).size() < 2: continue
		for key: Variant in callout[1]:
			if (key is int and key == code) or (key is String and _action_has(str(key), code)):
				if not str(callout[0]) in uses: uses.append(str(callout[0]))
	if OTHER_GAME_KEYS.has(code) and not OTHER_GAME_KEYS[code] in uses: uses.append(OTHER_GAME_KEYS[code])
	return uses


func _action_has(action: String, code: int) -> bool:
	if not InputMap.has_action(action): return false
	for event: InputEvent in InputMap.action_get_events(action):
		var key := event as InputEventKey
		if key != null and (key.physical_keycode == code or (key.physical_keycode == KEY_NONE and key.keycode == code)): return true
	return false


## Shows the current key and every switch's state.
func _refresh(page: Node) -> void:
	var row: Dictionary = _built.get(page, {})
	if row.is_empty() or not is_instance_valid(row.get("key")): return
	if not is_instance_valid(row.get("catcher")):
		var code: int = mod.call("key_code")
		var shown := Settings.key_name(code) if Settings.has_method("key_name") else str(mod.get("key_name"))
		(row.key as Button).text = shown
		var uses := _game_uses(code)
		(row.key_note as Label).text = "Press it in the world to hide the HUD, and again to bring it back." + \
			("" if uses.is_empty() else " The game also uses %s for: %s." % [shown, ", ".join(uses)])
	if is_instance_valid(row.get("start")):
		var start: CheckButton = row.start
		start.set_pressed_no_signal(bool(mod.get("start_hidden")))
		(start.get_meta(&"state") as Label).text = "On" if start.button_pressed else "Off"
	var parts: Dictionary = mod.get("hide_parts")
	for id: String in row.switches:
		var switch: CheckButton = row.switches[id]
		var on := bool(parts.get(id, false))
		switch.set_pressed_no_signal(on)
		(switch.get_meta(&"state") as Label).text = "Hidden" if on else "Shown"
