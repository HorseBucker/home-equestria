extends RefCounted
## Settings > More > "Better Clouds": the mod's own page in the settings sidebar, under Updates.
##
## The game's settings tabs are a fixed list (autoload/settings.gd TABS), so, as other mods with
## their own page do, this page is a set of rows inside the Updates tab's list: opening it shows the
## Updates tab with only these rows and this title. Its sidebar button is named like the mod, so
## the Mod Manager's row for Better Clouds gets a Settings button that opens it. The page's internals
## are read with get()/has_method(); if a game update changes them the page is not added, and the
## mod keeps the saved choice.
##
## Several mods can add a page this way. Each lists a "leave" callable in the page's LEAVE_META
## array, and entering one page first leaves every other mod page, so their rows never mix.

const STYLE := preload("res://world/ui/menu_style.gd")
const HOST_TAB := "Updates"
const TITLE := "Better Clouds"
const ICON := "sparkle"
const LEAVE_META := &"mod_page_leaves"
## On this page's sidebar button and rows, so a copy left by an earlier start of the mod (switched
## off and on again in Settings > Mods) is found and replaced instead of shown twice.
const OWN_META := &"better_clouds_page"

## The mod's entry node (main.gd): each row's settings by name, each with its set_<name>().
var mod: Node
## page -> {root, button, rows, showing}
var _built: Dictionary = {}
## Set once the mod is switched off. Signals and the game's node watcher can still reach this
## object afterwards (it is not a Node, so the game does not drop its watcher), and must do nothing.
var _dead := false


func _init(owner: Node) -> void:
	mod = owner


## Mods.on_node: a settings page appeared. Its lists are built after it enters the tree and again
## on a relayout, so the rows are (re)added whenever it is shown or resized.
func attach(page: Node) -> void:
	if _dead or not page is Control: return
	# Pages that were freed (a closed title screen) drop out. A page that only left the tree and
	# came back keeps its entry, so it keeps its one button.
	for old: Variant in _built.keys():
		if not is_instance_valid(old): _built.erase(old)
	var patch := _patch.bind(page)
	if not (page as Control).visibility_changed.is_connected(patch): (page as Control).visibility_changed.connect(patch)
	if not (page as Control).resized.is_connected(patch): (page as Control).resized.connect(patch)
	var leaves: Array = page.get_meta(LEAVE_META, [])
	# (Found twice, or back in the tree: one entry.)
	if not leaves.any(func(c: Variant) -> bool: return c is Callable and (c as Callable).get_object() == self):
		leaves.append(_leave.bind(page))
		page.set_meta(LEAVE_META, leaves)
	patch.call_deferred()


## The mod is being switched off: its rows and button go.
func detach_all() -> void:
	for page: Variant in _built.keys():
		var row: Dictionary = _built[page]
		if is_instance_valid(page) and bool(row.get("showing")): _leave(page)
		if is_instance_valid(page):
			var patch := _patch.bind(page)
			for sig: Signal in [(page as Control).visibility_changed, (page as Control).resized]:
				if sig.is_connected(patch): sig.disconnect(patch)
			var order: Variant = page.get("_tab_order")
			if order is Array and row.get("button") in order: (order as Array).erase(row.button)
			var leaves: Array = page.get_meta(LEAVE_META, [])
			page.set_meta(LEAVE_META, leaves.filter(func(c: Callable) -> bool: return c.get_object() != self))
		for key: String in ["root", "button"]:
			if is_instance_valid(row.get(key)): (row[key] as Node).queue_free()
	_built.clear()
	_dead = true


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
	if _dead: return
	var index := _host(page)
	if index < 0: return
	var list: VBoxContainer = (page.get("_lists") as Array)[index]
	var row: Dictionary = _built.get(page, {})
	if is_instance_valid(row.get("root")) and (row.root as Node).get_parent() == list: return
	# Rows left in the list by an earlier start of the mod go first.
	for child: Node in list.get_children():
		if child.has_meta(OWN_META) and child != row.get("root"):
			list.remove_child(child); child.queue_free()
	var showing := bool(row.get("showing", false))
	var built := _build(page, list)
	built.root.set_meta(OWN_META, true)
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
	var order: Array = page.get("_tab_order")
	# Only one Better Clouds button: one left by an earlier start of the mod goes.
	for child: Node in side.get_children():
		if child.has_meta(OWN_META):
			order.erase(child)
			side.remove_child(child); child.queue_free()
	var button: Button = page.call("_button", side, TITLE, _enter.bind(page))
	button.set_meta(OWN_META, true)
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
	order.append(button)
	# Any of the game's tabs leaves this page.
	for tab: Variant in page.get("_tabs"):
		if tab is Button: (tab as Button).pressed.connect(func() -> void: if bool(_built.get(page, {}).get("showing")): _leave(page))
	return button


