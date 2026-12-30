shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// The flame of a thruster (Thrusters). A cone of height 1 that starts at the nozzle and points along +Y.

instance uniform float heat = 1.0;      // 0 out .. 1 full
instance uniform float seed = 0.0;

varying float along;                    // 0 nozzle .. 1 tip

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 4375.5); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3. - 2. * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	along = VERTEX.y + .5;
	VERTEX.xz *= 1. + 1.1 * sin(min(along * 2.6, 3.1416)) * heat;      // the jet swells behind the nozzle
	VERTEX.xz += (vec2(noise(vec2(TIME * 23. + seed, along * 3.)), noise(vec2(TIME * 27., along * 3. + seed))) - .5) * .9 * along;
	VERTEX.y = along;
}

void fragment() {
	// Looking into the jet from behind, its walls are edge-on. They must not vanish then.
	float wall = mix(.45, 1., smoothstep(.1, .9, abs(dot(normalize(NORMAL), VIEW))));
	float lick = noise(vec2(UV.x * 8. + seed * 7., along * 5. - TIME * 21.));
	float body = smoothstep(along * .95, along * .95 + .35, lick + .30) * (1. - along * along);
	vec3 c = mix(vec3(1., .80, .48), vec3(1., .33, .06), smoothstep(.0, .55, along));
	c = mix(c, vec3(.35, .70, 1.), (1. - smoothstep(.0, .16, along)) * .6);      // blue where the fuel burns cleanest
	ALBEDO = c * body * wall * heat * 2.6;
}
