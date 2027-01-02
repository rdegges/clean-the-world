
uniform float edge_light = 0.;
uniform float tex_scale = 1.0;
uniform float grime = 1.0;      // how strongly an unhealed place dirties this object
#ifdef FACADE
uniform float ivy = 0.0;        // architecture only: how much green climbs back
#endif
uniform float heal_override = -1.0;
uniform float flash = 0.0;
#ifdef NEAR_FADE
uniform float near_fade = 3.5;  // metres: dissolve this close to the camera
#endif
uniform vec4 flash_color : source_color = vec4(1., .5, .15, 1.);
uniform vec4 mark_color[6] : source_color;   // survey marks by INSTANCE_CUSTOM.w, from 1. See survey.gd
uniform vec4 hit_at[64];        // fresh blows on trash: world position, brightness. See hit_spots.gd

varying vec3 v_lp;
varying vec3 v_ln;
varying vec3 v_wp;
varying flat vec2 v_code;
varying flat vec4 v_inst;

#ifdef GHOST
instance uniform vec2 ghost = vec2(0.0);       // share left out for the camera of each player. See clear_lens.gd
varying flat float v_ghost;
#endif

#ifdef REBUILD
instance uniform float built = 0.0;    // 0 = ruin, 1 = whole again
instance uniform float foot = 0.0;     // ground height
instance uniform float tall = 20.0;
uniform bool whole = false;            // this mesh is the intact twin
#endif

#ifdef SHARD
instance uniform float age = 0.0;
instance uniform vec3 push = vec3(0.0);        // the blow, m/s
instance uniform vec3 mid = vec3(0.0);         // centre of the object, world space
instance uniform vec4 response = vec4(.5, .08, .12, .9);
instance uniform float ground_y = 0.0;
instance uniform vec3 part = vec3(1.0);        // share of shards that come off, seed, scale of the object
instance uniform vec3 struck = vec3(0.0);      // where the blow landed, world space
instance uniform vec2 tone = vec2(0.0);        // same as INSTANCE_CUSTOM.xz of whole trash
instance uniform vec4 suck = vec4(0.0, 0.0, 0.0, -1.0);   // hopper, and when it starts to pull (< 0: never)

vec3 turn(vec3 v, vec3 axis, float a) {
	return v * cos(a) + cross(axis, v) * sin(a) + axis * dot(axis, v) * (1. - cos(a));
}
#endif

