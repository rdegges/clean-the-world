// Shared aged-surface shading. See tools/blender/kit.py for how meshes encode layer and gloss.
global uniform sampler2D heal_map : filter_linear, repeat_disable;
global uniform vec4 world_rect;
global uniform float heal_all;
global uniform float wetness;

uniform sampler2DArray surf_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray surf_detail : filter_linear_mipmap_anisotropic, repeat_enable;

const float TILE[16] = {1.7, 1.4, 1.5, 1.0, .8, 3.4, 3.0, 1.35, 1.2, .8, 1.0, .5, 3.0, 2.2, 5.0, 3.6};
// Texture average luminance is roughly normalised here so an object's tint reads as authored.
const float GAIN[16] = {1.25, 1.0, 1.35, 1.2, 1.0, 1.7, 1.6, 1.4, 1.7, 1.5, 1.5, 1.2, 1.3, 1.2, 1.4, 1.3};

float hash12(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * .1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3. - 2. * f);
	return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x), mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	return vnoise(p) * .5 + vnoise(p * 2.1 + 7.) * .27 + vnoise(p * 4.3 + 3.) * .15 + vnoise(p * 9.1) * .08;
}
float heal_at(vec2 xz) {
	return texture(heal_map, (xz - world_rect.xy) / world_rect.zw).r;
}

void tri_sample(vec3 p, vec3 n, float layer, float scale, out vec4 a, out vec4 d, out vec3 nrm) {
	vec3 w = pow(abs(n), vec3(5.));
	w /= w.x + w.y + w.z;
	vec3 q = p * scale / TILE[int(layer)];
	vec3 dx = dFdx(q), dy = dFdy(q);
	a = vec4(0.); d = vec4(0.);
	nrm = vec3(0.);
	vec3 s = sign(n);
	if (w.x > .03) {
		vec2 uv = vec2(q.z, -q.y);
		vec4 t = textureGrad(surf_detail, vec3(uv, layer), vec2(dx.z, -dx.y), vec2(dy.z, -dy.y));
		a += textureGrad(surf_albedo, vec3(uv, layer), vec2(dx.z, -dx.y), vec2(dy.z, -dy.y)) * w.x;
		d += t * w.x;
		vec2 m = t.xy * 2. - 1.;
		nrm += vec3(0., -m.y, m.x) * w.x;
	}
	if (w.y > .03) {
		vec2 uv = q.xz;
		vec4 t = textureGrad(surf_detail, vec3(uv, layer), dx.xz, dy.xz);
		a += textureGrad(surf_albedo, vec3(uv, layer), dx.xz, dy.xz) * w.y;
		d += t * w.y;
		vec2 m = t.xy * 2. - 1.;
		nrm += vec3(m.x, 0., m.y) * w.y;
	}
	if (w.z > .03) {
		vec2 uv = vec2(q.x, -q.y);
		vec4 t = textureGrad(surf_detail, vec3(uv, layer), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y));
		a += textureGrad(surf_albedo, vec3(uv, layer), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y)) * w.z;
		d += t * w.z;
		vec2 m = t.xy * 2. - 1.;
		nrm += vec3(m.x, -m.y, 0.) * w.z;
	}
	nrm = normalize(n + nrm);
}
