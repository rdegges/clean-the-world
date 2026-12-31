// Ground of the gray city: one grid for all chunks, with the heights and the kinds of ground in a layer of its own.
shader_type spatial;
render_mode diffuse_burley;
#include "surf.gdshaderinc"

uniform sampler2DArray heights : filter_nearest, repeat_disable;
uniform sampler2DArray kinds : filter_nearest, repeat_disable;
instance uniform int slot = 0;
varying vec3 v_wp;
varying vec3 v_up;

float at(vec2 p) {
	return texelFetch(heights, ivec3(clamp(ivec2(p + .5), ivec2(0), ivec2(128)), slot), 0).r;
}

void vertex() {
	vec2 p = VERTEX.xz;
	VERTEX.y = at(p);
	NORMAL = normalize(vec3(at(p - vec2(1., 0.)) - at(p + vec2(1., 0.)), 2., at(p - vec2(0., 1.)) - at(p + vec2(0., 1.))));
	UV = p;
	v_up = NORMAL;
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

// The kind of ground with the most weight among the four nearest squares of 1 m. That rounds the steps of slanted edges.
float kind_at(vec2 p) {
	vec2 f = fract(p - .5);
	ivec2 i = ivec2(floor(p - .5));
	vec4 w = vec4((1. - f.x) * (1. - f.y), f.x * (1. - f.y), (1. - f.x) * f.y, f.x * f.y);
	vec4 k;
	for (int c = 0; c < 4; c++) {
		k[c] = texelFetch(kinds, ivec3(clamp(i + ivec2(c & 1, c >> 1), ivec2(0), ivec2(127)), slot), 0).r;
	}
	float best = k.x, most = 0.;
	for (int c = 0; c < 4; c++) {
		float sum = dot(w, vec4(lessThan(abs(k - k[c]), vec4(.001))));
		if (sum > most) {
			most = sum;
			best = k[c];
		}
	}
	return round(best * 255.);
}

void fragment() {
	float layer = kind_at(UV + (vec2(vnoise(v_wp.xz * 2.3), vnoise(v_wp.zx * 2.3 + 9.)) - .5) * .5);
	// A steep bank has its texture on its side. The grid is flat, so there it would only be stripes.
	vec3 slope = abs(v_up);
	vec2 at_ = slope.y > .72 ? UV : slope.x > slope.z ? v_wp.zy : v_wp.xy;
	vec2 dx = slope.y > .72 ? dFdx(UV) : slope.x > slope.z ? dFdx(v_wp.zy) : dFdx(v_wp.xy), dy = slope.y > .72 ? dFdy(UV) : slope.x > slope.z ? dFdy(v_wp.zy) : dFdy(v_wp.xy);
	if (slope.y <= .72 && layer != 6.) layer = 5.;
	float t = TILE[int(layer)];
	vec4 a = textureGrad(surf_albedo, vec3(at_ / t, layer), dx / t, dy / t);
	vec4 d = textureGrad(surf_detail, vec3(at_ / t, layer), dx / t, dy / t);
	mat2 rot = mat2(vec2(.8, .6), vec2(-.6, .8));
	vec2 u = rot * at_ / t * .27 + 3.7;
	a.rgb = mix(a.rgb, textureGrad(surf_albedo, vec3(u, layer), rot * dx / t * .27, rot * dy / t * .27).rgb, .42);
	float nz = fbm(v_wp.xz * .35);
	float dirt = 1. - heal_at(v_wp.xz);
	ALBEDO = mix(a.rgb * GAIN[int(layer)], vec3(.105, .088, .068), dirt * smoothstep(.3, .8, nz) * .7);
	ROUGHNESS = clamp(a.a * (.8 + nz * .3), .05, 1.);
	vec3 n = vec3(d.x * 2. - 1., 0., d.y * 2. - 1.);
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * n);
}