void vertex() {
#ifdef GHOST
	{	// Whose camera is this? They differ in the layers of CamRig: arms 2 and body 4 of the first player, arms 8 and body 16 of the
		// second. A split-screen camera leaves out its own body and the other's arms. The photo camera is neither, and sees all of the bot.
		bvec4 sees = notEqual(uvec4(CAMERA_VISIBLE_LAYERS) & uvec4(2u, 4u, 8u, 16u), uvec4(0u));
		v_ghost = sees.x ? (sees.y == sees.z ? ghost.x : 0.) : (sees.w ? 0. : ghost.y);
	}
#endif
#ifdef SHARD
	vec3 whole_v = VERTEX;
	{
		vec4 rnd = fract(CUSTOM0.w * vec4(17.31, 41.7, 73.9, 113.3) + part.y * vec4(1., 3.7, 5.1, 7.7));
		// Collapse unselected or expired pieces behind the camera before simulation.
		v_ln = NORMAL;
		v_wp = INV_VIEW_MATRIX[3].xyz;
		VERTEX = vec3(0., 0., 1.);
		bool alive = suck.w < 0. ? age + rnd.w * .5 < 2.6 : age - suck.w - rnd.y * .55 < .5;
		if (rnd.z <= part.x && alive) {
			vec3 pw = (MODEL_MATRIX * vec4(CUSTOM0.xyz, 1.)).xyz;
			vec3 dir = normalize(pw - mid + vec3(rnd.x - .5, .15, rnd.y - .5) * .5 * part.z);
			vec3 vel = dir * (1.3 + 2.6 * rnd.z) + push * (.35 + .9 * rnd.w) + vec3(0., 1.2 + 2.1 * rnd.x, 0.);
			// Fold air resistance into the launch and let light debris flutter.
			float soft = smoothstep(.30, .65, response.z);
			vel *= 1. - .40 * response.z;
			float g = mix(13., 5., soft);
			float fl = ground_y + .04;
			float drop = max(pw.y - fl, .0);
			float tl = (vel.y + sqrt(vel.y * vel.y + 2. * g * drop)) / g;
			float t1 = min(age, tl);
			float vb = min(5., response.y * (g * tl - vel.y));
			float t2 = clamp(age - tl, 0., 2. * vb / g);
			float second = max(0., age - tl - 2. * vb / g);
			float rebound = response.y * vb;
			float t3 = min(second, 2. * rebound / g);
			float slide = 1. - .88 * response.x;
			vec3 at = pw + vec3(vel.x, 0., vel.z) * (t1 + slide * (t2 + slide * t3));
			at.xz += soft * .24 * sin(t1 * 8. + rnd.xz * 6.) * min(t1 * 3., 1.);
			at.y = pw.y + vel.y * t1 - .5 * g * t1 * t1 + vb * t2 - .5 * g * t2 * t2 + rebound * t3 - .5 * g * t3 * t3;
			vec3 axis = normalize(rnd.yzw - .47);
			float a = (rnd.x - .5) * 16. * (t1 + slide * (t2 + t3)) / (.55 + response.w * .5);
			float s = 1.;
			if (suck.w >= 0.) {      // into the hopper, one after another, in an arc from above
				float k = clamp((age - suck.w - rnd.y * .55) / .5, 0., 1.);
				float e = k * k * (3. - 2. * k);
				vec3 goal = suck.xyz;
				at = mix(at, goal, e * e) + vec3(0., sin(e * 3.1416) * (.5 + .25 * distance(at, goal)), 0.);
				a += k * k * 9.;
				s = mix(1., .22, e) * (1. - step(1., k));
			} else {
				s = 1. - smoothstep(1.9, 2.6, age + rnd.w * .5);
			}
			// Ground clamping cannot increase distance from the clamped centre.
			vec3 center = vec3(at.x, max(at.y, fl - .03), at.z);
			vec3 eye = (VIEW_MATRIX * vec4(center, 1.)).xyz;
			mat3 m = mat3(MODEL_MATRIX);
			float radius = CUSTOM1.x * max(length(m[0]), max(length(m[1]), length(m[2]))) * s + .002;
			vec4 clip = PROJECTION_MATRIX * vec4(eye, 1.);
			vec2 scale = vec2(PROJECTION_MATRIX[0].x, PROJECTION_MATRIX[1].y);
			vec2 extent = (abs(scale) + abs(PROJECTION_MATRIX[2].xy) + 1.) * radius;
			if (all(lessThanEqual(abs(clip.xy), vec2(clip.w) + extent))) {
				vec3 rel = m * (whole_v - CUSTOM0.xyz);
				v_wp = at + turn(rel, axis, a) * s;
				v_wp.y = max(v_wp.y, fl - .03);
				VERTEX = (VIEW_MATRIX * vec4(v_wp, 1.)).xyz;
				vec3 wn = turn(normalize(m * NORMAL), axis, a);
				NORMAL = normalize(mat3(VIEW_MATRIX) * MODEL_NORMAL_MATRIX * normalize(wn * m));
			}
		}
	}
#else
	v_ln = NORMAL;
	v_lp = VERTEX;
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
#endif
	v_code = UV;
	v_inst = INSTANCE_CUSTOM;
#ifdef SHARD
	v_lp = whole_v;                       // the texture stays on the shard
	v_inst = vec4(tone.x, -(1. - smoothstep(.0, .16, age)), tone.y, 0.);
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
	float heal = heal_override >= 0. ? heal_override : heal_at(v_wp.xz);
	float layer = clamp(floor(v_code.x * 16.), 0., 15.);
	float code = v_code.y;
	vec4 a, d;
	vec3 ln = normalize(v_ln);
	vec3 n;
#ifdef CRUST
	// Packed scrap normally uses a single axis. Select UVs and their
	// gradients first, then issue one pair of reads across the entire wave.
	vec3 axis = abs(ln);
	vec3 mask = step(max(axis.yzx, axis.zxy), axis);
	vec3 face = normalize(ln * (mask * 2. + .001));
	vec3 q = v_lp * tex_scale / TILE[int(layer)];
	vec3 dx = dFdx(q), dy = dFdy(q);
	if (dot(mask, vec3(1.)) == 1.) {
		vec3 u = mask.x > 0. ? vec3(0., 0., 1.) : vec3(1., 0., 0.);
		vec3 v = mask.y > 0. ? vec3(0., 0., 1.) : vec3(0., -1., 0.);
		vec3 uv = vec3(dot(q, u), dot(q, v), layer);
		vec2 du = vec2(dot(dx, u), dot(dx, v));
		vec2 dv = vec2(dot(dy, u), dot(dy, v));
		a = textureGrad(surf_albedo, uv, du, dv);
		d = textureGrad(surf_detail, uv, du, dv);
		n = normalize(face + u * (d.x * 2. - 1.) + v * (d.y * 2. - 1.));
	} else {
		// Preserve blended projections on exact diagonal faces.
		tri_sample_grad(q, dx, dy, face, layer, a, d, n);
	}
	n = normalize(ln + n - face);
#else
	tri_sample(v_lp, ln, layer, tex_scale, a, d, n);
	// Resolve worn coatings into intact enamel as the block recovers.
	// Glass needs a flat reflection even where the substrate is textured.
	float gloss = code < .5 ? smoothstep(.13, .43, code) : step(.75, code);
	float finish = heal * (layer == 0. ? .76 : layer == 10. ? .69 : layer == 3. ? .45 : 0.);
	n = normalize(mix(n, ln, max(finish * .78, gloss * .985)));
	vec3 axis = abs(ln);
	vec3 tangent = axis.x > max(axis.y, axis.z) ? vec3(0., 0., 1.) : vec3(1., 0., 0.);
	vec3 bitangent = axis.y >= max(axis.x, axis.z) ? vec3(0., 0., 1.) : vec3(0., -1., 0.);
	vec2 uv = vec2(dot(v_lp, tangent), dot(v_lp, bitangent)) * 1.45;
	vec2 dx = dFdx(uv), dy = dFdy(uv);
	float strength = (1. - smoothstep(3., 15., -VERTEX.z)) * (1. - gloss);
	if (strength > .001) {
		vec4 grain = textureGrad(microdetail, uv, dx, dy);
		strength *= layer == 5. || layer == 7. || layer == 1. ? 1. : .38;
		n = normalize(n + (tangent * (grain.r - .5) + bitangent * (grain.g - .5)) * .65 * strength);
		a.a += (grain.b - .5) * .42 * strength;
		a.rgb *= mix(1., grain.a, strength * .7);
	}
#endif
	vec3 wn = normalize(mat3(INV_VIEW_MATRIX) * NORMAL);
	// Correct the perturbation for instance scale before applying the basis.
	// No extra interpolators or matrix-matrix product in the normal prepass.
	mat3 basis = mat3(MODEL_MATRIX);
	vec3 inv_scale = inversesqrt(vec3(dot(basis[0], basis[0]), dot(basis[1], basis[1]), dot(basis[2], basis[2])));
	vec3 perturbation = basis * ((n - ln) * inv_scale);
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * perturbation);

	vec3 tint = pow(COLOR.rgb, vec3(2.2)) * (1. + v_inst.x);
