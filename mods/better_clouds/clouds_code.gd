extends RefCounted
## The new volumetric cloud layer, as shader code. main.gd puts it in place of the game's cloud
## section ("group_uniforms VolumeClouds;" up to the end of volume_cloud_layer()) in whatever
## sky shader is in use: the game's own, or another mod's copy of it (Night Sky's, for one).
## OVERLAY_HEAD + SECTION + OVERLAY_TAIL is the overlay that draws the same clouds over the scene.

const SECTION_START := "group_uniforms VolumeClouds;"
const SECTION_END := "vec4 volume_cloud_layer("

## The call in sky(): the march now places its own dither and takes the ray's length.
const CALL_OLD := """		vec4 layer = volume_cloud_layer(sky_eye, dir, col, sky_time, floor(seed_dir.xz + seed_dir.y * vec2(0.37, 0.61)));"""
const CALL_NEW := """		// Better Clouds: the march places its own dither, pinned to the clouds (seed_dir is unused).
		// While the overlay draws the clouds below the horizon, the sky's fade out into them.
		// Its sky colour (the light the clouds take from the sky, and their haze) is the sky without
		// the stars, the Milky Way and the discs: those are behind the clouds, which cover them.
		vec3 bc_air = mix(zenith, horizon, h);
		// The sun's glow only while it is up (fading through twilight), and only from the sky above
		// the horizon, as the overlay below has it: at night the sun under the far side of the world
		// tinted these clouds warm and the overlay's not, a line along the horizon.
		if (bc_sun_on) {
			vec3 bc_glow_dir = normalize(vec3(dir.x, max(dir.y, 0.0), dir.z));
			bc_air += bc_sun_color * bc_sun_bell(dot(bc_glow_dir, bc_sun_dir), sun_glow_size, daylight, golden) * sun_glow_strength * (1.0 + golden * 2.5) * smoothstep(-0.1, 0.02, bc_sun_dir.y);
		}
		bool bc_none = bc_overlay_below && (cloud_overlay_all || bc_handoff(dir.y) >= 1.0);
		vec4 layer = volume_cloud_layer(sky_eye, dir, bc_air, sky_time, bc_none ? 0.0 : 1.0e9);
		// The deck's far end fades into the sky, but hides the sun's and moon's discs (bc_disc: their own light in
		// col) until they are under its edge. There the layer carries the sky behind it without the disc, so the
		// blend comes out as the fade alone has it.
		if (cloud_disc_cover > 0.0 && layer.a > 0.0 && ((bc_sun_on && dot(dir, bc_sun_dir) > 0.994) || (bc_moon_on && dot(dir, bc_moon_dir) > 0.998))) {
			float bc_full = max(layer.a, bc_disc_cover(sky_eye, dir, layer.a));
			layer.rgb = (layer.rgb * layer.a + max(col - bc_disc, vec3(0.0)) * (bc_full - layer.a)) / bc_full;
			layer.a = bc_full;
		}
		if (bc_overlay_below) {
			layer.a *= cloud_overlay_all ? 0.0 : 1.0 - bc_handoff(dir.y);
		}"""

## Optional patches in sky() ([old, new]): the grey ground fade below the horizon stays behind
## the clouds. Skipped (with a log line) when another shader's sky() differs.
const GROUND_PATCHES := [
	["""	} else if (volume_clouds) {
		if (!AT_CUBEMAP_PASS) {
			vec4 layer = HALF_RES_COLOR;
""",
	"""	} else if (volume_clouds) {
		float bc_cloud_alpha = 0.0;   // Better Clouds: the ground fade below stays behind the clouds
		if (!AT_CUBEMAP_PASS) {
			vec4 layer = HALF_RES_COLOR;
			bc_cloud_alpha = layer.a;
"""],
]
## The ground fade itself (the first one after the line above). In the view the sky under the
## horizon is the air over the far sea, the horizon's own colour: the sea and land end at the camera's
## reach, and from up high a dark band of ground colour stood between that edge and the sky. The sea
## fades out into it (main.gd OCEAN_FADE). The reflections keep the ground's colour.
## (A pattern: True Night Sky's begins a little lower by night, and from 2.1.2 on, in the view, at the edge of its sea.)
const GROUND_FADE := "col = mix\\(col, ground_color, (AT_CUBEMAP_PASS \\? )?smoothstep\\([^;]*, -0\\.12, up\\)( : ns_ground\\(up\\))?\\);"
const GROUND_FADE_NEW := "col = mix(col, AT_CUBEMAP_PASS ? ground_color : bc_under, smoothstep(0.0, AT_CUBEMAP_PASS ? -0.12 : -0.03, up) * (1.0 - bc_cloud_alpha));"

## The clouds behind walls and hills left out (cloud_mask.gd; main.gd _patch_mask). In the half-size pass a
## direction that was hidden in the last frame is only marked (an alpha far below zero: any blend with a
## neighbour stays below zero). Where a mark is seen after all the sky shows no cloud, and the overlay, which
## asks the same question of the same picture, draws it. (Not the sky itself: with the march's code in it as
## well, never run, a clear sky took 1 ms longer.)
const MASK_CODE := """
uniform sampler2D bc_mask : filter_nearest, repeat_disable;
uniform int bc_mask_on = 0;   // 0 off, 1 on (2: everything marked, for the lab)
// Was this direction hidden behind something a moment ago?
bool bc_behind(vec3 dir, vec3 eye) {
	if (bc_mask_on == 2) return true;
	vec4 at = texelFetch(bc_mask, ivec2(0, 90), 0);
	if (at.w < 0.5 || distance(at.xyz, eye) > 0.6) return false;   // (from another place: another camera, or a jump)
	vec4 right = texelFetch(bc_mask, ivec2(1, 90), 0);
	vec4 above = texelFetch(bc_mask, ivec2(2, 90), 0);
	vec4 back = texelFetch(bc_mask, ivec2(3, 90), 0);
	float lift = texelFetch(bc_mask, ivec2(4, 90), 0).x;
	vec3 v = vec3(dot(dir, right.xyz), dot(dir, above.xyz), dot(dir, back.xyz));
	if (v.z > -0.01) return false;
	vec2 uv = vec2(right.w * v.x + back.w * v.z, above.w * v.y + lift * v.z) / -v.z * vec2(0.5, -0.5) + 0.5;
	if (uv.x <= 0.0 || uv.y <= 0.0 || uv.x >= 1.0 || uv.y >= 1.0) return false;   // (newly in view)
	return texelFetch(bc_mask, ivec2(uv * vec2(160.0, 90.0)), 0).r < 0.5;
}
"""
const MASK_PASS := "if (volume_clouds && AT_HALF_RES_PASS) {"
const MASK_MARK := """
		if (bc_mask_on > 0 && bc_behind(dir, POSITION)) {   // Better Clouds: hidden a moment ago, only marked
			COLOR = vec3(0.0, (int(FRAGCOORD.x) + int(FRAGCOORD.y)) % 2 == 0 ? 1000.0 : 0.0, 0.0);   // (what the engine's fogs make of this: cloud_mask.gd)
			ALPHA = -1000.0;
		} else {"""
const MASK_READ := "vec4 layer = HALF_RES_COLOR;"
const MASK_READ_NEW := MASK_READ + "\n\t\t\tif (layer.a < 0.0) layer = vec4(0.0);   // Better Clouds: marked, the overlay draws it"
const MASK_OUT := ["COLOR = layer.rgb * exposure;", "ALPHA = layer.a;"]

## Another mod's sky may have its own functions in the cloud section (True Night Sky's sunbeams and
## rainbow): they are kept. These are the game's, which the new section replaces.
const GAME_FUNCTIONS := ["cloud_hash", "cloud_density_at", "cloud_light", "volume_cloud_layer"]

const OVERLAY_HEAD := """shader_type spatial;
// Better Clouds overlay: the same cloud layer, drawn over the scene where terrain or buildings are
// behind the clouds (the sky only shows where nothing else is drawn, so from cloud height or
// above, or in front of a tall mountain, the clouds were hidden). Each ray stops at the scene's
// depth. Pixels with nothing behind them are left to the sky's own clouds.
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;

global uniform float sky_time;
global uniform vec3 sky_eye;
global uniform vec2 sky_cloud_offset;
global uniform vec3 sky_cloud_shape;

uniform sampler2D bc_depth : hint_depth_texture, filter_nearest;
// The sky's palette (copied from the sky material), for the light the clouds take from the sky.
uniform vec3 day_zenith : source_color = vec3(0.18, 0.38, 0.78);
uniform vec3 day_horizon : source_color = vec3(0.62, 0.78, 0.95);
uniform vec3 golden_horizon : source_color = vec3(1.00, 0.48, 0.18);
uniform vec3 golden_zenith : source_color = vec3(0.28, 0.30, 0.62);
uniform vec3 night_zenith : source_color = vec3(0.012, 0.022, 0.065);
uniform vec3 night_horizon : source_color = vec3(0.045, 0.065, 0.135);
uniform float daylight = 1.0;
uniform float golden = 0.0;
uniform float exposure = 1.0;
uniform float sun_glow_size = 32.0;
uniform float sun_glow_strength = 0.55;
// The depth fog Godot lays over the sky (fog_sky_affect, with the lights' scatter),
// set from the Environment: the sky's clouds have it, so these must too (at night it darkens them
// about a tenth: without it, a line where the two meet at the horizon).
uniform float bc_fog_k = 0.0;
uniform vec3 bc_fog_color = vec3(0.5);
uniform float bc_fog_scatter = 0.0;

"""

const OVERLAY_SHARED := """
// Godot's fog over the sky: mix(c, fog + sun and moon scatter, fog_sky_affect) (no aerial
// perspective there: with it these stayed a tenth brighter than the sky's at night).
vec3 bc_fog(vec3 c, vec3 rd) {
	if (bc_fog_k <= 0.0) {
		return c;
	}
	vec3 f = bc_fog_color;
	if (bc_sun_on) {
		f += bc_sun_color * bc_sun_energy * pow(max(dot(rd, bc_sun_dir), 0.0), 8.0) * bc_fog_scatter;
	}
	if (bc_moon_on) {
		f += bc_moon_color * bc_moon_energy * pow(max(dot(rd, bc_moon_dir), 0.0), 8.0) * bc_fog_scatter;
	}
	return mix(c, f, bc_fog_k);
}

vec3 bc_over_sky(vec3 rd) {
	// The sky colour in this direction, as sky() makes it (palette only), for the ambient light.
	float hz = pow(clamp(1.0 - abs(rd.y), 0.0, 1.0), 3.0);
	vec3 zenith = mix(night_zenith, day_zenith, daylight);
	vec3 horizon = mix(night_horizon, day_horizon, daylight);
	zenith = mix(zenith, golden_zenith, golden * daylight * 0.8);
	horizon = mix(horizon, golden_horizon, golden * daylight);
	vec3 sky_col = mix(zenith, horizon, hz);
	// The sun's glow, as sky() adds it (at golden hour the sky around the sun is far warmer: without
	// it these clouds were pinker than the sky's beside them).
	// Only while the sun is up (fading through twilight): from up high, looking down toward the sun
	// under the far side of the world lit the clouds below like a spotlight at night.
	float sun_up = smoothstep(-0.1, 0.02, bc_sun_dir.y);
	if (bc_sun_on) {
		// The glow is in the sky above the horizon: looking down never meets it.
		vec3 glow_dir = normalize(vec3(rd.x, max(rd.y, 0.0), rd.z));
		sky_col += bc_sun_color * bc_sun_bell(dot(glow_dir, bc_sun_dir), sun_glow_size, daylight, golden) * sun_glow_strength * (1.0 + golden * 2.5) * sun_up;
	}
	return sky_col;
}
// What the sky adds over its clouds at the end (volume_cloud_layer): the night's glow and a low sun's
// warm air. Without them these clouds met the sky's in a line at the horizon.
vec3 bc_over_air(vec3 rd) {
	vec3 c = bc_sky_glow(rd, daylight) * bc_glow_cloud;
	if (bc_air_back > 0.0 && bc_sun_on) c += bc_sun_air(dot(rd, bc_sun_dir));
	return c;
}
"""

## The clouds under the horizon at half size, seen from the base's height up (main.gd _half_frame). The
## overlay marched every pixel over the land at full size, and from high over the clouds that took most
## of the frame; the sky's own clouds are drawn at half size too. A picture of the clouds alone with
## nothing in front: it holds wherever the scene lies under the clouds' base. Where a mountain stands
## in the layer the overlay still marches. Colour premultiplied, so its edges blend cleanly.
const HALF_HEAD := """shader_type canvas_item;
render_mode unshaded, blend_disabled;
"""
const HALF_TAIL := """
uniform vec3 bc_half_eye = vec3(0.0);
uniform mat3 bc_half_basis = mat3(1.0);   // the camera's right, up and forward
uniform vec2 bc_half_tan = vec2(1.0);     // half the picture's width and height, a metre ahead
void fragment() {
	vec2 at = vec2(UV.x * 2.0 - 1.0, 1.0 - UV.y * 2.0) * bc_half_tan;
	vec3 rd = normalize(bc_half_basis * vec3(at, 1.0));
	vec4 layer = rd.y < 0.02 ? cloud_layer_march(bc_half_eye, rd, bc_over_sky(rd), sky_time, 1.0e9, 1.0) : vec4(0.0);
	COLOR = layer.a < 0.002 ? vec4(0.0) : vec4(bc_fog((layer.rgb + bc_over_air(rd)) * exposure, rd) * layer.a, layer.a);
}
"""

const OVERLAY_TAIL := """
uniform float bc_swept = 0.0;   // True Night Sky: Luna sweeps the clouds away (main.gd _swept)
// Cloudsdale's own clouds are drawn after these, by the game, and know nothing of them (main.gd _city_order). So
// what lies before the city, on a ray that meets it (this box round its clouds), is left to a second quad drawn after
// the city's (bc_part 1).
uniform bool bc_city_out = false;   // the eye is outside it, and its clouds are drawn
uniform vec3 bc_city_from = vec3(0.0);
uniform vec3 bc_city_to = vec3(0.0);
instance uniform int bc_part = 0;
uniform bool bc_half_on = false;
uniform sampler2D bc_half : filter_linear, repeat_disable;
uniform mat3 bc_half_basis = mat3(1.0);
uniform vec2 bc_half_tan = vec2(1.0);
// The half-size picture in this direction (false: outside it). By direction, not by screen place, so
// it holds still whatever the camera has done since.
bool bc_half_at(vec3 rd, out vec4 layer) {
	vec3 v = rd * bc_half_basis;
	vec2 at = v.xy / max(v.z, 1e-4) / bc_half_tan;
	if (v.z < 0.01 || max(abs(at.x), abs(at.y)) > 0.998) return false;
	layer = textureLod(bc_half, vec2(at.x, -at.y) * 0.5 + 0.5, 0.0);
	return true;
}

// Does the sky lack its cloud at this pixel? (Its half-size picture is read between four of its cells: one
// marked and the sky shows none.)
bool bc_marked(vec2 uv, vec2 size, mat4 inv_lens, mat4 inv_view, vec3 eye, vec3 apart) {
	if (bc_mask_on == 0) return false;
	vec2 cells = floor(size * 0.5);
	vec2 cell = floor(uv * cells - 0.5) + 0.5;
	for (int i = 0; i < 4; i++) {
		vec2 at = clamp(cell + vec2(float(i & 1), float(i >> 1)), vec2(0.5), cells - 0.5) / cells;
		// (As the engine works out the sky's directions for one eye of two, to the letter: apart is that eye's
		// place beside the middle, 0 with one eye.)
		vec4 v = inv_lens * vec4(at * 2.0 - 1.0, 0.0, 1.0);
		if (bc_behind(normalize((inv_view * vec4(v.xyz / v.w + apart, 0.0)).xyz), eye)) return true;
	}
	return false;
}

// Does this stretch of a ray come where the clouds are? (They are raised round the city: cloud_city_rise.)
bool bc_layer_met(vec3 ro, vec3 rd, float from, float to) {
	float b = rd.y >= 0.0 ? max(rd.y, 1e-5) : min(rd.y, -1e-5);
	float at_base = (cloud_base - ro.y) / b;
	float at_top = (cloud_top_max() - ro.y) / b;
	from = max(from, min(at_base, at_top));
	to = min(to, max(at_base, at_top));
	if (from >= to) return false;
	for (int i = 0; i <= 8; i++) {
		vec3 p = ro + rd * mix(from, to, float(i) / 8.0);
		if (p.y >= cloud_base + cloud_city_rise(p.xz) - 1.0) return true;
	}
	return false;
}

global uniform vec4 bc_refl;
void vertex() {
	// A full-screen triangle pair, whatever the camera.
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
	// (But not in the puddles' picture, reflect.gd: its camera may stand close under the eye.)
	if (bc_refl.x > 0.0 && abs(CAMERA_POSITION_WORLD.y - bc_refl.z) < 0.01) POSITION = vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	float depth = textureLod(bc_depth, SCREEN_UV, 0.0).r;
	// Nothing behind (depth 0, reversed Z): the sky draws those clouds. Only the player's own view
	// (and views from where they stand, such as the photo camera): not mirrors, impostor bakes
	// or top-down orthographic cameras.
	// (Flat by the lens's [2][3]: in VR [3][3] holds the eye's place, and the overlay was never drawn there.)
	if (PROJECTION_MATRIX[2][3] == 0.0 || distance(CAMERA_POSITION_WORLD, sky_eye) > 1.5) {
		discard;
	}
	// Depth 0 (reversed Z): nothing opaque behind. Above the horizon the sky draws those clouds;
	// below it they are drawn here (the far sea is see-through and writes no depth).
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, max(depth, 1e-7), 1.0);
	view.xyz = view.xyz / view.w - EYE_OFFSET;   // (VR: from this eye, not the middle)
	vec3 rd = normalize((INV_VIEW_MATRIX * vec4(view.xyz, 0.0)).xyz);
	// Over nothing, the sky's clouds hand over to these at the horizon (bc_handoff).
	bool marked = depth <= 0.0 && !cloud_overlay_all && bc_marked(SCREEN_UV, VIEWPORT_SIZE, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX, CAMERA_POSITION_WORLD, EYE_OFFSET);
	float handoff = (depth > 0.0 || cloud_overlay_all || marked) ? 1.0 : bc_handoff(rd.y);
	if (handoff <= 0.0) {
		discard;
	}
	float scene = depth > 0.0 ? length(view.xyz) : 1.0e9;
	vec3 ro = CAMERA_POSITION_WORLD;
	// Quick out: the whole segment to the scene is below or above the cloud layer.
	float seg = min(scene, 1.0e6);
	float y_end = ro.y + rd.y * seg;
	float y_low = min(ro.y, y_end);
	float y_high = max(ro.y, y_end);
	bool misses = y_high < cloud_base || y_low > cloud_top_max();
	if (misses && !marked) {
		discard;
	}
	float over = handoff;
	// Which of the two draws this ray: 0 the one before the city's clouds, 1 the one after them, 2 each its part,
	// parted beside the middle of the city (no cloud comes near it: cloud_city).
	int way = 0;
	float parted = 0.0;
	if (bc_city_out && !marked && over >= 1.0) {
		vec3 one = (bc_city_from - ro) / rd;
		vec3 two = (bc_city_to - ro) / rd;
		vec3 lo = min(one, two);
		vec3 hi = max(one, two);
		float enters = max(max(lo.x, lo.y), lo.z);
		float leaves = min(min(hi.x, hi.y), hi.z);
		parted = (enters + leaves) * 0.5;
		if (enters > 0.0 && leaves > enters) {
			bool before = bc_layer_met(ro, rd, 0.0, min(parted, seg));
			way = !before ? 0 : (seg > parted && bc_layer_met(ro, rd, parted, seg) ? 2 : 1);
		}
	}
	if (way == 1 - bc_part) {
		discard;
	}
	vec4 half_layer;
	if (marked) {
		// The sky's own clouds, the high ones too, where they came into view this very frame.
		vec4 whole = volume_cloud_layer(sky_eye, rd, bc_over_sky(rd), sky_time, 1.0e9);
		if (whole.a < 0.002) {
			discard;
		}
		// The engine's fogs, as they came over the marks here (once over the half-size clouds, once over the sky).
		vec4 air = texelFetch(bc_mask, ivec2(clamp(SCREEN_UV, 0.0, 0.9999) * vec2(160.0, 90.0)) + ivec2(0, 91 + 90 * VIEW_INDEX), 0);
		vec3 lit = whole.rgb * exposure;
		ALBEDO = air.a < 0.0 || bc_mask_on == 0 ? bc_fog(lit, rd) : (lit * air.a + air.rgb) * air.a + air.rgb;
		ALPHA = whole.a * (1.0 - bc_swept);
	} else if (way != 2 && bc_half_on && ro.y >= cloud_base && (depth <= 0.0 || y_end < cloud_base) && bc_half_at(rd, half_layer)) {
		if (half_layer.a < 0.002) {
			discard;
		}
		ALBEDO = half_layer.rgb / half_layer.a;
		float drawn = half_layer.a * (1.0 - over);
		ALPHA = (half_layer.a - drawn) / max(1.0 - drawn, 1e-4) * (1.0 - bc_swept);
	} else {
	vec3 sky_col = bc_over_sky(rd);
	// The air in front of a mountain that hides the sun is in its shadow: the cloud there must not
	// glow with the sun's forward scatter (it shone through the mountain). From this pixel toward
	// the key light's place on screen, the share of sky (not scene) seen along the way.
	float key_vis = 1.0;
	if (depth > 0.0) {
		vec3 key_dir = (bc_sun_dir.y > 0.0 || !bc_moon_on) ? bc_sun_dir : bc_moon_dir;
		vec3 kv = (VIEW_MATRIX * vec4(key_dir, 0.0)).xyz;
		if (kv.z < -0.05) {
			vec4 kc = PROJECTION_MATRIX * vec4(kv, 0.0);
			vec2 key_uv = kc.xy / kc.w * 0.5 + 0.5;
			float open = 0.0;
			// (Seen from the clouds' height, the land below the horizon hides no sun.) A direction's
			// height is linear across the screen: worked out at the two ends, mixed between them.
			vec4 y_here_at = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, 1.0, 1.0);
			float y_here = (INV_VIEW_MATRIX * vec4(y_here_at.xyz - EYE_OFFSET * y_here_at.w, 0.0)).y;
			vec4 y_key_at = INV_PROJECTION_MATRIX * vec4(key_uv * 2.0 - 1.0, 1.0, 1.0);
			float y_key = (INV_VIEW_MATRIX * vec4(y_key_at.xyz - EYE_OFFSET * y_key_at.w, 0.0)).y;
			for (int i = 1; i <= 8; i++) {
				vec2 uv = mix(SCREEN_UV, key_uv, float(i) / 8.0);
				bool on_screen = uv.x >= 0.0 && uv.x <= 1.0 && uv.y >= 0.0 && uv.y <= 1.0;
				bool below = ro.y >= cloud_base && mix(y_here, y_key, float(i) / 8.0) < 0.0;
				open += (!on_screen || below || textureLod(bc_depth, uv, 0.0).r <= 0.0) ? 1.0 : 0.0;
			}
			key_vis = smoothstep(0.0, 0.5, open / 8.0);
		}
	}
	vec4 layer;
	vec4 before = vec4(0.0);
	if (way == 2 && bc_part == 0) {
		before = cloud_layer_march(ro, rd, sky_col, sky_time, parted, key_vis);
		if (before.a > 0.995) {
			discard;
		}
		before.rgb = bc_fog((before.rgb + bc_over_air(rd)) * exposure, rd);
	}
	if (way == 2 && bc_part == 0 && bc_half_on && ro.y >= cloud_base && (depth <= 0.0 || y_end < cloud_base) && bc_half_at(rd, half_layer)) {
		layer = vec4(half_layer.rgb / max(half_layer.a, 1e-4), half_layer.a);
	} else {
		layer = cloud_layer_march(ro, rd, sky_col, sky_time, way == 2 && bc_part == 1 ? parted : scene, key_vis);
		layer.rgb = bc_fog((layer.rgb + bc_over_air(rd)) * exposure, rd);
	}
	if (before.a > 0.0) {
		// The part behind the city: what the whole has over the part before it, so that the two laid over each
		// other are the whole again beside the city.
		float more = max(layer.a - before.a, 1e-5);
		layer = vec4(max(layer.rgb * layer.a - before.rgb * before.a, vec3(0.0)) / more, more / (1.0 - before.a));
	}
	if (layer.a < 0.002) {
		discard;
	}
	ALBEDO = layer.rgb;
	// In the handoff the sky has drawn layer.a * (1 - handoff) of this cloud already: add the rest.
	float sky_part = layer.a * (1.0 - over);
	ALPHA = (layer.a - sky_part) / max(1.0 - sky_part, 1e-4) * (1.0 - bc_swept);
	}
}
"""

