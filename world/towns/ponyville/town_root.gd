extends Node3D
## Ponyville's town root in main.tscn (2026-11-17): it fills itself with the town at the chosen density
## (town_density.gd fill) as it becomes ready, before game.gd's own _ready finds it at Zones/PonyvilleTown and
## attaches its buildings. So the game's own scripts (game.gd, which other mods replace too) need no change.

func _ready() -> void:
	preload("res://world/towns/ponyville/town_density.gd").fill(self)
	# the Board Games mod's chess table, at the remade town's spot (plaza_table_spot.gd)
	preload("res://world/towns/ponyville/plaza_table_spot.gd").watch(self)
	# the Pedal Copter mod's parking spot by Sugarcube Corner (copter_spot.gd)
	preload("res://world/towns/ponyville/copter_spot.gd").attach(self)
