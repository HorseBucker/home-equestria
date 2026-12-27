extends RefCounted
## Better Clouds: puddles (Settings: Puddles). The game's puddles were soft dark blobs, the same
## sine pattern everywhere, that came and went with the ground's wetness. Here:
## - Where: a pool field (warped noise, gathered into stretches with many pools and stretches with
##   none) plus the land's own dips (its height a few metres around against here). Water stands where
##   the field is above the water level: the deepest spots first, spreading out as it fills.
## - The ground: on roads and paths the pools are drawn out along the road, with thin ruts among them and
##   more in its low edges, dark rims and pebbles through the shallows. The town's packed streets shine;
##   mud stays rough and dull but for the middles of its pools. Grass soaks the water up: damp, a little
##   standing in its deepest hollows. Never on slopes, rock or snow, less under trees.
## - The water: flat and mirror-smooth (the sky in it, bright at a low angle, dark looking down), the
##   bottom seen through the shallows; rings while it rains.
## - In time (fill/damp from main.gd): it fills while it rains, then the water sinks back into the
##   deepest spots, leaving damp dark rims that dry last.
## TERRAIN_* patch the land's shader (main.gd _patch_terrain); bc_puddles_on false gives the game's own.

## Before `void fragment()`: the uniforms and the pool field.
## Reflections (reflect.gd): the picture of a camera mirrored under the ground at bc_refl.y; a pool
## shows it where its point at that height lands in that picture, nudged by the rings, as much as the
## water reflects at that angle (Fresnel). It takes the place of the sky's reflection there; away from
## that height (more than 6 m) and at the picture's edges, the sky's comes back.
const REFLECT_GLOBALS := """
global uniform vec4 bc_refl;         // x: on; y: the mirror's height; z: the mirror camera's height (its pass); w: bc_refl_depth is there
global uniform mat4 bc_refl_vp;      // world to the mirror's picture
global uniform sampler2D bc_refl_tex : filter_linear, repeat_disable;
global uniform float bc_refl_clip;    // no land under this height in the mirror's picture
global uniform sampler2D bc_refl_depth : filter_nearest, repeat_disable; // metres ahead of the mirror's camera
global uniform sampler2D bc_water_map : filter_nearest, repeat_disable;  // the rivers' and lakes' surface round here (water_map.gd)
global uniform vec4 bc_water_box;    // its low x/z, 1 / its size, w: there is one
// Along the light's way from a pool (from a, b a metre, both in the mirror's picture) at t metres: how far
// along it the thing shown there stands.
float bc_refl_far(vec4 a, vec4 b, float t) {
	vec4 c = a + b * t;
	vec2 q = c.xy / max(c.w, 1e-4) * .5 + .5;
	return (textureLod(bc_refl_depth, clamp(vec2(q.x, 1.0 - q.y), 0.0, 1.0), 0.0).r - a.w) / max(b.w, .05);
}
// Whether what the picture shows at uv stands before the water (w metres ahead of the mirror's camera):
// between you and the pool, where no light from it can come off the water to you.
bool bc_refl_before(vec2 uv, float w) { return bc_refl.w > .5 && textureLod(bc_refl_depth, uv, 0.0).r < w * .98 - .05; }
// How far across the picture (way -1 left, 1 right) from uv, where something stands before the water, to its edge:
// 0, none found.
float bc_refl_edge(vec2 uv, float w, float way) {
	float was = 0.0;
	float s = .006;
	for (int i = 0; i < 9; i++) {
		float x = uv.x + s * way;
		if (x < 0.0 || x > 1.0) return 0.0;
		if (!bc_refl_before(vec2(x, uv.y), w)) {
			// (To a pixel or so: found only in steps, what's drawn across came out in stripes.)
			for (int j = 0; j < 5; j++) {
				float half_way = (was + s) * .5;
				if (bc_refl_before(vec2(uv.x + half_way * way, uv.y), w)) was = half_way; else s = half_way;
			}
			return s;
		}
		was = s;
		s *= 1.7;
	}
	return 0.0;
}
// The picture at uv, for that water. The mirror's camera stands at your feet, so a pony or a railing in front
// of you hides from it what the pool should show: what is to be seen left and right of it, drawn across.
vec4 bc_refl_past(vec2 uv, float w) {
	uv = clamp(uv, 0.0, 1.0);
	if (!bc_refl_before(uv, w)) return textureLod(bc_refl_tex, uv, 0.0);
	float dl = bc_refl_edge(uv, w, -1.0);
	float dr = bc_refl_edge(uv, w, 1.0);
	vec4 l = dl > 0.0 ? textureLod(bc_refl_tex, vec2(max(uv.x - dl - .003, 0.0), uv.y), 0.0) : vec4(0.0);
	vec4 r = dr > 0.0 ? textureLod(bc_refl_tex, vec2(min(uv.x + dr + .003, 1.0), uv.y), 0.0) : vec4(0.0);
	return dl > 0.0 && dr > 0.0 ? (l * dr + r * dl) / (dl + dr) : l + r;
}
// 0 under a river, lake or canal (a bed: no puddles there), 1 from a hand's breadth over its surface.
float bc_dry(vec3 p) {
	vec2 at = (p.xz - bc_water_box.xy) * bc_water_box.z;
	if (bc_water_box.w < .5 || any(lessThan(at, vec2(0.0))) || any(greaterThan(at, vec2(1.0)))) return 1.0;
	float top = textureLod(bc_water_map, at, 0.0).r;
	return smoothstep(top + .02, top + .15, p.y);
}
global uniform sampler2D bc_roof_map : filter_linear, repeat_disable;   // how high things stand round here (roof_map.gd)
global uniform vec4 bc_roof_box;     // its low x/z, 1 / its size, w: there is one
global uniform vec3 bc_pud_sun;      // toward the sun (or the moon, when it's the light)
// Without the scene's reflections: what stands where the water at p mirrors the sky, seen along v (from the
// eye): 0 open sky, 1 a house, a tower, a tree or a hill. Along the light's way over the map of heights.
float bc_behind(vec3 p, vec3 v) {
	if (bc_roof_box.w < .5) return 0.0;
	float flat_len = max(length(v.xz), 1e-3);
	vec2 dir = v.xz / flat_len;
	float rise = abs(v.y) / flat_len;
	float hit = 0.0;
	float s = 1.5;
	for (int i = 0; i < 18; i++) {
		vec2 at = (p.xz + dir * s - bc_roof_box.xy) * bc_roof_box.z;
		if (hit > .98 || rise * s > 45.0 || any(lessThan(at, vec2(0.0))) || any(greaterThan(at, vec2(1.0)))) break;
		float h = textureLod(bc_roof_map, at, 0.0).r - p.y;
		// (Nothing lower than a pony: grass, fences, whoever stood there when the map was drawn.)
		hit = max(hit, smoothstep(0.0, .3 + s * .1, h - rise * s) * smoothstep(1.6, 2.4, h));
		s += clamp(s * .35, .6, 5.0);
	}
	return hit;
}
// Something stands where the water at p mirrors the sky (bc_behind); 0 with the scene's reflections on.
float bc_hidden(vec3 p, vec3 eye) { return bc_refl.x > 0.0 ? 0.0 : bc_behind(p, normalize(p - eye)); }
float bc_at_sun(vec3 p, vec3 eye) { vec3 v = normalize(p - eye); return dot(vec3(v.x, abs(v.y), v.z), bc_pud_sun); }
// RADIANCE for water, without the scene's reflections: the sky's reflection dimmed, and only that (SPECULAR
// is every light's: dimmed with it, the lamps' shine on the water went dark too). As grey as the sky
// (bc_puddle_b.x), capped (bc_puddle_b.z: the sky's reflection map has no clouds' shade in it and is
// brighter than the sky seen), less than half where something stands in the way (hidden; and nothing of
// the sun or moon behind it: many times brighter than the sky, any share of it still glared), and sinking
// into the damp road far off.
vec4 bc_sky_dim(vec3 p, vec3 eye, float dist, float water, float hidden) {
	if (bc_refl.x > 0.0) return vec4(0.0);
	float left = clamp(bc_puddle_b.x, .05, 1.0) * clamp(bc_puddle_b.z, 0.0, 1.0) * mix(1.0, .4, smoothstep(15.0, 50.0, dist))
		* mix(1.0, .4 * (1.0 - smoothstep(.8, .97, bc_at_sun(p, eye))), hidden);
	return vec4(0.0, 0.0, 0.0, water * (1.0 - left));
}
// The water's SPECULAR squared, times 8: the lights' own shine, whole. (With the scene's reflections the
// grey sky's share is in it.) By day (bc_puddle_b.w) none right round the sun where something hides it: its
// glint came through the gaps in a tower's shadow. Never at night, when the lamps shine.
float bc_shine(vec3 p, vec3 eye, float hidden) {
	if (bc_refl.x > 0.0) return clamp(bc_puddle_b.x, .05, 1.0);
	return 1.0 - bc_puddle_b.w * hidden * smoothstep(.9, .98, bc_at_sun(p, eye));
}
global uniform vec4 bc_flash_a;      // the brightest flashes of lightning now (clouds_code.gd): where, and how bright
global uniform vec4 bc_flash_b;
// The clouds a flash lights, as the water at p mirrors them, seen along v (from the eye). (The sky's reflection map
// doesn't know of it: the pools went dark while everything round them lit up.)
vec3 bc_flash_sky(vec3 p, vec3 v, vec4 f) {
	if (f.w < .002) return vec3(0.0);
	vec3 to = f.xyz - p;
	float off = length(cross(to, vec3(v.x, abs(v.y), v.z)));
	return vec3(.78, .82, 1.0) * f.w * exp(-length(to) / 9000.0) * (exp(-off / 900.0) + .3 * exp(-off / 3150.0));
}
// How much of a pool is left to see far off, without the scene's reflections.
float bc_far_left(float dist) { return bc_refl.x > 0.0 ? 1.0 : 1.0 - .6 * smoothstep(25.0, 80.0, dist); }
"""
const REFLECT_END := """
	float bc_sky_seen = 1.0;
	if (bc_rw > .001 && bc_refl.x > 0.0) {
		// Better Clouds: the scene in the water. What stands a long way off lies in the picture where the
		// point 2h - y does. Nearer things don't, for water above or below the mirror (a sloping street, a
		// bridge): how far off each thing in the picture is tells which one the light meets. Without that
		// distance near things show shifted, so well off the mirror's height it fades.
		vec3 r_wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec4 r_c = bc_refl_vp * vec4(r_wp.x, 2.0 * bc_refl.y - r_wp.y, r_wp.z, 1.0);
		float r_off = abs(r_wp.y - bc_refl.y);
		if (bc_refl.w > .5 && r_off > .02) {
			vec3 r_dir = normalize(r_wp - CAMERA_POSITION_WORLD);
			r_dir.y = abs(r_dir.y);
			vec4 r_a = bc_refl_vp * vec4(r_wp, 1.0);
			vec4 r_b = bc_refl_vp * vec4(r_dir, 0.0);
			// The first thing the light meets: along its way across the picture in even steps, is what the
			// picture shows there about as far off as the light has gone by the next step? (A guess from far
			// off, made better, went past whatever is narrow: ponies had the house behind them instead.)
			float r_far = distance(r_wp, CAMERA_POSITION_WORLD);
			float r_t = 300.0;
			float r_was = 0.0;
			bool r_got = false;
			for (int ri = 0; ri < 14; ri++) {
				float r_s = (float(ri) + .5) / 14.0;
				float r_n = min(r_far * r_s / (1.0 - r_s), 300.0);
				float r_next = ri < 13 ? min(r_far * (r_s + 1.0 / 14.0) / (1.0 - r_s - 1.0 / 14.0), 300.0) : 300.0;
				float r_z = bc_refl_far(r_a, r_b, r_n);
				if (r_z > r_was * .95 - .05 - min(r_was, .15) && r_z < r_next) {
					float r_y = bc_refl_far(r_a, r_b, r_z);
					if (r_y > -.05 && abs(r_y - r_z) < .2 + r_z * .06) { r_t = r_y; r_got = true; break; }
				}
				r_was = r_n;
			}
			// (Nothing met: from far off, as far as the picture shows there; not to what stands before the pool.)
			if (!r_got) for (int ri = 0; ri < 3; ri++) {
				float r_z = bc_refl_far(r_a, r_b, r_t);
				if (r_z < 0.0) break;
				r_t = clamp(r_z, .3, 300.0);
			}
			r_c = r_a + r_b * r_t;
		}
		vec2 r_uv = r_c.xy / max(r_c.w, 1e-4) * .5 + .5;
		r_uv.y = 1.0 - r_uv.y;
		r_uv += bc_rr * .03;
		float r_edge = smoothstep(0.0, .05, min(min(r_uv.x, 1.0 - r_uv.x), min(r_uv.y, 1.0 - r_uv.y))) * step(0.0, r_c.w);
		// (Shallows and grassy pools: blurred, bc_rb of the picture's width.)
		float r_w = (bc_refl_vp * vec4(r_wp, 1.0)).w;
		vec4 r_scene = bc_refl_past(r_uv, r_w);
		if (bc_rb > .0005) {
			vec2 r_o = vec2(bc_rb, bc_rb * 1.7);
			vec4 r_sum = r_scene;
			for (int ri = 0; ri < 4; ri++) {
				vec2 r_q = clamp(r_uv + r_o * vec2(ri < 2 ? 1.0 : -1.0, (ri & 1) == 0 ? 1.0 : -1.0), 0.0, 1.0);
				r_sum += bc_refl_before(r_q, r_w) ? r_scene : textureLod(bc_refl_tex, r_q, 0.0);
			}
			r_scene = r_sum * .2;
		}
		// (Where something stands in the picture it takes the place of the sky's reflection map (bc_rw);
		// where there's only sky (alpha 0) the map shows, dimmed under grey clouds, bc_puddle_b.x. Muddy
		// or shallow water (bc_rk under bc_rw) shows less of the scene: darker, never the bright sky instead.)
		float r_av = r_edge * (1.0 - (bc_refl.w > .5 ? smoothstep(6.0, 10.0, r_off) : smoothstep(1.2, 3.0, r_off))) * clamp(r_scene.a, 0.0, 1.0);
		// (Fresnel, eased for the look: some of the scene even looking down into it, most at a low angle.)
		float r_f = .1 + .9 * pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 3.0);
		EMISSION += r_scene.rgb * r_f * min(bc_rk, bc_rw) * r_av;
		SPECULAR = mix(SPECULAR, 0.0, bc_rw * r_av);
		bc_sky_seen = 1.0 - r_av;
	}
	if (bc_rw > .001 && bc_flash_a.w > .002) {
		vec3 f_wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 f_v = normalize(f_wp - CAMERA_POSITION_WORLD);
		float f_f = .1 + .9 * pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 3.0);
		EMISSION += (bc_flash_sky(f_wp, f_v, bc_flash_a) + bc_flash_sky(f_wp, f_v, bc_flash_b)) * .3 * f_f * bc_rw * bc_sky_seen * (1.0 - bc_hidden(f_wp, CAMERA_POSITION_WORLD));
	}
"""


