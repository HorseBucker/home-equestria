extends Node
## The sound of the rain, by how hard it falls (rain_level.gd) and where you stand. The game's one outdoor
## recording is of a downpour with a hollow boom at 200 Hz, a hole at 2.5 kHz and a glassy tick at 5: rain on a
## window pane. This is rain of its own instead (rain/, made for the mod), in three layers that loop at
## different lengths, so together they never repeat:
## - body: the low wash of water on wide ground and leaves (under 330 Hz);
## - rush: the broad middle, thousands of drops a second run together;
## - air: the fine hiss on top (over 4.8 kHz).
## No single drops: short knocks around 1 kHz sound like tapping on wood.
## In heavy rain they add up to an even wash: level to 1 kHz, 3 dB an octave down from there, 12 over 8 kHz.
## Lighter rain is not that turned down: each layer goes its own way (LAYERS). Drizzle is thin and airy, a
## storm has more body. Then, by place:
## - outdoors: all of it, high notes too (a little softer under a tree; awnings and porches change nothing);
## - indoors: the game's own recording of rain on the roof, soft and thinned out below in light rain. An open
##   door or window lets the rain outside in as well, more the wider it stands and the nearer you are; the roof
##   goes on over it. With everything shut there's next to nothing of the outside. However hard it rains, indoors
##   is quieter than outdoors in the lows, the middle and the highs alike, right by an open door too.
## Everything between is a blend (in decibels and octaves) that the sound glides to, so nothing jumps.
##
## Where you are comes from what the game already keeps: the room you're in (ambience.gd looks it up three times
## a second), the crowns of the trees nearby (tree_query.gd) and how far each door and window is open. No
## rays. Nothing at all is looked at while it's dry.
##
## It follows the Ambience volume and steps back under speech, as the game's own rain does.

const BUS := &"BetterCloudsRain"
const TREES := "res://world/seasons/tree_query.gd"

const LEVEL_DB := -14.6                     # all of it under open sky
const FILES := "res://mods/better_clouds/rain/%s.bin"
## (The first drops are soft but heard at once, as they are seen: with nothing between 0 and a drizzle they were silent.)
const AT := [0.0, 0.004, 0.02, 0.1, 0.25, 0.48, 0.75, 1.0]        # how hard it rains: nothing, the first drops, more of them, drizzle, light, medium, heavy, a storm's worst
const LAYERS := {                                                 # .. and each layer's decibels there
	"body": [-60.0, -33.0, -29.0, -23.0, -16.5, -8.0, -0.4, 2.8],
	"rush": [-60.0, -25.5, -21.5, -15.5, -8.6, -4.3, -0.4, 1.2],
	"air": [-60.0, -23.0, -19.0, -13.0, -8.8, -4.5, -0.6, 0.6],
}
const OUTDOORS := [0.0, 0.0, 0.0, 0.0, 0.0, -0.63, -0.92, -0.92]    # .. and out of doors only, this much softer
const ROOF_BUS := &"BetterCloudsRoof"
## The rain on the roof likewise, over the loudness the game gives it. It dies away with the layers as a shower
## starts and ends: louder than they are, there would be more rain indoors than out.
const ROOF := [-53.0, -16.5, -12.5, -6.5, -2.5, 0.3, 2.3, 3.5]
const ROOF_HZ := Vector2(4000.0, 8000.0)    # the rain on the roof is duller in light rain ..
const ROOF_LOW_HZ := Vector2(420.0, 110.0)  # .. and without its boom, or drizzle has more weight indoors than out
const PAUSE_FADE := 0.3                     # seconds
## Each place: decibels, and the filter's cutoff in Hz.
const OPEN := Vector2(0.0, 20000.0)
const SHELTERED := Vector2(-3.0, 7500.0)    # under a tree
const INDOORS := Vector2(-9.0, 2200.0)      # a door or window only just lets it in ..
const LET_IN := Vector2(-4.5, 11000.0)      # .. and right by a wide open door
const SHUT_DB := -12.0                      # with everything shut, this much quieter still ..
const SHUT_OCTAVES := 1.3                   # .. and duller
const SHUT_BY := 0.2                        # (gone once this much is let in)
const UNDERGROUND := Vector2(-34.0, 400.0)  # deep in a tunnel

