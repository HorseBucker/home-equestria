extends Node
## Better Clouds: thunder (with lightning.gd). The game has one recording, played at about a tenth of
## full volume whatever the distance, and lets one clap sound in 8 seconds: in a busy storm most flashes had no
## thunder at all. Here each flash gets its own, from fifteen recordings in three sets by how far it is:
## - near (under about 1.3 km): the crack and the boom, with a long low roll under it;
## - middle: a clap that rolls;
## - far (over about 4 km): only a low, drawn-out rumble.
## It comes from the flash's side, arrives at the speed of sound (lightning.gd waits), is duller and quieter the
## further it has come, and muffled indoors. It follows the Ambience volume, and steps back under speech as
## the game's other ambience does.
## The recordings are all CC0 (README.md lists them). They are .bin files so the Godot editor doesn't import them.

const FOLDER := "res://mods/better_clouds/thunder/"
const SETS := {"near": 5, "mid": 5, "far": 5}
const VOICES := 6
const BUS := &"BetterCloudsThunder"
const AWAY := 60.0          # the voices sit this far out, in the flash's direction

## Louder or quieter as a whole (dB).
var gain_db := 0.0
var _streams := {}          # "near_1" -> AudioStreamOggVorbis
var _voices: Array[AudioStreamPlayer3D] = []
var _last := {}             # set -> the clip played last
var _rng := RandomNumberGenerator.new()
var _muffle: AudioEffectLowPassFilter
var _loading := -1
var _ready_streams := false
var _inside := 0.0
var _due: Array = []        # [seconds left, what to call]


func _ready() -> void:
	_rng.randomize()
	_add_bus()
	for i in VOICES:
		var v := AudioStreamPlayer3D.new()
		v.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		v.max_distance = 0.0
		v.max_db = 3.0
		v.panning_strength = 0.6
		v.bus = BUS
		add_child(v)
		_voices.append(v)
	# (Reading the files takes a moment: not on the main thread.)
	_loading = WorkerThreadPool.add_task(_load, false, "better clouds thunder")
	if Mods.has_signal("world_closed"): Mods.world_closed.connect(func(_game: Node) -> void: hush())


## Stops all thunder, sounding and still to come (leaving the world).
func hush() -> void:
	_due.clear()
	for v in _voices: v.stop()


func _exit_tree() -> void:
	if _loading >= 0: WorkerThreadPool.wait_for_task_completion(_loading)
	_loading = -1
	for v in _voices: v.stop()
	# (The bus stays, empty: taking it out would renumber the ones after it, which others may keep by number.)
	var i := AudioServer.get_bus_index(BUS)
	if i > 0:
		while AudioServer.get_bus_effect_count(i) > 0: AudioServer.remove_bus_effect(i, 0)


func _load() -> void:
	for set_name: String in SETS:
		for i in int(SETS[set_name]):
			var clip := "%s_%d" % [set_name, i + 1]
			var bytes := FileAccess.get_file_as_bytes(FOLDER + clip + ".bin")
			var stream: AudioStreamOggVorbis = AudioStreamOggVorbis.load_from_buffer(bytes) if not bytes.is_empty() else null
			if stream != null: _streams[clip] = stream


## Its own bus into the game's world ambience, for the walls' muffling.
func _add_bus() -> void:
	var i := AudioServer.get_bus_index(BUS)
	if i < 0:
		AudioServer.add_bus()
		i = AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, BUS)
	for to: String in ["WorldAmbience", "Ambience", "Master"]:
		if AudioServer.get_bus_index(to) >= 0:
			AudioServer.set_bus_send(i, to)
			break
	while AudioServer.get_bus_effect_count(i) > 0: AudioServer.remove_bus_effect(i, 0)
	_muffle = AudioEffectLowPassFilter.new()
	_muffle.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(i, _muffle)