const TERRAIN_HEAD := """
// Better Clouds (mod): puddles.
uniform bool bc_puddles_on = false;
uniform float bc_pud_fill = 0.0;     // standing water: 0 none .. 1 full
uniform float bc_pud_damp = 0.0;     // the dark ground it leaves (>= fill, dries more slowly)
uniform float bc_pud_rain = 0.0;     // rings on the water
uniform float bc_pud_detail = 1.0;   // 0: no reads of the land's height (Performance)
uniform float bc_pud_reach = 260.0;  // metres: beyond this, no puddles
uniform vec4 bc_pud_skip = vec4(0.0); // x/z min and max: none here above bc_pud_skip_above (Canterlot: its
uniform float bc_pud_skip_above = 600.0; // lawns and grass lie a little over the land)
uniform vec4 bc_steps[8];            // hoofsteps: x, z, when (bc_step_clock), strength
global uniform vec4 bc_puddle_b;     // x: how much of the sky the water shows (less under a dark sky); y: the ground's dampness; z: bc_sky_dim's cap; w: 1 by day
global uniform float bc_step_clock;
""" + REFLECT_GLOBALS + """
float bc_pud_h1(vec2 v) {
	ivec3 c = get_index_coord(v, FRAGMENT_PASS);
	return c.z < 0 ? 0.0 : texelFetch(_height_maps, c, 0).r;
}
// The land's height (m) at xz, between its vertices (no steps at their edges).
float bc_pud_height(vec2 xz) {
	vec2 g = xz * _vertex_density;
	vec2 b = floor(g);
	vec2 f = g - b;
	return mix(mix(bc_pud_h1(b), bc_pud_h1(b + vec2(1.0, 0.0)), f.x),
		mix(bc_pud_h1(b + vec2(0.0, 1.0)), bc_pud_h1(b + vec2(1.0, 1.0)), f.x), f.y);
}

// Bare trodden ground: dirt trail, town dirt, gravel, the town's streets (22), bank mud (23).
float bc_pud_track_id(int id) { return (id == 1 || id == 4 || id == 5 || id == 22 || id == 23) ? 1.0 : 0.0; }
float bc_pud_track_bits(float texel) {
	uint bits = floatBitsToUint(texel);
	return mix(bc_pud_track_id(DECODE_BASE(bits)), bc_pud_track_id(DECODE_OVER(bits)), DECODE_BLEND(bits));
}
// How a road lies here. x: 1 within about 2 m of its edge; yz: the way it runs (twice its angle, as a
// vector), long where that is plain, near 0 on open squares. From its share on a ring 4 m round, smooth
// between the land's 1 m texels. (The region is looked up once: at its border, every kilometre, the
// last texel stands for the ones beyond.)
vec3 bc_pud_lay(vec2 xz) {
	vec2 g = xz * _vertex_density;
	vec2 b = floor(g);
	ivec3 c = get_index_coord(b, FRAGMENT_PASS);
	if (c.z < 0) return vec3(0.0);
	vec2 slant = vec2(0.0);
	vec2 along = vec2(0.0);
	for (int i = 0; i < 8; i++) {
		float a = float(i) * .785398;
		vec2 dir = vec2(cos(a), sin(a));
		vec2 q = g - b + dir * 4.0 * _vertex_density;
		vec2 f = fract(q);
		// (Four texels in one read: w z over x y.)
		vec4 four = textureGather(_control_maps, vec3((vec2(c.xy) + floor(q) + 1.0) * _region_texel_size, float(c.z)));
		float t = mix(mix(bc_pud_track_bits(four.w), bc_pud_track_bits(four.z), f.x),
			mix(bc_pud_track_bits(four.x), bc_pud_track_bits(four.y), f.x), f.y);
		slant += dir * t;
		along += vec2(cos(2.0 * a), sin(2.0 * a)) * t;
	}
	// (On one side of it: along its edge, across the way the road lies.)
	float lean = length(slant);
	along -= vec2(slant.x * slant.x - slant.y * slant.y, 2.0 * slant.x * slant.y) / (lean + 1e-4);
	return vec3(smoothstep(1.3, 2.3, lean), along);
}
// Noise drawn out along one of four ways (k * 45 degrees): x: pools about 4 m by 1.3, y: ruts, thinner
// and longer. (Four fixed ways, blended: turning the noise itself by an angle that changes would tear it.)
vec2 bc_pud_long(vec2 q, float k) {
	k = mod(k, 4.0);
	float a = k * .785398;
	vec2 l = vec2(q.x * cos(a) + q.y * sin(a), q.y * cos(a) - q.x * sin(a));
	return vec2(broad_variation(l * vec2(.24, .75) + k * vec2(7.3, 3.1)), broad_variation(l * vec2(.13, 1.6) + k * vec2(5.7, 9.1) + vec2(2.2, 0.0)));
}

// The pool field at p (0..1, deeper higher). track 0..1: bare trodden ground (a road, a path, mud).
// flat: 1 where water can stand (level_ok: the land's slope from its heights, 1 up to about 3.5
// degrees, 0 from about 6.5).
// In three steps, each dearer than the last, so that the land can stop as soon as the next can't bring it up
// to the water any more (BLOCK_NEW): the noise, how it lies along a road, the land's own dips.
void bc_pud_noise(vec2 xz, out float zone, out vec2 warp, out float round_pools) {
	// Stretches that hold a little more water, and a little less.
	zone = smoothstep(.3, .72, broad_variation(xz / 21.0 + 3.1) * .7 + broad_variation(xz / 7.3 + 9.4) * .3);
	// Pools: warped noise a metre or three across.
	warp = (vec2(broad_variation(xz * .23 + 1.7), broad_variation(xz * .23 + 12.9)) - .5) * 3.2;
	vec2 w = xz + warp;
	round_pools = broad_variation(w * .42) * .72 + broad_variation(w * 1.37 + 4.1) * .28;
}
bool bc_pud_along(float track, float dist) { return bc_pud_detail > .5 && track * (1.0 - smoothstep(90.0, 130.0, dist)) > .01; }
// The most bc_pud_lain can make of that noise (broad_variation goes no higher than 1).
float bc_pud_most(float track, float dist, float zone, float round_pools) {
	bool along = bc_pud_along(track, dist);
	return (along ? .78 + .22 * round_pools : round_pools) * mix(.8, 1.0, zone) + zone * .05 - .05 + (along ? .1 * smoothstep(.35, .65, round_pools) + .1 : 0.0);
}
float bc_pud_lain(vec2 xz, float track, float dist, float zone, vec2 warp, float round_pools) {
	float pools = round_pools;
	float extra = 0.0;
	// On a road or a path: drawn out along it, thin ruts among them, more in its low edges.
	float lay_on = track * (1.0 - smoothstep(90.0, 130.0, dist));
	if (bc_pud_detail > .5 && lay_on > .01) {
		vec3 lay = bc_pud_lay(xz);
		float plain = smoothstep(.3, 1.4, length(lay.yz)) * lay_on;
		float way = atan(lay.z, lay.y + 1e-5) * .5 / .785398;
		float k = floor(way);
		float turn = smoothstep(.25, .75, way - k);
		vec2 l = vec2(.5);
		if (plain > .01) l = turn < .001 ? bc_pud_long(xz + warp * .45, k) : turn > .999 ? bc_pud_long(xz + warp * .45, k + 1.0)
			: mix(bc_pud_long(xz + warp * .45, k), bc_pud_long(xz + warp * .45, k + 1.0), turn);
		pools = mix(round_pools, l.x * .78 + round_pools * .22, plain);
		extra = lay.x * .1 * smoothstep(.35, .65, round_pools) * lay_on + (l.y - .5) * .2 * plain;
	}
	return pools * mix(.8, 1.0, zone) + zone * .05 - .05 + extra;
}
// The land's own dips (up to BC_PUD_DIPS either way): here against four points 3 m round (a plane cancels out);
// and its slope.
const float BC_PUD_DIPS = .22;
float bc_pud_dips(vec3 p, out float level_ok) {
	vec2 xz = p.xz;
	float d = 0.0;
	level_ok = 1.0;
	if (bc_pud_detail > .5) {
		float e = bc_pud_height(xz + vec2(3.0, 0.0));
		float wv = bc_pud_height(xz - vec2(3.0, 0.0));
		float n = bc_pud_height(xz + vec2(0.0, 3.0));
		float s = bc_pud_height(xz - vec2(0.0, 3.0));
		float ring = .25 * (e + wv + n + s);
		d = clamp((ring - p.y) / .3, -1.0, 1.0) * .22;
		float slope = length(vec2(e - wv, n - s)) / 6.0;
		level_ok = 1.0 - smoothstep(.06, .11, slope);
	}
	return d;
}
float bc_pud_field(vec3 p, float track, float dist, out float level_ok) {
	float zone; vec2 warp; float round_pools;
	bc_pud_noise(p.xz, zone, warp, round_pools);
	return bc_pud_lain(p.xz, track, dist, zone, warp, round_pools) + bc_pud_dips(p, level_ok);
}

// Pebbles a few centimetres across, scattered on dirt: 0..1.
float bc_pud_pebble(vec2 xz) {
	vec2 q = xz * 7.0;
	vec2 c = floor(q);
	vec3 r = tile_random(c + 71.0);
	float dist = length(fract(q) - (.25 + r.xy * .5));
	return step(.72, r.z) * smoothstep(.2 + r.z * .12, .1, dist);
}

// Rings from the drops: thin, fading with distance (fade 0..1), as many and as strong as it rains. A tilt
// of the water's normal.
vec2 bc_pud_rings(vec2 xz, float t, float rain, float fade) {
	vec2 sum = vec2(0.0);
	fade *= min(rain * 12.0, 1.0) * mix(.4, .95, rain);
	if (fade < .01) return sum;
	for (int i = 0; i < 4; i++) {
		float k = float(i);
		vec2 q = xz * (3.1 + k * .9) + k * 7.31;
		vec2 c = floor(q);
		vec3 r = tile_random(c + k * 31.0 + 5.0);
		float age = t * (.75 + r.z * .3) + r.z * 3.7 + k * .37;
		if (fract(floor(age) * .618 + r.x * 7.3 + r.y * 3.1) > rain * 1.3 + .03) continue;
		float phase = fract(age);
		vec2 d = fract(q) - (.2 + r.xy * .6);
		float len = length(d);
		float x = (len - phase * .5) * 45.0;
		if (abs(x) < 3.14159) sum += d / max(len, .001) * sin(x) * (1.0 - phase) * (1.0 - phase) * .28;
	}
	return sum * fade;
}

// The water's own slow stir (wind over it): a faint, drifting tilt, so the sky and the houses in it
// waver a little instead of the pool reading as one flat tinted sheet.
vec2 bc_pud_wind(vec2 xz, float t) {
	vec2 a = xz * .8 + vec2(t * .11, t * .07);
	vec2 b = xz * 2.3 - vec2(t * .19, -t * .13);
	return (vec2(broad_variation(a), broad_variation(a + 17.3)) - .5) * .07 + (vec2(broad_variation(b + 5.1), broad_variation(b + 29.7)) - .5) * .035;
}

// Rings where a hoof went in.
vec2 bc_pud_steps(vec2 xz) {
	vec2 sum = vec2(0.0);
	for (int i = 0; i < 8; i++) {
		vec4 st = bc_steps[i];
		float age = bc_step_clock - st.z;
		if (st.w <= 0.0 || age < 0.0 || age > 1.8) continue;
		vec2 d = xz - st.xy;
		float len = length(d);
		if (len > 1.2) continue;
		for (int j = 0; j < 2; j++) {
			float r = age * (.55 - float(j) * .2) + .05;
			float x = (len - r) * 28.0;
			if (abs(x) < 3.14159) sum += d / max(len, .001) * sin(x) * (1.0 - age / 1.8) * .22 * st.w;
		}
	}
	return sum;
}
"""

