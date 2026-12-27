extends Node
## Better Clouds: the weather chart in Town Hall, a standing notice board with the next
## five days of Realistic weather on it. It is there only while Realistic weather is on: without it
## the game makes the weather up as it goes and there is nothing to post. Drawn again when the hour
## changes, and only while somepony is near enough to read it.

const DAYS := 5
## The town's name on the board, whatever the game's Names setting calls it. In two parts: the game
## (0.4.0 on) swaps the old names for its new ones in a mod's source as it loads.
const TOWN := "Pony" + "ville"
const SIZE := Vector2i(1600, 900)
const WIDTH := 2.24           # the sheet, metres
const READ := 45.0            # drawn (and shown) within this of the eye
const FONT := preload("res://world/ui/fonts/PonyvilleMedium.ttf")
const BOLD := preload("res://world/books/fonts/AtkinsonHyperlegible-Bold.ttf")
const TEXT := preload("res://world/books/fonts/AtkinsonHyperlegible-Regular.ttf")
const INK := Color(0.22, 0.17, 0.33)
const FAINT := Color(0.42, 0.37, 0.52)
const PAPER := Color(0.985, 0.955, 0.87)
## Kind -> [its name on the chart, how much it counts for the day's picture, its colour on the strip].
const KINDS := {
	"clear": ["Sunshine", 0, Color(1.0, 0.82, 0.35)], "windy": ["Windy", 2, Color(0.62, 0.83, 0.8)], "mist": ["Morning mist", 1, Color(0.8, 0.82, 0.86)],
	"partly": ["Sun and clouds", 1, Color(0.86, 0.85, 0.62)],
	"fog": ["Morning fog", 1, Color(0.72, 0.74, 0.8)], "cloudy": ["Cloudy", 2, Color(0.7, 0.73, 0.82)], "gathering": ["Cloudy", 2, Color(0.6, 0.63, 0.75)],
	"sunshower": ["Sunny showers", 4, Color(0.5, 0.72, 0.95)], "drizzle": ["Light rain", 5, Color(0.48, 0.63, 0.9)], "rain": ["Rain", 6, Color(0.32, 0.47, 0.84)],
	"downpour": ["Heavy rain", 7, Color(0.24, 0.36, 0.74)],
	"hail": ["Hail", 7, Color(0.45, 0.6, 0.8)], "snow": ["Snow", 6, Color(0.6, 0.82, 1.0)], "storm": ["Thunderstorm", 8, Color(0.4, 0.28, 0.66)],
	"blizzard": ["Blizzard", 8, Color(0.38, 0.55, 0.85)],
}
## Where it stands in the hall. The room is round: RING is its middle (metres from the hall's own center(),
## its axes; the way in is toward +z), and the wall about 5.4 m from there. The board has its back to the
## stretch of wall left of the back door, between that side's two windows and in the middle of it (the bower for
## weddings has the right-hand side from game 0.5 on), and both its posts stand as near the wall as they go:
## turn is how far round from the back that is (degrees, to the left), out how far from the middle.
const RING := Vector3(0.018, 0.0, -4.259)
var turn := 53.83
var out := 5.17

var mod: Node
var _hall: Node3D
var _board: Node3D
var _view: SubViewport
var _sheet: Control
var _drawn := ""
var _look := 0.0
var _days: Array = []
var _now := 0.0


func _process(delta: float) -> void:
	_look -= delta
	if _look > 0.0: return
	_look = 1.0
	if not bool(mod.get("realistic_weather")):
		if is_instance_valid(_board): _board.queue_free()
		_board = null
		return
	if not is_instance_valid(_hall):
		_hall = null
		for h: Node in get_tree().get_nodes_in_group("house_interiors"):
			if h is Node3D and str(h.get("home_kind")) == "town_hall": _hall = h as Node3D
		if _hall == null: return
	if not is_instance_valid(_board):
		_board = null
		_stand()
	if _board == null: return
	var cam := get_viewport().get_camera_3d()
	var near := cam != null and cam.global_position.distance_to(_board.global_position) < READ
	_board.visible = near
	if near: _refresh()


func _exit_tree() -> void:
	if is_instance_valid(_board): _board.queue_free()


