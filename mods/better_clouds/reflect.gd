extends Node
## Puddle reflections: what stands around a pool (houses, lamps, ponies) seen
## in it. A second, small camera mirrored under the ground where you stand looks up through it (the
## ground is one-sided, so from below it isn't drawn) and the water shows its picture (puddles.gd,
## REFLECT_*). Blurry by design: under a third of the screen's size, 300 m deep, no shadows of lamps, no screen effects,
## no grass blades, no sky (the water shows the sky's reflection map there). Drawn every frame, from where the screen's
## camera is drawn (the game smooths its cameras between physics steps), so it never trails the view.
## On open land it stands where a true mirror's camera does, as far under the ground as your eye is over it: from
## there whoever stands between you and a pool isn't in the way, and is seen only in the pools that do mirror
## them. So it does on Canterlot's streets, level or climbing. Where they fall away ahead, and on anything else
## built (a porch, a wooden bridge), it stands just over the ground at your feet instead,
## or the undersides would fill its picture; but high up, flying, under it all the same. From one place to the
## other it goes little by little, never in a jump (the pools flickered as you turned). Streets and bridges
## slope, and each pool looks its reflection up for its own height, from how far off the things in the picture
## are (reflect_depth.gd). The land under it is left out of its picture, so a creek bank or
## Canterlot's land under the streets never stands in its way. Only while water stands, not in VR.
## What stands between you and a pool isn't in the pool, but the camera at your feet sees it: nothing nearer than the
## nearest ground in view is drawn (_near_ground: a railing at your chest), and further out the water
## leaves out whatever is nearer than itself (puddles.gd, bc_refl_past).
## Drawn only while something that shows it can be on the screen (_seen): decided just before each frame is
## drawn, so its picture is never late when you turn to a pool.

const DEPTH := preload("res://mods/better_clouds/reflect_depth.gd")
const SCALE := 0.28
const LOD_PIXELS := 2.0                            # (coarser, houses' shapes jumped in the pools as you walked)
const FAR := 300.0                                 # metres: beyond, the sky's reflection
const VIEWPORT_NAME := "BetterCloudsHalfReflect"   # (the lab counts "BetterCloudsHalf*" in its GPU figures)

var vp: SubViewport = null
var cam: Camera3D = null
var depth: CompositorEffect = null   # (reflect_depth.gd: how far off each thing in the picture is)
var on := false
var _src_env: Environment = null
var _env_left := 0.0
var _height := 0.0
var _deep := false
var _foot := 0.0                     # the ground (or water) straight below the camera, eased
var _foot_set := false
const OVER_FOOT := 0.1               # the camera's height over it
const NEAR := 0.6                    # nothing nearer it than this: your own legs, a pony brushing past
const NEAR_MOST := 4.0
const HIGH_FROM := 5.0               # eye this high over the ground: it starts to sink ..
const HIGH_TO := 15.0                # .. to the true mirror's place
const BUILT := 0.35                  # the ground underfoot this far over the land: something built
const LAND_TIME := 0.4               # seconds from one place to the other
const STREETS := ^"/root/Main/Zones/WorldTerrain/Cantertown"
const FALLS_FROM := 0.08             # a street of Canterlot's this much lower ahead: from the true place ..
const FALLS_TO := 0.25               # .. to the feet
var _land := 1.0                     # 1 the true mirror's place, 0 at the feet
var _on_street := false              # (_ground_at: it found one of Canterlot's streets, squares or bridges)
var _over_land := 0.0                # (_ground_at: how far over the land what it found lies)
var _height_set := false
var _grass: Node = null              # the game's ground grass (world/foliage/grass/ground_grass.gd)
var _grass_look := 0.0

## Grass blades go on this render layer (unused by the game) while the mirror is on, and the mirror leaves
## it out: under Canterlot's raised streets the land's grass stood between the mirror and the street, and
## cut across every reflection; and blades a pony's height off aren't worth their cost in a blurry picture.
## (Not 14: the ponies are on that one while it rains, main.gd PONY_LAYER, and were left out with it.)
const GRASS_BIT := 1 << 13

