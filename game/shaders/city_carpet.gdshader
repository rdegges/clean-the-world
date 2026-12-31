// Trash from far away: one surface for a patch of 32 m, with 16 fields that sink when their trash is gone.
shader_type spatial;
render_mode diffuse_burley;
#include "surf.gdshaderinc"
instance uniform vec4 left_0 = vec4(1.);
instance uniform vec4 left_1 = vec4(1.);
instance uniform vec4 left_2 = vec4(1.);
instance uniform vec4 left_3 = vec4(1.);
uniform sampler2DArray heights : filter_nearest, repeat_disable;
instance uniform int slot = 0;
instance uniform vec2 middle = vec2(0.);      // of the patch, from the corner of its chunk
varying vec3 v_p;
varying flat float v_layer;

float ground(vec2 p) {
	p = clamp(p, 0., 127.999);
	ivec2 i = ivec2(p);
	vec2 f = p - vec2(i);
	return mix(mix(texelFetch(heights, ivec3(i, slot), 0).r, texelFetch(heights, ivec3(i + ivec2(1, 0), slot), 0).r, f.x),
		mix(texelFetch(heights, ivec3(i + ivec2(0, 1), slot), 0).r, texelFetch(heights, ivec3(i + ivec2(1, 1), slot), 0).r, f.x), f.y);
}

void vertex() {
	// The same as CityStream.share_at().
	vec2 g = clamp((VERTEX.xz + 16.) / 8. - .5, 0., 3.);
	ivec2 i = min(ivec2(g), ivec2(2));
	vec2 f = g - vec2(i);
	mat4 left = mat4(left_0, left_1, left_2, left_3);
	float share = mix(mix(left[i.y][i.x], left[i.y][i.x + 1], f.x), mix(left[i.y + 1][i.x], left[i.y + 1][i.x + 1], f.x), f.y);
	mat3 turn = mat3(MODEL_MATRIX);
	vec2 p = (turn * VERTEX).xz + middle;
	float y = ground(p);
	VERTEX.y = y + mix(-.6, VERTEX.y, share);
	vec3 slope = vec3(ground(p - vec2(1., 0.)) - ground(p + vec2(1., 0.)), 0., ground(p - vec2(0., 1.)) - ground(p + vec2(0., 1.))) * .5;
	NORMAL = normalize(NORMAL / max(NORMAL.y, .2) * vec3(share, 1., share) + transpose(turn) * slope);
	v_p = VERTEX;
	v_layer = UV.y;
}

void fragment() {
	vec4 a = texture(surf_albedo, vec3(v_p.xz * .55, v_layer));
	float n = vnoise(v_p.xz * 3.1) * .7 + vnoise(v_p.xz * 9.7) * .6;
	ALBEDO = pow(COLOR.rgb * (.75 + .4 * vnoise(v_p.xz * .7)), vec3(2.2)) * (.35 + n) * (.5 + a.g);
	ROUGHNESS = .9;
}