const SECTION := """group_uniforms VolumeClouds;
// Volumetric cloud layer (dev 2026-09-23: clouds above us, moving, changing day to day,
// thicker and greyer for weather). Raymarched through a slab in the half-resolution pass
// and composited over the sky; SkyController drives coverage, wind and day seed, the
// weather drives coverage/density/darkness.
//
// Better Clouds (mod) changes, all inside this layer:
//  - Banding: the march's start was dithered over only half a step with white noise, so every
//    pixel's samples sat on (nearly) the same horizontal planes, cloud_thickness / cloud_steps
//    apart (23 m at 28 steps, 36 m at 18). With the steep edge ramp each plane showed as a
//    contour: the stacked "pancake" lines. Now, when a ray first meets a cloud's smooth body
//    (its shape before the puff detail), it halves the last step four times to find that
//    surface and marches on from just inside it in shorter, even steps. Every pixel then samples
//    the same depths under the cloud's own surface, so nothing lines up with world heights and
//    nothing shifts between neighbouring pixels as the wind moves the clouds. The clear-air
//    steps are dithered over a whole step by a hash pinned to the clouds (it drifts with them).
//    A sky shader has no history buffer, so there is no temporal accumulation: all of this has
//    to hold up in a single frame.
//  - Edges: a small Worley (cellular) detail noise erodes only the outer shell of each cloud,
//    warped by the shape noise; wispy at the base, billowy higher up. Cores are untouched, so
//    the silhouettes stay where they were.
//  - Tops: a larger octave of the same Worley noise, shaped into round caps, packs the upper body
//    with cauliflower domes creased where they meet. The tops are denser and shade each other
//    more; the creases get a cool slate ambient light.
//  - Light: dual-lobe Henyey-Greenstein phase (silver lining toward the sun, soft back
//    scatter), three multiple-scattering octaves (light reaches into thick cores), and the
//    powder darkening fades when looking toward the sun.
uniform bool volume_clouds = false;
uniform sampler3D cloud_noise : filter_linear_mipmap, repeat_enable;
uniform sampler3D cloud_detail : filter_linear_mipmap, repeat_enable;
uniform float cloud_base = 700.0;
uniform float cloud_thickness = 650.0;
// The march reads coverage/density/darkness from the global sky_cloud_shape, eased every frame by
// SkyController. These two material copies only grey the reflection cubemap (AT_CUBEMAP_PASS) and
// follow it at the cubemap's refresh rate, so easing weather does not re-render it every frame.
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.45;
uniform float cloud_darkness : hint_range(0.0, 1.0) = 0.0;
uniform vec2 cloud_drift = vec2(6.0, 2.0);      // metres per second
// Where the wind has carried the clouds so far (metres) is the global sky_cloud_offset,
// accumulated by SkyController each frame.
uniform vec2 cloud_seed = vec2(0.0);
uniform float cloud_shape_scale = 0.00032;      // noise repeats per metre (shape)
uniform int cloud_steps = 28;
// Where the clouds' small detail gives way to plainer shapes (metres).
uniform float cloud_detail_near = 6000.0;
uniform float cloud_detail_far = 16000.0;

group_uniforms BetterClouds;
uniform float cloud_detail_scale = 0.0045;      // detail texture repeats per metre (about 220 m)
uniform float cloud_erosion : hint_range(0.0, 1.0) = 0.7;
uniform float cloud_edge_band = 0.22;           // how deep into a cloud the erosion reaches
uniform float cloud_edge_softness = 0.1;        // density ramp at the surface, at the base (was 0.09)
uniform float cloud_top_softness = 0.06;         // the same higher up: lower is crisper billows
uniform float cloud_billow_mode : hint_range(0.0, 1.0) = 0.0;   // top erosion: 0 eats puff centres, 1 eats between puffs (round puffs on the domes)
uniform float cloud_warp = 0.45;                // how much the shape noise swirls the detail (bases: stringy wisps)
uniform float cloud_top_warp = 0.45;            // the same on the tops (more swirl drew silky strands there)
uniform float cloud_detail_rise = 0.0012;       // detail drift (tiles per second): slowly boiling edges
// The sky's time (sky_time) wraps every hour of play (rendering/limits/time/time_rollover_secs,
// 3600 s), so every drift that follows it turns a whole number of texture repeats in that hour:
// otherwise the texture jumped once an hour where the time wrapped (the cloudlets most clearly).
const float BC_TIME_LOOP = 3600.0;
float bc_loop_rate(float rate) { return round(rate * BC_TIME_LOOP) / BC_TIME_LOOP; }
uniform float cloud_forward_g : hint_range(0.0, 0.95) = 0.6;
uniform float cloud_back_g : hint_range(-0.9, 0.0) = -0.25;
uniform float cloud_forward_mix : hint_range(0.0, 1.0) = 0.7;
uniform float cloud_silver = 0.7;               // weight of the dual-lobe phase
uniform float cloud_phase_floor = 0.42;         // flat part of the phase (front-lit clouds stay bright)
uniform float cloud_multi_scatter : hint_range(0.0, 0.9) = 0.2;
uniform float cloud_inside_step : hint_range(0.25, 1.0) = 0.6;   // step inside a cloud, of a clear-air step
// The sun and the moon, set by the mod each frame, in the sky and the overlay alike. Not the sky's
// light built-ins: Godot lists every directional light in the world there in its own order (the
// lightning flash is one), and with the moon first the sky lit its clouds as by the sun, brighter
// and warmer than the overlay's beside them (a line along the horizon at night).
uniform bool bc_sun_on = false;
uniform vec3 bc_sun_dir = vec3(0.0, 1.0, 0.0);
uniform float bc_sun_ahead = 0.0;   // how much higher (its sine) it stands by the light than where it is drawn (main.gd _sun_ahead)
uniform vec3 bc_sun_color = vec3(1.0);
uniform float cloud_glow : hint_range(0.0, 1.0) = 1.0;
uniform float cloud_glow_energy = 0.9;
// How much sun the weather leaves (sky_controller weather_sun): the low sun's floors above must
// not light a rain deck pink at sunset.
uniform float bc_weather_sun = 1.0;
// Night sky glow (Better Clouds; main.gd sets bc_night_glow, 0 off and 1 as designed): a dark sky is
// never black. Airglow and scattered starlight give it a deep slate blue overhead, a lighter, dusty
// slate toward the horizon, and a faint olive band of airglow low down. Added in sky() before the
// stars (the game's or the Night Sky mod's), so they stay crisp on top, and night clouds stand out
// dark against it instead of melting into black.
uniform float bc_night_glow = 0.0;
uniform vec3 bc_glow_zenith = vec3(0.021, 0.022, 0.030);
uniform vec3 bc_glow_horizon = vec3(0.033, 0.034, 0.037);
uniform vec3 bc_glow_band = vec3(0.016, 0.014, 0.004);
// The clouds scatter this share of the glow around them (thin ones nearly match the sky; thick ones
// stand out dark against it rather than as black blotches).
uniform float bc_glow_cloud = 0.4;
vec3 bc_sky_glow(vec3 dir, float day) {
	if (bc_night_glow <= 0.0) return vec3(0.0);
	float dark = 1.0 - smoothstep(0.0, 0.35, day);
	float t = 1.0 - smoothstep(-0.02, 0.75, dir.y);
	vec3 c = mix(bc_glow_zenith, bc_glow_horizon, t * t);
	c += bc_glow_band * exp(-max(dir.y, 0.0) / 0.12);
	return c * bc_night_glow * dark * smoothstep(-0.2, 0.0, dir.y);
}
// Stars toward the horizon (sky(): in place of its fade, smoothstep(-0.05, 0.25, up), which left
// them nearly full bright down to 10 degrees): starlight crosses more air the lower it comes, about
// 6 times as much at 10 degrees and 40 at the horizon, and each air's worth takes bc_star_extinction
// magnitudes. So stars and the Milky Way thin out gradually toward the horizon: about two thirds
// as bright at 20 degrees, a third at 10, an eighth at 5, gone at the skyline.
uniform float bc_star_extinction = 0.25;
float bc_star_fade(float up) {
	float s = max(up, 0.0);
	float air = 1.0 / (s + 0.025 * exp(-11.0 * s));
	return smoothstep(-0.05, 0.02, up) * pow(10.0, -0.4 * bc_star_extinction * (air - 1.0));
}
// The sun's glow in the air around it, d the cosine of the angle from it (in place of the sky's own
// pow(d, sun_glow_size), everywhere it is drawn). That wide bell is right for a low sun, but by day
// it laid a grey-white haze over a third of the view, and the sky looked smudged (player report,
// 2026-12-17). With the sun high, most of it is gathered close: a bright, short corona round the disc,
// a small skirt, and only a trace of the wide bell, so the blue stays clean almost up to the sun.
uniform float bc_day_glow_wide = 0.05;
uniform float bc_day_glow_skirt = 0.1;
uniform float bc_day_glow_corona = 0.55;
uniform float bc_day_sun_core = 1.15;    // the disc's brightness by day, of the sky's own
float bc_high_sun(float day, float gold) {
	return smoothstep(0.6, 1.0, day) * (1.0 - smoothstep(0.0, 0.5, gold));
}
float bc_sun_bell(float d, float size, float day, float gold) {
	d = max(d, 0.0);
	float wide = pow(d, size);
	float k = bc_high_sun(day, gold);
	if (k <= 0.0) return wide;
	return mix(wide, wide * bc_day_glow_wide + pow(d, 260.0) * bc_day_glow_skirt + pow(d, 1100.0) * bc_day_glow_corona, k);
}
// The disc (edge: its 1 - cos(radius)): by day a crisp rim and a brighter face, in place of a rim that
// faded over nearly half the disc.
float bc_sun_disc(float disk, float d, float edge, float day, float gold) {
	return mix(disk, smoothstep(1.0 - edge * 0.78, 1.0 - edge * 0.66, d) * bc_day_sun_core, bc_high_sun(day, gold));
}
// Twilight (main.gd: 1 on, 0 off). The game warms the whole horizon at sunset, every way round.
// A real dusk is warm only toward the sun; the other way, as the sun goes down, the Earth's own
// shadow rises from the horizon as a band of blue-grey, with a pink band above it (the Belt of
// Venus, the sunset's light on the air past the shadow). Both rise and fade as the sun sinks, gone
// by about 7 degrees under the horizon; at dawn the same in reverse. In place of the sky's own
// gradient (sky(): col = mix(zenith, horizon, h)), from its two horizons with and without the glow.
uniform float bc_twilight = 1.0;
// How high the sun is as the light goes (its sine): the dusk's colours go by this, not by the drawn sun.
float bc_sun_y() { return clamp(bc_sun_dir.y + bc_sun_ahead, -1.0, 1.0); }
uniform float bc_twilight_warm_away = 0.3;   // the sunset's warmth left on the horizon away from the sun
uniform float bc_twilight_shadow = 0.85;
uniform float bc_twilight_belt = 0.85;
uniform float bc_twilight_mid = 0.55;     // the soft mid-sky band with the sun low
uniform float bc_twilight_focus = 0.25;   // the horizon's extra glow toward the sun's bearing
vec3 bc_twilight_sky(vec3 col, vec3 zenith, vec3 plain_horizon, vec3 warm_horizon, float h, vec3 dir) {
	if (bc_twilight <= 0.0) return col;
	vec2 sh = bc_sun_dir.xz;
	float sl = length(sh), dl = length(dir.xz);
	float ca = sl > 1e-4 && dl > 1e-4 ? dot(sh / sl, dir.xz / dl) : 0.0;
	// (Straight up, which way round it is means nothing.)
	float level = smoothstep(0.0, 0.5, dl) * bc_twilight;
	float toward = smoothstep(-0.3, 0.9, ca);
	float away = smoothstep(-0.2, 0.85, -ca) * level;
	vec3 c = mix(zenith, mix(plain_horizon, warm_horizon, mix(1.0, mix(bc_twilight_warm_away, 1.0, toward), level)), h);
	float se = degrees(asin(bc_sun_y()));
	// With the sun low the sky's own blend leaps from the warm band at the horizon to the deep
	// blue overhead within a few degrees. The light scattered between them is softer: a muted
	// lavender-peach that fades up the sky, more of it toward the sun.
	float low = (1.0 - smoothstep(3.0, 16.0, se)) * smoothstep(-7.0, -1.0, se);
	if (low > 0.0) {
		vec3 mid = mix(zenith, warm_horizon, 0.45);
		mid = mix(mid, vec3(dot(mid, vec3(0.2126, 0.7152, 0.0722))) * vec3(1.02, 0.92, 1.08), 0.3);
		float up = max(dir.y, 0.0);
		c = mix(c, mid, low * bc_twilight_mid * (1.0 - h) * exp(-up / 0.35) * mix(0.5, 1.0, toward));
		// And the horizon's glow gathers toward the sun's own bearing, fading smoothly round to the sides.
		float bearing = pow(max(ca, 0.0), 14.0) * level;
		c += warm_horizon * bc_twilight_focus * low * bearing * exp(-up / 0.1);
	}
	float on = (1.0 - smoothstep(0.5, 4.0, se)) * smoothstep(-8.0, -4.5, se) * away;
	if (on <= 0.0) return c;
	float el = degrees(asin(clamp(dir.y, -1.0, 1.0)));
	// The shadow's edge: just over the horizon as the sun sets, rising about as far as it sinks.
	float edge = 1.5 + max(-se, 0.0) * 0.9;
	float shadow = (1.0 - smoothstep(edge - 1.2, edge + 1.2, el)) * smoothstep(-3.0, -0.5, el);
	float belt = smoothstep(edge - 0.5, edge + 3.5, el) * (1.0 - smoothstep(edge + 6.0, edge + 18.0, el));
	float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(c, lum * vec3(0.36, 0.46, 0.78), shadow * on * bc_twilight_shadow);
	c = mix(c, lum * vec3(1.75, 0.8, 1.0), belt * on * bc_twilight_belt);
	return c;
}
// The thin high layers (cirrus, cloudlets) on a dark night: with no moon or twilight on them they
// would be ink blots over the stars. Real thin cloud lets most starlight through and catches a
// little of the sky's own glow, so an unlit one turns more see-through and takes a faint tint of
// the glow. Anything the moon or the dusk lights is bright enough to be left as it is.
uniform float bc_night_veil = 0.4;    // an unlit thin cloud's opacity at night, of its own
uniform float bc_night_floor = 0.75;  // the glow it catches, of the sky's
vec4 bc_thin_night(vec4 cl, vec3 rd) {
	float dark = 1.0 - smoothstep(0.0, 0.35, daylight);
	if (dark <= 0.0) return cl;
	float lum = dot(cl.rgb, vec3(0.3, 0.55, 0.15));
	float unlit = dark * (1.0 - smoothstep(0.03, 0.12, lum));
	cl.rgb = max(cl.rgb, bc_sky_glow(rd, daylight) * bc_night_floor * unlit);
	cl.a *= mix(1.0, bc_night_veil, unlit);
	return cl;
}
uniform vec3 cloud_glow_red = vec3(1.0, 0.5, 0.4);
uniform float bc_sun_energy = 1.0;
uniform bool bc_moon_on = false;
uniform vec3 bc_moon_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 bc_moon_color = vec3(1.0);
uniform float bc_moon_energy = 1.0;
// The moon's dark half: a trace of earthshine (the game's sky drew it at a twentieth, and its glow over
// the whole disc made it grey).
uniform float bc_moon_earthshine = 0.012;
// The moon's glow in the sky (main.gd swaps it in for the sky's own): 0 is the sky's own, a narrow
// bell that read as a grey disc with an edge; 1 adds wider, fainter skirts with the same peak, so
// the glow fades out into the sky and the wisps around it with no rim.
uniform float bc_moon_halo_soft = 1.0;
uniform bool bc_halos = true;   // the rings round the sun and moon (Settings: Halos; main.gd TRUE_RINGS)
float bc_moon_halo(float d) {
	d = max(d, 0.0);
	float core = pow(d, 400.0);
	return mix(core, 0.5 * core + 0.3 * pow(d, 110.0) + 0.2 * pow(d, 28.0), bc_moon_halo_soft);
}
// The sun in the sky (main.gd swaps it in for sky()'s own line). The game's glow is a wide bell
// (pow 32) that it multiplies by 3.5 at golden hour: at sunrise and sunset it flooded half the sky
// in an even orange wash around a big, flat pastel disc. Here, with the sun low (golden), the wide
// bell keeps bc_sun_glow_wide of itself and grows by bc_sun_golden_glow, not 2.5; a tight inner
// corona gathers the brightness round the disc, and the disc's core is a hotter white-gold.
uniform float bc_sun_glow_wide = 0.5;
uniform float bc_sun_golden_glow = 1.4;
uniform float bc_sun_corona = 0.9;
uniform float bc_sun_core = 1.4;
vec3 bc_sun_light(vec3 color, float d, float disk, float glow, float gold) {
	float peak = max(max(color.r, color.g), color.b);
	vec3 hot = mix(color, vec3(1.0, 0.93, 0.8) * peak, 0.6 * gold);
	float corona = pow(max(d, 0.0), 900.0) * bc_sun_corona * gold;
	float wide = glow * mix(1.0, bc_sun_glow_wide, gold) * (1.0 + gold * bc_sun_golden_glow);
	return hot * (disk * 6.0 * mix(1.0, bc_sun_core, gold) + corona) + color * wide;
}
// The warm air toward a low sun that the sky had from the volumetric fog (main.gd _sun_scatter: the part of it
// taken off the land).
uniform float bc_air_back = 0.0;
// How much of the sun's and moon's discs and glow the reflections show (main.gd _glints): the reflection
// map has no clouds and no land in front of them, so puddles showed a sun hidden by the storm or a hill.
uniform float bc_reflect_light = 1.0;
vec3 bc_sun_air(float d) {
	return bc_sun_color * bc_air_back * 0.6156 / pow(1.3844 - 1.24 * d, 1.5);
}
// The moon is solid: no stars through its dark half (sky() adds the moon on top of the stars, so
// they showed through the unlit side). size is the sky's moon_size, the disc's 1 - cos(radius).
float bc_moon_hide(vec3 dir, float size) {
	return 1.0 - smoothstep(1.0 - size * 1.05, 1.0 - size * 0.8, dot(dir, bc_moon_dir));
}
// Set while the overlay draws the clouds below the horizon (the sky then leaves them out: they
// would be hidden under the far sea, which writes no depth, or drawn twice).
uniform bool bc_overlay_below = false;
// While the overlay shows, it draws every cloud (full resolution, one march: no seam at the horizon).
uniform bool cloud_overlay_all = false;
// The handoff at the horizon between the sky's clouds (half resolution) and the overlay's (full
// resolution): 1 below, 0 above, cross-faded over a few pixels. A hard switch showed as a line.
// Both must light a cloud alike (the same sky colour and sun glow), or the handoff shows as a line.
float bc_handoff(float y) { return smoothstep(0.004, -0.004, y); }
// Cumulus tops: tightly packed cauliflower domes (a larger octave of the Worley detail carved
// into the upper body), solid-looking upper surfaces, and shaded creases between the domes.
uniform float cloud_billow_scale = 0.0011;      // dome noise repeats per metre (about 4 domes a 900 m tile)
uniform float cloud_billow = 0.0;              // how deep the creases between the domes are (0: smooth tops)
uniform float cloud_top_density : hint_range(1.0, 4.0) = 1.0;   // density toward the tops, of the base's
uniform float cloud_shadow : hint_range(0.5, 3.0) = 1.0;        // self-shadowing (sun optical depth scale)
uniform float cloud_crevice : hint_range(0.0, 1.0) = 0.7;       // shade in the creases between the domes
uniform vec3 cloud_crevice_tint : source_color = vec3(0.72, 0.8, 0.95);   // the creases' cool slate light
uniform float cloud_micro : hint_range(0.0, 1.0) = 0.0;   // fine vapour texture on the skin (near the camera)
// Each puff shading itself in the sunlight (the light march reads the puff detail): deep, busy
// shadows across the tops. Off: the softer, airier look.
uniform bool cloud_puff_shade = false;
uniform float cloud_micro_reach = 2500.0;      // how far out (metres) the fine texture reaches
uniform float cloud_dither_cell = 0.01;       // the dither grid, of the distance (a pixel wide, the dither crawled as the clouds drifted)
// Night: the moon lights the clouds like the sun (shadowed, with the silver lining), and a narrow
// corona lobe lights thin cloud right around it (also the sun's, weaker).
uniform float cloud_moon_light = 2.5;           // moonlight on the clouds, of the moon light's energy
uniform float cloud_corona = 0.35;              // the corona around the moon
uniform float cloud_corona_sun = 0.06;          // and around the sun
uniform float cloud_haze = 0.92;               // how far distant cloud melts into the sky colour
uniform float cloud_base_vary : hint_range(0.0, 0.4) = 0.3;   // how unevenly the bases sit (of the thickness)
uniform float cloud_solidity : hint_range(1.0, 6.0) = 2.5;   // how solid a cloud's body is, past its soft edge
uniform float cloud_wrap = 15.0;               // land inside a cloud is hidden by the cloud around it
uniform float cloud_deck_fill = 0.2;   // rain, storm and snow: a closed deck under the lumps
float cloud_deck() { return smoothstep(0.45, 0.65, sky_cloud_shape.x); }
// Under a deck, broad variation over a few kilometres (from the weather noise already read): heavy, low, dark
// stretches and thin, higher, lighter ones, and the small lumps unevenly spaced (0: the same all over).
uniform float cloud_deck_macro = 0.0;
uniform float cloud_deck_tone = 1.0;     // the light and dark of it
uniform float cloud_deck_warp = 0.3;     // how far the lumps are shifted, of the noise's tile
uniform float cloud_inner_grey : hint_range(0.0, 1.0) = 0.8;   // deep inside a cloud the light is grey, not sky blue
uniform vec3 cloud_inner_tint = vec3(0.8, 0.93, 1.2);
// How closely the march pins a cloud's surface (metres). The samples inside follow it, so what is
// left over (it depends on each pixel's dither) moved the puffs at the edge a few metres pixel to
// pixel: grain that crawled as the clouds drifted (it was 8 m).
uniform float cloud_find_precision = 0.5;
// Wispy edges seen from afar: a wisp's edge turns from clear to cloud over less than a pixel, and
// each pixel takes one sample of it, so the thin wisps broke into dots that crawled as the clouds
// drifted. cloud_pixel_angle: about one pixel of the sky's (half-resolution) cloud pass, in radians.
uniform float cloud_pixel_angle = 0.0017;
uniform float cloud_detail_blur = 1.0;   // puff detail blurred to this many pixels (mipmaps; 0: the GPU's own pick)
uniform float cloud_edge_aa = 0.02;      // the surface's density ramp at least this wide, per metre of a pixel
uniform float cloud_fringe_fade = 0.6;   // erosion eased off toward the smooth body's very edge (0: off; 1 swelled the outlines)
// Between two clear samples the march looks for a thin edge (a wisp, a grazing ray) when either lies within
// cloud_probe_band of a cloud's surface, at cloud_probes places.
// (Too narrow a band and one look only: from the mountain city, wisps thinner than a step were found by
// some of the dither's squares and missed by the next, and their edges broke into blocks. main.gd sets 0.2 and 2.)
uniform float cloud_probe_band = 0.08;
uniform int cloud_probes = 1;
uniform float cloud_jitter = 1.0;        // how much each ray's start is dithered (0: not at all)
uniform float cloud_entry_depth : hint_range(0.0, 1.0) = 0.2;   // first sample past the surface, of an inside step
// Towers: some cloud banks (picked by a broad noise of their own) build up to cloud_tower_lift
// times the layer's thickness higher, with rounder tops; the bases stay where they are.
uniform float cloud_towers : hint_range(0.0, 1.0) = 1.0;   // 0: every cloud within the layer
uniform float cloud_tower_lift = 2.5;
// Above the ordinary layer only towers stand: the clear-air steps there are this many times longer
// (inside a tower they are as short as anywhere). The steps below keep the ordinary layer's size,
// so the ordinary clouds look and cost as before.
uniform float cloud_tower_stride = 2.5;
uniform float cloud_tower_empty = 2.0;   // and this many times longer again over ground with no cloud at all
// ...but a stride never longer than this (metres): toward the horizon the steps are already long,
// and longer strides there jumped over whole tower tops, which drew horizontal bands and blocks.
uniform float cloud_tower_max_step = 120.0;
// Seen from the clouds' own height or above, the long level rays may step at most this many times
// the square root of the distance (metres): a kilometre between two looks jumped right over the
// clouds' tops, and whether a ray hit one was down to its dither, shared by a block of pixels, so
// the tops broke up into square tiles. A round head some 500 m across then misses by about a pixel
// at any distance. 0: off (also: from below, where the steps are short anyway).
uniform float cloud_level_step = 0.0;
// ...and from how far under the base too (metres; main.gd: everywhere). The step, the reach and the search
// for a cloud's edge all changed at the very height of the base, which the mountain city's streets lie at.
uniform float cloud_level_under = 0.0;
// With it, the rays leap over open sky: metres of it per unit the cover falls short of a cloud
// (measured over the cloud noise: 199 of 200 times there is none nearer).
uniform float cloud_open_run = 2200.0;
// From the base's height up: a cloud's skin is found to within this share of its distance (a pixel is
// about 0.001 of it).
uniform float cloud_find_far = 0.0004;
// A tower thins out as it climbs (only its densest cores reach the top): round, uneven heads
// instead of the map's outline pushed straight up into walls and flat lids.
uniform float cloud_tower_narrow = 0.12;
uniform float cloud_tower_taper = 0.5;   // where a tower's top starts to round off, of its height
// The highest a cloud can reach, of the thickness above the base.
// Broad base heights: whole clouds and banks sit higher or lower over a few kilometres (up to
// cloud_base_broad of the thickness), so seen from near cloud height the far bases don't all fall
// on one dead-straight shelf. The cloud keeps its full height (its whole profile is lifted).
uniform float cloud_base_broad : hint_range(0.0, 0.8) = 0.45;
float cloud_base_lift_wq(vec2 wq) {
	return texture(cloud_noise, vec3(wq * 0.9 + vec2(0.53, 0.17), 0.53)).r * cloud_base_broad;
}
float cloud_base_lift(vec3 p) {
	vec2 q = p.xz + sky_cloud_offset;
	return cloud_base_lift_wq(q * cloud_shape_scale * 0.18 + cloud_seed);
}
// The mountain city stands at the height of the low clouds: over it they sit higher, so it lies
// under the clouds, not in them. cloud_city: the middle (world x and z), the least height of the
// cloud bases there (metres), how far out that holds (metres; 0: off); beyond that the bases come
// back down over cloud_city_slope metres. Whole clouds are raised, so they keep their shape.
uniform vec4 cloud_city = vec4(0.0);
uniform float cloud_city_slope = 1500.0;
float cloud_city_rise(vec2 xz) {
	if (cloud_city.w <= 0.0) return 0.0;
	return max(cloud_city.z - cloud_base, 0.0) * (1.0 - smoothstep(cloud_city.w, cloud_city.w + cloud_city_slope, distance(xz, cloud_city.xy)));
}
global uniform vec4 bc_front;
global uniform vec4 bc_front_shape;
global uniform vec4 bc_cell_a;
global uniform vec4 bc_cell_b;
global uniform vec4 bc_cell_c;
global uniform vec4 bc_cell_d;
// Lightning (lightning.gd): up to two flashes lighting the clouds from inside, xyz where (world),
// w how bright now (0: none). bc_flash_reach: metres the light spreads through the cloud.
global uniform vec4 bc_flash_a;
global uniform vec4 bc_flash_b;
uniform float bc_flash_reach = 900.0;
uniform vec3 bc_flash_col = vec3(0.78, 0.82, 1.0);
vec3 bc_flash_light(vec3 p, vec4 f) {
	// Light scattered through the cloud from inside: a bright core around the channel and a wide,
	// soft spread (multiple scattering carries some of it kilometres through the storm).
	float r = distance(p, f.xyz);
	return bc_flash_col * f.w * (exp(-r / bc_flash_reach) + 0.12 * exp(-r / (bc_flash_reach * 3.5)));
}
// A shower or thunderstorm cell builds up to bc_cell_lift times the layer's thickness (above its
// base): a cumulonimbus is far taller than the field's towers.
const float bc_cell_lift = 5.0;
bool bc_cells_on() { return bc_cell_a.w + bc_cell_b.w + bc_cell_c.w + bc_cell_d.w > 0.0; }
float cloud_span_towers() { return 1.0 + cloud_towers * cloud_tower_lift + cloud_base_broad; }
float cloud_span_max() { return cloud_towers > 0.0 && bc_cells_on() ? max(cloud_span_towers(), 1.0 + bc_cell_lift + cloud_base_broad) : cloud_span_towers(); }
// The top of everything (metres): the clouds over the city reach higher.
float cloud_top_max() { return cloud_base + cloud_thickness * cloud_span_max() + (cloud_city.w > 0.0 ? max(cloud_city.z - cloud_base, 0.0) : 0.0); }
// Banks and open sky: a broader noise (about three times the coverage map's size) raises the cover
// in some regions and lowers it in others, so the clouds gather into organised banks with wide
// stretches of clear sky between them instead of one even scatter of clouds (same mean cover).
uniform float cloud_cluster : hint_range(0.0, 0.6) = 0.25;
// And their opacity: in the sparse regions the clouds are thinner veils (stars and the moon show
// through a little), in the dense ones solid enough to hide every star. 0: the same everywhere.
uniform float cloud_veil : hint_range(0.0, 1.0) = 0.25;
// Night (main.gd: 0 by day, 1 at night): the puffs' erosion eases off by cloud_night_smooth (broad
// soft masses under the moon instead of cotton balls), and moonlight scatters more evenly
// (cloud_night_silver of the forward lobe flattened out): the moon lights the clouds' bodies,
// not a bright rim on every cloud near it.
uniform float cloud_night = 0.0;
uniform float cloud_night_smooth : hint_range(0.0, 1.0) = 0.3;
uniform float cloud_night_silver : hint_range(0.0, 1.0) = 0.7;
// Undersides: the light under a cloud comes from the blue sky around it and the land below, and
// reads as a cool blue-grey under bright tops (of the sky's own colour there).
uniform float cloud_under_cool : hint_range(0.0, 1.0) = 1.0;   // 0: the sky's colour, 1: a cool blue-grey
uniform float cloud_under_light = 0.95;
// A wider silver lining: thin edges toward the sun glow (a forward lobe, on the cloud's outer skin).
uniform float cloud_silver_edge = 1.0;
// Long, flat cloud streets in some stretches of the sky (0: none).
uniform float cloud_bands = 1.0;
// The sun low: light filtering through thin margins (cloud_edge_glow), cooler slate light in thick
// cores (cloud_sunset_cool), and some clouds catching less of it (cloud_sun_catch: how much less).
uniform float cloud_edge_glow = 0.2;
uniform float cloud_sunset_cool = 0.8;
uniform float cloud_sun_catch = 0.45;
// High cirrus: one thin sheet of ice cloud high above the cumulus, streaked along the wind and in
// places rippled, that catches the sunset and the moon. One pass in the sky, a few texture reads.
uniform float cloud_cirrus : hint_range(0.0, 2.0) = 1.0;   // how much (0: none)
uniform float cirrus_height = 7500.0;
uniform float cirrus_scale = 0.00005;        // streak noise repeats per metre, along the wind
uniform float cirrus_stretch = 2.6;          // how much finer across the wind (longer streaks)
uniform float cirrus_ripple_scale = 0.0009;  // ripple detail repeats per metre
uniform float cirrus_ripple = 0.7;           // how rippled the rippled patches are
uniform float cirrus_opacity = 0.6;
uniform float cirrus_light = 1.0;
// The day's draw for the cirrus (0..1): how much there is, and the heading of its streaks. Set by
// main.gd from cloud_seed. They were hashed from cloud_seed here, with fract(sin(x) * 43758.5),
// which is too touchy for a GPU: the sky's different compiled versions rounded sin a hair
// differently, and the hair became a different heading and amount, so the whole sheet jumped
// between two patterns from one frame to the next (player report, 2026-12-07).
uniform float bc_cirrus_day = 0.7;
uniform float bc_cirrus_heading = 0.3;
// How much the dense parts of the sheet hold back the forward glow (the thin wisps glow most
// toward the sun or moon, the dense pockets stay darker).
uniform float cirrus_self_shade = 1.8;
// The forward glow's limit, in units of the light (it fed the god rays a sheet of very bright
// cloud around the sun, and they smeared it over the sky).
uniform float cirrus_glow_max = 1.6;
// Moonlight on the cirrus: the forward glow's strength and spread (g: higher is tighter around
// the moon), and the light every part of the sheet gets.
uniform float cirrus_moon_glow = 0.8;
uniform float cirrus_moon_g = 0.7;
uniform float cirrus_moon_base = 0.5;
// How far the ripple cells are pushed about (in cells), so they never sit in rows.
uniform float cirrus_ripple_warp = 1.0;
// How soft and frayed the edges of the streaks are (0: the old crisp, combed edges).
uniform float cirrus_edge_soft = 1.0;
// How far the streaks bend sideways (in noise units; 0: straight).
uniform float cirrus_bend = 0.12;
// A finer curl on top of that (the streaks hook and sway a little on their way), and how far each
// streak thins out toward its ends (0: cut off at its full strength).
uniform float cirrus_curl = 0.06;
uniform float cirrus_taper = 0.9;
// Mid-level cloud (altocumulus): on some days a patchy sheet of rounded cloudlets a few kilometres
// up, between the cumulus and the cirrus, in loose fields with clear sky around them. It gives the
// sky a layer at a middle distance (depth between the low clouds and the high), and catches the
// moon at night. One pass in the sky, a few texture reads, like the cirrus.
uniform float cloud_alto : hint_range(0.0, 2.0) = 1.0;   // how much (0: none)
uniform float alto_height = 4200.0;          // (at least 500 m over the tallest towers)
uniform float alto_scale = 0.00009;          // the fields: noise repeats per metre
uniform float alto_cell_scale = 0.0011;      // the cloudlets: puff texture repeats per metre (4 cells a repeat)
uniform float alto_opacity = 0.92;
// The sheet bends down toward the horizon like a low dome of this radius (metres; 0: flat). Seen along a
// flat sheet every puff was squashed to a streak; the dome keeps the view onto it at 22 degrees or more.
uniform float alto_dome = 50000.0;
// How firm a cloudlet's rim is (the width of its edge), and how bright the sun makes it.
uniform float alto_edge = 0.6;
uniform float alto_sun = 0.6;
// The fields: where the sky holds cloudlets at all (broad noises, tens of kilometres across; above alto_open,
// less alto_open_day of it as the day's amount grows), each field uneven within, loose at its edges.
uniform float alto_open = 0.67;
uniform float alto_open_day = 0.26;
uniform float alto_fill = 0.27;     // how closely the puffs stand in a field's heart (lower: closer, less blue between)
uniform float alto_fray = 0.6;      // how ragged the puffs' rims are
uniform float alto_core = 0.24;              // how much greyer the thick middles are
uniform float alto_light = 1.0;
// The day's draw (0..1), set by main.gd from cloud_seed: under about 0.3 there is none.
uniform float bc_alto_day = 0.35;
// How much the cloudlets line up in rows across the wind (0: round), how lumpy their rims are, and
// how strongly the low sun lights their near sides and leaves their far sides in shade.
uniform float alto_rows = 0.6;
uniform float alto_lumps = 0.35;
uniform float alto_side_light = 1.0;
// A glow that saturates smoothly near its limit (a hard min() flattened the moon's corona into a
// plateau with a visible edge where it ended).
float cirrus_soft_cap(float x, float cap) { return cap * (1.0 - exp(-x / cap)); }

float cloud_hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
// A hash of a 3D cell (no sin: large cell numbers stay well mixed).
float cloud_hash3(vec3 p) {
	vec3 p3 = fract(p * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}


// Density at a world point in the slab: broad coverage from a low-frequency slice, puffy
// shape from three noise octaves, a cumulus profile (flat base, rounded towers), then (detail)
// Worley erosion of the outer shell. body: the smooth body before any erosion, > 0 inside it.
// The march uses body, not the eroded density, to find surfaces and to tell inside from out:
// it changes slowly, so neighbouring pixels agree and nothing flickers as the puffs drift.
// The tops' domes are part of the body (the march finds their surfaces, the light march sees them
// shade each other). crease: 0 deep in a crease between domes, 1 on a dome (or no domes here).
// The clouds change shape (main.gd: the global bc_cloud_time, seconds of wind; 0 while the clouds
// are held). The shape's three octaves drift through the clouds slowly, each its own way and a
// little upward, so the sum (the clouds' outline) keeps changing: billows swell and rise, gaps
// open and close, a cloud splits or merges with the next, over minutes, while the cover pattern
// (where clouds are at all) rides the wind as before. bc_evolve_* are metres per second of it.
global uniform float bc_cloud_time;
const vec3 bc_evolve_a = vec3(0.35, 0.25, 0.2);
const vec3 bc_evolve_b = vec3(-0.45, 0.3, 0.35);
const vec3 bc_evolve_c = vec3(0.3, 0.4, -0.6);
// Realistic weather's weather on its way (main.gd _forecast_view): the game's cloud shape
// (sky_cloud_shape: cover, density, darkness) is one for the whole sky, so a front greyed the sky
// from horizon to horizon at once. bc_front: xy the direction the weather comes from (unit, world
// x and z), z how far out its edge is (metres from the eye, along that direction), w how wide the
// edge is (0: no front); bc_front_shape: the cloud shape beyond the edge (xyz) (w unused).
// bc_cell_a..d: shower and thunderstorm cells, xy their middle (world x and z), z
// their radius, w how strong (0: none; 1 a thunderstorm). A cell is a tall, dark heap of cloud.
// (bc_front, bc_front_shape and bc_cell_a..d are declared above cloud_span_max.)
float bc_cell_one(vec2 xz, vec4 c) {
	return c.w > 0.0 ? c.w * (1.0 - smoothstep(c.z * 0.4, c.z, distance(xz, c.xy))) : 0.0;
}
float bc_cell_at(vec2 xz) {
	if (bc_cell_a.w + bc_cell_b.w + bc_cell_c.w + bc_cell_d.w <= 0.0) return 0.0;
	return max(max(bc_cell_one(xz, bc_cell_a), bc_cell_one(xz, bc_cell_b)), max(bc_cell_one(xz, bc_cell_c), bc_cell_one(xz, bc_cell_d)));
}
float bc_front_at(vec2 xz) {
	return bc_front.w > 0.0 ? smoothstep(bc_front.z - bc_front.w, bc_front.z + bc_front.w, dot(xz - sky_eye.xz, bc_front.xy)) : 0.0;
}
// How far (metres, over the ground) the clouds' shape stays the one it is at xz: up to the nearest
// cell's rim or the front's edge (0 within either).
float bc_shape_run(vec2 xz) {
	float run = 1.0e5;
	if (bc_cell_a.w > 0.0) run = min(run, distance(xz, bc_cell_a.xy) - bc_cell_a.z);
	if (bc_cell_b.w > 0.0) run = min(run, distance(xz, bc_cell_b.xy) - bc_cell_b.z);
	if (bc_cell_c.w > 0.0) run = min(run, distance(xz, bc_cell_c.xy) - bc_cell_c.z);
	if (bc_cell_d.w > 0.0) run = min(run, distance(xz, bc_cell_d.xy) - bc_cell_d.z);
	if (bc_front.w > 0.0) run = min(run, abs(dot(xz - sky_eye.xz, bc_front.xy) - bc_front.z) - bc_front.w);
	return max(run, 0.0);
}
// Where a ray (xz) runs within a cell's rim: from x to y (y < x: never).
vec2 bc_cell_span(vec3 ro, vec3 rd, vec4 c) {
	if (c.w <= 0.0) return vec2(1.0, 0.0);
	vec2 o = ro.xz - c.xy;
	float a = max(dot(rd.xz, rd.xz), 1e-8);
	float b = dot(o, rd.xz);
	float disc = b * b - a * (dot(o, o) - c.z * c.z);
	if (disc <= 0.0) return vec2(1.0, 0.0);
	disc = sqrt(disc);
	return vec2(-b - disc, -b + disc) / a;
}
vec3 bc_shape_at(vec2 xz, float cell) {
	vec3 s = sky_cloud_shape;
	if (bc_front.w > 0.0) s = mix(s, bc_front_shape.xyz, bc_front_at(xz));
	if (cell > 0.0) s = mix(s, max(s, vec3(0.8, 2.0, 0.8)), cell);
	return s;
}
bool bc_local_shape() {
	return bc_front.w > 0.0 || bc_cell_a.w + bc_cell_b.w + bc_cell_c.w + bc_cell_d.w > 0.0;
}
// hl / shade_z (for the march's lighting): the height in the layer (0..1, its base lifted as here)
// and the darkening of the weather here, so the march need not read them again.
float cloud_density_hz(vec3 p, float time, bool detail, bool domes, float widen, out float body, out float crease, out float hl, out float shade_z) {
	body = -1.0;
	crease = 1.0;
	hl = 0.0;
	shade_z = sky_cloud_shape.z;
	// hb: height over the base, of the layer's thickness; h: of this cloud's own height (towers).
	float hb = (p.y - cloud_base - cloud_city_rise(p.xz)) / cloud_thickness;
	if (hb < 0.0 || hb > cloud_span_max()) return 0.0;
	vec3 q = p + vec3(sky_cloud_offset.x, 0.0, sky_cloud_offset.y);
	// Far away the march's steps are much longer than a puff, and crisp small detail sampled that
	// coarsely flickers as the clouds move: it gives way to softer, plainer shapes with distance.
	float far = distance(p, sky_eye);
	float near_detail = 1.0 - smoothstep(cloud_detail_near, cloud_detail_far, far);
	vec2 wq = q.xz * cloud_shape_scale * 0.18 + cloud_seed;
	// The cloud shape here (the weather on its way, the cells): the game's, else.
	float cell = bc_cell_at(p.xz);
	// Over the towers only a cell reaches: nothing here before the nearest one.
	if (hb > cloud_span_towers() && cell <= 0.0) {
		body = -3.0 - bc_shape_run(p.xz);
		return 0.0;
	}
	vec3 shape3 = bc_local_shape() ? bc_shape_at(p.xz, cell) : sky_cloud_shape;
	shade_z = shape3.z;
	float weather = texture(cloud_noise, vec3(wq, 0.37)).r;
	float cluster = cloud_cluster > 0.0 || cloud_veil > 0.0 || cloud_bands > 0.0 ? texture(cloud_noise, vec3(wq * 0.31 + vec2(0.71, 0.23), 0.19)).r : 0.5;
	// Bands: in some stretches of sky (where the clusters run high) the cover lies in long streets
	// along the day's heading, flatter and without towers, between the rounder heaps.
	float bands = 0.0;
	if (cloud_bands > 0.0) {
		bands = smoothstep(0.58, 0.75, cluster) * cloud_bands;
		float bh = bc_cirrus_heading * 6.2832 + 0.5;
		vec2 ba = vec2(cos(bh), sin(bh));
		float streets = texture(cloud_noise, vec3(dot(wq, ba) * 0.3 + 0.37, dot(wq, vec2(-ba.y, ba.x)) * 1.5 + 0.81, 0.53)).r;
		weather = mix(weather, streets + (weather - 0.5) * 0.35, bands);
	}
	// (Less a little: spread out, the cover came out a few points more on average.)
	weather += ((cluster - 0.5) * 2.0 - 0.06) * cloud_cluster;
	float cover = smoothstep(1.0 - shape3.x - 0.12, 1.0 - shape3.x + 0.18, weather);
	if (cover <= 0.0) {
		// Open sky here, whatever the height; and the further the cover is from any cloud, the
		// further off the nearest one is (cloud_level_step: the march leaps that far).
		body = -3.0;
		if (cloud_level_step > 0.0) body -= min(max(1.0 - shape3.x - 0.12 - weather - 0.02, 0.0) * cloud_open_run, bc_local_shape() ? bc_shape_run(p.xz) : 1.0e5);
		return 0.0;
	}
	if (cloud_base_broad > 0.0) {
		hb -= cloud_base_lift_wq(wq);
		if (hb < 0.0) return 0.0;
	}
	// Towering banks: where their own broad noise is high (about 1 to 3 km across) and the cloud is
	// well formed, the cloud is up to cloud_tower_lift taller, and its top tapers over less of its
	// height (round heads, not cones).
	float tower = 0.0;
	float tw = 0.5;
	if (cloud_towers > 0.0) {
		tw = texture(cloud_noise, vec3(wq * 1.7 + vec2(0.29, 0.61), 0.71)).r;
		tower = smoothstep(0.42, 0.75, tw) * smoothstep(0.3, 0.8, cover) * cloud_towers * (1.0 - bands);
	}
	// A shower or thunderstorm cell towers whatever the field's draw (with tall clouds on).
	tower = max(tower, cloud_towers > 0.0 ? cell : 0.0);
	float span = 1.0 + max(tower * cloud_tower_lift, cloud_towers > 0.0 ? cell * bc_cell_lift * mix(0.45, 1.0, smoothstep(0.3, 0.7, tw)) : 0.0);
	if (hb > span) {
		// Over this cloud's top: none within a fifth of the height over it.
		body = -2.0 - min((hb - span) * cloud_thickness * 0.2, 9000.0) / 10000.0;
		return 0.0;
	}
	float h = hb / span;
	// Taller where the weather is strongest; bases stay flat and soft.
	float top = mix(0.35, 1.0, cover) * mix(1.0, 0.6, bands);
	float taper = top * mix(0.55, cloud_tower_taper, tower);
	// The bases sit unevenly (a flat lid cut a dead-straight line across the mountains that rise
	// into it), each with a soft underside.
	// (The early out takes the lowest base; the lift comes from the shape noise read below, free.)
	float profile = smoothstep(0.0, 0.1, hb) * (1.0 - smoothstep(taper, top, h));
	if (profile <= 0.0) return 0.0;
	vec3 sp = q * cloud_shape_scale + vec3(cloud_seed.x, 0.0, cloud_seed.y);
	// The deck's broad variation: heavy 1 in its thick stretches, -1 in its thin ones.
	float macro = cloud_deck_macro > 0.0 ? cloud_deck_macro * cloud_deck() : 0.0;
	float heavy = 0.0;
	if (macro > 0.0) {
		heavy = clamp((weather - 0.5) * 3.2 + (tw - 0.5) * 3.2, -1.0, 1.0) * macro;
		sp.xz += (vec2(tw, weather) - 0.5) * cloud_deck_warp * macro;
		shade_z = clamp(shade_z + heavy * 0.42 * cloud_deck_tone, -0.35, 1.0);
	}
	float ev = bc_cloud_time * cloud_shape_scale;
	vec3 spa = sp - bc_evolve_a * ev;
	float n2 = texture(cloud_noise, (sp - bc_evolve_b * ev) * 2.7 + vec3(0.13)).r;
	// Bases about 1.2 km across lift by up to cloud_base_vary of the thickness.
	float lift = n2 * cloud_base_vary * (1.0 - 0.55 * heavy);
	profile = smoothstep(lift, lift + 0.14, hb) * (1.0 - smoothstep(taper, top, h));
	float shape = texture(cloud_noise, spa).r * 0.62 + n2 * 0.26
		+ texture(cloud_noise, (sp - bc_evolve_c * ev) * 7.3 + vec3(0.41)).r * 0.12;
	// Heavy weather: a mottled, lumpy underside instead of an even lid.
	float lump_mix = smoothstep(0.7, 0.95, shape3.x);
	float lumps = lump_mix > 0.0 ? mix(1.0, 0.55 + texture(cloud_noise, spa * 1.9 + vec3(0.7)).r * 0.9, lump_mix) : 1.0;
	// A little growth first, so erosion frays the edge rather than shrinking the whole cloud.
	float grow = cloud_erosion * 0.02;
	// (And the heavy weather's deck closed: the lumps alone opened holes of blue sky in the rain.)
	float d = shape * profile * cover * lumps - (0.52 - shape3.x * 0.25) + grow + lump_mix * cloud_deck_fill * profile
		- tower * cloud_tower_narrow * smoothstep(0.15, 1.0, h);
	// (A rain deck stays closed.)
	if (macro > 0.0) d += heavy * (heavy > 0.0 ? 0.08 : 0.05 * (1.0 - lump_mix)) * profile;
	// Domes on the upper part (inverted Worley: 1 at a dome's middle), read only near the surface:
	// further out they cannot reach it, and deep cores do not show them.
	float dome_w = smoothstep(0.12, 0.45, h) * cloud_billow * (1.0 - smoothstep(12000.0, 25000.0, far));
	if (domes && dome_w > 0.0 && d > -dome_w * 0.7 && d < cloud_edge_band) {
		float wb = texture(cloud_detail, q * cloud_billow_scale + vec3(cloud_seed.x * 0.7, 0.31, cloud_seed.y * 0.7)).r;
		// A round cap over each cell (the raw distance makes cones), creased where cells meet.
		float f = 1.0 - wb;
		float cap = sqrt(max(1.0 - f * f * 2.0, 0.0));
		// Faded out toward the core (no step in the density there: a step drew contour lines).
		d += (cap - 0.6) * dome_w * 1.6 * (1.0 - smoothstep(cloud_edge_band * 0.4, cloud_edge_band, d));
		crease = mix(1.0, smoothstep(0.15, 0.8, cap), smoothstep(0.12, 0.45, h));
	}
	body = d;
	if (d <= -widen) return 0.0;
	// Erosion only in the shell (d < cloud_edge_band): cores skip the read.
	if (detail && d < cloud_edge_band) {
		vec3 dp = q * cloud_detail_scale + vec3(cloud_seed.y, 0.0, cloud_seed.x)
			+ vec3(n2 - 0.5, (n2 - 0.5) * 0.5, 0.5 - n2) * mix(cloud_warp, cloud_top_warp, smoothstep(0.2, 0.5, h)) + vec3(0.0, -time * bc_loop_rate(cloud_detail_rise), 0.0);
		float w;
		if (cloud_detail_blur > 0.0) {
			// The pixel's width here, in texels of the detail texture (64 a tile).
			float texels = far * cloud_pixel_angle * cloud_detail_blur * cloud_detail_scale * 64.0;
			w = textureLod(cloud_detail, dp, log2(max(texels, 1.0))).r;
		} else {
			w = texture(cloud_detail, dp).r;   // 1 at the cell centres: round puffs
		}
		// Wispy, stringy strands at the base; billowy puffs higher up.
		float wd = mix(1.0 - w, mix(w, 1.0 - w, cloud_billow_mode), clamp(h * 3.0, 0.0, 1.0));
		float edge = 1.0 - d / cloud_edge_band;
		// Toward the body's very edge the erosion eases off, so the thinnest wisps are soft gradients.
		float fringe = cloud_fringe_fade > 0.0 ? mix(1.0, smoothstep(0.0, cloud_edge_band * 0.5, d), cloud_fringe_fade) : 1.0;
		d -= wd * edge * cloud_erosion * (1.0 - cloud_night * cloud_night_smooth) * cloud_edge_band * near_detail * fringe;
		if (d <= 0.0) return 0.0;
		// Micro erosion: a third, much finer octave (puffs of about 15 m) frays the outer skin into
		// vapour, so the domes are not smooth satin. Only in the thin skin and within about 2 km:
		// further out the march's steps are many times its size and it flickered as it moved.
		float micro = cloud_micro * (1.0 - smoothstep(cloud_micro_reach * 0.32, cloud_micro_reach, far));
		if (micro > 0.0 && d < 0.08) {
			float w2 = texture(cloud_detail, q * cloud_detail_scale * 3.7 + vec3(0.37, 0.11, 0.73) + vec3(0.0, time * bc_loop_rate(cloud_detail_rise) * 2.0, 0.0)).r;
			d -= (1.0 - w2) * micro * 0.08 * (1.0 - d / 0.08);
			if (d <= 0.0) return 0.0;
		}
	}
	float soft = mix(cloud_edge_softness, cloud_top_softness, smoothstep(0.2, 0.55, h));
	soft = mix(0.14, soft, near_detail);
	soft = max(soft, far * cloud_pixel_angle * cloud_edge_aa);
	float dense = mix(1.0, mix(min(1.3, cloud_top_density), cloud_top_density, near_detail), smoothstep(0.25, 0.6, h));
	float veil = mix(1.0, mix(0.4, 1.3, smoothstep(0.3, 0.7, cluster)), cloud_veil);
	// widen (the light march's further samples): the edge softened about evenly both sides of it.
	float ramp = widen > 0.0 ? smoothstep(-widen, max(soft, widen), d) : smoothstep(0.0, soft, d);
	hl = clamp(hb, 0.0, 1.0);
	return ramp * 1.6 * dense * veil * shape3.y;
}
float cloud_density_w(vec3 p, float time, bool detail, bool domes, float widen, out float body, out float crease) {
	float hl;
	float sz;
	return cloud_density_hz(p, time, detail, domes, widen, body, crease, hl, sz);
}
float cloud_density_at(vec3 p, float time, bool detail, bool domes, out float body, out float crease) {
	return cloud_density_w(p, time, detail, domes, 0.0, body, crease);
}

// Optical depth toward the sun. The nearest sample sees the domes and the puff detail, so each
// puff shades itself (lit on the sun's side, darker behind): without that the domes shaded as
// smooth satin. Further out the plain body is enough and saves texture reads.
// Four samples at growing distances (out to 6, 17, 32 and 52% of the
// slab; the old march reached 56%), each in the middle of its segment. The three further out read
// the cloud with its edge softened over about their segment's length (cloud_light_soft): with the
// ordinary crisp edge, each sample crossing into a cloud along the way stepped the light down at
// once, and the shading inside a sunlit cloud fell off in three or four terraced bands. Only with the
// sun (or moon) low, its light crossing the clouds sideways: higher up the bands do not show, and the
// softened edge flattened the bright domes.
uniform float cloud_light_soft = 1.0;   // 0: the crisp edge (the old banding)
// At 2 samples (Settings: Cloud shading; the 2nd and 4th segments' ends: the same reach, half the reads).
uniform int cloud_light_samples : hint_range(2, 4) = 4;
// With 2, each sample reads the edge softened over this much of its long segment, whatever the sun's
// height (crisp, the long segments drew hard bands of shade across the clouds' sides).
uniform float cloud_light_few_soft = 1.0;
// Under a broken or closed deck (main.gd sets these; 0: as before). deck_soft: the softened edge at any sun
// height there, as the crisp one cut its underside into flat patches of two or three greys (player report,
// 2026-12-19). gap_glow: thin cloud round the openings lit through by the sun behind it.
uniform float cloud_deck_soft = 0.0;
uniform float cloud_gap_glow = 0.0;
// From below, the far end of the layer fades out (it ended in a straight line over the horizon): 0 no, 1 wholly.
uniform float cloud_horizon_fade = 0.0;
// Where the deck ends is uneven: its edge lies up to about this much nearer or further, by bearing (0: even).
uniform float cloud_deck_gap = 0.0;
float bc_deck_reach(vec3 rd) {
	if (cloud_deck_gap <= 0.0 || cloud_deck() <= 0.0) return 1.0;
	vec2 at = sky_eye.xz + sky_cloud_offset + normalize(rd.xz + vec2(1e-5, 0.0)) * 12000.0;
	float n = texture(cloud_noise, vec3(at * 0.000035 + cloud_seed, 0.83)).r;
	return 1.0 + cloud_deck_gap * cloud_deck() * clamp((n - 0.5) * 3.0, -1.0, 1.0);
}
float bc_far_fade(vec3 ro, float seen) {
	return cloud_horizon_fade * smoothstep(0.0, 400.0, cloud_base - ro.y) * smoothstep(7000.0, 22000.0, seen);
}
// How much of the sun's or moon's disc the layer hides here (a: its opacity, faded): all of it under a deck,
// until the disc is past the deck's visible edge (cloud_disc_edge: metres out, from and to).
uniform float cloud_disc_cover = 0.0;
uniform vec2 cloud_disc_edge = vec2(6900.0, 11000.0);
float bc_disc_cover(vec3 ro, vec3 rd, float a) {
	if (ro.y >= cloud_base || rd.y <= 0.0) return a;
	float t = (cloud_base + cloud_thickness * 0.3 - ro.y) / max(rd.y, 1e-4) / mix(1.0, bc_deck_reach(rd), 0.5);
	float solid = clamp(a / max(1.0 - bc_far_fade(ro, t), 0.05), 0.0, 1.0);
	solid = mix(solid, smoothstep(0.08, 0.4, solid), cloud_deck());
	// (A ragged edge, as cloud has: a plain one cut the disc along a ruled line. And cubed: the disc is several
	// times brighter than white, so even a little of it shows.)
	vec2 at = sky_eye.xz + sky_cloud_offset + rd.xz * t;
	t *= 1.0 + (texture(cloud_noise, vec3(at * 0.00028, 0.29)).r - 0.5) * 0.5;
	float past = smoothstep(cloud_disc_edge.x, cloud_disc_edge.y, t);
	return mix(a, solid, cloud_disc_cover * (1.0 - past * past * past));
}
float cloud_sun_depth(vec3 p, vec3 to_sun, float time) {
	float od = 0.0;
	float soften = cloud_light_soft * max(1.0 - smoothstep(0.12, 0.4, to_sun.y), (bc_sun_on && bc_sun_y() > 0.0 ? cloud_deck_soft * cloud_deck() : 0.0));
	float prev = 0.0;
	float body;
	float cr;
	int stride = cloud_light_samples >= 4 ? 1 : 2;
	for (int i = stride - 1; i < 4; i += stride) {
		float fi = float(i + 1);
		float edge = cloud_thickness * (0.02 * fi * fi + 0.04 * fi) * 1.08;
		float at = mix(prev, edge, 0.5);
		float widen = stride > 1 ? max(soften, cloud_light_few_soft) * (edge - prev) / cloud_thickness
			: (i == 0 ? 0.0 : soften * (edge - prev) / cloud_thickness);
		od += cloud_density_w(p + to_sun * at, time, cloud_puff_shade && i == 0, cloud_puff_shade && i == 0, widen, body, cr) * (edge - prev);
		prev = edge;
	}
	return od * 0.009;
}

// Dual-lobe Henyey-Greenstein, times 4 pi (1 = isotropic), with both lobes scaled by k
// (the multiple-scattering octaves see a flatter phase).
float cloud_hg(float c, float g) {
	float g2 = g * g;
	return (1.0 - g2) / pow(max(1.0 + g2 - 2.0 * g * c, 1e-4), 1.5);
}
float cloud_phase(float c, float k) {
	float dual = mix(cloud_hg(c, cloud_back_g * k), cloud_hg(c, cloud_forward_g * k), cloud_forward_mix);
	return cloud_phase_floor + cloud_silver * dual;
}

// The light the clouds are lit by: the sun while it is up, else the moon.
// The low sun (cloud_glow): the clouds are far above the haze that dims the sun on the ground,
// so they stay lit as it sets, redder the lower it is, and for a few minutes after sunset at their
// height (the earth's shadow climbing them is in cloud_earth_shadow). With cloud_glow 0, the
// light faded out over the last 14 degrees and the sunset clouds were a dull grey-mauve.
vec3 cloud_sun_key(vec3 dir) {
	float old_k = clamp(dir.y * 4.0, 0.0, 1.0);
	vec3 old = bc_sun_color * bc_sun_energy * old_k;
	if (cloud_glow <= 0.0) return old;
	float y = dir.y;
	vec3 red = mix(cloud_glow_red, vec3(1.0), smoothstep(-0.03, 0.22, y));
	float e = max(bc_sun_energy, cloud_glow_energy * bc_weather_sun) * smoothstep(-0.03, -0.02, y) * mix(0.7, 1.0, smoothstep(-0.03, 0.12, y));
	// Under a dark rain or storm deck the low sun's colour is muted (cloudy skies keep it).
	return mix(old, bc_sun_color * red * e, cloud_glow * (1.0 - smoothstep(0.2, 0.55, sky_cloud_shape.z)));
}
// The earth's shadow: at height y the sun sets about sqrt(2 y / R) radians later than on the sea.
float cloud_earth_shadow(float y, float sun_y) {
	float cut = -sqrt(2.0 * max(y + 60.0, 0.0) / 6.371e6);
	return mix(1.0, smoothstep(cut - 0.004, cut + 0.006, sun_y), cloud_glow);
}
void cloud_key_light(out vec3 dir, out vec3 col, out bool is_moon) {
	dir = bc_sun_on ? bc_sun_dir : vec3(0.0, 1.0, 0.0);
	if (bc_sun_ahead != 0.0 && bc_sun_on) {
		float y = bc_sun_y();
		dir = vec3(normalize(dir.xz + vec2(1e-5)) * sqrt(max(1.0 - y * y, 0.0)), y).xzy;
	}
	col = bc_sun_on ? cloud_sun_key(dir) : vec3(0.0);
	is_moon = false;
	if (col == vec3(0.0) && bc_moon_on) {
		dir = bc_moon_dir;
		col = bc_moon_color * bc_moon_energy * cloud_moon_light * clamp(dir.y * 4.0, 0.0, 1.0);
		is_moon = true;
	}
}

// The low sun on the thin high sheets (cirrus, cloudlets), by where in the sky they are (bc_sun_sweep: main.gd
// sets it; 0: one colour for the whole sky, as it was). Toward the sun they burn gold, overhead they are
// rose, away from it they cool to a dim mauve; and as the sun goes down the light leaves them from the far
// side of the sky first, the last of it over the sunset (at dawn the other way round).
uniform float bc_sun_sweep = 0.0;
uniform vec3 bc_sweep_gold = vec3(1.0, 0.23, 0.0);
uniform vec3 bc_sweep_ember = vec3(0.85, 0.13, 0.0);   // (the gold once the sun is under the horizon)
uniform vec3 bc_sweep_rose = vec3(0.70, 0.07, 0.08);
uniform vec3 bc_sweep_far = vec3(0.31, 0.07, 0.12);
uniform vec3 bc_sweep_shade = vec3(0.96, 0.94, 1.75);   // out of the sun: blue-grey, of the sky's brightness there
uniform float bc_sweep_spread = 3.0;   // how much longer the sun is up toward it than overhead (degrees)
// How far the sky's light is the low sun's (0 by day and deep night, 1 at sunrise and sunset).
float bc_sweep_on() {
	if (bc_sun_sweep <= 0.0) return 0.0;
	float se = degrees(asin(bc_sun_y()));
	return bc_sun_sweep * (1.0 - smoothstep(5.0, 14.0, se)) * smoothstep(-11.0, -7.0, se);
}
// How deep in the Earth's shadow this direction is: the blue-grey band bc_twilight_sky draws, a little taller
// for what is in it (its edge is soft).
float bc_shadow_band(vec3 dir) {
	float sl = length(bc_sun_dir.xz), dl = length(dir.xz);
	if (sl < 1e-4 || dl < 1e-4) return 0.0;
	float se = degrees(asin(bc_sun_y()));
	float away = smoothstep(-0.2, 0.85, -dot(bc_sun_dir.xz / sl, dir.xz / dl)) * smoothstep(0.0, 0.5, dl);
	float edge = 1.5 + max(-se, 0.0) * 0.9;
	float el = degrees(asin(clamp(dir.y, -1.0, 1.0)));
	return (1.0 - smoothstep(edge - 0.5, edge + 3.0, el)) * (1.0 - smoothstep(0.5, 4.0, se)) * smoothstep(-9.0, -5.5, se) * away;
}
// The sunlight on a sheet at this height seen in this direction (rgb), and how much of it is gone (a).
vec4 bc_sweep_key(vec3 dir, float height) {
	float se = degrees(asin(bc_sun_y()));
	float c = dot(dir, normalize(vec3(bc_sun_dir.x, 1e-4, bc_sun_dir.z)));   // 1 toward the sun, 0 overhead, -1 away
	float dip = degrees(sqrt(2.0 * height / 6.371e6));
	float lit = smoothstep(-dip - 2.4, -dip + 1.8, se + c * bc_sweep_spread) * (1.0 - bc_shadow_band(dir));
	float high = clamp(se * 0.05, -0.1, 0.4);   // (the gold reaches further round with the sun higher)
	vec3 tint = mix(bc_sweep_rose, mix(bc_sweep_ember, bc_sweep_gold, smoothstep(-3.0, 3.0, se)), smoothstep(0.45, 0.97, c + high));
	tint = mix(tint, bc_sweep_far, 1.0 - smoothstep(-0.85, 0.2, c + high));
	return vec4(tint * lit, 1.0 - lit);
}
// The sky's own colour behind them with the twilight in it (the colour the clouds are handed is the plain
// gradient's: in the Earth's shadow it was still the sunset's pink), and what is out of the sun in cool blue-grey.
vec3 bc_sweep_sky(vec3 sky_col, vec3 dir, float gone) {
	vec3 plain = mix(night_horizon, day_horizon, daylight);
	vec3 warm = mix(plain, golden_horizon, golden * daylight);
	vec3 zen = mix(mix(night_zenith, day_zenith, daylight), golden_zenith, golden * daylight * 0.8);
	float h = pow(clamp(1.0 - abs(dir.y), 0.0, 1.0), 3.0);
	vec3 flat_sky = mix(zen, warm, h);
	vec3 c = max(sky_col - flat_sky + bc_twilight_sky(flat_sky, zen, plain, warm, h, dir), vec3(0.0));
	return mix(c, dot(c, vec3(0.2126, 0.7152, 0.0722)) * bc_sweep_shade, gone * 0.75);
}
// The low clouds (cumulus) with the sun low (cloud_low_warm: main.gd sets it; 0: as they were). They hang in the
// haze a kilometre or so up: the light that reaches them has crossed more air than the cloudlets', so it is
// redder, and it leaves them minutes earlier. Toward the sun they are seen from their shaded side, but the
// burning sky behind and under them fills it with gold, then ember; once the sun is gone only a dull glow from the
// horizon is left on them, and they stand dark against cloudlets that are still lit. Away from it they get none.
uniform float cloud_low_warm = 0.0;
uniform vec3 cloud_low_gold = vec3(0.60, 0.19, 0.03);
uniform vec3 cloud_low_ember = vec3(0.50, 0.11, 0.03);
uniform vec3 cloud_low_dusk = vec3(0.16, 0.05, 0.05);
// rgb: that fill in this direction; a: how far the low sun's look is on (less under a closed deck, which has its own).
vec4 bc_low_fill(vec3 dir) {
	if (cloud_low_warm <= 0.0) return vec4(0.0);
	float on = cloud_low_warm * bc_sweep_on() * (1.0 - 0.75 * cloud_deck()) * (1.0 - sky_cloud_shape.z) * bc_weather_sun;
	if (on <= 0.0) return vec4(0.0);
	float se = degrees(asin(bc_sun_y()));
	float c = dot(dir, normalize(vec3(bc_sun_dir.x, 1e-4, bc_sun_dir.z)));
	float toward = smoothstep(0.1, 0.98, c);
	vec3 col = mix(cloud_low_ember, cloud_low_gold, smoothstep(0.0, 5.0, se));
	col = mix(cloud_low_dusk * smoothstep(-7.0, -2.5, se), col, smoothstep(-2.6, -0.2, se));
	return vec4(col * toward * toward, on);
}

// t_limit: how far the ray may go (the scene's depth behind the clouds, for the overlay that
// draws them over the terrain; the sky passes a huge value).
// key_vis: how much of the key light (sun or moon) reaches the air in front of the scene here
// (the overlay's screen-space test: 0 where a mountain hides the sun). The sky's own call passes 1.
vec4 cloud_layer_march(vec3 ro, vec3 rd, vec3 sky_col, float time, float t_limit, float key_vis) {
	// Level rays are marched too: the game skipped |rd.y| < 0.004, a gap that cut a line through
	// the clouds at the horizon when seen from cloud height.
	// Where the ray is in the flat layer (level rays: rd.y nudged off zero).
	float b = rd.y >= 0.0 ? max(rd.y, 1e-5) : min(rd.y, -1e-5);
	// Over the towers' reach the layer is only marched where the ray passes a shower cell.
	float top_y = cloud_top_max();
	float top_low = top_y - cloud_thickness * (cloud_span_max() - cloud_span_towers());
	vec2 high = vec2(1.0e9, -1.0e9);
	if (top_low < top_y) {
		vec2 c0 = bc_cell_span(ro, rd, bc_cell_a);
		vec2 c1 = bc_cell_span(ro, rd, bc_cell_b);
		vec2 c2 = bc_cell_span(ro, rd, bc_cell_c);
		vec2 c3 = bc_cell_span(ro, rd, bc_cell_d);
		if (c0.y > max(c0.x, 0.0)) high = vec2(min(high.x, c0.x), max(high.y, c0.y));
		if (c1.y > max(c1.x, 0.0)) high = vec2(min(high.x, c1.x), max(high.y, c1.y));
		if (c2.y > max(c2.x, 0.0)) high = vec2(min(high.x, c2.x), max(high.y, c2.y));
		if (c3.y > max(c3.x, 0.0)) high = vec2(min(high.x, c3.x), max(high.y, c3.y));
	}
	float t_base = (cloud_base - ro.y) / b;
	float t_top = (top_y - ro.y) / b;
	float t0;
	float t1;
	if (ro.y < cloud_base) {
		// Below: in through the base, out through the top (rays heading down never meet it).
		if (t_base <= 0.0 || t_base > 30000.0) return vec4(0.0);
		t0 = t_base;
		t1 = t_top;
	} else if (ro.y <= top_y) {
		// Inside: out through the base (heading down) or the top.
		t0 = 0.0;
		t1 = b > 0.0 ? t_top : t_base;
	} else {
		// Above: in through the top, out through the base (rays heading up never meet it).
		if (t_top <= 0.0) return vec4(0.0);
		t0 = t_top;
		t1 = t_base;
	}
	if (top_low < top_y) {
		// Where the ray is over the towers' reach, only from the first cell's rim to the last's.
		float t_low = (top_low - ro.y) / b;
		if (b > 0.0) t1 = min(t1, max(ro.y < top_low ? t_low : 0.0, high.y));
		else if (ro.y > top_low) t0 = max(t0, min(t_low, max(high.x, 0.0)));
		if (t1 <= t0) return vec4(0.0);
	}
	// The game stopped 9 km past the layer's near side. From below that only trims hazy clouds at
	// the horizon (and saves time), but from cloud height or above it cut a straight edge through
	// the clouds seen across the layer: there the march goes out to max_d.
	float max_d = 30000.0;
	bool near_level = ro.y >= cloud_base - cloud_level_under;
	float reach = near_level ? max_d : t0 + 9000.0;
	t1 = min(min(t1, reach), t_limit);
	if (t0 >= t1) return vec4(0.0);
	int steps = cloud_steps;
	// The step: the ordinary layer's crossing over the step count (not the towers' taller one: that
	// made every step coarser, and the edges of all clouds flickered more as they drifted).
	float dt = min(t1 - t0, cloud_thickness / abs(b)) / float(steps);
	float layer_top = cloud_base + cloud_thickness * (1.0 + cloud_base_broad);
	// Clear-air steps: the even step dt, but on the long, nearly level rays from inside or above the
	// layer (up to 30 km) never longer than grow_k of the distance, with dt_min near the camera.
	// Even steps there were a kilometre apart from the first metre on, which aliased the clouds
	// along the horizon into stretched, flickering streaks. From below dt is always the shorter.
	float grow_k = 4.2 / float(steps);
	float dt_min = cloud_thickness * 2.5 / float(steps);
	// A whole step of dither, so the clear-air samples are not on world-fixed heights. It is
	// pinned to the clouds (where the ray is 1 km out or enters the layer, if further, in
	// wind-carried cloud space, on a grid about a pixel wide at that distance, in whole octaves),
	// so it drifts with them instead of the clouds sliding under a still pattern. (Pinned at the
	// entry alone, every ray from inside the layer started at the camera: one dither for the whole
	// screen, re-rolled as the wind moved.)
	float t_ref = max(t0, 1000.0);
	// In 3D: on the map alone (x, z), every pixel in a screen column of a level view shared one
	// offset, which drew vertical streaks and smears.
	vec3 cloud_at = ro + rd * t_ref + vec3(sky_cloud_offset.x, 0.0, sky_cloud_offset.y);
	float cell = exp2(round(log2(t_ref * cloud_dither_cell)));
	float jitter = mix(0.5, cloud_hash3(floor(cloud_at / cell)), cloud_jitter);
	bool level = cloud_level_step > 0.0 && near_level;
	float dt_first = min(max(t0 * grow_k, dt_min), dt);
	if (level) dt_first = min(dt_first, max(cloud_level_step * sqrt(t0), dt_min));
	float t = t0 + dt_first * jitter;
	// From inside or above, the march goes out to max_d: the clouds there fade out before it ends.
	float far_from = near_level ? max_d * 0.6 : 1.0e9;
	// The key light: the sun, or the moon once the sun is down (to_sun / sun_col then are the moon's).
	vec3 to_sun;
	vec3 sun_col;
	bool moon_key;
	cloud_key_light(to_sun, sun_col, moon_key);
	sun_col *= key_vis;
	bool sun_lit = sun_col != vec3(0.0);
	float cos_sun = dot(rd, to_sun);
	// The corona: a narrow forward lobe that lights thin cloud right around the light, warm near it
	// and cool silver further out (only thin cloud passes it: exp(-od) below).
	float corona = cloud_hg(cos_sun, 0.93) * (moon_key ? cloud_corona : cloud_corona_sun) * 0.05;
	// The wider silver lining on thin edges (cloud_silver_edge).
	float silver_lobe = cloud_hg(cos_sun, 0.8) * 0.1 * cloud_silver_edge;
	float gap_glow = moon_key ? 0.0 : cloud_gap_glow * cloud_deck() * (0.55 + 0.45 * smoothstep(-0.2, 0.9, cos_sun));
	vec3 corona_tint = mix(vec3(1.0, 0.86, 0.74), vec3(0.78, 0.88, 1.05), smoothstep(0.9996, 0.996, cos_sun));
	// Phases of the three scattering octaves (fixed along the ray).
	float ph0 = cloud_phase(cos_sun, 1.0);
	float ph1 = cloud_phase(cos_sun, 0.5);
	float ph2 = cloud_phase(cos_sun, 0.25);
	if (moon_key && cloud_night_silver > 0.0) {
		float iso = cloud_phase(0.0, 0.25);
		ph0 = mix(ph0, iso, cloud_night_silver);
		ph1 = mix(ph1, iso, cloud_night_silver);
		ph2 = mix(ph2, iso, cloud_night_silver);
		silver_lobe *= 1.0 - cloud_night_silver;
	}
	float ms_b = cloud_multi_scatter;
	float ms_norm = 1.0 / (1.0 + ms_b + ms_b * ms_b);
	// The powder darkening (dark rims facing the sun) fades out toward the silver lining.
	float powder_fade = smoothstep(0.2, 0.9, cos_sun);
	float low_sun = moon_key ? 0.0 : (1.0 - smoothstep(0.06, 0.35, to_sun.y));
	float catch_sun = 1.0;
	vec4 low_fill = bc_low_fill(rd);
	if (!moon_key) sun_col *= mix(vec3(1.0), vec3(1.0, 0.78, 0.58), low_fill.a * (1.0 - smoothstep(0.0, 0.1, to_sun.y)));
	// Overcast light is grey, not sky blue.
	vec3 sky_grey = vec3(dot(sky_col, vec3(0.3, 0.45, 0.25)));
	vec3 amb_sky = mix(sky_col, sky_grey * vec3(0.95, 0.97, 1.0), sky_cloud_shape.z);
	vec3 ambient_top = amb_sky * 1.1 + vec3(0.06);
	vec3 ambient_bottom = amb_sky * mix(0.42, 0.3, sky_cloud_shape.z) * cloud_under_light * mix(vec3(1.0), vec3(0.8, 0.9, 1.1), cloud_under_cool * (1.0 - sky_cloud_shape.z));
	// From below, the creases are seen edge-on on the clouds' sides, where their full shade looked
	// like dark blotches: it is lighter there, full from the cloud tops' height up.
	float crease_view = mix(0.35, 1.0, smoothstep(cloud_base - 400.0, cloud_base + cloud_thickness * 0.6, ro.y));
	float trans = 1.0;
	vec3 light = vec3(0.0);
	float depth_sum = 0.0;   // opacity-weighted distance of what the ray sees, for the haze
	// Inside a cloud the steps are shorter (cloud_inside_step of a step), so more are allowed (and
	// the growing steps of a long level ray need about 1.4 times the count).
	// (and the tower zone above the layer, in its longer strides).
	int max_steps = int(float(steps) * (2.0 + (cloud_span_max() - 1.0) * 0.6));
	float dt_prev = dt_first * jitter;
	// (From the clouds' height the steps are shorter, and the way to the horizon takes more of them.)
	if (level) max_steps = max(max_steps, 320);
	int max_finds = level ? 16 : 6;
	bool inside = false;
	int finds = 0;
	float body;
	float prev_body = -1.0;
	float crease;
	vec3 last_lit = vec3(-1.0);
	float d_h = 0.0;   // the sample's height in the layer and its weather's darkening (cloud_density_hz)
	float d_z = 0.0;
	for (int i = 0; i < max_steps; i++) {
		if (t > t1) break;
		vec3 p = ro + rd * t;
		float d = cloud_density_hz(p, time, true, true, 0.0, body, crease, d_h, d_z);
		// Entering a cloud body from clear air: its surface lies somewhere in the last step.
		// Halve that step four times on the smooth body (no puff detail, which would make
		// neighbouring pixels land on different bumps), then take the first sample a fifth
		// of an inside step past the surface (cloud_entry_depth). Every pixel then samples the
		// same depths under the cloud's own surface, whatever the dither or the wind.
		// A thin edge (a wisp, a grazing ray) can fit between two clear-air samples: hit by some
		// pixels' dither and missed by their neighbours, it drew speckled, pixelated edges. Both
		// samples just outside the smooth body: look between them too.
		if (body <= 0.0 && !inside && max(body, prev_body) > -cloud_probe_band && (cloud_probes > 1 ? prev_body <= 0.0 : min(body, prev_body) > -cloud_probe_band) && dt_prev > 4.0) {
			float bm;
			float cm;
			float part = dt_prev / float(cloud_probes + 1);
			for (int k = cloud_probes; k >= 1; k--) {
				cloud_density_at(ro + rd * (t - float(k) * part), time, false, true, bm, cm);
				if (bm > 0.0) {
					t -= float(k) * part;
					dt_prev = part;
					p = ro + rd * t;
					d = cloud_density_hz(p, time, true, true, 0.0, body, crease, d_h, d_z);
					break;
				}
			}
		}
		if (body > 0.0 && !inside && finds < max_finds && dt_prev > 4.0) {
			finds++;
			float lo = t - dt_prev;
			float hi = t;
			float bk;
			float bc;
			// At least four halvings, then on to within cloud_find_precision.
			float find_to = level ? max(cloud_find_precision, t * cloud_find_far) : cloud_find_precision;
			for (int k = 0; k < 12; k++) {
				if (k >= 4 && hi - lo < find_to) break;
				float mid = 0.5 * (lo + hi);
				cloud_density_at(ro + rd * mid, time, false, true, bk, bc);
				if (bk > 0.0) hi = mid; else lo = mid;
			}
			t = hi + cloud_entry_depth * cloud_inside_step * min(max(hi * grow_k, dt_min), dt);
			p = ro + rd * t;
			// With the sun low, whole clouds catch more or less of it (behind others further toward
			// the sun, beyond what the march toward it reaches): one broad read where the ray meets each.
			if (low_sun > 0.0 && cloud_sun_catch > 0.0) {
				float pn = texture(cloud_noise, vec3((p.xz + sky_cloud_offset) * 0.00011 + cloud_seed * 0.3, 0.57)).r;
				catch_sun = 1.0 - cloud_sun_catch * low_sun * (1.0 - smoothstep(0.3, 0.6, pn));
			}
			d = cloud_density_hz(p, time, true, true, 0.0, body, crease, d_h, d_z);
		}
		// Inside the body (also in its eroded gaps) the steps stay short and even.
		inside = body > 0.0;
		float step_len = min(max(t * grow_k, dt_min), dt);
		if (level) step_len = min(step_len, max(cloud_level_step * sqrt(t), dt_min));
		// (No longer steps in clear air near a cloud, however short of one its shape is there: they jumped over
		// thin edges and flat bases, in blocks of pixels.)
		if (inside) step_len *= cloud_inside_step;
		else if (level) step_len = body <= -3.0 ? max(step_len * 2.0, -3.0 - body) : max(step_len, body <= -2.0 ? (-2.0 - body) * 10000.0 : 0.0);
		else if (p.y > layer_top) step_len = max(step_len, min(step_len * cloud_tower_stride * (body <= -1.0 ? cloud_tower_empty : 1.0), cloud_tower_max_step));
		if (d > 0.001) {
			float h = d_h;
			vec3 sun_term = vec3(0.0);
			if (sun_lit) {
				float earth = moon_key ? 1.0 : cloud_earth_shadow(p.y, to_sun.y);
				// Stronger self-shadowing on the tops (the domes shade each other's creases); the
				// lower part keeps about the light it had under the old, less dense tops.
				float od = cloud_sun_depth(p, to_sun, time) * mix(1.0, cloud_shadow, smoothstep(0.3, 0.65, h));
				// Multiple scattering (Wrenninge): each octave sees thinner cloud and a flatter phase.
				float ms = exp(-od) * ph0 + ms_b * exp(-od * 0.5) * ph1 + ms_b * ms_b * exp(-od * 0.25) * ph2;
				float powder = mix(mix(0.6, 1.0, 1.0 - exp(-d * 2.0)), 1.0, powder_fade);
				float skin = silver_lobe > 0.0 ? silver_lobe * (1.0 - smoothstep(0.0, 0.12, body)) : 0.0;
				// Light filtering through the thin margins with the sun low (softly, through far more cloud
				// than the direct light gets through), so lit edges ease into the darker interiors.
				float glow_edge = cloud_edge_glow * low_sun * exp(-od * 0.15) * ph1 * (1.0 - smoothstep(0.0, 0.25, body));
				sun_term = sun_col * earth * catch_sun * (ms * ms_norm * powder + exp(-od) * (corona * corona_tint + skin) + glow_edge);
				if (gap_glow > 0.0) sun_term += sun_col * earth * gap_glow * exp(-od * 0.5) * (1.0 - smoothstep(0.0, 0.16, body));
			}
			vec3 amb = mix(ambient_bottom, ambient_top, h);
			// Deep inside a cloud the sky is hidden: the light there has been scattered by the cloud
			// itself, grey-white rather than sky blue (inside a cloud the view was a blue wash).
			// (A cool grey: a neutral one read as khaki-beige against the blue sky, on the broad shaded
			// bases overhead.)
			amb = mix(amb, vec3(dot(amb, vec3(0.3, 0.45, 0.25))) * cloud_inner_tint, cloud_inner_grey * smoothstep(0.03, 0.25, body));
			// The creases between the domes: their neighbours hide most of the sky and some of the
			// sun, and what light gets in is a cool slate blue; the domes stay bright.
			// The sun low: thick cores take a cool slate light (the warm sky light does not reach in).
			if (low_sun > 0.0) amb = mix(amb, vec3(dot(amb, vec3(0.3, 0.45, 0.25))) * vec3(0.7, 0.72, 0.95), low_sun * cloud_sunset_cool * smoothstep(0.03, 0.2, body));
			float cv = (1.0 - crease) * cloud_crevice * crease_view;
			amb = mix(amb, vec3(dot(amb, vec3(0.3, 0.45, 0.25))) * cloud_crevice_tint * 0.6, cv);
			sun_term *= 1.0 - cv * 0.4;
			// The glow from the low sun's side: strongest on the bases and thin margins, weaker in the thick hearts.
			if (low_fill.a > 0.0) amb += low_fill.rgb * low_fill.a * mix(1.0, 0.6, h) * mix(1.0, 0.55, smoothstep(0.0, 0.25, body)) * (1.0 - cv * 0.5) * mix(1.0, catch_sun, 0.6);
			vec3 lit = sun_term + amb;
			lit *= mix(1.0, 0.42, d_z);
			if (bc_flash_a.w > 0.0) lit += bc_flash_light(p, bc_flash_a);
			if (bc_flash_b.w > 0.0) lit += bc_flash_light(p, bc_flash_b);
			last_lit = lit;
			// Past the soft edge the body is denser: a few hundred metres of cloud let the land and the
			// horizon show through (the soft edges and wisps keep their old, see-through density).
			// Solid cores only near you (where they hide the land and horizon behind a cloud): far off
			// the extra contrast between the march's long, dithered steps showed as grain.
			float absorb = d * step_len * 0.009 * mix(1.0, cloud_solidity, smoothstep(0.02, 0.2, body) * (1.0 - smoothstep(6000.0, 16000.0, t)));
			// Before the march's end the clouds melt into the sky colour, but stay as opaque as they
			// are: fading them out let the sea below the horizon show through, and the sky above
			// it, so a straight line ran along the horizon through the cloud.
			lit = mix(lit, sky_col, smoothstep(far_from, far_from + max_d * 0.4, t));
			float a = 1.0 - exp(-absorb);
			light += trans * a * lit;
			depth_sum += trans * a * t;
			trans *= 1.0 - a;
			// Opaque from here: the last 2% must not let the scene through either (the sun's glint on
			// the sea is far brighter than white and showed through solid cloud).
			if (trans < 0.02) {
				trans = 0.0;
				break;
			}
		}
		prev_body = body;
		t += step_len;
		dt_prev = step_len;
	}
	// The ray ends on land or a mountain inside a cloud (the overlay's): the cloud wraps around it
	// there, on every side. The march only sees the part in front, often a thin slice, and the
	// mountain's outline showed through cloud that looked solid all around it.
	if (t_limit < 1.0e8 && trans > 0.0 && t_limit <= t1 + 1.0) {
		vec3 pe = ro + rd * t_limit;
		float be;
		float ce;
		cloud_density_at(pe, time, false, false, be, ce);
		if (be > 0.0) {
			float he = clamp((pe.y - cloud_base - cloud_city_rise(pe.xz)) / cloud_thickness - (cloud_base_broad > 0.0 ? cloud_base_lift(pe) : 0.0), 0.0, 1.0);
			vec3 lit_e = last_lit.x >= 0.0 ? last_lit : mix(ambient_bottom, ambient_top, he) * mix(1.0, 0.42, sky_cloud_shape.z);
			float wrap = 1.0 - exp(-be * cloud_wrap);
			light += trans * wrap * lit_e;
			depth_sum += trans * wrap * t_limit;
			trans *= 1.0 - wrap;
		}
	}
	float alpha = 1.0 - trans;
	// Distant cloud melts into the sky's own haze toward the horizon: by how far the cloud the ray
	// sees is (the game used where the ray enters the layer, 0 from inside it: no haze at all).
	float seen = alpha > 0.0001 ? depth_sum / alpha : t0;
	float haze = smoothstep(4000.0, max_d, seen);
	vec3 col = alpha > 0.0001 ? light / alpha : sky_col;
	col = mix(col, sky_col, haze * cloud_haze);
	// Looking down, thin cloud covers the scene a little more: the sun's glint on the sea is far
	// brighter than white, and through a thin fringe it shone at full strength.
	float cover_k = mix(1.0, 1.8, smoothstep(0.0, -0.15, rd.y));
	alpha = 1.0 - pow(1.0 - alpha, cover_k);
	// Low cloud in the Earth's shadow, away from a sun that has set: flat and blue-grey, as the sky it lies in.
	if (bc_sun_sweep > 0.0 && alpha > 0.0001 && ro.y < cloud_base) {
		float band = bc_sweep_on() * bc_shadow_band(rd);
		if (band > 0.0) col = mix(col, bc_sweep_sky(sky_col, rd, 1.0) * 0.92, band * 0.75);
	}
	// Seen from below, the layer's far end thins out into the sky. (Last: the colour above is divided by alpha.
	// Eased in below the bases: near and above them the far clouds lie along the horizon itself.)
	if (cloud_horizon_fade > 0.0) alpha *= 1.0 - bc_far_fade(ro, seen / bc_deck_reach(rd));
	// The haze tints distant cloud toward the sky's colour but leaves it as opaque as it is: the
	// stars, the moon and the sun behind it stay covered (sky_col has none of them).
	return vec4(col, alpha);
}

// High cirrus, seen from below: colour and opacity, 0 where there is none.
// The 22 degree halo: the ice of a thin high sheet bends the sun's (or a bright moon's) light into a
// ring 22 degrees out, a faint warm inner edge fading out white beyond it. A soft, wide glow rather
// than a drawn line (a real one is a degree or two across and blurs outward), and only where the
// cirrus is a smooth, even veil: separate wisps and streaks do not show one.
uniform float cirrus_halo = 2.5;
uniform float cirrus_halo_moon = 2.0;   // the moon's, of the sun's
uniform float cirrus_halo_width = 1.0;
vec3 cirrus_halo_ring(float c) {
	float ang = degrees(acos(clamp(c, -1.0, 1.0)));
	float d = ang - 22.0;
	float w = cirrus_halo_width * cirrus_halo_width;
	float ring = d < 0.0 ? exp(-d * d / (1.2 * w)) : exp(-d * d / (24.0 * w));
	return mix(vec3(1.0, 0.84, 0.72), vec3(0.97, 0.98, 1.02), smoothstep(-1.5, 4.0, d)) * ring;
}
vec4 cirrus_layer(vec3 ro, vec3 rd, vec3 sky_col, float time) {
	if (cloud_cirrus <= 0.0 || rd.y < 0.03 || ro.y >= cirrus_height) return vec4(0.0);
	// Some days have none, some a sky full; rain and snow clear them (the deck hides them anyway).
	float day = bc_cirrus_day;   // (main.gd: the day's amount, 0..1)
	float amount = cloud_cirrus * day * (1.0 - sky_cloud_shape.z);
	if (amount <= 0.0) return vec4(0.0);
	float t = (cirrus_height - ro.y) / rd.y;
	// High wind: faster than the cumulus, and the streaks lie along a heading that changes by day.
	vec2 p = ro.xz + rd.xz * t + sky_cloud_offset * 1.8 + cloud_seed * 1500.0;
	float heading = bc_cirrus_heading * 6.2832;
	vec2 along = vec2(cos(heading), sin(heading));
	vec2 a = vec2(dot(p, along), dot(p, vec2(-along.y, along.x))) * cirrus_scale;
	// The streaks bend: a slow sideways wander along them, so they curve and hook instead of
	// lying in straight parallel strokes.
	a.y += (texture(cloud_noise, vec3(a.x * 0.1, a.y * 0.15, 0.91)).r - 0.5) * cirrus_bend;
	a.y += (texture(cloud_noise, vec3(a.x * 0.55 + 0.2, a.y * 0.5, 0.35)).r - 0.5) * cirrus_curl
		+ (texture(cloud_noise, vec3(a.x * 1.7, a.y * 1.4 + 0.4, 0.72)).r - 0.5) * cirrus_curl * 0.2;
	// How wide a pixel is up there (wider toward the horizon): fine detail gives way as it shrinks
	// below a pixel, so the distant sheet stays smooth instead of crawling.
	float foot = t * cloud_pixel_angle / max(rd.y, 0.05);
	// (The noise texture has no mipmaps: each octave fades to its mean once its finest features,
	// a few texels, are under a pixel.)
	float texels = foot * cirrus_scale * cirrus_stretch * 64.0;
	float broad = texture(cloud_noise, vec3(a * 0.3, 0.83)).r;
	// (Each faded octave is read only where it still shows: the same result, fewer reads far off.)
	float k_streak = 1.0 - smoothstep(1.5, 4.0, texels);
	float k_strand = 1.0 - smoothstep(1.5, 4.0, texels * 3.1);
	float streak = k_streak > 0.0 ? mix(0.5, texture(cloud_noise, vec3(a.x, a.y * cirrus_stretch, 0.19)).r, k_streak) : 0.5;
	float strand = k_strand > 0.0 ? mix(0.5, texture(cloud_noise, vec3(a.x * 3.1, a.y * cirrus_stretch * 3.1, 0.53)).r, k_strand) : 0.5;
	float n = broad * 0.5 + streak * 0.35 + strand * 0.15;
	float thr = 0.6 - amount * 0.12;
	// How much of an even veil is here (the broad sheet alone, without its streaks): the halo's share.
	float veil = smoothstep(thr - 0.04, thr + 0.18, broad) * min(amount, 1.0);
	// The streak's edge: wavers by a lumpy noise drawn out only a little along the wind (frayed,
	// not combed), and ramps in over a wider band, so the wisps feather out into the stars.
	float k_fray = 1.0 - smoothstep(1.5, 4.0, texels * 0.5);
	float fray = k_fray > 0.0 ? mix(0.5, texture(cloud_noise, vec3(a.x * 0.9, a.y * 2.2, 0.61)).r, k_fray) : 0.5;
	thr += (fray - 0.5) * 0.16 * cirrus_edge_soft;
	// Each streak swells and thins along its own length, so its ends fade out into the blue (an
	// unbroken veil, the sky full of it, has no ends).
	float tap = smoothstep(0.34, 0.6, texture(cloud_noise, vec3(a.x * 1.35 + 0.6, a.y * 2.6 + 0.1, 0.27)).r * 0.65
		+ texture(cloud_noise, vec3(a.x * 0.6, a.y * 1.1 + 0.3, 0.49)).r * 0.35);
	tap = mix(1.0, tap, cirrus_taper * (1.0 - 0.45 * smoothstep(0.9, 1.0, day)));
	// Far off (toward the horizon) the wisps' edges and gaps go soft: hard ones drew thin looped
	// threads and sharp little patches there (player report 2026-12-17).
	float base = foot * cirrus_scale * 64.0;   // noise texels a pixel spans, at a frequency of 1
	float dist = smoothstep(0.6, 3.0, texels);
	float dens = smoothstep(thr, thr + 0.2 + 0.16 * cirrus_edge_soft + dist * 0.25, n + (tap - 0.6) * 0.1) * tap;
	// Gaps: a lumpy noise, hardly drawn out, breaks the long ribbons into feathery tufts with blue
	// between (more so the fuller the sky: a full day's sheet read as smeared brushstrokes, player
	// report 2026-12-17).
	float k_gap = 1.0 - smoothstep(1.5, 4.0, base * 6.0);
	float gap = texture(cloud_noise, vec3(a.x * 2.4 + 0.15, a.y * 3.2 + 0.45, 0.06)).r * 0.7
		+ (k_gap > 0.0 ? mix(0.5, texture(cloud_noise, vec3(a.x * 5.3, a.y * 6.0 + 0.2, 0.95)).r, k_gap) : 0.5) * 0.3;
	dens *= mix(1.0, smoothstep(0.4 - 0.12 * dist, 0.6 + 0.12 * dist, gap), mix(0.45, 0.95, smoothstep(0.4, 1.0, amount)));
	// Fibres: the puff noise drawn out into long strands along the wind, which comb the streaks.
	vec2 fq = vec2(a.x * 9.0, a.y * cirrus_stretch * 12.0);
	float ft = foot * cirrus_scale * cirrus_stretch * 12.0 * 64.0;
	if (dens > 0.0) {
		float fib = textureLod(cloud_detail, vec3(fq, 0.21), log2(max(ft, 1.0))).r;
		// (Softer with cirrus_edge_soft: strong fibres combed the edges into hard parallel teeth.)
		dens *= mix(1.0, smoothstep(0.15, 0.85, fib) * 1.4, 0.5 * (1.0 - 0.4 * cirrus_edge_soft) * (1.0 - smoothstep(2.0, 6.0, ft)));
	}
	// Ripples (cirrocumulus): tiny cloudlets, as if very far away, in a few patches of their own with
	// open sky between: a broad noise says which parts of the sky have any, a finer one gathers them
	// into ragged clusters there. Packed close in a cluster's middle, sparse, small and faint at its
	// edge. The puff texture tiles, so its coordinates swirl, and two octaves turned at an odd angle and
	// scale take turns to lead.
	float rip_where = smoothstep(0.5, 0.7, texture(cloud_noise, vec3(a * 0.45 + 0.37, 0.67)).r + amount * 0.04);
	if (rip_where > 0.0) {
		float k_rip = 1.0 - smoothstep(1.5, 4.0, base * 6.1);
		rip_where *= smoothstep(0.44, 0.7, texture(cloud_noise, vec3(a.x * 2.3 + 0.1, a.y * 2.9 + 0.6, 0.14)).r * 0.6
			+ (k_rip > 0.0 ? mix(0.5, texture(cloud_noise, vec3(a.x * 6.1, a.y * 6.1 + 0.3, 0.88)).r, k_rip) : 0.5) * 0.4);
	}
	if (rip_where > 0.0 && cirrus_ripple > 0.0) {
		vec2 rq = vec2(dot(p, along), dot(p, vec2(-along.y, along.x))) * cirrus_ripple_scale;
		float rt = foot * cirrus_ripple_scale * 1.5 * 64.0;
		vec2 swirl = vec2(texture(cloud_noise, vec3(rq * 0.09, 0.29)).r, texture(cloud_noise, vec3(rq * 0.09 + 0.5, 0.71)).r) - 0.5;
		vec2 curl = vec2(texture(cloud_noise, vec3(rq * 0.5, 0.21)).r, texture(cloud_noise, vec3(rq * 0.5 + 0.5, 0.91)).r) - 0.5;
		vec2 rw = rq + (swirl * 0.35 + curl * 0.16) * cirrus_ripple_warp;
		float w1 = textureLod(cloud_detail, vec3(rw.x * 1.5, rw.y * 1.15, 0.41 + time * bc_loop_rate(0.0004)), log2(max(rt, 1.0)) + 0.8).r;
		vec2 r2 = mat2(vec2(0.79, 0.61), vec2(-0.61, 0.79)) * rw;
		float w2 = textureLod(cloud_detail, vec3(r2.x * 1.6, r2.y * 1.4, 0.83 - time * bc_loop_rate(0.0003)), log2(max(rt * 1.1, 1.0)) + 0.8).r;
		float lead = smoothstep(0.3, 0.7, texture(cloud_noise, vec3(rq * 0.12, 0.47)).r);
		float fine = textureLod(cloud_detail, vec3(rw * 5.3, 0.3), log2(max(rt * 3.5, 1.0))).r;
		float w = mix(w1 * 0.75 + w2 * 0.25, w1 * 0.25 + w2 * 0.75, lead) - (1.0 - fine) * 0.07;
		float fill = mix(0.62, 0.26, rip_where);
		// Cells under a pixel or two: an even, faint sheet.
		float cells = mix(0.25, smoothstep(fill - 0.06, fill + 0.55, w), 1.0 - smoothstep(1.0, 4.0, rt)) * mix(0.5, 1.0, rip_where) * smoothstep(0.0, 0.25, rip_where);
		dens = max(dens * (1.0 - rip_where * 0.6), cells * cirrus_ripple);
	}
	if (dens <= 0.0) return vec4(0.0);
	// The sheet thins toward the horizon (very long sight lines there alias) and into the haze.
	float alpha = clamp(dens * cirrus_opacity * min(amount, 1.0) * mix(1.0, 0.55, smoothstep(0.55, 1.0, amount)) * mix(1.0, 0.7, smoothstep(1.0, 5.0, texels)), 0.0, 1.0) * smoothstep(0.03, 0.12, rd.y);
	if (alpha <= 0.002) return vec4(0.0);
	// Light. Ice crystals scatter strongly forward, so cirrus near the sun or moon glows, but only
	// where it is thin: light that goes through a dense pocket is mostly spent on the way, so those
	// stay darker against the glow of the wisps around them (the moon's: a ring of lit cloudlets
	// with dark hearts). Up there the sun sets later: it still lights them warm and red for a
	// while after sunset.
	float sweep = bc_sweep_on();
	vec4 swept = sweep > 0.0 ? bc_sweep_key(rd, cirrus_height) : vec4(0.0);
	vec3 air = sweep > 0.0 ? mix(sky_col, bc_sweep_sky(sky_col, rd, swept.a), sweep) : sky_col;
	float thin = exp(-dens * cirrus_self_shade);
	float c_sun = 0.0;
	vec3 key = vec3(0.0);
	if (bc_sun_on) {
		float up = smoothstep(-0.08, 0.02, bc_sun_y());
		vec3 red = mix(vec3(1.0, 0.42, 0.3), vec3(1.0), smoothstep(-0.02, 0.12, bc_sun_y()));
		key = bc_sun_color * red * max(bc_sun_energy, 0.9 * bc_weather_sun) * up;
		c_sun = dot(rd, bc_sun_dir);
	}
	if (sweep > 0.0) key = mix(key, swept.rgb * 1.15 * bc_weather_sun, sweep);
	float glow_sun = cirrus_soft_cap(0.25 * cloud_hg(c_sun, 0.65) * thin, cirrus_glow_max);
	vec3 lit = key * ((0.5 - 0.15 * dens) + glow_sun);
	if (bc_halos && cirrus_halo > 0.0 && bc_sun_on) lit += key * cirrus_halo_ring(c_sun) * cirrus_halo * veil * thin;
	if (bc_moon_on && bc_moon_dir.y > -0.05) {
		vec3 mkey = bc_moon_color * bc_moon_energy * cloud_moon_light * clamp(bc_moon_dir.y * 4.0, 0.0, 1.0);
		// A tighter lobe than the sun's: a soft corona of lit wisps close around the moon.
		float glow_moon = cirrus_soft_cap(cirrus_moon_glow * cloud_hg(dot(rd, bc_moon_dir), cirrus_moon_g) * thin, cirrus_glow_max * 2.0);
		lit += mkey * ((cirrus_moon_base - 0.2 * dens) * cirrus_moon_glow / 0.35 + glow_moon);
		if (bc_halos && cirrus_halo > 0.0) lit += mkey * cirrus_halo_ring(dot(rd, bc_moon_dir)) * cirrus_halo * cirrus_halo_moon * veil * thin;
	}
	// The sky's own light on it: a dense pocket is a little darker than the sky around it.
	vec3 col = (lit * 0.85 + air * (0.9 - 0.25 * dens)) * cirrus_light;
	col = mix(col, air, smoothstep(20000.0, 90000.0, t) * 0.8);
	return bc_thin_night(vec4(col, alpha), rd);
}

// The mid-level sheet's cloudlets at q (layer coordinates, swirled): x, how much cloud (0..1, before
// the group's edge); y, how thick it is there (a smooth dome over each cloudlet, for its light).
// Three octaves of the puff texture, size says which leads (0: tiny far-looking wisps, 0.5: single
// puffs, 1: big clumps with smaller puffs on them), their rims frayed by two finer ones.
// ct: how many texels of the puff texture a pixel spans (detail gives way under a pixel).
vec2 alto_cells(vec2 q, float ct, float size, float fill, float time) {
	vec2 qs = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8)) * q * 1.8;
	float w1 = textureLod(cloud_detail, vec3(q, 0.17 + time * bc_loop_rate(0.0002)), log2(max(ct, 1.0)) + 0.5).r;
	float w2 = textureLod(cloud_detail, vec3(qs, 0.63), log2(max(ct * 1.8, 1.0)) + 0.6).r;
	float cell = mix(w2 * 0.8 + w1 * 0.2, w1 * 0.7 + w2 * 0.3, min(size * 2.0, 1.0));
	if (size > 0.5) {
		vec2 qb = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * q * 0.5 + vec2(0.13, 0.0);
		float w0 = textureLod(cloud_detail, vec3(qb, 0.83), log2(max(ct * 0.5, 1.0))).r;
		cell = mix(cell, w0 * 0.55 + w1 * 0.3 + w2 * 0.15, size * 2.0 - 1.0);
	}
	// The rims torn by finer puffs and by a wispy noise, the hearts left whole.
	float fine_on = 1.0 - smoothstep(2.0, 7.0, ct * 4.3);
	if (fine_on > 0.0) {
		float fine = textureLod(cloud_detail, vec3(q * 4.3 + 0.31, 0.39 - time * bc_loop_rate(0.0003)), log2(max(ct * 4.3, 1.0)) + 0.3).r * 0.65
			+ textureLod(cloud_detail, vec3(q * 9.1 + vec2(0.7, 0.0), 0.71), log2(max(ct * 9.1, 1.0)) + 0.3).r * 0.35;
		float wisp = textureLod(cloud_noise, vec3(q * 6.0 + vec2(0.0, 0.2), 0.3), log2(max(ct * 6.0, 1.0))).r * 0.6
			+ textureLod(cloud_noise, vec3(q * 13.0 + vec2(0.4, 0.0), 0.8), log2(max(ct * 13.0, 1.0))).r * 0.4;
		float rim = 1.0 - smoothstep(fill + 0.1, fill + 0.6, cell);
		cell -= ((1.0 - fine) * alto_lumps * (1.15 - cell) + (0.6 - wisp) * alto_fray * mix(0.3, 1.0, rim)) * fine_on;
	}
	// (The coarser the texture is read, the less its puffs stand out: a narrower edge gives that back, so
	// far puffs stay puffs with sky between them.)
	float far = smoothstep(7.0, 16.0, ct);
	float edge = alto_edge * mix(1.0, 0.5, smoothstep(0.6, 2.6, ct));
	return vec2(mix(smoothstep(fill - 0.14, fill - 0.04 + edge, cell), 0.5, far), mix(clamp((cell - fill) / 0.55, 0.0, 1.0), 0.3, far));
}

// The mid-level sheet seen from below: colour and opacity, 0 where there is none.
vec4 alto_layer(vec3 ro, vec3 rd, vec3 sky_col, float time) {
	if (cloud_alto <= 0.0 || rd.y < 0.03) return vec4(0.0);
	float amount = cloud_alto * bc_alto_day * (1.0 - sky_cloud_shape.z);   // (main.gd: the day's amount, 0..1)
	if (amount <= 0.0) return vec4(0.0);
	float height = max(alto_height, cloud_base + cloud_thickness * cloud_span_towers() + 500.0);
	if (ro.y >= height) return vec4(0.0);
	float t = (height - ro.y) / rd.y;
	float mu = rd.y;   // how squarely the ray meets the sheet
	if (alto_dome > 0.0) {
		float bend = (1.0 - rd.y * rd.y) / alto_dome;
		mu = sqrt(rd.y * rd.y + 2.0 * bend * (height - ro.y));
		t = 2.0 * (height - ro.y) / (rd.y + mu);
	}
	// A wind of its own (a little faster than the cumulus), and its own place on the noise.
	vec2 p = ro.xz + rd.xz * t + sky_cloud_offset * 1.4 + cloud_seed * 900.0 + vec2(3100.0, -1700.0);
	// (Between the pixel's short side, across the view, and its long one, along it: by the long one alone
	// the far puffs were blurred away sideways too.)
	float foot = t * cloud_pixel_angle / sqrt(max(mu, 0.05));
	// The fields. An even scatter of same-sized puffs looked tiled, and tight clusters alone looked like stray
	// patches (player reports, 2026-12-17 and 19). Two broad noises say where a field lies (on a day with
	// few cloudlets nearly nowhere, ahead of a front over much of the sky); within it three finer ones
	// make the cover uneven. One value, sheet, runs from a field's edge to its heart: few, small, faint
	// puffs at the edge, closer and larger ones further in, with blue between them all the way.
	vec2 a = p * alto_scale;
	a += (vec2(texture(cloud_noise, vec3(a.x * 0.8 + 0.4, a.y * 0.8, 0.77)).r, texture(cloud_noise, vec3(a.x * 0.8, a.y * 0.8 + 0.6, 0.33)).r) - 0.5) * 0.5;
	float open = alto_open - min(amount, 1.0) * alto_open_day;
	float region = smoothstep(open - 0.1, open + 0.26, texture(cloud_noise, vec3(a.x * 0.33 + 0.15, a.y * 0.33, 0.58)).r * 0.6
		+ texture(cloud_noise, vec3(a.x * 0.8 + 0.4, a.y * 0.8 + 0.1, 0.91)).r * 0.4);
	if (region <= 0.0) return vec4(0.0);
	float uneven = texture(cloud_noise, vec3(a * 1.2, 0.44)).r * 0.35 + texture(cloud_noise, vec3(a * 3.1 + 0.3, 0.12)).r * 0.35
		+ texture(cloud_noise, vec3(a * 7.3 + vec2(0.1, 0.6), 0.66)).r * 0.3;
	float sheet = clamp(region * 0.92 + (uneven - 0.5) * 2.4 * smoothstep(0.0, 0.3, region) - 0.12, 0.0, 1.0);
	if (sheet <= 0.0) return vec4(0.0);
	// The cloudlets lie in loose rows across the wind (drawn out across it), the coordinates
	// swirled, broadly and finely, so the cells never sit in a grid.
	float hd = bc_cirrus_heading * 6.2832 + 1.1;
	vec2 al = vec2(cos(hd), sin(hd));
	float across = mix(1.0, 0.75, alto_rows);
	vec2 q = vec2(dot(p, al), dot(p, vec2(-al.y, al.x)) * across) * alto_cell_scale;
	vec2 swirl = vec2(texture(cloud_noise, vec3(q * 0.05, 0.29)).r, texture(cloud_noise, vec3(q * 0.05 + 0.5, 0.71)).r) - 0.5;
	vec2 curl = vec2(texture(cloud_noise, vec3(q * 0.35, 0.21)).r, texture(cloud_noise, vec3(q * 0.35 + 0.5, 0.91)).r) - 0.5;
	q += swirl * 0.45 + curl * 0.22;
	float ct = foot * alto_cell_scale * 64.0;
	// Each puff's outline pulled about by finer noise: ragged, not oval.
	float tear = 1.0 - smoothstep(1.2, 3.5, ct);
	if (tear > 0.0) {
		vec2 t1 = vec2(texture(cloud_noise, vec3(q * 1.7 + vec2(0.2, 0.0), 0.37)).r, texture(cloud_noise, vec3(q * 1.7 + vec2(0.0, 0.3), 0.83)).r) - 0.5;
		vec2 t2 = vec2(texture(cloud_noise, vec3(q * 5.1 + vec2(0.0, 0.4), 0.13)).r, texture(cloud_noise, vec3(q * 5.1 + vec2(0.7, 0.0), 0.55)).r) - 0.5;
		q += (t1 * 0.1 + t2 * 0.045) * tear;
	}
	float far = smoothstep(7.0, 16.0, ct);
	// (At least a small puff: the smallest broke into grain-like specks, player report 2026-12-17.)
	float size = clamp(0.1 + sheet * 0.55 + (texture(cloud_noise, vec3(a.x * 1.7 + 0.2, a.y * 1.7 + 0.7, 0.47)).r - 0.5) * 1.8, 0.25, 0.9);
	// In some parts the puffs line up in bands (rolls) with clear lanes between.
	float roll = sin((q.x * 0.9 + q.y * 0.35) * 13.2 + curl.y * 9.0) * smoothstep(0.5, 0.65, texture(cloud_noise, vec3(a.x * 0.6 + 0.7, a.y * 0.6 + 0.1, 0.2)).r);
	float fill = mix(0.67, alto_fill, sheet) - roll * 0.1 * sheet * alto_rows;
	vec2 cl = alto_cells(q, ct, size, fill, time);
	float body = mix(0.5, 1.0, sheet);
	float thick = cl.y * body;
	float dens = cl.x * smoothstep(0.0, 0.25, sheet) * mix(0.6, 1.0, sheet);
	if (dens <= 0.01) return vec4(0.0);
	// (A day with few cloudlets has few, not faint ones: the day's amount only eases them in.)
	float alpha = clamp(dens * alto_opacity * smoothstep(0.0, 0.3, amount), 0.0, 1.0) * smoothstep(0.03, 0.1, rd.y);
	if (alpha <= 0.002) return vec4(0.0);
	// Light. Each cloudlet is a lump with a side toward the light and a side away from it: the
	// cloud a step toward the light says which (thicker there: this side is in the lump's own
	// shadow; thinner: it faces the light). Strongest with the light low (at sunrise and sunset it
	// lights their flanks); with the light high, thick middles are greyer than thin, glowing rims.
	vec3 ldir = bc_sun_on ? bc_sun_dir : bc_moon_dir;
	float tilt = clamp(1.0 - abs(ldir.y) * 1.3, 0.0, 1.0);
	float side = 1.0;
	if (tilt > 0.0 && far < 1.0 && alto_side_light > 0.0) {
		vec2 lq = normalize(vec2(dot(ldir.xz, al), dot(ldir.xz, vec2(-al.y, al.x)) * across) + 1e-5) * 0.07;
		float slope = alto_cells(q + lq, ct, size, fill, time).y * body - thick;
		side = clamp(1.0 - slope * 4.0, 0.25, 1.0) + clamp(-slope * 2.5, 0.0, 0.6);
		side = mix(1.0, side, tilt * alto_side_light * (1.0 - far));
	}
	// Light through it: thick middles greyer, easing out to the thin rims (no hard ring).
	float core = smoothstep(0.2, 1.0, thick);
	float sweep = bc_sweep_on();
	vec4 swept = sweep > 0.0 ? bc_sweep_key(rd, height) : vec4(0.0);
	// (Out of the sun they are flat: no lit side.)
	side = mix(side, 1.0, swept.a * sweep * 0.8);
	float shade = mix(1.0, 1.0 - alto_core, core) * side;
	vec3 air = sweep > 0.0 ? mix(sky_col, bc_sweep_sky(sky_col, rd, swept.a), sweep) : sky_col;
	vec3 lit = vec3(0.0);
	vec3 key = vec3(0.0);
	if (bc_sun_on) {
		float up = smoothstep(-0.06, 0.02, bc_sun_y());
		vec3 red = mix(vec3(1.0, 0.5, 0.35), vec3(1.0), smoothstep(-0.02, 0.15, bc_sun_y()));
		key = bc_sun_color * red * max(bc_sun_energy, 0.9 * bc_weather_sun) * up;
	}
	if (sweep > 0.0) key = mix(key, swept.rgb * 1.15 * bc_weather_sun, sweep);
	lit += key * (alto_sun * shade + 0.14 * cloud_hg(dot(rd, bc_sun_dir), 0.6) * (1.0 - core));
	if (bc_moon_on && bc_moon_dir.y > -0.05) {
		vec3 mkey = bc_moon_color * bc_moon_energy * cloud_moon_light * clamp(bc_moon_dir.y * 4.0, 0.0, 1.0);
		mkey *= 1.0 - 0.7 * sweep * bc_shadow_band(rd);
		lit += mkey * (0.5 * shade + 0.08 * cloud_hg(dot(rd, bc_moon_dir), 0.6) * (1.0 - core));
	}
	// The sky's light from below: the shaded sides and thick middles stay a little greyer.
	// (With the light low most of its colour is the sky's: the far sides lose some of that too, so
	// the lit flanks glow against cooler, darker ones.)
	vec3 col = (lit * 0.85 + air * (0.85 - 0.3 * core) * clamp(mix(0.5, 1.0, side), 0.5, 1.08)) * alto_light;
	col = mix(col, air, smoothstep(15000.0, 70000.0, t) * 0.8);
	return bc_thin_night(vec4(col, alpha), rd);
}

// The layer as the sky draws it (the key light unshadowed): the cirrus behind the mid-level
// sheet, both behind the cumulus.
vec4 volume_cloud_layer(vec3 ro, vec3 rd, vec3 sky_col, float time, float t_limit) {
	vec4 c = cloud_layer_march(ro, rd, sky_col, time, t_limit, 1.0);
	if (c.a < 0.995 && t_limit > 0.0) {
		vec4 ci = cirrus_layer(ro, rd, sky_col, time);
		vec4 ca = alto_layer(ro, rd, sky_col, time);
		if (ca.a > 0.0) {
			float aa = ca.a + (1.0 - ca.a) * ci.a;
			ci.rgb = (ca.rgb * ca.a + ci.rgb * ci.a * (1.0 - ca.a)) / aa;
			ci.a = aa;
		}
		if (ci.a > 0.0) {
			float a = c.a + (1.0 - c.a) * ci.a;
			c.rgb = (c.rgb * c.a + ci.rgb * ci.a * (1.0 - c.a)) / a;
			c.a = a;
		}
	}
	if (c.a > 0.0) c.rgb += bc_sky_glow(rd, daylight) * bc_glow_cloud;
	if (c.a > 0.0 && bc_air_back > 0.0 && bc_sun_on) c.rgb += bc_sun_air(dot(rd, bc_sun_dir));
	return c;
}
"""