## The board: a wooden frame on two legs with the sheet on its face.
func _stand() -> void:
	_drawn = ""
	var c: Variant = _hall.call("center") if _hall.has_method("center") else null
	if not c is Vector3: return
	var axes := _hall.global_basis.orthonormalized()
	var at: Vector3 = c + axes * (RING + Basis(Vector3.UP, deg_to_rad(turn)) * Vector3(0.0, 0.0, -out))
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.2, at - Vector3.UP * 3.0, 1)
	var space := _hall.get_world_3d().direct_space_state
	if space == null: return
	var hit := space.intersect_ray(q)
	if hit.is_empty(): return   # (the hall's floor is not there yet)
	at.y = hit.position.y
	_board = Node3D.new()
	_board.name = "WeatherChartBoard"
	_hall.get_parent().add_child(_board)
	_board.global_transform = Transform3D(axes * Basis(Vector3.UP, deg_to_rad(turn)), at)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.5, 0.31, 0.2)
	wood.roughness = 0.75
	var trim := StandardMaterial3D.new()
	trim.albedo_color = Color(0.93, 0.76, 0.42)
	trim.roughness = 0.5
	var h := WIDTH * float(SIZE.y) / float(SIZE.x)
	var mid := 0.7 + h * 0.5
	var add := func(size: Vector3, pos: Vector3, mat: Material, tilt := 0.0) -> void:
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = size
		m.mesh = b
		m.material_override = mat
		m.position = pos
		m.rotation.x = tilt
		_board.add_child(m)
	add.call(Vector3(WIDTH + 0.1, h + 0.1, 0.04), Vector3(0, mid, -0.03), wood)
	for side: float in [-1.0, 1.0]:
		add.call(Vector3(0.09, mid + h * 0.5 + 0.14, 0.09), Vector3(side * (WIDTH * 0.5 + 0.06), (mid + h * 0.5 + 0.14) * 0.5, -0.02), wood)
		add.call(Vector3(0.12, 0.1, 0.11), Vector3(side * (WIDTH * 0.5 + 0.055), mid + h * 0.5 + 0.18, -0.02), trim)
		# (The feet reach forward only: behind is the wall.)
		add.call(Vector3(0.1, 0.07, 0.34), Vector3(side * (WIDTH * 0.5 + 0.06), 0.035, 0.105), wood)
		add.call(Vector3(WIDTH + 0.12, 0.075, 0.07), Vector3(0, mid + side * (h * 0.5 + 0.035), -0.015), wood)
	_view = SubViewport.new()
	_view.size = SIZE
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.disable_3d = true
	_board.add_child(_view)
	_sheet = Control.new()
	_sheet.size = Vector2(SIZE)
	_sheet.draw.connect(_draw_sheet)
	_view.add_child(_sheet)
	var face := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(WIDTH, h)
	face.mesh = quad
	var paper := StandardMaterial3D.new()
	paper.albedo_texture = _view.get_texture()
	paper.roughness = 1.0
	paper.metallic_specular = 0.1
	# (The hall is dim: a little light of its own, so it can be read at night.)
	paper.emission_enabled = true
	paper.emission_texture = _view.get_texture()
	paper.emission_energy_multiplier = 0.22
	paper.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	face.material_override = paper
	face.position = Vector3(0, mid, 0.0)
	_board.add_child(face)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(WIDTH + 0.2, mid + h * 0.5 + 0.2, 0.14)
	shape.shape = box
	shape.position = Vector3(0, box.size.y * 0.5, -0.02)
	body.add_child(shape)
	_board.add_child(body)
	_drawn = ""
	print("[better_clouds] the weather chart stands in Town Hall at ", _board.global_position)


func _refresh() -> void:
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if tod == null: return
	var t: float = mod.call("_clock", tod)
	var source: Variant = mod.get("_fc")
	# (The forecast is laid out once the mod has the game's seasons.)
	if source == null or not bool(mod.call("_forecast_current")): return
	var key := "%d %s" % [floori(t * 2.0), str(source.get("_key")) + str(source.get("_frequency"))]
	if key == _drawn: return
	_drawn = key
	_now = t
	_days.clear()
	for i in DAYS: _days.append(_day(source, floori(t / 24.0) + i))
	_sheet.queue_redraw()
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE


## A day as the chart shows it: {kind, from, to, hours: 48 kinds}. The picture is the day's chief
## weather, and its hours.
func _day(source: RefCounted, d: int) -> Dictionary:
	var hours: Array = []
	for i in 48:
		var w: Dictionary = source.call("at", float(d) * 24.0 + float(i) * 0.5 + 0.25)
		hours.append(str(w.get("shown", w.kind)))
	# (A fair sky half full of cloud is no "Sunshine": the Diurnal Cycle's day of sun and cloud.)
	if str(source.call("day_type", d)) == "partly":
		for i in range(16, 40):
			if hours[i] == "clear": hours[i] = "partly"
	var chief := "clear"
	var score := 0.0
	var count := {}
	for i in 48: count[hours[i]] = int(count.get(hours[i], 0)) + 1
	for k: String in count:
		var weight := int(KINDS.get(k, ["", 0])[1])
		# (A grey hour or two on the way to something else is not the day's weather.)
		if weight <= 2 and int(count[k]) < (3 if weight == 1 else 8): continue
		if float(weight) > score:
			score = float(weight)
			chief = k
	var from := -1.0
	var to := -1.0
	if chief != "clear":
		for i in 48:
			if hours[i] != chief: continue
			if from < 0.0: from = float(i) * 0.5
			to = float(i) * 0.5 + 0.5
	return {"day": d, "kind": chief, "from": from, "to": to, "hours": hours}


static func clock(h: float) -> String:
	var m := roundi(fposmod(h, 24.0) * 2.0) * 30
	var hour := (m / 60) % 24
	var tail := "am" if hour < 12 else "pm"
	var twelve := hour % 12
	return "%d%s %s" % [12 if twelve == 0 else twelve, ":30" if m % 60 == 30 else "", tail]


func _centred(font: Font, text: String, x: float, y: float, width: float, size: int, colour: Color) -> void:
	while size > 14 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width: size -= 1
	_sheet.draw_string(font, Vector2(x, y), text, HORIZONTAL_ALIGNMENT_CENTER, width, size, colour)


func _draw_sheet() -> void:
	var w := float(SIZE.x)
	var h := float(SIZE.y)
	_sheet.draw_rect(Rect2(0, 0, w, h), PAPER)
	_sheet.draw_rect(Rect2(16, 16, w - 32, h - 32), Color(0.55, 0.42, 0.68), false, 5.0)
	_sheet.draw_rect(Rect2(27, 27, w - 54, h - 54), Color(0.93, 0.76, 0.42), false, 3.0)
	_centred(FONT, TOWN + " Weather Schedule", 60, 140, w - 120, 84, INK)
	var today := floori(_now / 24.0)
	var gap := 18.0
	var cw := (w - 110.0 - gap * float(DAYS - 1)) / float(DAYS)
	for i in _days.size():
		var d: Dictionary = _days[i]
		var x := 55.0 + float(i) * (cw + gap)
		var first := i == 0
		_sheet.draw_rect(Rect2(x, 196, cw, 640), Color(1.0, 0.985, 0.93) if first else Color(0.965, 0.93, 0.85))
		_sheet.draw_rect(Rect2(x, 196, cw, 640), Color(0.93, 0.66, 0.3) if first else Color(0.78, 0.7, 0.82), false, 5.0 if first else 2.5)
		var name := "Today" if first else ("Tomorrow" if i == 1 else "In %d days" % (int(d.day) - today))
		_centred(FONT, name, x + 6, 252, cw - 12, 44, INK)
		_icon(str(d.kind), Vector2(x + cw * 0.5, 382), cw * 0.33)
		_centred(BOLD, str(KINDS.get(d.kind, ["?"])[0]), x + 8, 545, cw - 16, 37, INK)
		if float(d.from) >= 0.0: _centred(TEXT, "%s to %s" % [clock(d.from), clock(d.to)], x + 8, 590, cw - 16, 30, INK)
		else: _centred(TEXT, "All day", x + 8, 590, cw - 16, 30, INK)
		# The day along a strip, midnight to midnight.
		var sx := x + 18.0
		var sw := cw - 36.0
		for k in 48: _sheet.draw_rect(Rect2(sx + sw * float(k) / 48.0, 640, sw / 48.0 + 1.0, 62), KINDS.get(d.hours[k], ["", 0, Color.GRAY])[2])
		for night: Array in [[0.0, 6.0], [20.0, 24.0]]: _sheet.draw_rect(Rect2(sx + sw * float(night[0]) / 24.0, 640, sw * (float(night[1]) - float(night[0])) / 24.0, 62), Color(0.12, 0.1, 0.35, 0.35))
		_sheet.draw_rect(Rect2(sx, 640, sw, 62), INK, false, 2.5)
		for tick: Array in [[6.0, "6 am"], [12.0, "noon"], [18.0, "6 pm"]]:
			var tx := sx + sw * float(tick[0]) / 24.0
			_sheet.draw_line(Vector2(tx, 702), Vector2(tx, 712), INK, 2.5)
			_sheet.draw_string(TEXT, Vector2(tx - 40, 736), tick[1], HORIZONTAL_ALIGNMENT_CENTER, 80, 21, FAINT)
		if first:
			var nx := sx + sw * fposmod(_now, 24.0) / 24.0
			_sheet.draw_line(Vector2(nx, 632), Vector2(nx, 710), Color(0.85, 0.15, 0.2), 5.0)
			_sheet.draw_colored_polygon(PackedVector2Array([Vector2(nx - 11, 620), Vector2(nx + 11, 620), Vector2(nx, 638)]), Color(0.85, 0.15, 0.2))
			_centred(TEXT, "Now: %s" % str(KINDS.get(d.hours[clampi(floori(fposmod(_now, 24.0) * 2.0), 0, 47)], ["?"])[0]), x + 8, 792, cw - 16, 27, FAINT)
		else:
			var early := "Clouds from %s" % clock(_first_grey(d)) if _first_grey(d) >= 0.0 else "Clear skies before"
			if float(d.from) > 0.0 and int(KINDS[d.kind][1]) > 2: _centred(TEXT, early, x + 8, 792, cw - 16, 25, FAINT)