## Shows the page: the Updates tab with only these rows, this title and this button lit.
func _enter(page: Node) -> void:
	if _dead: return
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
			child.set_meta(&"better_clouds_hid", true)
			(child as CanvasItem).visible = false
	(row.root as Control).visible = true
	row.showing = true
	((page.get("_tabs") as Array)[index] as Button).set_pressed_no_signal(false)
	(row.button as Button).set_pressed_no_signal(true)
	(page.get("_tab_title") as Label).text = TITLE
	_refresh(page)


## Back to the game's tabs: the Updates rows come back, these hide.
func _leave(page: Node) -> void:
	var row: Dictionary = _built.get(page, {})
	if row.is_empty() or not bool(row.get("showing")): return
	row.showing = false
	if is_instance_valid(row.get("button")): (row.button as Button).set_pressed_no_signal(false)
	if not is_instance_valid(row.get("root")): return
	(row.root as Control).visible = false
	for child: Node in (row.root as Node).get_parent().get_children():
		if child.has_meta(&"better_clouds_hid"):
			child.remove_meta(&"better_clouds_hid")
			(child as CanvasItem).visible = true


## The page's rows in order. A switch: ["switch", title, caption, [settings]], over several of the mod's settings
## it sets them all, and shows on while any of them is on. A slider in percent: ["percent", title, caption,
## setting, least, most, step]. One with named steps: ["steps", title, caption, setting, [names]] (the setting is
## the step's number). "under": the percent slider belongs under the switch before it, shown while that is on.
const ROWS := [
	["section", "Weather"],
	["switch", "Ponies know the weather", "Ponies remember recent weather and the Town Hall schedule.", ["weather_talk"]],
	["switch", "Weather seen from indoors", "Keep rendering rain, snow, and hail outside when you're indoors.", ["rain_indoors"]],
	["section", "Clouds"],
	["switch", "Tall clouds", "Allows some clouds to grow tall and dense. (Medium GPU cost)", ["tall_clouds"]],
	["switch", "Cirrus", "High-altitude wispy clouds.", ["cirrus"]],
	["switch", "Cloudlets", "Small, scattered high-altitude clouds.", ["cloudlets"]],
	["switch", "Halos", "Subtle ring of light around the sun or moon behind thin clouds.", ["halos"]],
	["section", "Rain & Puddles"],
	["steps", "Puddles", "Puddles form on roads and low ground during rain, then slowly dry.", "puddle_level", ["Off", "Simple", "Full"]],
	["steps", "Puddle reflections", "Real-time reflections in puddles. Disabled in VR. (Large GPU & CPU cost while wet)", "reflection_level", ["Off", "Low", "Full"]],
	["section", "Light & Air"],
	["switch", "Sunrise & sunset", "Warmer golden lighting at dawn and dusk, with deeper twilight on the opposite horizon.", ["golden_light", "twilight"]],
	["percent", "God rays", "Sun and moon beams shining through gaps in the clouds. (Small GPU cost)", "god_rays", 0.0, 100.0, 5.0],
	["switch", "Overcast light", "Dims and cools the lighting under heavy cloud cover.", ["overcast_light"]],
	["switch", "Atmospheric haze", "Adds distance haze.", ["day_haze", "moon_haze"]],
	["switch", "Ground mist", "Low mist over valleys and rivers around dawn and at night. (Small GPU cost)", ["ground_mist"]],
	["under", "Intensity", "", "mist_amount", 5.0, 100.0, 5.0],
	["section", "Shadows & Night"],
	["switch", "Cloud shadows", "Moving cloud shadows on the ground. (Small GPU cost)", ["ground_shadows"]],
	["switch", "Fence shadows", "Enables shadows for fences. (Small GPU cost)", ["fence_shadows"]],
	["switch", "Night colors", "Cooler tint and moonlight shadows at night.", ["night_mood"]],
	["switch", "Night sky glow", "Adds a faint deep-blue tint to the night sky.", ["night_glow"]],
	["under", "Strength", "", "night_glow_amount", 10.0, 200.0, 10.0],
	["section", "Performance"],
	["steps", "Cloud quality", "Master preset for the four sliders below.", "quality_level", ["Fastest", "Fast", "Balanced", "Full"]],
	["steps", "Cloud detail", "Controls cloud resolution and edge sharpness. Lowest can look streaky. (Large GPU saving)", "cloud_detail", ["Lowest", "Low", "Medium", "Full"]],
	["steps", "Cloud shading", "Lighting depth inside clouds. Lower looks flatter. (Large GPU saving)", "cloud_shading", ["Simple", "Medium", "Full"]],
	["steps", "Cloud resolution", "Reduced renders clouds at quarter resolution. (Large GPU saving)", "cloud_full_size", ["Reduced", "Full"]],
	["steps", "Clouds from above", "Cloud detail when at their altitude or above.", "clouds_below", ["Low", "Medium", "Full"]],
	["steps", "Cloudsdale", "Simple gives the city the solid clouds it has without this mod. (Large GPU saving there)", "city_soft", ["Simple", "Full"]],
]
## setting -> [the setting it needs, what its row says without it]
const NEEDS := {
	"halos": ["cirrus", "Needs Cirrus. Turn that on to use this."],
	"reflection_level": ["puddles", "Needs Puddles. Turn that on to use this."],
}


