extends Node
## Better Clouds: the game's volumetric clouds without the stacked "pancake" lines, with fluffier,
## wispier edges and a stronger silver lining toward the sun.
##
## The sky is one ShaderMaterial built by world/sky_controller.gd (_sky_material). This mod takes
## the shader that material has, whoever made it (the game's shaders/sky.gdshader, or another mod's
## copy such as Night Sky's), swaps its volumetric cloud section for the one in clouds_code.gd, and
## gives the result a small Worley detail noise. Everything else in that shader stays as it was,
## every parameter set on the material is carried over, and the game keeps driving the sky exactly
## as before (time of day, weather, the Clouds setting). No game file is replaced. If the shader has
## no cloud section this mod recognises, it is left alone (the log says so). Switching the mod off
## puts the original shader back.
##
## The sky only shows where nothing else is drawn, so clouds with terrain behind them (seen from
## cloud height or above, or in front of a tall mountain) were hidden. An overlay (a full-screen
## quad with the same cloud code, OVERLAY_* in clouds_code.gd) draws those, each ray stopping at
## the scene's depth; it follows the sky material's settings and the sun and moon every frame.
##
## Cost: on the CPU a few material writes a frame.

const ID := "better_clouds"
const SKY_SCRIPT := "res://world/sky_controller.gd"
const SETTINGS_PAGE := "res://world/ui/settings_page.gd"
const SETTINGS_FILE := "settings.cfg"
const CODE := preload("res://mods/better_clouds/clouds_code.gd")
const OCEAN_SCRIPT := "res://world/water/ocean/world_ocean.gd"
const TERRAIN_SCRIPT := "res://world/terrain/world_terrain.gd"
const WEATHER_SCRIPT := "res://world/weather/weather.gd"
## The town's kit props (fences among them), and the kinds that get their shadows back.
const KIT_SCRIPT := "res://world/props/horseville_kit/kit_dressing.gd"
const KIT_FOLDER := "res://world/props/horseville_kit/"
const FENCE_KINDS := ["white_picket", "white_picket_post", "heart_fence", "heart_fence_post",
	"rail_fence", "rail_fence_broken", "rail_fence_post"]

var _detail: Texture3D
## sky controller -> the shader it had before.
var _swapped: Dictionary = {}
## original shader -> its patched copy (one compile per original, kept for the next world).
var _patched: Dictionary = {}
## sky controller -> its overlay (MeshInstance3D).
var _overlays: Dictionary = {}
var _overlay_shader: Shader
## sky controller -> its god-ray pass (MeshInstance3D).
var _rays: Dictionary = {}
var _rays_shader: Shader
## sky -> its night colour pass (a full-screen quad, like the overlay).
var _nights: Dictionary = {}
var _night_shader: Shader
var _land_lit_shader: Shader
var _sync_left := 0.0
## Sky material parameters the overlay copies (filled from the overlay shader's uniform list).
var _synced: Array[StringName] = []
## ocean node -> the shader its material had before.
var _ocean_swapped: Dictionary = {}
## Every sea seen (its glint is dimmed under the clouds).
var _oceans: Array[Node] = []
## original ocean shader -> its patched copy (null: this shader could not be patched).
var _ocean_patched: Dictionary = {}
## Settings > More > Better Clouds: the god rays' strength, 0 (off) to 1 (full).
var god_rays := GOD_RAYS_DEFAULT
const GOD_RAYS_DEFAULT := 0.6
## The high ice clouds, 7.5 km up (Settings: Cirrus).
var cirrus := true
## The small cloudlets: the mid-level sheet, and the rippled patches in the cirrus (Settings: Cloudlets).
var cloudlets := true
## The ring of light around the sun and moon in the high clouds' thin ice (Settings: Halos). While it is on,
## True Night Sky's own rings (its moonbow and moon dogs, its sun halo and sun dogs) stay away.
var halos := true
## Towering cloud banks (Settings: Tall clouds).
var tall_clouds := true
## How finely the clouds are worked out (Settings: Performance), each from 0 up to its full look. One switch, Performance mode, did all of it until 2026-12-25.
const CLOUD_DETAIL_FULL := 3
const CLOUD_SHADING_FULL := 2
const CLOUDS_BELOW_FULL := 2
var cloud_detail := CLOUD_DETAIL_FULL       # steps through the clouds
var cloud_shading := CLOUD_SHADING_FULL     # the light inside them
var cloud_full_size := true                 # the sky's own pass for them at half the screen's size, or a quarter
var clouds_below := CLOUDS_BELOW_FULL       # those under the horizon, from up among them
## Settings: Puddles (puddles.gd).
const PUDDLES := preload("res://mods/better_clouds/puddles.gd")
var puddles := true
var puddle_detail := true         # false: laid out without reading the land's height round them, simpler shapes
## The share of the game's own cloud steps at each cloud_detail (its graphics preset sets those: 28 on the
## highest, 18 or 12 below), and the fewest there are.
const DETAIL_STEPS: Array[float] = [0.4, 0.5, 0.72, 1.0]
const DETAIL_LEAST := 8
## From the clouds' own height there are at least this many: with fewer, their tops seen from above broke up into
## flat grey patches. They come in little by little over the last stretch up to the base (metres).
const DETAIL_LEAST_HIGH := 20
const DETAIL_CLIMB := 250.0
## What each cloud_shading gives the clouds' shader.
const SHADING := [
	{"cloud_light_samples": 2, "cloud_inside_step": 0.8, "cloud_probe_band": 0.08, "cloud_probes": 1},
	{"cloud_light_samples": 3, "cloud_inside_step": 0.7, "cloud_probe_band": 0.14, "cloud_probes": 1},
	{"cloud_light_samples": 4, "cloud_inside_step": 0.6, "cloud_probe_band": 0.2, "cloud_probes": 2},
]
## The half-size picture's share of the screen at each clouds_below.
const BELOW_SCALE: Array[float] = [0.25, 0.35, 0.5]
var _steps_ours := false
## Dusk and dawn warm toward the sun, with the Earth's shadow and a pink band the other way (Settings: Twilight).
var twilight := true
## The clouds slowly change shape as they drift: part of the Diurnal Cycle. (The lab turns it off by itself.)
var changing_clouds := true
## How fast (1: the shape's octaves drift 0.4 to 0.8 m/s through the clouds; the lab tunes it).
var change_rate := 1.0
## Seconds of wind so far, for the clouds' change of shape (the global bc_cloud_time).
var _cloud_time := 0.0
var _cloud_time_set := 0.0
## Moonlit night haze (Settings: Moonlit haze).
var moon_haze := true
## Night colours on the land (Settings: Night colors).
var night_mood := true
## Cloud shadows from the clouds themselves, on everything seen (Settings: Cloud shadows; off: the game's own).
var ground_shadows := true
## Fence shadows (Settings: Fence shadows): the game turns them off for fences (a shadow pass per
## cell for a thin prop), so a picket fence stood in full sun with nothing behind it.
var fence_shadows := true
var _fences: Array[MultiMeshInstance3D] = []
var _ui: RefCounted
## The terrain's material -> its shader before the cloud-shadow patch.
var _terrain_swapped: Dictionary = {}
var _terrain_patched: Dictionary = {}
var _terrain_written: Dictionary = {}


# --- The weather chart in Town Hall (weather_chart.gd) ---------------------------------------------
const CHART := preload("res://mods/better_clouds/weather_chart.gd")
var _chart: Node
# --- Ponies know the weather (weather_talk.gd): the recent weather and the schedule, as lore ----------
const WEATHER_TALK := preload("res://mods/better_clouds/weather_talk.gd")
var weather_talk := true
var _weather_talk: Node

func set_weather_talk(on: bool) -> void:
	weather_talk = on
	_save_settings()
	if not on and is_instance_valid(_weather_talk): _weather_talk.call("withdraw")


# --- Lightning (lightning.gd) ---------------------------------------------------------------------
const LIGHTNING := preload("res://mods/better_clouds/lightning.gd")
## (No setting: the lab turns it off to compare.)
var lightning := true
var _lightning: Node
## The lab: a held flash, "kind@metres@bearing@age;..." (lightning.gd lab()).
var lightning_lab := "":
	set(v):
		lightning_lab = v
		if _lightning != null: _lightning.call("lab", v)

func set_lightning(on: bool) -> void:
	lightning = on
	if _lightning != null: _lightning.set("enabled", on)


## The cloud base now (metres; lightning starts from it).
func lightning_cloud_base(at := Vector2.INF) -> float:
	var base := _cloud_base_now()
	return base + (_city_rise(at, base) if at.is_finite() else 0.0)

func _cloud_base_now() -> float:
	for sky: Variant in _overlays.keys():
		if not is_instance_valid(sky): continue
		var mat: Variant = (sky as Node).get("_sky_material")
		if mat is ShaderMaterial:
			var base: Variant = (mat as ShaderMaterial).get_shader_parameter("cloud_base")
			if base == null: base = RenderingServer.shader_get_parameter_default((mat as ShaderMaterial).shader.get_rid(), "cloud_base")
			if base != null: return float(base)
	return 700.0


static var _globals_added := false