## When the grey that leads to the day's weather begins, or -1.
func _first_grey(d: Dictionary) -> float:
	var i := int(float(d.from) * 2.0) - 1
	var at := -1.0
	while i >= 0 and d.hours[i] in ["cloudy", "gathering"]:
		at = float(i) * 0.5
		i -= 1
	return at


# --- The pictures ----------------------------------------------------------------------------------------

func _cloud(c: Vector2, r: float, colour: Color) -> void:
	var line := INK.lerp(colour, 0.25)
	var puffs := [[Vector2(-0.62, 0.1), 0.36], [Vector2(-0.18, -0.2), 0.48], [Vector2(0.34, -0.06), 0.42], [Vector2(0.7, 0.16), 0.3]]
	for grow: float in [5.0, 0.0]:
		var ink := line if grow > 0.0 else colour
		for p: Array in puffs: _sheet.draw_circle(c + (p[0] as Vector2) * r, float(p[1]) * r + grow, ink)
		_sheet.draw_rect(Rect2(c.x - 0.66 * r - grow * 0.4, c.y + 0.05 * r, 1.4 * r + grow * 0.8, 0.41 * r + grow), ink)


func _sun(c: Vector2, r: float) -> void:
	for i in 12:
		var a := TAU * float(i) / 12.0
		var out := r * (1.0 if i % 2 == 0 else 0.84)
		var side := Vector2(cos(a + PI * 0.5), sin(a + PI * 0.5)) * r * 0.12
		var d := Vector2(cos(a), sin(a))
		_sheet.draw_colored_polygon(PackedVector2Array([c + d * r * 0.6 + side, c + d * out, c + d * r * 0.6 - side]), Color(0.98, 0.62, 0.2))
	_sheet.draw_circle(c, r * 0.58, Color(0.98, 0.62, 0.2))
	_sheet.draw_circle(c, r * 0.52, Color(1.0, 0.84, 0.32))


func _drops(c: Vector2, r: float, n: int, colour: Color) -> void:
	for i in n:
		var p := c + Vector2((float(i) / maxf(float(n - 1), 1.0) - 0.5) * r * 1.25, r * (0.72 + 0.16 * float(i % 2)))
		_sheet.draw_line(p, p + Vector2(-r * 0.08, r * 0.26), colour, r * 0.075)


func _flakes(c: Vector2, r: float, n: int) -> void:
	for i in n:
		var p := c + Vector2((float(i) / maxf(float(n - 1), 1.0) - 0.5) * r * 1.3, r * (0.76 + 0.22 * float(i % 2)))
		for k in 3:
			var d := Vector2.RIGHT.rotated(PI * float(k) / 3.0) * r * 0.12
			_sheet.draw_line(p - d, p + d, Color(0.38, 0.6, 0.9), r * 0.045)