func _build(page: Node, list: VBoxContainer) -> Dictionary:
	var root := VBoxContainer.new()
	root.name = "BetterCloudsSettings"
	root.add_theme_constant_override("separation", 6)
	list.add_child(root)
	var rows: Array = []
	var before: Dictionary = {}
	for item: Array in ROWS:
		if item[0] == "section":
			_section(page, root, item[1], rows.is_empty())
			continue
		var row: Dictionary
		if item[0] == "switch": row = _switch(page, root, item[1], item[2], item[3])
		elif item[0] == "steps": row = _slider(page, _card(page, root, item[1], item[2]), "", item[3], 0.0, float((item[4] as Array).size() - 1), 1.0, item[4])
		elif item[0] == "percent": row = _slider(page, _card(page, root, item[1], item[2]), "", item[3], item[4], item[5], item[6], [])
		else:
			row = _slider(page, before, item[1], item[3], item[4], item[5], item[6], [])
			row.under = before.settings
		rows.append(row)
		before = row
	if page.has_method("_note"): page.call("_note", root, "Changes apply immediately.")
	return {"root": root, "rows": rows}


## A section heading over the rows that follow.
func _section(page: Node, root: VBoxContainer, title: String, first := false) -> void:
	var fs: int = page.get("font_size")
	var heading := STYLE.label(title, "Subheading", fs - 1)
	if not first:
		var gap := Control.new(); gap.custom_minimum_size.y = fs * 0.6
		root.add_child(gap)
	root.add_child(heading)


func _any_on(properties: Array) -> bool:
	for property: String in properties:
		if bool(mod.get(property)): return true
	return false


## A row card like the game's: the name and a caption. {card, line, stack, caption, text}
func _card(page: Node, root: VBoxContainer, title: String, text: String) -> Dictionary:
	var fs: int = page.get("font_size")
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", page.get("_row_idle"))
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	root.add_child(card)
	var line := HBoxContainer.new(); line.add_theme_constant_override("separation", 14); card.add_child(line)
	var stack := VBoxContainer.new(); stack.add_theme_constant_override("separation", 8)
	stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(stack)
	stack.add_child(STYLE.label(title, "", fs))
	var caption := STYLE.label(text, "Faint", fs - 5)
	caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(caption)
	return {"card": card, "line": line, "stack": stack, "caption": caption, "text": text}


