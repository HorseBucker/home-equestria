extends Node
## The in-game map's aerial picture of the rebuilt Ponyville (2026-11-17): straight-down orthographic shots
## of the town in the real game, 0.25 m a pixel, one per 256 m tile of world/ui/aerial_map's "town" level
## (north up: image top is -Z). tools/town_planner/build/make_map_tiles.py grades them and writes the tiles.
##   godot --xr-mode off --resolution 1024x1024 --path <project> -- --new-game --skip-title --weather clear --lab res://tools/town_planner/build/qc/capture_map.gd
## (needs a window, square; set APPDATA to a scratch folder first). Noon, the clock held; the HUD and the
## player hidden while each shot is taken. Shots: tools/town_planner/build/out/map/shot_<x>_<z>.png (x, z: the
## tile's north-west corner in metres). Quits by itself.

const OUT := "res://tools/town_planner/build/out/map"
## The tiles: x from X0 to X1, z from Z0 to Z1, every TILE metres (the plan's edge is x -300..500, z -588..188).
const X0 := -512
const X1 := 512
const Z0 := -768
const Z1 := 256
const TILE := 256.0
## The camera this far above the ground at the tile's middle: low enough that houses (drawn to 250 m) at the
## tile's corners (181 m off) still draw.
const HEIGHT := 60.0           # (110 m was above the low clouds' undersides west of town)
var game: Node
var cam: Camera3D
var player: Node3D


func _ready() -> void:
	_go.call_deferred()


func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		var idle_menu: Variant = game.get("pause_menu") if is_instance_valid(game) else null
		if is_instance_valid(idle_menu): (idle_menu as Object).set("_last_input_msec", Time.get_ticks_msec())
		if get_tree().paused: get_tree().paused = false
		await get_tree().process_frame


func _hud(on: bool) -> void:
	for layer: Node in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = on
	# and every interface panel drawn straight into the window (the hotbar, the minimap)
	for panel: Node in get_tree().root.find_children("*", "Control", true, false):
		if not (panel.get_parent() is Control):
			if on and panel.has_meta("map_hid"): (panel as Control).visible = true; panel.remove_meta("map_hid")
			elif not on and (panel as Control).visible: panel.set_meta("map_hid", true); (panel as Control).visible = false
	if is_instance_valid(player): player.visible = on


func _go() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var watchdog := get_tree().create_timer(1800.0)
	watchdog.timeout.connect(func() -> void: print("MAP watchdog: quitting"); get_tree().quit())
	for i in 1200:
		var scene := get_tree().current_scene
		game = scene if scene != null and "player" in scene else null
		if is_instance_valid(game) and is_instance_valid(game.get("player")) and is_instance_valid(WorldTerrain.instance): break
		await get_tree().create_timer(0.5).timeout
	if not is_instance_valid(game): print("MAP no game"); get_tree().quit(); return
	player = game.get("player")
	var arrival: Variant = game.get("arrival")
	if arrival is Node and (arrival as Node).has_method("skip_to_free_home"):
		await (arrival as Node).skip_to_free_home()
		await _wait(3.0)
	var tod: Node = get_node_or_null("/root/TimeOfDay")
	if tod != null: tod.hours = 12.0; tod.paused = true
	cam = Camera3D.new(); cam.name = "MapCamera"
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = TILE
	cam.near = 1.0; cam.far = 600.0
	game.add_child(cam)
	# `--map-only x:z,x:z`: just these tiles (by their north-west corner)
	var only := PackedStringArray()
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--map-only" and i + 1 < args.size(): only = args[i + 1].split(",")
	var first := true
	var x := X0
	while x < X1:
		var z := Z0
		while z < Z1:
			var cx := float(x) + TILE * 0.5
			var cz := float(z) + TILE * 0.5
			if not only.is_empty() and not only.has("%d:%d" % [x, z]):
				z += int(TILE); continue
			var ground: float = WorldTerrain.instance.height_at(Vector3(cx, 0, cz))
			if not is_finite(ground): ground = -12.0
			# The player stands at the tile's middle so it streams in, but never in the Everfree: there the
			# forest's own fog closes in round him and the shot is a blue haze. South of z 0 east of x 0 he
			# waits at the tile's north edge, by the town.
			var stand := Vector3(cx, 0, cz if not (z >= 0 and x >= 0) else float(z) - 15.0)
			var stand_ground: float = WorldTerrain.instance.height_at(stand)
			player.global_position = Vector3(stand.x, (stand_ground if is_finite(stand_ground) else ground) + 0.5, stand.z)
			if "velocity" in player: player.set("velocity", Vector3.ZERO)
			await _wait(25.0 if first else 7.0)
			first = false
			var eye := Vector3(cx, maxf(ground, -12.0) + HEIGHT, cz)
			cam.look_at_from_position(eye, eye + Vector3.DOWN, Vector3(0, 0, -1))
			cam.make_current()
			_hud(false)
			for f in 4: await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var image := get_viewport().get_texture().get_image()
			image.save_png(ProjectSettings.globalize_path(OUT).path_join("shot_%d_%d.png" % [x, z]))
			_hud(true)
			cam.clear_current(true)
			print("MAP shot %d %d (%dx%d)" % [x, z, image.get_width(), image.get_height()])
			z += int(TILE)
		x += int(TILE)
	print("MAP done")
	get_tree().quit()