func _gusts(c: Vector2, r: float) -> void:
	for i in 3:
		var y := c.y + (float(i) - 1.0) * r * 0.42
		var pts := PackedVector2Array()
		for k in 25:
			var f := float(k) / 24.0
			pts.append(Vector2(c.x - r * 0.95 + f * r * (1.75 - 0.3 * float(i % 2)), y + sin(f * TAU) * r * 0.1))
		_sheet.draw_polyline(pts, Color(0.38, 0.62, 0.66), r * 0.085)


func _icon(kind: String, c: Vector2, r: float) -> void:
	match kind:
		"clear": _sun(c, r)
		"windy": _gusts(c, r)
		"partly":
			_sun(c + Vector2(r * 0.32, -r * 0.3), r * 0.8)
			_cloud(c + Vector2(-r * 0.12, r * 0.22), r * 0.85, Color(0.95, 0.96, 1.0))
		"cloudy", "gathering": _cloud(c, r, Color(0.86, 0.88, 0.94))
		"mist", "fog":
			_sun(c + Vector2(0, -r * 0.25), r * 0.75)
			for i in 3: _sheet.draw_line(c + Vector2(-r * (0.9 - 0.15 * i), r * (0.3 + 0.24 * i)), c + Vector2(r * (0.9 - 0.1 * i), r * (0.3 + 0.24 * i)), Color(0.66, 0.7, 0.8), r * 0.11)
		"sunshower":
			_sun(c + Vector2(r * 0.35, -r * 0.42), r * 0.7)
			_cloud(c + Vector2(-r * 0.1, 0), r * 0.85, Color(0.95, 0.96, 1.0))
			_drops(c, r, 3, Color(0.32, 0.55, 0.92))
		"drizzle":
			_cloud(c + Vector2(0, -r * 0.2), r, Color(0.8, 0.83, 0.9))
			_drops(c + Vector2(0, -r * 0.2), r, 3, Color(0.32, 0.55, 0.92))
		"rain":
			_cloud(c + Vector2(0, -r * 0.2), r, Color(0.66, 0.7, 0.8))
			_drops(c + Vector2(0, -r * 0.2), r, 6, Color(0.24, 0.42, 0.85))
		"downpour":
			_cloud(c + Vector2(0, -r * 0.2), r, Color(0.52, 0.56, 0.69))
			_drops(c + Vector2(0, -r * 0.26), r, 7, Color(0.2, 0.36, 0.8))
			_drops(c + Vector2(r * 0.06, r * 0.06), r * 0.9, 6, Color(0.2, 0.36, 0.8))
		"snow": _cloud(c + Vector2(0, -r * 0.2), r, Color(0.88, 0.91, 0.97)); _flakes(c + Vector2(0, -r * 0.2), r, 5)
		"blizzard": _cloud(c + Vector2(0, -r * 0.25), r, Color(0.62, 0.67, 0.8)); _flakes(c + Vector2(0, -r * 0.3), r, 7); _flakes(c + Vector2(r * 0.1, r * 0.02), r * 0.9, 5)
		"hail":
			_cloud(c + Vector2(0, -r * 0.2), r, Color(0.6, 0.65, 0.76))
			for i in 5: _sheet.draw_circle(c + Vector2((float(i) / 4.0 - 0.5) * r * 1.2, r * (0.55 + 0.18 * float(i % 2))), r * 0.085, Color(0.45, 0.62, 0.85))
		"storm":
			_cloud(c + Vector2(0, -r * 0.25), r, Color(0.48, 0.47, 0.62))
			var o := c + Vector2(0, r * 0.12)
			_sheet.draw_colored_polygon(PackedVector2Array([o + Vector2(0.02, -0.02) * r, o + Vector2(-0.26, 0.44) * r, o + Vector2(-0.03, 0.4) * r, o + Vector2(-0.16, 0.86) * r, o + Vector2(0.28, 0.26) * r, o + Vector2(0.05, 0.3) * r, o + Vector2(0.24, -0.02) * r]), Color(0.99, 0.78, 0.2))
			_drops(c + Vector2(-r * 0.02, -r * 0.25), r, 5, Color(0.24, 0.42, 0.85))