## The ground pass's gate: puddles may stand (and rims dry) after the ground's own wetness is gone.
const GATE_OLD := "\tif (season_snow_cover > .001 || season_leaf_litter > .001 || season_wetness > .001) {"
const GATE_NEW := "\tif (season_snow_cover > .001 || season_leaf_litter > .001 || season_wetness > .001 || (bc_puddles_on && (bc_pud_damp > .001 || bc_puddle_b.y > .001))) {"
const WET_OLD := "\t\tif (season_wetness > .001 && season_wet_surfaces && !s_probe) {"
const WET_NEW := "\t\tif ((season_wetness > .001 || (bc_puddles_on && (bc_pud_damp > .001 || bc_puddle_b.y > .001))) && season_wet_surfaces && !s_probe) {"
## The game's own puddles: from this line to the brace that closes it. (Its middle changes from game version to
## game version; it is kept as it stands, for when these puddles are off.)
const BLOCK_OPEN := "\t\t\tif (season_puddles && w_ground >= .35) {"
const BLOCK_NEW := """			if (bc_puddles_on) {
				// Better Clouds puddles (mods/better_clouds/puddles.gd).
				// The whole ground damp first (bc_puddle_b.y, rising with the rain before any water stands):
				// darker with a soft sheen, everywhere out to the horizon, on slopes too. The game's own wet
				// look (w_amount) counts toward it.
				float b_wet = clamp(bc_puddle_b.y, 0.0, 1.0) * (1.0 - s_cover) * (1.0 - .6 * max(s_forest, s_canopy));
				float b_wet_more = max(b_wet - w_amount, 0.0);
				ALBEDO *= mix(1.0, .68, b_wet_more);
				roughness = mix(roughness, min(roughness, .42), b_wet_more * .9);
				// What it is: the town's packed streets (22) keep that sheen; mud (paths, trails, banks)
				// stays rough however wet, and grass only a little less so (the game's own wet look had
				// both nearly as smooth as the water).
				float b_track = 0.0; float b_town = 0.0;
				for (int bi = 0; bi < 4; bi++) {
					float bw = bilerp ? weights[bi] : (bi == 3 ? 1.0 : 0.0);
					if (bw <= 0.0) continue;
					int bb = DECODE_BASE(control[bi]); int bo = DECODE_OVER(control[bi]); float bm = DECODE_BLEND(control[bi]);
					b_track += bw * mix(bc_pud_track_id(bb), bc_pud_track_id(bo), bm);
					b_town += bw * mix(bb == 22 ? 1.0 : 0.0, bo == 22 ? 1.0 : 0.0, bm);
				}
				float b_mud = clamp(b_track - b_town, 0.0, 1.0);
				float b_grass = clamp(gaea_grass_share, 0.0, 1.0) * (1.0 - clamp(b_track, 0.0, 1.0));
				float b_rough = mix(mix(0.0, .5, b_grass), .68, b_mud);
				roughness = max(roughness, b_rough * b_wet);
				float b_near = 1.0 - smoothstep(bc_pud_reach * .7, bc_pud_reach, v_vertex_xz_dist);
				bool b_skip = v_vertex.y > bc_pud_skip_above && all(greaterThan(v_vertex.xz, bc_pud_skip.xy)) && all(lessThan(v_vertex.xz, bc_pud_skip.zw));
				float b_keep = b_near * (1.0 - s_rock) * (1.0 - s_cover) * (1.0 - .7 * max(s_forest, s_canopy)) * (b_skip ? 0.0 : 1.0);
				if (b_keep > .001) b_keep *= bc_dry(v_vertex);
				// (Only where the field can come up to the water, or to the rims it leaves, is it worked out to the end:
				// after each step, how far over the lowest of those it might still get. Decided for four pixels at a
				// time, with fwidthCoarse to spare: the shore's softness, fwidth(b_d), needs all four.)
				bool b_reach = b_keep > .001 && bc_pud_damp > .001;
				float b_zone; vec2 b_warp; float b_round; float b_d; float b_fine; float b_full; float b_low; float b_more;
				if (b_reach) {
					// A ragged shore: finer bumps and grain on the field (faded out far off, where they'd shimmer).
					b_fine = 1.0 - smoothstep(25.0, 70.0, v_vertex_xz_dist);
					// The water level: from above the field's highest point (the first pools start as specks and
					// grow) down to .61 at full rain on bare ground (about a seventh of a road under water, in
					// pools apart from each other; mud holds a little more), .78 on grass, which soaks it up: only its deepest hollows.
					// Where water can't stand (a slope, rock, forest, the reach's edge) it stays out of reach.
					b_full = mix(mix(.565, .53, b_mud), .78, b_grass);
					b_low = max(1.35 - bc_pud_damp * (1.35 - b_full), b_full + .045) - .06;
					if (bc_pud_fill >= .002) b_low = min(b_low, max(1.35 - bc_pud_fill * (1.35 - b_full), b_full + .045) - .1 - v_vertex_xz_dist * .0008);
					b_more = BC_PUD_DIPS + .08 * b_fine + .001;
					bc_pud_noise(v_vertex.xz, b_zone, b_warp, b_round);
					float b_over = bc_pud_most(clamp(b_track, 0.0, 1.0), v_vertex_xz_dist, b_zone, b_round) + b_more - b_low;
					b_reach = b_over + 2.0 * fwidthCoarse(b_over) > 0.0;
				}
				if (b_reach) {
					b_d = bc_pud_lain(v_vertex.xz, clamp(b_track, 0.0, 1.0), v_vertex_xz_dist, b_zone, b_warp, b_round);
					float b_over = b_d + b_more - b_low;
					b_reach = b_over + 2.0 * fwidthCoarse(b_over) > 0.0;
				}
				if (b_reach) {
					float b_flat;
					b_d += bc_pud_dips(v_vertex, b_flat);
					if (b_fine > .01) b_d += ((broad_variation(v_vertex.xz * 2.3 + 7.7) - .5) * .11 + (broad_variation(v_vertex.xz * 6.4 + 2.9) - .5) * .05) * b_fine;
					// Level ground only (without the land's heights: its own normal, a little more lenient).
					b_keep *= bc_pud_detail > .5 ? b_flat : smoothstep(.97, .995, s_n.y);
					// (The last of it, a storm's, spills no further: the pools would run together.)
					float b_level = max(1.35 - bc_pud_fill * (1.35 - b_full), b_full + .045) + (1.0 - b_keep) * .6;
					float b_damp_level = max(1.35 - bc_pud_damp * (1.35 - b_full), b_full + .045) + (1.0 - b_keep) * .6;
					float b_stand = smoothstep(.15, .6, b_keep);
					// A soft shore, much wider with distance (a hard line far off looked stuck on).
					float b_soft = max(fwidth(b_d) * 2.5, .035 + v_vertex_xz_dist * .0012 + max(v_vertex_xz_dist - 12.0, 0.0) * .0008);
					float b_on = step(.002, bc_pud_fill);
					float b_water = smoothstep(b_level, b_level + b_soft, b_d) * b_on * b_stand * bc_far_left(v_vertex_xz_dist);
					// Soaked ground round the water (a little darker than the damp ground, wider far off), and
					// where it stood (drying last): it fades into the damp ground, no line round it.
					float b_edge = smoothstep(b_level - .1 - v_vertex_xz_dist * .0008, b_level + b_soft * .5, b_d) * b_on * b_stand;
					float b_mem = smoothstep(b_damp_level - .06, b_damp_level + .02, b_d);
					float b_rim = max(b_edge, b_mem * .6) * (1.0 - b_water) * b_keep;
					ALBEDO *= mix(1.0, mix(.78, .86, b_grass), b_rim);
					roughness = mix(roughness, max(min(roughness, .3), b_rough * .85), b_rim);
					if (b_water > .001) {
						float b_deep = clamp((b_d - b_level) / mix(.15, .08, b_track), 0.0, 1.0);
						// Pebbles and clods through the shallows (dirt), tufts on grass.
						float b_peb = bc_pud_pebble(v_vertex.xz) * (1.0 - b_grass * .6) * (1.0 - smoothstep(.0, .5, b_deep));
						float b_tuft = b_grass * smoothstep(.55, .8, broad_variation(v_vertex.xz * 3.1 + 2.3)) * (1.0 - smoothstep(.1, .8, b_deep));
						b_water *= 1.0 - max(b_peb, b_tuft);
						ALBEDO = mix(ALBEDO, ALBEDO * .7, max(b_peb, b_tuft) * smoothstep(0.0, .05, b_d - b_level));
						// Water: the wet bottom seen through it (a little darker in the deep middles, never black);
						// the sky does the rest, as much as the sky gives (bc_puddle_b.x): bright at a low angle.
						vec3 b_bottom = ALBEDO * mix(.8, .55, b_deep);
						// (Looking down into a street's pool: a touch of the mud on its bottom.)
						b_bottom *= mix(vec3(1.0), vec3(1.22, 1.06, .88), b_town * smoothstep(.4, .9, normalize(CAMERA_POSITION_WORLD - v_vertex).y));
						ALBEDO = mix(ALBEDO, b_bottom, b_water);
						float b_mirror = b_water * b_water;
						// Mud's shallows are thick brown water, dull and rough: only its pools' middles mirror.
						// On grass the water is just a darker, wetter patch under the blades.
						float b_core = mix(1.0, smoothstep(.25, .7, b_deep), b_mud) * (1.0 - .85 * b_grass);
						// (A film here and there: some of it a touch duller.)
						float b_film = smoothstep(.45, .8, broad_variation(v_vertex.xz * .35 + 4.2)) * .08;
						roughness = mix(roughness, mix(mix(.3, .5, 1.0 - b_core), .02 + b_film, b_mirror * b_core), b_water);
						float b_hidden = bc_hidden(v_vertex, CAMERA_POSITION_WORLD);
						float b_sky = bc_shine(v_vertex, CAMERA_POSITION_WORLD, b_hidden) * mix(.25, 1.0, b_core);
						RADIANCE = bc_sky_dim(v_vertex, CAMERA_POSITION_WORLD, v_vertex_xz_dist, b_water, b_hidden);
						vec2 b_ripple = bc_pud_rings(v_vertex.xz, TIME, bc_pud_rain, 1.0 - smoothstep(6.0, 28.0, v_vertex_xz_dist))
							+ bc_pud_steps(v_vertex.xz) + bc_pud_wind(v_vertex.xz, TIME) * (1.0 - smoothstep(15.0, 60.0, v_vertex_xz_dist));
						mat.normal_rough.xz = mix(mat.normal_rough.xz, b_ripple, b_water);
						mat.normal_rough.y = mix(mat.normal_rough.y, 1.0, b_water);
						// (SPECULAR = 1 - a: sqrt(k / 8) shows k of the sky at a low angle.)
						mat.normal_rough.a = mix(mat.normal_rough.a, 1.0 - sqrt(b_sky / 8.0), b_water);
						mat.normal_map_depth = mix(mat.normal_map_depth, 1.0, b_water);
						mat.albedo_height.a = mix(mat.albedo_height.a, 1.0, b_water);
						NORMAL = normalize(mix(NORMAL, mat3(VIEW_MATRIX) * vec3(0.0, 1.0, 0.0), b_mirror));
						// The scene in it (REFLECT_END): at most half in the deep middles of pools (some pools
						// murkier than others), a sixth in the shallows of a street's, none in mud's shallows or
						// on grass; always a little blurred, and broken up more by the rings.
						float b_open = smoothstep(.0, .6, b_deep);
						float b_murk = mix(.65, 1.0, smoothstep(.3, .7, broad_variation(v_vertex.xz * .13 + 6.1)));
						bc_rk = b_mirror * mix(.16, .5, b_open) * b_murk * b_core;
						bc_rb = mix(.014, .005, b_open * (1.0 - b_grass));
						bc_rr = b_ripple * 1.7;
						bc_rw = b_water * (1.0 - b_grass);
					}
				}
			} else """