func _ready() -> void:
	# After the sky controller each frame: it sets the sun's volumetric fog energy, which
	# _sun_scatter then scales.
	process_priority = 1000
	_load_settings()
	# Before any shader that reads it is compiled (the sky's, the land pass's, the sea's).
	# Once a run: switched off and on again, they are still there.
	if not _globals_added:
		_globals_added = true
		RenderingServer.global_shader_parameter_add(&"bc_cloud_time", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
		for g in FC_VIEW_GLOBALS: RenderingServer.global_shader_parameter_add(g, RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
		for g in LIGHTNING.FLASH_GLOBALS: RenderingServer.global_shader_parameter_add(g, RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
		RenderingServer.global_shader_parameter_add(&"bc_puddle", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
		RenderingServer.global_shader_parameter_add(&"bc_puddle_b", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(0.8, 0, 0.6, 0))
		RenderingServer.global_shader_parameter_add(&"bc_step_clock", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
		RenderingServer.global_shader_parameter_add(&"bc_refl", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
		RenderingServer.global_shader_parameter_add(&"bc_refl_vp", RenderingServer.GLOBAL_VAR_TYPE_MAT4, Projection())
		RenderingServer.global_shader_parameter_add(&"bc_refl_tex", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null)
		RenderingServer.global_shader_parameter_add(&"bc_refl_clip", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
		RenderingServer.global_shader_parameter_add(&"bc_refl_depth", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null)
		RenderingServer.global_shader_parameter_add(&"bc_water_map", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null)
		RenderingServer.global_shader_parameter_add(&"bc_water_box", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
		RenderingServer.global_shader_parameter_add(&"bc_roof_map", RenderingServer.GLOBAL_VAR_TYPE_SAMPLER2D, null)
		RenderingServer.global_shader_parameter_add(&"bc_pud_sun", RenderingServer.GLOBAL_VAR_TYPE_VEC3, Vector3.UP)
		RenderingServer.global_shader_parameter_add(&"bc_roof_box", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
	_add_picture()
	_chart = CHART.new()
	_chart.mod = self
	_chart.name = "WeatherChart"
	add_child(_chart)
	_weather_talk = WEATHER_TALK.new()
	_weather_talk.mod = self
	_weather_talk.name = "WeatherTalk"
	add_child(_weather_talk)
	_lightning = LIGHTNING.new()
	_lightning.mod = self
	_lightning.enabled = lightning
	add_child(_lightning)
	_detail = _make_detail()
	Mods.on_node(SKY_SCRIPT, _on_sky)
	Mods.child_entered_tree.connect(_on_mod_started)
	Mods.on_node(OCEAN_SCRIPT, _on_ocean)
	Mods.on_node(TERRAIN_SCRIPT, _on_terrain)
	Mods.on_node(WEATHER_SCRIPT, _on_weather)
	_patch_water()
	Mods.on_node(KIT_SCRIPT, _on_kit)
	_ui = preload("res://mods/better_clouds/settings_ui.gd").new(self)
	_true_sky = TRUE_SKY.new()
	_true_sky.set("mod", self)
	add_child(_true_sky)
	Mods.on_node(SETTINGS_PAGE, _ui.attach)
	Mods.on_node(SETTINGS_PAGE, _true_sky.add_page)
	# (The 0.4 nightly's F7 Settings window: with another mod extending the page its script has no
	# path, and on_node, which goes by the path, never sees it.)
	get_tree().node_added.connect(_on_node_added)
	RenderingServer.frame_pre_draw.connect(_half_frame)
	for page: Node in get_tree().root.find_children("*", "VBoxContainer", true, false): _on_node_added(page)


## The clouds in the sky are drawn a slice a frame into a picture (cloud_picture.gd says how, and when it steps
## aside), in place of the whole march in every frame. By devanon. On the desktop renderer, not in VR.
const PICTURE := preload("res://mods/better_clouds/cloud_picture.gd")
static var _pic_globals := false
var cloud_picture: Node = null    # null: this renderer has none, and the sky marches every frame
var _pic_out := false             # another mod's sky did not take it

func _add_picture() -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus": return
	# (Before the sky's shader that reads them is compiled. Once a run.)
	if not _pic_globals:
		_pic_globals = true
		for g in PICTURE.GLOBALS: RenderingServer.global_shader_parameter_add(g, RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4.ZERO)
	var made: Node = PICTURE.new()
	made.set("mod", self)
	made.name = "CloudPicture"
	if made.call("setup", _picture_code()):
		cloud_picture = made
		add_child(made)
	else: made.free()


## The picture's shader: the overlay's uniforms and the clouds' code as the sky has it, with the
## sky's globals as plain uniforms (a picture is one moment, however many frames its slices take).
func _picture_code() -> String:
	var head: String = CODE.OVERLAY_HEAD
	var lines := PackedStringArray()
	for line in head.substr(head.find("global uniform")).split("\n"):
		if not line.contains("hint_depth_texture"): lines.append(line)
	return (CODE.HALF_HEAD + "\n".join(lines) + _section() + CODE.OVERLAY_SHARED + CODE.MASK_CODE + PICTURE.PICTURE_TAIL).replace("global uniform ", "uniform ")


func _patch_picture(code: String) -> String:
	if cloud_picture == null or _pic_out: return code
	if code.count(PICTURE.MARCH_OLD) != 1 or code.count(SKY_START) != 1:
		print("[better_clouds] sky() differs here; its clouds are worked out anew every frame")
		return code
	return code.replace(PICTURE.MARCH_OLD, PICTURE.MARCH_NEW).replace(SKY_START, PICTURE.SKY_CODE + SKY_START)


## Just before each frame is drawn (_half_frame).
func _picture_frame() -> void:
	if cloud_picture == null: return
	var view := get_viewport()
	for sky: Variant in _overlays:
		if not is_instance_valid(sky) or not (sky as Node).is_inside_tree(): continue
		var paint: Variant = (sky as Node).get("_sky_material")
		if not (paint is ShaderMaterial) or not (paint as ShaderMaterial).shader in _patched.values() \
				or (paint as ShaderMaterial).get_shader_parameter(&"volume_clouds") != true: continue
		cloud_picture.call("frame", sky as Node, paint as ShaderMaterial, view, view.get_camera_3d(), _flashing())
		return
	cloud_picture.call("stop")


## A flash lights the clouds now (lightning.gd _draw): it changes from frame to frame.
func _flashing() -> bool:
	if _lightning == null: return false
	for e: Dictionary in _lightning.get("_events"):
		if float(_lightning.call("_intensity", e, float(e.age))) * float(e.strength) > 0.001: return true
	return false


## True Night Sky's switches for clouds, locked off (true_sky.gd).
const TRUE_SKY := preload("res://mods/better_clouds/true_sky.gd")
var _true_sky: Node = null
var _sky_failed := false      # the last sky's shader could not take these clouds

func _on_node_added(node: Node) -> void:
	if node is VBoxContainer and node.has_method("_show_tab") and node.has_method("_tab_index") and _ui != null:
		_ui.call("attach", node)
		_true_sky.call("add_page", node)


func _exit_tree() -> void:
	_pud_stone(false)
	_city_clouds(true)
	if cloud_picture != null: cloud_picture.call("stop")
	if _cover != null: _cover.call("release")
	if _splash != null: _splash.call("close")
	if is_instance_valid(_rain_sound): _rain_sound.call("release")
	_fine_rain_free()
	if _water != null:
		_water.call("close")
		_water = null
	if _roof_map != null:
		_roof_map.call("free_all")
		_roof_map.queue_free()
		_roof_map = null
	if _refl != null:
		_refl.call("free_all")
		_refl.queue_free()
		_refl = null
	if RenderingServer.frame_pre_draw.is_connected(_half_frame): RenderingServer.frame_pre_draw.disconnect(_half_frame)
	_mask_off()
	if _mask != null: _mask.call("close")
	_mask = null
	if get_tree().node_added.is_connected(_on_node_added): get_tree().node_added.disconnect(_on_node_added)
	if _ui != null: _ui.call("detach_all")
	if is_instance_valid(_weather_talk): _weather_talk.call("withdraw")
	if Mods.child_entered_tree.is_connected(_on_mod_started): Mods.child_entered_tree.disconnect(_on_mod_started)
	if is_instance_valid(_true_sky): _true_sky.call("release")
	for overlay: Variant in _overlays.values() + _fronts.values() + _rays.values() + _nights.values():
		if is_instance_valid(overlay): (overlay as Node).queue_free()
	_overlays.clear()
	_fronts.clear()
	_city_quads.clear()
	_rays.clear()
	_nights.clear()
	_forecast_release()
	_diurnal_restore()
	_day_hold_restore()
	for sky: Variant in _swapped.keys():
		if not is_instance_valid(sky): continue
		var mat: Variant = (sky as Node).get("_sky_material")
		if mat is ShaderMaterial and (mat as ShaderMaterial).shader in _patched.values():
			_set_shader(mat as ShaderMaterial, _swapped[sky])
	_swapped.clear()
	for ocean: Variant in _ocean_swapped.keys():
		if not is_instance_valid(ocean): continue
		var mat: Variant = (ocean as Node).get("material")
		if mat is ShaderMaterial and (mat as ShaderMaterial).shader in _ocean_patched.values():
			_set_shader(mat as ShaderMaterial, _ocean_swapped[ocean])
	_ocean_swapped.clear()
	for roofs: Variant in _roof_masks.keys():
		if is_instance_valid(roofs): (roofs as Object).set("heightfield_mask", _roof_masks[roofs])
	_roof_masks.clear()
	_ponies_back()
	_rain_free()
	for mat: Variant in _terrain_swapped.keys():
		if is_instance_valid(mat) and (mat as Object).get("shader_override") in _terrain_patched.values():
			(mat as Object).set("shader_override", _terrain_swapped[mat])
	_terrain_swapped.clear()
	_unpatch_water()
	for fence in _fences:
		if is_instance_valid(fence): fence.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fences.clear()
	for env: Variant in _scatter_base.keys():
		if is_instance_valid(env): (env as Environment).fog_sun_scatter = _scatter_base[env]
	_scatter_base.clear()
	_scatter_written.clear()
	for key: Variant in _env_base.keys():
		if is_instance_valid(key[0]): (key[0] as Environment).set(key[1], _env_base[key])
	_env_base.clear()
	_env_written.clear()
	for light: Variant in _energy_base.keys():
		if is_instance_valid(light): (light as DirectionalLight3D).light_energy = _energy_base[light]
	_energy_base.clear()
	_energy_written.clear()
	_pools_back()
	for light: Variant in _moon_disc.keys():
		if is_instance_valid(light): _moon_plain(light, false)
	for light: Variant in _blur_base.keys():
		if is_instance_valid(light): (light as DirectionalLight3D).shadow_blur = _blur_base[light]
	_blur_base.clear()
	_blur_written.clear()
	for light: Variant in _volfog_base.keys():
		if is_instance_valid(light): (light as DirectionalLight3D).light_volumetric_fog_energy = _volfog_base[light]
	_volfog_base.clear()
	_volfog_written.clear()
	for light: Variant in _spec_base.keys():
		if is_instance_valid(light): (light as DirectionalLight3D).light_specular = _spec_base[light]
	_spec_base.clear()
	_spec_written.clear()


## The fog's sun glow brightens everything seen toward the sun, whatever is in the way, so a
## mountain face in front of the sun glowed as if the sun shone through it. Most of it is the
## volumetric fog (the sun lights it up to six times over at golden hour, and its shadows only reach
## the air near you, so kilometres of air in front of a far mountain stayed sunlit), the rest the
## depth fog's sun scatter (Environment.fog_sun_scatter). The terrain is checked along a small cone of seven rays toward the sun (or the moon at night),
## one ray a frame, and the glow follows the share of them that reach the sky, eased over about a
## third of a second. Only the terrain hides the sun here, not buildings or trees.
const SCATTER_CONE := 0.03   # radians off the light's centre for the ring of rays (about 1.7 degrees)
const SCATTER_REACH := 25000.0
const SCATTER_RAYS := 7
## With the sun low the fog's glow toward it is low_sun_scatter of the game's (and its volumetric
## fog's sun light the same): at sunrise and sunset the game's glare flooded the land in front of the
## sun in orange and flattened the mountains against it into cutouts.
var low_sun_scatter := 0.55
## What is left of that with the low sun over the land, part by part (1: all): the volumetric fog's sunlight (most
## of the orange wash there) and the god rays over the land.
var wash_volume := 0.2
var wash_rays := 0.22
## And a touch of golden haze kept in the far valleys and gaps right under the sun (the land pass).
var gap_haze := 0.5
var gap_bright := 1.4
var wash_back := 0.0034
## And with it high, high_sun_scatter of the game's: laid over the sky too, it was a grey-lilac veil some
## twenty degrees out from the sun on the clearest day (player report, 2026-12-17).
var high_sun_scatter := 0.07
## Environment -> the game's own fog_sun_scatter (written back when the mod switches off).
var _scatter_base: Dictionary = {}
var _scatter_written: Dictionary = {}
var _scatter_vis := 1.0
var _scatter_clear: Array[bool] = [true, true, true, true, true, true, true]
var _scatter_ray := 0
var _scatter_ceiling := NAN
var _scatter_light_id := 0
const SCATTER_AGE := 110000        # microseconds: each of the rays as often as at 60 frames a second, at any rate (devanon)
var _scatter_at: Array[int] = [0, 0, 0, 0, 0, 0, 0]
var _scatter_log := OS.has_environment("BETTER_CLOUDS_SCATTER_LOG")
## Sun / moon -> the game's light_volumetric_fog_energy, and the value the mod last wrote (the sky
## controller sets it again as the sun moves: a value that isn't ours is the game's new one).
var _volfog_base: Dictionary = {}
var _volfog_written: Dictionary = {}


func _sun_scatter(sky: Node, cam: Camera3D, delta: float) -> void:
	var env_v: Variant = sky.get("environment")
	if not (env_v is Environment) or cam == null: return
	var env := env_v as Environment
	# The game sets it once; anything else that changes it later gives the new base.
	if not _scatter_base.has(env) or not is_equal_approx(env.fog_sun_scatter, float(_scatter_written.get(env, -1.0))):
		_scatter_base[env] = env.fog_sun_scatter
	var haze := _moon_haze(sky, env, cam.global_position.y)
	var t0 := Time.get_ticks_usec()
	# When the light changes (the sun comes up, the moon takes over) the rays seen so far were
	# toward the other one: all seven again at once, and the glow goes straight to the new share
	# (a stale ring lit the haze through the mountain the sun was still behind for a moment).
	var seen_light := _scatter_light(sky)
	var light_id := seen_light.get_instance_id() if seen_light != null else 0
	if light_id != _scatter_light_id:
		_scatter_light_id = light_id
		for i in SCATTER_RAYS:
			_scatter_clear[i] = _light_ray_clear(sky, cam.global_position, i)
			_scatter_at[i] = t0
		_scatter_vis = float(_scatter_clear.count(true)) / float(SCATTER_RAYS)
	_scatter_ray = (_scatter_ray + 1) % SCATTER_RAYS
	if t0 - _scatter_at[_scatter_ray] >= SCATTER_AGE:
		_scatter_clear[_scatter_ray] = _light_ray_clear(sky, cam.global_position, _scatter_ray)
		_scatter_at[_scatter_ray] = t0
	var target := float(_scatter_clear.count(true)) / float(SCATTER_RAYS)
	if _scatter_log and _scatter_ray == 0:
		print("[better_clouds] sun seen %.2f (%d us a ray), fog_sun_scatter %.3f" % [target, Time.get_ticks_usec() - t0, env.fog_sun_scatter])
	_scatter_vis = move_toward(_scatter_vis, target, delta * 3.0)
	# On a moonlit night the haze glows toward the moon (the fog's sun scatter takes every light; the
	# moon's is faint).
	var low := _low_sun(sky)
	var value := float(_scatter_base[env]) * _scatter_vis * (1.0 + haze_scatter * haze) * lerpf(1.0, low_sun_scatter, low)
	# (As clouds_code.gd bc_high_sun.)
	var sky_mat := sky.get("_sky_material") as ShaderMaterial
	if sky_mat != null:
		var high := smoothstep(0.6, 1.0, float(_sky_value(sky_mat, &"daylight"))) * (1.0 - smoothstep(0.0, 0.5, float(_sky_value(sky_mat, &"golden"))))
		value *= lerpf(1.0, high_sun_scatter, high)
	_scatter_written[env] = value
	if not is_equal_approx(env.fog_sun_scatter, value): env.fog_sun_scatter = value
	# The sky keeps the little glow it had from the volumetric fog: what that loses over the land is put back there.
	if sky_mat != null:
		var sun_l: Variant = sky.get("sun")
		var lost := 0.0
		if sun_l is DirectionalLight3D and (sun_l as DirectionalLight3D).is_visible_in_tree():
			lost = float(_volfog_base.get(sun_l, 0.0)) * (sun_l as DirectionalLight3D).light_energy * _scatter_vis * lerpf(1.0, low_sun_scatter, low) * (1.0 - wash_volume) * _wash_on(sky)
		_set_changed(sky_mat, "bc_air_back", snappedf(lost * wash_back, 0.0001))
	for key in ["sun", "moon"]:
		var light: Variant = sky.get(key)
		if not (light is DirectionalLight3D): continue
		var l := light as DirectionalLight3D
		if not _volfog_written.has(l) or not is_equal_approx(l.light_volumetric_fog_energy, float(_volfog_written[l])):
			_volfog_base[l] = l.light_volumetric_fog_energy
		var energy := float(_volfog_base[l]) * _scatter_vis * (lerpf(1.0, low_sun_scatter, low) * lerpf(1.0, wash_volume, _wash_on(sky)) if key == "sun" else 1.0) * (1.0 - _cam_dim)
		_volfog_written[l] = energy
		if not is_equal_approx(l.light_volumetric_fog_energy, energy): l.light_volumetric_fog_energy = energy
	_glints(sky, delta)


## The sun's (and moon's) glints on water and wet ground only while it is seen: the game's lights shone
## on every puddle and the sea from behind a mountain, a roof's shadow beyond the shadows' reach or a
## thick grey sky. Their specular light follows how much of the light is seen (the land toward it, the
## clouds over the eye, the grey of the sky). The light itself, and the sky's reflections, are as they were.
var _spec_base: Dictionary = {}
var _spec_written: Dictionary = {}
var _glint := 1.0

func _glints(sky: Node, delta: float) -> void:
	var overcast := float(sky.get("weather_overcast")) if sky.get("weather_overcast") != null else 0.0
	# A hard gate: nothing at all behind the land, under the camera's cloud or under a grey sky, and
	# (1 - overcast) of it even in the open. Changing to and from it eases over a second.
	var want := clampf(_scatter_vis, 0.0, 1.0) * (1.0 - clampf(_cam_shade_raw, 0.0, 1.0)) * (1.0 - clampf(overcast, 0.0, 1.0))
	if overcast >= 0.6 or _scatter_vis <= 0.05: want = 0.0
	_glint = move_toward(_glint, clampf(want, 0.0, 1.0), delta * 1.5)
	# The reflections' sun and moon too (bc_reflect_light; a few steps, so the reflection map isn't
	# redrawn every frame).
	var sky_mat := sky.get("_sky_material") as ShaderMaterial
	if sky_mat != null: _set_changed(sky_mat, "bc_reflect_light", snappedf(_glint, 0.05))
	for key in ["sun", "moon"]:
		var light: Variant = sky.get(key)
		if not (light is DirectionalLight3D): continue
		var l := light as DirectionalLight3D
		if not _spec_written.has(l) or not is_equal_approx(l.light_specular, float(_spec_written[l])):
			_spec_base[l] = l.light_specular
		var value := snappedf(float(_spec_base[l]) * _glint, 0.01)
		_spec_written[l] = value
		if not is_equal_approx(l.light_specular, value): l.light_specular = value


## Moonlit haze: at night the game's fog is a dark navy, so distant hills just went dark. Under a
## bright moon the air is lit: the fog's colour moves toward a cool silver-blue by the moon's
## brightness (less under cloud), the fog takes less of the dark sky's colour and more light, and
## it glows a little toward the moon (haze_scatter). Returns how strong it is now (0..1). The game's
## values are kept and put back when the mod is switched off. No GPU cost: the fog is drawn anyway.
const MOON_HAZE_COLOR := Color(0.30, 0.37, 0.50)
const MOON_FULL_ENERGY := 0.13   # the game's moon light at full moon, high up (sky_controller MOON_ENERGY)
## Under a full moon: how far the fog's colour goes toward MOON_HAZE_COLOR, how much more the haze
## glows toward the moon, how much less the fog takes the sky's own colour (aerial perspective:
## the dark night sky), and how much brighter the fog's light is. Vars, for the test lab.
var haze_color_mix := 0.8
var haze_scatter := 3.0
var haze_aerial := 0.6
var haze_energy := 2.0
## How much less of the moonlit haze covers the land from high up (the mountain city, at 800 m, and
## flying): from there the land and sea are seen out to the horizon, and in full haze they ended
## brighter than the sky, in a hard line. Only its cover: its colour tints the sky too.
var haze_high_less := 0.6

## Environment values the mod changes: [env, property] -> the game's value, and what the mod wrote
## (a different value read back means the game set a new one).
var _env_base: Dictionary = {}
var _env_written: Dictionary = {}

func _env_get_base(env: Environment, prop: StringName) -> Variant:
	var key := [env, prop]
	var now: Variant = env.get(prop)
	var written: Variant = _env_written.get(key)
	var same: bool = written != null and (is_equal_approx(float(now), float(written)) if now is float else now == written)
	if not _env_base.has(key) or not same: _env_base[key] = now
	return _env_base[key]


func _env_write(env: Environment, prop: StringName, value: Variant) -> void:
	_env_written[[env, prop]] = value
	var now: Variant = env.get(prop)
	if not (is_equal_approx(float(now), float(value)) if now is float else now == value): env.set(prop, value)


func _moon_haze(sky: Node, env: Environment, eye_y: float) -> float:
	var k := 0.0
	var moon: Variant = sky.get("moon")
	if moon_haze and moon is DirectionalLight3D and (moon as DirectionalLight3D).is_visible_in_tree():
		k = clampf(_game_energy(moon as DirectionalLight3D) / MOON_FULL_ENERGY, 0.0, 1.0)
		var overcast: Variant = sky.get("weather_overcast")
		var fog: Variant = sky.get("weather_fog")
		if overcast is float: k *= 1.0 - clampf(overcast as float, 0.0, 1.0) * 0.8
		if fog is float: k *= 1.0 - clampf(fog as float, 0.0, 1.0)
		# Only once the twilight is over: in the dusk sky it greyed the sunset colours.
		var mat: Variant = sky.get("_sky_material")
		var daylight: Variant = (mat as ShaderMaterial).get_shader_parameter("daylight") if mat is ShaderMaterial else null
		if daylight is float: k *= 1.0 - smoothstep(0.02, 0.2, daylight as float)
	var color: Color = _env_get_base(env, &"fog_light_color")
	_env_write(env, &"fog_light_color", color.lerp(MOON_HAZE_COLOR, haze_color_mix * k))
	var aerial: float = _env_get_base(env, &"fog_aerial_perspective")
	_env_write(env, &"fog_aerial_perspective", aerial * (1.0 - haze_aerial * k))
	var energy: float = _env_get_base(env, &"fog_light_energy")
	_env_write(env, &"fog_light_energy", energy * (1.0 + haze_energy * k))
	var cover: float = _env_get_base(env, &"fog_density")
	_env_write(env, &"fog_density", cover * (1.0 - haze_high_less * k * smoothstep(100.0, 500.0, eye_y)))
	return k


## Whether ray i of the cone from the eye toward the sun (or the moon, with the sun down) clears the
## terrain. Ray 0 is the light's centre, 1 to 6 a ring around it.
## The light whose glow the haze shows: the sun while it is on, else the moon.
func _scatter_light(sky: Node) -> DirectionalLight3D:
	for key in ["sun", "moon"]:
		var l: Variant = sky.get(key)
		if l is DirectionalLight3D and (l as DirectionalLight3D).is_visible_in_tree() and (l as DirectionalLight3D).light_energy > 0.0:
			return l
	return null


func _light_ray_clear(sky: Node, eye: Vector3, i: int) -> bool:
	var terrain: Object = WorldTerrain.instance
	if terrain == null or not is_instance_valid(terrain): return true
	var light := _scatter_light(sky)
	if light == null: return true
	var dir := light.global_basis.z.normalized()
	if dir.y < -0.25: return true
	# Just under the horizon its glow still rises from behind the land there: a sun about to come up
	# behind a mountain is hidden by it (this returned clear below -0.05, and the haze glowed through
	# the mountain until the sun was 3 degrees up).
	dir = Vector3(dir.x, maxf(dir.y, 0.01), dir.z).normalized()
	if i > 0:
		var side := dir.cross(Vector3.UP)
		side = side.normalized() if side.length_squared() > 1e-6 else Vector3.RIGHT
		var up := side.cross(dir).normalized()
		var a := TAU * float(i - 1) / 6.0
		dir = (dir + (side * cos(a) + up * sin(a)) * SCATTER_CONE).normalized()
	return _ray_clears_terrain(terrain, eye, dir)


## March the terrain's height along the ray, in steps that grow with distance (10 m to a few
## hundred), until it is above the highest ground.
func _ray_clears_terrain(terrain: Object, eye: Vector3, d: Vector3) -> bool:
	if is_nan(_scatter_ceiling): _scatter_ceiling = _terrain_top(terrain)
	var t := 10.0
	while t < SCATTER_REACH:
		var p := eye + d * t
		if p.y > _scatter_ceiling: return true
		var h: float = terrain.call("height_at", p)
		if is_finite(h) and h > p.y: return false
		t += maxf(10.0, t * 0.1)
	return true


## The highest ground (Terrain3D's height range), or 4 km if it can't say.
func _terrain_top(terrain: Object) -> float:
	var t3d: Variant = terrain.get("terrain")
	if t3d is Object:
		var data: Variant = (t3d as Object).get("data")
		if data is Object and (data as Object).has_method("get_height_range"):
			var range_v: Variant = (data as Object).call("get_height_range")
			if range_v is Vector2 and (range_v as Vector2).y > 0.0: return (range_v as Vector2).y + 5.0
	return 4000.0


func _on_sky(sky: Node) -> void:
	# The material is built in the controller's _ready; wait a little in case this runs first.
	for i in 10:
		if sky.get("_sky_material") is ShaderMaterial: break
		await get_tree().process_frame
		if not is_instance_valid(sky) or not is_inside_tree(): return
	var mat: Variant = sky.get("_sky_material")
	if not (mat is ShaderMaterial): return
	var material := mat as ShaderMaterial
	if not await _swap_sky_shader(sky, material): return
	sky.tree_exiting.connect(func() -> void: _swapped.erase(sky); _overlays.erase(sky); _fronts.erase(sky); _city_quads.erase(sky); _rays.erase(sky); _nights.erase(sky), CONNECT_ONE_SHOT)
	_add_overlay(sky, material)
	_add_rays(sky)
	_add_night(sky)


## Starry Night (another mod) splices its night sky into whatever shader the sky has, anchored on
## lines this mod's patch changes: patched second it found nothing and stood down, and patched first
## its night tint went over these clouds. So it goes first, and the clouds are patched into its copy:
## its stars, star band, moon and night colours stay, its cloud tint (sn_night_cloud) is left out.
## It applies as the world starts or within a second; after STARRY_WAIT it is taken that it can't
## (it can't on Night Sky's shader, whose star line it doesn't know).
const STARRY_ID := "starry_night"
const STARRY_META := &"starry_night"
const STARRY_WAIT := 2.5
const STARRY_CLOUD_LINE := "layer = sn_night_cloud(layer, dir, night, exposure);"


## The patched copy of a sky's shader; where another mod's sky does not take the clouds' picture, without it.
func _patch(original: Shader) -> Shader:
	var shader := _patch_all(original)
	if shader == null and cloud_picture != null and _sky_failed:
		_pic_out = true
		shader = _patch_all(original)
		_pic_out = false
	return shader


## Puts the patched copy of the sky material's shader on it. False when there's nothing to patch.
func _swap_sky_shader(sky: Node, material: ShaderMaterial) -> bool:
	var until := Time.get_ticks_msec() + int(STARRY_WAIT * 1000.0)
	while Mods.is_active(STARRY_ID) and Time.get_ticks_msec() < until \
			and material.shader != null and not material.shader.has_meta(STARRY_META) \
			and not material.shader in _patched.values():
		await get_tree().process_frame
		if not is_instance_valid(sky) or not is_inside_tree(): return false
	var original := material.shader
	if original == null or original in _patched.values(): return false
	var shader: Shader = _patched.get(original)
	if shader == null:
		shader = _patch(original)
		if shader == null: return false
		_patched[original] = shader
	_swapped[sky] = original
	_set_shader(material, shader)
	material.set_shader_parameter("cloud_detail", _detail)
	_clouds_extra(material)
	_high_clouds_to(material)
	material.set_shader_parameter("cloud_towers", 1.0 if tall_clouds else 0.0)
	print("[better_clouds] clouds patched into ", original.resource_path if not original.resource_path.is_empty() else "the sky shader")
	return true


## Starry Night switched on mid-game: it would find this mod's copy and stand down. Its own shader
## goes back for a moment so it can patch that, and then the clouds are patched into its copy.
func _on_mod_started(node: Node) -> void:
	if node.name != STARRY_ID: return
	for sky: Variant in _swapped.keys():
		if not is_instance_valid(sky): continue
		var mat: Variant = (sky as Node).get("_sky_material")
		if not (mat is ShaderMaterial) or not (mat as ShaderMaterial).shader in _patched.values(): continue
		_set_shader(mat as ShaderMaterial, _swapped[sky])
		_swap_sky_shader(sky as Node, mat as ShaderMaterial)


## A copy of the shader with the new cloud section, or null when its cloud code is not the shape
## this mod knows (a future game version may have changed it).
func _patch_all(original: Shader) -> Shader:
	var code := original.code.replace("\r\n", "\n")
	# (True Night Sky hands the clouds a sky colour of its own; these take theirs from the palette.)
	code = code.replace(CODE.CALL_OLD.replace("dir, col,", "dir, cloud_sky,"), CODE.CALL_OLD)
	var start := code.find(CODE.SECTION_START)
	var fn := code.find(CODE.SECTION_END)
	var call := code.find(CODE.CALL_OLD)
	if start < 0 or fn < start or call < 0:
		printerr("[better_clouds] this sky shader has no cloud layer I know; leaving the clouds as they are")
		return null
	# The end of volume_cloud_layer(): the brace that closes its body.
	var open := code.find("{", fn)
	var depth := 0
	var end := -1
	for i in range(open, code.length()):
		var c := code[i]
		if c == "{": depth += 1
		elif c == "}":
			depth -= 1
			if depth == 0: end = i + 1; break
	if end < 0: return null
	var section := _section()
	var kept := _kept_uniforms(code.substr(start, end - start), section) + _kept_functions(code.substr(start, end - start))
	code = code.substr(0, start) + section + kept + code.substr(end)
	code = code.replace(CODE.CALL_OLD, CODE.CALL_NEW)
	if code.count(SKY_START) != 1:
		printerr("[better_clouds] this sky's sky() differs; leaving the clouds as they are")
		return null
	code = code.replace(SKY_START, SKY_START + "\tvec3 bc_disc = vec3(0.0);   // Better Clouds: the sun's and moon's discs alone\n")
	if code.contains("vec3 ns_mane("): code = _patch_true_night(code)
	for pair: Array in CODE.GROUND_PATCHES:
		if code.find(pair[0]) < 0:
			print("[better_clouds] sky() differs here; clouds below the horizon keep the ground fade")
			break
	if CODE.GROUND_PATCHES.all(func(pair: Array) -> bool: return code.find(pair[0]) >= 0):
		for pair: Array in CODE.GROUND_PATCHES: code = code.replace(pair[0], pair[1])
		# (Found by itself: another mod may have put its own lines before the COLOR under it.)
		var fade := RegEx.create_from_string(CODE.GROUND_FADE).search(code, code.find(CODE.GROUND_PATCHES[0][1]))
		if fade != null and code.contains(SKY_BASE_LINE):
			code = code.substr(0, fade.get_start()) + CODE.GROUND_FADE_NEW + code.substr(fade.get_end())
		else: print("[better_clouds] sky() differs here; its ground fade stays")
	code = _patch_sky_lights(code)
	code = _patch_reflect(code)
	# The stars' fade toward the horizon (one line in the game's sky() and in the Night Sky mod's).
	# The moon hides the stars behind it, where the sky has a moon_size (the game's and Night Sky's).
	if code.count(STAR_FADE) == 1: code = code.replace(STAR_FADE, STAR_FADE_NEW + (" * bc_moon_hide(dir, moon_size)" if code.contains("uniform float moon_size") else ""))
	elif not code.contains("float ns_low("): print("[better_clouds] sky() differs here; the stars keep their own fade at the horizon")
	# The night sky's glow, under the stars (the same line in the game's sky() and the Night Sky mod's),
	# and before it the twilight's bands (from the sky's own colours, so only where sky() has them).
	if code.find(SKY_BASE_LINE) >= 0:
		var twilight := SKY_TWILIGHT_LINE if code.contains("night_horizon") and code.contains("day_horizon") else ""
		if twilight == "": print("[better_clouds] sky() differs here; the twilight keeps the sky's own colours")
		# (Not in the sky of Luna's dream, True Night Sky's: another sky, seen from the other side of the world. Its
		# evening glow lies on the air under the horizon too, or the sky would end there in an edge.)
		var glow := twilight + SKY_GLOW_LINE
		if code.contains("uniform bool ns_dream"): glow = "\tif (!ns_dream) {\n" + glow + "\t}\n"
		var evening := SKY_EVENING if code.contains("vec3 ns_evening(vec3 col, vec3 dir)") else ""
		code = code.replace(SKY_BASE_LINE, SKY_BASE_LINE + glow + (SKY_UNDER % ["bc_twilight_sky(horizon, zenith, mix(night_horizon, day_horizon, daylight), horizon, 1.0, bc_flat)" if twilight != "" else "horizon", evening]))
	else: print("[better_clouds] sky() differs here; the night sky keeps its own colour")
	# Starry Night's night tint on the clouds: these clouds have their own moonlight.
	if code.contains(STARRY_CLOUD_LINE):
		code = code.replace(STARRY_CLOUD_LINE, "// Better Clouds: Starry Night's cloud tint left out (these clouds light themselves by the moon)")
		print("[better_clouds] Starry Night's sky kept, its cloud tint left to these clouds")
	code = _patch_starry(code)
	code = _patch_picture(code)
	code = _patch_mask(code)
	if not cloud_full_size: code = _patch_size(code)
	var shader := Shader.new()
	shader.code = code
	# Another mod's marker (Starry Night's: it patches a shader only once) carries over to the copy.
	for key: StringName in original.get_meta_list(): shader.set_meta(key, original.get_meta(key))
	# A shader that fails to compile has no parameters: then the sky keeps its own shader (a clash
	# with another mod's copy, such as a uniform named like one of ours, would black out the sky).
	var names := shader.get_shader_uniform_list().map(func(u: Dictionary) -> String: return str(u.name))
	if not "cloud_solidity" in names or not "cloud_base" in names:
		printerr("[better_clouds] the patched sky shader did not compile; leaving the clouds as they are")
		_sky_failed = true
		return null
	_sky_failed = false
	return shader


## The clouds behind walls and hills are left out (CODE.MASK_*). Last of the patches: another mod's own lines on
## the clouds are left out with them.
func _patch_mask(code: String) -> String:
	if RenderingServer.get_current_rendering_method() != "forward_plus": return code
	var body := code.find("\nvoid sky()")
	var at := code.find(CODE.MASK_PASS, body)
	var open := at + CODE.MASK_PASS.length()
	var out := code.find(CODE.MASK_OUT[0], open)
	var end := code.find(CODE.MASK_OUT[1], out)
	var read := code.find(CODE.MASK_READ, end)
	if body < 0 or at < body or out < 0 or end < 0 or read < 0 or code.count(CODE.MASK_READ) != 1:
		print("[better_clouds] sky() differs here; clouds behind walls are worked out too")
		return code
	end += CODE.MASK_OUT[1].length()
	return code.substr(0, body) + CODE.MASK_CODE + code.substr(body, open - body) + CODE.MASK_MARK \
		+ code.substr(open, end - open) + "\n\t\t}" + code.substr(end).replace(CODE.MASK_READ, CODE.MASK_READ_NEW)


## The sky draws its clouds in a pass half the screen's size; Godot has one of a quarter for it too, with a quarter
## of the pixels (Settings: Cloud resolution). (cloud_pixel_angle stays: wider for it, the cloudlets grew together.)
const HALF_PASS := {"use_half_res_pass": "use_quarter_res_pass", "AT_HALF_RES_PASS": "AT_QUARTER_RES_PASS", "HALF_RES_COLOR": "QUARTER_RES_COLOR"}

func _patch_size(code: String) -> String:
	# (A sky that has a use of its own for the quarter keeps both as they are.)
	if code.contains("QUARTER_RES"): return code
	for name: String in HALF_PASS: code = code.replace(name, HALF_PASS[name])
	return code


## The mask's camera is the one the player looks through. Its effect joins what that camera (or the world) has.
## Else it goes on the world, not on the camera: Cloudsdale (world/cloudsdale/vapour.gd _wear) draws its clouds in a
## small picture only while the camera has nothing, and at full size otherwise. (With the mask on the camera the
## city took 26 ms a frame instead of 10.)
const MASK := preload("res://mods/better_clouds/cloud_mask.gd")
var hidden_clouds := 1            # (the lab: 0 all worked out, 2 all marked)
var _mask: CompositorEffect = null
var _mask_in: Compositor = null    # where it was put ..
var _mask_cam: Camera3D = null     # .. for this camera ..
var _mask_own: Compositor = null   # .. which had this one of its own then
var _mask_world: World3D = null    # (made for it here, on this world)
# (The game's recording camera, player/spectator_view.gd, draws the same sky from beside the player's eye in a view
# of its own: each would go by the other's picture.)
var _filmed := "--spectator" in OS.get_cmdline_user_args()

func _mask_tick(cam: Camera3D, mat: ShaderMaterial, over: ShaderMaterial, drawn: bool) -> void:
	var on: bool = drawn and hidden_clouds > 0 and not _filmed and cam != null and cam.projection != Camera3D.PROJECTION_ORTHOGONAL \
		and RenderingServer.get_current_rendering_method() == "forward_plus"
	if not on:
		if _mask_in != null: _mask_off()
		_set_changed(mat, "bc_mask_on", 0)
		_set_changed(over, "bc_mask_on", 0)
		return
	if _mask == null: _mask = MASK.new()
	_mask.set("clouds_in", &"half_texture" if cloud_full_size else &"quarter_texture")
	if cam != _mask_cam or cam.compositor != _mask_own or (_mask_world != null and cam.get_world_3d() != _mask_world):
		_mask_off()
		# (A camera's own compositor stands in for the world's: where another mod has either, the mask joins it.)
		var there := cam.compositor
		_mask.set("shared", false)
		if there == null:
			var world := cam.get_world_3d()
			var holder: Node = get_tree().get_first_node_in_group("_world_compositor_%d" % world.scenario.get_id()) if world != null else null
			if holder is WorldEnvironment and (holder as WorldEnvironment).compositor != null:
				there = (holder as WorldEnvironment).compositor
				_mask.set("shared", true)
			elif world != null:
				there = Compositor.new()
				RenderingServer.scenario_set_compositor(world.scenario, there.get_rid())
				_mask_world = world
				_mask.set("shared", true)
			else: return
		var effects := there.compositor_effects
		effects.append(_mask)
		there.compositor_effects = effects
		_mask_in = there
		_mask_cam = cam
		_mask_own = cam.compositor
	if _mask.get("shared"): _mask.set("eye", cam.global_position)
	if _mask.get("ready"):
		_set_changed(mat, "bc_mask", _mask.get("texture"))
		_set_changed(over, "bc_mask", _mask.get("used"))
		_set_changed(mat, "bc_mask_on", hidden_clouds)
		_set_changed(over, "bc_mask_on", hidden_clouds)


func _mask_off() -> void:
	if _mask_in != null:
		var effects := _mask_in.compositor_effects
		effects.erase(_mask)
		_mask_in.compositor_effects = effects
	if _mask_world != null:
		# (Unless the world has been given one of its own since.)
		if get_tree() == null or get_tree().get_first_node_in_group("_world_compositor_%d" % _mask_world.scenario.get_id()) == null:
			RenderingServer.scenario_set_compositor(_mask_world.scenario, RID())
		_mask_world = null
	_mask_in = null
	_mask_cam = null
	_mask_own = null


## Cloudsdale (game 0.5 on): its own clouds are this mod's (world/cloudsdale/sky.gd), or the plain solid ones it has
## without the mod. The game asks its quality table for "cloud_banks", which none of its own settings touch.
var city_soft := true
var _city_set := false             # (the plain ones are asked for here)

func set_city_soft(on: bool) -> void:
	city_soft = on
	_city_clouds(on)
	_save_settings()


func _city_clouds(soft: bool) -> void:
	var quality := get_node_or_null(^"/root/Quality")
	var asked: Variant = quality.get("diagnostic_overrides") if quality != null else null
	if not (asked is Dictionary): return
	if soft:
		if _city_set: (asked as Dictionary).erase("cloud_banks")
		_city_set = false
	elif not _city_set and not (asked as Dictionary).has("cloud_banks"):
		(asked as Dictionary)["cloud_banks"] = false
		_city_set = true


## The city is put into the world a little each frame (autoload/zone_manager.gd _advance_staging), some 780 frames of
## it: 6 seconds at 130 frames a second, 20 at 40, and until then only its distant picture shows. Slower frames get
## more turns here, so it takes no longer than that at any frame rate. (Half that, measured: a second turn in a
## frame gets more done than the first.)
const CITY_TURNS := 130.0          # a second
const CITY_BUDGET := 4000          # microseconds a frame for the extra ones, at most
var _city_due := 0.0

func _city_tick(delta: float) -> void:
	if not city_soft and not _city_set: _city_clouds(false)
	var zones := get_node_or_null(^"/root/ZoneManager")
	var staging: Variant = zones.get("_staging") if zones != null else null
	if not (staging is Dictionary) or (staging as Dictionary).is_empty(): return
	var job: Variant = (staging as Dictionary).values()[0]
	if (staging as Dictionary).keys()[0] != "cloudsdale" or not (job is Dictionary) or not (job as Dictionary).has("finished") or not zones.has_method("_advance_staging"):
		_city_due = 0.0
		return
	_city_due = minf(_city_due + delta * CITY_TURNS - 1.0, 6.0)
	var start := Time.get_ticks_usec()
	while _city_due >= 1.0 and (staging as Dictionary).has("cloudsdale") and Time.get_ticks_usec() - start < CITY_BUDGET:
		_city_due -= 1.0
		zones.call("_advance_staging")
	_city_due = maxf(_city_due, 0.0)


## Starry Night's own sky: its moonlit wash takes the moon from this mod's uniforms (in Godot's order of the
## lights it could follow the sun), and its stars stay out of the moon's dark side.
const STARRY_SKY := "vec3 sn_night_sky("
const STARRY_STARS := "\tfloat k = night * smoothstep(-0.03, 0.2, up);"

func _patch_starry(code: String) -> String:
	var at := code.find(STARRY_SKY)
	if at < 0: return code
	var end := code.find("\n}", at)
	var body := code.substr(at, end - at)
	body = body.replace("LIGHT1_ENABLED", "bc_moon_on").replace("LIGHT1_DIRECTION", "bc_moon_dir").replace("LIGHT1_ENERGY", "bc_moon_energy")
	if body.count(STARRY_STARS) == 1 and code.contains("uniform float moon_size"):
		body = body.replace(STARRY_STARS, STARRY_STARS.trim_suffix(";") + " * bc_moon_hide(dir, moon_size);")
	else: print("[better_clouds] Starry Night differs here; its stars may show in front of the moon")
	return code.substr(0, at) + body + code.substr(end)


## How far Princess Luna has swept the clouds away for a star lesson (True Night Sky), 0..1. Its sky shader fades
## the clouds in the sky by itself; this is for the ones drawn over the land, and the clouds' shadows.
func _swept() -> float:
	var luna: Node = get_tree().get_first_node_in_group("night_sky_luna_mod")
	if luna == null: return 0.0
	var clear: Variant = luna.get("_clear")
	return smoothstep(0.0, 1.0, float(clear)) if clear is float else 0.0


## The uniforms another mod declared among a sky's cloud settings, for the lines of its own that read them.
func _kept_uniforms(section: String, ours: String) -> String:
	var re := RegEx.create_from_string("(?m)^(?:global )?uniform\\s+\\w+\\s+(\\w+)[^;]*;")
	var known := {}
	for m: RegExMatch in re.search_all(ours): known[m.get_string(1)] = true
	var out := ""
	for m: RegExMatch in re.search_all(section):
		if not known.has(m.get_string(1)): out += "\n" + m.get_string()
	return out + "\n"


## The functions in a sky's cloud section that are not the game's (another mod's own): kept.
func _kept_functions(section: String) -> String:
	var out := ""
	var re := RegEx.create_from_string("(?m)^(?:float|vec[234]|void|bool|int)\\s+([A-Za-z_0-9]+)\\s*\\([^;{]*\\)\\s*\\{")
	for m: RegExMatch in re.search_all(section):
		if m.get_string(1) in CODE.GAME_FUNCTIONS: continue
		var depth := 0
		for i in range(m.get_end() - 1, section.length()):
			if section[i] == "{": depth += 1
			elif section[i] == "}":
				depth -= 1
				if depth == 0:
					out += "\n" + section.substr(m.get_start(), i + 1 - m.get_start()) + "\n"
					break
	return out


## True Night Sky (night_sky 0.4 and later): its stars, moon, light pillars, rainbow and constellations
## stay as they are. Everything to do with clouds is this mod's alone, whatever that mod's own switches
## say: its light on the clouds' rims and its iridescent clouds went with the cloud code these replace,
## and its sunbeams are left out (TRUE_RAYS). Its rings give way to this mod's halos (TRUE_RINGS), and
## the Belt of Venus is its own while that is on. The moon's dark side is darker (TRUE_MOON). Its sun and
## moon come from this mod's uniforms, not Godot's order of the lights.
const TRUE_RAYS := "if (ns_rays > 0.0 && volume_clouds) {"
## The moon's dark side: this mod's trace of light instead of a twentieth of the lit side's, with and
## without its earthshine, which is fainter too.
const TRUE_MOON := "mix(vec3(0.05), vec3(0.05) + vec3(0.018, 0.045, 0.095) *"
const TRUE_MOON_NEW := "mix(vec3(bc_moon_earthshine), vec3(bc_moon_earthshine) + 0.6 * vec3(0.018, 0.045, 0.095) *"
const TRUE_RINGS := [
	["\nuniform float ns_iri_amount", "\nuniform bool bc_other_halos = false;\nuniform float ns_iri_amount"],
	["vec3 around = ns_iri_amount > 0.0 ?", "vec3 around = ns_iri_amount > 0.0 && bc_other_halos ?"],
	["	if (ns_dogs > 0.0) {", "	if (ns_dogs > 0.0 && bc_other_halos) {"],
	["	if (ns_sun_dogs > 0.0) {", "	if (ns_sun_dogs > 0.0 && bc_other_halos) {"],
]

func _patch_true_night(code: String) -> String:
	# (From 2.1.3 on it adds up the discs' light itself.)
	var own := code.count(TRUE_DISCS[0]) == 1
	for disc: Array in ([[TRUE_DISCS[0], TRUE_DISCS_NEW[0]], [TRUE_DISCS[1], TRUE_DISCS_NEW[1]]] if own else [[TRUE_SUN_DISC, TRUE_SUN_DISC_NEW], [TRUE_MOON_DISC, TRUE_MOON_DISC_NEW]]):
		if code.count(disc[0]) == 1: code = code.replace(disc[0], disc[1])
		else: print("[better_clouds] True Night Sky differs here; a disc may show through a far cloud deck")
	# (2.0: by night the stars shone through its clouds, however thick; these hide what is behind them.)
	if code.contains("vec3 beyond = "):
		var through := RegEx.create_from_string(" \\+ beyond \\* layer\\.a[^;]*;").search(code)
		if through != null: code = code.substr(0, through.get_start()) + ";" + code.substr(through.get_end())
		else: print("[better_clouds] True Night Sky differs here; its stars may shine through the clouds")
	if code.contains(TRUE_RAYS): code = code.replace(TRUE_RAYS, "if (false) {   // Better Clouds: the sunbeams are its own")
	if code.count(TRUE_MOON) == 1: code = code.replace(TRUE_MOON, TRUE_MOON_NEW)
	else: print("[better_clouds] True Night Sky differs here; the moon's dark side stays as it was")
	if code.contains("uniform float ns_belt "): code = code.replace("\tif (on <= 0.0) return c;", "\tif (on <= 0.0 || ns_belt > 0.0) return c;")
	# Its rings round the sun and moon, only while this mod's halos are off (its pillars stay).
	for ring: Array in TRUE_RINGS:
		if code.count(ring[0]) == 1: code = code.replace(ring[0], ring[1])
		else: print("[better_clouds] True Night Sky differs here; its halo stays: ", ring[0])
	var at := code.find("\nvoid sky()")
	if at >= 0:
		var sky := code.substr(at)
		for i in 2:
			var ours: String = ["bc_sun", "bc_moon"][i]
			sky = sky.replace("LIGHT%d_ENABLED" % i, ours + "_on").replace("LIGHT%d_DIRECTION" % i, ours + "_dir").replace("LIGHT%d_COLOR" % i, ours + "_color")
		code = code.substr(0, at) + sky
	print("[better_clouds] True Night Sky's sky kept, with these clouds in it")
	return code


## The sun's disc and the moon in sky() take the mod's sun and moon (bc_sun_* / bc_moon_*), not
## LIGHT0 / LIGHT1: Godot's light order isn't fixed, and with the moon first the moon was drawn
## phased by its own direction and the sun's disc and glow sat on it. The moon's dark half takes a
## trace of earthshine instead of a twentieth of the lit side's light (with the albedo gain, it
## was grey): it is about the glow around it, as the dark limb of a real moon is. Each part is skipped (with a log line) when another shader's sky() differs.
const SKY_BASE_LINE := "\tvec3 col = mix(zenith, horizon, h);\n"
const STAR_FADE := "night * smoothstep(-0.05, 0.25, up)"
const STAR_FADE_NEW := "night * bc_star_fade(up)"
const SKY_TWILIGHT_LINE := "\tcol = bc_twilight_sky(col, zenith, mix(night_horizon, day_horizon, daylight), horizon, h, dir);   // Better Clouds: twilight\n"
const SKY_GLOW_LINE := "\tcol += bc_sky_glow(dir, daylight);   // Better Clouds: the night sky's glow\n\tif (bc_sun_on && bc_air_back > 0.0) col += bc_sun_air(dot(dir, bc_sun_dir));\n"
## The air under the horizon (CODE.GROUND_FADE_NEW): the sky's colour right at the horizon there.
const SKY_UNDER := """	vec3 bc_under = horizon;   // Better Clouds: the air over the far sea
	if (up < 0.01 && !AT_CUBEMAP_PASS) {
		vec3 bc_flat = normalize(vec3(dir.x, 0.0, dir.z) + vec3(1e-5, 0.0, 0.0));
		bc_under = %s + bc_sky_glow(bc_flat, daylight);
%s		if (bc_sun_on) bc_under += bc_sun_color * bc_sun_bell(dot(bc_flat, bc_sun_dir), sun_glow_size, daylight, golden) * sun_glow_strength * (1.0 + golden * 1.2) * smoothstep(-0.1, 0.02, bc_sun_dir.y);
	}
"""
const SKY_EVENING := "\t\tif (ns_after.x + ns_after.y + ns_after.z + ns_air.x + ns_air.y > 0.0) bc_under = ns_evening(bc_under, bc_flat);\n"
const SUN_BLOCK := "\tif (LIGHT0_ENABLED) {\n\t\tfloat sun_d = dot(dir, LIGHT0_DIRECTION);"
const MOON_BLOCK := "\tif (LIGHT1_ENABLED && night > 0.0) {"
const SUN_BELL := "float glow = pow(max(sun_d, 0.0), sun_glow_size) * sun_glow_strength;"
const SUN_BELL_NEW := "float glow = bc_sun_bell(sun_d, sun_glow_size, daylight, golden) * sun_glow_strength;\n\t\tdisk = bc_sun_disc(disk, sun_d, sun_size, daylight, golden);"
const SUN_LINE := "col += bc_sun_color * (disk * 6.0 + glow * (1.0 + golden * 2.5));"
const SUN_LINE_NEW := "bc_disc = bc_sun_light(bc_sun_color, sun_d, disk, glow, golden) - bc_sun_light(bc_sun_color, sun_d, 0.0, glow, golden);\n\t\tcol += bc_sun_light(bc_sun_color, sun_d, disk, glow, golden);"
## The discs' own light (bc_disc), for the cloud deck that hides them (CODE.CALL_NEW). True Night Sky's lines are its own.
const SKY_START := "void sky() {\n"
const TRUE_SUN_DISC := "\t\tcol += mix(LIGHT0_COLOR * 6.0, NS_LOW_SUN * 4.0, ns_red) * disk;"
const TRUE_SUN_DISC_NEW := "\t\tbc_disc = mix(LIGHT0_COLOR * 6.0, NS_LOW_SUN * 4.0, ns_red) * disk;\n\t\tcol += bc_disc;"
const TRUE_MOON_DISC := "\t\tcol += moon_color * ns_moon_tint() * (disk * moon_albedo * (dark_side + 0.95 * lit) + glow) * night;"
const TRUE_MOON_DISC_NEW := TRUE_MOON_DISC + "\n\t\tbc_disc += moon_color * ns_moon_tint() * (disk * moon_albedo * (dark_side + 0.95 * lit)) * night;"
const TRUE_DISCS := ["\t\tcol += discs;\n", "\t\tdiscs += face;\n"]
const TRUE_DISCS_NEW := ["\t\tcol += discs;\n\t\tbc_disc = discs;\n", "\t\tdiscs += face;\n\t\tbc_disc = discs;\n"]
const MOON_LINE := "\t\tcol += moon_color * (disk * moon_albedo * (0.05 + 0.95 * lit) + glow) * night;"
const MOON_LINE_NEW := """\t\t// Better Clouds: the dark half is the glow in front of it and a trace of earthshine.
\t\tcol += moon_color * (disk * moon_albedo * (bc_moon_earthshine + (1.0 - bc_moon_earthshine) * lit) + glow) * night;
\t\tbc_disc += moon_color * (disk * moon_albedo * (bc_moon_earthshine + (1.0 - bc_moon_earthshine) * lit)) * night;"""

const MOON_GLOW := "pow(max(moon_d, 0.0), 400.0)"
const MOON_GLOW_NEW := "bc_moon_halo(moon_d)"

## Round the sun's and the moon's blocks in sky() (the game's, Night Sky's and True Night Sky's, before
## or after their lights were renamed): in the reflection map their light is scaled by bc_reflect_light,
## how much of the light is seen (_glints). The reflection map has no clouds and no land in front of the
## sun: a puddle showed a sun hidden by a storm deck or a hill.
const REFLECT_BLOCKS := [
	["\tif (LIGHT0_ENABLED) {\n\t\tfloat sun_d = ", "\tif (bc_sun_on) {\n\t\tfloat sun_d = ", "\tif (sun_there) {\n\t\tfloat sun_d = "],
	["\tif (LIGHT1_ENABLED && night > 0.0) {", "\tif (bc_moon_on && night > 0.0) {", "\tif (moon_there && night > 0.0) {"],
]

func _patch_reflect(code: String) -> String:
	var body := code.find("\nvoid sky()")
	for i in REFLECT_BLOCKS.size():
		var at := -1
		for start: String in REFLECT_BLOCKS[i]:
			if code.count(start) == 1 and code.find(start) > body: at = code.find(start)
		var close := code.find("\n\t}", at) if at > body and body >= 0 else -1
		if close < 0:
			print("[better_clouds] sky() differs here; the reflections keep the %s as it is" % ["sun", "moon"][i])
			continue
		var lit := "bc_lit%d" % i
		code = code.substr(0, at) + "\tvec3 %s = col;   // Better Clouds: in reflections only as much of it as is seen\n" % lit \
			+ code.substr(at, close + 3 - at) + "\n\tif (AT_CUBEMAP_PASS) col = %s + (col - %s) * bc_reflect_light;" % [lit, lit] + code.substr(close + 3)
	return code

func _patch_sky_lights(code: String) -> String:
	# By day the sun's glow is gathered close round a crisp disc (bc_sun_bell, bc_sun_disc); the same line
	# in the game's sky() and True Night Sky's.
	if code.count(SUN_BELL) == 1: code = code.replace(SUN_BELL, SUN_BELL_NEW)
	else: print("[better_clouds] sky() differs here; the day sun's glow is drawn as it was")
	var at := code.find(SUN_BLOCK)
	var end := code.find("\n\t}", at) if at >= 0 else -1
	if at >= 0 and end > at and code.count(SUN_BLOCK) == 1:
		var block := code.substr(at, end - at)
		block = block.replace("LIGHT0_ENABLED", "bc_sun_on").replace("LIGHT0_DIRECTION", "bc_sun_dir").replace("LIGHT0_COLOR", "bc_sun_color")
		# The low sun's glow and disc (bc_sun_light: a tighter glow, a hotter core).
		if block.count(SUN_LINE) == 1: block = block.replace(SUN_LINE, SUN_LINE_NEW)
		else: print("[better_clouds] sky() differs here; the sun's glow is drawn as it was")
		code = code.substr(0, at) + block + code.substr(end)
	elif not code.contains("vec3 ns_mane("):
		print("[better_clouds] sky() differs here; its sun disc keeps Godot's light order")
	at = code.find(MOON_BLOCK)
	var line := code.find(MOON_LINE, at) if at >= 0 else -1
	if at >= 0 and line > at and code.count(MOON_BLOCK) == 1 and code.count(MOON_LINE) == 1:
		var block := code.substr(at, line + MOON_LINE.length() - at)
		block = block.replace("LIGHT1_ENABLED", "bc_moon_on").replace("LIGHT1_DIRECTION", "bc_moon_dir").replace("LIGHT0_DIRECTION", "bc_sun_dir")
		block = block.replace(MOON_LINE, MOON_LINE_NEW)
		# The glow: the sky's narrow bell read as a grey disc with an edge; the section's
		# bc_moon_halo() has the same peak and fades out over a wider skirt.
		if block.count(MOON_GLOW) == 1: block = block.replace(MOON_GLOW, MOON_GLOW_NEW)
		else: print("[better_clouds] sky() differs here; the moon's glow is drawn as it was")
		code = code.substr(0, at) + block + code.substr(line + MOON_LINE.length())
	elif not code.contains("vec3 ns_mane("):
		print("[better_clouds] sky() differs here; the moon is drawn as it was")
	return code


## The cloud code, reading the mended noise (cloud_noise_even; _even_noise) in place of the game's,
## which stays bound as it is for anything else that reads it.
func _section() -> String:
	const DECLARED := "uniform sampler3D cloud_noise : filter_linear_mipmap, repeat_enable;"
	var code: String = CODE.SECTION
	if code.count(DECLARED) != 1: return code
	return code.replace("texture(cloud_noise,", "texture(cloud_noise_even,").replace(DECLARED, DECLARED + "\nuniform sampler3D cloud_noise_even : filter_linear_mipmap, repeat_enable;")


## The game's cloud noise has a straight seam through its middle on all three axes (Godot's
## NoiseTexture3D joins its halves over 6 of its 64 cells): a cloud that met one was cut off flat,
## with a wall or a ruled edge. noise.bin is the same noise with the seams eased over a wide band,
## and the same elsewhere, so the clouds stay where they were. Only used while the game's noise is
## still the one it was made from (_even_noise: a spread of cells well away from the seams).
const NOISE_FILE := "res://mods/better_clouds/noise.bin"
var _even_for: Variant = null
var _even: Variant = null

func _even_noise(game: Variant) -> Variant:
	if game == _even_for and _even != null: return _even
	if not (game is Texture3D) or not _noise_ready(game): return game
	_even_for = game
	_even = game
	var bytes := FileAccess.get_file_as_bytes(NOISE_FILE)
	if _noise_size != Vector3i(64, 64, 64) or bytes.size() != 64 * 64 * 64:
		print("[better_clouds] the cloud noise stays as it is (%s cells, %d bytes)" % [_noise_size, bytes.size()])
		return game
	var off := 0
	var n := 0
	for z in range(0, 20, 3):
		for y in range(0, 20, 3):
			for x in range(0, 20, 3):
				var at := (z * 64 + y) * 64 + x
				off += absi(int(bytes[at]) - int(_noise_data[at]))
				n += 1
	if float(off) / float(n) > 3.0:
		print("[better_clouds] the game's cloud noise is not the one expected (%.1f apart); using it as it is" % (float(off) / float(n)))
		return game
	var images: Array[Image] = []
	for z in 64: images.append(Image.create_from_data(64, 64, false, Image.FORMAT_L8, bytes.slice(z * 4096, (z + 1) * 4096)))
	var tex := ImageTexture3D.new()
	if tex.create(Image.FORMAT_L8, 64, 64, 64, false, images) == OK:
		_even = tex
		print("[better_clouds] the cloud noise's seams are mended")
	return _even


## What the sky's clouds take from the mod besides their light: the mended noise, the short steps
## from their own height, and the higher bases over the mountain city.
var level_step := 2.2
var deck_soft := 0.7
var gap_glow := 0.5
var horizon_fade := 1.0
var disc_cover := 1.0
var deck_gap := 0.35
var deck_macro := 1.0
var sun_sweep := 1.0
var low_warm := 1.0
## The city: how high the cloud bases sit over it at least, and how far out that holds. (The
## place from the game's own map of the world.)
var city_clouds := 1150.0
var city_reach := 900.0
var _city_at: Variant = null

func _city() -> Vector4:
	if _city_at == null:
		_city_at = WorldLayout.center("cantertown")
		# From game 0.5 on Cloudsdale stands in the sky 1.4 km from it: one round clearing takes in both.
		var aloft := WorldLayout.center("cloudsdale")
		var hill := _city_at as Vector3
		if ResourceLoader.exists("res://world/cloudsdale/sky.gd") and hill.is_finite() and aloft.is_finite() and Vector2(hill.x - aloft.x, hill.z - aloft.z).length() < 2000.0:
			_city_at = (hill + aloft) * 0.5
			city_reach = 750.0
	if not (_city_at as Vector3).is_finite(): return Vector4.ZERO
	return Vector4((_city_at as Vector3).x, (_city_at as Vector3).z, city_clouds, city_reach)

func _clouds_extra(mat: ShaderMaterial) -> void:
	var noise: Variant = _even_noise(mat.get_shader_parameter("cloud_noise"))
	if noise != null: _set_changed(mat, "cloud_noise_even", noise)
	_set_changed(mat, "cloud_level_step", level_step)
	# (At every height. Only from the base up, the sky changed at one height, the very one Canterlot's streets
	# lie at while the day's base drifts past them: short-sighted, tiled clouds just under it, player report
	# 2026-12-18. From the ground it costs nothing that can be measured.)
	_set_changed(mat, "cloud_level_under", 1.0e6)
	# The light inside them, and thin wisps between two steps (looked for at one or two places).
	for name: String in SHADING[cloud_shading]: _set_changed(mat, name, SHADING[cloud_shading][name])
	# A cloudy deck: rounder shading underneath, lit rims round its openings, a far end that melts away.
	_set_changed(mat, "cloud_deck_soft", deck_soft)
	_set_changed(mat, "cloud_gap_glow", gap_glow)
	_set_changed(mat, "cloud_horizon_fade", horizon_fade)
	# The far end still hides the sun's disc, and isn't even all round; broad heavy and thin stretches.
	_set_changed(mat, "cloud_disc_cover", disc_cover)
	_set_changed(mat, "cloud_deck_gap", deck_gap)
	_set_changed(mat, "cloud_deck_macro", deck_macro)
	# The low clouds' own low sun (redder, gone sooner).
	_set_changed(mat, "cloud_low_warm", low_warm if twilight else 0.0)
	_set_changed(mat, "cloud_city", _city())


## Where the clouds come among the see-through things: after the scene's own (0 to 15), before every word and sign
## drawn over it (the game's from 40 on, a pony's words over her head at 70: at 127 the clouds lay over those).
const DRAWN := 30
const DRAWN_BOLT := DRAWN - 1       # (lightning.gd; the land's clouds go over it)
const DRAWN_RAYS := DRAWN + 1
const DRAWN_APART := 1.0e5          # (metres, for the order among those of DRAWN)

## Cloudsdale's own clouds (children of the sky with the overlay's mesh, or this mod's code in a box: the city from
## afar; they ask for 121 to 126, in their order) go over the ones this mod draws over the land. Those lie in front of mountains, most often far
## behind the city, and they showed through it. What lies before the city, seen from outside, is drawn over it by
## a second quad (clouds_code.gd OVERLAY_TAIL bc_part).
var _fronts: Dictionary = {}
var _city_quads: Dictionary = {}    # sky -> its quads
var _city_count := -1
const CITY_FROM := 120
const CITY_FROM_AT := Vector3(-345.0, 88.0, -264.0)   # its clouds' box, from the city's place in the game's map
const CITY_TO_AT := Vector3(330.0, 460.0, 196.0)

func _city_order(sky: Node, overlay: MeshInstance3D, cam: Camera3D, full: bool) -> void:
	if full or sky.get_child_count() != _city_count:
		_city_count = sky.get_child_count()
		var quads: Array[MeshInstance3D] = []
		for n: Node in sky.get_children():
			var quad := n as MeshInstance3D
			if quad == null or quad == overlay or quad == _fronts.get(sky): continue
			var mat := quad.material_override as ShaderMaterial
			if mat == null or (quad.mesh != overlay.mesh and not _of_the_city(mat.shader)): continue
			if mat.render_priority > CITY_FROM and mat.render_priority < Material.RENDER_PRIORITY_MAX:
				quad.sorting_offset += float(mat.render_priority - CITY_FROM) * 100.0
				mat.render_priority = DRAWN
				quad.set_meta(&"better_clouds_order", true)
			if quad.has_meta(&"better_clouds_order"): quads.append(quad)
		_city_quads[sky] = quads
	var out := false
	if cam != null and overlay.visible:
		for quad: Variant in _city_quads.get(sky, []):
			if not is_instance_valid(quad) or not (quad as MeshInstance3D).visible: continue
			var at := WorldLayout.center("cloudsdale")
			if not at.is_finite(): break
			out = not AABB(at + CITY_FROM_AT, CITY_TO_AT - CITY_FROM_AT).grow(5.0).has_point(cam.global_position)
			_set_changed(overlay.material_override as ShaderMaterial, "bc_city_from", at + CITY_FROM_AT)
			_set_changed(overlay.material_override as ShaderMaterial, "bc_city_to", at + CITY_TO_AT)
			break
	_set_changed(overlay.material_override as ShaderMaterial, "bc_city_out", out)
	var front: Variant = _fronts.get(sky)
	if is_instance_valid(front): (front as MeshInstance3D).visible = out


var _city_shaders: Dictionary = {}  # shader's id -> is it one of the city's

func _of_the_city(shader: Shader) -> bool:
	if shader == null: return false
	var id := shader.get_instance_id()
	if not _city_shaders.has(id): _city_shaders[id] = shader.code.contains("uniform vec3 city_anchor")
	return _city_shaders[id]


func _add_overlay(sky: Node, _sky_material: ShaderMaterial) -> void:
	if _overlay_shader == null:
		_overlay_shader = Shader.new()
		_overlay_shader.code = CODE.OVERLAY_HEAD + _section() + CODE.OVERLAY_SHARED + CODE.MASK_CODE + CODE.OVERLAY_TAIL
		for u: Dictionary in _overlay_shader.get_shader_uniform_list():
			var name := StringName(u.name)
			if not String(name).begins_with("bc_"): _synced.append(name)
	var mat := ShaderMaterial.new()
	mat.shader = _overlay_shader
	mat.render_priority = DRAWN
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var overlay := MeshInstance3D.new()
	overlay.name = "BetterCloudsOverlay"
	overlay.mesh = quad
	overlay.material_override = mat
	overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	overlay.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	# The vertex shader puts it on the whole screen: never cull it.
	overlay.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	overlay.extra_cull_margin = 16384.0
	overlay.visible = false
	overlay.sorting_offset = -DRAWN_APART
	sky.add_child(overlay)
	_overlays[sky] = overlay
	var front := overlay.duplicate(0) as MeshInstance3D
	front.name = "BetterCloudsFront"
	front.sorting_offset = DRAWN_APART
	front.set_instance_shader_parameter(&"bc_part", 1)
	sky.add_child(front)
	_fronts[sky] = front
	_add_half(overlay)


## The clouds under the horizon at half size (clouds_code.gd HALF_HEAD), for the overlay to show.
## Only from the clouds' base up: below it the overlay marches as it always did. In VR one picture, wide enough for
## both eyes, as the mask found their lenses (cloud_mask.gd): it is read by direction, and what lies between the
## eyes is nothing to a cloud. (The lab turns it off to compare.)
var half_clouds := true
var half_scale := BELOW_SCALE[CLOUDS_BELOW_FULL]
const HALF_MARGIN := 1.06   # wider than the view, so a turn of the head stays inside it
var _half_shader: Shader
var _half_names: Array[StringName] = []
var _half: SubViewport
var _half_row: Array = []         # what its material has
var _half_mat: ShaderMaterial
var _half_for: MeshInstance3D

func _add_half(overlay: MeshInstance3D) -> void:
	if RenderingServer.get_current_rendering_method() == "gl_compatibility": return
	if _half_shader == null:
		_half_shader = Shader.new()
		# The overlay's own uniforms (all but its render mode and the depth picture).
		var head: String = CODE.OVERLAY_HEAD
		head = head.substr(head.find("global uniform"))
		var lines := PackedStringArray()
		for line in head.split("\n"):
			if not line.contains("hint_depth_texture"): lines.append(line)
		_half_shader.code = CODE.HALF_HEAD + "\n".join(lines) + _section() + CODE.OVERLAY_SHARED + CODE.HALF_TAIL
		for u: Dictionary in _half_shader.get_shader_uniform_list():
			if not String(u.name).begins_with("bc_half"): _half_names.append(StringName(u.name))
	if is_instance_valid(_half): _half.queue_free()
	_half = SubViewport.new()
	_half.name = "BetterCloudsHalf"
	_half.disable_3d = true
	_half.use_hdr_2d = true
	_half.transparent_bg = true
	_half.gui_disable_input = true
	_half.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_half_mat = ShaderMaterial.new()
	_half_row = []
	_half_mat.shader = _half_shader
	var rect := ColorRect.new()
	rect.material = _half_mat
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_half.add_child(rect)
	overlay.add_child(_half)
	_half_for = overlay
	(overlay.material_override as ShaderMaterial).set_shader_parameter("bc_half", _half.get_texture())


## Just before each frame is drawn (the camera has moved by then).
func _half_frame() -> void:
	_picture_frame()
	# (Where the eye is drawn from: it may have gone metres since _process, in fast flight.)
	if _mask_in != null and is_instance_valid(_mask_cam) and _mask_cam.is_inside_tree(): _mask.set("eye", _mask_cam.get_global_transform_interpolated().origin)
	if not is_instance_valid(_half) or not is_instance_valid(_half_for): return
	var mat := _half_for.material_override as ShaderMaterial
	var view := get_viewport()
	var cam := view.get_camera_3d()
	var base: Variant = mat.get_shader_parameter("cloud_base")
	var eyes: Vector4 = _mask.get("wide") if view.use_xr and _mask != null and _mask_in != null else Vector4.ZERO
	var on := half_clouds and _half_for.is_visible_in_tree() and cam != null and cam.projection == Camera3D.PROJECTION_PERSPECTIVE and (not view.use_xr or eyes.x > 0.0) \
		and cam.global_position.y >= (float(base) if base != null else 700.0)
	# (Shown from its second frame on: the first has yet to be drawn.)
	_set_changed(mat, "bc_half_on", on and _half.render_target_update_mode == SubViewport.UPDATE_ALWAYS)
	var mode := SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	if _half.render_target_update_mode != mode: _half.render_target_update_mode = mode
	if not on:
		_half_row = []
		return
	var full := Vector2(eyes.z, eyes.w) if view.use_xr else (view.get_visible_rect().size if view is SubViewport else Vector2((view as Window).size)) * view.scaling_3d_scale
	var size := Vector2i(full * half_scale * HALF_MARGIN).max(Vector2i(64, 64))
	if _half.size != size: _half.size = size
	# (Over a hundred, each read once a frame; handed on only when one of them changed.)
	var row: Array = []
	for name in _half_names: row.append(mat.get_shader_parameter(name))
	if row != _half_row:
		for i in row.size():
			if row[i] != null and (i >= _half_row.size() or row[i] != _half_row[i]): _half_mat.set_shader_parameter(_half_names[i], row[i])
		_half_row = row
	var at := cam.get_camera_transform()
	var lens := cam.get_camera_projection()
	var axes := Basis(at.basis.x.normalized(), at.basis.y.normalized(), -at.basis.z.normalized())
	var wide := (Vector2(eyes.x, eyes.y) if view.use_xr else Vector2(1.0 / lens.x.x, 1.0 / lens.y.y)) * HALF_MARGIN
	_half_mat.set_shader_parameter("bc_half_eye", at.origin)
	for m: ShaderMaterial in [mat, _half_mat]:
		m.set_shader_parameter("bc_half_basis", axes)
		m.set_shader_parameter("bc_half_tan", wide)


## The god-ray pass: a full-screen quad like the overlay, drawn after it (added on top).
func _add_rays(sky: Node) -> void:
	if _rays_shader == null:
		_rays_shader = Shader.new()
		_rays_shader.code = CODE.RAYS_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = _rays_shader
	mat.render_priority = DRAWN_RAYS
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var rays := MeshInstance3D.new()
	rays.name = "BetterCloudsRays"
	rays.mesh = quad
	rays.material_override = mat
	rays.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rays.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	rays.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	rays.extra_cull_margin = 16384.0
	rays.visible = false
	sky.add_child(rays)
	_rays[sky] = rays


## The land pass: a full-screen quad drawn before every other see-through thing (water, the cloud
## overlay), so it changes only the solid scene.
## The sky's palette, lights, night glow and twilight, cut from the clouds' own code, then the air under
## the horizon made from them (CODE.LAND_AIR): the land pass fades the far sea floor into it.
const LAND_AIR_LINES := ["uniform bool bc_sun_on", "uniform vec3 bc_sun_dir", "uniform float bc_sun_ahead", "uniform vec3 bc_sun_color", "uniform float bc_sun_energy",
	"uniform bool bc_moon_on", "uniform vec3 bc_moon_dir", "uniform vec3 bc_moon_color", "uniform float bc_moon_energy"]
const LAND_AIR_SYNC: Array[StringName] = [&"day_zenith", &"day_horizon", &"golden_horizon", &"golden_zenith", &"night_zenith", &"night_horizon",
	&"daylight", &"golden", &"exposure", &"sun_glow_size", &"sun_glow_strength"]

func _land_air() -> String:
	var head: String = CODE.OVERLAY_HEAD
	var out := head.substr(head.find("// The sky's palette"))
	var section: String = CODE.SECTION
	for line in section.split("\n"):
		for want: String in LAND_AIR_LINES:
			if line.begins_with(want + " "): out += line + "\n"
	var from := section.find("uniform float bc_night_glow")
	var to := section.find("\n}\n", section.find("vec3 bc_twilight_sky("))
	var fog: String = CODE.OVERLAY_SHARED
	return out + section.substr(from, to + 3 - from) + fog.substr(0, fog.find("vec3 bc_over_sky(")) + CODE.LAND_AIR


func _add_night(sky: Node) -> void:
	if _night_shader == null:
		_night_shader = Shader.new()
		_night_shader.code = CODE.LAND_HEAD + CLOUD_BODY_UNIFORMS + CLOUD_BODY + _land_air() + CODE.LAND_TAIL
		var normals: String = CODE.LAND_NORMAL if RenderingServer.get_current_rendering_method() == "forward_plus" else CODE.LAND_NORMAL_MAP
		_land_lit_shader = Shader.new()
		_land_lit_shader.code = _night_shader.code.replace("render_mode unshaded,", "render_mode ambient_light_disabled, specular_disabled,").replace(", shadows_disabled;", ";\n" + CODE.LAND_LIT + normals) + CODE.LAND_LIGHT
	var mat := ShaderMaterial.new()
	mat.shader = _land_lit_shader
	mat.render_priority = Material.RENDER_PRIORITY_MIN
	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var night := MeshInstance3D.new()
	night.name = "BetterCloudsLand"
	night.mesh = quad
	night.material_override = mat
	night.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	night.layers = LAND_LAYER
	night.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	night.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	night.extra_cull_margin = 16384.0
	night.visible = false
	sky.add_child(night)
	_nights[sky] = night
	# The other shader too, while the world loads: worked out at the first change from one to the other, it
	# held the picture up for a quarter of a second.
	var spare := night.duplicate() as MeshInstance3D
	var plain := ShaderMaterial.new()
	plain.shader = _night_shader
	plain.render_priority = Material.RENDER_PRIORITY_MIN
	spare.material_override = plain
	spare.custom_aabb = AABB(Vector3(0.0, 1e6, 0.0), Vector3.ONE)   # (out of sight: only to have it ready)
	spare.extra_cull_margin = 0.0
	spare.visible = true
	sky.add_child(spare)
	get_tree().create_timer(3.0).timeout.connect(func() -> void: if is_instance_valid(spare): spare.queue_free())


## Moonlight (with Night colours). The game lights the land at night mostly by a flat blue fill
## (ambient 0.22) with a faint moon (0.13 at full moon), so nothing had a lit and a shaded side:
## trees, houses and hills were one dark mass under a bright sky. Under the moon its light is
## raised by up to night_moon times (by the moon's own brightness: its phase, its height, the
## game's weather) and the fill lowered to night_fill, about the same light overall but from one
## side, with the moon's shadows. A moonless or overcast night keeps the game's fill. The clouds,
## haze and shadows read the game's own moon (_game_energy), so they are as they were.
var night_moon := 3.0
var night_fill := 0.6
## A light's energy as the game set it, and what the mod last wrote (another value read back is
## the game's new one: it sets them four times a second).
var _energy_base: Dictionary = {}
var _energy_written: Dictionary = {}

func _game_energy(l: DirectionalLight3D) -> float:
	if not _energy_base.has(l) or not is_equal_approx(l.light_energy, float(_energy_written.get(l, -1.0))):
		_energy_base[l] = l.light_energy
	return float(_energy_base[l])


## How golden the sun's light is now (0..1), and the sun set to it.
## The sky shader's cloud_deck_fill (CLOUD_BODY's copy has it inline: 0.2).
const CLOUD_DECK_FILL := 0.2

## How low the sun is, 0 to 1: 1 from just above the horizon to about 7 degrees, 0 from 20 up.
func _low_sun(sky: Node) -> float:
	var sun: Variant = sky.get("sun")
	if not (sun is DirectionalLight3D) or not (sun as DirectionalLight3D).is_visible_in_tree(): return 0.0
	var y := (sun as DirectionalLight3D).global_basis.z.normalized().y
	return smoothstep(-0.03, 0.03, y) * (1.0 - smoothstep(0.12, 0.35, y))


## As _low_sun, but on until the sun's light goes out: with it just under the horizon the wash came back in full.
func _wash_on(sky: Node) -> float:
	var sun: Variant = sky.get("sun")
	if not (sun is DirectionalLight3D) or not (sun as DirectionalLight3D).is_visible_in_tree(): return 0.0
	return 1.0 - smoothstep(0.12, 0.35, (sun as DirectionalLight3D).global_basis.z.normalized().y)


func _golden_sun(sky: Node) -> float:
	var sun: Variant = sky.get("sun")
	if not (sun is DirectionalLight3D): return 0.0
	var l := sun as DirectionalLight3D
	var base := _game_energy(l)
	var g := 0.0
	if golden_light and l.is_visible_in_tree():
		var y := l.global_basis.z.normalized().y
		g = smoothstep(-0.01, 0.05, y) * (1.0 - smoothstep(0.14, 0.38, y)) * golden_strength
		var ov: Variant = sky.get("weather_overcast")
		if ov is float: g *= 1.0 - clampf(float(ov) * 1.4, 0.0, 1.0)
		var dream: Variant = sky.get("_dream_state")
		if dream is Dictionary and not (dream as Dictionary).is_empty(): g = 0.0
	# (Never past golden_cap: from about 7 degrees up the game's sun is already strong, and twice it
	# was brighter than noon's.)
	var energy := minf(base * lerpf(1.0, golden_sun, g), maxf(base, golden_cap))
	_energy_written[l] = energy
	if not is_equal_approx(l.light_energy, energy): l.light_energy = energy
	return g


func _night_light(sky: Node) -> void:
	var moon: Variant = sky.get("moon")
	var env: Variant = sky.get("environment")
	if not (moon is DirectionalLight3D) or not (env is Environment): return
	var m := moon as DirectionalLight3D
	var base := _game_energy(m)
	var k := 0.0
	if night_mood and m.is_visible_in_tree():
		k = clampf(base / MOON_FULL_ENERGY, 0.0, 1.0)
		var dl: Variant = (sky.get("_sky_material") as ShaderMaterial).get_shader_parameter("daylight") if sky.get("_sky_material") is ShaderMaterial else null
		if dl is float: k *= 1.0 - smoothstep(0.03, 0.3, dl as float)
		# Under a grey sky the light is diffuse: no stronger moon (the game's moon ignores the weather).
		var ov: Variant = sky.get("weather_overcast")
		if ov is float: k *= 1.0 - clampf(float(ov) * 1.4, 0.0, 1.0)
		var dream: Variant = sky.get("_dream_state")
		if dream is Dictionary and not (dream as Dictionary).is_empty(): k = 0.0
	var energy := base * lerpf(1.0, night_moon, k)
	_energy_written[m] = energy
	if not is_equal_approx(m.light_energy, energy): m.light_energy = energy
	var g := _golden_sun(sky)
	var fill: float = _env_get_base(env as Environment, &"ambient_light_energy")
	_env_write(env as Environment, &"ambient_light_energy", fill * lerpf(1.0, night_fill, k) * lerpf(1.0, golden_fill, g))
	var night := 0.0
	if night_mood and sky.get("_sky_material") is ShaderMaterial:
		var d: Variant = (sky.get("_sky_material") as ShaderMaterial).get_shader_parameter("daylight")
		night = 1.0 - smoothstep(0.03, 0.3, float(d) if d is float else 1.0)
	_sync_water(snappedf(night, 0.001))


## Night colours. By day the land is lit in bright greens; at night the game only lowers the light,
## so the grass stayed a vivid green under the moon and far hills a pale teal against the night
## sky. At night (by the sky's daylight, the same with or without a moon) the land loses some of
## its colour (the eye sees little colour in moonlight) and takes a cooler tone (night_dim: and
## dims; 0 now that the moonlight sets the light), and far land fades into the colour of the night
## air. Bright pixels (lamps, windows, fires) are left as they are. Vars, for the test lab.
var night_desat := 0.4
var night_cool := 1.0
var night_dim := 0.0
var night_air := 0.4
var night_air_near := 150.0
var night_air_far := 9000.0
## The night air's colour (linear), when the sky's is not known. Otherwise it is the sky's own at
## the horizon (as it is drawn: after exposure, greyed under cloud), times night_air_bright, plus
## the moon's light (night_air_moon of it): far hills fade toward the lit air behind them, a
## lighter grey-blue than the land in front, instead of going darker.
var night_air_color := Color(0.02, 0.035, 0.09)
var night_air_bright := 1.0
var night_air_moon := 0.35
var night_keep_lit := 0.25

## Cloud shadows (Settings: Cloud shadows). The game shaded only the bare ground's texture under
## clouds, at most about a sixth darker, so with grass on top they could hardly be seen, and grass,
## trees and houses had none. The land pass puts the clouds' own shadows on everything seen: for
## each pixel, a few samples of the clouds' smooth body along the ray toward the sun (the moon at
## night), and then only the sun's own part of the light there goes: the pass is lit by the sun itself,
## shadows and all (clouds_code.gd LAND_LIT), so what a house or a tree already shades, and walls turned
## away, stay as bright as they were, and what is left is the sky's blue light by itself.
## (Until 2026-12-26 the whole colour went toward a blue tint by the ground's slope alone: a wall in
## the shade lost half its light a second time. And the sun's shadows were faded to match, which let
## the sun into them: grass behind a house grew half again as bright under a cloud. Player report.)
## As the sun nears the horizon the shade fades out (fully there from shade_rise up, when its
## light is diffuse and golden), and the ray is cast as from no lower than shade_rise: lower, a
## step up a slope moved it hundreds of metres through the clouds, which laid the shade over the
## hills in level stripes (player report, 2026-12-08).
## shade_strength is how much of the sun goes in full shade. The shade grows with the depth of
## cloud the light crosses (shade_density, of the sky's own extinction), so edges and thin parts
## cast a partial shade; the body counts from shade_cut and in full shade_soft further in, about
## where the sky's erosion leaves the visible edge (a cut deep inside it shrank every shadow, and
## the sun was still behind the cloud at a shadow's edge). Vars, for the test lab.
var shade_strength := 0.7
var shade_moon_strength := 0.45
var shade_far := 8000.0
var shade_cut := 0.0
var shade_soft := 0.15
var shade_density := 0.2
var shade_rise := 0.25
## Slopes turned away from the sun go shade_back of the way to a blue shade.
var shade_back := 0.25
## For tests: 0 no cloud over anything, 1 thick cloud over everything, -1 the clouds as they are.
var shade_test := -1.0
## The layer the land pass is on: that of the insides of houses, which the street lamps leave out (it
## would work out every lamp near each pixel for nothing).
const LAND_LAYER := 1 << 16
## Sunrise and sunset light (Settings: Sunrise and sunset light). The sky turned gold, pink and
## lavender while the grass stayed a bright daytime green. With the sun low, the land it reaches
## warms to a golden green, and cloud shade cools toward violet-blue (by the sky's golden-hour
## amount, less under overcast). golden_tone: how far the colour also goes toward a gold or
## lavender hue (green lends red when lit, blue in shade; a tint alone left the grass bright green).
var golden_light := true
var golden_strength := 1.0
var golden_tone := 0.28
## The low sun itself (part of Sunrise and sunset light): the game's sun weakens as it sinks
## while the sky's light stays, so at golden hour lit and shaded faces were nearly alike and the
## town looked flat and dim. With the sun low its light is golden_sun times stronger and the sky's
## fill golden_fill of the game's: warm lit faces, long cool shadows. The clouds, haze, mist and
## god rays keep reading the game's own sun (_game_energy).
var golden_sun := 2.0
var golden_fill := 0.8
var golden_cap := 1.35
## And lit faces brighten by up to golden_lift in the low sun's colour (a dim green went olive).
var golden_lift := 0.12
## Daytime haze (Settings: Daytime haze): far land fades into the colour of the day's haze (the
## game's own fog colour: blue by day, peach at sunrise and sunset) past day_air_near metres, by
## about two thirds of day_air within another day_air_far metres and at most day_air of the way.
## It levels off early: the hills a few kilometres out recede, and the far peaks (10 km and more)
## keep their shape and colour (built to 0.36 by 10 km, they washed out).
var day_haze := true
var day_air := 0.22
var day_air_near := 150.0
var day_air_far := 2700.0
var day_air_bright := 1.0
var day_air_low_desat := 0.4
## The air through the year (part of the daytime haze): crisp and clear in winter's cold dry air,
## hazier in summer's warm damp air. Per season: x, how much haze (of day_air); y, over how far
## it builds (of day_air_far). Eased over about a minute when the season turns.
const SEASON_AIR := {"winter": Vector2(0.65, 1.4), "spring": Vector2(0.9, 1.1), "summer": Vector2(1.25, 0.8), "autumn": Vector2(0.95, 1.05)}
var _season_air := Vector2(-1.0, -1.0)
var _season_air_goal := Vector2.ONE
var _season_air_last := 0
var _season_air_check := 0.0
## Overcast light (Settings: Overcast light): under the weather's overcast (sky_controller
## weather_overcast: cloudy 0.3, rain 0.85, storm 1) the land dims by up to overcast_dim and loses up
## to overcast_desat of its colour; from dusk on, the bright pools around lamps and windows are spared.
var overcast_light := true
var overcast_dim := 0.35
var overcast_desat := 0.35

## The sun's (or moon's) direction now, from the clock. The game turns its lights only four times
## a second (sky_controller _on_time_changed), and a shadow cast from a kilometre up stepped metres
## each time; the clock's own direction moves every frame. The light's own is kept when the two
## differ by more than a step's worth (a dream, a scene of the game's own, another sky).
func _smooth_light_dir(sky: Node, light_dir: Vector3, is_sun: bool) -> Vector3:
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if tod == null: return light_dir
	var method := "sun_direction" if is_sun else "moon_direction"
	if not (tod as Object).has_method(method): return light_dir
	var d: Variant = (tod as Object).call(method)
	if not (d is Vector3): return light_dir
	var dir := d as Vector3
	if is_sun:
		var drop: Variant = sky.get("_grade_sun_drop")
		if drop is float and float(drop) != 0.0: dir = dir.rotated(Vector3.RIGHT, float(drop))
	dir = dir.normalized()
	return dir if dir.dot(light_dir) > cos(deg_to_rad(2.0)) else light_dir


func _update_night(sky: Node, night: MeshInstance3D, sky_material: ShaderMaterial, cam: Camera3D, clouds_on: bool) -> void:
	var mat := night.material_override as ShaderMaterial
	var dl: Variant = sky_material.get_shader_parameter("daylight")
	var daylight := float(dl) if dl is float else 1.0
	var gv: Variant = sky_material.get_shader_parameter("golden")
	var golden := float(gv) if gv is float else 0.0
	var ov: Variant = sky.get("weather_overcast")
	var overcast := clampf(float(ov), 0.0, 1.0) if ov is float else 0.0
	var k := 1.0 - smoothstep(0.03, 0.3, daylight) if night_mood else 0.0
	# Cloud shadows: from the sun while it is up, else the moon.
	var shade := 0.0
	var dir := Vector3.UP
	var light: DirectionalLight3D = null
	var full := 0.0
	var back := 0.0
	if true:   # (the light's direction is wanted for the low sun's colours too)
		var sun: Variant = sky.get("sun")
		var moon: Variant = sky.get("moon")
		if sun is DirectionalLight3D and (sun as DirectionalLight3D).is_visible_in_tree() and (sun as DirectionalLight3D).global_basis.z.y > 0.03:
			dir = _smooth_light_dir(sky, (sun as DirectionalLight3D).global_basis.z.normalized(), true)
			shade = shade_strength * smoothstep(0.05, shade_rise, dir.y) * minf(daylight * 3.0, 1.0)
			light = sun as DirectionalLight3D
			full = shade_strength
			back = shade_back * smoothstep(0.02, 0.1, dir.y) * minf(daylight * 3.0, 1.0)
		elif moon is DirectionalLight3D and (moon as DirectionalLight3D).is_visible_in_tree() and (moon as DirectionalLight3D).global_basis.z.y > 0.05:
			dir = _smooth_light_dir(sky, (moon as DirectionalLight3D).global_basis.z.normalized(), false)
			shade = shade_moon_strength * clampf(_game_energy(moon as DirectionalLight3D) / MOON_FULL_ENERGY, 0.0, 1.0) * smoothstep(0.05, shade_rise, dir.y)
			light = moon as DirectionalLight3D
			full = shade_moon_strength
		# Under a whole deck of cloud there are no shadows to see, only a dull light (the game's).
		shade *= 1.0 - overcast * 0.85
		back *= 1.0 - overcast
		shade *= 1.0 - _swept()
		if not (ground_shadows and clouds_on): shade = 0.0
		if not ground_shadows: back = 0.0
	_under_cloud(sky, sky_material, cam, light, dir, shade, full)
	var warm := golden * golden_strength * (1.0 - overcast * 0.7) if golden_light else 0.0
	_season_air_tick()
	var air := day_air * _season_air.x * smoothstep(0.1, 0.5, daylight) if day_haze else 0.0
	# Eased to a third after dark: the night's own colours already dim the land (stacked, the land
	# went nearly black under rain).
	var grey := overcast * lerpf(0.33, 1.0, smoothstep(0.05, 0.35, daylight)) if overcast_light else 0.0
	var mist := _mist_now(overcast) if ground_mist and mist_amount > 0.0 and cam != null else 0.0
	# The clouds' night look (softer masses, moonlight on their bodies rather than their rims).
	if clouds_on: _set_changed(sky_material, "cloud_night", snappedf(k, 0.02))
	night.visible = cam != null and (k > 0.001 or shade > 0.001 or back > 0.001 or warm > 0.001 or air > 0.001 or grey > 0.001 or mist > 0.001 or (clouds_on and sea_fade))
	if not night.visible: return
	# Lit by the sun only while a cloud can take some of it.
	var shader := _land_lit_shader if shade > 0.001 else _night_shader
	if mat.shader != shader: mat.shader = shader
	if shade > 0.001: _spare_pools()
	_set_changed(mat, "bc_land_far", cam.far if clouds_on and sea_fade else 0.0)
	if clouds_on and sea_fade:
		_set_changed(mat, "bc_sea_level", WorldLayout.sea_level())
		for name in LAND_AIR_SYNC:
			var value: Variant = sky_material.get_shader_parameter(name)
			if value != null: _set_changed(mat, name, value)
		_lights(sky, mat)
		_fog(sky, mat)
		_set_changed(mat, "bc_night_glow", _night_glow_now(sky))
	_set_changed(mat, "bc_night", snappedf(k, 0.001))
	_set_changed(mat, "bc_desat", night_desat)
	_set_changed(mat, "bc_cool", night_cool)
	_set_changed(mat, "bc_dim", night_dim)
	_set_changed(mat, "bc_air", night_air)
	_set_changed(mat, "bc_air_near", night_air_near)
	_set_changed(mat, "bc_air_far", night_air_far)
	var air_color := _rgb(night_air_color)
	if k > 0.0 and sky_material.shader != null:
		air_color = _sky_palette(sky_material, clouds_on)[1] * night_air_bright
		var moon: Variant = sky.get("moon")
		if moon is DirectionalLight3D and (moon as DirectionalLight3D).is_visible_in_tree():
			var l := moon as DirectionalLight3D
			air_color += _rgb(l.light_color.srgb_to_linear()) * _game_energy(l) * night_air_moon
		air_color *= _sky_float(sky_material, &"exposure", 1.0)
	_set_changed(mat, "bc_air_color", air_color.snapped(Vector3.ONE * 0.0005))
	_set_changed(mat, "bc_keep_lit", night_keep_lit)
	if shade > 0.001 and shade_test < 0.0: _shade_map(sky, sky_material, mat, cam, dir)
	_set_changed(mat, "bc_shade", snappedf(shade, 0.001))
	# Every frame: a shadow cast from a kilometre up moves metres for a hundredth of a degree.
	mat.set_shader_parameter("bc_shade_dir", dir)
	# The ground map: the mist's low ground, and which way the land faces for the shade.
	if shade > 0.0 or mist > 0.0 or back > 0.0: _ground_map_update(cam)
	_set_changed(mat, "bc_ground_on", 1.0 if _ground_map != null else 0.0)
	if _ground_map != null:
		_set_changed(mat, "bc_ground_map", _ground_map)
		_set_changed(mat, "bc_ground_rect", _ground_rect)
		_set_changed(mat, "bc_ground_raw", _ground_raw)
	_set_changed(mat, "bc_back", snappedf(back, 0.001))
	if shade > 0.0:
		_set_changed(mat, "bc_shade_rise", shade_rise)
		_set_changed(mat, "bc_shade_test", shade_test)
		var env: Variant = sky.get("environment")
		if env is Environment:
			var e := env as Environment
			_set_changed(mat, "bc_fill", (_rgb(e.ambient_light_color.srgb_to_linear()) * e.ambient_light_energy).snapped(Vector3.ONE * 0.001))
			var fogged := e.fog_enabled and e.fog_mode == Environment.FOG_MODE_DEPTH
			_set_changed(mat, "bc_fog_depth", Vector4(snappedf(e.fog_depth_begin, 1.0), snappedf(maxf(e.fog_depth_end, e.fog_depth_begin + 1.0), 1.0), e.fog_depth_curve, snappedf(e.fog_density, 0.001) if fogged else 0.0))
			_set_changed(mat, "bc_fog_here", (_rgb(e.fog_light_color.srgb_to_linear()) * e.fog_light_energy).snapped(Vector3.ONE * 0.001))
		_set_changed(mat, "bc_shade_far", shade_far)
	_set_changed(mat, "bc_golden", snappedf(warm, 0.001))
	if warm > 0.0:
		_set_changed(mat, "bc_golden_tone", golden_tone)
		_set_changed(mat, "bc_golden_lift", golden_lift)
	_set_changed(mat, "bc_day_air", snappedf(air, 0.001))
	var gap := 0.0
	var gap_sun: Variant = sky.get("sun")
	if gap_haze > 0.0 and gap_sun is DirectionalLight3D:
		gap = gap_haze * _wash_on(sky) * smoothstep(-0.1, -0.02, (gap_sun as DirectionalLight3D).global_basis.z.normalized().y) * _scatter_vis * (1.0 - overcast)
		if gap > 0.0:
			mat.set_shader_parameter("bc_gap_dir", (gap_sun as DirectionalLight3D).global_basis.z)
			_set_changed(mat, "bc_gap_color", _rgb((gap_sun as DirectionalLight3D).light_color.srgb_to_linear()) * gap_bright)
	_set_changed(mat, "bc_gap_haze", snappedf(gap, 0.001))
	_set_changed(mat, "bc_overcast", snappedf(grey, 0.001))
	_set_changed(mat, "bc_mist", snappedf(mist, 0.001))
	if mist > 0.0: _update_mist(sky, mat, sky_material, cam, clouds_on)
	if grey > 0.0:
		_set_changed(mat, "bc_overcast_dim", overcast_dim)
		_set_changed(mat, "bc_overcast_desat", overcast_desat)
		# The street lamps come on below daylight 0.45 (sky_controller LAMP_ON_BELOW).
		_set_changed(mat, "bc_lamp_keep", snappedf(1.0 - smoothstep(0.1, 0.45, daylight), 0.001))
	if air > 0.0:
		var env: Variant = sky.get("environment")
		if env is Environment:
			var fog := (env as Environment).fog_light_color.srgb_to_linear() * (env as Environment).fog_light_energy * day_air_bright
			# The low sun's peach haze, toned down toward its own brightness (day_air_low_desat).
			var lum := fog.get_luminance()
			fog = fog.lerp(Color(lum, lum, lum), day_air_low_desat * _low_sun(sky))
			var c := Vector3(snappedf(fog.r, 0.001), snappedf(fog.g, 0.001), snappedf(fog.b, 0.001))
			_set_changed(mat, "bc_day_air_color", c)
		_set_changed(mat, "bc_day_air_near", day_air_near)
		_set_changed(mat, "bc_day_air_far", snappedf(day_air_far * _season_air.y, 1.0))


## The clouds' shade as a small picture (clouds_code.gd SHADE_MAP), looking down on the clouds' base: drawn
## afresh every shade_every frames, the land pass sliding it with the wind in between. A fine square round
## the player (cells of 8 m; the shadows' edges are 30 m and more) and a wide one (32 m). The cells stay put on the
## clouds, or the edges would crawl.
const SHADE_CELLS := 512
const SHADE_WIDE := Vector2(4096.0, 16384.0)
var shade_every := 4
var _shade_view: SubViewport
var _shade_mat: ShaderMaterial
var _shade_left := 0

func _shade_map(sky: Node, sky_material: ShaderMaterial, land: ShaderMaterial, cam: Camera3D, dir: Vector3) -> void:
	if not is_instance_valid(_shade_view) or _shade_view.get_parent() != _nights.get(sky):
		if is_instance_valid(_shade_view): _shade_view.queue_free()
		_shade_mat = ShaderMaterial.new()
		_shade_mat.shader = Shader.new()
		_shade_mat.shader.code = CODE.SHADE_HEAD + CLOUD_BODY_UNIFORMS + CLOUD_BODY + CODE.SHADE_MAP
		_shade_mat.set_shader_parameter("bc_shade_wide", SHADE_WIDE)
		_shade_view = SubViewport.new()
		_shade_view.name = "BetterCloudsShade"
		_shade_view.disable_3d = true
		_shade_view.gui_disable_input = true
		_shade_view.size = Vector2i(SHADE_CELLS * 2, SHADE_CELLS)
		_shade_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var rect := ColorRect.new()
		rect.material = _shade_mat
		rect.set_anchors_preset(Control.PRESET_FULL_RECT)
		_shade_view.add_child(rect)
		(_nights[sky] as Node).add_child(_shade_view)
		land.set_shader_parameter("bc_shade_map", _shade_view.get_texture())
		land.set_shader_parameter("bc_shade_wide", SHADE_WIDE)
		_shade_left = 0
	_shade_left -= 1
	if _shade_left > 0: return
	_shade_left = shade_every
	_sync_land(_shade_mat, sky_material, true)
	var f := _cloud_facts(sky, sky_material)
	var l := Vector3(dir.x, maxf(dir.y, shade_rise), dir.z).normalized()
	var over := (float(f.c[&"cloud_base"]) - cam.global_position.y) / l.y
	var off: Vector2 = f.off
	var cell := SHADE_WIDE.y / SHADE_CELLS
	var middle := (Vector2(cam.global_position.x, cam.global_position.z) + Vector2(l.x, l.z) * over + off).snapped(Vector2.ONE * cell) - off
	var at := Vector4(middle.x, middle.y, off.x, off.y)
	_set_changed(_shade_mat, "bc_body_cut", shade_cut)
	_set_changed(_shade_mat, "bc_body_soft", shade_soft)
	_set_changed(_shade_mat, "bc_shade_density", shade_density)
	_set_changed(_shade_mat, "bc_shade_rise", shade_rise)
	_shade_mat.set_shader_parameter("bc_shade_dir", dir)
	_shade_mat.set_shader_parameter("bc_shade_at", at)
	land.set_shader_parameter("bc_shade_at", at)
	_set_changed(land, "bc_shade_top", float(f.thick) * _span_max(f.c))
	_shade_view.render_target_update_mode = SubViewport.UPDATE_ONCE


## The warm pools of light under lit windows are decals, and a lit pass takes decals too: on the land a
## second time. They leave its layer out.
var _spared: Array = []
var _spared_for := 0

func _spare_pools() -> void:
	var town: Node = Mods.game.get_node_or_null(^"TownWarmth") if is_instance_valid(Mods.game) else null
	var id := int(town.get_instance_id()) if town != null else 0
	if id == _spared_for: return
	_spared_for = id
	_spared.clear()
	var pools: Variant = town.get("_pools") if town != null else null
	if not (pools is Array): return
	for pool: Variant in pools:
		if not (pool is Decal) or (pool as Decal).cull_mask & LAND_LAYER == 0: continue
		(pool as Decal).cull_mask &= ~LAND_LAYER
		_spared.append(pool)


func _pools_back() -> void:
	for pool: Variant in _spared:
		if is_instance_valid(pool): (pool as Decal).cull_mask |= LAND_LAYER
	_spared.clear()
	_spared_for = 0


## Under a cloud (with Cloud shadows). The cloud between the player and the light is worked out here as
## well (the land pass's bc_land_shade on the CPU, from the same noise and settings, a few times a second):
## the glints and the sun's light in the mist close by go with it. And as crisp shadows read as sunshine
## (player report, 2026-12-08), while the player stands in a cloud's shadow the sun's own shadows grow
## softer, up to shade_blur times: never paler, which let the sun into them. Vars, for the lab.
var shade_blur := 3.0
## The moon's shadows are drawn with the sun's filter while clouds cast shadows. The game gives the moon a wide
## disc (0.8 degrees), and with it Godot looks at each shadow twice over, at every pixel of everything: 1.7 ms a
## frame at night (on a fast card, 2560 x 1440), and as much again in the lit land pass. A little blur stands in for it.
var moon_blur := 1.6
var _moon_disc: Dictionary = {}   # the moon -> the disc the game gave it

func _moon_plain(l: DirectionalLight3D, on: bool) -> void:
	if on and l.light_angular_distance > 0.0:
		_moon_disc[l] = l.light_angular_distance
		l.light_angular_distance = 0.0
	elif not on and _moon_disc.has(l):
		if l.light_angular_distance == 0.0: l.light_angular_distance = _moon_disc[l]
		_moon_disc.erase(l)
var _noise_src: Texture3D
var _noise_data := PackedByteArray()
var _noise_size := Vector3i.ZERO
var _cam_shade := 0.0
var _cam_dim := 0.0          # how much of the sun that takes
var _cam_shade_raw := 0.0
var _cam_shade_left := 0
const CAM_SHADE_AGE := 45000        # microseconds: every third frame at 60 a second, and no more often (devanon)
var _cam_shade_at := 0
## Light -> the game's shadow_blur, and the value the mod last wrote (the game sets it with its graphics).
var _blur_base: Dictionary = {}
var _blur_written: Dictionary = {}

func _game_blur(l: DirectionalLight3D) -> float:
	if not _blur_base.has(l) or not is_equal_approx(l.shadow_blur, float(_blur_written.get(l, -1.0))):
		_blur_base[l] = l.shadow_blur
	return float(_blur_base[l])


func _under_cloud(sky: Node, sky_material: ShaderMaterial, cam: Camera3D, light: DirectionalLight3D, dir: Vector3, strength: float, full: float) -> void:
	var target := 0.0
	if light != null and strength > 0.0 and full > 0.0 and cam != null:
		_cam_shade_left -= 1
		var now := Time.get_ticks_usec()
		if _cam_shade_left <= 0 and now - _cam_shade_at >= CAM_SHADE_AGE:
			_cam_shade_left = 3
			_cam_shade_at = now
			_cam_shade_raw = _shade_at(sky, sky_material, cam.global_position, dir) if shade_test < 0.0 else shade_test
		target = _cam_shade_raw * clampf(strength / full, 0.0, 1.0)
	_cam_shade = lerpf(_cam_shade, target, 1.0 - exp(-get_process_delta_time() / 0.3))
	_cam_dim = snappedf(_cam_shade * full, 0.01)
	for key: StringName in [&"sun", &"moon"]:
		var l: Variant = sky.get(key)
		if not (l is DirectionalLight3D): continue
		var base := _game_blur(l as DirectionalLight3D)
		if key == &"moon": _moon_plain(l as DirectionalLight3D, ground_shadows)
		# (In steps: written only on a change.)
		var want := snappedf(base * lerpf(1.0, shade_blur, _cam_shade), 0.05) if l == light and _cam_shade > 0.01 else base
		if _moon_disc.has(l): want = maxf(want, base * moon_blur)
		_blur_written[l] = want
		if (l as DirectionalLight3D).shadow_blur != want: (l as DirectionalLight3D).shadow_blur = want


## The sky's cloud noise as bytes (its red channel), read once per texture.
func _noise_ready(tex: Variant) -> bool:
	if not (tex is Texture3D): return false
	if tex == _noise_src and not _noise_data.is_empty(): return true
	var imgs: Array[Image] = (tex as Texture3D).get_data()
	if imgs.is_empty(): return false
	# (A noise texture still being made hands out a 4-cell stand-in.)
	if imgs[0].get_width() != (tex as Texture3D).get_width() or imgs.size() != (tex as Texture3D).get_depth(): return false
	var data := PackedByteArray()
	for img in imgs:
		var im := img
		if im.is_compressed() or not (im.get_format() in [Image.FORMAT_L8, Image.FORMAT_R8]):
			im = img.duplicate() as Image
			if im.is_compressed(): im.decompress()
			im.convert(Image.FORMAT_R8)
		data.append_array(im.get_data())
	var size := Vector3i(imgs[0].get_width(), imgs[0].get_height(), imgs.size())
	if data.size() != size.x * size.y * size.z: return false
	_noise_src = tex
	_noise_data = data
	_noise_size = size
	return true


## texture(cloud_noise, vec3(u, v, w)).r: trilinear, repeating.
func _nz(u: float, v: float, w: float) -> float:
	var n := _noise_size
	var x := u * n.x - 0.5
	var y := v * n.y - 0.5
	var z := w * n.z - 0.5
	var x0 := floori(x)
	var y0 := floori(y)
	var z0 := floori(z)
	var fx := x - x0
	var fy := y - y0
	var fz := z - z0
	var xa := posmod(x0, n.x)
	var xb := posmod(x0 + 1, n.x)
	var ya := posmod(y0, n.y) * n.x
	var yb := posmod(y0 + 1, n.y) * n.x
	var za := posmod(z0, n.z) * n.x * n.y
	var zb := posmod(z0 + 1, n.z) * n.x * n.y
	var d := _noise_data
	var c0 := lerpf(lerpf(d[za + ya + xa], d[za + ya + xb], fx), lerpf(d[za + yb + xa], d[za + yb + xb], fx), fy)
	var c1 := lerpf(lerpf(d[zb + ya + xa], d[zb + ya + xb], fx), lerpf(d[zb + yb + xa], d[zb + yb + xb], fx), fy)
	return lerpf(c0, c1, fz) / 255.0


func _nz3(p: Vector3) -> float:
	return _nz(p.x, p.y, p.z)


func _sky_value(mat: ShaderMaterial, name: StringName) -> Variant:
	var v: Variant = mat.get_shader_parameter(name)
	if v == null: v = RenderingServer.shader_get_parameter_default(mat.shader.get_rid(), name)
	return v


## The clouds' settings now, for _body_at.
func _cloud_facts(sky: Node, mat: ShaderMaterial) -> Dictionary:
	var c := {}
	for name: StringName in [&"cloud_base", &"cloud_thickness", &"cloud_shape_scale", &"cloud_solidity", &"cloud_towers",
			&"cloud_tower_lift", &"cloud_tower_narrow", &"cloud_tower_taper", &"cloud_base_vary", &"cloud_erosion",
			&"cloud_base_broad", &"cloud_cluster", &"cloud_bands", &"bc_cirrus_heading"]:
		var v: Variant = _sky_value(mat, name)
		c[name] = float(v) if v is float or v is int else 0.0
	var sv: Variant = _sky_value(mat, &"cloud_seed")
	var seed: Vector2 = sv if sv is Vector2 else Vector2.ZERO
	var ov: Variant = sky.get("_cloud_offset")
	var off: Vector2 = ov if ov is Vector2 else Vector2.ZERO
	var shv: Variant = sky.get("_cloud_now")
	var shape: Vector3 = shv if shv is Vector3 else Vector3(0.45, 1.0, 0.0)
	var thick: float = maxf(c[&"cloud_thickness"], 1.0)
	return {"c": c, "seed": seed, "off": off, "shape": shape, "thick": thick}


## How much of the light the clouds take at p (the land pass's bc_land_shade, CLOUD_BODY).
func _shade_at(sky: Node, mat: ShaderMaterial, p: Vector3, l: Vector3) -> float:
	if l.y < 0.03 or mat.shader == null or not _noise_ready(_even_noise(_sky_value(mat, &"cloud_noise"))): return 0.0
	var f := _cloud_facts(sky, mat)
	var c: Dictionary = f.c
	var seed: Vector2 = f.seed
	var off: Vector2 = f.off
	var shape: Vector3 = f.shape
	var base: float = c[&"cloud_base"]
	var thick: float = f.thick
	l = Vector3(l.x, maxf(l.y, shade_rise), l.z).normalized()
	var t0 := maxf((base - p.y) / l.y, 0.0)
	var span: float = _span_max(c)
	var t1 := (base + thick * span - p.y) / l.y
	if t1 <= t0: return 0.0
	var od := 0.0
	for i in 6:
		od += _body_at(p + l * lerpf(t0, t1, (float(i) + 0.5) / 6.0), c, seed, off, shape, thick)
	return 1.0 - exp(-od * (t1 - t0) / 6.0 * 0.009 * float(c[&"cloud_solidity"]) * shade_density)


## CLOUD_BODY's bc_cloud_body, line for line.
## The cloud layer's top (in thicknesses above its base): towers, and the shower cells (the sky's
## cloud_span_max).
const FC_CELL_LIFT := 5.0
func _city_rise(xz: Vector2, base: float) -> float:
	var city := _city()
	if city.w <= 0.0: return 0.0
	return maxf(city.z - base, 0.0) * (1.0 - smoothstep(city.w, city.w + 1500.0, xz.distance_to(Vector2(city.x, city.y))))

func _span_max(c: Dictionary) -> float:
	var towers: float = c[&"cloud_towers"]
	var m := 1.0 + towers * float(c[&"cloud_tower_lift"]) + float(c[&"cloud_base_broad"])
	if towers > 0.0 and _fc_cells[0].w + _fc_cells[1].w + _fc_cells[2].w + _fc_cells[3].w > 0.0: m = maxf(m, 1.0 + FC_CELL_LIFT + float(c[&"cloud_base_broad"]))
	return m


func _body_at(p: Vector3, c: Dictionary, seed: Vector2, off: Vector2, shape: Vector3, thick: float) -> float:
	var hb := (p.y - float(c[&"cloud_base"]) - _city_rise(Vector2(p.x, p.z), float(c[&"cloud_base"]))) / thick
	var towers: float = c[&"cloud_towers"]
	var tower_lift: float = c[&"cloud_tower_lift"]
	var broad: float = c[&"cloud_base_broad"]
	if hb < 0.0 or hb > _span_max(c): return 0.0
	var q := p + Vector3(off.x, 0.0, off.y)
	var scale: float = c[&"cloud_shape_scale"]
	var wq := Vector2(q.x, q.z) * scale * 0.18 + seed
	# The weather on its way and the shower cells (as the sky's bc_shape_at).
	var cell := _fc_cell_at(Vector2(p.x, p.z))
	shape = _fc_shape_at(Vector2(p.x, p.z), cell, shape)
	var weather := _nz(wq.x, wq.y, 0.37)
	var cluster := _nz(wq.x * 0.31 + 0.71, wq.y * 0.31 + 0.23, 0.19)
	# The cloud streets (the sky's cloud_density_at).
	var bands := 0.0
	if float(c[&"cloud_bands"]) > 0.0:
		bands = smoothstep(0.58, 0.75, cluster) * float(c[&"cloud_bands"])
		var bh := float(c[&"bc_cirrus_heading"]) * 6.2832 + 0.5
		var ba := Vector2(cos(bh), sin(bh))
		var streets := _nz(wq.dot(ba) * 0.3 + 0.37, wq.dot(Vector2(-ba.y, ba.x)) * 1.5 + 0.81, 0.53)
		weather = lerpf(weather, streets + (weather - 0.5) * 0.35, bands)
	weather += ((cluster - 0.5) * 2.0 - 0.06) * float(c[&"cloud_cluster"])
	var cover := smoothstep(1.0 - shape.x - 0.12, 1.0 - shape.x + 0.18, weather)
	if cover <= 0.0: return 0.0
	if broad > 0.0:
		hb -= _nz(wq.x * 0.9 + 0.53, wq.y * 0.9 + 0.17, 0.53) * broad
		if hb < 0.0: return 0.0
	var tower := 0.0
	var tw := 0.5
	if towers > 0.0:
		tw = _nz(wq.x * 1.7 + 0.29, wq.y * 1.7 + 0.61, 0.71)
		tower = smoothstep(0.42, 0.75, tw) * smoothstep(0.3, 0.8, cover) * towers * (1.0 - bands)
	tower = maxf(tower, cell if towers > 0.0 else 0.0)
	var span := 1.0 + maxf(tower * tower_lift, cell * FC_CELL_LIFT * lerpf(0.45, 1.0, smoothstep(0.3, 0.7, tw)) if towers > 0.0 else 0.0)
	if hb > span: return 0.0
	var h := hb / span
	var top := lerpf(0.35, 1.0, cover) * lerpf(1.0, 0.6, bands)
	var sp := q * scale + Vector3(seed.x, 0.0, seed.y)
	var ev := _cloud_time * scale
	var spa := sp - Vector3(0.35, 0.25, 0.2) * ev
	var n2 := _nz3((sp - Vector3(-0.45, 0.3, 0.35) * ev) * 2.7 + Vector3(0.13, 0.13, 0.13))
	var lift := n2 * float(c[&"cloud_base_vary"])
	var profile := smoothstep(lift, lift + 0.14, hb) * (1.0 - smoothstep(top * lerpf(0.55, float(c[&"cloud_tower_taper"]), tower), top, h))
	if profile <= 0.0: return 0.0
	var body := _nz3(spa) * 0.62 + n2 * 0.26 + _nz3((sp - Vector3(0.3, 0.4, -0.6) * ev) * 7.3 + Vector3(0.41, 0.41, 0.41)) * 0.12
	var lump_mix := smoothstep(0.7, 0.95, shape.x)
	var lumps := lerpf(1.0, 0.55 + _nz3(spa * 1.9 + Vector3(0.7, 0.7, 0.7)) * 0.9, lump_mix) if lump_mix > 0.0 else 1.0
	var d := body * profile * cover * lumps - (0.52 - shape.x * 0.25) + float(c[&"cloud_erosion"]) * 0.02 + lump_mix * CLOUD_DECK_FILL * profile \
		- tower * float(c[&"cloud_tower_narrow"]) * smoothstep(0.15, 1.0, h)
	return smoothstep(shade_cut, shade_cut + shade_soft, d) * 1.6 * shape.y


## God rays from the sun while it is up, else (fainter) from the moon. Shown only while that light
## is in front of the camera and the volumetric clouds are on: elsewhere the pass would cost time
## for nothing.
var rays_strength := 1.6
const MOON_RAYS_STRENGTH := 0.5
const MOON_RAYS_LOD := 4.5
## The moon's shafts come from its glow alone, this many screen heights around it, counting less
## and less away from its centre (moon_rays_smooth 1: a source that was full out to half the
## radius and then fell off smeared into a bright ring around the moon). Vars, for the lab.
var moon_rays_source := 0.3
var moon_rays_smooth := 1.0
## How many moon radii out the rays come back in full. At 2.2 the gap they leave over the disc
## ended in a bright ring around the moon; out to a few radii they fade in without a rim.
var moon_mask_out := 5.0
## The sun's come from its disc and glow, this many screen heights around it (vars, for the lab):
## thin cirrus lit from behind near the sun is far brighter than the threshold, and drifting
## through the view it cast fans of shafts over the sky that came and went (player report,
## 2026-12-07). rays_soft limits how much one bright source sample counts.
var sun_rays_source := 0.3
var rays_soft := 0.5
## The last state the rays were logged in: a line goes to the log only when it changes, so a
## player's log shows whether the rays (or the clouds) switch on and off while they look on.
var _rays_logged := ""

const RAYS_GREY := Vector2(0.65, 0.8)   # weather_overcast: from here the rays fade, to here they are gone (drizzle .6, rain .85, a storm 1)

func _update_rays(sky: Node, rays: MeshInstance3D, clouds_on: bool, cam: Camera3D) -> void:
	var light_dir := Vector3.ZERO
	var color := Color.BLACK
	var threshold := 1.0
	var strength := rays_strength
	var moon_lit := false
	var sun: Variant = sky.get("sun")
	var moon: Variant = sky.get("moon")
	if sun is DirectionalLight3D and (sun as DirectionalLight3D).is_visible_in_tree() and (sun as DirectionalLight3D).global_basis.z.y > 0.0:
		light_dir = (sun as DirectionalLight3D).global_basis.z.normalized()
		color = (sun as DirectionalLight3D).light_color.srgb_to_linear() * _game_energy(sun as DirectionalLight3D)
	elif moon is DirectionalLight3D and (moon as DirectionalLight3D).is_visible_in_tree() and (moon as DirectionalLight3D).global_basis.z.y > 0.0:
		light_dir = (moon as DirectionalLight3D).global_basis.z.normalized()
		color = Color(0.75, 0.82, 1.0)
		threshold = 0.06
		strength = MOON_RAYS_STRENGTH
		moon_lit = true
	# None through a sky that is grey all over: there is nothing in it bright enough to cast them (measured in rain,
	# hail and storms, by day and at night), only the pass's own cost. Not in snow, whose sky is.
	var grey: Variant = sky.get("weather_overcast")
	var through := 1.0 - smoothstep(RAYS_GREY.x, RAYS_GREY.y, float(grey) if grey != null else 0.0) * (1.0 - smoothstep(0.0, 0.2, _pud_snow))
	var on := clouds_on and god_rays * through > 0.0 and cam != null and light_dir != Vector3.ZERO and (-cam.global_basis.z).dot(light_dir) > 0.05
	var state := "rays %s (%s, clouds %s, light %s)" % ["on" if on else "off", "moon" if moon_lit else "sun", clouds_on, "up" if light_dir != Vector3.ZERO else "down"]
	# (Every turn toward or away from the sun flips it: logged for the lab only.)
	if state != _rays_logged and OS.has_environment("BETTER_CLOUDS_LAB"):
		_rays_logged = state
		print("[better_clouds] ", state)
	rays.visible = on
	if not on: return
	var mat := rays.material_override as ShaderMaterial
	mat.set_shader_parameter("bc_light_dir", light_dir)
	mat.set_shader_parameter("bc_light_color", Vector3(color.r, color.g, color.b))
	mat.set_shader_parameter("bc_threshold", threshold)
	mat.set_shader_parameter("bc_strength", strength * god_rays * through)
	mat.set_shader_parameter("bc_land_share", lerpf(1.0, wash_rays, _wash_on(sky)))
	# The moon: its half-lit disc is read as a round blur, and its own disc gets no rays (they drew a
	# hard band along its terminator and lit its dark half). The sun's disc is round and stays sharp.
	mat.set_shader_parameter("bc_lod", MOON_RAYS_LOD if moon_lit else 1.5)
	mat.set_shader_parameter("bc_source_radius", moon_rays_source if moon_lit else sun_rays_source)
	mat.set_shader_parameter("bc_source_soft", rays_soft)
	mat.set_shader_parameter("bc_source_smooth", moon_rays_smooth if moon_lit else 0.0)
	var radius := 0.0
	if moon_lit:
		var sky_mat: Variant = sky.get("_sky_material")
		var size: Variant = (sky_mat as ShaderMaterial).get_shader_parameter("moon_size") if sky_mat is ShaderMaterial else null
		if size == null and sky_mat is ShaderMaterial and (sky_mat as ShaderMaterial).shader != null:
			size = RenderingServer.shader_get_parameter_default((sky_mat as ShaderMaterial).shader.get_rid(), "moon_size")
		radius = acos(1.0 - clampf(float(size) if size != null else 0.0007, 0.0, 0.5))
	mat.set_shader_parameter("bc_mask_in", cos(radius * 1.1) if moon_lit else 3.0)
	mat.set_shader_parameter("bc_mask_out", cos(radius * moon_mask_out) if moon_lit else 2.0)


# --- Settings ------------------------------------------------------------------------------------

## The god rays' strength from the settings page, saved for next time (0 turns the pass off).
func set_god_rays(value: float) -> void:
	god_rays = clampf(value, 0.0, 1.0)
	_save_settings()


func set_cirrus(on: bool) -> void:
	cirrus = on
	_high_clouds_changed()


func set_cloudlets(on: bool) -> void:
	cloudlets = on
	_high_clouds_changed()


func _high_clouds_changed() -> void:
	_save_settings()
	for sky: Variant in _swapped.keys():
		if not is_instance_valid(sky): continue
		var mat: Variant = (sky as Node).get("_sky_material")
		if mat is ShaderMaterial: _high_clouds_to(mat as ShaderMaterial)


const CIRRUS_RIPPLE := 0.7   # (the shader's own default)

func _high_clouds_to(mat: ShaderMaterial) -> void:
	_set_changed(mat, "cloud_cirrus", 1.0 if cirrus else 0.0)
	_set_changed(mat, "cloud_alto", 1.0 if cloudlets else 0.0)
	_set_changed(mat, "cirrus_ripple", CIRRUS_RIPPLE if cloudlets else 0.0)


## The rings show in the cirrus, so without it there are none (and True Night Sky's may show).
func _halos_shown() -> bool:
	return halos and cirrus


func set_halos(on: bool) -> void:
	halos = on   # (_sky_frame shows it)
	_save_settings()


## The clouds' change of shape keeps time with their drift: real seconds times the game's wind
## (held clouds hold their shapes too), and it carries on through a skip of the clock as the
## wind's offset does.
func _advance_cloud_time(delta: float) -> void:
	if _clouds_change() and change_rate > 0.0:
		var wind := 1.0
		for sky: Variant in _overlays.keys():
			if is_instance_valid(sky):
				var w: Variant = (sky as Node).get("_cloud_wind_now")
				if w is float: wind = w
				break
		_cloud_time += delta * maxf(wind, 0.0) * change_rate
	if _cloud_time != _cloud_time_set:
		_cloud_time_set = _cloud_time
		RenderingServer.global_shader_parameter_set(&"bc_cloud_time", _cloud_time)


func _season_air_tick() -> void:
	var now := Time.get_ticks_msec()
	var dt := clampf((now - _season_air_last) / 1000.0, 0.0, 1.0)
	_season_air_last = now
	_season_air_check -= dt
	if _season_air_check <= 0.0 or _season_air.x < 0.0:
		_season_air_check = 0.5
		var weather: Node = get_tree().get_first_node_in_group("weather")
		var season := str(weather.get("season")) if weather != null else ""
		var goal: Vector2 = SEASON_AIR.get(season, Vector2.ONE)
		if goal != _season_air_goal or _season_air.x < 0.0:
			print("[better_clouds] the air for %s: haze x%.2f, over x%.2f the distance" % [season if season != "" else "an unknown season", goal.x, goal.y])
		_season_air_goal = goal
	if _season_air.x < 0.0: _season_air = _season_air_goal
	else: _season_air = _season_air.move_toward(_season_air_goal, dt / 60.0)


func set_twilight(on: bool) -> void:
	twilight = on
	_save_settings()


## (With the Diurnal Cycle, which the forecast runs whatever its own switch.)
func _clouds_change() -> bool:
	return changing_clouds and (diurnal or realistic_weather)


func set_cloud_detail(level: int) -> void:
	cloud_detail = clampi(level, 0, CLOUD_DETAIL_FULL)
	_quality_changed()


func set_cloud_shading(level: int) -> void:
	cloud_shading = clampi(level, 0, CLOUD_SHADING_FULL)
	_quality_changed()


func set_clouds_below(level: int) -> void:
	clouds_below = clampi(level, 0, CLOUDS_BELOW_FULL)
	_quality_changed()


## The other size is another copy of the sky's shader: the sky's own goes back for a moment and is patched afresh.
func set_cloud_full_size(on: bool) -> void:
	if on == cloud_full_size: return
	cloud_full_size = on
	var ours := _patched.values()
	_patched.clear()
	for sky: Variant in _swapped.keys():
		if not is_instance_valid(sky): continue
		var mat: Variant = (sky as Node).get("_sky_material")
		if not (mat is ShaderMaterial) or not (mat as ShaderMaterial).shader in ours: continue
		_set_shader(mat as ShaderMaterial, _swapped[sky])
		_swap_sky_shader(sky as Node, mat as ShaderMaterial)
	_quality_changed()


## All four at once: [cloud_detail, cloud_shading, cloud_full_size, clouds_below].
const QUALITY := [[0, 0, false, 0], [1, 1, false, 0], [3, 2, false, 1], [3, 2, true, 2]]

## Which of QUALITY the settings stand at, or -1: a mix of their own.
func quality_level() -> int:
	for i in QUALITY.size():
		var q: Array = QUALITY[i]
		if cloud_detail == q[0] and cloud_shading == q[1] and cloud_full_size == q[2] and clouds_below == q[3]: return i
	return -1


## The one of QUALITY closest to the settings (where the knob stands at a mix of their own).
func quality_nearest() -> int:
	var best := 0
	var least := INF
	for i in QUALITY.size():
		var q: Array = QUALITY[i]
		var off := absi(cloud_detail - int(q[0])) + absi(cloud_shading - int(q[1])) + absi(int(cloud_full_size) - int(q[2])) + absi(clouds_below - int(q[3]))
		if off < least:
			least = off
			best = i
	return best


func set_quality_level(level: int) -> void:
	var q: Array = QUALITY[clampi(level, 0, QUALITY.size() - 1)]
	cloud_detail = q[0]
	cloud_shading = q[1]
	clouds_below = q[3]
	set_cloud_full_size(q[2])
	_quality_changed()


func _quality_changed() -> void:
	_save_settings()
	half_scale = BELOW_SCALE[clouds_below]
	for sky: Variant in _swapped.keys():
		if not is_instance_valid(sky): continue
		var mat: Variant = (sky as Node).get("_sky_material")
		if not (mat is ShaderMaterial): continue
		_clouds_extra(mat as ShaderMaterial)
		_quality(mat as ShaderMaterial)


## The steps through the sky's clouds (the overlay's follow through _sync). Written only below full detail, and
## once more as it goes back up (so lab tests and the game's preset keep their own values).
func _quality(mat: ShaderMaterial) -> void:
	if cloud_detail >= CLOUD_DETAIL_FULL and not _steps_ours: return
	var q: Node = get_node_or_null("/root/Quality")
	var game_steps: int = int(q.call("get_value", "cloud_steps", 28)) if q != null and q.has_method("get_value") else 28
	var steps := mini(game_steps, maxi(DETAIL_LEAST, roundi(game_steps * DETAIL_STEPS[cloud_detail])))
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var up := clampf(1.0 - (_sky_float(mat, &"cloud_base", 700.0) - cam.global_position.y) / DETAIL_CLIMB, 0.0, 1.0)
		steps = maxi(steps, roundi(lerpf(steps, mini(game_steps, DETAIL_LEAST_HIGH), up)))
	_set_changed(mat, "cloud_steps", steps)
	_steps_ours = cloud_detail < CLOUD_DETAIL_FULL


func set_tall_clouds(on: bool) -> void:
	tall_clouds = on
	_save_settings()
	for sky: Variant in _swapped.keys():
		if not is_instance_valid(sky): continue
		var mat: Variant = (sky as Node).get("_sky_material")
		if mat is ShaderMaterial: _set_changed(mat as ShaderMaterial, "cloud_towers", 1.0 if tall_clouds else 0.0)


func set_moon_haze(on: bool) -> void:
	moon_haze = on
	_save_settings()


func set_night_mood(on: bool) -> void:
	night_mood = on
	_save_settings()


func set_ground_shadows(on: bool) -> void:
	ground_shadows = on
	_save_settings()


func set_golden_light(on: bool) -> void:
	golden_light = on
	_save_settings()


func set_day_haze(on: bool) -> void:
	day_haze = on
	_save_settings()


func set_overcast_light(on: bool) -> void:
	overcast_light = on
	_save_settings()


func set_fence_shadows(on: bool) -> void:
	fence_shadows = on
	_apply_fences()
	_save_settings()


# --- Fence shadows ---------------------------------------------------------------------------------

## The kit builds one MultiMesh per kind and cell in its _ready, from the meshes of the kind's scene:
## its fence pieces are the instances drawing those meshes, or copies of them (the seasons' snow
## swaps some for copies), told by the same bounds and surface count, and marked once found.
func _on_kit(kit: Node) -> void:
	if not kit.is_node_ready(): await kit.ready
	if not is_instance_valid(kit): return
	var meshes := {}
	for kind: String in FENCE_KINDS:
		var path := KIT_FOLDER + kind + ".scn"
		if not ResourceLoader.exists(path): continue
		var scene := (load(path) as PackedScene).instantiate()
		var found: Array = scene.find_children("*", "MeshInstance3D", true, false)
		if scene is MeshInstance3D: found.append(scene)
		for m: MeshInstance3D in found:
			if m.mesh != null: meshes[_mesh_key(m.mesh)] = true
		scene.free()
	for child in kit.get_children():
		var mmi := child as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.mesh == null or mmi in _fences: continue
		if mmi.has_meta(&"bc_fence") or meshes.has(_mesh_key(mmi.multimesh.mesh)):
			mmi.set_meta(&"bc_fence", true)
			_fences.append(mmi)
	# (By index: a freed one can't be handed to a function that takes a MultiMeshInstance3D.)
	for i in range(_fences.size() - 1, -1, -1):
		if not is_instance_valid(_fences[i]): _fences.remove_at(i)
	_apply_fences()
	print("[better_clouds] fence pieces with shadows: %d" % _fences.size())


func _mesh_key(mesh: Mesh) -> String:
	return "%s|%d" % [mesh.get_aabb(), mesh.get_surface_count()]


func _apply_fences() -> void:
	for fence in _fences:
		if is_instance_valid(fence):
			fence.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if fence_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The rain stops on a map of the roofs (weather.gd PrecipitationRoofs), drawn from above as you walk.
## It drew the ponies too, and the engine only poses a mesh once something sees it: one that nothing
## sees (the player's own mane in first person, a pony behind a house) came out as random spikes up into
## the sky, a lid with no rain under it. Often the player's own, so it moved along with them. While
## something falls, the ponies near the player are drawn on a layer of their own, which every camera and
## light takes and the map leaves out (with the player's hidden layer, and the flank marks' own). Only
## in the RenderingServer: the nodes' own layers stay as the game set them. The map is 60 m high around
## y = 0; ponies above it (the mountain city) are left alone.
## (Taken in the game: 16 indoors, 17 the player's hidden parts, 18 the VR menu, 19 marks and the grass
## probe, and some mods' own from 20 up.)
## The puddles' mirror (reflect.gd) puts the grass on 13 and leaves that out: never on this one, or the
## ponies go missing from the water whenever it rains.
const PONY_LAYER := 1 << 14
const ROOF_MAP_SKIPS := PONY_LAYER | 1 << 17 | 1 << 18 | 1 << 19
const ROOF_MAP_TAKES := 0xFFFFF & ~ROOF_MAP_SKIPS
const PONY_REACH := 70.0
var _roof_masks: Dictionary = {}
var _roofs: Variant = null
var _rain_weather: Variant = null
var _pony_found := false
var _pony_new: Array = []          # skinned meshes added since the last look at them all
var _pony_meshes: Array = []       # the rest
var _pony_moved: Dictionary = {}   # instance id -> its own layers, while on PONY_LAYER (by id: going through a
                                   # Dictionary whose keys have been freed never ends)
var _pony_left := 0.0

func _on_weather(weather: Node) -> void:
	# (Built in its setup(), which can come after this.)
	for i in 600:
		if not is_instance_valid(weather) or not is_inside_tree(): return
		var roofs: Variant = weather.get("_roofs")
		if roofs is Object and is_instance_valid(roofs):
			var mask: Variant = (roofs as Object).get("heightfield_mask")
			if not mask is int or _roof_masks.has(roofs): return
			_roof_masks[roofs] = mask
			(roofs as Object).set("heightfield_mask", (mask as int) & ROOF_MAP_TAKES)
			print("[better_clouds] the rain's roof map leaves out the ponies")
			_roofs = roofs
			_rain_weather = weather
			_fine_rain(weather)
			if not _pony_found:
				_pony_found = true
				get_tree().node_added.connect(_on_pony_mesh)
				for node: Node in get_tree().root.find_children("*", "MeshInstance3D", true, false): _on_pony_mesh(node)
			return
		await get_tree().process_frame


## Finer rain: the game's streaks were flat bars 12 mm wide at an even 38% (solid grey-white rods up
## close). Here they are half as wide and soft, fading across their width and toward both ends. A few metres
## off so fine a streak is thinner than a pixel, and most of it was never drawn: there it is kept
## a pixel or so wide and fainter instead, so heavy rain stands as a sheet in the distance. Right by the eye
## it fades out. Its colour is the daylight's (_fine_rain_tint), brighter looking toward a low sun, and lamps close
## by catch in it.
## Never under a roof, not for one frame: a drop is held against the map of the roofs only as its next step begins,
## so where it stands now hasn't been looked at yet, and one that had just gone through a roof was drawn once in the
## room under it. (The game's step 30 times a second, half a metre each, and are drawn up to another half metre on
## between steps.) Each is drawn where it was the frame before, which has been looked at, its tail up from
## there; a new one not until its second frame. (_streak_step: they step once a frame here, for that.)
const RAIN_STREAK := """shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform, ambient_light_disabled, specular_disabled;
uniform vec4 tint = vec4(0.6, 0.65, 0.73, 0.36);   // (linear)
uniform vec3 sun_glow = vec3(0.0);                 // what a low sun adds, looking toward it
uniform vec3 sun_way = vec3(0.0, 1.0, 0.0);
uniform float lamp = 0.35;
uniform float width = 0.0055;     // metres
uniform float least = 1.7;        // pixels
uniform float keep = 0.55;        // how much a widened one fades: 1 as much as it is widened, 0 not at all
uniform float back = 0.0;         // metres: at least as far as any drop fell in this frame
uniform float young = 0.0;        // share of its life: under this it hasn't been held against the roofs yet
varying float seen;
varying vec3 lit;
void vertex() {
	vec3 middle = MODEL_MATRIX[3].xyz;
	vec3 to_eye = INV_VIEW_MATRIX[3].xyz - middle;
	float away = max(length(to_eye), 0.05);
	vec3 across = cross(vec3(0.0, 1.0, 0.0), to_eye);
	across /= max(length(across), 0.001);
	float real = width * length(MODEL_MATRIX[0].xyz);
	float pixel = 2.0 * away / (abs(PROJECTION_MATRIX[1][1]) * VIEWPORT_SIZE.y);
	float wide = max(real, least * pixel);
	seen = pow(clamp(real / wide, 0.0, 1.0), keep) * smoothstep(0.3, 1.3, away);
	lit = tint.rgb + sun_glow * pow(clamp(dot(-to_eye / away, sun_way), 0.0, 1.0), 5.0);
	vec3 at = middle + across * (UV.x - 0.5) * wide + vec3(0.0, back + (1.0 - UV.y) * 0.55 * length(MODEL_MATRIX[1].xyz), 0.0);
	if (INSTANCE_CUSTOM.y < young) at = middle;   // (all four corners in one point: nothing drawn)
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	// (Clamped: with MSAA it is taken a little outside the streak too, and pow() of less than 0 is no number.)
	float side = clamp(1.0 - abs(UV.x * 2.0 - 1.0), 0.0, 1.0);
	float end = clamp(sin(PI * clamp(UV.y, 0.0, 1.0)), 0.0, 1.0);
	ALBEDO = vec3(1.0);
	EMISSION = lit;
	ALPHA = tint.a * seen * pow(side, 1.3) * pow(end, 0.7);
}
void light() {
	// (Not the sun or the moon: they are in the tint. A drop has no side turned away from a lamp.)
	if (!LIGHT_IS_DIRECTIONAL) DIFFUSE_LIGHT += min(LIGHT_COLOR * ATTENUATION * lamp / PI, vec3(0.5));
}
"""
var _streak_home: Array = []   # [emitter, the game's material]
var _streak: ShaderMaterial = null

func _fine_rain(weather: Node) -> void:
	var rain := weather.get("_rain") as GPUParticles3D
	if rain == null or not _streak_home.is_empty() or rain.material_override != null: return
	var mesh := rain.draw_pass_1 as QuadMesh
	var mat := mesh.material as StandardMaterial3D if mesh != null else null
	if mat == null or mat.albedo_texture != null: return
	if _streak == null:
		_streak = ShaderMaterial.new()
		_streak.shader = Shader.new()
		_streak.shader.code = RAIN_STREAK
	_streak_home = [rain, mat, rain.fixed_fps]
	rain.material_override = _streak
	rain.fixed_fps = 0
	if not RenderingServer.frame_pre_draw.is_connected(_streak_step): RenderingServer.frame_pre_draw.connect(_streak_step)
	_fine_rain_tint()


## How far the drops fall in this frame (RAIN_STREAK, back and young). The renderer steps them by this same delta.
## In a frame where the map of the roofs moves on (each metre you walk) they are held against the old picture in the
## new place, a metre off, and one just under a slope got through: then as they were the frame before that.
## (Just before drawing: the map moves after _process.)
var _streak_delta := 0.0
var _streak_was := 0.0
var _streak_roofs := Vector3.INF
func _streak_step() -> void:
	if _streak == null or _streak_home.is_empty() or not is_instance_valid(_streak_home[0]): return
	var rain := _streak_home[0] as GPUParticles3D
	var mat := rain.process_material as ParticleProcessMaterial
	if mat == null: return
	# (The game's top speed, not the lighter rain's slower one: drops born before a change keep theirs.)
	var speed: float = (_drops_home[2] as Vector2).y if not _drops_home.is_empty() and _drops_home[0] == mat else mat.initial_velocity_max
	var fall := _streak_delta
	if is_instance_valid(_roofs) and (_roofs as Node).is_inside_tree():
		var at := (_roofs as Node3D).global_position
		if at != _streak_roofs: fall += _streak_was
		_streak_roofs = at
	_streak_was = _streak_delta
	_streak.set_shader_parameter(&"back", fall * speed)
	_streak.set_shader_parameter(&"young", 1.5 * fall / maxf(rain.lifetime, 0.1))


## The drops' colour: a soft cool white by day, greyer under a shut sky; a muted slate at night, a little lighter
## under a moon that is out; warmed by the sun where it still reaches through (at sunrise and sunset most, a
## little in a sunshower). All of it follows the hour and the clouds alone, wherever the eye is: the game's own
## stood still indoors, at whatever it last was (full white if the rain had begun meanwhile), and jumped to the
## night's in the frame you stepped out, so the rain vanished in the doorway (player report, 2026-12-22).
const RAIN_DAY := Color(0.78, 0.83, 0.92)          # (linear, as the shader takes them)
const RAIN_GREY := Color(0.59, 0.64, 0.72)
const RAIN_NIGHT := Color(0.38, 0.44, 0.55)
const RAIN_ALPHA := Vector2(0.34, 0.38)            # night, day
func _fine_rain_tint() -> void:
	if _streak == null or _streak_home.is_empty(): return
	var tod: Node = get_node_or_null(^"/root/TimeOfDay")
	var sky := get_tree().get_first_node_in_group("sky_controller") if is_inside_tree() else null
	if tod == null or sky == null or not tod.has_method("daylight"): return
	var day := float(tod.call("daylight"))
	var shut := float(sky.get("weather_overcast")) if sky.get("weather_overcast") is float else 0.5
	var open := (1.0 - shut) * (float(sky.get("weather_sun")) if sky.get("weather_sun") is float else 0.5)
	var golden := float(tod.call("golden_amount")) if tod.has_method("golden_amount") else 0.0
	var moon := float(tod.call("moon_lit_fraction")) if tod.has_method("moon_lit_fraction") else 0.5
	var night := RAIN_NIGHT * (0.85 + 0.35 * moon * (1.0 - shut))
	var c := night.lerp(RAIN_DAY.lerp(RAIN_GREY, shut), day)
	var sun: Variant = sky.get("sun")
	var warm := Color(1.0, 0.8, 0.6)
	if sun is DirectionalLight3D and is_instance_valid(sun): warm = (sun as DirectionalLight3D).light_color.srgb_to_linear()
	# (Toward the sun's colour, not all the way: a low sun's is deep orange. And no brighter than it was.)
	var soft := Color.WHITE.lerp(warm, 0.4)
	var warmed := soft * (c.get_luminance() / maxf(soft.get_luminance(), 0.05))
	c = c.lerp(warmed, clampf(golden * (0.15 + 0.5 * open) + 0.25 * open * day, 0.0, 0.65))
	var glow := Color.WHITE.lerp(warm, 0.6) * (open * maxf(golden * 0.6, 0.12 * day) * smoothstep(0.02, 0.3, day))
	c.a = lerpf(RAIN_ALPHA.x, RAIN_ALPHA.y, day)
	_streak.set_shader_parameter(&"tint", c)
	_streak.set_shader_parameter(&"sun_glow", Vector3(glow.r, glow.g, glow.b))
	if tod.has_method("sun_direction"): _streak.set_shader_parameter(&"sun_way", tod.call("sun_direction"))


func _fine_rain_free() -> void:
	if not _streak_home.is_empty() and is_instance_valid(_streak_home[0]) and (_streak_home[0] as GPUParticles3D).material_override == _streak:
		(_streak_home[0] as GPUParticles3D).material_override = null
		(_streak_home[0] as GPUParticles3D).fixed_fps = int(_streak_home[2])
	if RenderingServer.frame_pre_draw.is_connected(_streak_step): RenderingServer.frame_pre_draw.disconnect(_streak_step)
	_streak_home = []


func _on_pony_mesh(node: Node) -> void:
	var mesh := node as MeshInstance3D
	if mesh == null or (mesh.mesh != null and mesh.skin == null and mesh.get_blend_shape_count() == 0): return
	_pony_new.append(weakref(mesh))
	# (Over a long dry spell: the ones long gone.)
	if _pony_new.size() > 6000: _pony_new = _pony_new.filter(func(ref: WeakRef) -> bool: return ref.get_ref() != null)


## New ones every frame, so none is drawn into the map first; all of them once a second (the game
## setting a mesh's layers puts it back on them).
func _pony_tick(delta: float) -> void:
	if not is_instance_valid(_roofs) or not is_instance_valid(_rain_weather) or _rain_weather.get("_precipitation_active") != true:
		if not _pony_moved.is_empty(): _ponies_back()
		_pony_left = 0.0
		return
	_pony_left -= delta
	var all := _pony_left <= 0.0
	if not all and _pony_new.is_empty(): return
	var camera := get_viewport().get_camera_3d()
	if camera == null: return
	var eye := camera.global_position
	if all:
		_pony_left = 1.0
		_pony_meshes.append_array(_pony_new)
		_pony_new.clear()
	var kept: Array = []
	for ref: WeakRef in (_pony_meshes if all else _pony_new):
		var mesh := ref.get_ref() as MeshInstance3D
		if mesh == null: continue
		if mesh.mesh != null and mesh.skin == null and mesh.get_blend_shape_count() == 0: continue
		kept.append(ref)
		if not mesh.is_inside_tree(): continue
		var at := mesh.global_position
		var span: Vector2 = _cover.get("span") if _cover != null else Vector2(-30.0, 30.0)
		if at.y > span.x - 5.0 and at.y < span.y + 5.0 and at.distance_squared_to(eye) < PONY_REACH * PONY_REACH:
			if mesh.layers & ROOF_MAP_TAKES == 0: continue   # the map leaves it out already
			_set_mask(mesh, mesh.layers & ~ROOF_MAP_TAKES | PONY_LAYER, _pony_moved.get(mesh.get_instance_id()) != mesh.layers)
			_pony_moved[mesh.get_instance_id()] = mesh.layers
		elif _pony_moved.has(mesh.get_instance_id()):
			_set_mask(mesh, mesh.layers)
			_pony_moved.erase(mesh.get_instance_id())
	if all: _pony_meshes = kept
	else: _pony_new = kept


## How hard it rains (rain_level.gd): one value for the drops, their splashes, the puddles and the sound.
const RAIN_LEVEL := preload("res://mods/better_clouds/rain_level.gd")
var _level: RefCounted = RAIN_LEVEL.new()
var _level_for := ""
var _drops_home: Array = []          # the falling drops' [material, scale, speed] as the game has them
var _drops_were: Array = []          # .. and their [emitter, number]
const DROP_SIZE := [Vector2(0.7, 0.92), Vector2(0.88, 1.1)]    # least and most, in light rain and in heavy
const DROPS_MORE := 2.0              # room for this many times the game's drops (18000), all of them falling only in a storm's worst
const DROP_COUNT := 1.05             # the strength to this power is the share of them falling: drizzle 1600, light rain 4200, medium 8300, heavy 14000
const SPLASH_COUNT := 0.85           # .. and the same for the splashes, whose number is their own (splashes.gd)
const DROP_FAR := [0.6, 0.35]                                 # (how much the far ones fade, RAIN_STREAK keep: a sheet of them in heavy rain)
const DROP_SPEED := [0.84, 1.0]                               # (small drops fall slower)

func _level_tick(delta: float) -> void:
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if tod == null or not is_instance_valid(Mods.game) or not is_instance_valid(_rain_weather) or not (_rain_weather as Node).is_inside_tree(): return
	var key := "%d %s %s" % [Mods.game.get_instance_id(), _fc.get("_key"), _fc.get("_frequency")]
	if key != _level_for:
		_level_for = key
		_level.call("forget")
	var hour := float(_rain_weather.call("_seconds_per_game_hour")) if _rain_weather.has_method("_seconds_per_game_hour") else 75.0
	_level.call("tick", _rain_weather, _fc if _level_forecast() else null, int(_fc.get("weather_seed")), _clock(tod), hour, delta)


## Whether the weather now is the forecast's (not the game's own pick, or one set by hand).
func _level_forecast() -> bool:
	return _fc_on and _fc_hold_until < 0.0 and str(_rain_weather.get("kind")) == _fc_kind


## What falls here: none with no cloud overhead.
func _level_here() -> float:
	return clampf(maxf(float(_level.get("rain")), float(_level.get("hail")) * 0.8) * _rain_cover * _rain_place, 0.0, 1.0)


## How much of the rain falls in this country: from game 0.5 on its rain goes by the land (none in the
## Everfree or out at sea, little in the desert), and so do the drops, their splashes and their sound here. Plains, hills,
## mountains and the coast have all of it. (Older games: everywhere the same.)
const CLIMATE_MAP := "res://world/seasons/climate_map.gd"
const PLACE_FULL := 0.75
var _rain_place := 1.0
var _climate: Variant = null

func _rain_place_tick(at: Vector3) -> void:
	if not _rain_weather.has_method("precipitation_at"):
		_rain_place = 1.0
		return
	if _climate == null: _climate = load(CLIMATE_MAP) if ResourceLoader.exists(CLIMATE_MAP) else false
	if _climate is GDScript: _rain_place = clampf(float((_climate as GDScript).call("sample", Vector2(at.x, at.z), 2)) / PLACE_FULL, 0.0, 1.0)


## Light rain is small drops, falling slower. (Each drop keeps what it was born with, so nothing jumps.)
func _drop_size(level: float) -> void:
	var rain: Variant = _rain_weather.get("_rain")
	var mat := (rain as GPUParticles3D).process_material as ParticleProcessMaterial if rain is GPUParticles3D else null
	if mat == null: return
	if _drops_home.is_empty() or _drops_home[0] != mat: _drops_home = [mat, Vector2(mat.scale_min, mat.scale_max), Vector2(mat.initial_velocity_min, mat.initial_velocity_max)]
	var k := snappedf(smoothstep(0.1, 0.8, level), 0.02)
	var size: Vector2 = (_drops_home[1] as Vector2) * (DROP_SIZE[0] as Vector2).lerp(DROP_SIZE[1], k)
	if absf(mat.scale_max - size.y) < 0.001: return
	if _streak != null: _streak.set_shader_parameter(&"keep", lerpf(DROP_FAR[0], DROP_FAR[1], k))
	mat.scale_min = size.x
	mat.scale_max = size.y
	var speed: Vector2 = (_drops_home[2] as Vector2) * lerpf(DROP_SPEED[0], DROP_SPEED[1], k)
	mat.initial_velocity_min = speed.x
	mat.initial_velocity_max = speed.y


## Finer drops, and more of them the harder it rains: the emitter gets room for DROPS_MORE times the game's.
## (Set as the rain begins, with nothing in the air yet: it starts the emitter afresh. The game's share for
## weaker machines counts here, in the number, so they keep no more than they can take.)
func _drops_room(share: float) -> void:
	var rain := _rain_weather.get("_rain") as GPUParticles3D
	if rain == null: return
	if _drops_were.is_empty() or not is_instance_valid(_drops_were[0]) or _drops_were[0] != rain: _drops_were = [rain, rain.amount]
	var room := maxi(roundi(float(_drops_were[1]) * DROPS_MORE * clampf(share, 0.05, 1.0)), 1)
	if rain.amount != room: rain.amount = room


func _drops_free() -> void:
	if not _drops_were.is_empty() and is_instance_valid(_drops_were[0]): (_drops_were[0] as GPUParticles3D).amount = int(_drops_were[1])
	_drops_were = []
	if _drops_home.is_empty(): return
	var mat: Variant = _drops_home[0]
	if is_instance_valid(mat):
		mat.scale_min = _drops_home[1].x
		mat.scale_max = _drops_home[1].y
		mat.initial_velocity_min = _drops_home[2].x
		mat.initial_velocity_max = _drops_home[2].y
	_drops_home = []


## Rings on rivers, lakes and the sea (the game's, world/seasons/ice_slabs.gd): as hard as it rains; -1: the game's own.
func _river_rings(level: float) -> void:
	var slabs := get_tree().get_first_node_in_group("ice_slabs") if is_inside_tree() else null
	if slabs != null and slabs.get("rain_override") is float and absf(float(slabs.get("rain_override")) - level) > 0.005: slabs.set("rain_override", level)


## The drops fall round the camera wherever it is: high over the clouds they fell out of a clear blue
## sky, and in a sunshower also where no cloud was overhead. They (and hail and snow) now only fall
## while there is cloud over the eye or near by: a few columns of it are looked at in turn, one every
## other frame (the clouds' body on the CPU, as _shade_at), and the fall fades in and out over a
## second or two, its sound too. (Near by is up to a kilometre: light rain falls out of a broken sky,
## and goes on under its gaps.) The game's weather itself (wet ground, ponies sheltering) is as it was.
var rain_needs_cloud := true
const RAIN_COLUMNS := [Vector2.ZERO, Vector2(170, 0), Vector2(0, 170), Vector2(-170, 0), Vector2(0, -170),
	Vector2(350, 350), Vector2(-350, 350), Vector2(-350, -350), Vector2(350, -350), Vector2(950, 0), Vector2(0, 950), Vector2(-950, 0), Vector2(0, -950)]
const RAIN_PARTS := [[&"_rain", &"amount_ratio"], [&"_hail", &"amount_ratio"]]
var _rain_over := PackedFloat32Array([1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1])
var _rain_turn := 0
var _rain_ceiling := -INF            # the clouds' base
var _rain_cover := 1.0

## Anon is in Luna's dream: no rain, no thunder there (the world's weather goes on meanwhile, and its rain
## fell on the moon too).
func _dreaming() -> bool:
	var sky := get_tree().get_first_node_in_group("sky_controller")
	var dream: Variant = sky.get("_dream_state") if sky != null else null
	return dream is Dictionary and not (dream as Dictionary).is_empty()


var _rain_base: Dictionary = {}      # what the game set, and what was last written in its place
var _rain_written: Dictionary = {}

func _rain_tick(delta: float) -> void:
	if not is_instance_valid(_rain_weather) or _rain_weather.get("_precipitation_active") != true:
		if _rain_cover < 1.0 or not _rain_written.is_empty(): _rain_free()
		return
	var found := false
	var cam := get_viewport().get_camera_3d()
	if rain_needs_cloud and cam != null:
		for sky: Variant in _overlays.keys():
			if not is_instance_valid(sky): continue
			var mat: Variant = (sky as Node).get("_sky_material")
			if not (mat is ShaderMaterial) or not (mat as ShaderMaterial).shader in _patched.values() or (mat as ShaderMaterial).get_shader_parameter("volume_clouds") != true: continue
			found = true
			_rain_turn = (_rain_turn + 1) % (RAIN_COLUMNS.size() * 2)
			if _rain_turn % 2 == 0:
				var i := _rain_turn / 2
				var o: Vector2 = RAIN_COLUMNS[i]
				_rain_ceiling = float((_cloud_facts(sky as Node, mat as ShaderMaterial).c as Dictionary)[&"cloud_base"])
				_rain_over[i] = _cloud_over(sky as Node, mat as ShaderMaterial, cam.global_position + Vector3(o.x, 0.0, o.y))
			break
	var want := 1.0
	if found:
		var most := 0.0
		for v in _rain_over: most = maxf(most, v)
		want = smoothstep(20.0, 120.0, most)
		# (The forecast's rain goes on under a gap however wide, for an eye below the clouds.)
		if want < 1.0 and _level_forecast() and _fc_kind in ["rain", "drizzle", "storm"] and cam.global_position.y < _rain_ceiling: want = 1.0
	_rain_cover = 0.0 if _dreaming() else move_toward(_rain_cover, want, delta / 1.5)
	if cam != null: _rain_place_tick(cam.global_position)
	var inside := _rain_inside()
	var drops := float(_rain_weather.get("_weather_particle_scale")) if _rain_weather.get("_weather_particle_scale") != null else 1.0
	_drops_room(drops)
	_fine_rain_tint()
	for part: Array in RAIN_PARTS:
		var emitter: Variant = _rain_weather.get(part[0])
		if not (emitter is Node3D) or not is_instance_valid(emitter): continue
		if not inside.is_empty() or (_rain_was_inside and _rain_indoors_now()):
			# Indoors with Rain seen from indoors on: the outdoor amount (the game's is none indoors);
			# just switched off indoors: none again. (Stepping out, the game sets its own.)
			var key := [(emitter as Object).get_instance_id(), part[1]]
			var amount := float(inside.get(part[0], 0.0))
			_rain_base[key] = amount
			_rain_written[key] = float((emitter as Object).get(part[1]))
			(emitter as GPUParticles3D).emitting = amount > 0.01
		# (Not the kind of weather's one strength but the rain's own of the moment; the game's 0 stays 0.)
		var level := float(_level.get("rain" if part[0] == &"_rain" else "hail")) * _rain_place
		var share := pow(level, DROP_COUNT) if part[0] == &"_rain" else pow(level, 0.85) * drops
		_rain_write(emitter as Object, part[1], func(v: float) -> float: return snappedf(share * _rain_cover, 0.001) if v > 0.0 else 0.0)
	_splash_share = pow(float(_level.get("rain")) * _rain_place, SPLASH_COUNT) * drops * _rain_cover
	_drop_size(float(_level.get("rain")) * _rain_place)
	_river_rings(_level_here())
	if not inside.is_empty() and not _rain_was_inside and _rain_weather.has_method("_set_roofs_follow"): _rain_weather.call("_set_roofs_follow", true)
	_rain_was_inside = not inside.is_empty()
	if _cover == null:
		_cover = COVER.new(); _cover.name = "Cover"; add_child(_cover)
	_cover.tick(_rain_weather as Object, _roofs, rain_indoors and _rain_indoors_now())
	_rain_write(_rain_weather as Object, &"_rain_target", func(v: float) -> float: return v + linear_to_db(maxf(_rain_cover, 0.001)))
	var field: Variant = _rain_weather.get("_snow_field")
	if field is Node3D and is_instance_valid(field): (field as Node3D).visible = _rain_cover > 0.3


## A value of the game's, changed by how: the game sets it now and then (a value that is not the one
## last written is its new one).
func _rain_write(object: Object, prop: StringName, how: Callable) -> void:
	var now: Variant = object.get(prop)
	if not (now is float or now is int): return
	var key := [object.get_instance_id(), prop]
	if not _rain_base.has(key) or not is_equal_approx(float(now), float(_rain_written.get(key, INF))): _rain_base[key] = float(now)
	var value: float = how.call(float(_rain_base[key]))
	if not is_equal_approx(float(now), value): object.set(prop, value)
	_rain_written[key] = float(object.get(prop))


## Settings: Rain seen from indoors. The game stops the drops (and hail) while the camera is in a
## house; with this on they keep falling outside it (the roofs' height map keeps them off the room),
## seen through the windows and doors. Their sound is rain_audio.gd's.
var rain_indoors := true
var _rain_was_inside := false
const COVER := preload("res://mods/better_clouds/cover.gd")
var _cover: Node = null

## Indoors with the setting on: what the drops would be outside ({"_rain": amount, "_hail": amount}),
## else {}.
func _rain_inside() -> Dictionary:
	if not rain_indoors or not _rain_indoors_now(): return {}
	var params: Variant = _rain_weather.get("params")
	if not (params is Dictionary) or _rain_weather.get("_weather_particles") == false: return {}
	var scale := float(_rain_weather.get("_weather_particle_scale")) if _rain_weather.get("_weather_particle_scale") != null else 1.0
	scale *= _rain_place
	return {&"_rain": float((params as Dictionary).get("rain", 0.0)) * scale, &"_hail": float((params as Dictionary).get("hail", 0.0)) * scale}


func _rain_indoors_now() -> bool:
	var state: Variant = _rain_weather.get("_precipitation_state")
	return state is Array and (state as Array).size() >= 6 and (state as Array)[5] == true


## The rain's sound, by where you stand: open sky, sheltered or indoors, and through open doors and windows
## (rain_audio.gd).
const RAIN_AUDIO := preload("res://mods/better_clouds/rain_audio.gd")
var _rain_sound: Node = null

func _rain_sound_tick(delta: float) -> void:
	if _rain_sound == null:
		_rain_sound = RAIN_AUDIO.new()
		_rain_sound.name = "RainSound"
		add_child(_rain_sound)
	_rain_sound.call("tick", _rain_weather, _level_here(), delta)


## Settings: Puddle reflections. While water stands, houses, lamps, ponies and the sky show in it
## (reflect.gd: a small mirrored camera). Not in VR; nothing runs when dry. Off as it
## comes: the water then shows the sky's light only, none of it where something stands in its way (roof_map.gd).
var puddle_reflections := false
const REFLECT := preload("res://mods/better_clouds/reflect.gd")
var _refl: Node = null
const WATER_MAP := preload("res://mods/better_clouds/water_map.gd")
const ROOF_MAP := preload("res://mods/better_clouds/roof_map.gd")
var _roof_map: Node = null            # how high things stand round the camera: no sky in the water behind them
var _water: RefCounted = null        # where rivers and lakes lie: no puddles on their beds

var reflections_low := false          # a smaller, plainer picture of what stands near (reflect.gd low)

func set_puddle_reflections(on: bool) -> void:
	puddle_reflections = on
	_save_settings()


## 0 off, 1 low, 2 full.
func reflection_level() -> int:
	return 0 if not puddle_reflections else (1 if reflections_low else 2)


func set_reflection_level(level: int) -> void:
	puddle_reflections = level > 0
	if level > 0: reflections_low = level == 1
	_save_settings()


func _pud_reflect(want: bool, delta: float) -> void:
	if not want and _refl == null: return
	if _refl == null:
		_refl = REFLECT.new()
		_refl.name = "PuddleReflections"
		add_child(_refl)
	var sky := get_tree().get_first_node_in_group("sky_controller")
	var env_v: Variant = sky.get("environment") if sky != null else null
	_refl.set("low", reflections_low)
	_refl.set("land_pools", _pud_fill > PUD_LAND_FROM)
	_refl.set("paving", _pud_paved)
	_refl.set("ways_out", Callable(_rain_sound, "ways_out") if is_instance_valid(_rain_sound) else Callable())
	_refl.call("tick", want, env_v as Environment if env_v is Environment else null, delta)


## The rain's drops striking bare ground and paving near by (splashes.gd). No setting of its own: it goes
## with the falling drops.
var rain_splashes := true
const SPLASHES := preload("res://mods/better_clouds/splashes.gd")
var _splash: Node = null
var _splash_share := 0.0

func _splash_tick(delta: float) -> void:
	if _splash == null:
		if not rain_splashes or not is_instance_valid(_rain_weather) or _rain_weather.get("_precipitation_active") != true: return
		_splash = SPLASHES.new()
		_splash.name = "Splashes"
		add_child(_splash)
	var land: Shader = null
	for shader: Shader in _terrain_patched.values(): land = shader
	_splash.call("tick", _rain_weather if is_instance_valid(_rain_weather) else null, _roofs if is_instance_valid(_roofs) else null, rain_splashes, land, delta, _splash_share)


func set_rain_indoors(on: bool) -> void:
	rain_indoors = on
	_save_settings()


func _rain_free() -> void:
	_rain_was_inside = false
	_drops_free()
	_river_rings(-1.0)
	for key: Array in _rain_base.keys():
		var object := instance_from_id(int(key[0]))
		if object != null and is_equal_approx(float(object.get(key[1])), float(_rain_written.get(key, INF))): object.set(key[1], _rain_base[key])
	_rain_base.clear()
	_rain_written.clear()
	_rain_cover = 1.0
	_rain_over.fill(1.0)
	if is_instance_valid(_rain_weather):
		var field: Variant = _rain_weather.get("_snow_field")
		if field is Node3D and is_instance_valid(field): (field as Node3D).visible = true


## How much cloud is over p (metres of it, by its density).
func _cloud_over(sky: Node, mat: ShaderMaterial, p: Vector3) -> float:
	if mat.shader == null or not _noise_ready(_even_noise(_sky_value(mat, &"cloud_noise"))): return 1000.0
	var f := _cloud_facts(sky, mat)
	var c: Dictionary = f.c
	var thick: float = f.thick
	var base: float = float(c[&"cloud_base"]) + _city_rise(Vector2(p.x, p.z), c[&"cloud_base"])
	var from := maxf(base, p.y)
	# The towers' reach, or a shower cell's where one stands.
	var span := 1.0 + float(c[&"cloud_towers"]) * float(c[&"cloud_tower_lift"]) + float(c[&"cloud_base_broad"])
	if _fc_cell_at(Vector2(p.x, p.z)) > 0.0: span = _span_max(c)
	var to := base + thick * span
	if to <= from: return 0.0
	# (Closer together low down, where every cloud is.)
	var sum := 0.0
	var at := from
	for i in 9:
		var next := lerpf(from, to, pow(float(i + 1) / 9.0, 1.6))
		sum += _body_at(Vector3(p.x, (at + next) * 0.5, p.z), c, f.seed, f.off, f.shape, thick) * (next - at)
		at = next
		if sum > 200.0: break
	return sum


func _ponies_back() -> void:
	for id: int in _pony_moved.keys():
		var mesh := instance_from_id(id) as MeshInstance3D
		if mesh != null: _set_mask(mesh, mesh.layers)
	_pony_moved.clear()


## In Godot 4.5 a mesh that changes layers while a lamp has it in its list can stay in that list when it is freed (the
## game's own finding, street_lamps.gd room_layer): it is out of the lists while its layers change.
## (fresh: false when it only makes sure of the layers it has already.)
func _set_mask(mesh: MeshInstance3D, mask: int, fresh := true) -> void:
	var rid := mesh.get_instance()
	var seen := fresh and mesh.is_inside_tree() and mesh.is_visible_in_tree()
	if seen: RenderingServer.instance_set_visible(rid, false)
	RenderingServer.instance_set_layer_mask(rid, mask)
	if seen: RenderingServer.instance_set_visible(rid, true)


func _settings_path() -> String:
	return Mods.data_folder(ID).path_join(SETTINGS_FILE)


func _load_settings() -> void:
	var file := ConfigFile.new()
	if file.load(_settings_path()) != OK: return
	god_rays = clampf(float(file.get_value("rays", "strength", GOD_RAYS_DEFAULT)), 0.0, 1.0)
	# (One switch, High clouds, until 2026-12-20: its choice goes to both.)
	var high := bool(file.get_value("sky", "high_clouds", true))
	cirrus = bool(file.get_value("sky", "cirrus", high))
	cloudlets = bool(file.get_value("sky", "cloudlets", high))
	halos = bool(file.get_value("sky", "halos", true))
	tall_clouds = bool(file.get_value("sky", "tall_clouds", true))
	cloud_detail = clampi(int(file.get_value("performance", "cloud_detail", CLOUD_DETAIL_FULL)), 0, CLOUD_DETAIL_FULL)
	cloud_shading = clampi(int(file.get_value("performance", "cloud_shading", CLOUD_SHADING_FULL)), 0, CLOUD_SHADING_FULL)
	cloud_full_size = bool(file.get_value("performance", "cloud_full_size", true))
	clouds_below = clampi(int(file.get_value("performance", "clouds_below", CLOUDS_BELOW_FULL)), 0, CLOUDS_BELOW_FULL)
	city_soft = bool(file.get_value("performance", "city_soft", true))
	twilight = bool(file.get_value("sky", "twilight", true))
	moon_haze = bool(file.get_value("sky", "moon_haze", true))
	night_mood = bool(file.get_value("sky", "night_colours", true))
	ground_shadows = bool(file.get_value("sky", "cloud_shadows", true))
	golden_light = bool(file.get_value("sky", "golden_light", true))
	day_haze = bool(file.get_value("sky", "day_haze", true))
	fence_shadows = bool(file.get_value("sky", "fence_shadows", true))
	overcast_light = bool(file.get_value("sky", "overcast_light", true))
	ground_mist = bool(file.get_value("sky", "ground_mist", true))
	# (Saved before the scale changed: the old 25% is the new 100%.)
	if file.has_section_key("sky", "mist_amount_v2"): mist_amount = clampf(float(file.get_value("sky", "mist_amount_v2")), 0.0, 1.0)
	elif file.has_section_key("sky", "mist_amount"): mist_amount = clampf(float(file.get_value("sky", "mist_amount")) / MIST_OLD_FULL, 0.0, 1.0)
	else: mist_amount = MIST_AMOUNT_DEFAULT
	weather_talk = bool(file.get_value("sky", "weather_talk", true))
	night_glow = bool(file.get_value("sky", "night_glow", true))
	night_glow_amount = clampf(float(file.get_value("sky", "night_glow_amount", 1.0)), 0.0, 2.0)
	puddles = bool(file.get_value("sky", "puddles", true))
	puddle_detail = not bool(file.get_value("sky", "puddles_simple", false))
	rain_indoors = bool(file.get_value("sky", "rain_indoors", true))
	puddle_reflections = bool(file.get_value("sky", "puddle_reflections", false))
	reflections_low = bool(file.get_value("sky", "puddle_reflections_low", false))
	# (Performance mode, one switch until 2026-12-25: what it did, in the settings it became.)
	if bool(file.get_value("sky", "performance", false)):
		cloud_detail = 2
		cloud_shading = 0
		clouds_below = 1
		puddle_detail = false
		puddle_reflections = false
	half_scale = BELOW_SCALE[clouds_below]


func _save_settings() -> void:
	var file := ConfigFile.new()
	file.load(_settings_path())
	file.set_value("rays", "strength", god_rays)
	file.set_value("sky", "cirrus", cirrus)
	file.set_value("sky", "cloudlets", cloudlets)
	if file.has_section_key("sky", "high_clouds"): file.erase_section_key("sky", "high_clouds")
	file.set_value("sky", "halos", halos)
	file.set_value("sky", "tall_clouds", tall_clouds)
	file.set_value("performance", "cloud_detail", cloud_detail)
	file.set_value("performance", "cloud_shading", cloud_shading)
	file.set_value("performance", "cloud_full_size", cloud_full_size)
	file.set_value("performance", "clouds_below", clouds_below)
	file.set_value("performance", "city_soft", city_soft)
	file.set_value("sky", "twilight", twilight)
	file.set_value("sky", "moon_haze", moon_haze)
	file.set_value("sky", "night_colours", night_mood)
	file.set_value("sky", "cloud_shadows", ground_shadows)
	file.set_value("sky", "golden_light", golden_light)
	file.set_value("sky", "day_haze", day_haze)
	file.set_value("sky", "fence_shadows", fence_shadows)
	file.set_value("sky", "overcast_light", overcast_light)
	file.set_value("sky", "ground_mist", ground_mist)
	file.set_value("sky", "mist_amount_v2", mist_amount)
	if file.has_section_key("sky", "mist_amount"): file.erase_section_key("sky", "mist_amount")
	file.set_value("sky", "weather_talk", weather_talk)
	file.set_value("sky", "night_glow", night_glow)
	file.set_value("sky", "night_glow_amount", night_glow_amount)
	file.set_value("sky", "puddles", puddles)
	file.set_value("sky", "puddles_simple", not puddle_detail)
	file.set_value("sky", "rain_indoors", rain_indoors)
	file.set_value("sky", "puddle_reflections", puddle_reflections)
	file.set_value("sky", "puddle_reflections_low", reflections_low)
	for old: String in ["performance", "changing_clouds", "lightning", "diurnal_cycle", "realistic_weather"]:
		if file.has_section_key("sky", old): file.erase_section_key("sky", old)
	DirAccess.make_dir_recursive_absolute(_settings_path().get_base_dir())
	if file.save(_settings_path()) != OK: push_warning("[better_clouds] could not save %s" % _settings_path())


## The overlay shows whenever the volumetric clouds do. It once switched off 400 m below the cloud
## base to save time, but then a mountain peak inside a cloud jumped from behind the cloud to in
## front of it as you crossed that height. From low down most pixels leave it at once (their line
## of sight never reaches the cloud layer).

func _process(delta: float) -> void:
	_level_tick(delta)
	_city_tick(delta)
	_puddle_tick(delta)
	_pony_tick(delta)
	_rain_tick(delta)
	_streak_delta = delta
	_splash_tick(delta)
	_rain_sound_tick(delta)
	if _overlays.is_empty(): return
	_sync_left -= delta
	var full := _sync_left <= 0.0
	if full: _sync_left = 0.5
	var cam := get_viewport().get_camera_3d()
	_advance_cloud_time(delta)
	for sky: Variant in _overlays.keys():
		var overlay: Variant = _overlays[sky]
		if not is_instance_valid(sky) or not is_instance_valid(overlay): continue
		_night_light(sky as Node)
		_sun_scatter(sky as Node, cam, delta)
		_sea_tint(sky as Node)
		var mat: Variant = (sky as Node).get("_sky_material")
		if not (mat is ShaderMaterial): continue
		var sky_material := mat as ShaderMaterial
		var patched: bool = sky_material.shader in _patched.values()
		_day_hold(sky as Node, sky_material, delta)
		_skip_drift(sky as Node)
		var rays: Variant = _rays.get(sky)
		if is_instance_valid(rays):
			_update_rays(sky as Node, rays as MeshInstance3D, patched and sky_material.get_shader_parameter("volume_clouds") == true, cam)
		var night: Variant = _nights.get(sky)
		if is_instance_valid(night):
			_update_night(sky as Node, night as MeshInstance3D, sky_material, cam, patched and sky_material.get_shader_parameter("volume_clouds") == true)
		if is_instance_valid(night) and (night as MeshInstance3D).visible:
			_sync_land((night as MeshInstance3D).material_override as ShaderMaterial, sky_material, full)
		var base: Variant = sky_material.get_shader_parameter("cloud_base")
		# Unset parameters read as null: the shader's default then (the game never sets cloud_base).
		if base == null and patched: base = RenderingServer.shader_get_parameter_default(sky_material.shader.get_rid(), "cloud_base")
		var on: bool = patched and sky_material.get_shader_parameter("volume_clouds") == true and cam != null and base != null
		var node := overlay as MeshInstance3D
		if on and (full or not node.visible):
			_sync(node, sky_material)
		if on:
			_lights(sky as Node, node.material_override as ShaderMaterial)
			_fog(sky as Node, node.material_override as ShaderMaterial)
			# (The day's heading shapes the cloud streets: the overlay's must match the sky's.)
			_cirrus_draw(node.material_override as ShaderMaterial)
			_set_changed(node.material_override as ShaderMaterial, "bc_halos", _halos_shown())
			_set_changed(node.material_override as ShaderMaterial, "bc_swept", snappedf(_swept(), 0.001))
			_set_changed(node.material_override as ShaderMaterial, "bc_night_glow", _night_glow_now(sky as Node))
			var air_back: Variant = sky_material.get_shader_parameter("bc_air_back") if patched else null
			if air_back != null: _set_changed(node.material_override as ShaderMaterial, "bc_air_back", air_back)
		# The sky's own clouds take the same sun and moon (not its light built-ins, in Godot's order).
		if patched: _lights(sky as Node, sky_material)
		if patched: _cirrus_draw(sky_material)
		if patched: _clouds_extra(sky_material)
		if patched: _quality(sky_material)
		if patched: _set_changed(sky_material, "bc_halos", _halos_shown())
		if patched: _set_changed(sky_material, "bc_other_halos", not _halos_shown())
		if patched: _set_changed(sky_material, "bc_night_glow", _night_glow_now(sky as Node))
		if patched:
			_forecast_tick()
			_forecast_frame(sky as Node)
			if _lab_cell != "": _lab_cell_frame()
		if patched: _diurnal(sky as Node, sky_material, sky_material.get_shader_parameter("volume_clouds") == true)
		node.visible = on
		_city_order(sky as Node, node, cam, full)
		if patched: _mask_tick(cam, sky_material, node.material_override as ShaderMaterial, on)
		# The sky leaves the clouds below the horizon to the overlay while it shows. Written only on a
		# change: every sky material write re-renders the reflection cubemap.
		if patched and sky_material.get_shader_parameter("bc_overlay_below") != on:
			sky_material.set_shader_parameter("bc_overlay_below", on)
		if full: _sync_oceans(sky_material, patched and sky_material.get_shader_parameter("volume_clouds") == true)
		_sync_terrain(ground_shadows and patched and sky_material.get_shader_parameter("volume_clouds") == true)


# --- The sun's and moon's glint on the sea --------------------------------------------------------

## The sea's light() draws a hard glint of the sun or moon with no idea of the clouds, so it shone
## under a cloud deck with the moon hidden. This copy of the sea's shader dims the glint by the
## cloud between the water and the light: a few samples of the clouds' broad shape (no puff detail)
## along the light's ray through the layer, read only where a glint is drawn.
const OCEAN_GLINT_OLD := "\tSPECULAR_LIGHT += glint * glint_strength"
const OCEAN_GLINT_NEW := "\tif (glint > 0.0) glint *= bc_glint_clouds(bc_world, normalize(mat3(INV_VIEW_MATRIX) * LIGHT));\n\tSPECULAR_LIGHT += glint * glint_strength"
const OCEAN_FRAGMENT := "void fragment() {"
## The sea ends at the camera's reach (the Draw distance setting), short of the horizon: the higher
## the eye, the further under it, a ruled line against the sky. Over the far half of that reach it
## fades out into the air under the horizon (the sky's SKY_UNDER).
const OCEAN_FADE := """
	// Better Clouds: the far sea fades into the air at the horizon.
	if (bc_sea_far > 0.0) ALPHA *= 1.0 - smoothstep(bc_sea_far * 0.45, bc_sea_far * 0.97, -VERTEX.z);
}"""
const OCEAN_HEAD := """
// Better Clouds (mod): the glint is dimmed by the clouds in front of the light.
uniform bool bc_clouds_on = false;
uniform float bc_sea_far = 0.0;   // the camera's reach (0: no fade)
varying vec3 bc_world;   // the fragment's world position (light() has no VERTEX)
%s
// How much of the light reaches the water at world point p through the clouds (1: clear).
float bc_glint_clouds(vec3 p, vec3 to_light) {
	if (!bc_clouds_on || to_light.y < 0.02) return 1.0;
	float t0 = max((bc_cloud_base - p.y) / to_light.y, 0.0);
	float t1 = (bc_cloud_base + bc_cloud_thickness * bc_span_max() - p.y) / to_light.y;
	if (t1 <= t0) return 1.0;
	float od = 0.0;
	for (int i = 0; i < 6; i++) od += bc_cloud_body(p + to_light * mix(t0, t1, (float(i) + 0.5) / 6.0));
	return exp(-od * (t1 - t0) / 6.0 * 0.009 * bc_cloud_solidity);
}

"""
## The clouds' smooth body, for the sea's and the land's shaders (their uniforms, then the function).
const CLOUD_BODY_UNIFORMS := """uniform sampler3D bc_cloud_noise : filter_linear_mipmap, repeat_enable;
uniform float bc_cloud_base = 700.0;
uniform vec4 bc_cloud_city = vec4(0.0);   // the higher bases over the mountain city (the sky's cloud_city)
uniform float bc_cloud_thickness = 650.0;
uniform float bc_cloud_shape_scale = 0.00032;
uniform vec2 bc_cloud_seed = vec2(0.0);
uniform float bc_cloud_solidity = 2.5;
uniform float bc_cloud_towers = 0.0;
uniform float bc_cloud_tower_lift = 2.5;
uniform float bc_cloud_tower_narrow = 0.12;
uniform float bc_cloud_tower_taper = 0.5;
uniform float bc_cloud_base_vary = 0.3;
uniform float bc_cloud_erosion = 0.7;
uniform float bc_cloud_base_broad = 0.45;
uniform float bc_cloud_cluster = 0.25;
uniform float bc_cloud_bands = 1.0;
uniform float bc_cloud_heading = 0.3;
// Where the body starts to count, and over how much more density it comes in full (a wide ramp:
// soft edges, about where the sky's erosion leaves the visible edge).
uniform float bc_body_cut = 0.0;
uniform float bc_body_soft = 0.1;
"""
const CLOUD_BODY := """// The clouds' smooth body at p (as the sky's cloud_density_at, without the puffs).
global uniform float bc_cloud_time;   // the clouds' change of shape (as the sky's)
// The weather on its way and the shower cells (as the sky's bc_shape_at).
global uniform vec4 bc_front;
global uniform vec4 bc_front_shape;
global uniform vec4 bc_cell_a;
global uniform vec4 bc_cell_b;
global uniform vec4 bc_cell_c;
global uniform vec4 bc_cell_d;
const float BC_CELL_LIFT = 5.0;   // (the sky's bc_cell_lift)
float bc_span_max() {
	float m = 1.0 + bc_cloud_towers * bc_cloud_tower_lift + bc_cloud_base_broad;
	return bc_cloud_towers > 0.0 && bc_cell_a.w + bc_cell_b.w + bc_cell_c.w + bc_cell_d.w > 0.0 ? max(m, 1.0 + BC_CELL_LIFT + bc_cloud_base_broad) : m;
}
float bc_city_rise(vec2 xz) {
	if (bc_cloud_city.w <= 0.0) return 0.0;
	return max(bc_cloud_city.z - bc_cloud_base, 0.0) * (1.0 - smoothstep(bc_cloud_city.w, bc_cloud_city.w + 1500.0, distance(xz, bc_cloud_city.xy)));
}
float bc_cell_one(vec2 xz, vec4 c) {
	return c.w > 0.0 ? c.w * (1.0 - smoothstep(c.z * 0.4, c.z, distance(xz, c.xy))) : 0.0;
}
float bc_cell_at(vec2 xz) {
	if (bc_cell_a.w + bc_cell_b.w + bc_cell_c.w + bc_cell_d.w <= 0.0) return 0.0;
	return max(max(bc_cell_one(xz, bc_cell_a), bc_cell_one(xz, bc_cell_b)), max(bc_cell_one(xz, bc_cell_c), bc_cell_one(xz, bc_cell_d)));
}
vec3 bc_shape_at(vec2 xz, float cell) {
	vec3 s = sky_cloud_shape;
	if (bc_front.w > 0.0) s = mix(s, bc_front_shape.xyz, smoothstep(bc_front.z - bc_front.w, bc_front.z + bc_front.w, dot(xz - sky_eye.xz, bc_front.xy)));
	if (cell > 0.0) s = mix(s, max(s, vec3(0.8, 2.0, 0.8)), cell);
	return s;
}
float bc_cloud_body(vec3 p) {
	float hb = (p.y - bc_cloud_base - bc_city_rise(p.xz)) / bc_cloud_thickness;
	if (hb < 0.0 || hb > bc_span_max()) return 0.0;
	vec3 q = p + vec3(sky_cloud_offset.x, 0.0, sky_cloud_offset.y);
	vec2 wq = q.xz * bc_cloud_shape_scale * 0.18 + bc_cloud_seed;
	float cell = bc_cell_at(p.xz);
	vec3 shape3 = bc_shape_at(p.xz, cell);
	float weather = texture(bc_cloud_noise, vec3(wq, 0.37)).r;
	float cluster = texture(bc_cloud_noise, vec3(wq * 0.31 + vec2(0.71, 0.23), 0.19)).r;
	float bands = 0.0;
	if (bc_cloud_bands > 0.0) {
		bands = smoothstep(0.58, 0.75, cluster) * bc_cloud_bands;
		float bh = bc_cloud_heading * 6.2832 + 0.5;
		vec2 ba = vec2(cos(bh), sin(bh));
		float streets = texture(bc_cloud_noise, vec3(dot(wq, ba) * 0.3 + 0.37, dot(wq, vec2(-ba.y, ba.x)) * 1.5 + 0.81, 0.53)).r;
		weather = mix(weather, streets + (weather - 0.5) * 0.35, bands);
	}
	weather += ((cluster - 0.5) * 2.0 - 0.06) * bc_cloud_cluster;
	float cover = smoothstep(1.0 - shape3.x - 0.12, 1.0 - shape3.x + 0.18, weather);
	if (cover <= 0.0) return 0.0;
	if (bc_cloud_base_broad > 0.0) {
		hb -= texture(bc_cloud_noise, vec3(wq * 0.9 + vec2(0.53, 0.17), 0.53)).r * bc_cloud_base_broad;
		if (hb < 0.0) return 0.0;
	}
	float tower = 0.0;
	float tw = 0.5;
	if (bc_cloud_towers > 0.0) {
		tw = texture(bc_cloud_noise, vec3(wq * 1.7 + vec2(0.29, 0.61), 0.71)).r;
		tower = smoothstep(0.42, 0.75, tw) * smoothstep(0.3, 0.8, cover) * bc_cloud_towers * (1.0 - bands);
	}
	tower = max(tower, bc_cloud_towers > 0.0 ? cell : 0.0);
	float span = 1.0 + max(tower * bc_cloud_tower_lift, bc_cloud_towers > 0.0 ? cell * BC_CELL_LIFT * mix(0.45, 1.0, smoothstep(0.3, 0.7, tw)) : 0.0);
	if (hb > span) return 0.0;
	float h = hb / span;
	float top = mix(0.35, 1.0, cover) * mix(1.0, 0.6, bands);
	vec3 sp = q * bc_cloud_shape_scale + vec3(bc_cloud_seed.x, 0.0, bc_cloud_seed.y);
	float ev = bc_cloud_time * bc_cloud_shape_scale;
	vec3 spa = sp - vec3(0.35, 0.25, 0.2) * ev;
	float n2 = texture(bc_cloud_noise, (sp - vec3(-0.45, 0.3, 0.35) * ev) * 2.7 + vec3(0.13)).r;
	float lift = n2 * bc_cloud_base_vary;
	float profile = smoothstep(lift, lift + 0.14, hb) * (1.0 - smoothstep(top * mix(0.55, bc_cloud_tower_taper, tower), top, h));
	if (profile <= 0.0) return 0.0;
	float shape = texture(bc_cloud_noise, spa).r * 0.62 + n2 * 0.26 + texture(bc_cloud_noise, (sp - vec3(0.3, 0.4, -0.6) * ev) * 7.3 + vec3(0.41)).r * 0.12;
	float lump_mix = smoothstep(0.7, 0.95, shape3.x);
	float lumps = lump_mix > 0.0 ? mix(1.0, 0.55 + texture(bc_cloud_noise, spa * 1.9 + vec3(0.7)).r * 0.9, lump_mix) : 1.0;
	float d = shape * profile * cover * lumps - (0.52 - shape3.x * 0.25) + bc_cloud_erosion * 0.02 + lump_mix * 0.2 * profile
		- tower * bc_cloud_tower_narrow * smoothstep(0.15, 1.0, h);
	return smoothstep(bc_body_cut, bc_body_cut + bc_body_soft, d) * 1.6 * shape3.y;
}

"""
const OCEAN_GLOBALS := ["sky_eye", "sky_cloud_offset", "sky_cloud_shape"]
const OCEAN_GLOBAL_TYPES := ["vec3", "vec2", "vec3"]
## Sea parameter <- sky material parameter.
const OCEAN_SYNC := {
	&"bc_cloud_noise": &"cloud_noise_even", &"bc_cloud_base": &"cloud_base", &"bc_cloud_thickness": &"cloud_thickness",
	&"bc_cloud_city": &"cloud_city", &"bc_cloud_shape_scale": &"cloud_shape_scale", &"bc_cloud_seed": &"cloud_seed",
	&"bc_cloud_solidity": &"cloud_solidity", &"bc_cloud_towers": &"cloud_towers",
	&"bc_cloud_tower_lift": &"cloud_tower_lift", &"bc_cloud_tower_narrow": &"cloud_tower_narrow",
	&"bc_cloud_tower_taper": &"cloud_tower_taper", &"bc_cloud_base_vary": &"cloud_base_vary",
	&"bc_cloud_erosion": &"cloud_erosion", &"bc_cloud_base_broad": &"cloud_base_broad",
	&"bc_cloud_cluster": &"cloud_cluster",
	&"bc_cloud_bands": &"cloud_bands", &"bc_cloud_heading": &"bc_cirrus_heading",
}


var sea_fade := true

func _on_ocean(ocean: Node) -> void:
	_oceans.append(ocean)
	ocean.tree_exiting.connect(func() -> void: _oceans.erase(ocean), CONNECT_ONE_SHOT)
	_sync_left = 0.0
	var mat: Variant = ocean.get("material")
	if not (mat is ShaderMaterial): return
	var material := mat as ShaderMaterial
	var original := material.shader
	if original == null or original in _ocean_patched.values(): return
	if not _ocean_patched.has(original): _ocean_patched[original] = _patch_ocean(original)
	var shader: Variant = _ocean_patched[original]
	if shader == null: return
	_ocean_swapped[ocean] = original
	_set_shader(material, shader as Shader)
	ocean.tree_exiting.connect(func() -> void: _ocean_swapped.erase(ocean), CONNECT_ONE_SHOT)
	_sync_left = 0.0


## A copy of the sea's shader whose glint sees the clouds, or null when its light() is not the one
## this mod knows.
func _patch_ocean(original: Shader) -> Shader:
	var code := original.code.replace("\r\n", "\n")
	var at := code.find("\n" + OCEAN_FRAGMENT)
	if at < 0 or code.count(OCEAN_GLINT_OLD) != 1 or code.count(OCEAN_FRAGMENT) != 1:
		print("[better_clouds] the sea's shader differs here; its glint stays as it is")
		return null
	var globals := ""
	for i in OCEAN_GLOBALS.size():
		if code.find("global uniform %s %s;" % [OCEAN_GLOBAL_TYPES[i], OCEAN_GLOBALS[i]]) < 0:
			globals += "global uniform %s %s;\n" % [OCEAN_GLOBAL_TYPES[i], OCEAN_GLOBALS[i]]
	code = code.substr(0, at) + "\n" + OCEAN_HEAD % (CLOUD_BODY_UNIFORMS + globals + CLOUD_BODY) + code.substr(at + 1)
	code = code.replace(OCEAN_GLINT_OLD, OCEAN_GLINT_NEW)
	code = code.replace(OCEAN_FRAGMENT, OCEAN_FRAGMENT + "
	bc_world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;")
	# (At fragment()'s end: its closing brace is the first at the start of a line.)
	var close := code.find("\n}", code.find("\n" + OCEAN_FRAGMENT))
	if close >= 0 and code.contains("ALPHA = "): code = code.substr(0, close) + OCEAN_FADE + code.substr(close + 2)
	var shader := Shader.new()
	shader.code = code
	var names := shader.get_shader_uniform_list().map(func(u: Dictionary) -> String: return str(u.name))
	if not "bc_cloud_base" in names:
		printerr("[better_clouds] the sea's patched shader did not compile; its glint stays as it is")
		return null
	return shader


## The sea reflects the fog's colour (sky_tint), read in its own _process. The game writes that colour
## four times a second, and the sea then read it before this mod had put the moonlit haze back
## (_moon_haze): one frame in the game's colour each time, and the far sea flickered. It gets the
## frame's final colour here.
func _sea_tint(sky: Node) -> void:
	var env: Variant = sky.get("environment")
	if not (env is Environment): return
	for ocean: Node in _oceans:
		if not is_instance_valid(ocean) or not ocean.is_inside_tree(): continue
		var world := ocean.get_viewport().world_3d
		if world == null or world.environment != env: continue
		var mat: Variant = ocean.get("material")
		if mat is ShaderMaterial and (mat as ShaderMaterial).get_shader_parameter("sky_tint") is Color:
			_set_changed(mat as ShaderMaterial, "sky_tint", (env as Environment).fog_light_color)


func _sync_oceans(sky_material: ShaderMaterial, clouds_on: bool) -> void:
	for ocean: Variant in _ocean_swapped.keys():
		if not is_instance_valid(ocean): continue
		var mat: Variant = (ocean as Node).get("material")
		if not (mat is ShaderMaterial): continue
		var sea := mat as ShaderMaterial
		if sea.get_shader_parameter("bc_clouds_on") != clouds_on: sea.set_shader_parameter("bc_clouds_on", clouds_on)
		var cam := get_viewport().get_camera_3d()
		_set_changed(sea, "bc_sea_far", cam.far if clouds_on and sea_fade and cam != null else 0.0)
		if not clouds_on: continue
		for name: StringName in OCEAN_SYNC:
			var value: Variant = sky_material.get_shader_parameter(OCEAN_SYNC[name])
			if value == null: value = RenderingServer.shader_get_parameter_default(sky_material.shader.get_rid(), OCEAN_SYNC[name])
			if value != null and value != sea.get_shader_parameter(name): sea.set_shader_parameter(name, value)


## The sky material's cloud and palette settings, copied when they change (twice a second).
# --- Rivers and lakes at night ---------------------------------------------------------------------

## The rivers, lakes and canals (the toon water shader) stayed a vivid royal blue at night, the
## brightest colour in a moonlit scene; the land pass draws before them, so Night colours could not
## reach them. A copy of their shader takes the same night grade: some of the colour goes
## (night_water_desat) and it takes a cool grey-blue tint, by the same night amount as the land.
## The toon water (fountains, older game versions' rivers) and the inland water (rivers, lakes and
## canals since game 0.3.3): the same fragment ending.
const WATER_SHADERS := ["res://addons/godotshaders/toon_water.gdshader", "res://world/water/inland_water.gdshader"]
## (0.3.3: ALBEDO straight from final_color; 0.4 nightlies: premultiplied, divided back by its alpha.
## The grade is linear in the colour, so it applies the same to either.)
const WATER_ALBEDOS := ["\n    ALBEDO = final_color.rgb;", "\n    ALBEDO = final_color.rgb / max(final_color.a, 0.0001);"]
const WATER_FRAGMENT := "\nvoid fragment() {"
## Globals (added here at run time): how much of the night grade (0 by day), and the tint (rgb)
## with how much colour goes (a).
const WATER_HEAD := """
// Better Clouds: the night's grade (main.gd sets it; 0 by day).
global uniform float bc_night_water;
global uniform vec4 bc_night_water_tint;
"""
const WATER_GRADE := """
    if (bc_night_water > 0.0) {
        float bc_l = dot(final_color.rgb, vec3(0.2126, 0.7152, 0.0722));
        vec3 bc_c = mix(final_color.rgb, vec3(bc_l), bc_night_water_tint.a) * bc_night_water_tint.rgb;
        final_color.rgb = mix(final_color.rgb, bc_c, bc_night_water);
    }"""
var night_water_desat := 0.75
var night_water_tint := Color(0.78, 0.86, 1.0)
## Every water material shares its shader resource (loaded by path), so the code is changed in
## place and put back when the mod is switched off: shader -> its own code.
var _water_codes: Dictionary = {}
var _water_night := -1.0
var _water_tint := Vector4.ZERO
static var _water_globals := false

func _patch_water() -> void:
	for path: String in WATER_SHADERS:
		if not ResourceLoader.exists(path): continue
		var shader := load(path) as Shader
		if shader == null or _water_codes.has(shader): continue
		var code := shader.code.replace("
", "
")
		var albedo := ""
		for anchor: String in WATER_ALBEDOS:
			if code.count(anchor) == 1: albedo = anchor
		if albedo == "" or code.count(WATER_FRAGMENT) != 1:
			print("[better_clouds] %s differs here; it keeps its own colours at night" % path.get_file())
			continue
		# Once a run (the list of globals can only be read in the editor).
		if not _water_globals:
			_water_globals = true
			RenderingServer.global_shader_parameter_add(&"bc_night_water", RenderingServer.GLOBAL_VAR_TYPE_FLOAT, 0.0)
			RenderingServer.global_shader_parameter_add(&"bc_night_water_tint", RenderingServer.GLOBAL_VAR_TYPE_VEC4, Vector4(1, 1, 1, 0))
		_water_codes[shader] = shader.code
		code = code.replace(WATER_FRAGMENT, "
" + WATER_HEAD + WATER_FRAGMENT)
		shader.code = code.replace(albedo, WATER_GRADE + albedo)
		print("[better_clouds] %s takes the night's colours" % path.get_file())


func _unpatch_water() -> void:
	for shader: Variant in _water_codes.keys():
		if is_instance_valid(shader): (shader as Shader).code = _water_codes[shader]
	_water_codes.clear()
	_water_night = -1.0


func _sync_water(night: float) -> void:
	var tint := Vector4(night_water_tint.r, night_water_tint.g, night_water_tint.b, night_water_desat)
	if _water_codes.is_empty() or (night == _water_night and tint == _water_tint): return
	_water_night = night
	_water_tint = tint
	RenderingServer.global_shader_parameter_set(&"bc_night_water", night)
	RenderingServer.global_shader_parameter_set(&"bc_night_water_tint", tint)


# --- Realistic weather ---------------------------------------------------------------------------

## Realistic weather (always on; the lab can turn it off): the weather comes from forecast.gd's systems
## (fair spells, fronts, showers, thunderstorm days, fog mornings) instead of the game's random
## picks every few minutes. The game still shows it all (rain, snow, sounds, ponies sheltering): the
## mod pins the game's weather (Weather._pinned, as its --weather test option does) to the forecast's
## kind and changes it when the forecast does, blending as the game does; after a jump of the clock
## (sleep, a loaded save) straight to the hour's weather. The systems also pick each day's kind for
## the Diurnal Cycle (which then runs whatever its own switch) and how much cirrus and mid-level
## cloud there is. A weather set by someone else (the F2 key, the console, another mod) holds for
## FC_HOLD_HOURS game hours before the forecast takes over again; while someone else pins the
## weather (the lab, the --weather option, a mod), the forecast stands aside. Switched off, the game
## picks its own weather again from a few minutes later.
const FORECAST := preload("res://mods/better_clouds/forecast.gd")
const FC_HOLD_HOURS := 3.0
var realistic_weather := true
## The game blends a change of weather over 45 real seconds and moves the cloud cover a whole
## step in a minute: the sky greyed over before rain in under a minute. The forecast's changes
## blend over game hours instead (_fc_blend_hours): the sky greys over steadily through the hours
## before rain sets in (forecast.gd run_up), a cold front's burst comes in quickly, the clearing after it takes most of
## an hour, fog thickens and lifts over an hour or so. Each frame the game's own blend and cover are
## set to how far along the change is.
const FC_GAME_BLEND := 45.0
var _fc_blend: Dictionary = {}
## The wind (from forecast.gd's systems): the clouds drift the way the system's wind blows (the
## game draws a new heading every day), at its strength (times the game's own, gusts and all),
## turning and changing over about FC_WIND_TURN real seconds.
const FC_WIND_TURN := 60.0
var _fc_drift_game := 0.0     # the game's drift speed for the day (its heading is replaced)
var _fc_drift_written := Vector2.INF
var _fc: RefCounted = FORECAST.new()
var _fc_on := false          # pinning the game's weather now
var _fc_kind := ""           # the kind the mod last gave the game
var _fc_hold_until := -1.0   # game hours: a weather set by someone else holds until then
var _fc_clock := -1.0
var _fc_now: Dictionary = {}
var _fc_logged := ""
var _fc_aside := false
var _fc_left := 0.0
## (The lab: BETTER_CLOUDS_LAB_FORECAST=<days> logs the forecast's weather over that many days.)
var _fc_sim_days := int(OS.get_environment("BETTER_CLOUDS_LAB_FORECAST")) if OS.has_environment("BETTER_CLOUDS_LAB_FORECAST") else 0

var _fc_ready := false        # its systems are laid out for the game's seasons

func set_realistic_weather(on: bool) -> void:
	realistic_weather = on
	_save_settings()
	if not on:
		_forecast_release()
		if is_instance_valid(_weather_talk): _weather_talk.call("withdraw")
	_diu_days.clear()


## Four times a second: the forecast's weather for the hour, given to the game when it changes.
func _forecast_tick() -> void:
	_fc_left -= get_process_delta_time()
	if _fc_left > 0.0: return
	_fc_left = 0.25
	var weather: Node = get_tree().get_first_node_in_group("weather")
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if weather == null or tod == null or not weather.has_method("force") or not weather.has_method("_change"):
		return
	if not realistic_weather:
		_forecast_release()
		return
	# (Not until the world is loaded: its save holds the seed.)
	if not is_instance_valid(Mods.game): return
	_forecast_setup(weather)
	_fc_ready = true
	# Pinned by someone else (the --weather option, the lab, another mod): stand aside until it's let go.
	var pinned := str(weather.get("_pinned"))
	if pinned != "" and (not _fc_on or pinned != _fc_kind):
		if _fc_on:
			_fc_on = false
			_diu_days.clear()
			_forecast_view_clear()
		if not _fc_aside: print("[better_clouds] realistic weather: the weather is pinned to %s elsewhere; standing aside" % pinned)
		_fc_aside = true
		return
	_fc_aside = false
	var t := _clock(tod)
	var jump := _fc_clock < 0.0 or absf(t - _fc_clock) > 0.5
	_fc_clock = t
	if _fc_sim_days > 0:
		print("[better_clouds] forecast, %d days:\n%s" % [_fc_sim_days, _fc.simulate(_fc_sim_days)])
		_fc_sim_days = 0
	var w: Dictionary = _fc.at(t)
	_fc_now = w
	# (A jump of the clock: the wind is the hour's at once.)
	if jump: _fc_drift_written = Vector2.INF
	var kind := str(weather.get("kind"))
	# Changed by someone else (F2, the console, another mod): theirs holds for a while.
	if _fc_on and kind != _fc_kind and _fc_hold_until < 0.0:
		_fc_hold_until = t + FC_HOLD_HOURS
		print("[better_clouds] realistic weather: %s set elsewhere; the forecast resumes in %.0f game hours" % [kind, FC_HOLD_HOURS])
	if _fc_hold_until >= 0.0:
		if t < _fc_hold_until and t > _fc_hold_until - FC_HOLD_HOURS - 0.5: return
		_fc_hold_until = -1.0
	if not _fc_on:
		_fc_on = true
		_diu_days.clear()
	# (A jump out of a build-up: its half-grown sky goes at once.)
	var left_run_up := jump and _fc_blend.has("from")
	if jump: _fc_blend = {}
	var run: Dictionary = _fc.run_up(t)
	if not run.is_empty() and _fc_blend.get("start") != run.start:
		# The long build-up to rain: the sky is as far along it as the hour is, also after a skip.
		_fc_kind = str(w.kind)
		weather.set("_pinned", _fc_kind)
		if jump: weather.call("force", run.from, true)
		weather.call("_change", _fc_kind, true)
		_fc_blend = {"start": run.start, "hours": run.hours, "from": run.from, "from_shape": run.get("from_shape"), "to": run.shape, "since": -1.0 if jump else t}
		if run.has("light"): _fc_light(weather, run.light)
		_fc_run_up_off = Vector3.ZERO
		var sky: Node = get_tree().get_first_node_in_group("sky_controller")
		var now: Variant = sky.get("_cloud_now") if sky != null else null
		if not jump and now is Vector3: _fc_run_up_off = (now as Vector3) - _fc_run_up_shape(sky, weather, t)
	elif kind != str(w.kind) or _fc_kind != str(w.kind) or left_run_up:
		_fc_kind = str(w.kind)
		weather.set("_pinned", _fc_kind)
		# A jump of the clock (or the switch just on, or a loaded save): the hour's weather at once.
		var from := str(weather.get("kind"))
		if jump:
			weather.call("force", _fc_kind, true)
			_fc_blend = {}
		else:
			var sky: Node = get_tree().get_first_node_in_group("sky_controller")
			var now: Variant = sky.get("_cloud_now") if sky != null else null
			weather.call("_change", _fc_kind, true)
			var hours := _fc_blend_hours(from, _fc_kind, str(w.label))
			var per_hour := float(weather.call("_seconds_per_game_hour")) if weather.has_method("_seconds_per_game_hour") else 75.0
			# (Never quicker than the game's own blend.)
			_fc_blend = {"start": t, "hours": hours, "cover": now} if now is Vector3 and hours * per_hour > FC_GAME_BLEND else {}
	# (The pin gone with the weather as it should be: back on, or the game's own timer ends the rain.)
	if str(weather.get("_pinned")) == "": weather.set("_pinned", _fc_kind)
	if not _fc_blend.has("from"): _fc_rain_sky(weather, t, jump)
	var line := "%s (%s, cirrus %.2f, alto %.2f, %s day)" % [w.kind, w.label, float(w.cirrus), float(w.alto), _fc.day_type(floori(_clock(tod) / 24.0))]
	if str(w.label) + str(w.kind) != _fc_logged:
		_fc_logged = str(w.label) + str(w.kind)
		print("[better_clouds] realistic weather: ", line)


## While it rains the clouds and the daylight go by the rain itself (rain_level.gd sky), not by the game's one sky
## for each kind of weather: a light day's stays broken and bright, a downpour's packs up as it comes on. Written
## into what the game is blending to, so its own easing carries it, and a change of weather starts from there.
func _fc_rain_sky(weather: Node, t: float, jump: bool) -> void:
	if not str(weather.get("kind")) in ["rain", "drizzle", "storm", "hail"]: return
	var shape: Variant = _level.call("sky", _fc, int(_fc.get("weather_seed")), t)
	var to: Variant = weather.get("_to")
	if not (shape is Vector3 and to is Dictionary): return
	var sh := shape as Vector3
	(to as Dictionary)["clouds"] = [snappedf(sh.x, 0.002), snappedf(sh.y, 0.005), snappedf(sh.z, 0.005)]
	_fc_light(weather, _fc.light_for(sh))
	if not jump: return
	weather.call("_apply_sky")
	var sky: Node = get_tree().get_first_node_in_group("sky_controller")
	if sky != null and sky.has_method("snap_clouds"): sky.call("snap_clouds")


## The sun and the overcast (x, y) the weather is changing to; at once if it has done so.
func _fc_light(weather: Node, light: Vector2) -> void:
	var to: Variant = weather.get("_to")
	var params: Variant = weather.get("params")
	if not (to is Dictionary and params is Dictionary): return
	for part: Array in [["sun", light.x], ["overcast", light.y]]:
		(to as Dictionary)[part[0]] = snappedf(float(part[1]), 0.005)
		if float(weather.get("_blend")) >= 1.0: (params as Dictionary)[part[0]] = to[part[0]]


## A build-up's cloud shape (cover, density, darkness) at hour t: steadily from the one weather's to
## the other's (a clear sky's own cover is the day's, so it carries on from the fair-day cloud).
var _fc_run_up_off := Vector3.ZERO   # what the sky differed by when it began (eased out)
func _fc_run_up_shape(sky: Node, weather: Node, t: float) -> Vector3:
	var kinds: Dictionary = (weather.get_script() as Script).get_script_constant_map().get("KINDS", {})
	var ends: Array[Vector3] = []
	for k: String in [str(_fc_blend.from), _fc_kind]:
		var c: Array = (kinds.get(k, {}) as Dictionary).get("clouds", [-1.0, 1.0, 0.0])
		var goal: Variant = sky.get("_cloud_goal")
		ends.append(goal if float(c[0]) < 0.0 and goal is Vector3 else Vector3(float(c[0]), float(c[1]), float(c[2])))
	if _fc_blend.from_shape is Vector3: ends[0] = _fc_blend.from_shape
	ends[1] = _fc_blend.to
	var out := ends[0].lerp(ends[1], clampf((t - float(_fc_blend.start)) / float(_fc_blend.hours), 0.0, 1.0))
	if float(_fc_blend.since) >= 0.0: out += _fc_run_up_off * (1.0 - smoothstep(0.0, 1.0, t - float(_fc_blend.since)))
	return out


## How long (game hours) a change from one weather to the next takes.
func _fc_blend_hours(from: String, to: String, label: String) -> float:
	const WET_KINDS := ["rain", "drizzle", "storm", "snow", "blizzard", "hail", "sunshower"]
	if label == "shower" or (from in WET_KINDS and label == "showery"): return 0.2
	if from == "gathering": return 0.4
	if label == "dull" and to in WET_KINDS: return 0.3   # (over within the hour)
	if from in WET_KINDS and to in WET_KINDS: return 0.3
	if to in ["fog", "mist"]: return 1.0
	if from in ["fog", "mist"]: return 1.2
	if from in WET_KINDS: return 0.8
	if to == "cloudy": return 1.5
	return 1.0


## Every frame: the change of weather's progress, and the wind.
func _forecast_frame(sky: Node) -> void:
	if not _fc_on: return
	var weather: Node = get_tree().get_first_node_in_group("weather")
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if weather == null or tod == null: return
	var t := _clock(tod)
	if not _fc_blend.is_empty():
		var f := clampf((t - float(_fc_blend.start)) / float(_fc_blend.hours), 0.0, 1.0)
		var to: Variant = weather.get("_to")
		if _fc_blend.has("from") and str(weather.get("kind")) == _fc_kind:
			weather.set("_blend", minf(f, 0.999))
			sky.set("_cloud_now", _fc_run_up_shape(sky, weather, t))
		elif f >= 1.0 or str(weather.get("kind")) != _fc_kind or not (to is Dictionary):
			_fc_blend = {}
		else:
			weather.set("_blend", f)
			var c: Array = (to as Dictionary).get("clouds", [-1.0])
			var goal: Variant = sky.get("_cloud_goal")
			var target: Variant = goal if float(c[0]) < 0.0 else Vector3(float(c[0]), float(c[1]), float(c[2]))
			if target is Vector3: sky.set("_cloud_now", (_fc_blend.cover as Vector3).lerp(target, smoothstep(0.0, 1.0, f)))
	# The wind: the system's heading at the game's day speed, and its strength.
	if _fc_now.is_empty(): return
	var drift: Variant = sky.get("_cloud_drift_day")
	if drift is Vector2:
		if not (drift as Vector2).is_equal_approx(_fc_drift_written): _fc_drift_game = (drift as Vector2).length()
		var from := deg_to_rad(float(_fc_now.wind_from))
		# (Toward where it blows: a wind from the west carries the clouds east.)
		var want := -Vector2(sin(from), cos(from)) * _fc_drift_game
		var now := want if _fc_drift_written == Vector2.INF else (drift as Vector2).lerp(want, 1.0 - exp(-get_process_delta_time() / (FC_WIND_TURN / 3.0)))
		_fc_drift_written = now
		sky.set("_cloud_drift_day", now)
	var params: Variant = weather.get("params")
	var gust := float((params as Dictionary).get("gust", 0.0)) if params is Dictionary else 0.0
	sky.set("_cloud_wind", (1.0 + gust * 3.0) * float(_fc_now.wind))
	_forecast_view(t)


## The weather on its way, seen in the sky (the sky's bc_front and bc_cell_a..d): the game's cloud
## shape is one for the whole sky, so a front greyed it from horizon to horizon at once and a
## shower was a full overcast. Now a front's grey deck (or the clear sky behind a cold front)
## comes in from the horizon the wind blows from, its edge passing overhead as the rain starts;
## showers and thunderstorms are tall heaps of cloud, drifting with the
## wind and over you (or past a few kilometres off) as the forecast has them.
const FC_VIEW_GLOBALS: Array[StringName] = [&"bc_front", &"bc_front_shape", &"bc_cell_a", &"bc_cell_b", &"bc_cell_c", &"bc_cell_d"]
var _fc_front := Vector4.ZERO
var _fc_front_shape := Vector4.ZERO
var _fc_cells: Array[Vector4] = [Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]
var _fc_view_info: Dictionary = {}     # front and cells, from the forecast four times a second
var _fc_view_clock := -1.0
var _fc_anchor: Dictionary = {}        # cell key -> where the eye was when it was first seen
var _fc_view_shown := false
var _fc_view_logged := -1

func _forecast_view(t: float) -> void:
	if _fc_hold_until >= 0.0:
		_forecast_view_clear()
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var eye := Vector2(cam.global_position.x, cam.global_position.z)
	if absf(t - _fc_view_clock) > 0.5: _fc_anchor.clear()   # (a jump of the clock: start afresh)
	if _fc_view_info.is_empty() or absf(t - _fc_view_clock) > 0.02:
		_fc_view_clock = t
		_fc_view_info = {"front": _fc.front(t), "cells": _fc.cells(t)}
	# The front: its edge from reach metres out to overhead as its rain starts (and on past).
	var fr: Dictionary = _fc_view_info.front
	_fc_front = Vector4.ZERO
	if not fr.is_empty():
		var a := deg_to_rad(float(fr.from))
		var d := float(fr.reach) * (float(fr.edge_t) - t) / float(fr.approach)
		# Faded in at first sight (from the horizon) and out an hour after it passes.
		var fade := smoothstep(0.0, 0.3, (t - (float(fr.edge_t) - float(fr.approach))) / float(fr.approach)) * (1.0 - smoothstep(0.5, 1.0, t - float(fr.edge_t)))
		if fade > 0.0:
			_fc_front = Vector4(sin(a), cos(a), d, float(fr.width))
			var sh: Vector3 = fr.shape
			_fc_front_shape = Vector4(sh.x, sh.y, sh.z, 0.0)
			# (Fading: the deck thins toward the game's sky.)
			_fc_front.w = float(fr.width) / maxf(fade, 0.05)
			_fc_front.z = d + float(fr.width) * (1.0 - fade) * 6.0
	# The cells: each drifts downwind through its middle (beside the eye where it was first seen),
	# raining on it for its span; it builds over the hours before and dies away after.
	var list: Array = []
	for c in _fc_view_info.cells:
		var key := str(c.key)
		if not _fc_anchor.has(key): _fc_anchor[key] = eye
		var mid := float(c.mid)
		var span := float(c.span)
		var away := absf(t - mid)
		var grow := 1.0 - smoothstep(span * 0.5 + 0.2, span * 0.5 + 0.2 + (float(c.build) if t < mid else 2.3), away)
		if grow <= 0.0: continue
		var a := deg_to_rad(float(c.from))
		var from_dir := Vector2(sin(a), cos(a))
		var r := float(c.radius)
		var speed := 1.2 * r / maxf(span, 0.3)   # metres a game hour: over you for its span
		var at: Vector2 = (_fc_anchor[key] as Vector2) + Vector2(-from_dir.y, from_dir.x) * float(c.side) - from_dir * speed * (t - mid)
		list.append(Vector4(at.x, at.y, r, float(c.strength) * grow))
	for key in _fc_anchor.keys():
		if not _fc_view_info.cells.any(func(c: Dictionary) -> bool: return str(c.key) == key): _fc_anchor.erase(key)
	list.sort_custom(func(x: Vector4, y: Vector4) -> bool: return x.w > y.w)
	for i in 4: _fc_cells[i] = list[i] if i < list.size() else Vector4.ZERO
	_fc_view_shown = true
	if OS.has_environment("BETTER_CLOUDS_LAB") and floori(t * 4.0) != _fc_view_logged:
		_fc_view_logged = floori(t * 4.0)
		var eye3 := cam.global_position
		var parts := PackedStringArray()
		for c in _fc_cells: if c.w > 0.0: parts.append("cell %.0f m @%.0f° r%.0f w%.2f" % [Vector2(c.x, c.y).distance_to(eye), fposmod(rad_to_deg(atan2(c.x - eye.x, c.y - eye.y)), 360.0), c.z, c.w])
		print("[better_clouds] view %.2f: front %s; %s (eye %s)" % [t, str(_fc_front) if _fc_front.w > 0.0 else "-", ", ".join(parts), eye3])
	RenderingServer.global_shader_parameter_set(&"bc_front", _fc_front)
	RenderingServer.global_shader_parameter_set(&"bc_front_shape", _fc_front_shape)
	for i in 4: RenderingServer.global_shader_parameter_set(FC_VIEW_GLOBALS[2 + i], _fc_cells[i])


## (The lab: BETTER_CLOUDS_LAB_CELL "metres,bearing,radius,strength[;...]": cells that far from the
## camera, whatever the weather.)
var _lab_cell := OS.get_environment("BETTER_CLOUDS_LAB_CELL")
func _lab_cell_frame() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null: return
	var list := _lab_cell.split(";")
	for i in 4:
		var v := Vector4.ZERO
		if i < list.size():
			var p := list[i].split(",")
			var a := deg_to_rad(float(p[1]))
			v = Vector4(cam.global_position.x + sin(a) * float(p[0]), cam.global_position.z + cos(a) * float(p[0]), float(p[2]), float(p[3]))
		_fc_cells[i] = v
		RenderingServer.global_shader_parameter_set(FC_VIEW_GLOBALS[2 + i], v)


func _forecast_view_clear() -> void:
	_fc_front = Vector4.ZERO
	for i in 4: _fc_cells[i] = Vector4.ZERO
	_fc_view_info = {}
	_fc_anchor.clear()
	if not _fc_view_shown: return
	_fc_view_shown = false
	for g in FC_VIEW_GLOBALS: RenderingServer.global_shader_parameter_set(g, Vector4.ZERO)


## The CPU copies (for _body_at: the cloud shadows on the land and the clouds the mod measures).
func _fc_cell_at(xz: Vector2) -> float:
	var best := 0.0
	for c in _fc_cells:
		if c.w <= 0.0: continue
		best = maxf(best, c.w * (1.0 - smoothstep(c.z * 0.4, c.z, xz.distance_to(Vector2(c.x, c.y)))))
	return best


func _fc_shape_at(xz: Vector2, cell: float, shape: Vector3) -> Vector3:
	if _fc_front.w > 0.0:
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		var eye := Vector2(cam.global_position.x, cam.global_position.z) if cam != null else Vector2.ZERO
		var f := smoothstep(_fc_front.z - _fc_front.w, _fc_front.z + _fc_front.w, (xz - eye).dot(Vector2(_fc_front.x, _fc_front.y)))
		shape = shape.lerp(Vector3(_fc_front_shape.x, _fc_front_shape.y, _fc_front_shape.z), f)
	if cell > 0.0: shape = shape.lerp(shape.max(Vector3(0.8, 2.0, 0.8)), cell)
	return shape


## The forecast is this world's (not the one of a world just left).
func _forecast_current() -> bool:
	return _fc_ready and is_instance_valid(Mods.game) and is_instance_valid(_seed_for) and _seed_for == Mods.game


## The game's seasons (their length and the F1 offset) and its Weather frequency setting.
func _forecast_setup(weather: Node) -> void:
	var state: Variant = weather.call("_seasons") if weather.has_method("_seasons") else null
	var frequency := float(weather.call("_frequency")) if weather.has_method("_frequency") else 1.0
	if state is Node and (state as Node).has_method("season"):
		var key := "%s %s" % [str((state as Node).call("season_days")) if (state as Node).has_method("season_days") else "?", str((state as Node).call("season", 0))]
		# (By its id, looked up each time: the forecast outlives the world it was laid out for, and a call on the
		# old world's node while a save loaded took the whole game down. "" when it is gone.)
		var id := (state as Node).get_instance_id()
		_fc.setup(func(day: int) -> String:
			var node := instance_from_id(id)
			return str(node.call("season", day)) if node != null else "", frequency, key, _weather_seed())
	else:
		var id := weather.get_instance_id()
		_fc.setup(func(_day: int) -> String:
			var node := instance_from_id(id)
			return str(node.get("season")) if node != null else "", frequency, "fixed", _weather_seed())


## Each world has its own weather: a seed drawn when the mod first sees the world (a new game, or a
## save from before the mod), kept in the save (Mods.state). 0 off a world (the title screen).
var _seed_for: Node = null
var _seed := 0
func _weather_seed() -> int:
	if not is_instance_valid(Mods.game): return _seed
	if _seed_for == Mods.game: return _seed
	var state: Dictionary = Mods.state(ID)
	var saved: Variant = state.get("weather_seed")
	if saved is int or saved is float:
		_seed = int(saved)
		print("[better_clouds] this world's weather: its own seed, kept in the save")
	else:
		_seed = randi_range(1, 2147483646)
		state["weather_seed"] = _seed
		Mods.save_changed()
		print("[better_clouds] this world's weather: a new seed")
	_seed_for = Mods.game
	_diu_days.clear()
	# (Another world, or a save loaded again: its weather at once, with nothing held over from the last one. Its
	# weather is not pinned yet, and one that came back as another kind counted as set by somepony else.)
	_fc_clock = -1.0
	_fc_on = false
	_fc_kind = ""
	_fc_hold_until = -1.0
	_fc_blend = {}
	return _seed


## The game picks its own weather again (a few minutes from now).
func _forecast_release() -> void:
	if not _fc_on: return
	_fc_on = false
	_fc_kind = ""
	_fc_hold_until = -1.0
	_fc_now = {}
	_fc_blend = {}
	_fc_drift_written = Vector2.INF
	_forecast_view_clear()
	_day_wind.clear()
	_diu_days.clear()
	var weather: Node = get_tree().get_first_node_in_group("weather") if is_inside_tree() else null
	# The game picks its own weather on its next frame (as at the end of any spell). Left to its
	# timer, the forecast's last sky stayed: a grey "gathering" one leads nowhere on its own here,
	# as the game never queued the rain it comes before (player report, 2026-12-14).
	if weather != null:
		weather.set("_pinned", "")
		if "_queued" in weather: weather.set("_queued", "")
		weather.set("_next_change", 0.0)
	print("[better_clouds] realistic weather off: the game picks its own weather again")


# --- Diurnal Cycle ----------------------------------------------------------------------------------

## Diurnal Cycle (always on; the lab can turn it off). The game gives each day one random cover and keeps it
## from dawn to dusk. On fair days real cumulus follow the sun: the morning sky is clear or holds
## a few flat puffs, the clouds grow wider and taller toward mid-afternoon (on some days into
## towers) while their bases rise, and they flatten and thin out through the evening. Every day
## draws its own character (DIURNAL_KINDS, weighted by the season), strength and timing, and a
## slow wander in game hours on top, so no two days run alike. How much of the afternoon's cloud
## lingers into the night is drawn too (big banks under the moon on some nights, flat on others).
## The night blends from one day's evening state into the next day's morning over the small hours:
## at midnight the game drew a new cover for the day and the clouds changed at once (a clear sky at
## 23:59 was partly cloudy at 0:00; player report, 2026-12-08), so the game's draw for any day is
## worked out here (_game_day_cover) and the days on either side are known in advance.
## Everything is worked out from the calendar day and the hour, so after a nap or a loaded save the
## sky is what it would have been at that hour (a jump of the clock snaps the clouds to it), and it
## keeps to game hours whatever the day length. The weather comes first: the game picks it as
## before (the odds of rain and storms are untouched). Under a clear sky the cycle sets the cover
## and the clouds' height; under cloudy, windy, misty skies or a sunshower only their height (the
## weather sets the cover); while rain gathers on a towering day the towers build; in rain, storms,
## hail, snow and fog it steps aside. Switched off, the game's sky comes back as it was.
var diurnal := true
## How much of each kind of day's least cover applies (DIURNAL_KINDS least: morning, the day's height).
var diurnal_least := 1.0
## Per character: the cover at night and at the day's height (times the day's own cover), the
## clouds' depth and tower height at night and at the day's height (times the shader's), and how
## far the bases rise by mid-afternoon (metres); and how much of the day's clouds may linger into
## the night (0: the night's own flat, thin cloud; 1: the afternoon's towers and all; one draw a day).
const DIURNAL_KINDS := {
	"fair":     {"least": [0.3, 0.44], "cover": [0.7, 1.2], "thick": [0.7, 1.15], "tower": [0.25, 0.65], "lift": 260.0, "linger": [0.1, 0.75]},
	"building": {"least": [0.26, 0.46], "cover": [0.65, 1.35], "thick": [0.7, 1.3], "tower": [0.3, 1.0], "lift": 380.0, "linger": [0.35, 1.0]},
	"settled":  {"least": [0.34, 0.4], "cover": [0.95, 1.05], "thick": [0.75, 0.9], "tower": [0.15, 0.25], "lift": 120.0, "linger": [0.0, 0.4]},
	# (Realistic weather only: a day of sun and cloud, half the sky covered through its middle.)
	"partly":   {"least": [0.4, 0.53], "cover": [0.9, 1.0], "thick": [0.8, 1.1], "tower": [0.25, 0.55], "lift": 240.0, "linger": [0.2, 0.8]},
	"blue":     {"least": [0.2, 0.32], "cover": [0.5, 0.75], "thick": [0.7, 1.0], "tower": [0.2, 0.45], "lift": 300.0, "linger": [0.05, 0.6]},
}
const DIURNAL_SEASONS := {
	"spring": {"fair": 3.0, "building": 1.5, "settled": 1.5, "blue": 1.5},
	"summer": {"fair": 3.0, "building": 3.0, "settled": 1.0, "blue": 2.0},
	"autumn": {"fair": 2.5, "building": 0.7, "settled": 3.0, "blue": 1.5},
	"winter": {"fair": 1.5, "building": 0.2, "settled": 4.0, "blue": 1.5},
}
## The weathers whose cover the cycle leaves to the weather but whose clouds it still shapes.
const DIURNAL_SHAPE_ONLY := ["cloudy", "windy", "mist", "sunshower"]
const DIURNAL_PARAMS := [&"cloud_thickness", &"cloud_tower_lift", &"cloud_base"]
## How quickly the clouds' height follows (real seconds); the cover follows at the game's own pace.
const DIURNAL_EASE := 20.0
## (The lab: the hour's draw of the day's character, by name; empty: the day's own.)
var _diurnal_force := OS.get_environment("BETTER_CLOUDS_LAB_DIURNAL")
var _diurnal_linger_force := OS.get_environment("BETTER_CLOUDS_LAB_LINGER")
## Calendar day -> its draw and states (_diu_day), for the day before, today and the next.
var _diu_days: Dictionary = {}
var _diu_replica_ok := true
var _diu_cover := -1.0            # the day's own cover (the game's), and what the mod last wrote
var _diu_cover_written := Vector3(-1.0, -1.0, -1.0)
var _diu_ctrl_day := -999
var _diu_shape := Vector3(NAN, NAN, NAN)   # thickness and tower multipliers, base lift (eased)
var _diu_clock := -1.0
var _diu_written: Dictionary = {}
var _diu_defaults: Dictionary = {}
var _diu_logged := ""

func set_diurnal(on: bool) -> void:
	diurnal = on
	_save_settings()


## The day's character: its kind, strength, timing, and how much of the afternoon's cloud lingers
## into the night, from the calendar day.
func _diurnal_draw(day: int, season: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("better clouds diurnal %d %d" % [_weather_seed(), day])
	var weights: Dictionary = DIURNAL_SEASONS.get(season, DIURNAL_SEASONS["spring"])
	var total := 0.0
	for k: String in weights: total += float(weights[k])
	var pick := rng.randf() * total
	var kind := "fair"
	for k: String in weights:
		pick -= float(weights[k])
		if pick <= 0.0:
			kind = k
			break
	# Realistic weather: the day's kind comes from the weather system over it.
	if _fc_on: kind = _fc.day_type(day)
	if not _diurnal_force.is_empty() and DIURNAL_KINDS.has(_diurnal_force): kind = _diurnal_force
	var d := {"kind": kind, "amp": rng.randf_range(0.7, 1.15), "rise": rng.randf_range(7.2, 9.4),
		"peak": rng.randf_range(13.2, 15.8), "fade": rng.randf_range(5.5, 7.5)}
	var kd: Dictionary = DIURNAL_KINDS[kind]
	d.linger = rng.randf_range(float(kd.linger[0]), float(kd.linger[1]))
	if not _diurnal_linger_force.is_empty(): d.linger = float(_diurnal_linger_force)
	return d


## The game's own cover for a calendar day (sky_controller _update_volume_clouds, its fifth draw).
## Checked against the game's on every new day; if a game update changes it, the cover the game
## set is used instead.
func _game_day_cover(day: int) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("clouds" + str(day))
	rng.randf(); rng.randf(); rng.randf(); rng.randf_range(2.0, 6.0)
	return rng.randf_range(0.28, 0.62)


## A day's three states, as [cover, depth, tower, base lift]: M the morning (and the small hours
## before it), P the day's height, E what is left in the evening and the night after.
func _diu_day(day: int, season: String) -> Dictionary:
	if _diu_days.has(day): return _diu_days[day]
	var d := _diurnal_draw(day, season)
	var k: Dictionary = DIURNAL_KINDS[d.kind]
	var amp := float(d.amp)
	var base := _game_day_cover(day) if _diu_replica_ok else _diu_cover
	# (The least cover: on the game's thinnest days the sky stood almost empty, player report
	# 2026-12-14: "clear days could do with a few more lazy clouds around".)
	var least: Array = k.least
	var m := [maxf(base * float(k.cover[0]), float(least[0]) * diurnal_least), float(k.thick[0]), float(k.tower[0]), 0.0]
	var p := [maxf(base * (1.0 + (float(k.cover[1]) - 1.0) * amp), float(least[1]) * diurnal_least), 1.0 + (float(k.thick[1]) - 1.0) * amp,
		minf(float(k.tower[1]) * lerpf(0.85, 1.0, amp), 1.0), float(k.lift) * amp]
	var l := float(d.linger)
	# The cover lingers less than the clouds' size: the evening thins the field, but the big
	# clouds that are left keep their height.
	d.M = m
	d.P = p
	d.E = [lerpf(m[0], p[0], l * 0.6), lerpf(m[1], p[1], l), lerpf(m[2], p[2], l), p[3] * l * 0.6]
	_diu_days[day] = d
	for old: int in _diu_days.keys():
		if absi(old - day) > 2: _diu_days.erase(old)
	return d


## Part i of the clouds at hour h of a day: from the night (blending from the last evening's
## state to this morning's over the small hours, so midnight is not a step) up to the day's height
## (lag hours later than the cover for the clouds' size) and back down to the evening's state,
## which blends into the next morning's over the night.
func _diu_value(day: int, h: float, season: String, i: int, lag: float) -> float:
	var d := _diu_day(day, season)
	var rise := float(d.rise) + lag * 0.5
	var peak := float(d.peak) + lag
	var top := float(d.P[i])
	if h <= peak:
		var low := lerpf(float(_diu_day(day - 1, season).E[i]), float(d.M[i]), smoothstep(-3.0, 5.0, h))
		return lerpf(low, top, smoothstep(rise - 0.5, peak, h))
	var night := lerpf(float(d.E[i]), float(_diu_day(day + 1, season).M[i]), smoothstep(21.0, 29.0, h))
	# (Done by 23:30, so the evening meets the next day's small hours at midnight.)
	return lerpf(top, night, smoothstep(peak + 0.5, minf(peak + float(d.fade) + lag, 23.5), h))


## A slow wander in game hours (smoothed value noise, a knot every 2.5 hours), -1..1.
func _diurnal_wander(t_hours: float, salt: int) -> float:
	var x := t_hours / 2.5
	var i := floori(x)
	var f := x - float(i)
	f = f * f * (3.0 - 2.0 * f)
	var a := float(hash(Vector2i(i, salt)) % 2001) / 1000.0 - 1.0
	var b := float(hash(Vector2i(i + 1, salt)) % 2001) / 1000.0 - 1.0
	return lerpf(a, b, f)


func _diurnal_default(mat: ShaderMaterial, name: StringName) -> float:
	if not _diu_defaults.has(name):
		var v: Variant = RenderingServer.shader_get_parameter_default(mat.shader.get_rid(), name)
		_diu_defaults[name] = float(v) if v is float or v is int else 0.0
	return float(_diu_defaults[name])


func _diurnal(sky: Node, mat: ShaderMaterial, clouds_on: bool) -> void:
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if tod == null: return
	var day := floori(_clock(tod) / 24.0)
	var h := _clock(tod) - float(day) * 24.0
	var ctrl_day: Variant = sky.get("_cloud_day")
	var goal: Variant = sky.get("_cloud_goal")
	if not (goal is Vector3): return
	# The day's own cover, as the game sets it (on a new day, or before the mod has written): it
	# should be what _game_day_cover works out; if not, the game's is used from then on.
	if ctrl_day != _diu_ctrl_day or _diu_cover < 0.0 or not (goal as Vector3).is_equal_approx(_diu_cover_written):
		_diu_cover = (goal as Vector3).x
		if ctrl_day != _diu_ctrl_day and ctrl_day is int and _diu_replica_ok and absf(_game_day_cover(int(ctrl_day)) - _diu_cover) > 0.002:
			_diu_replica_ok = false
			_diu_days.clear()
			print("[better_clouds] diurnal cycle: the game's daily cover is not the one expected; using the game's own")
		_diu_ctrl_day = int(ctrl_day) if ctrl_day is int else -1
		if not _diu_replica_ok: _diu_days.clear()
	var weather: Node = get_tree().get_first_node_in_group("weather")
	var kind := str(weather.get("kind")) if weather != null else "clear"
	var season := str(weather.get("season")) if weather != null else "spring"
	var today := _diu_day(day, season)
	var t := float(day) * 24.0 + h
	# (Realistic weather runs the cycle whatever its own switch: the systems pick each day's kind.)
	var on := (diurnal or _fc_on) and clouds_on
	# The cover (a clear sky only uses it: the weather sets its own).
	var cover := _diu_cover
	if on:
		cover = clampf(_diu_value(day, h, season, 0, 0.0) + 0.04 * _diurnal_wander(t, 7193), 0.1, 0.8)
	var want := Vector3(snappedf(cover, 0.001), (goal as Vector3).y, (goal as Vector3).z)
	if not (goal as Vector3).is_equal_approx(want):
		sky.set("_cloud_goal", want)
	_diu_cover_written = want
	# The clouds' depth, towers and bases (they peak an hour after the cover).
	var target := Vector3(1.0, 1.0, 0.0)
	if on and not (kind in ["clear", "gathering"] + DIURNAL_SHAPE_ONLY):
		# (Rain out of a broken sky: those are the day's clouds too.)
		var to: Variant = weather.get("_to")
		var c: Variant = (to as Dictionary).get("clouds") if to is Dictionary and kind in ["rain", "drizzle"] else null
		on = c is Array and float((c as Array)[0]) < 0.68
	if on:
		var thick := _diu_value(day, h, season, 1, 1.0) + 0.05 * _diurnal_wander(t, 7200)
		var tower := _diu_value(day, h, season, 2, 1.0)
		var lift := _diu_value(day, h, season, 3, 0.5)
		# Rain gathering on a towering day: the towers build whatever the hour, by day.
		if kind == "gathering" and today.kind == "building" and h > 9.0 and h < 20.0:
			thick = maxf(thick, 1.2)
			tower = 1.0
		target = Vector3(clampf(thick, 0.5, 1.4), clampf(tower, 0.1, 1.0), lift)
	# A jump of the clock (sleep, a loaded save, an hour's skip with the developer's [ and ] keys):
	# straight to the new hour's clouds (2026-12-09: easing the skips hid the day's changes, and
	# skipping through the day to watch them is the point). The seed is still held over midnight.
	var jump := _diu_clock >= 0.0 and absf(t - _diu_clock) > DIURNAL_JUMP
	_diu_clock = t
	# (And on the first frame: a loaded save or the mod switched on shows the hour's sky at once.)
	if jump or is_nan(_diu_shape.x):
		_diu_shape = target
		if (diurnal or _fc_on) and clouds_on and sky.has_method("snap_clouds"):
			sky.call("snap_clouds")
			# (The snap runs the game's day change at once: keep the held seed over midnight, this frame.)
			_day_hold(sky, mat, 0.0)
	else:
		_diu_shape = _diu_shape.lerp(target, 1.0 - exp(-get_process_delta_time() / DIURNAL_EASE))
	var state := "%s %s %.2f linger %.2f" % [today.kind, kind, float(today.amp), float(today.linger)] if on else "off (%s)" % kind
	if state != _diu_logged:
		_diu_logged = state
		print("[better_clouds] diurnal cycle: ", state)
	if not clouds_on: return
	var values := {
		&"cloud_thickness": _diurnal_default(mat, &"cloud_thickness") * _diu_shape.x,
		&"cloud_tower_lift": _diurnal_default(mat, &"cloud_tower_lift") * _diu_shape.y,
		&"cloud_base": _diurnal_default(mat, &"cloud_base") + _diu_shape.z,
	}
	# Written only on a real change (every write re-renders the sky's reflection map).
	for name: StringName in values:
		var v := float(values[name])
		var step := 2.0 if name == &"cloud_base" else _diurnal_default(mat, name) * 0.004
		if _diu_written.has(name) and absf(v - float(_diu_written[name])) < step: continue
		_diu_written[name] = v
		mat.set_shader_parameter(name, v)


## Back to the game's own sky (the mod switched off).
func _diurnal_restore() -> void:
	for sky: Variant in _swapped.keys():
		if not is_instance_valid(sky): continue
		var goal: Variant = (sky as Node).get("_cloud_goal")
		if _diu_cover >= 0.0 and goal is Vector3: (sky as Node).set("_cloud_goal", Vector3(_diu_cover, (goal as Vector3).y, (goal as Vector3).z))
		var mat: Variant = (sky as Node).get("_sky_material")
		if mat is ShaderMaterial:
			for name: StringName in DIURNAL_PARAMS: (mat as ShaderMaterial).set_shader_parameter(name, null)
		# The game eases its cover to the goal over a minute or more: show its own sky at once.
		if (sky as Node).has_method("snap_clouds"): (sky as Node).call("snap_clouds")
	_diu_written.clear()


# --- The clock -------------------------------------------------------------------------------------

## Game hours since day 0, as the mod counts them. The developer's ] key wraps the hour from 23 to 0
## without moving the calendar day on (and [ from 0 back to 23), so the clock read 23 hours back:
## the clouds, the weather and the Diurnal Cycle jumped to the day before's (player report,
## 2026-12-14: "skipping time past midnight causes the clouds to change instantly sometimes"). A
## wrap of the hour within the same calendar day counts here as the clock carrying on across
## midnight, for the rest of the run.
var _clk_raw := -1.0
var _clk_day := -1
var _clk_shift := 0.0
var _clk_frame := -1
var _clk_t := 0.0

func _clock(tod: Object) -> float:
	var frame := Engine.get_process_frames()
	if frame == _clk_frame: return _clk_t
	_clk_frame = frame
	var day := int(tod.get("day"))
	var raw := float(day) * 24.0 + fposmod(float(tod.get("hours")), 24.0)
	if _clk_raw >= 0.0 and day == _clk_day:
		if raw - _clk_raw < -12.0: _clk_shift += 24.0
		elif raw - _clk_raw > 12.0: _clk_shift -= 24.0
	_clk_raw = raw
	_clk_day = day
	_clk_t = raw + _clk_shift
	return _clk_t


# --- Midnight ------------------------------------------------------------------------------------

## The game draws a new cloud_seed and wind heading for every calendar day, so at midnight the whole
## cloud field was swapped for a different one in a single frame and the wind turned at once (player
## report, 2026-12-08: "the clouds change suddenly at midnight"). The clouds keep the seed they
## were drawn with until the clock jumps (sleep, a loaded save) or the sky is first seen; the wind
## turns to the new day's heading over a couple of minutes. The seed drives only the noise's place,
## so the clouds still change from day to day: the wind carries the field tens of kilometres a day.
const DIURNAL_JUMP := 0.5      # game hours between two frames that snap the day's cloud shape
const DAY_HOLD_JUMP := 2.0      # game hours between two frames that count as a jump of the clock
const DAY_WIND_TURN := 45.0     # real seconds for the wind to settle on the new day's heading
var _day_seed: Dictionary = {}   # sky -> [the seed shown, the game's latest]
var _day_wind: Dictionary = {}   # sky -> [the drift written, the game's latest]
var _day_clock := -1.0

func _day_hold(sky: Node, mat: ShaderMaterial, delta: float) -> void:
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if tod == null: return
	var t := _clock(tod)
	var jump := _day_clock < 0.0 or absf(t - _day_clock) > DAY_HOLD_JUMP
	_day_clock = t
	var sv: Variant = mat.get_shader_parameter("cloud_seed")
	if sv is Vector2:
		var held: Array = _day_seed.get(sky, [])
		if held.is_empty() or jump:
			_day_seed[sky] = [sv, sv]
		elif sv != held[0]:
			# The game drew a new day's seed without a jump of the clock: keep the old one.
			_day_seed[sky] = [held[0], sv]
			mat.set_shader_parameter("cloud_seed", held[0])
	var dv: Variant = sky.get("_cloud_drift_day")
	# (Realistic weather sets the wind itself.)
	if dv is Vector2 and not _fc_on:
		var wind: Array = _day_wind.get(sky, [])
		if wind.is_empty() or jump:
			_day_wind[sky] = [dv, dv]
			return
		var goal: Vector2 = wind[1]
		if dv != wind[0]: goal = dv   # the game's new day's wind
		var now: Vector2 = (wind[0] as Vector2).lerp(goal, 1.0 - exp(-delta / (DAY_WIND_TURN / 3.0)))
		if now.distance_to(goal) < 0.01: now = goal
		_day_wind[sky] = [now, goal]
		if now != dv: sky.set("_cloud_drift_day", now)


## The game moves its clouds only by real seconds of wind, so skipping hours (the developer's [ and ]
## keys, sleep) left the same clouds overhead; with the Diurnal Cycle off (it is, in every weather
## but clear and gathering) nothing about them changed at all (player report, 2026-12-10: "fog
## froze my clouds, even when I skip ahead hours"). On a jump of the clock the clouds drift (and
## change) by what the wind would have done over the play time skipped.
const SKIP_DRIFT_JUMP := 0.25   # game hours between two frames that count as a skip
var _skip_clock := -1.0

func _skip_drift(sky: Node) -> void:
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if tod == null: return
	var t := _clock(tod)
	var was := _skip_clock
	_skip_clock = t
	if was < 0.0 or absf(t - was) < SKIP_DRIFT_JUMP: return
	_skip_weather(t - was)
	var drift: Variant = sky.get("_cloud_drift_day")
	var wind: Variant = sky.get("_cloud_wind_now")
	var offset: Variant = sky.get("_cloud_offset")
	if not (drift is Vector2 and wind is float and offset is Vector2): return
	# Play seconds the skip stood for (the game's hour is day_length_minutes * 60 / 24 seconds).
	var seconds := (t - was) * float((tod as Object).get("day_length_minutes")) * 60.0 / 24.0
	sky.set("_cloud_offset", (offset as Vector2) + (drift as Vector2) * maxf(float(wind), 0.0) * seconds)
	if _clouds_change() and change_rate > 0.0: _cloud_time += seconds * maxf(float(wind), 0.0) * change_rate
	print("[better_clouds] clock skipped %.1f h: the clouds drift %.0f m" % [t - was, (drift as Vector2).length() * maxf(float(wind), 0.0) * absf(seconds)])


## The game's own weather (Realistic weather off) changes on a timer in real seconds, so skipped
## hours never counted: one grey sky stayed through a whole skipped day (player report,
## 2026-12-14). A skip forward takes the play time it stood for off the timer. (Jumps of more
## than a day are a loaded save, which brings its own timer.)
func _skip_weather(hours: float) -> void:
	if _fc_on or hours <= 0.0 or hours > 24.0: return
	var weather: Node = get_tree().get_first_node_in_group("weather")
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if weather == null or tod == null or str(weather.get("_pinned")) != "": return
	var left: Variant = weather.get("_next_change")
	if left is float: weather.set("_next_change", float(left) - hours * float((tod as Object).get("day_length_minutes")) * 60.0 / 24.0)


## The game's own seed and wind back (the mod switched off).
func _day_hold_restore() -> void:
	for sky: Variant in _day_seed.keys():
		if not is_instance_valid(sky): continue
		var mat: Variant = (sky as Node).get("_sky_material")
		if mat is ShaderMaterial: (mat as ShaderMaterial).set_shader_parameter("cloud_seed", _day_seed[sky][1])
	for sky: Variant in _day_wind.keys():
		if is_instance_valid(sky): (sky as Node).set("_cloud_drift_day", _day_wind[sky][1])
	_day_seed.clear()
	_day_wind.clear()
	_day_clock = -1.0


# --- Ground mist ------------------------------------------------------------------------------------

## Low mist in the land pass: lying in the low ground and over the rivers before sunrise, thinner on
## clear nights, burnt off by mid-morning, and gone under a grey or rainy sky. It lies a metre under
## the low ground of each place (from the ground map below: the lowest ground within a cell or two,
## narrow cuts such as a river's bed filled, smoothed), so it pools in the valleys and lies thin over
## the fields wherever the player stands. It never lies more than MIST_CLIMB metres over the lowest
## ground of the place (about the 40th percentile within MIST_VALLEY cells), so a mountain or a hill keeps it at its foot and its slopes and
## shelves stay clear, while a gently tilted plain keeps it all over. (It once lay at one level for
## the whole view, from the ground around the player: from a hill the town below lay under tens of
## metres of it. Then it followed a mountain's side up, the low ground of each place climbing with
## the slope; player reports, 2026-12-08.) Vars, for the lab.
var ground_mist := true
## The mist slider: 100% is what was 25% (2026-12-09: thicker, its eye-level edge showed; at a
## quarter it has the look without the line). The density at 100% is mist_density * MIST_FULL.
const MIST_OLD_FULL := 0.25
const MIST_FULL := MIST_OLD_FULL / 0.85
const MIST_AMOUNT_DEFAULT := 0.75
var mist_amount := MIST_AMOUNT_DEFAULT
var mist_dawn := 1.0
var mist_night := 0.6
var mist_density := 0.012
var mist_sink := 1.0
var mist_bright := 1.3
var mist_moon := 0.25
var mist_sun := 0.6
## At night the mist's colour goes mist_night_tint of the way to MIST_NIGHT_TINT (at its own
## brightness, times mist_night_bright).
const MIST_NIGHT_TINT := Vector3(0.52, 0.64, 1.0)
var mist_night_tint := 0.7
var mist_night_bright := 0.8
var _mist_level := NAN
var _mist_ground := NAN
var _mist_sink_used := NAN
var _mist_ground_left := 0
const MIST_CLIMB := 15.0
const MIST_VALLEY := 10
const MIST_VALLEY_LOW := 0.4

## The ground around the player, GROUND_CELLS of GROUND_CELL metres (the terrain's height once a
## cell): r the mist's low ground, g and b the land's slope (its normal's x and z, for the clouds'
## shade: none on slopes turned away from the light), a 1 where the ground was loaded. Built over a
## second or so of frames, again when the player is GROUND_MAP_MOVE from its middle or the terrain
## loads new regions.
const GROUND_CELLS := 96
const GROUND_CELL := 64.0
const GROUND_MAP_MOVE := 800.0
var _ground_map: ImageTexture
## The ground itself, a little smoothed (the mist hugs it: bc_mist_hug).
var _ground_raw: ImageTexture
var _ground_rect := Vector4.ZERO
var _ground_centre := Vector2(INF, INF)
var _ground_building := false
var _ground_stale := false
var _ground_terrain: Object


## How much mist there is now, from the hour (and the weather).
func _mist_now(overcast: float) -> float:
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if tod == null: return 0.0
	var h := fposmod(float((tod as Object).get("hours")), 24.0)
	var m := 0.0
	if h >= 20.0: m = mist_night * smoothstep(20.5, 22.5, h)
	elif h < 4.0: m = mist_night
	elif h < 6.5: m = lerpf(mist_night, mist_dawn, smoothstep(4.0, 5.5, h))
	else: m = mist_dawn * (1.0 - smoothstep(6.5, 8.0, h))
	return m * (1.0 - smoothstep(0.35, 0.8, overcast))


func _ground_map_update(cam: Camera3D) -> void:
	var terrain: Object = WorldTerrain.instance
	if terrain == null or not is_instance_valid(terrain): return
	if terrain != _ground_terrain:
		_ground_terrain = terrain
		_ground_stale = true
		if terrain.has_signal("regions_loaded"):
			terrain.connect("regions_loaded", _on_ground_regions)
	if _ground_building: return
	var at := Vector2(cam.global_position.x, cam.global_position.z)
	if not _ground_stale and _ground_centre.distance_to(at) < GROUND_MAP_MOVE: return
	_ground_stale = false
	_build_ground_map(terrain, at.snapped(Vector2(GROUND_CELL, GROUND_CELL)))


func _on_ground_regions(_locations: Array) -> void:
	_ground_stale = true


func _build_ground_map(terrain: Object, centre: Vector2) -> void:
	_ground_building = true
	var n := GROUND_CELLS
	var origin := centre - Vector2.ONE * (float(n) * GROUND_CELL * 0.5)
	var hs := PackedFloat32Array()
	hs.resize(n * n)
	var sum := 0.0
	var count := 0
	for z in n:
		for x in n:
			var h := float(terrain.call("height_at", Vector3(origin.x + (x + 0.5) * GROUND_CELL, 0.0, origin.y + (z + 0.5) * GROUND_CELL)))
			hs[z * n + x] = h
			if is_finite(h):
				sum += h
				count += 1
		if z % 8 == 7:
			await get_tree().process_frame
			if not is_inside_tree() or not is_instance_valid(terrain):
				_ground_building = false
				return
	if count == 0:
		_ground_building = false
		return
	# The slope, from the heights as they are (none where a neighbour was not loaded).
	var px := PackedFloat32Array()
	px.resize(n * n * 4)
	for z in n:
		var z0 := maxi(z - 1, 0)
		var z1 := mini(z + 1, n - 1)
		for x in n:
			var x0 := maxi(x - 1, 0)
			var x1 := mini(x + 1, n - 1)
			var hx0: float = hs[z * n + x0]
			var hx1: float = hs[z * n + x1]
			var hz0: float = hs[z0 * n + x]
			var hz1: float = hs[z1 * n + x]
			if is_finite(hx0) and is_finite(hx1) and is_finite(hz0) and is_finite(hz1):
				var nrm := Vector3(-(hx1 - hx0) / (float(x1 - x0) * GROUND_CELL), 1.0, -(hz1 - hz0) / (float(z1 - z0) * GROUND_CELL)).normalized()
				var i := (z * n + x) * 4
				px[i + 1] = nrm.x
				px[i + 2] = nrm.z
				px[i + 3] = 1.0
		if z % 32 == 31:
			await get_tree().process_frame
			if not is_inside_tree():
				_ground_building = false
				return
	# Ground not loaded (beyond the terrain's window) takes the mean: none of it is drawn.
	var mean := sum / float(count)
	for i in hs.size():
		if not is_finite(hs[i]): hs[i] = mean
	# The ground as it is, evened over a cell each way: the mist's floor is never more than a
	# little below it (a valley's floor, tens of metres under a town on a rise, put the top of a mist
	# deep enough to fill the valley at eye height in the town: a level roof overhead).
	var raw := hs
	for axis in 2:
		raw = await _ground_pass(raw, n, 1, 2, axis)
		if raw.is_empty():
			_ground_building = false
			return
	# Narrow cuts filled (a cell's max, then min), then the lowest ground within two cells, smoothed.
	for pass_i: Array in [[1, 1], [1, 0], [2, 0], [2, 2], [2, 2]]:
		for axis in 2:
			hs = await _ground_pass(hs, n, int(pass_i[0]), int(pass_i[1]), axis)
			if hs.is_empty():
				_ground_building = false
				return
	# Kept within MIST_CLIMB of the valley's floor: a low ground of the place (MIST_VALLEY_LOW of the
	# way up the ground within MIST_VALLEY cells along x, then along z; smoothed). Not the lowest: a
	# lake's or the sea's bed set it tens of metres down, and the mist left the fields and the town.
	var valley := hs
	for pass_i: Array in [[MIST_VALLEY, 3], [3, 2]]:
		for axis in 2:
			valley = await _ground_pass(valley, n, int(pass_i[0]), int(pass_i[1]), axis)
			if valley.is_empty():
				_ground_building = false
				return
	for i in hs.size():
		px[i * 4] = minf(hs[i], valley[i] + MIST_CLIMB)
	var img := Image.create_from_data(n, n, false, Image.FORMAT_RGBAF, px.to_byte_array())
	var raw_img := Image.create_from_data(n, n, false, Image.FORMAT_RF, raw.to_byte_array())
	if _ground_raw == null or _ground_raw.get_width() != n: _ground_raw = ImageTexture.create_from_image(raw_img)
	else: _ground_raw.update(raw_img)
	if _ground_map == null or _ground_map.get_width() != n: _ground_map = ImageTexture.create_from_image(img)
	else: _ground_map.update(img)
	var size := float(n) * GROUND_CELL
	_ground_rect = Vector4(origin.x, origin.y, 1.0 / size, 1.0 / size)
	_ground_centre = centre
	_ground_building = false


## One pass along an axis (0: x, 1: z) over r cells each side: 1 max, 0 min, 2 mean, 3 the value
## MIST_VALLEY_LOW of the way up. Waits a frame every few rows (fewer, the wider the pass); empty if
## the mod left meanwhile.
func _ground_pass(src: PackedFloat32Array, n: int, r: int, mode: int, axis: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n * n)
	var rows := maxi((40 if mode == 3 else 80) / (2 * r + 1), 2)
	var window := PackedFloat32Array()
	window.resize(2 * r + 1)
	var pick := int(MIST_VALLEY_LOW * float(2 * r) + 0.5)
	for row in n:
		for col in n:
			if mode == 3:
				for k in range(-r, r + 1):
					var c3 := clampi(col + k, 0, n - 1)
					window[k + r] = src[row * n + c3] if axis == 0 else src[c3 * n + row]
				window.sort()
				if axis == 0: out[row * n + col] = window[pick]
				else: out[col * n + row] = window[pick]
				continue
			var v: float = 0.0
			if mode != 2: v = src[row * n + col] if axis == 0 else src[col * n + row]
			for k in range(-r, r + 1):
				var c := clampi(col + k, 0, n - 1)
				var s: float = src[row * n + c] if axis == 0 else src[c * n + row]
				if mode == 0: v = minf(v, s)
				elif mode == 1: v = maxf(v, s)
				else: v += s
			if mode == 2: v /= float(2 * r + 1)
			if axis == 0: out[row * n + col] = v
			else: out[col * n + row] = v
		if row % rows == rows - 1:
			await get_tree().process_frame
			if not is_inside_tree(): return PackedFloat32Array()
	return out


func _update_mist(sky: Node, mat: ShaderMaterial, sky_material: ShaderMaterial, cam: Camera3D, clouds_on: bool) -> void:
	if _ground_map != null:
		_set_changed(mat, "bc_mist_level", -mist_sink)
	else:
		_update_mist_level(cam)
		_set_changed(mat, "bc_mist_level", snappedf(_mist_level, 0.01))
	_mist_finish(sky, mat, sky_material, clouds_on)


## Before the map is ready: one level for the whole view, from the low ground around the eye.
func _update_mist_level(cam: Camera3D) -> void:
	# The level: the low ground around the eye (the mean of the lower half of 16 heights on two rings,
	# 40 and 120 m out, a few times a second), eased toward as it changes. The ground right under
	# the eye alone put it in a river's bed under a bridge, metres below the land around it.
	_mist_ground_left -= 1
	if _mist_ground_left <= 0:
		_mist_ground_left = 15
		var terrain: Object = WorldTerrain.instance
		if terrain != null and is_instance_valid(terrain):
			var hs: Array[float] = []
			for i in 16:
				var a := TAU * (float(i) + (0.5 if i >= 8 else 0.0)) / 8.0
				var r := 40.0 if i < 8 else 120.0
				var h := float(terrain.call("height_at", cam.global_position + Vector3(cos(a) * r, 0.0, sin(a) * r)))
				if is_finite(h): hs.append(h)
			if hs.size() >= 4:
				hs.sort()
				var sum := 0.0
				for i in hs.size() / 2: sum += hs[i]
				_mist_ground = sum / float(hs.size() / 2)
	if mist_sink != _mist_sink_used:
		_mist_sink_used = mist_sink
		_mist_level = NAN
	if is_finite(_mist_ground):
		var target := _mist_ground - mist_sink
		if is_nan(_mist_level) or absf(target - _mist_level) > 80.0: _mist_level = target
		else: _mist_level = lerpf(_mist_level, target, 1.0 - exp(-get_process_delta_time() / 20.0))
	if is_nan(_mist_level): _mist_level = cam.global_position.y - 3.0


func _mist_finish(sky: Node, mat: ShaderMaterial, sky_material: ShaderMaterial, clouds_on: bool) -> void:
	_set_changed(mat, "bc_mist_density", mist_density * mist_amount * MIST_FULL)
	var exposure := _sky_float(sky_material, &"exposure", 1.0)
	var horizon: Vector3 = _sky_palette(sky_material, clouds_on)[1]
	var col := horizon * mist_bright
	var sun_dir := Vector3.UP
	var sun_col := Vector3.ZERO
	var sun: Variant = sky.get("sun")
	var moon: Variant = sky.get("moon")
	if moon is DirectionalLight3D and (moon as DirectionalLight3D).is_visible_in_tree():
		var l := moon as DirectionalLight3D
		col += _rgb(l.light_color.srgb_to_linear()) * _game_energy(l) * mist_moon * 0.1
	if sun is DirectionalLight3D and (sun as DirectionalLight3D).is_visible_in_tree():
		var l := sun as DirectionalLight3D
		sun_dir = _smooth_light_dir(sky, l.global_basis.z.normalized(), true)
		sun_col = _rgb(l.light_color.srgb_to_linear()) * _game_energy(l) * mist_sun * smoothstep(-0.05, 0.02, sun_dir.y)
	# At night: a cool slate blue that sits in the night's own colours, not a chalky grey (the
	# horizon's colour lifted by mist_bright read as white haze over dark land), and a little dimmer.
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if tod != null and (tod as Object).has_method("sun_direction"):
		var sy: float = ((tod as Object).call("sun_direction") as Vector3).y + _sun_ahead()
		var night := 1.0 - smoothstep(-0.12, 0.0, sy)
		if night > 0.0:
			var lum := col.dot(Vector3(0.2126, 0.7152, 0.0722))
			var slate := MIST_NIGHT_TINT * (lum / MIST_NIGHT_TINT.dot(Vector3(0.2126, 0.7152, 0.0722)))
			col = col.lerp(slate * mist_night_bright, night * mist_night_tint)
	_set_changed(mat, "bc_mist_color", (col * exposure).snapped(Vector3.ONE * 0.0005))
	_set_changed(mat, "bc_mist_sun_color", (sun_col * exposure).snapped(Vector3.ONE * 0.0005))
	mat.set_shader_parameter("bc_mist_sun_dir", sun_dir)


func set_ground_mist(on: bool) -> void:
	ground_mist = on
	_save_settings()


## Settings: the night sky's glow (airglow under the stars), on or off, and its strength (0 to 2).
var night_glow := true
var night_glow_amount := 1.0

## The glow under the stars: weaker as the moon brightens (a moonlit sky is the moon's blue; the
## airglow is what is left on a dark night).
func _night_glow_now(sky: Node) -> float:
	if not night_glow: return 0.0
	var k := 0.0
	var moon: Variant = sky.get("moon")
	if moon is DirectionalLight3D and (moon as DirectionalLight3D).is_visible_in_tree():
		k = clampf(_game_energy(moon as DirectionalLight3D) / MOON_FULL_ENERGY, 0.0, 1.0)
	return snappedf(night_glow_amount * (1.0 - 0.6 * k), 0.01)


func set_night_glow(on: bool) -> void:
	night_glow = on
	_save_settings()


func set_night_glow_amount(amount: float) -> void:
	night_glow_amount = clampf(amount, 0.0, 2.0)
	_save_settings()


## Settings: the mist's intensity, 0 to 1 (its density scales with it; MIST_FULL at 1).
func set_mist_amount(amount: float) -> void:
	mist_amount = clampf(amount, 0.0, 1.0)
	_save_settings()


# --- Sky colours -----------------------------------------------------------------------------------

## A sky colour parameter as linear RGB (source_color parameters read back as Color).
func _sky_rgb(mat: ShaderMaterial, name: StringName) -> Vector3:
	var v: Variant = mat.get_shader_parameter(name)
	if v == null: v = RenderingServer.shader_get_parameter_default(mat.shader.get_rid(), name)
	if v is Color: return _rgb(v as Color)
	if v is Vector3: return v as Vector3
	return Vector3.ZERO


func _sky_float(mat: ShaderMaterial, name: StringName, fallback: float) -> float:
	var v: Variant = mat.get_shader_parameter(name)
	if v == null: v = RenderingServer.shader_get_parameter_default(mat.shader.get_rid(), name)
	return float(v) if v is float or v is int else fallback


## The sky's own gradient now (sky.gdshader), greyed under cloud as its reflection map is:
## [zenith, horizon], linear, before exposure.
func _sky_palette(sky_material: ShaderMaterial, clouds_on: bool) -> Array:
	var daylight := _sky_float(sky_material, &"daylight", 1.0)
	var golden := _sky_float(sky_material, &"golden", 0.0)
	var zenith := _sky_rgb(sky_material, &"night_zenith").lerp(_sky_rgb(sky_material, &"day_zenith"), daylight)
	var horizon := _sky_rgb(sky_material, &"night_horizon").lerp(_sky_rgb(sky_material, &"day_horizon"), daylight)
	zenith = zenith.lerp(_sky_rgb(sky_material, &"golden_zenith"), golden * daylight * 0.8)
	horizon = horizon.lerp(_sky_rgb(sky_material, &"golden_horizon"), golden * daylight)
	var cover := _sky_float(sky_material, &"cloud_coverage", 0.0) if clouds_on else 0.0
	var dark := _sky_float(sky_material, &"cloud_darkness", 0.0)
	var zg := (zenith.x + zenith.y + zenith.z) * 0.33 * lerpf(1.0, 0.55, dark)
	var hg := (horizon.x + horizon.y + horizon.z) * 0.33 * lerpf(1.0, 0.55, dark)
	return [zenith.lerp(Vector3(zg, zg, zg), cover * 0.45), horizon.lerp(Vector3(hg, hg, hg), cover * 0.45)]


# --- Cloud shadows on the land ---------------------------------------------------------------------

## The game shades the bare ground's texture under clouds by day (sky_controller LOOK_CLOUD_SHADOWS)
## with a noise of its own that drifts with the wind but does not lie under the clouds. While the
## mod's cloud shadows are on (the land pass, on everything seen), that shade is switched off here so
## nothing is shaded twice; with them off, or the volumetric clouds off, the game's noise is used.
const TERRAIN_SHADE_OLD := "\t\tfloat c_shade = smoothstep(1.0 - c_cov - .05, 1.0 - c_cov + .22, c_n) * look_cloud_shadow;"
const TERRAIN_SHADE_NEW := "\t\tfloat c_shade = (bc_clouds_on ? 0.0 : smoothstep(1.0 - c_cov - .05, 1.0 - c_cov + .22, c_n)) * look_cloud_shadow;"
const TERRAIN_FRAGMENT := "void fragment() {"
const TERRAIN_HEAD := """
// Better Clouds (mod): the land's own cloud shade is off; the mod draws the clouds' shadows.
uniform bool bc_clouds_on = false;

"""


func _on_terrain(node: Node) -> void:
	# The terrain's shader is built in its setup (the Gaea material): wait for it.
	for i in 1200:
		if not is_instance_valid(node) or not is_inside_tree(): return
		var t3d: Variant = node.get("terrain")
		if t3d is Object and is_instance_valid(t3d):
			var mat: Variant = (t3d as Object).get("material")
			if mat is Object and (mat as Object).get("shader_override") is Shader:
				var code := ((mat as Object).get("shader_override") as Shader).code
				if code.contains(TERRAIN_SHADE_OLD.strip_edges()):
					_patch_terrain(mat as Object)
					return
		await get_tree().process_frame
	print("[better_clouds] the land's shader differs here; its cloud shadows stay as they are")


func _patch_terrain(mat: Object) -> void:
	var original: Shader = mat.get("shader_override")
	if original in _terrain_patched.values(): return
	var shader: Shader = _terrain_patched.get(original)
	if shader == null:
		var code := original.code.replace("\r\n", "\n")
		if code.count(TERRAIN_SHADE_OLD) != 1 or code.count(TERRAIN_FRAGMENT) != 1 or not code.contains("v_vertex"):
			print("[better_clouds] the land's shader differs here; its cloud shadows stay as they are")
			return
		code = code.replace(TERRAIN_FRAGMENT, TERRAIN_HEAD + TERRAIN_FRAGMENT)
		code = code.replace(TERRAIN_SHADE_OLD, TERRAIN_SHADE_NEW)
		var with_puddles := PUDDLES.patch_terrain(code)
		if with_puddles.is_empty(): print("[better_clouds] the land's shader differs here; the game's own puddles stay")
		else: code = with_puddles
		shader = Shader.new()
		shader.code = code
		var names := shader.get_shader_uniform_list().map(func(u: Dictionary) -> String: return str(u.name))
		if not "bc_clouds_on" in names:
			printerr("[better_clouds] the land's patched shader did not compile; its cloud shadows stay as they are")
			return
		_terrain_patched[original] = shader
	_terrain_swapped[mat] = original
	_terrain_written.erase(mat)
	mat.set("shader_override", shader)
	_sync_left = 0.0
	print("[better_clouds] the land's own cloud shade gives way to the mod's cloud shadows")


## The land's own cloud shade: off while the mod draws the clouds' shadows.
func _sync_terrain(clouds_on: bool) -> void:
	for m: Variant in _terrain_swapped.keys():
		if not is_instance_valid(m): continue
		var mat := m as Object
		if not mat.get("shader_override") in _terrain_patched.values(): continue
		if _terrain_written.get(mat) != clouds_on:
			_terrain_written[mat] = clouds_on
			mat.call("set_shader_param", &"bc_clouds_on", clouds_on)


## The land pass's copy of the clouds' settings (twice a second, and when it shows).
func _sync_land(mat: ShaderMaterial, sky_material: ShaderMaterial, full: bool) -> void:
	if not full and mat.get_shader_parameter("bc_cloud_noise") != null: return
	for name: StringName in OCEAN_SYNC:
		var value: Variant = sky_material.get_shader_parameter(OCEAN_SYNC[name])
		if value == null: value = RenderingServer.shader_get_parameter_default(sky_material.shader.get_rid(), OCEAN_SYNC[name])
		if value != null: _set_changed(mat, name, value)


func _sync(overlay: MeshInstance3D, sky_material: ShaderMaterial) -> void:
	var mat := overlay.material_override as ShaderMaterial
	# (Cloudsdale's banks take them every frame, four materials of them: read once a frame, and handed to a material
	# only when one has changed. By devanon.)
	var frame := Engine.get_process_frames()
	if frame != _sync_frame or sky_material != _sync_for:
		_sync_frame = frame
		_sync_for = sky_material
		_sync_row = []
		for name: StringName in _synced: _sync_row.append(sky_material.get_shader_parameter(name))
	var id := mat.get_instance_id()
	if _sync_given.get(id) == _sync_row: return
	for i in _sync_row.size():
		if _sync_row[i] != null and _sync_row[i] != mat.get_shader_parameter(_synced[i]): mat.set_shader_parameter(_synced[i], _sync_row[i])
	if _sync_given.size() > 24: _sync_given.clear()   # (the banks of cities left behind)
	_sync_given[id] = _sync_row

var _sync_for: ShaderMaterial = null
var _sync_frame := -1
var _sync_row: Array = []
var _sync_given: Dictionary = {}   # material's instance id -> the row it has


## The sun and the moon for the clouds (bc_sun_* / bc_moon_*), on the overlay and on the sky.
var _lights_given: Dictionary = {}   # material's instance id -> what it has

func _lights(sky: Node, mat: ShaderMaterial) -> void:
	var lit: Array[DirectionalLight3D] = []
	for key in ["sun", "moon"]:
		var light: Variant = sky.get(key)
		if light is DirectionalLight3D and (light as DirectionalLight3D).is_visible_in_tree() 				and (light as DirectionalLight3D).sky_mode != DirectionalLight3D.SKY_MODE_LIGHT_ONLY:
			lit.append(light)
	var ws: Variant = sky.get("weather_sun")
	# (Handed to a material only when something is not what it was given last. By devanon.)
	var row: Array = [twilight, sun_sweep, ws, lit.size(), _sun_ahead() if lit.size() > 0 else 0.0]
	for l in lit: row.append_array([l.global_basis.z, l.light_color, _game_energy(l)])
	var id := mat.get_instance_id()
	if _lights_given.get(id) == row: return
	if _lights_given.size() > 24: _lights_given.clear()
	_lights_given[id] = row
	_set_changed(mat, "bc_sun_on", lit.size() > 0)
	_set_changed(mat, "bc_twilight", 1.0 if twilight else 0.0)
	# The low sun on the clouds by direction, and the Earth's shadow.
	_set_changed(mat, "bc_sun_sweep", sun_sweep if twilight else 0.0)
	_set_changed(mat, "bc_weather_sun", snappedf(float(ws), 0.001) if ws is float else 1.0)
	if lit.size() > 0:
		_set_changed(mat, "bc_sun_dir", lit[0].global_basis.z.normalized())
		_set_changed(mat, "bc_sun_ahead", _sun_ahead())
		_set_changed(mat, "bc_sun_color", _rgb(lit[0].light_color.srgb_to_linear()))
		_set_changed(mat, "bc_sun_energy", _game_energy(lit[0]))
	_set_changed(mat, "bc_moon_on", lit.size() > 1)
	if lit.size() > 1:
		_set_changed(mat, "bc_moon_dir", lit[1].global_basis.z.normalized())
		_set_changed(mat, "bc_moon_color", _rgb(lit[1].light_color.srgb_to_linear()))
		_set_changed(mat, "bc_moon_energy", _game_energy(lit[1]))


## True Night Sky's Ceremony lifts and lowers the sun by itself at dawn and dusk, in seconds, while the daylight keeps the
## hour's pace (TimeOfDay.sun_elevation): how much higher the sun stands by the light than where it is drawn. 0 in the
## game's own sky. (Past dusk, where neither lights anything any more, it stays as it is.)
func _sun_ahead() -> float:
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if tod == null or not (tod as Object).has_method("sun_elevation") or not (tod as Object).has_method("sun_direction"): return 0.0
	var ahead := maxf(float((tod as Object).call("sun_elevation")), -0.3) - maxf(((tod as Object).call("sun_direction") as Vector3).y, -0.3)
	return snappedf(ahead, 0.002) if absf(ahead) > 0.004 else 0.0


## The depth fog Godot lays over the sky, and so over the sky's clouds, for the overlay's to match.
## The sky controller's Environment (on its WorldEnvironment; the World3D's own is unset).
func _fog(sky: Node, mat: ShaderMaterial) -> void:
	var env: Variant = sky.get("environment")
	if not (env is Environment):
		var world := get_viewport().find_world_3d()
		env = world.environment if world != null else null
	var e := env as Environment
	var fog_on := e != null and e.fog_enabled and e.fog_mode == Environment.FOG_MODE_DEPTH
	_set_changed(mat, "bc_fog_k", e.fog_sky_affect if fog_on else 0.0)
	if fog_on:
		_set_changed(mat, "bc_fog_color", _rgb(e.fog_light_color.srgb_to_linear() * e.fog_light_energy))
		_set_changed(mat, "bc_fog_scatter", e.fog_sun_scatter)


## (The lab: the mid-level sheet's and the cirrus's draws fixed to these, 0..1; below 0, the day's own.)
var _alto_force := -1.0
var _cirrus_force := -1.0

## The high and mid-level clouds' amounts shown, eased toward the day's or the weather's (they
## switched in a single frame when realistic weather was turned on or off, or one stretch of
## weather gave way to the next: player report, 2026-12-14). A jump of the clock snaps them.
const HIGH_FADE := 120.0   # real seconds for a change from none to all
var _high_shown := Vector2(-1.0, -1.0)
var _high_frame := -1
var _high_ms := 0
var _high_clock := -1.0
var _high_start := 0

func _high_ease(goal: Vector2) -> Vector2:
	var frame := Engine.get_process_frames()
	if frame == _high_frame: return _high_shown
	_high_frame = frame
	var ms := Time.get_ticks_msec()
	var dt := clampf(float(ms - _high_ms) / 1000.0, 0.0, 0.5)
	_high_ms = ms
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	var t := -1.0
	if tod != null: t = _clock(tod)
	if _high_shown.x < 0.0: _high_start = ms
	# (Snapped for the first seconds too, while the weather settles on loading.)
	var jump := _high_shown.x < 0.0 or ms - _high_start < 5000 or (t >= 0.0 and _high_clock >= 0.0 and absf(t - _high_clock) > SKIP_DRIFT_JUMP)
	_high_clock = t
	# (And a second longer: the forecast looks at the new hour a moment later.)
	if jump and ms - _high_start >= 5000: _high_start = ms - 4000
	if jump: _high_shown = goal
	else:
		var step := dt / HIGH_FADE
		_high_shown = Vector2(move_toward(_high_shown.x, goal.x, step), move_toward(_high_shown.y, goal.y, step))
	return _high_shown


## The day's cirrus (how much, which way its streaks lie) and mid-level sheet from the day's
## cloud_seed, worked out here once instead of hashed in the shader: the GPU's sin rounded
## differently in the sky's compiled versions, and the sheet jumped between two patterns from
## frame to frame.
var _cirrus_seed := Vector2.INF
var _cirrus_drawn: Array = [0.0, 0.0, 0.0]

func _cirrus_draw(mat: ShaderMaterial) -> void:
	var seed: Variant = mat.get_shader_parameter("cloud_seed")
	var s: Vector2 = seed if seed is Vector2 else Vector2.ZERO
	if s != _cirrus_seed:   # (the day's draw, kept until the seed changes)
		_cirrus_seed = s
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("cirrus %.4f %.4f" % [s.x, s.y])
		_cirrus_drawn = [rng.randf(), rng.randf(), rng.randf()]
	# How much (0..1): some cirrus every day (a quarter at least), and the mid-level sheet on about
	# half the days. With realistic weather, the weather system's own (none on most fair days, a
	# thickening veil and sheet ahead of a front); in steps of 0.02 (each write re-renders the sky).
	var cirrus_day := lerpf(0.25, 1.0, float(_cirrus_drawn[0]))
	var heading := snappedf(float(_cirrus_drawn[1]), 0.0001)
	# (Its broad fields on few days: mostly a scatter.)
	var alto_day := 0.8 * pow(smoothstep(0.3, 1.0, float(_cirrus_drawn[2])), 1.5)
	if _fc_on and not _fc_now.is_empty():
		cirrus_day = float(_fc_now.cirrus)
		alto_day = float(_fc_now.alto)
	var shown := _high_ease(Vector2(cirrus_day, alto_day))
	cirrus_day = snappedf(shown.x, 0.02)
	alto_day = snappedf(shown.y, 0.02)
	if _cirrus_force >= 0.0: cirrus_day = lerpf(0.25, 1.0, _cirrus_force)
	if _alto_force >= 0.0: alto_day = smoothstep(0.3, 0.8, _alto_force)
	_set_changed(mat, "bc_cirrus_day", snappedf(cirrus_day, 0.0001))
	_set_changed(mat, "bc_cirrus_heading", heading)
	_set_changed(mat, "bc_alto_day", snappedf(alto_day, 0.0001))


## Writes a shader parameter only when it changed: every write to the sky's material re-renders
## its reflection cubemap.
func _set_changed(mat: ShaderMaterial, name: StringName, value: Variant) -> void:
	if mat.get_shader_parameter(name) != value: mat.set_shader_parameter(name, value)


func _rgb(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)


## Changes the material's shader and carries over every parameter the old one had set.
func _set_shader(material: ShaderMaterial, shader: Shader) -> void:
	if shader == null: return
	var values := {}
	if material.shader != null:
		for u: Dictionary in material.shader.get_shader_uniform_list():
			var name := StringName(u.name)
			var value: Variant = material.get_shader_parameter(name)
			if value != null: values[name] = value
	material.shader = shader
	for name: StringName in values: material.set_shader_parameter(name, values[name])


## The puff noise: inverted cellular (Worley) noise, two octaves (4 and 8 cells a tile, the second
## at 0.4), 1 at the middle of each puff and 0 between them. Made once offline (64 cubed, half
## floats, tiling exactly, with its mipmaps) and shipped as detail.bin. The game's own 32-cubed noise texture made the
## tiles' seams by blending shifted copies, and at that size the domes from above showed the
## texels' straight facets as silky ripples.
const DETAIL_FILE := "res://mods/better_clouds/detail.bin"
const DETAIL_SIZE := 64

func _make_detail() -> Texture3D:
	# Level 0 then each mipmap level (far clouds read the blurred levels instead of aliasing).
	var bytes := FileAccess.get_file_as_bytes(DETAIL_FILE)
	var images: Array[Image] = []
	var at := 0
	var size := DETAIL_SIZE
	while size >= 1:
		var slice := size * size * 2
		for z in size:
			if at + slice > bytes.size(): break
			images.append(Image.create_from_data(size, size, false, Image.FORMAT_RH, bytes.slice(at, at + slice)))
			at += slice
		size /= 2
	if at == bytes.size() and images.size() == 127 and OS.get_environment("BETTER_CLOUDS_LAB_8BIT").is_empty():
		var tex := ImageTexture3D.new()
		if tex.create(Image.FORMAT_RH, DETAIL_SIZE, DETAIL_SIZE, DETAIL_SIZE, true, images) == OK: return tex
	printerr("[better_clouds] ", DETAIL_FILE, " is missing; using a coarser puff noise")
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE
	noise.frequency = 0.125
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 2
	noise.fractal_gain = 0.4
	noise.seed = 7
	var tex := NoiseTexture3D.new()
	tex.width = 32; tex.height = 32; tex.depth = 32
	tex.seamless = true
	tex.normalize = true
	tex.invert = true
	tex.noise = noise
	return tex



## Puddles (puddles.gd): how much water stands, and the damp ground it leaves, over game hours.
## Fills while it rains, as fast as it falls (rain_level.gd): heavy rain makes pools within the hour, light rain
## takes most of a night and leaves smaller ones; sinks back
## when it stops (faster in sun and wind, slower in winter), the damp rims drying a while after the
## water has gone. Kept in the save (Mods.state); a save from before starts from the ground's wetness.
const PUD_FILL_RATE := 2.0      # per game hour at full rain, and by the rain's strength to this power:
const PUD_FILL_POWER := 1.2     # heavy (.75) 1.4, medium (.48) .8, light (.25) .4, drizzle (.1) .13
const PUD_MOST := Vector2(0.45, 0.85)   # the most it fills them: this, and this much more by the strength
const PUD_DRY_RATE := 0.022    # per game hour, still and grey (up to about four times in sun and wind):
                                # a night's rain still stands in the morning, and is gone by the afternoon
const PUD_LAST := 0.42          # below this no water shows any more: what's left dries PUD_LAST_RATE times as fast
const PUD_LAST_RATE := 5.0
const PUD_LAND_FROM := 0.2      # under this there are no pools on the land for the reflections (none but specks in
                                # its very deepest hollows even at twice that)
const PUD_SHAPE := 1.6          # the pools shown keep most of their width at first and shrink away late
const PUD_DAMP_RATE := 0.5      # the rims dry at this share of the water's rate, after it
const PUD_SKY_CLEAR := 0.75     # without the scene's reflections: the most of the sky (of sky_k) the water shows, clear ..
const PUD_SKY_GREY := 0.6       # .. and under a grey sky
const PUD_WET_RATE := 2.5       # the whole ground's dampness, per game hour at full rain (well before pools)
const PUD_WET_DRY := 1.5        # and it dries at this times the water's rate, once the water is gone
var _pud_fill := 0.0
var _pud_damp := 0.0
var _pud_snow := 0.0            # how hard the weather now snows
var _pud_rain := 0.0
var _pud_clock := -1.0
var _pud_world: Node = null
var _pud_written := {}          # terrain material -> [on, fill, damp, rain, detail]
var _pud_save_left := 0.0
var _pud_global := Vector4(-1, -1, -1, -1)
var _pud_meshes: Array = []        # paved stone's meshes (under PUDDLES.STONE_ROOTS)
var _pud_overlaid: Dictionary = {} # material -> true: given the wet pass
var _pud_wet_mats: Dictionary = {} # paving material -> its wet copy (ShaderMaterial), or null: can't be copied
var _pud_swapped: Array = []        # [mesh, surface, its override before, the wet copy]: put back when dry
var _pud_paved: Array = []          # where that is, for the reflections: [middle, half its size]
var _pud_paved_by: Dictionary = {}  # mesh instance id -> its share of those
var _steps_last := PackedVector4Array()
var _pud_stone_left := 0.0
var _pud_scan_left := 0.0
var _pud_overlay: ShaderMaterial
var _pud_wet := 0.0   # the whole ground's dampness (0..1): rises with the rain before pools stand
var _pud_b := Vector4(-1, 0, 0, 0)
var _pud_sky := -1.0
var _pud_sun := Vector3.ZERO
var _pud_day := false              # (the sun is the light, not the moon)
var _pud_skip := Vector4.ZERO      # Canterlot's lawns (x/z min, max): no land puddles under them
var _pud_skip_world: Node = null
## Hoofsteps in the water: the player and the ponies near the eye leave rings where they step.
const STEP_REACH := 25.0
const STEP_STRIDE := 0.6           # metres between rings
var _step_clock := 0.0
var _steps: Array[Vector4] = []
var _step_last: Dictionary = {}    # instance id -> where its last ring was
var _step_movers: Array = []
var _step_look := 0.0
var _steps_dirty := false

func set_puddles(on: bool) -> void:
	puddles = on
	_save_settings()


## 0 off, 1 simple, 2 full.
func puddle_level() -> int:
	return 0 if not puddles else (2 if puddle_detail else 1)


func set_puddle_level(level: int) -> void:
	puddles = level > 0
	if level > 0: puddle_detail = level > 1
	_save_settings()


func _puddle_tick(delta: float) -> void:
	var weather: Node = get_tree().get_first_node_in_group("weather")
	var tod: Variant = get_node_or_null(^"/root/TimeOfDay")
	if weather == null or tod == null or not is_instance_valid(Mods.game): return
	var state: Variant = weather.call("_seasons") if weather.has_method("_seasons") else null
	var wet := float((state as Node).call("wetness")) if state is Node and (state as Node).has_method("wetness") else 0.0
	var params: Variant = weather.get("params")
	var p: Dictionary = params if params is Dictionary else {}
	var t := _clock(tod)
	# A new world: its own puddles from the save, else from the ground's wetness.
	if _pud_world != Mods.game:
		_pud_world = Mods.game
		var saved: Dictionary = Mods.state(ID)
		if saved.get("puddle_fill") is float:
			_pud_fill = clampf(float(saved.puddle_fill), 0.0, 1.0)
			_pud_damp = clampf(float(saved.get("puddle_damp", _pud_fill)), _pud_fill, 1.0)
			_pud_wet = clampf(float(saved.get("puddle_wet", _pud_damp)), 0.0, 1.0)
		else:
			_pud_fill = clampf((wet - 0.3) / 0.6, 0.0, 1.0)
			_pud_damp = clampf(wet, _pud_fill, 1.0)
			_pud_wet = clampf(wet * 1.4, 0.0, 1.0)
		_pud_clock = t
	var dt := clampf(t - _pud_clock, 0.0, 48.0)
	_pud_clock = t
	var rain := maxf(float(_level.get("rain")), float(_level.get("hail")) * 0.5)
	var snow := float(p.get("snow", 0.0))
	_pud_snow = snow
	if dt > 0.0:
		var winter := str(weather.get("season")) == "winter"
		# A jump of the clock (a night slept through): a quarter of an hour at a time, each with the weather
		# the forecast had for it and how hard it rained, so rain in the night leaves its puddles. (Without
		# it, the weather now.)
		var kinds: Variant = (weather.get_script() as Script).get_script_constant_map().get("KINDS") if dt > 0.5 and _fc_on and _fc_hold_until < 0.0 else null
		var left := dt
		while left > 0.0001:
			var step := minf(left, 0.25)
			left -= step
			var q := p
			var level := rain
			if kinds is Dictionary:
				var kind := str((_fc.at(t - left - step * 0.5) as Dictionary).kind)
				if (kinds as Dictionary).get(kind) is Dictionary: q = kinds[kind]
				var fell: Vector2 = RAIN_LEVEL.mix(float(_level.call("at", _fc, int(_fc.get("weather_seed")), t - left - step * 0.5)), float(q.get("rain", 0.0)), float(q.get("hail", 0.0)))
				level = maxf(fell.x, fell.y * 0.5)
			_pud_step(step, q, level, fposmod(t - left, 24.0), winter)
	# The rings: as much rain as is falling here.
	var rings := rain * _rain_cover * _rain_place if snow < 0.2 else 0.0
	_pud_rain = lerpf(_pud_rain, rings, 1.0 - exp(-delta * 1.5))
	_pud_save_left -= delta
	if _pud_save_left <= 0.0:
		_pud_save_left = 5.0
		var saved: Dictionary = Mods.state(ID)
		saved["puddle_fill"] = snappedf(_pud_fill, 0.001)
		saved["puddle_damp"] = snappedf(_pud_damp, 0.001)
		saved["puddle_wet"] = snappedf(_pud_wet, 0.001)
	# How much of the sky the water shows where the reflections' picture doesn't reach (shallows, the
	# damp sheen, reflections off): less under a heavy grey or storm sky (the reflection map is drawn
	# without the clouds' own shading, much brighter than the sky seen above: at .7 a storm's pools
	# still shone whitish under a dark sky).
	var sky_node := get_tree().get_first_node_in_group("sky_controller")
	var overcast := float(sky_node.get("weather_overcast")) if sky_node != null and sky_node.get("weather_overcast") != null else 0.0
	var sky_k := snappedf(lerpf(1.0, 0.45, clampf(overcast, 0.0, 1.0)), 0.02)
	var b := Vector4(sky_k, snappedf(_pud_wet, 0.002) if puddles else 0.0, snappedf(lerpf(PUD_SKY_CLEAR, PUD_SKY_GREY, clampf(overcast, 0.0, 1.0)), 0.02), 1.0 if _pud_day else 0.0)
	if b != _pud_b:
		_pud_b = b
		RenderingServer.global_shader_parameter_set(&"bc_puddle_b", b)
	if _pud_skip_world != Mods.game:
		_pud_skip_world = Mods.game
		_pud_skip = _lawn_rect()
	_step_tick(delta)
	var eye_cam := get_viewport().get_camera_3d()
	if puddles and _pud_damp > 0.001 and eye_cam != null:
		if _water == null: _water = WATER_MAP.new()
		_water.call("tick", get_tree(), eye_cam.global_position, delta)
	var scene := puddles and puddle_reflections
	_pud_reflect(scene and (_pud_fill > 0.02 or _pud_wet > 0.3), delta)
	var roofs := puddles and _pud_fill > 0.02 and eye_cam != null and (not scene or get_viewport().use_xr)
	if roofs and _roof_map == null:
		_roof_map = ROOF_MAP.new()
		_roof_map.name = "RoofMap"
		add_child(_roof_map)
	if _roof_map != null: _roof_map.call("tick", roofs, eye_cam, delta)
	if roofs and sky_node != null:
		for key: String in ["sun", "moon"]:
			var light: Variant = sky_node.get(key)
			if not (light is DirectionalLight3D) or not (light as DirectionalLight3D).visible or (light as DirectionalLight3D).light_energy < 0.01: continue
			_pud_day = key == "sun"
			var toward := (light as DirectionalLight3D).global_basis.z.normalized()
			if toward.distance_squared_to(_pud_sun) > 0.00001:
				_pud_sun = toward
				RenderingServer.global_shader_parameter_set(&"bc_pud_sun", toward)
			break
	var row := [puddles, snappedf(_pud_shown(_pud_fill), 0.002), snappedf(_pud_shown(_pud_damp), 0.002), snappedf(_pud_rain, 0.02), 1.0 if puddle_detail else 0.0, _pud_skip]
	var g := Vector4(row[1], row[2], row[3], 1.0 if puddles else 0.0)
	if g != _pud_global:
		_pud_global = g
		RenderingServer.global_shader_parameter_set(&"bc_puddle", g)
	_pud_scan(PUD_SCAN_USEC)
	_pud_stone_left -= delta
	if _pud_stone_left <= 0.0:
		_pud_stone_left = 1.0
		_pud_stone(puddles and (_pud_damp > 0.001 or _pud_wet > 0.001))
		_pud_paved_look()
	for m: Variant in _terrain_swapped.keys():
		if not is_instance_valid(m): continue
		var mat := m as Object
		if not mat.get("shader_override") in _terrain_patched.values() or _pud_written.get(mat) == row: continue
		_pud_written[mat] = row
		mat.call("set_shader_param", &"bc_puddles_on", row[0])
		mat.call("set_shader_param", &"bc_pud_fill", row[1])
		mat.call("set_shader_param", &"bc_pud_damp", row[2])
		mat.call("set_shader_param", &"bc_pud_rain", row[3])
		mat.call("set_shader_param", &"bc_pud_detail", row[4])
		mat.call("set_shader_param", &"bc_pud_skip", row[5])
	if _steps_dirty:
		_steps_dirty = false
		var arr := PackedVector4Array(_steps)
		while arr.size() < 8: arr.append(Vector4.ZERO)
		for m: Variant in _terrain_swapped.keys():
			if is_instance_valid(m) and (m as Object).get("shader_override") in _terrain_patched.values(): (m as Object).call("set_shader_param", &"bc_steps", arr)
		_steps_last = arr
		for wm: Variant in _pud_wet_mats.values():
			if wm is ShaderMaterial: (wm as ShaderMaterial).set_shader_parameter(&"bc_steps", arr)
		if _pud_overlay != null:
			_pud_overlay.set_shader_parameter(&"bc_steps", arr)
			if _pud_overlay.next_pass is ShaderMaterial: (_pud_overlay.next_pass as ShaderMaterial).set_shader_parameter(&"bc_steps", arr)


## The level drawn for a fill: the pools keep most of their width at first as they dry and shrink away
## late (never over what an ordinary rain fills, so a wet street has the same water as before).
func _pud_shown(fill: float) -> float:
	return minf(1.0 - pow(1.0 - fill, PUD_SHAPE), maxf(fill, 0.96))


## The puddles over dt game hours (at most a quarter of one) of weather p, raining this hard, ending at `hours`.
func _pud_step(dt: float, p: Dictionary, rain: float, hours: float, winter: bool) -> void:
	var snow := float(p.get("snow", 0.0))
	if rain > 0.02 and snow < 0.2:
		# (Up to what this rain can fill: drizzle keeps small ones topped up.)
		var most := clampf(PUD_MOST.x + PUD_MOST.y * rain, 0.0, 1.0)
		if _pud_fill < most: _pud_fill = minf(most, _pud_fill + PUD_FILL_RATE * pow(rain, PUD_FILL_POWER) * dt)
		var damp_most := clampf(rain * 4.0, 0.0, 1.0)
		if _pud_wet < damp_most: _pud_wet = minf(damp_most, _pud_wet + PUD_WET_RATE * rain * dt)
	else:
		var midday := clampf(1.0 - absf(hours - 13.0) / 6.0, 0.0, 1.0)
		var dry := PUD_DRY_RATE * (1.0 + 2.6 * float(p.get("sun", 0.5)) * midday + 0.6 * float(p.get("gust", 0.0)))
		# (Little dries after dark: an hour's rain in the evening still shows in the morning.)
		dry *= 1.0 - 0.5 * clampf((absf(hours - 13.0) - 6.0) / 1.5, 0.0, 1.0)
		if winter: dry *= 0.5
		if snow >= 0.2: dry *= 6.0   # (a frost: they go under the snow)
		if _pud_fill < PUD_LAST: dry *= PUD_LAST_RATE
		_pud_fill = maxf(0.0, _pud_fill - dry * dt)
		_pud_damp = maxf(_pud_fill, _pud_damp - dry * PUD_DAMP_RATE * dt * (1.0 if _pud_fill <= 0.0 else 0.25))
		_pud_wet = maxf(0.0, _pud_wet - dry * PUD_WET_DRY * dt * (1.0 if _pud_fill <= 0.0 else 0.5))
	_pud_damp = maxf(_pud_damp, _pud_fill)


## Canterlot's lawns and grass lie a little over the land: the land's puddles showed under them. Its
## ground (x/z min and max of the town, the land's puddles off there above 600 m), or nothing.
func _lawn_rect() -> Vector4:
	var town := get_node_or_null(^"/root/Main/Zones/WorldTerrain/Cantertown")
	if town == null: return Vector4.ZERO
	var box := AABB()
	var any := false
	for n: Node in town.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if not g.is_inside_tree(): continue
		var b := g.global_transform * g.get_aabb()
		box = b if not any else box.merge(b)
		any = true
	if not any: return Vector4.ZERO
	return Vector4(box.position.x, box.position.z, box.end.x, box.end.z)


## Rings where the player and nearby ponies step, while there is water (the last eight).
func _step_tick(delta: float) -> void:
	if not puddles or _pud_fill <= 0.01:
		if not _steps.is_empty(): _steps.clear(); _steps_dirty = true
		return
	_step_clock += delta
	if _step_clock > 3000.0:
		_step_clock = 0.0; _steps.clear(); _steps_dirty = true
	RenderingServer.global_shader_parameter_set(&"bc_step_clock", _step_clock)
	var cam := get_viewport().get_camera_3d()
	if cam == null or not cam.is_inside_tree(): return
	var eye := cam.global_position
	_step_look -= delta
	if _step_look <= 0.0:
		_step_look = 0.5
		_step_movers.clear()
		var player: Variant = Mods.game.get("player") if is_instance_valid(Mods.game) else null
		if player is Node3D: _step_movers.append(player)
		for nav: Node in get_tree().get_nodes_in_group("pony_navigators"):
			var pony := nav.get_parent() as Node3D
			if pony != null and pony.is_inside_tree() and pony.global_position.distance_squared_to(eye) < STEP_REACH * STEP_REACH: _step_movers.append(pony)
	for m: Variant in _step_movers:
		if not is_instance_valid(m) or not (m as Node3D).is_inside_tree(): continue
		var at := (m as Node3D).global_position
		var id := (m as Object).get_instance_id()
		var last: Variant = _step_last.get(id)
		if not (last is Vector3) or (last as Vector3).distance_to(at) > 4.0:
			_step_last[id] = at
			continue
		if Vector2(at.x - (last as Vector3).x, at.z - (last as Vector3).z).length() < STEP_STRIDE or absf(at.y - (last as Vector3).y) > 0.5: continue
		_step_last[id] = at
		_steps.push_front(Vector4(at.x + randf_range(-0.12, 0.12), at.z + randf_range(-0.12, 0.12), _step_clock, 1.0))
		if _steps.size() > 8: _steps.resize(8)
		_steps_dirty = true
	if _step_last.size() > 200: _step_last.clear()



## What a wet paving copy gives way to: what was there, unless that was the seasons' copy and they have
## since put their own back (then the material they had copied).
func _pud_put_back(prev: Material) -> Material:
	if not (prev is ShaderMaterial) or (prev as ShaderMaterial).shader == null: return prev
	if not (prev as ShaderMaterial).shader.resource_path.contains("/world/seasons/materials/"): return prev
	for state: Node in get_tree().get_nodes_in_group("season_state"):
		for child: Node in state.get_children():
			if not child.has_method("source_of"): continue
			if child.get("active") == true: return prev
			var source: Variant = child.call("source_of", prev)
			return source as Material if source is Material else prev
	return prev


## Where the wet paving is (_pud_paved), a mesh at a time. Canterlot's streets: all round you there, so just their
## bounds. Ponyville's flagstones are few, but merged into meshes that reach across the town: each of their
## stones, but for those that lie buried under the land.
func _pud_paved_look() -> void:
	var boxes: Array = []
	var looked := false
	for row: Array in _pud_swapped:
		if not is_instance_valid(row[0]) or not (row[0] as Node).is_inside_tree(): continue
		var mi := row[0] as MeshInstance3D
		var id := mi.get_instance_id()
		if not _pud_paved_by.has(id):
			var b := mi.global_transform * mi.get_aabb()
			if looked or not str(mi.get_path()).contains("/MergedStone/") or WorldTerrain.instance == null:
				boxes.append([b.get_center(), b.size * 0.5])
				if not str(mi.get_path()).contains("/MergedStone/"): _pud_paved_by[id] = [boxes[-1]]
				continue
			looked = true
			_pud_paved_by[id] = _stones_over_land(mi)
		boxes.append_array(_pud_paved_by[id])
	_pud_paved = boxes


func _stones_over_land(mi: MeshInstance3D) -> Array:
	var out: Array = []
	var f := mi.mesh.get_faces()
	for i in range(0, f.size(), 3):
		var a := mi.global_transform * f[i]
		var u := mi.global_transform * f[i + 1] - a
		var v := mi.global_transform * f[i + 2] - a
		if u.cross(v).normalized().y > -0.8 and u.cross(v).normalized().y < 0.8: continue   # (a side)
		var n := clampi(ceili(maxf(maxf(u.length(), v.length()), (u - v).length()) / 0.5), 1, 24)
		var over := false
		for j in n + 1:
			for k in n + 1 - j:
				var p := a + u * (float(j) / n) + v * (float(k) / n)
				if p.y > float(WorldTerrain.instance.height_at(p)) - 0.05:
					over = true
					break
			if over: break
		if over:
			var b := AABB(a, Vector3.ZERO).expand(a + u).expand(a + v)
			out.append([b.get_center(), b.size * 0.5])
	return out


## Paving to wet: Canterlot's and Ponyville's paving stone (PUDDLES.stone_material), and all of the
## sun mosaics set into Canterlot's squares (their rays, rings and inlays lie flat in the paving: without
## them the squares stayed dry round a wet street).
func _pud_paving(mi: MeshInstance3D, m: Material) -> bool:
	if m == null: return false
	if PUDDLES.stone_material(m): return true
	return mi.name.begins_with("SunMosaics") and (m is ShaderMaterial or m is BaseMaterial3D)


const PUD_SCAN_USEC := 150         # microseconds a frame for the look through the towns
var _pud_todo: Array = []          # nodes still to look at
var _pud_found: Array = []         # paving found so far

func _pud_scan(usec: int) -> void:
	if _pud_todo.is_empty(): return
	var until := Time.get_ticks_usec() + usec
	while not _pud_todo.is_empty() and Time.get_ticks_usec() < until:
		var node: Variant = _pud_todo.pop_back()
		if not is_instance_valid(node): continue
		_pud_todo.append_array((node as Node).get_children())
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null: continue
		for i in mi.mesh.get_surface_count():
			if _pud_paving(mi, mi.get_active_material(i)):
				_pud_found.append(mi)
				break
	if _pud_todo.is_empty(): _pud_meshes = _pud_found


## Wet paved stone, on while wet and off when dry (no cost then): each paving material is swapped for a
## copy of its own shader with the wet look in it (puddles.gd wet_copy: opaque, so the screen's
## reflections show in its pools, and no second layer over the stone to flicker). A material that can't
## be copied takes the two passes over it instead (STONE_MUL, STONE_ADD).
func _pud_stone(on: bool) -> void:
	if not on:
		for row: Array in _pud_swapped:
			if not is_instance_valid(row[0]): continue
			var was := row[0] as MeshInstance3D
			if int(row[1]) < 0:
				if was.material_override == row[3]: was.material_override = _pud_put_back(row[2])
			elif was.get_surface_override_material(row[1]) == row[3]:
				was.set_surface_override_material(row[1], _pud_put_back(row[2]))
		_pud_swapped.clear()
		for m: Variant in _pud_overlaid.keys():
			if is_instance_valid(m) and (m as Material).next_pass == _pud_overlay: (m as Material).next_pass = null
		_pud_overlaid.clear()
		_pud_scan_left = 0.0    # (looked for afresh with the next rain: a scan while wet finds only the copies)
		_pud_todo.clear()
		_pud_meshes = []
		return
	# (Where the paving is, every 10 s while wet: Canterlot streams in when you go there.)
	# Some each frame (_pud_scan), as devanon's patch had it; at once where the ground is wet already (a save, a night
	# slept through).
	_pud_scan_left -= 1.0
	if _pud_scan_left <= 0.0:
		_pud_scan_left = 10.0
		_pud_todo.clear()
		_pud_found = []
		for path: String in PUDDLES.STONE_ROOTS:
			var root := get_node_or_null(path)
			if root != null: _pud_todo.append(root)
		if _pud_meshes.is_empty() and maxf(_pud_damp, _pud_wet) > 0.03: _pud_scan(1000000)
	for n: Variant in _pud_meshes:
		if not is_instance_valid(n): continue
		var mi := n as MeshInstance3D
		if mi.mesh == null: continue
		for i in mi.mesh.get_surface_count():
			var m: Material = mi.get_active_material(i)
			if m == null or not _pud_paving(mi, m) or m in _pud_wet_mats.values(): continue
			if not _pud_wet_mats.has(m):
				var copy := PUDDLES.wet_copy(m)
				_pud_wet_mats[m] = copy
				print("[better_clouds] wet paving: %s %s" % [m.resource_name, "in its own shader" if copy != null else "under the two passes (its shader can't be copied)"])
			var wet: Variant = _pud_wet_mats[m]
			if wet is ShaderMaterial:
				# (Ponyville's flagstones have one material over the whole mesh, which hides its surfaces':
				# then that one is swapped, as surface -1.)
				if mi.material_override != null:
					_pud_swapped.append([mi, -1, mi.material_override, wet])
					mi.material_override = wet as ShaderMaterial
				else:
					_pud_swapped.append([mi, i, mi.get_surface_override_material(i), wet])
					mi.set_surface_override_material(i, wet as ShaderMaterial)
				if _steps_last.size() > 0: (wet as ShaderMaterial).set_shader_parameter(&"bc_steps", _steps_last)
				continue
			# (The mosaics' materials are shared with walls and rails: no passes over them.)
			if _pud_overlaid.has(m) or m.next_pass != null or not PUDDLES.stone_material(m): continue
			if _pud_overlay == null:
				# (Two passes: the darkening, then the light off the wet surface.)
				var sh := Shader.new()
				sh.code = PUDDLES.STONE_MUL
				_pud_overlay = ShaderMaterial.new()
				_pud_overlay.shader = sh
				var sh_add := Shader.new()
				sh_add.code = PUDDLES.STONE_ADD
				var add := ShaderMaterial.new()
				add.shader = sh_add
				_pud_overlay.next_pass = add
				if OS.get_environment("BETTER_CLOUDS_LAB_PUDDLE_DEBUG") == "1":
					_pud_overlay.set_shader_parameter("bc_debug", true)
					add.set_shader_parameter("bc_debug", true)
			m.next_pass = _pud_overlay
			_pud_overlaid[m] = true
