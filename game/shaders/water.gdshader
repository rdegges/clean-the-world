shader_type spatial;
render_mode depth_draw_always, cull_disabled, specular_schlick_ggx;
#include "surf.gdshaderinc"

uniform vec3 clean_color : source_color = vec3(.05, .22, .30);
uniform vec3 sludge_color : source_color = vec3(.12, .085, .045);
uniform float wave = 1.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
varying vec3 v_wp;

void vertex() { v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz; }

float hgt(vec2 p, float t, float heal) {
	float s = mix(.25, 1., heal);
	return (vnoise(p * .35 + vec2(t * .35, t * .2) * s) * 1.2 + vnoise(p * 1.1 - vec2(t * .5, -t * .3) * s) * .45 * mix(.4, 1., heal)
		+ vnoise(p * 3.1 + vec2(-t, t * .7) * .8 * s) * .16 * heal) * wave;
}

void fragment() {
	vec2 p = v_wp.xz;
	bool inside = all(greaterThan(p, world_rect.xy)) && all(lessThan(p, world_rect.xy + world_rect.zw));
	float edge = smoothstep(0., 30., 128. - max(abs(p.x), abs(p.y)));
	float heal = mix(heal_all, inside ? heal_at(p) : heal_all, edge * .6);
	heal = smoothstep(.12, .85, heal);
	float dist = length(CAMERA_POSITION_WORLD - v_wp);
	float t = TIME, e = .12 + dist * .004;
	float h = hgt(p, t, heal);
	vec3 n = normalize(vec3(h - hgt(p + vec2(e, 0.), t, heal), e * 2.6, h - hgt(p + vec2(0., e), t, heal)));
	n = normalize(mix(n, vec3(0., 1., 0.), clamp(dist / 260., 0., .85)));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.)).xyz) * (FRONT_FACING ? 1. : -1.);

	float raw = texture(depth_tex, SCREEN_UV).r;
	vec4 vp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2. - 1., raw, 1.);
	float depth = max(0., (-vp.z / vp.w) + VERTEX.z);
	vec2 suv = SCREEN_UV + n.xz * .03 * clamp(depth, 0., 1.);
	vec3 below = textureLod(screen_tex, suv, 0.).rgb;
	float murk = 1. - exp(-depth * mix(5., .38, heal));
	vec3 deep = mix(sludge_color, clean_color * .55, heal);
	vec3 shallow = mix(sludge_color * 1.5, clean_color * 1.7 + vec3(0., .05, .04), heal);
	vec3 body = mix(shallow, deep, clamp(depth * .22, 0., 1.));

	// Scum, oil film and floating refuse while the water is sick.
	float bad = 1. - heal;
	vec2 fl = p * .32 + vec2(t * .012, t * .02) + (fbm(p * .5) - .5) * .9;
	float sc = fbm(fl);
	float scum = smoothstep(.50, .66, sc) * bad;
	vec3 scumc = mix(vec3(.19, .155, .085), vec3(.31, .28, .20), vnoise(p * 6.));
	float oil = smoothstep(.36, .5, sc) * smoothstep(.58, .5, sc) * bad;
	vec3 iri = .5 + .5 * cos(vec3(0., 2.1, 4.2) + sc * 60. + dot(NORMAL, VIEW) * 6.);
	body = mix(body, scumc, scum * .85);
	body += iri * oil * .035;
	vec2 q = p * 1.7 + vec2(t * .02, t * .035);
	vec2 id = floor(q);
	float r = hash12(id);
	float bit_ = step(r, .10 * bad * (.4 + scum * 2.)) * smoothstep(.34, .28, length(fract(q) - .5 + (vec2(hash12(id + 5.), hash12(id + 9.)) - .5) * .3));
	body = mix(body, mix(vec3(.38, .36, .30), vec3(.10, .16, .20), hash12(id + 3.)), bit_);

	float foam = smoothstep(.55, .0, depth + (vnoise(p * 2.5 + t * .4) - .5) * .7 + sin(t * .8 + p.x * .1) * .12);
	body = mix(body, mix(vec3(.33, .28, .18), vec3(.9), heal), foam * mix(.55, .75, heal));

	ALBEDO = body * murk;
	EMISSION = below * (1. - murk) * (1. - foam * .7) * mix(vec3(1.), clean_color * 2. + .35, .4 * heal);
	ROUGHNESS = mix(mix(.22, .07, heal), .85, max(max(scum, foam) * .8, bit_));
	SPECULAR = .55;
	METALLIC = 0.;
}
