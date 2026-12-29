shader_type spatial;
render_mode cull_disabled, specular_disabled;
// Blades of grass. Mesh is made in flora.gd: UV = (across, along), UV2 = blade root, COLOR.r = blade random,
// COLOR.g = 1 on the turf cards that fill the gaps between the real blades.
// INSTANCE_CUSTOM = tone, height, broad patches (all baked on the CPU, so there is no noise here).
// The roots take the colour of ground.gdshader's turf, so the lawn has no visible clumps or edges.
#include "surf.gdshaderinc"
global uniform vec3 player_pos;
global uniform vec3 player_pos_2;   // split screen, else far away

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform float fade_begin = 38.;
uniform float fade_end = 55.;
uniform float widen = 0.;       // extra blade width per metre of distance

varying vec3 v_root;            // colours
varying vec3 v_tip;
varying vec4 v_t;               // atlas uv, along, is turf (alpha threshold in the fraction)

void vertex() {
	vec3 org = MODEL_MATRIX[3].xyz;
	mat3 m = mat3(MODEL_MATRIX);
	float t = UV.y, rnd = COLOR.r, turf = COLOR.g;
	float tone = INSTANCE_CUSTOM.x, patchy = INSTANCE_CUSTOM.z;
	vec3 root = vec3(UV2.x, 0., UV2.y);
	vec2 rw = org.xz + (m * root).xz;
	float heal = heal_constant >= 0. ? heal_constant : textureLod(heal_map, (rw - world_rect.xy) / world_rect.zw, 0.).r;
	float cam = distance(org, CAMERA_POSITION_WORLD);

	// Blades push through one by one, then keep getting taller.
	float s0 = .25 + rnd * .22 + (patchy - .5) * .25;
	float g = smoothstep(s0, s0 + .14, heal) * mix(.55, 1., smoothstep(.35, .95, heal));
	g *= mix(.6, 1.35, patchy) * (.7 + .6 * INSTANCE_CUSTOM.y);
	g *= 1. - smoothstep(fade_begin, fade_end, cam + rnd * (fade_end - fade_begin) * .4);
	vec3 off = VERTEX - root;
	off.xz *= min(1., g * 1.3);
	off.y *= mix(g, min(g, 1.), turf);
	off *= smoothstep(.0, mix(.02, .35, turf), g);
	off += NORMAL * (UV.x - .5) * (1. - turf) * (.0055 + min(cam * .0006, .02)) * (1. - t * t) * step(.02, g) * 2.;
	off.xz *= 1. + cam * widen * turf;

	vec3 w = m * off;
	float t2 = t * t;
	vec2 dir = vec2(.83, .55);
	float q = dot(rw, dir), c = dot(rw, vec2(-.55, .83));
	float roll = .5 + .30 * sin(q * .42 - TIME * 1.35 + sin(c * .21 + TIME * .3) * 1.4) + .20 * sin(q * 1.27 - TIME * 2.6 + c * .6);
	float bend = (roll * .95 - .12) * g;
	float quiver = sin(TIME * (4.2 + rnd * 2.) + rnd * 50.) * .018;
	w.xz += (dir * bend * mix(.30, .14, turf) + vec2(quiver, -quiver)) * t2;
	w.y -= bend * bend * .10 * t2;
	// The robot tramples and parts it.
	vec3 who = distance(rw, player_pos.xz) < distance(rw, player_pos_2.xz) ? player_pos : player_pos_2;
	vec2 away = rw - who.xz;
	float pd = length(away);
	float push = (1. - smoothstep(.35, 1.35, pd)) * (1. - smoothstep(.8, 2., abs(org.y - who.y)));
	w.xz += away / max(pd, .05) * push * .32 * t;
	w.y *= 1. - push * .72;
	VERTEX = root + w * m / max(dot(m[0], m[0]), .001);
	NORMAL = normalize(vec3(w.x, 0., w.z) * .7 + vec3(NORMAL.x * (UV.x - .5) * .5, 1., NORMAL.z * (UV.x - .5) * .5));

	// Same mix as the turf in ground.gdshader, from the average of the same texture.
	vec3 base = textureLod(surf_albedo, vec3(rw / 9., 13.), 5.).rgb;
	float green = smoothstep(.45, .9, heal);
	base *= mix(vec3(1.7, 1.35, .75), vec3(.89, 1.28, .83), green);
	float dry = (1. - smoothstep(.42, .85, heal + (rnd - .5) * .2 + (patchy - .5) * .2)) + step(.965, rnd) * (1. - turf) * .5;
	vec3 tip = base * mix(vec3(1.55, 1.42, 1.30), vec3(2.05, 1.65, 1.35), tone * .6 + rnd * .4);
	tip = mix(tip, vec3(.27, .205, .10) * (.75 + .5 * rnd), min(dry, 1.) * .85);
	v_root = mix(base, vec3(.12, .092, .048), dry * .35) * mix(.92, 1., min(cam * .06, 1.));
	v_tip = tip * (.81 + .35 * tone) * mix(vec3(.78, .96, 1.12), vec3(1.23, 1.06, .86), patchy);
	v_t = vec4(mix(vec2(259., 2045.) / 2048., vec2(509., 1795.) / 2048., UV), t, turf * mix(.49, .32, min(cam / 45., 1.)));
}

void fragment() {
	float t = v_t.z, lum = 1.;
	if (v_t.w > .05) {
		vec4 s = texture(atlas, v_t.xy);
		if (s.a < v_t.w) {
			discard;
		}
		lum = .72 + s.r * .62;
	}
	vec3 col = mix(v_root, v_tip, t * t * .35 + t * .65) * mix(1., lum, .3 + .7 * t);
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ALBEDO = col * (1. - wetness * .2);
	BACKLIGHT = col * vec3(.5, .55, .3) * t;
	ROUGHNESS = .85;
}
