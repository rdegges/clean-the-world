// Shared aged-surface shading. See tools/blender/kit.py for how meshes encode layer and gloss.
global uniform sampler2D heal_map : filter_linear, repeat_disable;
global uniform vec4 world_rect;
global uniform float heal_all;
global uniform float heal_constant;
global uniform float wetness;

uniform sampler2DArray surf_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D microdetail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray surf_detail : filter_linear_mipmap_anisotropic, repeat_enable;

const float TILE[16] = {1.7, 1.4, 1.5, 1.0, .8, 3.4, 3.0, 1.35, 1.2, .8, 1.0, .5, 3.0, 2.2, 5.0, 3.6};
// Texture average luminance is roughly normalised here so an object's tint reads as authored.
const float GAIN[16] = {1.25, 1.0, 1.35, 1.2, 1.0, 1.7, 1.6, 1.4, 1.7, 1.5, 1.5, 1.2, 1.3, 1.2, 1.4, 1.3};

float hash_corner(vec2 cell) {
	vec3 q = cell.xyx;
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}
float hash12(vec2 p) {
	return hash_corner(fract(p * .1031));
}
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3. - 2. * f);
	// Adjacent lattice sites share two coordinates per axis.
	vec4 c = fract(vec4(i, i + 1.) * .1031);
	return mix(mix(hash_corner(c.xy), hash_corner(c.zy), f.x),
		mix(hash_corner(c.xw), hash_corner(c.zw), f.x), f.y);
}
float fbm(vec2 p) {
	return vnoise(p) * .5 + vnoise(p * 2.1 + 7.) * .27 + vnoise(p * 4.3 + 3.) * .15 + vnoise(p * 9.1) * .08;
}
float heal_at(vec2 xz) {
	if (heal_constant >= 0.) return heal_constant;
	return texture(heal_map, (xz - world_rect.xy) / world_rect.zw).r;
}

void tri_sample_grad(vec3 q, vec3 dx, vec3 dy, vec3 n, float layer, out vec4 a, out vec4 d, out vec3 nrm) {
	vec3 squared = n * n;
	vec3 w = squared * squared * abs(n);
	w /= w.x + w.y + w.z;
	// At least one normalized weight exceeds .03. Issue its two reads
	// unconditionally, even when adjacent fragments project along different
	// axes. Accumulate the other projections in the original X/Y/Z order.
	bool x = w.x > .03;
	bool y = !x && w.y > .03;
	vec3 u = x ? vec3(0., 0., 1.) : vec3(1., 0., 0.);
	vec3 v = y ? vec3(0., 0., 1.) : vec3(0., -1., 0.);
	vec3 st = vec3(dot(q, u), dot(q, v), layer);
	vec2 du = vec2(dot(dx, u), dot(dx, v));
	vec2 dv = vec2(dot(dy, u), dot(dy, v));
	float weight = x ? w.x : (y ? w.y : w.z);
	vec4 first = textureGrad(surf_detail, st, du, dv);
	a = textureGrad(surf_albedo, st, du, dv) * weight;
	d = first * weight;
	nrm = (u * (first.x * 2. - 1.) + v * (first.y * 2. - 1.)) * weight;
	if (x && w.y > .03) {
		vec4 t = textureGrad(surf_detail, vec3(q.xz, layer), dx.xz, dy.xz);
		a += textureGrad(surf_albedo, vec3(q.xz, layer), dx.xz, dy.xz) * w.y;
		d += t * w.y;
		vec2 m = t.xy * 2. - 1.;
		nrm += vec3(m.x, 0., m.y) * w.y;
	}
	if ((x || y) && w.z > .03) {
		vec2 uv = vec2(q.x, -q.y);
		vec4 t = textureGrad(surf_detail, vec3(uv, layer), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y));
		a += textureGrad(surf_albedo, vec3(uv, layer), vec2(dx.x, -dx.y), vec2(dy.x, -dy.y)) * w.z;
		d += t * w.z;
		vec2 m = t.xy * 2. - 1.;
		nrm += vec3(m.x, -m.y, 0.) * w.z;
	}
	nrm = normalize(n + nrm);
}

void tri_sample(vec3 p, vec3 n, float layer, float scale, out vec4 a, out vec4 d, out vec3 nrm) {
	vec3 q = p * scale / TILE[int(layer)];
	tri_sample_grad(q, dFdx(q), dFdy(q), n, layer, a, d, nrm);
}