## God rays: a full-screen pass that smears the bright sky on screen toward the sun.
const RAYS_SHADER := """shader_type spatial;
// Better Clouds god rays (crepuscular rays), in screen space. The bright sky that is really on
// screen (the sun's disc and glow through the gaps between clouds, never the land or anything in
// front) is smeared toward the sun's place on the screen, so shafts stream from every gap and stop
// where the clouds cover it. The sky behind the clouds is already covered by them on screen, so the
// shafts follow the clouds exactly. Only while the light is in front of the camera.
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;

global uniform vec3 sky_eye;

uniform sampler2D bc_screen : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D bc_depth : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec3 bc_light_dir = vec3(0.0, 1.0, 0.0);   // toward the sun (or moon)
uniform vec3 bc_light_color = vec3(1.0);
uniform float bc_strength = 0.35;
uniform float bc_threshold = 1.0;   // sky brighter than this (on screen, exposed) casts shafts
uniform int bc_samples = 32;
uniform float bc_decay = 0.965;
uniform float bc_lod = 1.5;          // how blurred the bright sky is read (the moon's: a round blob)
// No rays on the light's own disc: cos of the angle where they are gone and where they are full
// (the moon's half-lit disc smeared into a hard band along its terminator, and lit its dark half).
uniform float bc_mask_in = 3.0;    // (unreachable: no mask, for the sun)
uniform float bc_mask_out = 2.0;
// Only sky within this many screen heights of the light casts shafts (0: anywhere). The sun's: its
// disc and glow (thin cirrus around it is far over the threshold). The moon's: a
// clear night sky is about as bright as its rays' threshold, so open sky cast whole sheets of
// shafts, streaks like cirrus that came and went with the slightest change of brightness.
uniform float bc_source_radius = 0.0;
// Soft limit on how bright one source sample counts (0: none). Without it a bright patch drifting
// into the sun's glow (thin cirrus lit from behind) cast a fan of shafts over a third of the
// screen that came and went with the patch.
uniform float bc_source_soft = 0.0;
// 0: the source counts fully out to half bc_source_radius, then fades; 1: it fades all the way
// from the light's centre. The moon's: a flat disc of source with an edge smeared into a bright
// ring around the moon.
uniform float bc_source_smooth = 0.0;
// How many metres of air in front of the ground before the shafts over it are at full strength.
uniform float bc_air_reach = 400.0;
// How much of them lies over the land (the sky has them in full).
uniform float bc_land_share = 1.0;

global uniform vec4 bc_refl;
void vertex() {
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
	// (Not in the puddles' picture, reflect.gd: its camera may stand close under the eye.)
	if (bc_refl.x > 0.0 && abs(CAMERA_POSITION_WORLD.y - bc_refl.z) < 0.01) POSITION = vec4(2.0, 2.0, 2.0, 1.0);
}

// How much this screen point's sky shines: 0 where anything is drawn in front of the sky.
float bc_sky_bright(vec2 uv, vec2 light_uv, float aspect) {
	// (Out of the source's reach first: no texture read for sky that cannot cast.)
	float near = 1.0;
	if (bc_source_radius > 0.0) {
		near = 1.0 - smoothstep(bc_source_radius * 0.5 * (1.0 - bc_source_smooth), bc_source_radius, length((uv - light_uv) * vec2(aspect, 1.0)));
		if (near <= 0.0) return 0.0;
	}
	if (textureLod(bc_depth, uv, 0.0).r > 0.0) {
		return 0.0;
	}
	vec3 c = textureLod(bc_screen, uv, bc_lod).rgb;
	float e = max(dot(c, vec3(0.2126, 0.7152, 0.0722)) - bc_threshold, 0.0);
	return near * e / (1.0 + e * bc_source_soft);
}

void fragment() {
	// The player's own view only (not mirrors, bakes or top-down cameras: flat by the lens's [2][3], as [3][3]
	// holds the eye's place in VR).
	if (PROJECTION_MATRIX[2][3] == 0.0 || distance(CAMERA_POSITION_WORLD, sky_eye) > 1.5) {
		discard;
	}
	vec3 vdir = (VIEW_MATRIX * vec4(bc_light_dir, 0.0)).xyz;
	if (vdir.z > -0.05) {
		discard;
	}
	vec4 clip = PROJECTION_MATRIX * vec4(vdir, 0.0);
	vec2 light_uv = clip.xy / clip.w * 0.5 + 0.5;
	vec2 to_light = light_uv - SCREEN_UV;
	float aspect = VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	float dist = length(to_light * vec2(aspect, 1.0));
	// Strongest near the light, gone 1.2 screen heights away; and fading as the light leaves the view.
	float reach = (1.0 - smoothstep(0.15, 1.2, dist)) * smoothstep(0.05, 0.35, -normalize(vdir).z);
	if (reach <= 0.0) {
		discard;
	}
	// What the shafts here are scaled by in the end (the light's disc, the air in front): where it is
	// nothing the samples are not taken.
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, 1.0, 1.0);
	float on_disc = dot(normalize(vp.xyz / vp.w - EYE_OFFSET), normalize(vdir));
	float mask = 1.0 - smoothstep(bc_mask_out, bc_mask_in, on_disc);
	// Shafts are light scattered by the air in front of whatever is seen: over near ground there
	// is little air, and the full sky's shafts lay as a bright stripe across the grass at your feet.
	float here = textureLod(bc_depth, SCREEN_UV, 0.0).r;
	float air = 1.0;
	if (here > 0.0) {
		vec4 hp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, here, 1.0);
		air = smoothstep(0.0, bc_air_reach, length(hp.xyz / hp.w - EYE_OFFSET)) * bc_land_share;
	}
	if (mask * air <= 0.0) {
		discard;
	}
	int n = clamp(bc_samples, 4, 64);
	vec2 stp = to_light * (0.85 / float(n));
	// A fixed per-pixel offset (interleaved gradient noise) breaks the sample rings into fine grain.
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	vec2 uv = SCREEN_UV + stp * jitter;
	float sum = 0.0;
	float w = 1.0;
	for (int i = 0; i < 64; i++) {
		if (i >= n) break;
		sum += bc_sky_bright(uv, light_uv, aspect) * w;
		w *= bc_decay;
		uv += stp;
	}
	ALBEDO = bc_light_color * (sum / float(n)) * bc_strength * reach * mask * air;
	ALPHA = 1.0;
}
"""