const LOOK := 0.1                           # seconds between looks round
const GLIDE := 0.45                         # seconds to get most of the way to a new place's sound
const SWELL := 0.25                         # .. and to a new strength of rain (smooth already: rain_level.gd)
const DOOR_REACH := 3.5                     # metres past the first at which an opening counts half
const DOOR_SIZE := 1.0
const WINDOW_SIZE := 0.88                    # .. a window lets in nearly as much as a door, and carries a little further
const WINDOW_REACH := 4.2
const ROOF_CUE := "env_rain_roof"            # the game's rain on the roof
const LEAVES := 0.75                        # a tree shelters less than a roof

## What it hears now (for the tests).
var place := "dry"
var shelter := 0.0
var let_in := 0.0

var _players := {}                           # a layer's name -> its player
var _all: Array[AudioStreamPlayer] = []      # .. and the roof's
var _roof_filter: AudioEffectLowPassFilter
var _roof_low: AudioEffectHighPassFilter
var _hushed := 0.0                           # 1 while the game is paused
var _hush_tween: Tween = null
var _filter: AudioEffectLowPassFilter
var _roof: AudioStreamPlayer                 # the rain on the roof
var _roof_now := 0.0                         # 0 outdoors to 1 indoors
var _roof_want := 0.0
var _roof_db := -27.0
var _game_roof: Dictionary = {}              # the game's own, in its mixer's catalogue, silent meanwhile
var _weather: Node = null
var _game_player: AudioStreamPlayer = null   # the game's rain, playing silence meanwhile
var _game_stream: AudioStream = null
var _silence: AudioStreamWAV

var _amount := 0.0
var _now := Vector2(0.0, 14.3)               # decibels and octaves (log2 of the cutoff)
var _want := Vector2(0.0, 14.3)
var _look_left := 0.0
var _fresh := true                           # the first look, or far from the last: no gliding
var _eye := Vector3.INF

var _crowns: Array = []
var _crowns_at := Vector3.INF
var _crowns_left := 0.0
var _trees: GDScript = null

var _inside: Object = null                   # the room or shop _openings belongs to
var _openings: Array = []                    # [node, kind, where, size, key]
var _openings_left := 0.0
var _shops: Array = []                       # [what tells whether a point is inside, its doors]
var _shops_left := 0.0


func _ready() -> void:
	_add_bus()
	for layer: String in LAYERS:
		var bytes := FileAccess.get_file_as_bytes(FILES % layer)
		var stream: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_buffer(bytes) if not bytes.is_empty() else null
		if stream == null: continue
		stream.loop = true
		var player := AudioStreamPlayer.new()
		player.name = "Rain" + layer.capitalize()
		player.bus = BUS
		player.volume_db = -80.0
		player.stream = stream
		add_child(player)
		_players[layer] = player
		_all.append(player)
	_roof = AudioStreamPlayer.new()
	_roof.name = "Roof"
	_roof.bus = ROOF_BUS
	_roof.volume_db = -80.0
	add_child(_roof)
	_all.append(_roof)
	# (They play on into a pause, to fade out whole: _notification.)
	for player in _all: player.process_mode = Node.PROCESS_MODE_ALWAYS
	_silence = AudioStreamWAV.new()
	_silence.format = AudioStreamWAV.FORMAT_16_BITS
	_silence.mix_rate = 11025
	var none := PackedByteArray()
	none.resize(22050)
	_silence.data = none
	_silence.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_silence.loop_end = 11025
	if ResourceLoader.exists(TREES): _trees = load(TREES) as GDScript
	if Mods.has_signal("world_closed"): Mods.world_closed.connect(_on_world_closed)


func _exit_tree() -> void:
	release()
	# (The bus stays, empty: taking it out would renumber the ones after it, as in thunder.gd.)
	for bus: StringName in [BUS, ROOF_BUS]:
		var i := AudioServer.get_bus_index(bus)
		if i > 0:
			while AudioServer.get_bus_effect_count(i) > 0: AudioServer.remove_bus_effect(i, 0)


## A pause fades all of it out together, and in again after.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED: _hush(1.0)
	elif what == NOTIFICATION_UNPAUSED: _hush(0.0)


