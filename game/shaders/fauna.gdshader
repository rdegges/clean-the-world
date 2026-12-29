shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
// Animals. One MultiMesh per species; limbs are posed here from four numbers per animal, so a flock costs
// the CPU one small buffer. fauna.gd merges the model parts and stores:
//   CUSTOM0 = part id, pivot       CUSTOM1 = parent part id, parent pivot
//   INSTANCE_CUSTOM = phase (rad), effort 0..1, pose 0..1, head pitch -1..1 (up..down)
//   pose: birds 0 = flying, 1 = wings closed. Insects ignore INSTANCE_CUSTOM.xy and steer themselves.
#include "surf.gdshaderinc"
global uniform vec3 player_pos;
global uniform vec3 player_pos_2;   // split screen, else far away

uniform int kind = 0;            // 0 bird, 1 quadruped, 2 swims with its tail up and down, 3 swims sideways, 4 insect, 5 seal
uniform float stride = .55;      // leg swing (rad)
uniform float bound = 0.;        // 1: front and hind legs work in pairs (rabbit, squirrel)
uniform float flap = .85;        // wing swing (rad)
uniform float dihedral = .10;
uniform float upright = .45;     // how much a perched bird rears up (rad)
uniform vec3 hip = vec3(0.);
uniform float body_len = 1.;
uniform float head_down = 1.1;   // rad at head pitch 1
uniform float neck_out = 0.;    // rad a long neck stretches forward in flight
uniform float fuzz = 1.;         // fur and feather mottling, per metre
uniform vec2 insect_heal = vec2(.3, .4);   // local heal at which insects fade in (a < b) or out (a > b)

varying vec3 v_lp;
varying flat float v_gloss;

vec3 rx(vec3 p, vec3 o, float a) {      // + lifts what is in front (-Z) ... tips the nose up
	float c = cos(a), s = sin(a);
	p -= o;
	return o + vec3(p.x, c * p.y - s * p.z, s * p.y + c * p.z);
}
vec3 ry(vec3 p, vec3 o, float a) {
	float c = cos(a), s = sin(a);
	p -= o;
	return o + vec3(c * p.x + s * p.z, p.y, c * p.z - s * p.x);
}
vec3 rz(vec3 p, vec3 o, float a) {
	float c = cos(a), s = sin(a);
	p -= o;
	return o + vec3(c * p.x - s * p.y, s * p.x + c * p.y, p.z);
}

// 0 at the base of the neck, 1 a little further up: the joint bends instead of hinging.
float neck(vec3 p, vec3 piv) {
	return smoothstep(-.02, .24, dot(p - piv, vec3(0., .55, -.83)) / body_len);
}

