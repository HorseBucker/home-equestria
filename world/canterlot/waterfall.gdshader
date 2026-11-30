// Canterlot's waterfalls (tools/town_planner/canterlot/blockout_meshes.py): white water streaming down a sheet.
// UV.y runs 0 at a fall's lip to 1 at its foot; a sheet whose UV.y is offset by 2 is an overflow pouring on down into
// the air below the city, which thins out and fades before its foot instead of landing.
shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_opaque, unshaded, fog_disabled;

uniform vec4 water_col : source_color = vec4(0.78, 0.9, 1.0, 1.0);
uniform vec4 foam_col : source_color = vec4(0.97, 0.99, 1.0, 1.0);
uniform float speed = 0.9;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float t = UV.y;
	bool overflow = t > 1.5;
	if (overflow) t -= 2.0;
	// streaks running down: stretched noise scrolling with time, faster lower down (the water speeds up)
	vec2 q = vec2(UV.x * 7.0, t * 2.5 - TIME * speed * (1.0 + t));
	float streak = noise(q * vec2(1.0, 0.25)) * 0.6 + noise(q * vec2(2.3, 0.6)) * 0.4;
	vec3 col = mix(water_col.rgb, foam_col.rgb, smoothstep(0.45, 0.8, streak));
	float edge = smoothstep(0.0, 0.12, UV.x) * smoothstep(1.0, 0.88, UV.x);
	float a = mix(0.55, 0.92, streak) * edge;
	if (overflow) a *= 1.0 - smoothstep(0.3, 1.0, t);       // into the air: thins out
	else col = mix(col, foam_col.rgb, smoothstep(0.85, 1.0, t)); // its foot: foam
	ALBEDO = col;
	ALPHA = a;
}