func _hush(to: float) -> void:
	if _all.is_empty() or not is_inside_tree(): return
	if _hush_tween != null: _hush_tween.kill()
	if to < 0.5: _hold(false)
	_hush_tween = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_hush_tween.tween_method(_set_hush, _hushed, to, PAUSE_FADE)
	if to > 0.5: _hush_tween.tween_callback(_hold.bind(true))


func _hold(on: bool) -> void:
	for player in _all: player.stream_paused = on


func _set_hush(v: float) -> void:
	_hushed = v
	for bus: StringName in [BUS, ROOF_BUS]:
		var i := AudioServer.get_bus_index(bus)
		if i > 0: AudioServer.set_bus_volume_db(i, linear_to_db(maxf(cos(v * PI * 0.5), 0.0001)))


func _on_world_closed(_game: Node) -> void:
	release()


static func _make_bus(bus: StringName) -> int:
	var i := AudioServer.get_bus_index(bus)
	if i < 0:
		AudioServer.add_bus()
		i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, bus)
	for to: String in ["WorldAmbience", "Ambience", "Master"]:
		if AudioServer.get_bus_index(to) >= 0:
			AudioServer.set_bus_send(i, to)
			break
	while AudioServer.get_bus_effect_count(i) > 0: AudioServer.remove_bus_effect(i, 0)
	AudioServer.set_bus_volume_db(i, 0.0)
	return i


func _add_bus() -> void:
	_roof_filter = AudioEffectLowPassFilter.new()
	_roof_filter.cutoff_hz = ROOF_HZ.y
	_roof_low = AudioEffectHighPassFilter.new()
	_roof_low.cutoff_hz = ROOF_LOW_HZ.y
	_roof_low.db = AudioEffectFilter.FILTER_6DB
	var roof := _make_bus(ROOF_BUS)
	AudioServer.add_bus_effect(roof, _roof_filter)
	AudioServer.add_bus_effect(roof, _roof_low)
	var i := _make_bus(BUS)
	_filter = AudioEffectLowPassFilter.new()
	_filter.cutoff_hz = OPEN.y
	_filter.db = AudioEffectFilter.FILTER_6DB   # (falls 12 dB an octave as measured; the 12 dB one, 24)
	AudioServer.add_bus_effect(i, _filter)


## Puts the game's own rain back and stops this one (leaving the world, or the mod switched off).
func release() -> void:
	for player in _all:
		player.stop()
	if not _game_roof.is_empty(): _game_roof["volume_db"] = _roof_db
	_game_roof = {}
	if is_instance_valid(_game_player) and _game_player.stream == _silence: _game_player.stream = _game_stream
	_game_player = null
	_game_stream = null
	_weather = null
	_amount = 0.0
	_forget()


func _forget() -> void:
	place = "dry"
	_fresh = true
	_look_left = 0.0
	_eye = Vector3.INF
	_inside = null
	_openings.clear()
	_shops.clear()
	_shops_left = 0.0
	_crowns.clear()
	_crowns_at = Vector3.INF
	_roof_now = 0.0
	_roof_want = 0.0


## Each frame. rain: how hard it falls here, 0 to 1 (main.gd _level_here).
func tick(weather: Variant, rain: float, delta: float) -> void:
	if not is_instance_valid(weather) or not (weather as Node).is_inside_tree():
		if _weather != null: release()
		return
	if weather != _weather and not _take_over(weather as Node): return
	_amount = lerpf(_amount, rain, 1.0 - exp(-delta / SWELL))
	if _amount < 0.002 and rain < 0.002:
		if _playing():
			for player in _all: player.stop()
			_forget()
		_amount = 0.0
		return
	_look_left -= delta
	if _look_left <= 0.0:
		_look_left = LOOK
		_look()
	_now = _want if _fresh else _now.lerp(_want, 1.0 - exp(-delta / GLIDE))
	_fresh = false
	_roof_now = lerpf(_roof_now, _roof_want, 1.0 - exp(-delta / GLIDE))
	_sound()
	_roof_sound()