## The land pass (cloud shadows, low sun, day air, night colours): LAND_HEAD + main.gd's
## CLOUD_BODY_UNIFORMS + CLOUD_BODY + LAND_TAIL.
const LAND_HEAD := """shader_type spatial;
// Better Clouds: the land pass. A full-screen pass over the solid scene (drawn before water and the
// cloud overlay; never the sky): cloud shadows where the clouds really are, the low sun's warm and
// cool light at sunrise and sunset, the far land fading into the air by day, and night colours.
// main.gd adds the clouds' smooth body (CLOUD_BODY) between the head and the tail.
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled;

global uniform vec3 sky_eye;
global uniform vec2 sky_cloud_offset;
global uniform vec3 sky_cloud_shape;

uniform sampler2D bc_screen : hint_screen_texture, filter_nearest, repeat_disable;
uniform sampler2D bc_depth : hint_depth_texture, filter_nearest, repeat_disable;
// Cloud shadows: how much of the light a thick cloud takes now (0: none), toward the light that casts
// them (the sun, or the moon at night), and how far out.
uniform float bc_shade = 0.0;
uniform vec3 bc_shade_dir = vec3(0.0, 1.0, 0.0);
uniform float bc_shade_far = 8000.0;
// The light that comes from everywhere (the environment's own, linear): no cloud takes any of it.
uniform vec3 bc_fill = vec3(0.2, 0.33, 0.7);
// The game's own haze over far land (its depth fog: begin, end, curve, density; and its colour), already in
// the picture: a cloud over a far mountain doesn't dim the air before it.
uniform vec4 bc_fog_depth = vec4(0.0, 1.0, 1.0, 0.0);
uniform vec3 bc_fog_here = vec3(0.5);
uniform float bc_shade_test = -1.0;   // (tests: 0 no cloud anywhere, 1 thick cloud everywhere)
// The clouds' shade as a map (SHADE_MAP), at the height of the clouds' base: two squares side by side, a
// fine one round the eye and a wide one. Their middle (x, z) and the wind's way when it was drawn, and how
// wide each is.
uniform sampler2D bc_shade_map : filter_linear, repeat_disable;
uniform vec4 bc_shade_at = vec4(0.0);
uniform vec2 bc_shade_wide = vec2(4096.0, 16384.0);
uniform float bc_shade_top = 1000.0;   // how high the clouds reach over their base
uniform float bc_shade_rise = 0.25;   // (as SHADE_MAP's)
// The ground around the player, when bc_ground_on is 1 (main.gd's map, bc_ground_rect: its corner
// x, z and 1 / its size): r the low ground under the mist (a world height), g and b the land's
// slope (its normal's x and z, over a cell), a 1 where the ground was loaded.
uniform sampler2D bc_ground_map : filter_linear, repeat_disable;
uniform vec4 bc_ground_rect = vec4(0.0, 0.0, 0.001, 0.001);
// The ground itself (a little smoothed), over the same rect.
uniform sampler2D bc_ground_raw : filter_linear, repeat_disable;
uniform float bc_ground_on = 0.0;
// Slopes turned away from the sun: this much of the way to a blue shade (the game lights them
// with its even sky light alone, nearly as bright as the sunlit flat).
uniform float bc_back = 0.0;
uniform vec3 bc_back_tint = vec3(0.34, 0.40, 0.58);
// Sunrise and sunset: faces toward the sun warm, faces away and cloud shade cool.
uniform float bc_golden = 0.0;
uniform vec3 bc_golden_warm = vec3(1.2, 1.0, 0.7);
uniform vec3 bc_golden_cool = vec3(0.84, 0.85, 1.1);
// How far the hue turns: lit green borrows red from its green (golden green), shade trades green
// for blue (cool, toward lavender). A tint alone left bright grass a bright daytime green under a
// pink sky; a pull toward grey made it muddy.
uniform float bc_golden_tone = 0.35;
// Lit faces also brighten by up to this much in the low sun's colour (a dim green turned only olive).
uniform float bc_golden_lift = 0.2;
// Daytime air: far land takes the haze's colour.
// Overcast light: under a heavy sky the land dims, greys and cools a little (the game lowers the
// sun, but grass lit mostly by the sky stayed a sunny green under a storm). bc_lamp_keep (from dusk
// on) spares bright spots: the pools of light around lamps and lit windows.
uniform float bc_overcast = 0.0;
uniform float bc_overcast_dim = 0.35;
uniform float bc_overcast_desat = 0.35;
uniform float bc_lamp_keep = 0.0;
uniform float bc_day_air = 0.0;
uniform vec3 bc_day_air_color = vec3(0.5, 0.65, 0.9);
uniform float bc_day_air_near = 600.0;
uniform float bc_day_air_far = 14000.0;
// Night colours.
uniform float bc_night = 0.0;      // 0 by day, 1 at night
uniform float bc_desat = 0.4;      // how much colour goes
uniform float bc_cool = 1.0;       // how far toward a cool moonlit tone
uniform float bc_dim = 0.12;
uniform float bc_air = 0.4;        // how much far land takes the night air's colour
uniform float bc_air_near = 500.0;
uniform float bc_air_far = 9000.0;
uniform vec3 bc_air_color = vec3(0.02, 0.035, 0.09);
// The low sun's golden haze in the far gaps under it (main.gd _gap_haze): how strong, its colour, where the sun is.
uniform float bc_gap_haze = 0.0;
uniform vec3 bc_gap_color = vec3(1.0, 0.6, 0.25);
uniform vec3 bc_gap_dir = vec3(1.0, 0.0, 0.0);
uniform float bc_gap_near = 600.0;
uniform float bc_gap_far = 4000.0;
uniform float bc_gap_wide = 30.0;
uniform float bc_keep_lit = 0.25;  // brighter than this (lamps, windows): left alone at night
uniform float bc_debug = 0.0;      // (the lab: 1 shows the shade and reach)
// Ground mist (dawn and clear nights): thickest below bc_mist_level, thinning over bc_mist_height
// metres above it; bc_mist_density per metre where it is thickest. bc_mist_level is over the
// ground map's low ground when there is one, else a world height.
uniform float bc_mist = 0.0;
uniform float bc_mist_level = 0.0;
uniform float bc_mist_height = 0.9;
uniform float bc_mist_density = 0.004;
uniform float bc_mist_reach = 3000.0;
uniform float bc_mist_patch = 500.0;
// The mist's top: it rises and dips by up to bc_mist_undulate metres and thickens and thins
// (bc_mist_swell of its height) across the land, and a thin tail (bc_mist_tail of the density,
// bc_mist_tail_height times as tall) softens its upper edge, so walls and trunks pass through it
// without a horizontal line.
uniform float bc_mist_undulate = 0.5;
uniform float bc_mist_swell = 0.5;
uniform float bc_mist_tail = 0.15;
uniform float bc_mist_tail_height = 3.0;
uniform float bc_mist_far_soft = 0.5;
// The mist's floor is at most bc_mist_hug metres below the ground under it, so it lies low over the
// land wherever it is, a thin sheet the eye stands above, rather than one level filled from the
// valley's floor (whose top, on a rise, was at eye height: a flat roof overhead).
uniform float bc_mist_hug = 0.4;
// But it climbs a slope only bc_mist_lift metres over the valley's own level: a mountainside or a
// hill's flank stays clear (hugging every slope, it laid white bands up the mountains).
uniform float bc_mist_lift = 3.0;
// The air under an exponential mist of scale height h between heights a and b (a <= b, metres over
// its level; all of it below the level).
float bc_mist_iy(float a, float b, float h) {
	return max(min(b, 0.0) - a, 0.0) + (b > 0.0 ? h * (exp(-max(a, 0.0) / h) - exp(-b / h)) : 0.0);
}
uniform vec3 bc_mist_color = vec3(0.5);
uniform vec3 bc_mist_sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 bc_mist_sun_color = vec3(0.0);
// How much thicker the mist lies in the valley's low ground than on a rise within it (1: even).
uniform float bc_mist_pool = 0.75;
"""

