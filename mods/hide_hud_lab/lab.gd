extends Node
## Local test (never released): drives Hide HUD 1.1 in a world like a player and saves the screen.
## Checks: default hiding, parts kept or hidden by setting (also while hidden), a rebound key, the
## settings page (and switching between it and the Show Eyes page), and the HUD coming back.
## Runs only when HIDE_HUD_LAB names an output folder.

var out := ""


func _ready() -> void:
	out = OS.get_environment("HIDE_HUD_LAB")
	if out.is_empty(): return
	Mods.world_ready.connect(func(game: Node) -> void: _go(game))


func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await get_tree().process_frame


func _press(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = key; event.keycode = key; event.pressed = down
		Input.parse_input_event(event)
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("HUDLAB ", name)


func _find(script_end: String) -> Array:
	return get_tree().root.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n.get_script() != null and (n.get_script() as Script).resource_path.ends_with(script_end))


func _mod() -> Node:
	var found := _find("hide_hud/main.gd")
	return found[0] if not found.is_empty() else null


func _button(root: Node, text: String) -> Button:
	for node: Node in root.find_children("*", "Button", true, false):
		if (node as Button).text == text and (node as Button).is_visible_in_tree(): return node
	for node: Node in root.find_children("*", "Button", true, false):
		if (node as Button).text == text: return node
	return null