## The game's rain plays silence from here on (its player keeps running, so the game notices nothing).
func _take_over(weather: Node) -> bool:
	if _weather != null: release()
	var theirs: Variant = weather.get("_rain_sound")
	if not (theirs is AudioStreamPlayer) or not is_instance_valid(theirs): return false
	_weather = weather
	_game_player = theirs
	_game_stream = _game_player.stream
	_game_player.stream = _silence
	_take_roof()
	return true


## The game's roof loop likewise: its recording plays here, and its own voice is turned right down.
func _take_roof() -> void:
	var mixer := get_node_or_null(^"/root/InteractionSounds")
	var cues: Variant = mixer.get("_catalogue") if mixer != null else null
	var cue: Variant = (cues as Dictionary).get(ROOF_CUE) if cues is Dictionary else null
	if not (cue is Dictionary) or not (cue as Dictionary).get("volume_db") is float: return
	var streams: Variant = (cue as Dictionary).get("streams")
	if not (streams is Array) or (streams as Array).is_empty() or not (streams[0] is AudioStream): return
	_roof.stream = streams[0]
	_game_roof = cue
	_roof_db = _game_roof["volume_db"]
	_game_roof["volume_db"] = -80.0


func _playing() -> bool:
	return _all.any(func(p: AudioStreamPlayer) -> bool: return p.playing)


## (Settled values aren't written again: a write takes the audio server's lock.)
func _sound() -> void:
	var db := LEVEL_DB + _now.x + _layer_db(OUTDOORS, _amount) * (1.0 - _roof_now)
	for layer: String in _players: _play(_players[layer], db + _layer_db(LAYERS[layer], _amount))
	var hz := clampf(pow(2.0, _now.y), 60.0, 20000.0)
	if absf(_filter.cutoff_hz - hz) > hz * 0.004: _filter.cutoff_hz = hz


static func _layer_db(row: Array, amount: float) -> float:
	for i in range(1, AT.size()):
		if amount < AT[i]: return lerpf(row[i - 1], row[i], (amount - AT[i - 1]) / (AT[i] - AT[i - 1]))
	return row[-1]


static func _play(player: AudioStreamPlayer, db: float) -> void:
	db = maxf(db, -80.0)
	if absf(player.volume_db - db) > 0.02: player.volume_db = db
	if not player.playing: player.play(randf() * maxf(player.stream.get_length() - 1.0, 0.0))


func _roof_sound() -> void:
	if _roof.stream == null: return
	if _roof_now < 0.001 and _roof_want < 0.001:
		if _roof.playing: _roof.stop()
		return
	var hard := smoothstep(0.1, 0.8, _amount)
	var hz := ROOF_HZ.x * pow(ROOF_HZ.y / ROOF_HZ.x, hard)
	var low := ROOF_LOW_HZ.x * pow(ROOF_LOW_HZ.y / ROOF_LOW_HZ.x, hard)
	if absf(_roof_filter.cutoff_hz - hz) > hz * 0.004: _roof_filter.cutoff_hz = hz
	if absf(_roof_low.cutoff_hz - low) > low * 0.004: _roof_low.cutoff_hz = low
	_play(_roof, _roof_db + _layer_db(ROOF, _amount) + linear_to_db(maxf(_roof_now, 0.0001)))


# ------------------------------------------------------------------ where you are

func _look() -> void:
	var cam: Camera3D = preload("res://world/player_view.gd").camera(self)
	if cam == null or not cam.global_position.is_finite(): return
	var eye := cam.global_position
	# (Somewhere else altogether: a new game, a map jump.)
	var jumped := not _eye.is_finite() or eye.distance_squared_to(_eye) > 400.0
	if jumped:
		_fresh = _fresh or not _playing()
		_shops_left = 0.0
		_crowns_at = Vector3.INF
	_eye = eye
	_openings_left -= LOOK
	_shops_left -= LOOK
	_crowns_left -= LOOK
	shelter = 0.0
	let_in = 0.0
	_roof_want = 0.0
	var inside := _room(eye)
	if inside != null:
		if inside != _inside or _openings_left <= 0.0:
			_inside = inside
			_openings_left = 3.0
			_find_openings(inside, eye)
		let_in = _through_openings(eye)
		place = "indoors"
		_indoors()
		return
	_inside = null
	var car := _carriage(eye)
	if car != null:
		var room: Variant = car.get("room")
		var gap: Variant = (room as Object).get("gap") if room is Object and is_instance_valid(room) else null
		if gap is float and car.has_method("platform") and is_finite(float(car.get("door_at"))):
			let_in = _through(float(gap), eye.distance_to(car.call("platform", 1.5)), DOOR_SIZE)
		place = "train"
		_indoors()
		return
	var deep := _ground_above(eye)
	if deep > 3.0:
		place = "tunnel"
		_want = _blend(SHELTERED, UNDERGROUND, smoothstep(3.0, 12.0, deep))
		return
	shelter = _leaves(eye) * LEAVES
	place = "sheltered" if shelter > 0.4 else "open"
	_want = _blend(OPEN, SHELTERED, shelter)