## What can show the picture (main.gd _puddle_tick):
var land_pools := true               # there is water enough for pools on the land
var paving: Array = []               # the wet paving, as [middle, half its size (Vector3)]
var ways_out := Callable()           # (eye) -> the doors and windows of the room it is in (the corners of each), or null
var drawing := false                 # the picture is being drawn
var low := false                     # Settings, Puddle reflections: Low
const LOW_SCALE := 0.18
const LOW_LOD_PIXELS := 6.0
const LOW_FAR := 90.0
const SPREAD := 10.0                 # metres over or under the mirror: past that the water shows none of it (REFLECT_END)
const NOWHERE := -1.0e6              # the mirror camera's height while it doesn't draw: none of the passes' that look for it


func tick(want: bool, sky_env: Environment, delta: float) -> void:
	var main_vp := get_viewport()
	var main_cam := main_vp.get_camera_3d() if main_vp != null else null
	if want and (main_cam == null or sky_env == null or main_vp.use_xr): want = false
	if not want:
		if on: _off()
		return
	if vp == null: _make()
	_env_left -= delta
	if sky_env != _src_env or _env_left <= 0.0:
		# (The game and the mod change the sky's light and fog through the day: copied twice a second.)
		_env_left = 0.5
		_src_env = sky_env
		cam.environment = _quiet_env(sky_env)
	var size := Vector2i((Vector2(main_vp.get_visible_rect().size) * (LOW_SCALE if low else SCALE)).max(Vector2(96.0, 54.0)))
	if vp.size != size: vp.size = size
	var lod := LOW_LOD_PIXELS if low else LOD_PIXELS
	if vp.mesh_lod_threshold != lod: vp.mesh_lod_threshold = lod
	if not on:
		on = true
		_height_set = false
		_foot_set = false
		drawing = false   # (_place starts it)
		RenderingServer.global_shader_parameter_set(&"bc_refl_tex", vp.get_texture())
	_grass_look -= delta
	if not is_instance_valid(_grass) and _grass_look <= 0.0 and OS.get_environment("BETTER_CLOUDS_LAB_REFLECT_GRASS") != "1":
		_grass_look = 2.0
		_grass_hide(_find_grass())


func _make() -> void:
	vp = SubViewport.new()
	vp.name = VIEWPORT_NAME
	vp.use_hdr_2d = true            # (the light as it is; the screen's own tone mapping does the rest)
	# (Alpha 0 where only sky: the sky isn't drawn here, the water shows its reflection map there, dimmed
	# under grey clouds (main.gd, sky_k). Drawn for real it looked the same and cost 1.2 ms more.)
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	vp.positional_shadow_atlas_size = 0
	vp.mesh_lod_threshold = LOD_PIXELS
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.audio_listener_enable_3d = false
	add_child(vp)
	cam = Camera3D.new()
	cam.name = "Mirror"
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF   # (placed each frame: nothing to smooth)
	if RenderingServer.get_rendering_device() != null and OS.get_environment("BETTER_CLOUDS_LAB_REFLECT_NODEPTH") != "1":
		depth = DEPTH.new()
		var comp := Compositor.new()
		comp.compositor_effects = [depth]
		cam.compositor = comp
	vp.add_child(cam)
	RenderingServer.frame_pre_draw.connect(_place)


## The sky's environment without what a small blurry picture doesn't need, its light left as it is.
func _quiet_env(src: Environment) -> Environment:
	var env := src.duplicate(false) as Environment
	env.ssr_enabled = false
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.sdfgi_enabled = false
	env.glow_enabled = false
	env.volumetric_fog_enabled = false
	env.adjustment_enabled = false
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	env.tonemap_white = 1.0
	return env


