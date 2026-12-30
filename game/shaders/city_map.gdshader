shader_type canvas_item;
// The drawn city map (ui/city_map.gd): ground, water, healing, trash and district borders, seen from above.
// Every texture covers the world square, like heal_map.

global uniform sampler2D heal_map : filter_linear, repeat_disable;
global uniform float heal_constant;
global uniform vec4 world_rect;

uniform sampler2D control : filter_linear, repeat_disable;  // CityDef.ground()
uniform sampler2D terrain : filter_linear, repeat_disable;  // height above the water, m
uniform sampler2D trash : filter_linear, repeat_disable;    // 0 clean .. 1 and up: mountain
uniform sampler2D owner_a : filter_linear, repeat_disable;  // one channel per district: 1 where it owns the ground
uniform sampler2D owner_b : filter_linear, repeat_disable;  // districts 5 to 8
uniform vec4 view;              // x, z, width, depth of what the map shows, m
uniform vec4 bounds;            // the same for where the player can go
uniform float alive;            // healing of the whole city
uniform float restored[8];      // 1 = this district is restored
uniform int here = -1;          // the player's district
uniform vec3 water : source_color = vec3(.05, .22, .30);

vec2 to_uv(vec2 p) { return (p - world_rect.xy) / world_rect.zw; }

// How strongly each district holds a place, without the 2 m steps.
void owners(vec2 p, out vec4 a, out vec4 b) {
	a = vec4(0.);
	b = vec4(0.);
	for (int j = -1; j <= 1; j++)
		for (int i = -1; i <= 1; i++) {
			vec2 uv = to_uv(p + vec2(float(i), float(j)) * 2.);
			a += texture(owner_a, uv) / 9.;
			b += texture(owner_b, uv) / 9.;
		}
}

// Blur away the 2 m cells. The root keeps the last few pieces visible.
float density(vec2 p) {
	float s = 0.;
	for (int j = -1; j <= 1; j++)
		for (int i = -1; i <= 1; i++)
			s += texture(trash, to_uv(p + vec2(float(i), float(j)) * 1.7)).r * (i == 0 && j == 0 ? 2. : 1.);
	return sqrt(min(s / 10., 1.));
}

void fragment() {
	vec2 p = view.xy + UV * view.zw;
	float px = fwidth(p.x);      // metres per pixel
	float heal = heal_constant >= 0. ? heal_constant : texture(heal_map, to_uv(p)).r;
	vec3 g = texture(control, to_uv(p)).rgb;
	float soil = clamp(1. - g.r - g.g - g.b, 0., 1.);
	vec3 col = (g.r * mix(vec3(.115, .118, .125), vec3(.20, .21, .215), heal)
		+ g.g * mix(vec3(.17, .168, .165), vec3(.36, .35, .325), heal)
		+ g.b * mix(vec3(.22, .20, .165), vec3(.58, .52, .38), heal)
		+ soil * mix(vec3(.145, .135, .115), vec3(.22, .40, .16), heal)) / max(g.r + g.g + g.b + soil, .001);

	// Districts. The best share of the ground against the second best, where nobody's ground counts as one more.
	vec4 oa, ob;
	owners(p, oa, ob);
	float none = 1. - dot(oa + ob, vec4(1.)), first = none, second = 0.;
	int zone = -1;
	for (int i = 0; i < 8; i++) {
		float d = i < 4 ? oa[i] : ob[i - 4];
		if (d > first) { second = first; first = d; zone = i; }
		else second = max(second, d);
	}
	float edge = first - second;
	float w = max(dot(fwidth(oa) + fwidth(ob), vec4(1.)) + fwidth(none), .0001);      // change of edge per pixel
	float shore = texture(terrain, to_uv(p)).r;
	bool mine = zone >= 0 && zone == here;
	vec3 tint = zone >= 0 && restored[zone] > .5 ? vec3(.62, .80, .38) : vec3(.90, .87, .80);
	col += tint * (mine ? .055 : (zone >= 0 ? .015 : 0.));

	// Rust over everything that is still buried, with contour lines, so that it reads without colour too.
	float t = density(p);
	vec3 rust = mix(vec3(.36, .12, .07), vec3(.80, .30, .12), smoothstep(.15, .6, t));
	rust = mix(rust, vec3(1., .62, .34), smoothstep(.5, .95, t));
	col = mix(col, rust, smoothstep(.01, .16, t) * .88);
	float f = t * 6.;
	float line = 1. - smoothstep(0., 1.4, abs(fract(f + .5) - .5) / max(fwidth(f), .0001));
	col = mix(col, col * .55, line * step(.1, t) * step(t, .98));

	float border = 1. - smoothstep(w * (mine ? 1.4 : .7), w * (mine ? 2.6 : 1.8), edge);
	col = mix(col, tint, border * (zone < 0 ? 0. : (mine ? .85 : .45)));

	vec2 o = max(bounds.xy - p, p - bounds.xy - bounds.zw);
	col *= max(o.x, o.y) > 0. ? .5 : 1.;

	vec3 wet = mix(vec3(.085, .10, .10), water * 1.5 + .03, alive);
	wet += (1. - smoothstep(0., 3.5, -shore)) * .05;
	col = mix(wet, col, smoothstep(-px * .6, px * .6, shore));
	COLOR = vec4(col, 1.);
}
