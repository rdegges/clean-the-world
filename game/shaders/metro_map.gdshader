shader_type canvas_item;
// The drawn map of the streamed city (ui/metro_map.gd): ground, river, healing, trash and districts, seen from above.
// Textures cover the whole city, with 16 m for a pixel, and 32 m for the districts.

global uniform sampler2D heal_map : filter_linear, repeat_disable;
global uniform float heal_constant;

uniform sampler2D kinds : filter_nearest, repeat_disable;     // CityStream: 6 asphalt, 12 dirt, 13 grass, 14 sand
uniform sampler2D heights : filter_linear, repeat_disable;    // m
uniform sampler2D open_ground : filter_linear, repeat_disable; // share of the trash that is gone
uniform sampler2D zones : filter_nearest, repeat_disable;     // number of the district, 255 = none
uniform sampler2D hearts : filter_nearest, repeat_disable;    // 0 = no heart
uniform sampler2D ways : filter_nearest, repeat_disable;      // 1 = street, 2 = main street, 3 = bridge, 4 = house, for each 8 m
uniform vec4 view;              // x, z, width, depth of what the map shows, m
uniform vec4 extent;            // the same for the textures
uniform float level;            // of the river
uniform float restored[40];
uniform int here = -1;

int zone_of(vec2 uv) { return int(texture(zones, uv).r * 255. + .5); }

void fragment() {
	vec2 p = view.xy + UV * view.zw;
	vec2 uv = (p - extent.xy) / extent.zw;
	float px = view.z * fwidth(UV.x);
	float heal = heal_constant >= 0. ? heal_constant : texture(heal_map, uv).r;
	int kind = int(texture(kinds, uv).r * 255. + .5);
	int drawn = int(texture(ways, uv).r * 255. + .5);
	vec3 col = kind == 13 ? mix(vec3(.12, .13, .085), vec3(.17, .36, .12), heal)
		: kind == 12 ? mix(vec3(.13, .12, .10), vec3(.22, .37, .15), heal)
		: kind == 14 ? mix(vec3(.17, .155, .13), vec3(.50, .46, .33), heal)
		: mix(vec3(.145, .145, .15), vec3(.34, .34, .32), heal);
	// Light from the northwest over the hills.
	vec2 e = vec2(24.) / extent.zw;
	float dx = texture(heights, uv + vec2(e.x, 0.)).r - texture(heights, uv - vec2(e.x, 0.)).r;
	float dz = texture(heights, uv + vec2(0., e.y)).r - texture(heights, uv - vec2(0., e.y)).r;
	float land = texture(heights, uv).r;
	bool river = land < level - .5;
	if (!river) {
		col *= clamp(1. + (dx + dz) * .022, .55, 1.6);
		if (drawn == 1) col = mix(vec3(.23, .225, .22), vec3(.50, .49, .46), heal);
		if (drawn == 4) col = mix(vec3(.085, .083, .085), vec3(.42, .32, .27), heal) * (.9 + .2 * fract(sin(dot(floor(uv * 928.), vec2(12.9, 78.2))) * 437.));
	}

	int z = zone_of(uv);
	float w = max(px * 1.3, 5.);
	bool edge = zone_of(uv + vec2(w, 0.) / extent.zw) != z || zone_of(uv + vec2(0., w) / extent.zw) != z;
	bool done = z < 40 && restored[z] > .5;
	bool heart = texture(hearts, uv).r > 0.;
	if (heart && !done && !river) {        // where the trash counts
		float left = 1. - texture(open_ground, uv).r;
		col = mix(col, mix(vec3(.36, .30, .20), vec3(.86, .34, .12), left), .35 + .45 * left);
	}
	vec3 tint = done ? vec3(.62, .85, .38) : vec3(.90, .87, .80);
	if (z == here) col += tint * .05;
	if (river) col = mix(vec3(.05, .075, .09), vec3(.05, .26, .36), heal);
	if (drawn == 2 || drawn == 3) col = mix(drawn == 2 ? vec3(.36, .35, .33) : vec3(.52, .50, .46), vec3(.80, .77, .68), heal);
	if (edge && z < 255 && !river) col = mix(col, tint, z == here ? .8 : .28);
	if (any(lessThan(uv, vec2(0.))) || any(greaterThan(uv, vec2(1.)))) col = vec3(.03);
	COLOR = vec4(col, 1.);
}
