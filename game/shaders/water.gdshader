shader_type spatial;
render_mode depth_draw_always, cull_disabled, specular_schlick_ggx;
#include "surf.gdshaderinc"

uniform vec3 clean_color : source_color = vec3(.05, .22, .30);
uniform vec3 sludge_color : source_color = vec3(.12, .085, .045);
uniform bool portland = false;
uniform float wave = 1.0;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
varying vec3 v_wp;

void vertex() { v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz; }

float hgt(vec2 p, float t, float heal) {
	float s = mix(.25, 1., heal);
	float low = vnoise(p * .35 + vec2(t * .35, t * .2) * s) * 1.2
		+ vnoise(p * 1.1 - vec2(t * .5, -t * .3) * s) * .45 * mix(.4, 1., heal);
	if (heal > 0.) low += vnoise(p * 3.1 + vec2(-t, t * .7) * .8 * s) * .16 * heal;
	return low * wave;
}

void fragment() {
	vec2 p = v_wp.xz;
	bool inside = all(greaterThan(p, world_rect.xy)) && all(lessThan(p, world_rect.xy + world_rect.zw));
	float edge = smoothstep(0., 30., world_rect.z * .5 - max(abs(p.x), abs(p.y)));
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
	float scum = 0., bit_ = 0.;
	// Even a zero probability can pass step() when the hash is exactly zero.
	// Retain the original litter test on recovered water.
	if (bad > 0.) {
		vec2 fl = p * .32 + vec2(t * .012, t * .02) + (fbm(p * .5) - .5) * .9;
		float sc = fbm(fl);
		scum = smoothstep(.50, .66, sc) * bad;
		vec3 scumc = mix(vec3(.19, .155, .085), vec3(.31, .28, .20), vnoise(p * 6.));
		float oil = smoothstep(.36, .5, sc) * smoothstep(.58, .5, sc) * bad;
		vec3 iri = .5 + .5 * cos(vec3(0., 2.1, 4.2) + sc * 60. + dot(NORMAL, VIEW) * 6.);
		body = mix(body, scumc, scum * .85);
		body += iri * oil * .035;
	}
	vec2 q = p * 1.7 + vec2(t * .02, t * .035);
	vec2 id = floor(q);
	float r = hash12(id);
	bit_ = step(r, .10 * bad * (.4 + scum * 2.)) * smoothstep(.34, .28, length(fract(q) - .5 + (vec2(hash12(id + 5.), hash12(id + 9.)) - .5) * .3));
	body = mix(body, mix(vec3(.38, .36, .30), vec3(.10, .16, .20), hash12(id + 3.)), bit_);

	float foam = 1. - smoothstep(.0, .55, depth + (vnoise(p * 2.5 + t * .4) - .5) * .7 + sin(t * .8 + p.x * .1) * .12);
	body = mix(body, mix(vec3(.33, .28, .18), vec3(.9), heal), foam * mix(.55, .75, heal));

	// Broken contact shadows and wavelets where the river meets the bank.
	float contact = 1. - smoothstep(.1, 2.8, depth);
	body *= 1. - .32 * contact;
	body += vec3(.035, .055, .06) * heal * contact * pow(.5 + .5 * sin(depth * 11. - t * 3. + h * 8.), 4.);
	// Start on the quay or bridge, then correct the ray length against
	// the opaque depth buffer so towers behind the quay also reflect.
	vec3 reflected = vec3(0.);
	float blend = 0.;
	if (portland && heal > .05 && dist < 180.) {
		vec3 eye = normalize(v_wp - CAMERA_POSITION_WORLD);
		vec3 mirror = normalize(mix(vec3(0., 1., 0.), n, .22));
		vec3 ray = reflect(eye, mirror);
		float bank = ray.x > .001 ? (144. - p.x) / ray.x : 300.;
		float bridge = ray.z < -.001 && p.y > -84. ? (-84. - p.y) / ray.z : 300.;
		float hit = min(bank, bridge);
		vec3 dir = mat3(VIEW_MATRIX) * ray;
		if (hit > 0. && hit < 230. && ray.y > 0. && dir.z < -.05) {
			for (int i = 0; i < 3; i++) {
				vec3 target = VERTEX + dir * hit;
				vec4 clip = PROJECTION_MATRIX * vec4(target, 1.);
				vec2 uv = clip.xy / clip.w * .5 + .5;
				vec2 border = min(uv, 1. - uv);
				float edge_dist = min(border.x, border.y);
				if (edge_dist <= 0.) break;
				float z = textureLod(depth_tex, uv, 0.).r;
				vec4 point = INV_PROJECTION_MATRIX * vec4(uv * 2. - 1., z, 1.);
				float along = (point.z / max(.00001, point.w) - VERTEX.z) / dir.z;
				if (along < 1. || along > 290.) break;
				float err = abs(along - hit);
				if (err < 2. || i == 2) {
					float fresnel = .02 + .98 * pow(1. - clamp(dot(-eye, mirror), 0., 1.), 5.);
					blend = heal * fresnel * smoothstep(0., .045, edge_dist) * (1. - smoothstep(2., 14., err));
					reflected = textureLod(screen_tex, uv, .7 + min(dist * .009, 1.)).rgb;
					break;
				}
				hit = along;
			}
		}
	}
	// Replace the sky lobe where geometry is visible to avoid double lighting.
	RADIANCE = vec4(reflected, blend);
	ALBEDO = body * murk * (1. - blend);
	EMISSION = below * (1. - murk) * (1. - foam * .7) * mix(vec3(1.), clean_color * 2. + .35, .4 * heal);
	ROUGHNESS = mix(mix(.22, .07, heal), .85, max(max(scum, foam) * .8, bit_));
	SPECULAR = .55;
	METALLIC = 0.;
}