func _indoors() -> void:
	_roof_want = 1.0
	_want = _blend(INDOORS, LET_IN, let_in)
	var shut := 1.0 - smoothstep(0.0, SHUT_BY, let_in)
	_want += Vector2(SHUT_DB, -SHUT_OCTAVES) * shut


static func _blend(a: Vector2, b: Vector2, t: float) -> Vector2:
	return Vector2(lerpf(a.x, b.x, t), lerpf(log(a.y), log(b.y), t) / log(2.0))


## The room the game's ambience says you're in, or the shop (the spa and the Hayburger aren't among its rooms).
func _room(eye: Vector3) -> Object:
	var game: Node = Mods.game
	var ambience: Node = game.get_node_or_null(^"Ambience") if is_instance_valid(game) else null
	var room: Variant = ambience.get("room") if ambience != null else null
	if room is Node3D and is_instance_valid(room) and (room as Node3D).is_inside_tree(): return room
	if _shops_left <= 0.0:
		_shops_left = 2.0
		_find_shops(eye)
	for shop: Array in _shops:
		if is_instance_valid(shop[0]) and bool((shop[0] as Object).call("is_inside", eye)) and _within(shop[0], shop[1], eye): return shop[0]
	return null


## The Hayburger's is_inside() only tells which side of its front doors a point is on, however far off: the road
## behind it was "indoors". So its room's own floor and height as well (or, without them, no further from a door
## than a shop is deep).
static func _within(shop: Object, doors: Array, eye: Vector3) -> bool:
	if shop.has_method("contains"): return true   # (the spa's knows its walls)
	var building: Variant = shop.get("building")
	var report: Variant = shop.get("report")
	if building is Node3D and is_instance_valid(building) and report is Dictionary and (report as Dictionary).get("open_area") is Rect2:
		var p := (building as Node3D).to_local(eye)
		return ((report as Dictionary).open_area as Rect2).grow(0.1).has_point(Vector2(p.x, p.z)) \
			and p.y > float((report as Dictionary).get("floor_y", -INF)) - 0.3 and p.y < float((report as Dictionary).get("ceiling_y", INF)) + 0.3
	for door: Variant in doors:
		if is_instance_valid(door) and (door as Node3D).global_position.distance_squared_to(eye) < 196.0: return true
	return false


func _find_shops(eye: Vector3) -> void:
	_shops.clear()
	for door: Node in get_tree().get_nodes_in_group(&"house_doors"):
		if not (door is Node3D) or (door as Node3D).global_position.distance_squared_to(eye) > 1600.0: continue
		var owner_v: Variant = door.get("entrance")
		if not (owner_v is Object) or not is_instance_valid(owner_v) or not (owner_v as Object).has_method("is_inside"): continue
		var known := false
		for shop: Array in _shops:
			if shop[0] == owner_v:
				(shop[1] as Array).append(door)
				known = true
		if not known: _shops.append([owner_v, [door]])


func _carriage(eye: Vector3) -> Object:
	var express := get_node_or_null(^"/root/Main/FriendshipExpress")
	var trains: Variant = express.get("trains") if express != null else null
	if not (trains is Array): return null
	for train: Variant in trains:
		if train is Object and is_instance_valid(train) and (train as Object).has_method("aboard"):
			var car: Variant = (train as Object).call("aboard", eye)
			if car is Object and is_instance_valid(car): return car
	return null