const STORED_OLD := "if (CAMERA_VISIBLE_LAYERS != SEASON_PROBE_LAYERS && gs_read("
const STORED_NEW := "if (CAMERA_VISIBLE_LAYERS != SEASON_PROBE_LAYERS && !(bc_puddles_on && (bc_pud_damp > .001 || bc_puddle_b.y > .001)) && gs_read("

## In the mirror's own picture (its camera, at bc_refl.z, is the one drawing), no land under the mirror:
## a creek's bank by a bridge, Canterlot's land under its streets, would stand between it and the water.
## (What an oblique near plane would do; only the mirror's camera stands at that height.)
const TERRAIN_CLIP := """	if (bc_refl.x > 0.0 && abs(CAMERA_POSITION_WORLD.y - bc_refl.z) < .01 && v_vertex.y < bc_refl_clip - .03) discard;
"""


## The land's shader code with puddles, or "" when it differs from what this expects.
static func patch_terrain(code: String) -> String:
	if code.count(GATE_OLD) != 1 or code.count(WET_OLD) != 1 or code.count(BLOCK_OPEN) != 1: return ""
	if not code.contains("gaea_grass_share") or not code.contains("_height_maps"): return ""
	code = code.replace("void fragment() {", TERRAIN_HEAD + "void fragment() {\n" + TERRAIN_CLIP + "\tfloat bc_rk = 0.0;\n\tfloat bc_rw = 0.0;\n\tfloat bc_rb = 0.0;\n\tvec2 bc_rr = vec2(0.0);")
	code = code.replace(GATE_OLD, GATE_NEW).replace(WET_OLD, WET_NEW).replace(BLOCK_OPEN, BLOCK_NEW + BLOCK_OPEN.strip_edges())
	# Game 0.5 keeps the ground's finished look in pictures (ground_store.gd) and works it out in full only while its own
	# wetness lasts. These puddles and the damp ground outlast that: until they are gone, the full sums.
	if code.contains("gs_read("):
		if code.count(STORED_OLD) != 1: return ""
		code = code.replace(STORED_OLD, STORED_NEW)
	var end := fragment_end(code)
	if end < 0: return ""
	return code.substr(0, end) + REFLECT_END + code.substr(end)


