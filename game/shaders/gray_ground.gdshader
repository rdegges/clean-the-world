// Ground of the gray city: one grid for all chunks, with the heights and the kinds of ground in a layer of its own.
shader_type spatial;
render_mode diffuse_burley;
#include "surf.gdshaderinc"

uniform sampler2DArray heights : filter_nearest, repeat_disable;
uniform sampler2DArray kinds : filter_nearest, repeat_disable;
instance uniform int slot = 0;
varying vec3 v_wp;

float at(vec2 p) {
	return texelFetch(heights, ivec3(clamp(ivec2(p + .5), ivec2(0), ivec2(128)), slot), 0).r;
}

void vertex() {
	vec2 p = VERTEX.xz;
	VERTEX.y = at(p);
	NORMAL = normalize(vec3(at(p - vec2(1., 0.)) - at(p + vec2(1., 0.)), 2., at(p - vec2(0., 1.)) - at(p + vec2(0., 1.))));
	UV = p;
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

void fragment() {
	float layer = round(texture(kinds, vec3(UV / 128., float(slot))).r * 255.);
	vec2 dx = dFdx(UV), dy = dFdy(UV);
	float t = TILE[int(layer)];
	vec4 a = textureGrad(surf_albedo, vec3(UV / t, layer), dx / t, dy / t);
	vec4 d = textureGrad(surf_detail, vec3(UV / t, layer), dx / t, dy / t);
	mat2 rot = mat2(vec2(.8, .6), vec2(-.6, .8));
	vec2 u = rot * UV / t * .27 + 3.7;
	a.rgb = mix(a.rgb, textureGrad(surf_albedo, vec3(u, layer), rot * dx / t * .27, rot * dy / t * .27).rgb, .42);
	float nz = fbm(v_wp.xz * .35);
	float dirt = 1. - heal_at(v_wp.xz);
	ALBEDO = mix(a.rgb * GAIN[int(layer)], vec3(.105, .088, .068), dirt * smoothstep(.3, .8, nz) * .7);
	ROUGHNESS = clamp(a.a * (.8 + nz * .3), .05, 1.);
	vec3 n = vec3(d.x * 2. - 1., 0., d.y * 2. - 1.);
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * n);
}