## Each frame just before drawing: the mirror under the ground ahead, and where its picture lands
## (bc_refl_vp: world to its screen; bc_refl: x on, y the mirror's height, z its camera's: the land
## leaves out what's under the mirror in that camera's picture).
func _place() -> void:
	if not on or cam == null: return
	var main_vp := get_viewport()
	var main_cam := main_vp.get_camera_3d() if main_vp != null else null
	if main_cam == null: return
	# (Where the camera is drawn this frame, between physics steps, not where the last step left it.)
	var t := main_cam.get_global_transform_interpolated()
	var p := t.origin
	var foot := _ground_at(p, p.y + 0.5)
	# (Eased, so a kerb or a step underfoot doesn't jolt it; but never left under a deck you step up on.)
	_foot = foot if not _foot_set or absf(foot - _foot) > 3.0 else maxf(lerpf(_foot, foot, 0.25), foot - OVER_FOOT * 0.5)
	var ground := foot
	var open_land := _over_land < BUILT
	var land := 1.0 if open_land else 0.0
	if land < 1.0 and _on_street:
		ground = _ground_ahead(t, false)
		land = 1.0 - smoothstep(FALLS_FROM, FALLS_TO, foot - ground)
	_land = move_toward(_land, land, get_process_delta_time() / LAND_TIME) if _foot_set else land
	_foot_set = true
	# (How far down to the true mirror's place: all the way without the depth to look things up by.)
	var sink := maxf(smoothstep(0.0, 1.0, _land), smoothstep(HIGH_FROM, HIGH_TO, p.y - _foot)) if _deep else 1.0
	var y := minf(_foot + OVER_FOOT, p.y - 0.3)
	var clip := _foot
	if sink > 0.0:
		ground = _ground_ahead(t, open_land)
		_height = ground if not _height_set or absf(ground - _height) > 3.0 else lerpf(_height, ground, 0.1)
		_height = minf(_height, p.y - 0.3)    # (always under the eye: the mirror's camera below it)
		_height_set = true
		y = lerpf(y, 2.0 * _height - p.y, sink)
		clip = lerpf(_foot, _height, sink)
	else: _height_set = false
	var mirror := (p.y + y) * 0.5
	var seen := _seen(main_cam, t, mirror)
	if seen != drawing:
		drawing = seen
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if seen else SubViewport.UPDATE_DISABLED
		# (The last picture and the place it was drawn from stay together. x stays 1: the water looks as it does.)
		if not seen: RenderingServer.global_shader_parameter_set(&"bc_refl", Vector4(1.0, mirror, NOWHERE, 1.0 if _deep else 0.0))
	if not seen: return
	p.y = y
	var f := -t.basis.z
	f.y = -f.y
	var u := t.basis.y
	u.y = -u.y
	cam.global_transform = Transform3D(Basis.looking_at(f, u), p)
	cam.fov = main_cam.fov * 1.08
	cam.keep_aspect = main_cam.keep_aspect
	cam.near = maxf(main_cam.near, _near_ground(main_cam, t, cam.global_transform)) if _deep else main_cam.near
	cam.far = minf(main_cam.far, LOW_FAR if low else FAR)
	cam.cull_mask = main_cam.cull_mask & ~GRASS_BIT
	var vp_m := cam.get_camera_projection() * Projection(cam.global_transform.affine_inverse())
	RenderingServer.global_shader_parameter_set(&"bc_refl_vp", vp_m)
	var deep := depth != null and bool(depth.get("ready"))
	if depth != null:
		depth.set("near", cam.near)
		depth.set("far", cam.far)
	if deep != _deep:
		_deep = deep
		RenderingServer.global_shader_parameter_set(&"bc_refl_depth", depth.get("texture") if deep else null)
	RenderingServer.global_shader_parameter_set(&"bc_refl", Vector4(1.0, mirror, p.y, 1.0 if deep else 0.0))
	RenderingServer.global_shader_parameter_set(&"bc_refl_clip", clip)


## Whether anything that shows the picture can be on the screen. When in doubt, yes: no while you look up over
## all the land that could hold a pool, in a house with none of its doors and windows in view, and with too little
## water for pools on the land; and in each case no wet paving in view either.
func _seen(main_cam: Camera3D, t: Transform3D, mirror: float) -> bool:
	if main_cam.projection != Camera3D.PROJECTION_PERSPECTIVE: return true
	var size := get_viewport().get_visible_rect().size
	var half := tan(deg_to_rad(main_cam.fov) * 0.5)
	var wide := size.x / maxf(size.y, 1.0)
	var span := Vector2(half, half / wide) if main_cam.keep_aspect == Camera3D.KEEP_WIDTH else Vector2(half * wide, half)
	var from := t.orthonormalized().affine_inverse()
	var ways: Variant = ways_out.call(t.origin) if ways_out.is_valid() else null
	if ways is Array:
		var any := false
		for way: PackedVector3Array in ways:
			if _box_on_screen(from * way, span):
				any = true
				break
		if not any: return false
	if land_pools:
		# (The lowest thing on the screen is in one of its corners, looking up.)
		var ahead := -t.basis.z.normalized()
		var right := t.basis.x.normalized() * span.x
		var up := t.basis.y.normalized() * span.y
		var low := 1.0
		for k: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]: low = minf(low, (ahead + right * k.x + up * k.y).normalized().y)
		if low < 0.0 or low < _land_top(t.origin, mirror): return true
	for piece: Array in paving:
		var middle: Vector3 = piece[0]
		var reach: Vector3 = piece[1]
		if absf(middle.y - mirror) < reach.y + SPREAD and _on_screen(from * middle, reach.length() + 0.5, span): return true
	return false