## How far the land's surface is over the eye (in a tunnel).
func _ground_above(eye: Vector3) -> float:
	var terrain: Object = WorldTerrain.instance
	if terrain == null or not is_instance_valid(terrain) or not terrain.has_method("height_at"): return 0.0
	var h := float(terrain.call("height_at", eye))
	return h - eye.y if is_finite(h) else 0.0


# ------------------------------------------------------------------ doors and windows

## The ways out of the room, looked up on coming in (and every few seconds: Canterlot's rooms are furnished as
## you come near). How far each is open is read on every look.
func _find_openings(inside: Object, eye: Vector3) -> void:
	_openings.clear()
	for shop: Array in _shops:
		if shop[0] == inside:
			for door: Variant in shop[1]:
				if is_instance_valid(door): _add_door(door as Node3D)
			return
	var room := inside as Node3D
	# Canterlot's homes: a table of fittings, those to the street marked (household/room.gd).
	var fitted: Variant = room.get("occupied")
	if fitted is Node3D and is_instance_valid(fitted) and fitted.get("rows") is Dictionary and fitted.get("items") is Dictionary:
		var rows: Dictionary = fitted.get("rows")
		var items: Dictionary = fitted.get("items")
		for key: Variant in rows:
			var row: Variant = rows[key]
			if not (row is Dictionary): continue
			var action := str((row as Dictionary).get("action", ""))
			var out := action == "window" or (action == "door" and (bool((row as Dictionary).get("exterior", false)) or str(key) == str(room.get("primary"))))
			var item: Variant = items.get(key)
			if not out or not (item is Node3D) or not is_instance_valid(item): continue
			var at := (item as Node3D).global_position + Vector3.UP * float((row as Dictionary).get("height", 2.0)) * 0.5
			_openings.append([fitted, &"fitting", at, DOOR_SIZE if action == "door" else WINDOW_SIZE, key])
		return
	var front: Variant = room.call("door") if room.has_method("door") else null
	if front is Node and is_instance_valid(front):
		if (front as Node).has_method("opening_angle"): _add_door(front as Node3D)
		elif front != room:
			# A doorway with no door in it (open_doorway.gd).
			var way: Variant = room.get("doorway")
			_openings.append([front, &"always", room.to_global(way) if way is Vector3 else room.global_position, DOOR_SIZE, null])
	# Side doors: any other whose two faces are in and out of this room.
	for door: Node in get_tree().get_nodes_in_group(&"house_doors"):
		if door == front or not (door is Node3D) or not door.has_method("opening_angle"): continue
		if (door as Node3D).global_position.distance_squared_to(eye) > 900.0: continue
		var shut := _shut_pose(door as Node3D)
		var middle := _middle(door as Node3D, shut)
		var face := shut.basis.z.normalized() * 0.9
		if bool(room.call("contains", middle + face, true)) != bool(room.call("contains", middle - face, true)): _add_door(door as Node3D)
	# The cottages' casements (interiors/horseville/casement.gd).
	var house := room.get_parent()
	var bank := house.get_node_or_null(^"Casements") if house != null else null
	if bank != null:
		for latch: Node in bank.get_children():
			if not (latch is Node3D) or not (latch.get("amount") is float): continue
			var pull := latch.get_node_or_null(^"InsidePullCollision") as Node3D
			_openings.append([latch, &"casement", (pull if pull != null else latch as Node3D).global_position, WINDOW_SIZE, null])


## For the pools' mirror (reflect.gd): the doors and windows the street can be seen by from the room eye is in, open
## or shut, each as the corners of a box round it. null out of doors, and in any room whose windows aren't all known
## (only the cottages' are, from their casements).
const DOORWAY := Vector3(1.0, 1.4, 1.0)       # half the box round a door, from its middle
var _seen_ways: Variant = null
var _seen_room: Object = null
var _seen_at := 0

func ways_out(eye: Vector3) -> Variant:
	var game: Node = Mods.game
	var ambience: Node = game.get_node_or_null(^"Ambience") if is_instance_valid(game) else null
	var room: Variant = ambience.get("room") if ambience != null else null
	if not (room is Node3D) or not is_instance_valid(room) or not (room as Node3D).is_inside_tree() or not (room as Node).has_method("contains") \
			or not bool((room as Node).call("contains", eye, true)):
		_seen_room = null
		return null
	var now := Time.get_ticks_msec()
	if room != _seen_room or now >= _seen_at:
		_seen_room = room
		_seen_at = now + 3000
		_seen_ways = _look_out(room as Node3D, eye)
	return _seen_ways