## Where fragment()'s closing brace is, or -1.
static func fragment_end(code: String) -> int:
	var f := code.find("void fragment()")
	if f < 0: return -1
	var depth := 0
	for i in range(code.find("{", f), code.length()):
		var c := code[i]
		if c == "{": depth += 1
		elif c == "}":
			depth -= 1
			if depth == 0: return i
	return -1


## Paved stone (Canterlot's streets, Ponyville's flagstones): their materials have no wet look. While
## the ground is wet each takes a copy of its own shader with the wet look in it (wet_copy; put back
## when dry). STONE_MUL / STONE_ADD, two passes over it, are kept for a material that can't be copied.
const STONE_HELPERS := """
// Better Clouds (mod): wet stone and puddles (mods/better_clouds/puddles.gd).
global uniform vec4 bc_puddle;
global uniform vec4 bc_puddle_b;
global uniform float bc_step_clock;
""" + REFLECT_GLOBALS + """
uniform vec4 bc_steps[8];
float bc_hash(vec2 c) {
	uvec2 u = uvec2(ivec2(c));
	uint h = (u.x * 1597334677u) ^ (u.y * 3812015801u);
	h ^= h >> 15u; h *= 2246822519u; h ^= h >> 13u;
	return float(h & 65535u) / 65535.0;
}
float bc_vn(vec2 p) {
	vec2 c = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(bc_hash(c), bc_hash(c + vec2(1, 0)), f.x), mix(bc_hash(c + vec2(0, 1)), bc_hash(c + vec2(1, 1)), f.x), f.y);
}
// Thin, faint rings from the drops (fade 0..1 with distance).
vec2 bc_rings(vec2 xz, float t, float rain, float fade) {
	vec2 sum = vec2(0.0);
	fade *= min(rain * 12.0, 1.0) * mix(.4, .95, rain);
	if (fade < .01) return sum;
	for (int i = 0; i < 4; i++) {
		float k = float(i);
		vec2 p = xz * (3.1 + k * .9) + k * 7.31;
		vec2 c = floor(p) + k * 31.0;
		vec3 r = vec3(bc_hash(c), bc_hash(c + 17.0), bc_hash(c + 43.0));
		float age = t * (.75 + r.z * .3) + r.z * 3.7 + k * .37;
		if (fract(floor(age) * .618 + r.x * 7.3 + r.y * 3.1) > rain * 1.3 + .03) continue;
		float phase = fract(age);
		vec2 d = fract(p) - (.2 + r.xy * .6);
		float len = length(d);
		float x = (len - phase * .5) * 45.0;
		if (abs(x) < 3.14159) sum += d / max(len, .001) * sin(x) * (1.0 - phase) * (1.0 - phase) * .28;
	}
	return sum * fade;
}
vec2 bc_step_rings(vec2 xz) {
	vec2 sum = vec2(0.0);
	for (int i = 0; i < 8; i++) {
		vec4 st = bc_steps[i];
		float age = bc_step_clock - st.z;
		if (st.w <= 0.0 || age < 0.0 || age > 1.8) continue;
		vec2 d = xz - st.xy;
		float len = length(d);
		if (len > 1.2) continue;
		for (int j = 0; j < 2; j++) {
			float r = age * (.55 - float(j) * .2) + .05;
			float x = (len - r) * 28.0;
			if (abs(x) < 3.14159) sum += d / max(len, .001) * sin(x) * (1.0 - age / 1.8) * .22 * st.w;
		}
	}
	return sum;
}

// The pool field here (deeper higher), with a ragged edge near by.
float bc_field(vec2 xz, float dist) {
	// (Laid stone sheds its water: small, shallow pools a stride or two across, gathered in some stretches, damp
	// stone between them. Not the wide ones of a dirt road.)
	float zone = smoothstep(.3, .75, bc_vn(xz / 8.0 + 5.3));
	vec2 w = xz + (vec2(bc_vn(xz * .45 + 1.1), bc_vn(xz * .45 + 9.7)) - .5) * 1.6;
	float d = (bc_vn(w * .95) * .62 + bc_vn(w * 2.7 + 3.3) * .38) * mix(.82, 1.0, zone) + zone * .04 - .03;
	float fine = 1.0 - smoothstep(25.0, 70.0, dist);
	if (fine > .01) d += ((bc_vn(xz * 2.6 + 4.4) - .5) * .1 + (bc_vn(xz * 7.1 + 1.9) - .5) * .05) * fine;
	return d;
}
// From above the field's top (pools start as specks and grow) to where they cover about a quarter at full rain.
float bc_level() { return 1.1 - bc_puddle.x * .69; }
// The water's own slow stir (wind over it): a faint, drifting tilt.
vec2 bc_wind(vec2 xz, float t) {
	vec2 a = xz * .8 + vec2(t * .11, t * .07);
	vec2 b = xz * 2.3 - vec2(t * .19, -t * .13);
	return (vec2(bc_vn(a), bc_vn(a + 17.3)) - .5) * .07 + (vec2(bc_vn(b + 5.1), bc_vn(b + 29.7)) - .5) * .035;
}
"""