func _go(game: Node) -> void:
	DirAccess.make_dir_recursive_absolute(out)
	# HIDE_HUD_LAB_START: the settings say "start with the HUD hidden"; check it went by itself.
	if not OS.get_environment("HIDE_HUD_LAB_START").is_empty():
		await _wait(8.0)
		print("HUDLAB before waking: hidden=", _mod().get("hidden"), " cover ", game.has_node("LoadingCover"))
		await _press(KEY_ENTER)
		await _wait(25.0)
		var typing := get_viewport().gui_get_focus_owner()
		if typing is LineEdit or typing is TextEdit:
			await _press(KEY_ESCAPE); await _wait(1.0)
			get_viewport().gui_release_focus()
		print("HUDLAB started hidden: ", _mod().get("hidden"), " start_hidden ", _mod().get("start_hidden"))
		await _shot("0_started_hidden")
		await _press(KEY_INSERT); await _wait(1.0)
		print("HUDLAB after Insert: hidden=", _mod().get("hidden"))
		await _shot("0b_shown_by_key")
		OS.kill(OS.get_process_id())
		return
	var arrival: Variant = game.get("arrival")
	if arrival is Node and (arrival as Node).has_method("skip_to_free_home"):
		await (arrival as Node).skip_to_free_home()
	await _wait(8.0)
	await _press(KEY_ENTER)
	await _wait(25.0)
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		await _press(KEY_ESCAPE); await _wait(1.0)
		get_viewport().gui_release_focus()
	var mod := _mod()
	print("HUDLAB mod found: ", mod != null, " key ", mod.get("key_name") if mod else "-")
	var captions := _find("speech_caption.gd")
	var huds := _find("voice_hud.gd")
	# Stand-ins for other mods, added at the window's root like Watch Party does: an overlay (no
	# buttons), a menu (a button), and a loose label outside any layer.
	var root := get_tree().root
	var overlay := CanvasLayer.new(); overlay.name = "FakeModOverlay"; overlay.layer = 15; root.add_child(overlay)
	var words := Label.new(); words.text = "FAKE MOD OVERLAY (should hide)"; words.position = Vector2(60, 300)
	words.add_theme_font_size_override("font_size", 40); overlay.add_child(words)
	var menu_layer := CanvasLayer.new(); menu_layer.name = "FakeModMenu"; menu_layer.layer = 40; root.add_child(menu_layer)
	var menu_button := Button.new(); menu_button.text = "FAKE MOD MENU (should stay)"; menu_button.position = Vector2(60, 400)
	menu_button.add_theme_font_size_override("font_size", 40); menu_layer.add_child(menu_button)
	var loose := Label.new(); loose.name = "FakeLooseLabel"; loose.text = "FAKE LOOSE LABEL (should hide)"; loose.position = Vector2(60, 500)
	loose.add_theme_font_size_override("font_size", 40); root.add_child(loose)
	await _wait(0.5)
	await _shot("1_hud_on")
	# Defaults: subtitles and voice text stay.
	var started := Time.get_ticks_usec()
	await _press(KEY_INSERT)
	print("HUDLAB hide took (incl. a frame) us: ", Time.get_ticks_usec() - started)
	await _wait(1.0)
	# A mod menu opened while hidden, and a mod overlay that appears while hidden.
	var late_menu := CanvasLayer.new(); late_menu.name = "FakeLateMenu"; late_menu.layer = 40; root.add_child(late_menu)
	var late_button := Button.new(); late_button.text = "MENU OPENED WHILE HIDDEN (should stay)"; late_button.position = Vector2(60, 600)
	late_button.add_theme_font_size_override("font_size", 40); late_menu.add_child(late_button)
	var late_overlay := CanvasLayer.new(); late_overlay.name = "FakeLateOverlay"; late_overlay.layer = 15; root.add_child(late_overlay)
	var late_words := Label.new(); late_words.text = "OVERLAY ADDED WHILE HIDDEN (should hide)"; late_words.position = Vector2(60, 700)
	late_words.add_theme_font_size_override("font_size", 40); late_overlay.add_child(late_words)
	await _wait(1.0)
	for layer: Node in root.find_children("*", "CanvasLayer", true, false):
		var l := layer as CanvasLayer
		if l.layer >= 100: continue
		var marked := l.find_children("*", "CanvasItem", true, false).filter(func(n: Node) -> bool: return n.has_meta(&"hide_hud_part"))
		var script: Script = l.get_script() if l.get_script() != null else (l.get_parent().get_script() if l.get_parent() != null else null)
		print("HUDLAB layer %s (%d) %s: %s" % [l.get_path(), l.layer, script.resource_path.get_file() if script else "-", ("hidden " + str(marked.map(func(n: Node) -> String: return str(n.get_meta(&"hide_hud_part"))))) if not marked.is_empty() else "kept"])
	print("HUDLAB loose label hidden: ", loose.has_meta(&"hide_hud_part"))
	await _shot("1b_fake_mods_hidden")
	for node: Node in [overlay, menu_layer, loose, late_menu, late_overlay]: node.queue_free()
	# The hotbar message alone (hotbar hidden, its messages kept by default).
	var bars := _find("wrist_hotbar.gd")
	if not bars.is_empty(): bars[0].call("set_message", "insufficient funds!", true)
	await _wait(1.0)
	await _shot("1c_hotbar_message_kept")
	if not bars.is_empty(): bars[0].call("set_message", "")
	if not captions.is_empty(): captions[0].call("show_line", "Rainbow Dash", {}, "Subtitles stay with the default settings!")
	if not huds.is_empty(): huds[0].call("set_state", "thinking", "\"Hi Rainbow Dash, want to race?\"")
	await _wait(3.0)
	await _shot("2_hidden_defaults")
	# Settings changed while hidden: crosshair and minimap come back, subtitles and voice text go.
	mod.call("set_part", "crosshair", false)
	mod.call("set_part", "minimap", false)
	mod.call("set_part", "hotbar", false)
	mod.call("set_part", "subtitles", true)
	mod.call("set_part", "voice", true)
	await _wait(2.0)
	await _shot("3_custom_kept_hotbar_map_crosshair_no_text")
	for part: Array in mod.get("PARTS"): mod.call("set_part", str(part[0]), bool(part[3]))
	await _wait(1.0)
	await _shot("3b_back_to_defaults")
	if not captions.is_empty(): captions[0].call("hide_line")
	if not huds.is_empty(): huds[0].call("set_state", "idle", "")
	await _wait(1.0)
	# The voice text on its own, with the default settings.
	if not huds.is_empty():
		huds[0].call("set_state", "thinking", "\"Hi Rainbow Dash, want to race?\"")
		await _wait(1.5)
		await _shot("3c_voice_text_alone")
		huds[0].call("set_state", "idle", "")
	# The 3D parts: overhead speech and the blue outline, kept by default, hidden when switched on.
	var camera := get_viewport().get_camera_3d()
	var front := camera.global_transform.translated_local(Vector3(0.4, -0.3, -2.2))
	var actor := Node3D.new(); game.add_child(actor); actor.global_transform = front
	var talk: Node3D = load("res://world/ai/overhead_dialogue.gd").new()
	game.add_child(talk)
	talk.set("text", "Overhead words!")
	talk.call("show_for", actor, camera)
	var box := MeshInstance3D.new(); box.mesh = BoxMesh.new(); (box.mesh as BoxMesh).size = Vector3(0.3, 0.3, 0.3)
	game.add_child(box); box.global_transform = camera.global_transform.translated_local(Vector3(-0.5, -0.2, -1.6))
	load("res://world/ui/interact_outline.gd").call("set_amount", box, 1.0)
	await _wait(2.0)
	await _shot("3d_overhead_and_outline_hud_on")
	await _press(KEY_INSERT); await _wait(1.0)
	await _shot("3e_hidden_defaults_keep_them")
	mod.call("set_part", "overhead", true)
	mod.call("set_part", "outline", true)
	await _wait(1.0)
	await _shot("3f_hidden_overhead_outline_off")
	await _press(KEY_INSERT); await _wait(1.0)
	await _shot("3g_shown_they_return")
	mod.call("set_part", "overhead", false)
	mod.call("set_part", "outline", false)
	talk.queue_free(); box.queue_free(); actor.queue_free()
	# A rebound key: Insert no longer works, End does.
	mod.call("set_key", KEY_END)
	await _press(KEY_INSERT); await _wait(1.0)
	print("HUDLAB after Insert on End: hidden=", mod.get("hidden"))
	await _press(KEY_END); await _wait(1.0)
	print("HUDLAB after End: hidden=", mod.get("hidden"))
	await _shot("4_shown_by_end")
	# The settings page, its key row catching a key, and the Show Eyes page beside it.
	var menu: Node = game.get("settings_menu")
	menu.call("toggle"); await _wait(2.0)
	var pages := _find("world/ui/settings_page.gd")
	print("HUDLAB settings pages: ", pages.size())
	var page: Node = pages[0] if not pages.is_empty() else menu
	var ours := _button(page, "Hide HUD")
	print("HUDLAB Hide HUD button: ", ours != null)
	if ours: ours.pressed.emit()
	await _wait(1.5)
	await _shot("5_settings_page")
	var key := _button(page, "End")
	print("HUDLAB key button: ", key != null)
	if key:
		key.pressed.emit(); await _wait(0.5)
		await _shot("5b_waiting_for_key")
		# F7 is the game's settings key: the row says so, and the menu stays open.
		await _press(KEY_F7); await _wait(1.0)
		await _shot("5b2_f7_warning")
		key.pressed.emit(); await _wait(0.5)
		await _press(KEY_INSERT); await _wait(1.0)
	print("HUDLAB key after catch: ", mod.get("key_name"))
	await _shot("5c_key_back_to_insert")
	var scroll: Variant = page.get("_scroll")
	if scroll is ScrollContainer: (scroll as ScrollContainer).scroll_vertical = 100000
	await _wait(1.0)
	await _shot("5d_settings_page_bottom")
	var eyes := _button(page, "Show Eyes")
	print("HUDLAB Show Eyes button: ", eyes != null)
	if eyes:
		eyes.pressed.emit(); await _wait(1.5)
		await _shot("6_show_eyes_page")
		ours.pressed.emit(); await _wait(1.5)
		await _shot("6b_back_to_hide_hud")
	var updates := _button(page, "Updates")
	if updates: updates.pressed.emit(); await _wait(1.5)
	await _shot("6c_updates_tab")
	menu.call("toggle"); await _wait(1.5)
	# Hidden again with Insert, then the pause menu, then shown.
	await _press(KEY_INSERT); await _wait(1.0)
	await _shot("7_hidden_insert_again")
	await _press(KEY_INSERT); await _wait(1.0)
	await _shot("8_shown_again")
	var left := 0
	for layer: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		for c: Dictionary in (layer as CanvasLayer).child_entered_tree.get_connections():
			if (c.callable as Callable).get_object() == mod: left += 1
	print("HUDLAB watch connections left after showing: ", left)
	print("HUDLAB done")
	OS.kill(OS.get_process_id())
