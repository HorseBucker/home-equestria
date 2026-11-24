extends Node
## A world whose class of an earlier day was left open (2026-11-24 log: classes 36 and 37 took the pupils from each
## other every frame): after the load, which classes are still open (CLASS lines) and how many pupil takeovers the
## log shows meanwhile (count "[presence] ... reserved by" lines yourself); then the clock is put forward a day, as a
## night slept does, and nopony should be "returned home after a full day stuck" (count those lines after STUCK).
##   --world-id <id> --skip-title --lab res://tools/town_planner/build/qc/lab_class_sleep.gd
func _ready() -> void:
	_go.call_deferred()

func _go() -> void:
	var game: Node
	for i in 2400:
		var scene := get_tree().current_scene
		game = scene if scene != null and "player" in scene else null
		if is_instance_valid(game) and is_instance_valid(game.get("player")) and is_instance_valid(WorldTerrain.instance): break
		await get_tree().create_timer(0.25).timeout
	var clock := get_node("/root/TimeOfDay")
	print("CLASS loaded day %d %.2f h" % [clock.day, clock.hours])
	await get_tree().create_timer(40.0).timeout
	_classes(game)
	print("STUCK clock forward 23.9 h")
	clock.day = int(clock.day) + 1
	clock.hours = float(clock.hours) - 0.1
	await get_tree().create_timer(60.0).timeout
	_classes(game)
	print("STUCK done")
	get_tree().quit()

func _classes(game: Node) -> void:
	var encounters: Node = game.get("encounters")
	var store: Dictionary = encounters.call("_store")
	for key: String in store:
		if key.begins_with("schoolhouse:class:"): print("CLASS %s %s" % [key, store[key].get("status")])
