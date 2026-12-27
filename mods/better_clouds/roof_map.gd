extends Node
## How high things stand round the camera (bc_roof_map, half a metre a pixel): with Puddle reflections
## off the water shows the sky's light alone, and a pool in front of a tower mirrored the bright sky and
## the sun straight through it. With this map the ground's shader (puddles.gd, bc_behind) finds what stands
## in the way. One small picture straight down, drawn once as you've gone a way (and twice more soon after,
## for what was still loading), never every frame; its depth copied out (reflect_depth.gd). Only while water stands.

const DEPTH := preload("res://mods/better_clouds/reflect_depth.gd")
const SIZE := 256.0            # metres
const PIXELS := 512
const STEP := 32.0             # it moves on in steps of this
const OVER := 90.0             # the camera's height over the eye (under the clouds you can walk on)
const UNDER := 90.0
const AGAIN := [3.0, 17.0]     # seconds after: drawn again there, for houses still loading in

const SKIPS := 1 << 13 | 1 << 14 | 1 << 16 | 1 << 17   # grass and ponies (where the mod puts them), insides of houses, the player

var vp: SubViewport = null
var cam: Camera3D = null
var depth: CompositorEffect = null
var _at := Vector3(INF, INF, INF)
var _left := 0.0
var _drawn := 0                # times, here
var _shown := false


func tick(want: bool, eye: Camera3D, delta: float) -> void:
	if not want or RenderingServer.get_rendering_device() == null:
		if _shown: _hide()
		return
	if vp == null: _make()
	_left -= delta
	var p := eye.global_position
	var at := Vector3(roundf(p.x / STEP) * STEP, p.y, roundf(p.z / STEP) * STEP)
	var moved := at.x != _at.x or at.z != _at.z or absf(at.y - _at.y) > 20.0
	if moved: _drawn = 0
	if moved or _left <= 0.0:
		_left = AGAIN[_drawn] if _drawn < AGAIN.size() else INF
		_drawn += 1
		_at = at
		cam.cull_mask = eye.cull_mask & ~SKIPS
		cam.global_transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), at + Vector3(0, OVER, 0))
		depth.set("near", cam.near)
		depth.set("far", cam.far)
		depth.set("top", cam.global_position.y)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		_shown = false
	# (Its place told with the picture, which is drawn before the screen's in the same frame.)
	if not _shown and bool(depth.get("ready")):
		_shown = true
		RenderingServer.global_shader_parameter_set(&"bc_roof_map", depth.get("texture"))
		RenderingServer.global_shader_parameter_set(&"bc_roof_box", Vector4(_at.x - SIZE * 0.5, _at.z - SIZE * 0.5, 1.0 / SIZE, 1.0))


func _make() -> void:
	vp = SubViewport.new()
	vp.name = "BetterCloudsHalfRoofs"
	vp.size = Vector2i(PIXELS, PIXELS)
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	vp.positional_shadow_atlas_size = 0
	vp.mesh_lod_threshold = 4.0
	vp.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	vp.audio_listener_enable_3d = false
	add_child(vp)
	cam = Camera3D.new()
	cam.name = "Above"
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = SIZE
	cam.near = 0.5
	cam.far = OVER + UNDER
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	cam.environment = env
	depth = DEPTH.new()
	depth.set("from_above", true)
	var comp := Compositor.new()
	comp.compositor_effects = [depth]
	cam.compositor = comp
	vp.add_child(cam)


func _hide() -> void:
	_shown = false
	_at = Vector3(INF, INF, INF)
	RenderingServer.global_shader_parameter_set(&"bc_roof_box", Vector4.ZERO)


func free_all() -> void:
	_hide()
	RenderingServer.global_shader_parameter_set(&"bc_roof_map", null)
	if depth != null:
		cam.compositor = null
		depth.call("close")
		depth = null
	if vp != null: vp.queue_free()
	vp = null
	cam = null