## The air under the horizon, as the sky draws it (main.gd SKY_UNDER), for the land pass (after the
## sky's palette, its lights and its twilight: main.gd _land_air).
const LAND_AIR := """
uniform float bc_land_far = 0.0;    // the camera's reach (0: no fade)
uniform float bc_sea_level = -80.0;
vec3 bc_air_under(vec3 rd) {
	vec3 flat_dir = normalize(vec3(rd.x, 0.0, rd.z) + vec3(1e-5, 0.0, 0.0));
	vec3 plain = mix(night_horizon, day_horizon, daylight);
	vec3 zenith = mix(mix(night_zenith, day_zenith, daylight), golden_zenith, golden * daylight * 0.8);
	vec3 horizon = mix(plain, golden_horizon, golden * daylight);
	vec3 c = bc_twilight_sky(horizon, zenith, plain, horizon, 1.0, flat_dir) + bc_sky_glow(flat_dir, daylight);
	if (bc_sun_on) c += bc_sun_color * bc_sun_bell(dot(flat_dir, bc_sun_dir), sun_glow_size, daylight, golden) * sun_glow_strength * (1.0 + golden * 1.2) * smoothstep(-0.1, 0.02, bc_sun_dir.y);
	return bc_fog(c * exposure, rd);
}
"""

