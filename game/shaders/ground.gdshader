shader_type spatial;
render_mode diffuse_burley;
#include "surf.gdshaderinc"

uniform sampler2D control : filter_linear, repeat_disable;
uniform float shore = -100.;
varying vec3 v_wp;
varying vec3 v_n;

void vertex() {
	v_wp = VERTEX;
	v_n = NORMAL;
}

void layer_tex(vec2 p, float layer, float scale, out vec4 a, out vec4 d) {
	vec2 uv = p * scale / TILE[int(layer)];
	a = texture(surf_albedo, vec3(uv, layer));
	d = texture(surf_detail, vec3(uv, layer));
	// Second octave, rotated: hides tiling at distance.
	vec2 uv2 = mat2(vec2(.8, .6), vec2(-.6, .8)) * uv * .27 + 3.7;
	a.rgb = mix(a.rgb, texture(surf_albedo, vec3(uv2, layer)).rgb, .42);
}

void fragment() {
	vec2 p = v_wp.xz;
	float nz = fbm(p * .55), nb = fbm(p * .07 + 5.), nf = fbm(p * 2.7);
	vec2 cuv = (p + (vec2(nf, fbm(p * 2.9 + 31.)) - .5) * .7 + 128.) / 256.;
	vec3 c = texture(control, cuv).rgb;
	float heal = heal_at(p);
	float soil = clamp(1. - c.r - c.g - c.b, 0., 1.);
	vec4 a = vec4(0.), d = vec4(0.), t, u;
	float sum = 0.;
	if (c.r > .01) { layer_tex(p, 6., 1., t, u); t.rgb *= 1.25; float w = c.r; a += t * w; d += u * w; sum += w; }
	if (c.g > .01) { layer_tex(p, 5., 1., t, u);
		vec2 s = abs(fract(p / 2.4) - .5); float joint = smoothstep(.485, .496, max(s.x, s.y));   // paving slabs
		t.rgb *= (1. - joint * .55) * (.86 + .28 * hash12(floor(p / 2.4))); float w = c.g; a += t * w; d += u * w; sum += w; }
	if (c.b > .01) { layer_tex(p, 14., 1., t, u); float w = c.b; a += t * w; d += u * w; sum += w; }
	// Soil turns from grey, poisoned dirt to turf. Cracks in hard ground sprout too.
	float hard = 1. - soil;
	float crackgrow = smoothstep(.62, .8, nz + (heal - .8) * .8) * heal * .8 * (c.r + c.g);
	{
		layer_tex(p, 12., 1., t, u);
		vec3 dead = mix(vec3(dot(t.rgb, vec3(.33))), t.rgb, .45) * vec3(1.02, .94, .84);
		t.rgb = mix(dead, t.rgb * 1.1, smoothstep(.1, .5, heal));
		vec4 ga, gd;
		layer_tex(p, 13., 1., ga, gd);
		ga.rgb = mix(ga.rgb * vec3(1.7, 1.35, .75), ga.rgb * vec3(1.05, 1.2, .8), smoothstep(.45, .9, heal + (nb - .5) * .3));
		float g = smoothstep(.22, .55, heal + (nz - .5) * .55);
		t = mix(t, ga, g);
		u = mix(u, gd, g);
		float w = max(soil, crackgrow);
		a = mix(a / max(sum, .001), t, w);
		d = mix(d / max(sum, .001), u, w);
	}
	vec3 alb = a.rgb;
	float rough = a.a;
	vec3 n = vec3(d.x * 2. - 1., 0., d.y * 2. - 1.);

	// Filth: stains, sludge film and trodden litter. It fades with healing.
	float bad = 1. - heal;
	float stain = smoothstep(.42, .75, nb * .55 + nz * .6) * bad;
	alb = mix(alb, vec3(.052, .042, .030), stain * .72);
	alb = mix(alb, vec3(dot(alb, vec3(.3, .55, .15))) * vec3(1.05, .96, .84), bad * .5);
	float lit_ = bad * smoothstep(.30, .55, nb * .6 + nz * .5);
	if (lit_ > .01) {
		for (int k = 0; k < 2; k++) {
			float s = k == 0 ? 2.1 : 4.7;
			vec2 q = p * s + float(k) * 17.3 + (nz - .5) * .3;
			vec2 id = floor(q), f = fract(q) - .5;
			float r = hash12(id + 2.7), r2 = hash12(id + 7.9), r3 = hash12(id + 13.1);
			if (r < lit_ * .55) {
				float an = r2 * 6.28;
				f = mat2(vec2(cos(an), sin(an)), vec2(-sin(an), cos(an))) * (f + (vec2(r2, r3) - .5) * .35);
				float bx = max(abs(f.x) * (1. + r3), abs(f.y) * (1.6 + r2)) + (nf - .5) * .12;
				float m = smoothstep(.27, .24, bx);
				vec3 col = r3 < .35 ? vec3(.42, .39, .33) : r3 < .55 ? vec3(.26, .19, .12) : r3 < .7 ? vec3(.10, .18, .24) : r3 < .82 ? vec3(.30, .07, .05) : vec3(.05);
				col *= .45 + .75 * nf;
				alb = mix(alb, col, m * .88);
				rough = mix(rough, .55 + r2 * .4, m);
				n = mix(n, (vec3(r2, 0., r3) - .5) * .7, m * .8);
				alb *= 1. - .45 * smoothstep(.40, .27, bx) * (1. - m);
			}
		}
	}
	// Wet edge at the waterline, and puddles.
	float wl = smoothstep(.9, .0, v_wp.y - shore + (nz - .5) * .4);
	alb *= 1. - wl * .5;
	rough = mix(rough, .35, wl * .8);
	float pud = max(wetness, stain * .55) * smoothstep(.60, .70, nb * .5 + nz * .5 + .04) * smoothstep(.97, .995, v_n.y);
	alb *= 1. - max(pud, wetness * .5) * .5;
	rough = mix(mix(rough, rough * .62, wetness), .05, pud);
	n *= 1. - pud * .96;
	SPECULAR = mix(.4, .6, pud);

	vec3 wn = normalize(v_n + n * .9);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.)).xyz);
	ALBEDO = alb;
	ROUGHNESS = clamp(rough, .04, 1.);
}