const STONE_COMMON := STONE_HELPERS + """
uniform bool bc_debug = false;
varying vec3 bc_p;
varying vec3 bc_n;

void vertex() {
	// (A centimetre up: drawn over the stone itself, not into it.)
	VERTEX += NORMAL * .012;
	bc_p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	bc_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
"""

## The wet look inside the stone's own shader (end of its fragment()): opaque, so the screen's
## reflections take it (houses and lamps in the pools), no second layer to flicker over the stone, and
## the rings shape the stone's own surface. The whole street darkens and takes a soft sheen as it gets damp, and
## the pools grow out of that. First %s: the line that finds the joints (_seams), or ""; the second flattens the normal
## map under water, but not in the shallows, or "".
const STONE_INLINE := """
	{
		// Better Clouds: damp, shining stone everywhere, small pools in its low spots, rings while it rains.
		vec3 bc_wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		vec3 bc_wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		float bc_up = smoothstep(.82, .96, bc_wn.y);
		float bc_dist = length(bc_wp - CAMERA_POSITION_WORLD);
		float bc_wet = clamp(max(bc_puddle_b.y, bc_puddle.y), 0.0, 1.0) * bc_puddle.w;
		float bc_d = bc_field(bc_wp.xz, bc_dist);
		float bc_lv = bc_level();
		float bc_soft = max(fwidth(bc_d) * 2.5, .11 + bc_dist * .0012);
		// The joints between the stones (0 on a stone's top, 1 in a joint; 0 all over where the paving doesn't tell).
		float bc_joint = 0.0;
%s		// Water runs into them first, and a pool's edge fingers out along them; the stones' tops stand out of the shallows.
		bc_d += .13 * bc_joint;
		float bc_has = step(.002, bc_puddle.x) * bc_up * bc_puddle.w * (1.0 - smoothstep(160.0, 220.0, bc_dist)) * bc_dry(bc_wp);
		// From damp through a film to a pool, with no line between them.
		float bc_water = smoothstep(bc_lv - bc_soft * .4, bc_lv + bc_soft, bc_d) * bc_has * bc_far_left(bc_dist);
		float bc_deep = smoothstep(bc_lv + bc_soft * .2, bc_lv + bc_soft * 1.5, bc_d) * bc_has;
		float bc_soaked = smoothstep(bc_lv - .28, bc_lv + bc_soft * .4, bc_d) * bc_has;
		// Damp: the whole stone darker and a little deeper in colour, unevenly, darkest in the joints and round the pools.
		float bc_patch = smoothstep(.2, .8, bc_vn(bc_wp.xz * .7 + 8.3) * .55 + bc_vn(bc_wp.xz * 2.3 + 2.7) * .45);
		float bc_damp = bc_wet * mix(.7, 1.0, bc_up);
		float bc_lum = dot(ALBEDO, vec3(.3, .55, .15));
		ALBEDO = max(mix(vec3(bc_lum), ALBEDO, 1.0 + .25 * bc_damp), vec3(0.0));
		ALBEDO *= mix(1.0, mix(.62, .42, bc_patch) * mix(1.0, .75, bc_joint), bc_damp) * mix(1.0, bc_refl.x > 0.0 ? .84 : .94, max(bc_soaked, bc_water));
		// (Under standing water: darker still, the stones and joints seen through it. Less so without the scene's
		// reflections: with nothing in them the pools were only dark smudges.)
		ALBEDO = mix(ALBEDO, mix(ALBEDO, vec3(dot(ALBEDO, vec3(.3, .55, .15))), .2) * (bc_refl.x > 0.0 ? .66 : .86), bc_deep);
		float bc_mirror = bc_water * mix(.55, .96, bc_deep);
		// The damp stone's soft sheen, a little smoother here than there; the pools' smooth face.
		float bc_sheen = bc_wet * bc_up;
		ROUGHNESS = mix(mix(ROUGHNESS, min(ROUGHNESS, mix(.32, .12, bc_patch)), bc_sheen), mix(.2, .04, bc_deep), bc_water);
		float bc_hide = bc_water > .02 ? bc_hidden(bc_wp, CAMERA_POSITION_WORLD) : 0.0;
		// (Wet stone shines more than still water looked down into: its film catches the light at every tilt.)
		SPECULAR = mix(SPECULAR, sqrt(bc_shine(bc_wp, CAMERA_POSITION_WORLD, bc_hide) / 8.0) * mix(1.9, 1.0, bc_mirror), max(bc_water, bc_sheen));
		if (max(bc_water, bc_sheen) > .001) RADIANCE = bc_sky_dim(bc_wp, CAMERA_POSITION_WORLD, bc_dist, max(bc_water, bc_sheen), bc_hide);
		vec2 bc_ring = bc_rings(bc_wp.xz, TIME, bc_puddle.z, 1.0 - smoothstep(6.0, 28.0, bc_dist)) + bc_step_rings(bc_wp.xz)
			+ bc_wind(bc_wp.xz, TIME) * (1.0 - smoothstep(15.0, 60.0, bc_dist));
		// (Its face takes something of the stones under it until it is deep.)
		vec3 bc_nw = normalize(mix(bc_wn, vec3(0.0, 1.0, 0.0), bc_mirror) + vec3(bc_ring.x, 0.0, bc_ring.y) * bc_water);
		NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(bc_nw, 0.0)).xyz, bc_mirror));
%s		// What stands round it shows in the water; faintly in the damp stones too, each turned a little its own way, so
		// broken up and smeared.
		float bc_near = 1.0 - smoothstep(10.0, 40.0, bc_dist);
		vec2 bc_tilt = (vec2(bc_vn(bc_wp.xz * 8.3 + 6.1), bc_vn(bc_wp.xz * 8.3 + 21.9)) * .5
			+ vec2(bc_vn(bc_wp.xz * 27.0 + 3.7), bc_vn(bc_wp.xz * 27.0 + 13.3)) * .5 - .5) * 1.3 * bc_near * (1.0 - bc_mirror) * vec2(.45, 1.0);
		float bc_rk = max(bc_mirror * mix(.8, 1.0, bc_deep), mix(.5, .95, bc_patch) * bc_sheen);
		float bc_rb = mix(.03, .001, bc_mirror);
		vec2 bc_rr = bc_ring * bc_water + bc_tilt;
		float bc_rw = max(bc_water, .95 * bc_sheen);
""" + REFLECT_END + """
	}
"""

