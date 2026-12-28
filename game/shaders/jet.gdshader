shader_type spatial;
render_mode cull_disabled, blend_mix, depth_draw_never, shadows_disabled, specular_schlick_ggx;
// Water thrown by the fountain. UV.x across the ribbon, UV.y along the stream (0 nozzle .. 1 end), UV2.x = seed.
uniform float flow = 0.0;       // 0 dry .. 1 full

varying float seed;

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 4375.5); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3. - 2. * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	seed = UV2.x;
	float pulse = flow * (.93 + .07 * sin(TIME * 1.7 + seed * 6.));
	VERTEX.y *= pulse;
	VERTEX.xz += (vec2(noise(vec2(TIME * 3. + seed * 9., UV.y * 4.)), noise(vec2(TIME * 3.3, UV.y * 4. + seed * 7.))) - .5) * .22 * UV.y;
}

void fragment() {
	float edge = 1. - abs(UV.x * 2. - 1.);
	float s = noise(vec2(UV.x * 5. + seed * 31., UV.y * 11. - TIME * 5.));
	s = mix(s, noise(vec2(UV.x * 13. + seed * 11., UV.y * 30. - TIME * 11.)), .5);
	float breakup = smoothstep(UV.y * .62, UV.y * .62 + .3, s + .14);   // solid at the nozzle, drops at the end
	ALBEDO = vec3(.86, .93, .97);
	ROUGHNESS = .15;
	NORMAL = normalize(mix(NORMAL, VIEW, .5));
	ALPHA = clamp(smoothstep(0., .45, edge) * breakup * (.75 - .35 * UV.y) * smoothstep(0., .1, flow), 0., 1.);
}