void vertex() {
	v_lp = VERTEX;
	v_gloss = clamp(UV.y, 0., .49) / .49;
	int part = int(CUSTOM0.x + .5);
	vec3 piv = CUSTOM0.yzw;
	vec3 p = VERTEX;
	vec3 n = p + NORMAL * .01;
	float ph = INSTANCE_CUSTOM.x, amp = INSTANCE_CUSTOM.y, pose = INSTANCE_CUSTOM.z, look = INSTANCE_CUSTOM.w;
	float seed = fract(float(INSTANCE_ID) * .618);
	float tail_t = TIME * 1.7 + seed * 30.;

	if (kind == 0) {
		float shut = smoothstep(.35, .65, pose);
		if (part == 7 || part == 8) {
			float side = part == 7 ? -1. : 1.;
			float s = abs(p.x - piv.x) / body_len;
			float th = dihedral + amp * flap * (sin(ph) + .12) - amp * .35 * s * cos(ph) * flap;
			th *= side;
			p = rz(p, piv, th);
			n = rz(n, piv, th);
			p = mix(p, piv, shut);
			n = p + normalize(n - p + 1e-5) * .01;
		} else if (part == 9) {
			p = mix(vec3(0., piv.y, p.z * .5), p, shut);
			n = p + (n - v_lp);
		} else if (part == 2 || part == 3) {
			float sw = sin(ph + (part == 2 ? 0. : PI)) * amp * .75 * shut;
			float a = mix(-1.35, sw, shut);
			p = rx(p, piv, a);
			n = rx(n, piv, a);
		} else if (part == 1) {
			float a = -look * head_down - upright * shut - neck_out * (1. - shut);
			float w = neck(p, piv);
			p = rx(p, piv, a * w);
			n = rx(n, piv, a * w);
			float turn = sin(TIME * .9 + seed * 40.) * sin(TIME * .37 + seed * 9.) * .7 * shut * (1. - abs(look));
			p = ry(p, piv, turn * w);
			n = ry(n, piv, turn * w);
		} else if (part == 6) {
			float a = sin(tail_t) * .05;
			p = rx(p, piv, a);
			n = rx(n, piv, a);
		}
		if (part != 2 && part != 3) {
			p = rx(p, hip, upright * shut);
			n = rx(n, hip, upright * shut);
		}
	} else if (kind == 1) {
		int leg = part >= 12 ? part - 10 : part;
		if (leg >= 2 && leg <= 5) {
			bool front = leg <= 3;
			float off = mix((leg == 2 || leg == 5) ? 0. : PI, front ? 0. : 2.5, bound);
			float a = sin(ph + off) * amp * stride;
			float bend = max(0., cos(ph + off)) * amp * stride * 1.5;
			if (part >= 12) {
				float k = front ? -bend : bend * .7;
				p = rx(p, piv, k);
				n = rx(n, piv, k);
				piv = CUSTOM1.yzw;
			}
			p = rx(p, piv, a);
			n = rx(n, piv, a);
		} else if (part == 1) {
			float w = neck(p, piv);
			float a = -look * head_down + sin(ph * 2. + .6) * amp * .05;
			p = rx(p, piv, a * w);
			n = rx(n, piv, a * w);
			float turn = sin(TIME * .5 + seed * 40.) * sin(TIME * .23 + seed * 9.) * .6 * w * (1. - amp) * (1. - max(look, 0.));
			p = ry(p, piv, turn);
			n = ry(n, piv, turn);
		} else if (part == 6) {
			float w = length(p - piv) / body_len;
			float a = sin(tail_t * (1. + amp * 2.)) * .35 * w;
			p = ry(p, piv, a);
			n = ry(n, piv, a);
			p = rx(p, piv, -amp * .28);
			n = rx(n, piv, -amp * .28);
		}
		float bob = mix(abs(sin(ph)) * .022, 0., bound) * amp * body_len;
		p.y += bob;
		n.y += bob;
		if (bound > .5) {       // spine flexes as it hops
			float a = sin(ph + .6) * amp * .16;
			p = rx(p, hip, a);
			n = rx(n, hip, a);
		}
	} else if (kind == 2 || kind == 3) {
		float b = clamp(p.z / body_len + .25, 0., 1.);
		float w = b * b * amp * body_len * .30;
		float d = sin(ph - p.z / body_len * 2.4) * w;
		float dn = sin(ph - n.z / body_len * 2.4) * w;
		if (kind == 2) {
			p.y += d; n.y += dn;
			p.y += -max(0., -p.z / body_len - .15) * look * body_len * .5;
		} else {
			p.x += d; n.x += dn;
		}
		if (part == 2 || part == 3) {
			float a = sin(ph * .5) * .15 * (part == 2 ? 1. : -1.);
			p = rz(p, piv, a);
			n = rz(n, piv, a);
		}
	} else if (kind == 5) {
		if (part == 1) {
			float w = smoothstep(0., .5, length(p - piv));
			float sway = sin(TIME * .55 + seed * 40.);
			p = ry(p, piv, sway * .55 * w);
			n = ry(n, piv, sway * .55 * w);
			float a = (.18 * sin(TIME * .8 + seed * 13.) + max(0., sin(TIME * .31 + seed * 7.)) * .30 + look * .4) * w;
			p = rx(p, piv, a);
			n = rx(n, piv, a);
		} else if (part >= 2 && part <= 5) {
			float a = sin(ph + float(part) * 1.6) * amp * .4;
			p = rx(p, piv, a);
			n = rx(n, piv, a);
		}
		p.y += sin(TIME * 1.1 + seed * 20.) * .006 * smoothstep(.1, .4, p.y);     // breathing
	}
	n -= p;

	if (kind == 4) {
		// home is the instance position; it roams around it with a jittery, wind-blown path
		vec3 home = MODEL_MATRIX[3].xyz;
		float t = TIME * INSTANCE_CUSTOM.y + INSTANCE_CUSTOM.x * 100.;
		float r = INSTANCE_CUSTOM.z;
		vec3 q0, q1;
		for (int i = 0; i < 2; i++) {
			float u = t - float(i) * .06;
			vec3 q = vec3(sin(u * .43) + sin(u * 1.13 + 2.) * .5 + sin(u * 3.7) * .10, 0., cos(u * .37 + 1.) + sin(u * .97) * .5 + cos(u * 3.1) * .10) * r;
			q.y = (sin(u * .71) * .5 + .5) * r * .30 + sin(u * 5.3) * r * .05 + abs(sin(u * 2.3)) * r * .06;
			if (i == 0) { q0 = q; } else { q1 = q; }
		}
		vec2 away = home.xz + q0.xz - player_pos.xz;
		vec2 away_2 = home.xz + q0.xz - player_pos_2.xz;
		if (dot(away_2, away_2) < dot(away, away)) away = away_2;
		float near = 1. - smoothstep(.6, 2.4, length(away));
		q0.xz += normalize(away + 1e-4) * near * 1.2;
		q0.y += near * .5;
		vec3 v = q0 - q1;
		float on = smoothstep(insect_heal.x, insect_heal.y, heal_at(home.xz)) * INSTANCE_CUSTOM.w;
		if (part == 7 || part == 8) {
			float side = part == 7 ? -1. : 1.;
			float glide = smoothstep(-.2, .5, sin(t * .9));
			float a = mix(.9, sin(TIME * (22. + INSTANCE_CUSTOM.x * 8.)) * .95 + .35, glide) * side;
			p = rz(p, piv, a);
			n = rz(piv + NORMAL * .01, piv, a) - piv;
		}
		p = rx(p, vec3(0.), .25);
		p = ry(p, vec3(0.), atan(-v.x, -v.z));
		mat3 m = mat3(MODEL_MATRIX);
		p = p * on + (q0 * m) / max(dot(m[0], m[0]), .001);
		if (on < .02) {
			p = vec3(0.);
		}
	}
	VERTEX = p;
	NORMAL = normalize(n + 1e-6);
}

void fragment() {
	vec3 col = pow(COLOR.rgb, vec3(2.2));
	float g = v_gloss;
	// strands: stretched noise along the body
	vec2 q = vec2(v_lp.x * 1.3 + v_lp.y, v_lp.z * .28 + v_lp.y * .15) * fuzz;
	float hair = vnoise(q * 90.) * .6 + vnoise(q * 37. + 9.) * .4;
	float fade = clamp(1.6 - length(VERTEX) * .10, 0., 1.);
	float fur = (hair - .5) * (1. - smoothstep(.2, .5, g)) * fade;
	col *= 1. + fur * .75;
	float rim = pow(1. - clamp(dot(NORMAL, VIEW), 0., 1.), 3.);
	col *= 1. + rim * .5 * (1. - g);
	ALBEDO = clamp(col, 0., 1.) * mix(.6, 1., COLOR.a);
	ROUGHNESS = mix(.82, .12, smoothstep(.05, 1., g)) - fur * .1;
	SPECULAR = mix(.22, .6, g);
	AO = COLOR.a;
	AO_LIGHT_AFFECT = .2;
	if (kind == 4) {
		BACKLIGHT = col * .6;
	}
}