## How high up (the sine) the land that could show the picture reaches round the eye, and a little over: looked at
## only while you look up, again when you have moved on.
const LAND_RINGS: Array[float] = [1.5, 3.0, 5.0, 8.0, 12.0, 17.0, 24.0, 34.0, 48.0, 68.0, 96.0, 136.0, 192.0, 272.0]
const LAND_OVER := 0.06
var _land_eye := Vector3.INF
var _land_sine := 1.0

func _land_top(eye: Vector3, mirror: float) -> float:
	if eye.distance_squared_to(_land_eye) < 0.25: return _land_sine
	if WorldTerrain.instance == null: return 1.0
	_land_eye = eye
	var most := -1.0
	for i in 24:
		var way := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 24.0)
		for d: float in LAND_RINGS:
			var up := minf(float(WorldTerrain.instance.height_at(eye + way * d)), mirror + SPREAD) - eye.y
			most = maxf(most, up / sqrt(d * d + up * up))
	_land_sine = most + LAND_OVER
	return _land_sine


## Whether a ball at p (seen from the camera) can touch the screen (span: half its width and height, a metre off).
static func _on_screen(p: Vector3, r: float, span: Vector2) -> bool:
	return -p.z > -r and absf(p.x) + p.z * span.x < r * sqrt(1.0 + span.x * span.x) and absf(p.y) + p.z * span.y < r * sqrt(1.0 + span.y * span.y)


## The same for a box, by its corners: no when they are all past one side of the screen.
static func _box_on_screen(corners: PackedVector3Array, span: Vector2) -> bool:
	var past := 31
	for p: Vector3 in corners:
		var x := -p.z * span.x
		var y := -p.z * span.y
		past &= (1 if p.x > x else 0) | (2 if p.x < -x else 0) | (4 if p.y > y else 0) | (8 if p.y < -y else 0) | (16 if p.z > 0.0 else 0)
		if past == 0: return true
	return false


## How far ahead of the mirror's camera the nearest ground in view lies, short of it for a street that climbs:
## no pool is nearer, so nothing nearer can be in one. (The ground seen at the screen's lower edge.)
func _near_ground(main_cam: Camera3D, t: Transform3D, mirror: Transform3D) -> float:
	var half := tan(deg_to_rad(main_cam.fov) * 0.5)
	if main_cam.keep_aspect == Camera3D.KEEP_WIDTH:
		var size := get_viewport().get_visible_rect().size
		half *= size.y / maxf(size.x, 1.0)
	var low := -t.basis.z.normalized() - t.basis.y.normalized() * half
	if low.y > -0.02: return NEAR_MOST
	var at := t.origin + low * ((t.origin.y - _foot) / -low.y)
	return clampf((at - mirror.origin).dot(-mirror.basis.z) * 0.85, NEAR, NEAR_MOST)


## The ground's height where the pools in view are: of underfoot and 3 to 22 m ahead, leaving out water (no
## pools there), the middle one: a roof, a creek bank, a terrace's drop don't carry it off. From open land,
## the land only (land): houses' floors and porches passed through it as you turned, and the mirror jumped.
func _ground_ahead(t: Transform3D, land: bool) -> float:
	var f := -t.basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.05 else Vector3.ZERO
	var hs: Array[float] = []
	for d: float in [0.0, 3.0, 6.0, 10.0, 15.0, 22.0]:
		var g := _ground_at(t.origin + f * d, t.origin.y + 0.5)
		if not _on_water and not (land and _over_land >= BUILT): hs.append(g)
	if hs.is_empty(): return _height if _height_set else _foot
	hs.sort()
	var m := hs.size() / 2
	return hs[m] if hs.size() % 2 == 1 else (hs[m - 1] + hs[m]) * 0.5