const LAND_TAIL := """
// Air in front of the land: over the land's own colour (and the same under a cloud, cool) and what the
// air before it has added so far.
void bc_haze(inout vec3 c, inout vec3 cool, inout vec3 air, vec3 color, float f) {
	c *= 1.0 - f;
	cool *= 1.0 - f;
	air = mix(air, color, f);
}

// How much of the light the clouds take from the point p (0: none, 1: all of it): where its ray to the
// light meets the clouds' base, on the map. (Up among the clouds, less and less.)
float bc_land_shade(vec3 p, vec3 l) {
	if (bc_shade_test >= 0.0) return bc_shade_test;
	if (l.y < 0.03) return 0.0;
	l = normalize(vec3(l.x, max(l.y, bc_shade_rise), l.z));
	vec2 at = p.xz + l.xz * ((bc_cloud_base - p.y) / l.y) - bc_shade_at.xy + sky_cloud_offset - bc_shade_at.zw;
	vec2 fine = at / bc_shade_wide.x;
	vec2 wide = at / bc_shade_wide.y;
	float rim = smoothstep(0.42, 0.49, max(abs(fine.x), abs(fine.y)));
	const float HALF_CELL = 0.5 / 512.0;
	float s = 0.0;
	if (rim > 0.0) {
		wide = clamp(wide + 0.5, vec2(HALF_CELL), vec2(1.0 - HALF_CELL));
		s = textureLod(bc_shade_map, vec2(0.5 + wide.x * 0.5, wide.y), 0.0).r;
	}
	if (rim < 1.0) s = mix(textureLod(bc_shade_map, vec2((fine.x + 0.5) * 0.5, fine.y + 0.5), 0.0).r, s, rim);
	return s * (1.0 - smoothstep(0.0, bc_shade_top, p.y - bc_cloud_base));
}

// The land's normal at p from the ground map, and how far it is known (0 off the map or where the
// ground was not loaded: then straight up). Over a cell or two of the map: the game's own light
// shades the smaller folds of the ground (and normals from the depth flip blade to blade on grass).
vec4 bc_land_normal(vec3 p) {
	if (bc_ground_on < 0.5) return vec4(0.0, 1.0, 0.0, 0.0);
	vec2 uv = (p.xz - bc_ground_rect.xy) * bc_ground_rect.zw;
	float edge = smoothstep(0.0, 0.04, min(min(uv.x, uv.y), min(1.0 - uv.x, 1.0 - uv.y)));
	if (edge <= 0.0) return vec4(0.0, 1.0, 0.0, 0.0);
	vec4 g = textureLod(bc_ground_map, uv, 0.0);
	float w = clamp(g.a, 0.0, 1.0) * edge;
	vec3 n = normalize(vec3(g.g, sqrt(max(1.0 - g.g * g.g - g.b * g.b, 0.0)), g.b));
	return vec4(normalize(mix(vec3(0.0, 1.0, 0.0), n, w)), w);
}

global uniform vec4 bc_refl;
void vertex() {
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
	// (Not in the puddles' picture, reflect.gd: its camera may stand close under the eye.)
	if (bc_refl.x > 0.0 && abs(CAMERA_POSITION_WORLD.y - bc_refl.z) < 0.01) POSITION = vec4(2.0, 2.0, 2.0, 1.0);
}

void fragment() {
	// The player's own view only (not mirrors, bakes or top-down cameras: flat by the lens's [2][3], as [3][3]
	// holds the eye's place in VR).
	if (PROJECTION_MATRIX[2][3] == 0.0 || distance(CAMERA_POSITION_WORLD, sky_eye) > 1.5) {
		discard;
	}
	float depth = textureLod(bc_depth, SCREEN_UV, 0.0).r;
	if (depth <= 0.0) {
		discard;   // the sky
	}
	vec3 c = textureLod(bc_screen, SCREEN_UV, 0.0).rgb;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	vec3 view = vp.xyz / vp.w;
	float dist = length(view);
	vec3 world = (INV_VIEW_MATRIX * vec4(view, 1.0)).xyz;
	float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
	float near = 1.0 - smoothstep(bc_shade_far * 0.5, bc_shade_far, dist);
	float shade = 0.0;
	vec4 ln = vec4(0.0, 1.0, 0.0, 0.0);
	if (bc_back > 0.0) {
		ln = bc_land_normal(world);
		c *= mix(vec3(1.0), bc_back_tint, (1.0 - smoothstep(-0.02, 0.12, dot(ln.xyz, bc_shade_dir))) * ln.w * bc_back);
	}
#ifdef BC_LIT
	// Cloud shadows: here only how much cloud lies toward the light. What that takes from this pixel is
	// worked out in light(), from the light that really reaches it.
	bc_normal_v = BC_NORMAL;
	bc_to_light = normalize((VIEW_MATRIX * vec4(bc_shade_dir, 0.0)).xyz);
	if (bc_shade > 0.0 && near > 0.0 && dot(bc_normal_v, bc_to_light) > 0.0) {
		shade = bc_land_shade(world, bc_shade_dir) * near;
		float fogged = pow(smoothstep(bc_fog_depth.x, bc_fog_depth.y, dist), bc_fog_depth.z) * bc_fog_depth.w;
		shade *= clamp(1.0 - fogged * dot(bc_fog_here, vec3(0.2126, 0.7152, 0.0722)) / max(lum, 0.0001), 0.0, 1.0);
	}
	LIGHT_VERTEX = view;
	NORMAL = bc_normal_v;
#endif
	vec3 cool = c;
	vec3 air = vec3(0.0);
	if (bc_golden > 0.0) {
		// Warm, and cool under a cloud.
		// Not by the depth's normals: on grass blades and leaves they flip from pixel to pixel under a
		// low sun, which speckled the land warm and cool (the game's own light shades faces away).
		float t = bc_golden_tone * bc_golden;
		cool *= mix(vec3(1.0), bc_golden_cool, bc_golden);
		cool = mix(cool, vec3(cool.r + cool.g * 0.1, cool.g * 0.8, cool.b + cool.g * 0.25), t);
		c *= mix(vec3(1.0), bc_golden_warm, bc_golden);
		c = mix(c, vec3(c.r + c.g * 0.55, c.g * 0.97, c.b * 0.6) * (1.0 + bc_golden_lift * vec3(1.0, 0.7, 0.3)), t);
	}
	if (bc_overcast > 0.0) {
		float k = bc_overcast * (1.0 - bc_lamp_keep * smoothstep(0.1, 0.3, lum));
		vec3 tint = mix(vec3(1.0), vec3(0.96, 0.98, 1.03) * (1.0 - bc_overcast_dim), k);
		c = mix(c, vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), bc_overcast_desat * k) * tint;
		cool = mix(cool, vec3(dot(cool, vec3(0.2126, 0.7152, 0.0722))), bc_overcast_desat * k) * tint;
	}
	if (bc_day_air > 0.0) {
		// Builds past the near edge and levels off within a few kilometres: the hills a few
		// kilometres out recede, and the far peaks keep their shape and colour (bc_day_air_far is
		// the distance over which it builds by about two thirds).
		float a = exp(-max(dist - bc_day_air_near, 0.0) / bc_day_air_far);
		bc_haze(c, cool, air, bc_day_air_color, (1.0 - a) * bc_day_air);
	}
	if (bc_gap_haze > 0.0) {
		// Only far land, close round the sun's bearing and near the horizon: the land in front stays clear.
		vec3 to = world - CAMERA_POSITION_WORLD;
		float ca = dot(to.xz, bc_gap_dir.xz) / max(length(to.xz) * length(bc_gap_dir.xz), 0.001);
		float gap = smoothstep(bc_gap_near, bc_gap_far, dist) * pow(max(ca, 0.0), bc_gap_wide) * exp(-abs(to.y / max(dist, 1.0)) / 0.12);
		bc_haze(c, cool, air, bc_gap_color, gap * bc_gap_haze);
	}
	if (bc_night > 0.0) {
		float k = bc_night * (1.0 - smoothstep(bc_keep_lit * 0.35, bc_keep_lit, lum));
		// Cooler: a little red and green out, a little blue in, at about the same brightness.
		vec3 tint = mix(vec3(1.0), mix(vec3(1.0), vec3(0.84, 0.94, 1.12), bc_cool) * (1.0 - bc_dim), k);
		c = mix(c, vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), bc_desat * k) * tint;
		cool = mix(cool, vec3(dot(cool, vec3(0.2126, 0.7152, 0.0722))), bc_desat * k) * tint;
		air = mix(air, vec3(dot(air, vec3(0.2126, 0.7152, 0.0722))), bc_desat * k) * tint;
		// Builds quickly past the near edge, then levels off, as the day's.
		float na = 1.0 - smoothstep(bc_air_near, bc_air_far, dist);
		bc_haze(c, cool, air, bc_air_color, (1.0 - na * na) * bc_air * bc_night);
	}
	if (bc_mist > 0.0) {
		// Ground mist through the air between the eye and the point (exact for that height
		// profile: all of it below the level, falling off exponentially above), broken into slow
		// banks drifting with the wind by two reads of the clouds' noise. After the night's colours:
		// its own colour is the sky's at the horizon, already the night's.
		vec3 eye = CAMERA_POSITION_WORLD;
		float d = min(dist, bc_mist_reach);
		float y1 = eye.y + (world.y - eye.y) * (d / max(dist, 0.001));
		// Heights over the mist's level at the two ends (the level under each, from the map: exact
		// when the low ground runs evenly between them).
		float le = bc_mist_level;
		float lp = bc_mist_level;
		float pool = 1.0;
		if (bc_ground_on > 0.5) {
			vec2 xz1 = mix(eye.xz, world.xz, d / max(dist, 0.001));
			vec2 uve = (eye.xz - bc_ground_rect.xy) * bc_ground_rect.zw;
			vec2 uvp = (xz1 - bc_ground_rect.xy) * bc_ground_rect.zw;
			float fe = le + textureLod(bc_ground_map, uve, 0.0).r;
			float fp = lp + textureLod(bc_ground_map, uvp, 0.0).r;
			le = clamp(textureLod(bc_ground_raw, uve, 0.0).r - bc_mist_hug, fe, fe + bc_mist_lift);
			float rawp = textureLod(bc_ground_raw, uvp, 0.0).r - bc_mist_hug;
			lp = clamp(rawp, fp, fp + bc_mist_lift);
			// Thickest where the land lies at the valley's own level, thinner up a rise within it.
			pool = 1.0 - bc_mist_pool * smoothstep(0.0, bc_mist_lift * 2.0, rawp - fp);
		}
		float H = bc_mist_height;
		vec2 drift = sky_cloud_offset * 0.08;
		// The top's rise and dip, and the mist's depth, where the line of sight meets the far point
		// (broad, slow noise: a few hundred metres across).
		vec2 xz_p = mix(eye.xz, world.xz, d / max(dist, 0.001));
		float nu = texture(bc_cloud_noise, vec3((xz_p + drift * 0.5) * 0.0021, 0.47)).r;
		float nw = texture(bc_cloud_noise, vec3((xz_p - drift * 0.3) * 0.0037, 0.83)).r;
		// Far off, the land is seen at a grazing angle and any pattern on it is squashed into
		// horizontal streaks: the variation evens out with distance (as distant mist does).
		float even = smoothstep(250.0, 1800.0, d);
		lp += (nu - 0.5) * 2.0 * bc_mist_undulate * (1.0 - 0.6 * even);
		float Hl = H * (1.0 + (nw - 0.5) * 2.0 * bc_mist_swell * (1.0 - 0.6 * even));
		// And deeper, softer far off: a few metres' rise and fall of far land flipped a mist that thin
		// on and off, white and dark contour stripes across the distance.
		Hl *= 1.0 + bc_mist_far_soft * even;
		// An eye down in the mist counts as at its top for a point well above it: the mist around a
		// viewer at a river's edge or in a hollow is a narrow pool, and counted as lying the whole
		// way, it veiled a far mountain's lower slopes (gone again a few feet higher).
		float hp = y1 - lp;
		float he = max(eye.y - le, min(hp, H * 0.8));
		float a = min(he, hp);
		float b = max(he, hp);
		float Ht = Hl * bc_mist_tail_height;
		float iy = (1.0 - bc_mist_tail) * bc_mist_iy(a, b, Hl) + bc_mist_tail * bc_mist_iy(a, b, Ht);
		float avg = (b - a) > 0.01 ? iy / (b - a)
			: (1.0 - bc_mist_tail) * exp(-max(a, 0.0) / Hl) + bc_mist_tail * exp(-max(a, 0.0) / Ht);
		// The banks where the ray leaves the mist (the point itself when it lies in it): read at a
		// far hillside, they drew the mist's blotches up its slope from a viewer standing in it.
		// Continuous in the point's height: it had been the point itself just below the eye's height
		// and the eye itself just above it (an eye over the mist's top), so the banks stepped there:
		// a level line at eye height across every wall and tent, rising with the eye in a jump
		// (player report, 2026-12-08). With the eye over the top, the mist seen above it is the first
		// metre or so of the way.
		float out_t = hp > he ? clamp((max(H * 2.0, he + 1.0) - he) / max(hp - he, 0.001), 0.0, 1.0) : 1.0;
		vec2 bank = mix(eye.xz, world.xz, out_t * d / max(dist, 0.001));
		float n1 = texture(bc_cloud_noise, vec3((bank + drift) * 0.006, 0.21)).r;
		float n2 = texture(bc_cloud_noise, vec3((mix(eye.xz, bank, 0.5) + drift) * 0.017, 0.63)).r;
		// (And wisps: a finer, faster read, so the banks are not one smooth sheet.)
		float n3 = texture(bc_cloud_noise, vec3((bank + drift * 1.7) * 0.045, 0.11)).r;
		// (Down to none at all: clear gaps between the patches.)
		float banks = mix(0.0, 2.0, smoothstep(0.3, 0.75, n1 * 0.55 + n2 * 0.3 + n3 * 0.15 * (1.0 - even)));
		banks = mix(banks, 1.0, 0.55 * even) * pool;
		// Toward a point above the mist, only the first bc_mist_patch metres of the way count: the
		// mist lies in patches, not one sheet kilometres wide (counted all the way along a low line of
		// sight, a viewer standing in it saw the lower slopes of every far hill veiled white).
		// Only for an eye in the mist, whatever the point's height: gated by the point's height, the
		// change from the whole way to the first 500 m cut a straight line across far walls and trees
		// a few metres up (player report, 2026-12-08). Seen from above, the whole way counts (the
		// mist in a far valley).
		float d_fog = mix(d, min(d, bc_mist_patch), 1.0 - smoothstep(H * 1.5, H * 5.0, eye.y - le));
		float fog = 1.0 - exp(-avg * d_fog * bc_mist_density * banks);
		vec3 rd = normalize(world - eye);
		// Mist droplets scatter the low sun strongly forward: a broad warm glow toward it, brightest
		// close to it, and a little of its warmth all round.
		float cs = max(dot(rd, bc_mist_sun_dir), 0.0);
		vec3 mc = bc_mist_color + bc_mist_sun_color * (0.3 + 0.7 * cs * cs * cs + 1.2 * pow(cs, 12.0));
		bc_haze(c, cool, air, mc, fog * bc_mist);
	}
	if (bc_land_far > 0.0) {
		// The far sea fades into the air under the horizon (main.gd OCEAN_FADE): its floor is gone into
		// the same air before that, or the floor's own edge showed through as a jagged brown shore. The
		// last of the land before the camera's reach goes too.
		float reach = -view.z / bc_land_far;
		float gone = mix(smoothstep(0.8, 0.97, reach), smoothstep(0.3, 0.46, reach), smoothstep(-0.5, -10.0, world.y - bc_sea_level));
		if (gone > 0.0) bc_haze(c, cool, air, bc_air_under(normalize(world - CAMERA_POSITION_WORLD)), gone);
	}
	vec3 seen = c + air;
	if (bc_debug > 0.5) {
		seen = vec3(bc_land_shade(world, bc_shade_dir), 0.0, near);
		shade = 0.0;
	}
#ifdef BC_LIT
	bc_warm = c;
	bc_cooled = cool;
	bc_cloud = shade;
	ALBEDO = vec3(1.0);
	SPECULAR = 0.0;
	ROUGHNESS = 1.0;
	EMISSION = seen;
#else
	ALBEDO = seen;
#endif
	ALPHA = 1.0;
}
"""