#ifdef REPAINT
	if (crew_color.a > 0.) {
		float paint = smoothstep(.07, .32, max(tint.r, max(tint.g, tint.b)) - min(tint.r, min(tint.g, tint.b)));
		tint = mix(tint, crew_color.rgb * max(tint.r, max(tint.g, tint.b)), paint);
	} else {
		tint = tint.bgr;
	}
#endif
	vec3 alb = mix(a.rgb, a.rgb * tint * GAIN[int(layer)] * 1.3, d.a);
	float rough = a.a, metal = d.b;
	float ao = COLOR.a;
#ifndef CRUST
	alb = mix(alb, tint * (.81 + .22 * a.g), finish);
	metal *= 1. - finish;
#endif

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
	int material_id = int(layer);
	float dust = 0.;
	if (dirt != 0.) {
#ifdef CRUST
		float nz = vnoise(v_wp.xz * .9 + v_wp.y * .7);
#else
		float nz = fbm(v_wp.xz * .9 + v_wp.y * .7);
#endif
		dust = dirt * clamp(up * .75 + .12 + (nz - .5) * .8 + (1. - ao) * .45, 0., 1.);
		// Smooth painted surfaces shed more dirt than fibrous debris.
		if (material_id == 0 || material_id == 2 || material_id == 3)
			dust *= .58;
		if (code > .2 && code < .5) dust *= .45;
		alb = mix(alb, vec3(dot(alb, vec3(.3, .55, .15))), dirt * .20);
		alb = mix(alb, vec3(.105, .088, .068) * (.6 + nz * .8), dust * .72);
		rough = mix(rough, .96, dust * .8);
		metal *= 1. - dust * .8;
	}