func _process(delta: float) -> void:
	if _loading >= 0 and WorkerThreadPool.is_task_completed(_loading):
		WorkerThreadPool.wait_for_task_completion(_loading)
		_loading = -1
		_ready_streams = _streams.size() > 0
		print("[better_clouds] thunder: %d recordings" % _streams.size())
	# (No world, as on the title screen: no thunder.)
	if not is_instance_valid(Mods.game) or not Mods.game.is_inside_tree():
		if not _due.is_empty() or _voices.any(func(v: AudioStreamPlayer3D) -> bool: return v.playing): hush()
		return
	for item: Array in _due: item[0] = float(item[0]) - delta
	for item: Array in _due.filter(func(it: Array) -> bool: return float(it[0]) <= 0.0):
		_due.erase(item)
		(item[1] as Callable).call()
	if not _voices.any(func(v: AudioStreamPlayer3D) -> bool: return v.playing): return
	# Indoors (the game's own measure: 1 outside, about 0.45 by an open door, 0.12 in a closed room).
	_inside = lerpf(_inside, _indoors(), 1.0 - exp(-delta * 5.0))
	_muffle.cutoff_hz = 20000.0 * pow(0.035, _inside)   # (700 Hz through the walls)
	var i := AudioServer.get_bus_index(BUS)
	if i >= 0: AudioServer.set_bus_volume_db(i, -6.0 * _inside)


## Runs the call in so many seconds (of play: a paused game holds it).
func later(seconds: float, what: Callable) -> void:
	_due.append([seconds, what])


func _indoors() -> float:
	var game: Node = Mods.game
	var ambience: Node = game.get_node_or_null("Ambience") if is_instance_valid(game) else null
	var open: Variant = ambience.get("outdoor_gain") if ambience != null else null
	return clampf((1.0 - float(open)) / 0.88, 0.0, 1.0) if open != null else 0.0


## Thunder now, from a flash this far away (metres) toward (a direction in the world). crack: a strike to the
## ground (a flash inside the cloud never cracks). False when there are no recordings to play.
func play(distance: float, toward: Vector3, crack: bool) -> bool:
	if not _ready_streams: return false
	var cam := get_viewport().get_camera_3d()
	if cam == null: return false
	# (The sets overlap: at the edges either may come.)
	var d := distance * _rng.randf_range(0.8, 1.25)
	var set_name := "near" if crack and d < 1300.0 else ("mid" if d < 4000.0 else "far")
	var db := level(distance) - (0.0 if crack else 4.0) + _rng.randf_range(-1.5, 1.5) + gain_db
	var dir := toward.normalized()
	_voice(set_name, db, distance, cam.global_position + dir * AWAY)
	# The roll that follows a near strike, from along its whole channel.
	if set_name == "near": later(_rng.randf_range(0.7, 1.6), _voice.bind("far", db - 5.0, distance, cam.global_position + dir.rotated(Vector3.UP, _rng.randf_range(-0.8, 0.8)) * AWAY))
	return true


## The level by distance: full overhead, 4 dB less for each doubling, fading out near 15 km.
static func level(distance: float) -> float:
	return -1.0 - 4.0 * maxf(log(distance / 500.0) / log(2.0), 0.0) - 10.0 * smoothstep(9000.0, 15000.0, distance)


func _voice(set_name: String, db: float, distance: float, at: Vector3) -> void:
	var count := int(SETS[set_name])
	var i := _rng.randi_range(1, count)
	if i == int(_last.get(set_name, 0)): i = i % count + 1
	_last[set_name] = i
	var stream: AudioStream = _streams.get("%s_%d" % [set_name, i])
	if stream == null: return
	# A free voice, else the quietest one, if this is louder.
	var voice: AudioStreamPlayer3D = null
	for v in _voices:
		if not v.playing:
			voice = v
			break
		if v.volume_db < db and (voice == null or v.volume_db < voice.volume_db): voice = v
	if voice == null or not voice.is_inside_tree(): return
	voice.stream = stream
	voice.volume_db = db
	# The air takes the high notes first.
	voice.attenuation_filter_cutoff_hz = clampf(9000.0 * 1000.0 / maxf(distance, 600.0), 900.0, 15000.0)
	voice.pitch_scale = _rng.randf_range(0.93, 1.05) * lerpf(1.0, 0.92, smoothstep(2000.0, 10000.0, distance))
	voice.global_position = at
	voice.play()
