extends Node
## Local test (never released): presses Insert and Escape through the game's input like a player and
## saves the screen: HUD on, hidden, hidden 15 s later, pause menu open while hidden, shown again.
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


func _go(game: Node) -> void:
	DirAccess.make_dir_recursive_absolute(out)
	var arrival: Variant = game.get("arrival")
	if arrival is Node and (arrival as Node).has_method("skip_to_free_home"):
		await (arrival as Node).skip_to_free_home()
	await _wait(8.0)
	# A new world opens on the "Before you wake" chooser, which takes every key: open her eyes.
	await _press(KEY_ENTER)
	await _wait(25.0)
	# If there was no chooser, Enter opened the chat box: cancel it, so keys reach the game.
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit:
		await _press(KEY_ESCAPE); await _wait(1.0)
		get_viewport().gui_release_focus()
	print("HUDLAB focus before test: ", get_viewport().gui_get_focus_owner())
	await _shot("1_hud_on")
	var map: Variant = game.get("world_map")
	await _press(KEY_M); await _wait(1.5)
	print("HUDLAB map expanded with HUD on: ", map.get("expanded") if map != null else "no map")
	await _shot("1b_full_map_hud_on")
	await _press(KEY_M); await _wait(1.5)
	await _press(KEY_INSERT); await _wait(1.0)
	await _shot("2_hidden")
	# A subtitle through the game's own caption: it must stay while the HUD is hidden.
	var captions := get_tree().root.find_children("*", "Control", true, false).filter(func(n: Node) -> bool: return n.get_script() != null and (n.get_script() as Script).resource_path.ends_with("speech_caption.gd"))
	print("HUDLAB captions: ", captions.size())
	if not captions.is_empty(): captions[0].call("show_line", "Rainbow Dash", {}, "Subtitles stay while the HUD is hidden!")
	await _wait(1.5)
	await _shot("2b_subtitle_while_hidden")
	if not captions.is_empty(): captions[0].call("hide_line")
	# The voice status: "transcribing..." and then the player's words, through voice_hud.gd itself.
	var huds := get_tree().root.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n.get_script() != null and (n.get_script() as Script).resource_path.ends_with("voice_hud.gd"))
	print("HUDLAB voice huds: ", huds.size())
	if not huds.is_empty():
		huds[0].call("set_state", "thinking", "transcribing 2.1 s...")
		await _wait(1.0)
		await _shot("2c_transcribing_while_hidden")
		huds[0].call("set_state", "thinking", "\"Hi Rainbow Dash, want to race?\"")
		await _wait(1.0)
		await _shot("2d_transcript_while_hidden")
		huds[0].call("set_state", "idle", "")
	await _wait(15.0)
	await _shot("3_hidden_15s_later")
	await _press(KEY_M); await _wait(1.5)
	print("HUDLAB map expanded while hidden: ", map.get("expanded") if map != null else "no map", " visible ", map.visible if map != null else "-")
	await _shot("3b_full_map_while_hidden")
	await _press(KEY_M); await _wait(1.5)
	await _shot("3c_map_closed_still_hidden")
	await _press(KEY_ESCAPE); await _wait(1.5)
	await _shot("4_pause_menu_while_hidden")
	await _press(KEY_ESCAPE); await _wait(1.5)
	await _shot("5_menu_closed_still_hidden")
	await _press(KEY_INSERT); await _wait(1.0)
	await _shot("6_shown_again")
	print("HUDLAB done")
	OS.kill(OS.get_process_id())
