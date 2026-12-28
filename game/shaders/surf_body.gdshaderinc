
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

#ifdef SHARD
instance uniform float age = 0.0;
instance uniform vec3 push = vec3(0.0);        // the blow, m/s
instance uniform vec3 mid = vec3(0.0);         // centre of the object, world space
instance uniform float ground_y = 0.0;
instance uniform vec3 part = vec3(1.0);        // share of shards that come off, seed, scale of the object
instance uniform vec2 tone = vec2(0.0);        // same as INSTANCE_CUSTOM.xz of whole trash
instance uniform vec4 suck = vec4(0.0, 0.0, 0.0, -1.0);   // hopper, and when it starts to pull (< 0: never)

vec3 turn(vec3 v, vec3 axis, float a) {
	return v * cos(a) + cross(axis, v) * sin(a) + axis * dot(axis, v) * (1. - cos(a));
}
#endif

void vertex() {
#ifdef CRUST
	{
		mat3 m = mat3(MODEL_MATRIX);
		VERTEX *= smoothstep(.0, .22, frac);
		VERTEX += vec3(0., -(1. - frac) * (MODEL_MATRIX[3].y - base_y) - (1. - frac) * .3, 0.) * m / dot(m[0], m[0]);
	}
#endif
#ifdef SHARD
	vec3 whole_v = VERTEX;
	{
		vec4 rnd = fract(CUSTOM0.w * vec4(17.31, 41.7, 73.9, 113.3) + part.y * vec4(1., 3.7, 5.1, 7.7));
		vec3 pw = (MODEL_MATRIX * vec4(CUSTOM0.xyz, 1.)).xyz;
		vec3 rel = mat3(MODEL_MATRIX) * (VERTEX - CUSTOM0.xyz);
		vec3 dir = normalize(pw - mid + vec3(rnd.x - .5, .15, rnd.y - .5) * .5 * part.z);
		vec3 vel = dir * (1.3 + 2.6 * rnd.z) + push * (.35 + .9 * rnd.w) + vec3(0., 1.2 + 2.1 * rnd.x, 0.);
		const float g = 13.;
		float fl = ground_y + .04;
		float drop = max(pw.y - fl, .0);
		float tl = (vel.y + sqrt(vel.y * vel.y + 2. * g * drop)) / g;
		float t1 = min(age, tl);
		float vb = .30 * (g * tl - vel.y);
		float t2 = clamp(age - tl, 0., 2. * vb / g);
		vec3 at = pw + vec3(vel.x, 0., vel.z) * (t1 + .45 * t2);
		at.y = pw.y + vel.y * t1 - .5 * g * t1 * t1 + vb * t2 - .5 * g * t2 * t2;
		vec3 axis = normalize(rnd.yzw - .47);
		float a = (rnd.x - .5) * 16. * (t1 + .6 * t2);
		float s = 1.;
		if (rnd.z > part.x) {
			s = 0.;
		} else if (suck.w >= 0.) {      // into the hopper, one after another, in an arc from above
			float k = clamp((age - suck.w - rnd.y * .55) / .5, 0., 1.);
			float e = k * k * (3. - 2. * k);
			vec3 goal = suck.xyz;
			at = mix(at, goal, e * e) + vec3(0., sin(e * 3.1416) * (.5 + .25 * distance(at, goal)), 0.);
			a += k * k * 9.;
			s = mix(1., .22, e) * (1. - step(1., k));
		} else {
			s = 1. - smoothstep(1.9, 2.6, age + rnd.w * .5);
		}
		rel = turn(rel, axis, a) * s;
		vec3 w = at + rel;
		w.y = max(w.y, fl - .03);
		VERTEX = (inverse(MODEL_MATRIX) * vec4(w, 1.)).xyz;
		mat3 m = mat3(MODEL_MATRIX);
		vec3 wn = turn(normalize(m * NORMAL), axis, a);
		v_ln = NORMAL;
		NORMAL = normalize(wn * m);
	}
#else
	v_ln = NORMAL;
#endif
	v_lp = VERTEX;
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	v_code = UV;
	v_inst = INSTANCE_CUSTOM;
#ifdef SHARD
	v_lp = whole_v;                       // the texture stays on the shard
	v_inst = vec4(tone.x, .55 * (1. - smoothstep(.0, .16, age)), tone.y, 0.);
#endif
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
#ifdef SHARD
	if (!FRONT_FACING) NORMAL = -NORMAL;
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
		// Wall coordinates in metres: along the wall, and up.
		vec2 side = abs(wn.y) > .75 ? vec2(1., 0.) : normalize(vec2(wn.z, -wn.x) + 1e-4);
		vec2 uv = abs(wn.y) > .75 ? v_wp.xz : vec2(dot(v_wp.xz, side), v_wp.y);
		float climb = fbm(uv * vec2(.44, .27) + floor(wn.xz * 1.9 + .5) * 7.3);
		float m = heal * ivy * .62 - .52 - v_wp.y * .010 + (climb - .5) * 2.6 + up * .22;
		float leaf = fbm(uv * 3.7);
		float cover = (m + (leaf - .5) * .55) * smoothstep(.02, .25, heal);
		if ((code > .05 && code < .5) || code >= .75) cover -= .34;      // people keep their windows clear
		if (cover > .02) {
			float near = 1. - smoothstep(16., 34., -VERTEX.z);
			float mass = smoothstep(.12, .30, cover);
			vec3 green = mix(vec3(.018, .050, .012), vec3(.085, .18, .032), leaf * leaf * 1.7);
			vec2 bend = vec2(0.);
			if (near > 0.) {      // single leaves, tips down, the topmost one wins
				vec2 q = uv * 8.6;
				vec2 cell = floor(q);
				float top = -1., rib = 0., shade = 0.;
				for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
					vec2 id = cell + vec2(float(i), float(j));
					float r = hash12(id * 1.13 + 3.7), r2 = hash12(id * 2.71 + 9.1);
					if (r2 < top) continue;
					vec2 o = q - id - vec2(.2 + .6 * r, .2 + .6 * r2);
					float an = (r - .5) * 1.9;
					o = mat2(vec2(cos(an), -sin(an)), vec2(sin(an), cos(an))) * o / (.52 + .46 * r2);
					float wide = .72 * sqrt(max(0., (o.y + .95) * .55)) * smoothstep(.80, .25, o.y);
					if (o.y > -.95 && o.y < .8 && abs(o.x) < wide && cover + (r - .5) * .22 > .13) {
						top = r2;
						rib = smoothstep(.09, .0, abs(o.x));
						shade = r;
						bend = o * (.5 + r2 * .5);
					}
				}
				vec3 g2 = top < 0. ? vec3(.010, .022, .007) : mix(vec3(.022, .066, .014), vec3(.115, .22, .036), shade * shade) * (.6 + .6 * top) * (1. + rib * .5);
				float gap = smoothstep(.16, .34, cover);      // bare wall between the outer leaves
				green = mix(green, g2, near);
				mass = mix(mass, top < 0. ? gap * .85 : 1., near);
			}
			alb = mix(alb, green, mass);
			rough = mix(rough, .62, mass);
			metal *= 1. - mass;
			vec3 bn = vec3(side.x * bend.x, bend.y, side.y * bend.x);
			NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * bn * mass * .55);
		}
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
