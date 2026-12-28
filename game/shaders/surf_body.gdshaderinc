
uniform float tex_scale = 1.0;
uniform float grime = 1.0;      // how strongly an unhealed place dirties this object
uniform float ivy = 0.0;        // architecture only: how much green climbs back
uniform float heal_override = -1.0;
uniform float flash = 0.0;
#ifdef NEAR_FADE
uniform float near_fade = 3.5;  // metres: dissolve this close to the camera
#endif
uniform vec4 flash_color : source_color = vec4(1., .5, .15, 1.);

varying vec3 v_lp;
varying vec3 v_ln;
varying vec3 v_wp;
varying flat vec2 v_code;
varying flat vec4 v_inst;

#ifdef REBUILD
instance uniform float built = 0.0;    // 0 = ruin, 1 = whole again
instance uniform float foot = 0.0;     // ground height
instance uniform float tall = 20.0;
uniform bool whole = false;            // this mesh is the intact twin
#endif
#ifdef CRUST
instance uniform float frac = 1.0;     // how much of the heap below is left
instance uniform float base_y = 0.0;   // its foot
#endif

void vertex() {
#ifdef CRUST
	{
		mat3 m = mat3(MODEL_MATRIX);
		VERTEX *= smoothstep(.0, .22, frac);
		VERTEX += vec3(0., -(1. - frac) * (MODEL_MATRIX[3].y - base_y) - (1. - frac) * .3, 0.) * m / dot(m[0], m[0]);
	}
#endif
	v_lp = VERTEX;
	v_ln = NORMAL;
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	v_code = UV;
	v_inst = INSTANCE_CUSTOM;
	v_lp += v_inst.z * vec3(3.1, 5.7, 4.3);
}

void fragment() {
#ifdef REBUILD
	// The seam climbs the walls: ruin above it, whole building below, with a thin glowing edge.
	float rb_seam;
	{
		float lv = (v_wp.y - foot) / tall + (vnoise(v_wp.xz * .7 + v_wp.y * .9) - .5) * .22 + (vnoise(v_wp.xz * 3.1 + v_wp.y * 3.) - .5) * .06;
		rb_seam = built * 1.4 - .2 - lv;
		if (whole ? rb_seam < 0. : rb_seam >= 0.) discard;
	}
#endif
	float layer = clamp(floor(v_code.x * 16.), 0., 15.);
	float code = v_code.y;
	vec4 a, d;
	vec3 ln = normalize(v_ln);
	vec3 n;
#ifdef CRUST
	{   // Thousands of small faces: one projection along the main axis is enough.
		vec3 w = abs(ln);
		w = step(max(w.yzx, w.zxy), w) * 2.;
		tri_sample(v_lp, normalize(ln * w + ln * .001), layer, tex_scale, a, d, n);
		n = normalize(ln + n - normalize(ln * w + ln * .001));
	}
#else
	tri_sample(v_lp, ln, layer, tex_scale, a, d, n);
#endif
	vec3 wn = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * mat3(normalize(MODEL_MATRIX[0].xyz), normalize(MODEL_MATRIX[1].xyz), normalize(MODEL_MATRIX[2].xyz)) * (n - ln));

	float heal = heal_override >= 0. ? heal_override : heal_at(v_wp.xz);
	vec3 tint = pow(COLOR.rgb, vec3(2.2)) * (1. + v_inst.x);
	vec3 alb = mix(a.rgb, a.rgb * tint * GAIN[int(layer)] * 1.3, d.a);
	float rough = a.a, metal = d.b;
	float ao = COLOR.a;

	if (code < .5) {
		float g = code / .49;
		if (g > .01) {   // glossy: glass, lenses, polished metal
			alb = mix(alb, tint, g * .8);
			rough = mix(rough, .06 + (1. - heal) * .16 * a.a, g);
			SPECULAR = mix(.5, .8, g);
		}
	}
	// Dust, soot and dead colour. All of it lifts as the place heals.
	float dirt = grime * (1. - heal);
	float up = clamp(wn.y, 0., 1.);
#ifdef CRUST
	float nz = vnoise(v_wp.xz * .9 + v_wp.y * .7);
#else
	float nz = fbm(v_wp.xz * .9 + v_wp.y * .7);
#endif
	float dust = dirt * clamp(up * .75 + .12 + (nz - .5) * .8 + (1. - ao) * .45, 0., 1.);
	alb = mix(alb, vec3(dot(alb, vec3(.3, .55, .15))), dirt * .32);
	alb = mix(alb, vec3(.105, .088, .068) * (.6 + nz * .8), dust * .72);
	rough = mix(rough, .96, dust * .8);
	metal *= 1. - dust * .8;

	if (ivy > 0.) {
		float climb = fbm(v_wp.xz * .35 + vec2(v_wp.y * .28, -v_wp.y * .21));
		float m = heal * ivy * .62 - .52 - v_wp.y * .010 + (climb - .5) * 2.6 + up * .22;
		float leaf = fbm(v_wp.xz * 5. + v_wp.yy * 5.);
		m = smoothstep(.12, .30, m + (leaf - .5) * .55) * smoothstep(.02, .25, heal);
		vec3 green = mix(vec3(.018, .050, .012), vec3(.10, .21, .035), leaf * leaf * 1.6);
		alb = mix(alb, green, m);
		rough = mix(rough, .8, m);
		metal *= 1. - m;
		NORMAL = normalize(NORMAL + (vec3(leaf, fbm(v_wp.zy * 6.), .5) - .5) * m * 1.2);
	}
	float wet = wetness * (.35 + .65 * up);
	rough = mix(rough, rough * .45, wet);
	alb *= 1. - wet * .25;

	ALBEDO = alb * mix(.55, 1., ao);
	ROUGHNESS = clamp(rough, .04, 1.);
	METALLIC = metal;
	AO = ao;
	AO_LIGHT_AFFECT = .25;

	vec3 em = vec3(0.);
	if (code >= .75) {
		float k = (code - .75) / .24;
		float on = smoothstep(.45, .75, heal + (hash12(floor(v_wp.xz * .31) + floor(v_wp.y * .3)) - .5) * .35);
		em = tint * k * on * 1.1;
		ALBEDO = mix(vec3(.03), ALBEDO, on * .4);
		ROUGHNESS = .25;
	} else if (code >= .5) {
		em = tint * (code - .5) / .24 * 5.;
	}
	em += flash_color.rgb * (flash + v_inst.y) * (.25 + pow(1. - clamp(dot(NORMAL, VIEW), 0., 1.), 2.) * 1.6);
#ifdef REBUILD
	em += vec3(.75, .85, .30) * smoothstep(.011, .0, abs(rb_seam)) * .9;
#endif
	EMISSION = em;
#ifdef NEAR_FADE   // last: a dropped neighbour ruins the mip level of texture reads
	if (!IN_SHADOW_PASS) {
		float dith = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(.06711056, .00583715))));
		if (smoothstep(near_fade * .4, near_fade, -VERTEX.z) < dith) discard;
	}
#endif
}