func _look_out(room: Node3D, eye: Vector3) -> Variant:
	var house := room.get_parent()
	if house == null or house.get_node_or_null(^"Casements") == null: return null
	# (_find_openings' own list is the sound's.)
	var kept := _openings
	_openings = []
	_find_openings(room, eye)
	var found := _openings
	_openings = kept
	var ways: Array = []
	for o: Array in found:
		var box := AABB((o[2] as Vector3) - DOORWAY, DOORWAY * 2.0)
		var where := Transform3D.IDENTITY
		if o[1] == &"casement":
			# (Its leaves' meshes lie where they are when shut, as seen from the node that holds them all.)
			box = AABB()
			for leaf: Node in (o[0] as Node).get_children():
				var timber: Variant = leaf.get("timber")
				if timber is Mesh: box = (timber as Mesh).get_aabb() if box.size == Vector3.ZERO else box.merge((timber as Mesh).get_aabb())
			if box.size == Vector3.ZERO: return null
			box = box.grow(0.05)
			where = ((o[0] as Node).get_parent() as Node3D).global_transform
		var corners := PackedVector3Array()
		for i in 8: corners.append(where * box.get_endpoint(i))
		ways.append(corners)
	return ways


func _add_door(door: Node3D) -> void:
	_openings.append([door, &"hinged", _middle(door, _shut_pose(door)), DOOR_SIZE, null])


## (A door's node is its hinge and turns with it.)
func _shut_pose(door: Node3D) -> Transform3D:
	return door.global_transform * Transform3D(Basis(Vector3.UP, -door.rotation.y), Vector3.ZERO)


func _middle(door: Node3D, shut: Transform3D) -> Vector3:
	var handle: Variant = door.get("handle")
	return shut * (Vector3((handle as Vector3).x * 0.5, (handle as Vector3).y, 0.0) if handle is Vector3 else Vector3.ZERO)


## 0 with everything shut to 1 right by one that's wide open; several add up.
func _through_openings(eye: Vector3) -> float:
	var kept := 1.0
	for o: Array in _openings:
		var node: Variant = o[0]
		if not is_instance_valid(node) or not (node as Node).is_inside_tree(): continue
		var open := 0.0
		match o[1]:
			&"hinged":
				var most := float(node.call("open_limit")) if node.has_method("open_limit") else PI * 0.5
				open = absf(float(node.call("opening_angle"))) / maxf(most, 0.1)
			&"casement": open = float(node.get("amount"))
			&"fitting": open = 1.0 if (node.get("rows") as Dictionary).has(o[4]) and bool(node.call("active", o[4])) else 0.0
			&"always": open = 1.0
		kept *= 1.0 - _through(open, eye.distance_to(o[2]), float(o[3]))
	return 1.0 - kept


## (Ajar already lets much of it in: the square root.)
static func _through(open: float, away: float, size: float) -> float:
	if open < 0.01: return 0.0
	var far := maxf(away - 1.0, 0.0) / (WINDOW_REACH if size < DOOR_SIZE else DOOR_REACH)
	return sqrt(clampf(open, 0.0, 1.0)) * size / (1.0 + far * far)


# ------------------------------------------------------------------ trees

## 0 to 1 under a tree's crown (they have no collision but their trunks), from the game's list of them.
func _leaves(eye: Vector3) -> float:
	if _trees == null: return 0.0
	if _crowns_left <= 0.0 or eye.distance_squared_to(_crowns_at) > 36.0:
		_crowns_left = 8.0
		_crowns_at = eye
		var found: Variant = _trees.call("canopies", get_tree(), eye, 20.0)
		_crowns = found if found is Array else []
	var most := 0.0
	for crown: Dictionary in _crowns:
		var at: Vector3 = crown.position
		var r := float(crown.radius)
		if at.y + r * 0.5 < eye.y: continue   # (flying over it)
		var d := Vector2(at.x - eye.x, at.z - eye.z).length()
		most = maxf(most, 1.0 - smoothstep(r - 0.5, r + 1.0, d))
	return most