## The clouds' shade, drawn flat into a small picture (main.gd _shade_map): SHADE_HEAD + CLOUD_BODY_UNIFORMS +
## CLOUD_BODY + SHADE_MAP. Worked out for each pixel of the screen it was six looks through the clouds apiece,
## and next to the sun's real shadows that took over a millisecond at night (2026-12-26).
const SHADE_HEAD := """shader_type canvas_item;
render_mode unshaded, blend_disabled;
global uniform vec3 sky_eye;
global uniform vec2 sky_cloud_offset;
global uniform vec3 sky_cloud_shape;
"""
const SHADE_MAP := """
uniform vec4 bc_shade_at = vec4(0.0);
uniform vec2 bc_shade_wide = vec2(4096.0, 16384.0);
uniform vec3 bc_shade_dir = vec3(0.0, 1.0, 0.0);
// How much shade a given depth of cloud casts (of the sky's own extinction): low, so thin edges and
// wisps cast a partial shade and only thick cores a full one (the sky's full value saturated at the
// first wisp, which cut hard-edged blotches).
uniform float bc_shade_density = 0.2;
// The lowest the light is taken to be for the shade's ray (its sine). Under a low sun the ray
// crossed the layer kilometres off, and each metre up a slope moved its sample many metres: the
// clouds' shade lay over the hills in level stripes, like contour lines.
uniform float bc_shade_rise = 0.25;
void fragment() {
	bool fine = UV.x < 0.5;
	vec2 at = bc_shade_at.xy + (vec2(fract(UV.x * 2.0), UV.y) - 0.5) * (fine ? bc_shade_wide.x : bc_shade_wide.y);
	vec3 l = normalize(vec3(bc_shade_dir.x, max(bc_shade_dir.y, bc_shade_rise), bc_shade_dir.z));
	vec3 p = vec3(at.x, bc_cloud_base, at.y);
	float way = bc_cloud_thickness * (1.0 + bc_cloud_towers * bc_cloud_tower_lift + bc_cloud_base_broad) / l.y;
	float od = 0.0;
	for (int i = 0; i < 6; i++) od += bc_cloud_body(p + l * way * (float(i) + 0.5) / 6.0);
	COLOR = vec4(vec3(1.0 - exp(-od * way / 6.0 * 0.009 * bc_cloud_solidity * bc_shade_density)), 1.0);
}
"""