#ifdef FACADE
	if (heal > .02 && ivy > 0. && (material_id == 5 || material_id == 7 || material_id == 15)) {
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
#endif
	float wet = wetness * (.35 + .65 * up);
	// Keep porous surfaces matte and let beads break up the enamel highlights.
	float sheen = .55;
	if (material_id == 4) {
		rough = max(.8, rough);
		sheen = .22;
	} else if (material_id == 8 || material_id == 9 || material_id == 10) {
		sheen = .16;
		alb *= vec3(1.1, .99, .87);
	} else if (material_id == 0 || material_id == 2 || material_id == 3) {
		sheen = .68 * smoothstep(.05, .8, ao);
		rough = mix(rough, min(rough, .38), (1. - dust) * .65);
	}
	rough *= 1. - wet * sheen;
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
	float glow = v_inst.y;
	if (glow < 0.) {      // struck: a hot spot around the contact point, whatever the size of the item
#ifdef SHARD
		vec4 hit = vec4(struck, -glow);
		glow = 0.;
#else
		float spot = ceil(-glow);
		vec4 hit = hit_at[int(spot) - 1];
		glow += spot;
#endif
		float near = max(0., 1. - distance(v_wp, hit.xyz));
		em += mix(flash_color.rgb, vec3(1., .62, .24), near) * near * near * hit.w * 1.8;
	}
	vec3 mark = v_inst.w > .5 ? mark_color[int(v_inst.w + .5) - 1].rgb : flash_color.rgb;
	em += (flash_color.rgb * flash + mark * glow) * (.25 + pow(1. - clamp(dot(NORMAL, VIEW), 0., 1.), 2.) * 1.6);
#ifdef REBUILD
	em += vec3(.75, .85, .30) * smoothstep(.011, .0, abs(rb_seam)) * .9;
#endif
	if (edge_light > 0.) {
		float rim = pow(1. - clamp(dot(NORMAL, VIEW), 0., 1.), 3.);
		em += mix(vec3(.42, .66, .92), vec3(1., .72, .4), smoothstep(-.4, .7, wn.y)) * edge_light * rim * ao;
	}
	EMISSION = em;
#ifdef GHOST
	if (!IN_SHADOW_PASS && fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(.06711056, .00583715)))) < v_ghost) discard;
#endif
#ifdef NEAR_FADE   // last: a dropped neighbour ruins the mip level of texture reads
	if (!IN_SHADOW_PASS) {
		float dith = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(.06711056, .00583715))));
		if (smoothstep(near_fade * .4, near_fade, -VERTEX.z) < dith) discard;
	}
#endif
}
