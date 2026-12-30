shader_type spatial;
render_mode diffuse_burley, cull_back;
#include "surf.gdshaderinc"
// Compacted garbage: a mosaic of crushed things. Far hills sink and turn green with the whole city.

global uniform sampler2DArray pile_top : filter_linear, repeat_disable;   // height of the piles above the terrain, a layer per tile
global uniform vec4 pile_rect;      // corner x, z, tiles in a row, rows
uniform bool far = false;
varying vec3 v_wp;
varying vec3 v_n;

// w: metres from the corner. Tiles have 128 cells and a rim of one cell around them.
float top_at(vec2 w) {
	vec2 tile = clamp(floor(w / 128.), vec2(0.), pile_rect.zw - 1.);
	return textureLod(pile_top, vec3((w - tile * 128. + 1.5) / 130., tile.y * pile_rect.z + tile.x), 0.).r;
}

void vertex() {
	if (far) {
		float k = mix(1., .45, smoothstep(.2, 1., heal_all));
		VERTEX.y *= k;
		NORMAL = normalize(vec3(NORMAL.x * k, NORMAL.y, NORMAL.z * k));
	} else {   // loose fines between the slabs, always a little below the top of the pile
		vec2 w = (MODEL_MATRIX * vec4(VERTEX, 1.)).xz - pile_rect.xy;
		float y = top_at(w);
		float x1 = top_at(w + vec2(1., 0.));
		float z1 = top_at(w + vec2(0., 1.));
		VERTEX.y += y - .5 - step(y, .25) * .6;
		NORMAL = normalize(vec3(y - x1, 1., y - z1));
	}
	v_n = NORMAL;
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

vec3 cells(vec2 p, out vec2 id) {
	vec2 g = floor(p), f = fract(p);
	// The nine neighboring cells share three coordinates per axis.
	// Keep the seed addition before scaling, as in hash12.
	vec3 xs = g.x + vec3(-1., 0., 1.);
	vec3 zs = g.y + vec3(-1., 0., 1.);
	vec3 x0 = fract(xs * .1031), z0 = fract(zs * .1031);
	vec3 x1 = fract((xs + 41.7) * .1031), z1 = fract((zs + 41.7) * .1031);
	float d1 = 9., d2 = 9.;
	for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
		vec2 o = vec2(float(i), float(j));
		vec2 c = o + vec2(hash_corner(vec2(x0[i + 1], z0[j + 1])), hash_corner(vec2(x1[i + 1], z1[j + 1]))) - f;
		c = vec2(c.x * .8 + c.y * .35, c.y * 1.25 - c.x * .3);
		float d = max(abs(c.x), abs(c.y));
		if (d < d1) id = g + o;
		d2 = min(d2, max(d1, d));
		d1 = min(d1, d);
	}
	return vec3(d1, d2, d2 - d1);
}

void fragment() {
	float sc = far ? .55 : 2.6;
	vec2 id;
	vec2 q = v_wp.xz * sc + v_wp.y * sc * .6;
	vec3 c = cells(q, id);
	float r1 = hash12(id + 3.3), r2 = hash12(id + 9.1), r3 = hash12(id + 17.7);
	float pick = r1;
	float layer = pick < .30 ? 11. : pick < .46 ? 12. : pick < .58 ? 9. : pick < .72 ? 3. : pick < .82 ? 1. : pick < .90 ? 10. : pick < .96 ? 4. : 0.;
	vec3 tint = layer == 3. ? mix(vec3(.55, .58, .60), mix(vec3(.12, .25, .38), vec3(.5, .12, .08), step(.5, r2)), step(.45, r3)) :
		layer == 0. ? vec3(.22, .3, .28) : layer == 10. ? mix(vec3(.4), vec3(.25, .2, .3), r2) : vec3(1.);
	vec4 a, d;
	vec3 ln = normalize(v_n), n;
	vec3 sp = v_wp * (far ? .3 : 1.6) + vec3(r2, r3, r1) * 5.;
	tri_sample(sp, ln, layer, 1., a, d, n);
	vec3 alb = mix(a.rgb, a.rgb * tint * GAIN[int(layer)], d.a) * (.55 + .7 * r2);
	float gap = smoothstep(.0, .16, c.z);
	vec3 tilt = (vec3(r2, .5, r3) - .5) * 1.1;
	vec3 lift = normalize(n + tilt * gap);
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * (lift - ln) * (far ? .6 : 1.));
	float heal = far ? heal_all : heal_at(v_wp.xz);
	float nz = fbm(v_wp.xz * .7);
	alb = mix(alb, vec3(.10, .082, .06) * (.6 + nz), .42);
	alb *= mix(.28, 1., gap);
	float m = smoothstep(.35, .75, heal + (nz - .5) * .7 + ln.y * .15 - .1);
	// Only the grass albedo contributes. Keep derivatives outside the branch
	// so neighbouring pixels still agree on mip level at recovery boundaries.
	vec3 turf = v_wp * (far ? .25 : 1.) / TILE[13];
	vec3 dx = dFdx(turf), dy = dFdy(turf);
	if (m > 0.) {
		vec4 ga, gd;
		vec3 gn;
		tri_sample_grad(turf, dx, dy, ln, 13., ga, gd, gn);
		alb = mix(alb, ga.rgb * mix(vec3(1.), vec3(1.25, 1.1, .8), nz) * 1.3, m);
	}
	ALBEDO = alb;
	ROUGHNESS = mix(a.a * (layer == 3. ? .7 : 1.), .95, m);
	METALLIC = d.b * .5 * (1. - m);
	SPECULAR = .35;
}