## The fallback: two passes over the stone (the material's next_pass, taken off when dry), both from
## the global bc_puddle (fill, damp, rain, on) and bc_puddle_b (sky, dampness) set by main.gd:
## - STONE_MUL darkens the stone under it: damp everywhere, soaked round the pools, the bottom through
##   the water (never black). (A copy of the screen redrawn over it had come out brighter than the stone.)
## - STONE_ADD (black, lit) adds only the light off the wet surface: a soft sheen on damp stone, the
##   sky's mirror in the pools, rings while it rains.
const STONE_MUL := """
shader_type spatial;
render_mode blend_mul, unshaded, depth_draw_never, cull_back, fog_disabled;
""" + STONE_COMMON + """
void fragment() {
	float up = smoothstep(.82, .96, bc_n.y);
	float dist = length(bc_p - CAMERA_POSITION_WORLD);
	float on = bc_puddle.w * (1.0 - smoothstep(200.0, 260.0, dist));
	float wet = clamp(max(bc_puddle_b.y, bc_puddle.y), 0.0, 1.0) * on;
	float d = bc_field(bc_p.xz, dist);
	float level = bc_level();
	float soft = max(fwidth(d) * 2.5, .035 + dist * .0012);
	float has = step(.002, bc_puddle.x) * up * on * (1.0 - smoothstep(160.0, 220.0, dist));
	float water = smoothstep(level, level + soft, d) * has;
	float soaked = smoothstep(level - .1 - dist * .0008, level + soft * .5, d) * has;
	ALBEDO = vec3(mix(1.0, .7, wet * mix(.7, 1.0, up)) * mix(1.0, .85, max(soaked, water)) * mix(1.0, .8, water));
	if (bc_debug) ALBEDO = vec3(1.0 - water, 1.0 - .5 * wet, 1.0 - water);
}
"""

const STONE_ADD := """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_back, diffuse_burley, specular_schlick_ggx, fog_disabled;
""" + STONE_COMMON + """
void fragment() {
	float up = smoothstep(.82, .96, bc_n.y);
	float dist = length(bc_p - CAMERA_POSITION_WORLD);
	float on = bc_puddle.w * (1.0 - smoothstep(200.0, 260.0, dist));
	float wet = clamp(max(bc_puddle_b.y, bc_puddle.y), 0.0, 1.0) * on;
	vec2 xz = bc_p.xz;
	float d = bc_field(xz, dist);
	float level = bc_level();
	float soft = max(fwidth(d) * 2.5, .035 + dist * .0012);
	float water = smoothstep(level, level + soft, d) * step(.002, bc_puddle.x) * up * on * (1.0 - smoothstep(160.0, 220.0, dist));
	float mirror = water * water;
	ALBEDO = vec3(0.0);
	// The sheen of damp stone (a dull, faint one), the water's mirror (as much of the sky as it gives).
	ROUGHNESS = mix(.42, mix(.3, .02, mirror), water);
	float hidden = water > .001 ? bc_hidden(bc_p, CAMERA_POSITION_WORLD) : 0.0;
	float sky = bc_shine(bc_p, CAMERA_POSITION_WORLD, hidden);
	RADIANCE = bc_sky_dim(bc_p, CAMERA_POSITION_WORLD, dist, water, hidden);
	SPECULAR = mix(.5 * wet * up, sqrt(sky / 8.0), water);
	vec2 ring = (bc_rings(xz, TIME, bc_puddle.z, 1.0 - smoothstep(6.0, 28.0, dist)) + bc_step_rings(xz) + bc_wind(xz, TIME) * (1.0 - smoothstep(15.0, 60.0, dist))) * water;
	vec3 n_w = normalize(mix(bc_n, vec3(0.0, 1.0, 0.0), mirror) + vec3(ring.x, 0.0, ring.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_w, 0.0)).xyz);
	if (bc_debug) { SPECULAR = 0.0; }
}
"""