## A card with an on/off switch for one or more of the mod's settings.
func _switch(page: Node, root: VBoxContainer, title: String, text: String, properties: Array) -> Dictionary:
	var row := _card(page, root, title, text)
	var check := CheckButton.new()
	check.focus_mode = Control.FOCUS_ALL
	check.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	check.button_pressed = _any_on(properties)
	check.toggled.connect(func(on: bool) -> void:
		for property: String in properties: mod.call("set_" + property, on)
		_refresh(page))
	(row.line as Node).add_child(check)
	row.check = check
	row.settings = properties
	return row


## A slider in a card (under its caption, or under the switch it belongs to): in percent, or over named steps.
func _slider(page: Node, on_card: Dictionary, title: String, property: String, least: float, most: float, step: float, names: Array) -> Dictionary:
	var fs: int = page.get("font_size")
	var line := HBoxContainer.new(); line.add_theme_constant_override("separation", 14)
	(on_card.stack as Node).add_child(line)
	if title != "": line.add_child(STYLE.label(title, "Faint", fs - 3))
	var slider := HSlider.new()
	slider.min_value = least; slider.max_value = most; slider.step = step
	if not names.is_empty():
		slider.tick_count = names.size()
		slider.ticks_on_borders = true
	slider.scrollable = false; slider.focus_mode = Control.FOCUS_ALL
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.custom_minimum_size = Vector2(fs * 8.0, fs * 1.6)
	line.add_child(slider)
	var value := Label.new()
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.add_theme_font_override("font", STYLE.BOLD)
	value.add_theme_font_size_override("font_size", fs - 1)
	value.custom_minimum_size.x = fs * (3.5 if names.is_empty() else 4.6)
	line.add_child(value)
	var row := on_card.duplicate() if title == "" else {}
	row.merge({"slider": slider, "value": value, "slider_line": line, "setting": property, "names": names, "settings": [property]}, true)
	slider.set_value_no_signal(_at(row))
	slider.value_changed.connect(func(at: float) -> void:
		if names.is_empty(): mod.call("set_" + property, at / 100.0)
		elif typeof(mod.get(property)) == TYPE_BOOL: mod.call("set_" + property, at > 0.5)
		else: mod.call("set_" + property, roundi(at))
		_refresh(page))
	# (At "Custom" the knob stands on some step: a click on that very one chooses it.)
	if not names.is_empty(): slider.drag_ended.connect(func(moved: bool) -> void:
		if moved or _at(row) >= 0.0: return
		mod.call("set_" + property, roundi(slider.value))
		_refresh(page))
	return row


## Where a slider stands. (Some of the steps are worked out from other settings: a function, not a variable.)
func _at(row: Dictionary) -> float:
	var property := str(row.setting)
	var now: Variant = mod.call(property) if mod.has_method(property) else mod.get(property)
	return float(now) * 100.0 if (row.names as Array).is_empty() else float(now)


## Shows every setting as it is now. A row that another setting leaves without effect is greyed, its caption
## saying why.
func _refresh(page: Node) -> void:
	for row: Dictionary in _built.get(page, {}).get("rows", []):
		if row.has("under"): (row.slider_line as Control).visible = _any_on(row.under)
		var why := ""
		for property: String in row.settings:
			if NEEDS.has(property) and not bool(mod.get(NEEDS[property][0])): why = NEEDS[property][1]
		var shut := why != ""
		if row.has("card"):
			(row.card as Control).modulate.a = 0.6 if shut else 1.0
			(row.caption as Label).text = why if shut else str(row.text)
		if row.has("check"):
			var check := row.check as CheckButton
			check.set_pressed_no_signal(not shut and _any_on(row.settings))
			check.disabled = shut
			check.focus_mode = Control.FOCUS_NONE if shut else Control.FOCUS_ALL
		if row.has("slider"):
			var slider := row.slider as HSlider
			var at := _at(row)
			var names: Array = row.names
			slider.editable = not shut
			slider.focus_mode = Control.FOCUS_NONE if shut else Control.FOCUS_ALL
			if names.is_empty():
				slider.set_value_no_signal(at)
				(row.value as Label).text = "Off" if at <= 0.0 else "%d%%" % roundi(at)
			elif at < 0.0:
				slider.set_value_no_signal(float(mod.call("quality_nearest")))
				(row.value as Label).text = "Custom"
			else:
				slider.set_value_no_signal(at)
				(row.value as Label).text = str(names[clampi(roundi(at), 0, names.size() - 1)]) if why == "" else str(names[0])