## The land pass as a lit one, while clouds cast shadows. Godot has no picture a sun can shine through (a
## light's projector is for lamps only), and hundreds of the game's materials know nothing of clouds. But a
## pass that is itself lit is handed the sun's light, with the real shadows of houses and trees, at any
## point it names (LIGHT_VERTEX): here the point seen in each pixel. So a cloud takes the sun's own share of
## that pixel and nothing else: a wall in the shade, or turned away, is as bright under a cloud as without.
const LAND_LIT := """#define BC_LIT
varying vec3 bc_warm;      // the land here as it is, without the air before it
varying vec3 bc_cooled;    // the same with the low sun's cool shade
varying float bc_cloud;    // how much cloud is in the light's way
varying vec3 bc_normal_v;
varying vec3 bc_to_light;
"""
## (The game's own normals, as its materials were lit by: grass by its upright ones, not blade by blade.
## The buffer is there in Forward+ only; elsewhere the ground's slope from the map serves.)
const LAND_NORMAL := """uniform sampler2D bc_normals : hint_normal_roughness_texture, filter_nearest, repeat_disable;
#define BC_NORMAL normalize(textureLod(bc_normals, SCREEN_UV, 0.0).xyz * 2.0 - 1.0)
"""
const LAND_NORMAL_MAP := """#define BC_NORMAL normalize((VIEW_MATRIX * vec4(bc_land_normal(world).xyz, 0.0)).xyz)
"""
const LAND_LIGHT := """
void light() {
	if (LIGHT_IS_DIRECTIONAL && bc_cloud > 0.0 && dot(LIGHT, bc_to_light) > 0.99) {
		vec3 sun = LIGHT_COLOR / PI * max(dot(bc_normal_v, LIGHT), 0.0) * ATTENUATION;
		vec3 share = sun / (sun + bc_fill + vec3(0.0001));   // the sun's part of all the light here
		float under = bc_cloud * bc_shade;
		vec3 now = mix(bc_warm, bc_cooled, min(share.g * bc_cloud * bc_shade * 1.6, 1.0)) * (1.0 - share * under);
		// (Not DIFFUSE_LIGHT: that is multiplied by the colour a decal may have changed.)
		SPECULAR_LIGHT += now - bc_warm;
	}
}
"""