## Where paved stone is (its meshes are looked for under these while wet).
const STONE_ROOTS := ["/root/Main/Zones/HorsevilleTown/MergedStone", "/root/Main/Zones/WorldTerrain/Cantertown"]


static func stone_material(mat: Material) -> bool:
	if mat is StandardMaterial3D: return mat.resource_name in ["Cobbles", "Pavers"]
	if mat is ShaderMaterial:
		var sh: Shader = (mat as ShaderMaterial).shader
		if sh == null: return false
		# (While the ground is wet or snowy the game's seasons put their own copy of Canterlot's paving
		# in its place, same name: that's the one drawn.)
		return sh.resource_path.ends_with("/flagstone.gdshader") or (sh.resource_path.contains("/world/seasons/materials/") and mat.resource_name in ["Cobbles", "Pavers"])
	return false


## A copy of a paving material with the wet look in its own shader (STONE_INLINE), its parameters
## copied over, or null when its shader can't be read or has no fragment() to add to.
static func wet_copy(mat: Material) -> ShaderMaterial:
	var code := ""
	if mat is ShaderMaterial and (mat as ShaderMaterial).shader != null:
		code = (mat as ShaderMaterial).shader.code
	elif mat is BaseMaterial3D:
		code = base_code(mat as BaseMaterial3D)
	var patched := patch_stone(code)
	if patched == "": return null
	var sh := Shader.new()
	sh.code = patched
	var out := ShaderMaterial.new()
	out.shader = sh
	for u: Dictionary in sh.get_shader_uniform_list():
		var name := StringName(u.get("name", ""))
		if str(name).begins_with("bc_"): continue
		if mat is ShaderMaterial:
			var value: Variant = (mat as ShaderMaterial).get_shader_parameter(name)
			if value != null: out.set_shader_parameter(name, value)
	if mat is BaseMaterial3D:
		var b := mat as BaseMaterial3D
		out.set_shader_parameter(&"albedo", b.albedo_color)
		out.set_shader_parameter(&"roughness", b.roughness)
		out.set_shader_parameter(&"metallic", b.metallic)
		out.set_shader_parameter(&"specular", b.metallic_specular)
		out.set_shader_parameter(&"uv1_scale", b.uv1_scale)
		out.set_shader_parameter(&"uv1_offset", b.uv1_offset)
		if b.albedo_texture != null: out.set_shader_parameter(&"texture_albedo", b.albedo_texture)
		if b.normal_enabled and b.normal_texture != null:
			out.set_shader_parameter(&"texture_normal", b.normal_texture)
			out.set_shader_parameter(&"normal_scale", b.normal_scale)
	out.render_priority = mat.render_priority
	out.resource_name = mat.resource_name + " (wet)"
	return out


## A plain StandardMaterial3D's look as shader code (Godot doesn't hand its own to scripts): colour and
## texture, normal map, roughness, metallic and specular, UV scale and offset. "" for anything else
## (transparent, unshaded, triplanar, vertex colours, other maps), which keeps the two passes instead.
static func base_code(b: BaseMaterial3D) -> String:
	if b.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or b.shading_mode != BaseMaterial3D.SHADING_MODE_PER_PIXEL: return ""
	if b.uv1_triplanar or b.vertex_color_use_as_albedo or b.roughness_texture != null or b.metallic_texture != null: return ""
	if b.emission_enabled or b.ao_enabled or b.detail_enabled or b.heightmap_enabled or b.rim_enabled or b.clearcoat_enabled: return ""
	if b.diffuse_mode != BaseMaterial3D.DIFFUSE_BURLEY or b.specular_mode != BaseMaterial3D.SPECULAR_SCHLICK_GGX: return ""
	var cull: String = ["cull_back", "cull_front", "cull_disabled"][b.cull_mode]
	var filter: String = ["filter_nearest", "filter_linear", "filter_nearest_mipmap", "filter_linear_mipmap", "filter_nearest_mipmap_anisotropic", "filter_linear_mipmap_anisotropic"][clampi(b.texture_filter, 0, 5)]
	var rep := "repeat_enable" if b.texture_repeat else "repeat_disable"
	var normal := b.normal_enabled and b.normal_texture != null
	var code := "shader_type spatial;\nrender_mode blend_mix, depth_draw_opaque, %s, diffuse_burley, specular_schlick_ggx;\n" % cull
	code += "uniform vec4 albedo : source_color;\nuniform sampler2D texture_albedo : source_color, %s, %s;\n" % [filter, rep]
	code += "uniform float roughness;\nuniform float metallic;\nuniform float specular;\nuniform vec3 uv1_scale;\nuniform vec3 uv1_offset;\n"
	if normal: code += "uniform sampler2D texture_normal : hint_roughness_normal, %s, %s;\nuniform float normal_scale;\n" % [filter, rep]
	code += "void vertex() {\n\tUV = UV * uv1_scale.xy + uv1_offset.xy;\n}\n"
	code += "void fragment() {\n\tvec4 albedo_tex = texture(texture_albedo, UV);\n\tALBEDO = albedo.rgb * albedo_tex.rgb;\n"
	code += "\tMETALLIC = metallic;\n\tSPECULAR = specular;\n\tROUGHNESS = roughness;\n"
	if normal: code += "\tNORMAL_MAP = texture(texture_normal, UV).rgb;\n\tNORMAL_MAP_DEPTH = normal_scale;\n"
	code += "}\n"
	return code


## The line that lets the pools into the seams: the paving's texture is darker there than on average (its
## smallest mip). "" for paving without a colour texture we know how it is read.
static func _seams(code: String) -> String:
	var tex := ""
	var at := ""
	if code.contains("texture(texture_albedo, base_uv)") : tex = "texture_albedo"; at = "base_uv"
	elif code.contains("texture(texture_albedo, UV)"): tex = "texture_albedo"; at = "UV"
	elif code.contains("texture(albedo_texture, p.xz)"): tex = "albedo_texture"; at = "p.xz"
	if tex == "": return ""
	return "\t\tbc_joint = 1.0 - smoothstep(.42, .62, dot(texture(%s, %s).rgb, vec3(.3, .55, .15)) / max(dot(textureLod(%s, vec2(.5), 16.0).rgb, vec3(.3, .55, .15)), .001));\n" % [tex, at, tex]


## The shader's code with STONE_HELPERS after its render_mode (or shader_type) line and STONE_INLINE at
## the end of its fragment(), or "" when it has none.
static func patch_stone(code: String) -> String:
	if code == "" or code.contains("bc_puddle"): return ""
	var f := code.find("void fragment()")
	if f < 0: return ""
	var open := code.find("{", f)
	var depth := 0
	var end := -1
	for i in range(open, code.length()):
		var c := code[i]
		if c == "{": depth += 1
		elif c == "}":
			depth -= 1
			if depth == 0: end = i; break
	if end < 0: return ""
	var flat := "\t\tNORMAL_MAP = mix(NORMAL_MAP, vec3(.5, .5, 1.0), bc_mirror);\n" if code.substr(open, end - open).contains("NORMAL_MAP") else ""
	code = code.substr(0, end) + STONE_INLINE % [_seams(code), flat] + code.substr(end)
	var at := code.find("render_mode")
	if at < 0: at = code.find("shader_type")
	if at < 0: return ""
	var line_end := code.find("\n", at)
	if line_end < 0: return ""
	return code.substr(0, line_end + 1) + STONE_HELPERS + code.substr(line_end + 1)