## The ground at p: the land, or what's built over it (Canterlot's streets and squares, a few metres up;
## a bridge) or the water's surface (_on_water), found by a ray down from `top`.
var _on_water := false
const WATER_LAYER := 1 << 15     # (the game's water colliders, world/water/world_water.gd)

func _ground_at(p: Vector3, top: float) -> float:
	_on_water = false
	_over_land = 0.0
	_on_street = false
	var g := top - 2.0
	if WorldTerrain.instance != null:
		g = WorldTerrain.instance.height_at(p)
	var world := cam.get_world_3d()
	if world != null and world.direct_space_state != null:
		var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, top, p.z), Vector3(p.x, top - 40.0, p.z))
		var player: Variant = Mods.game.get("player") if is_instance_valid(Mods.game) else null
		if player is CollisionObject3D: q.exclude = [(player as CollisionObject3D).get_rid()]
		var hit := world.direct_space_state.intersect_ray(q)
		if not hit.is_empty() and (hit.position as Vector3).y > g - 0.5:
			_over_land = (hit.position as Vector3).y - g
			var streets := get_node_or_null(STREETS)
			_on_street = streets != null and hit.collider is Node and streets.is_ancestor_of(hit.collider as Node)
			g = (hit.position as Vector3).y
			_on_water = hit.collider is CollisionObject3D and ((hit.collider as CollisionObject3D).collision_layer & WATER_LAYER) != 0
	return g


## The game's ground grass node (world/terrain/world_terrain.gd adds it), or null.
func _find_grass() -> Node:
	return WorldTerrain.instance.get_node_or_null("GroundGrass") if WorldTerrain.instance != null else null


## Grass onto GRASS_BIT (its tiles, under GroundGrass/Blades*, come and go: new ones as they're added),
## or back (null).
func _grass_hide(g: Node) -> void:
	if is_instance_valid(_grass) and _grass != g:
		for c: Node in _grass.find_children("*", "GeometryInstance3D", true, false):
			if c.has_meta(&"bc_layers"):
				(c as GeometryInstance3D).layers = int(c.get_meta(&"bc_layers"))
				c.remove_meta(&"bc_layers")
	if g == null and is_inside_tree() and get_tree().node_added.is_connected(_grass_tile): get_tree().node_added.disconnect(_grass_tile)
	_grass = g
	if g == null: return
	var main_cam := get_viewport().get_camera_3d()
	if main_cam == null or (main_cam.cull_mask & GRASS_BIT) == 0:
		_grass = null    # (the screen wouldn't show them there either)
		return
	if not get_tree().node_added.is_connected(_grass_tile): get_tree().node_added.connect(_grass_tile)
	for c: Node in g.find_children("*", "GeometryInstance3D", true, false): _grass_tile(c)


func _grass_tile(c: Node) -> void:
	if c is GeometryInstance3D and not c.has_meta(&"bc_layers") and is_instance_valid(_grass) and _grass.is_ancestor_of(c):
		c.set_meta(&"bc_layers", (c as GeometryInstance3D).layers)
		(c as GeometryInstance3D).layers = GRASS_BIT


func _off() -> void:
	on = false
	drawing = false
	_grass_hide(null)
	_grass_look = 0.0
	if vp != null: vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	RenderingServer.global_shader_parameter_set(&"bc_refl", Vector4.ZERO)


func free_all() -> void:
	_off()
	if is_inside_tree() and get_tree().node_added.is_connected(_grass_tile): get_tree().node_added.disconnect(_grass_tile)
	if RenderingServer.frame_pre_draw.is_connected(_place): RenderingServer.frame_pre_draw.disconnect(_place)
	if _deep: RenderingServer.global_shader_parameter_set(&"bc_refl_depth", null)
	_deep = false
	if depth != null:
		cam.compositor = null
		depth.call("close")
		depth = null
	if vp != null: vp.queue_free()
	vp = null
	cam = null
