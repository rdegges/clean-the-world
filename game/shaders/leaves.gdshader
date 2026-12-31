shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;
// Foliage cards. Vertex layout is documented in tools/blender/nature.py.
#include "surf.gdshaderinc"
global uniform vec3 player_pos;
global uniform vec3 player_pos_2;   // split screen, else far away

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D atlas_data : filter_linear_mipmap, repeat_disable;
uniform float min_heal = 0.0;   // irrigated plants beside a running fountain
uniform float grow = 1.0;       // the thinned-out far LOD uses bigger cards
uniform float sway = 1.0;
uniform bool detail = true;      // leaf relief; off for the far LOD
uniform float near_fade = 4.5;  // m: dissolve between here and 45 % of it, so crowns never block the camera
uniform float fade_end = 0.0;   // small plants shrink away before this distance (m)

varying float v_heal;
varying flat vec3 v_card;       // growth, start, random
varying flat float v_tint;

void vertex() {
	vec3 org = MODEL_MATRIX[3].xyz;
	vec3 piv = vec3(UV2, CUSTOM0.x);
	float start = CUSTOM0.y;
	float rnd = CUSTOM0.w;
	float seed = INSTANCE_CUSTOM.z;
	v_heal = max(min_heal, heal_at(org.xz));
	float g = 1.;
	if (start > -.5) {
		float s0 = start * 1.15 - .10 + (seed - .5) * .06;
		g = smoothstep(s0, s0 + .20, v_heal);
	} else if (start > -1.5) {
		g = mix(.75, 1., v_heal);
	}
	v_card = vec3(g, start, fract(rnd * 7.13 + seed * 3.7));
	v_tint = 1. + INSTANCE_CUSTOM.x;
	float k = g * grow;
	if (fade_end > 0.) {
		k *= 1. - smoothstep(fade_end * .75, fade_end, distance(org, CAMERA_POSITION_WORLD));
	}
	VERTEX = piv + (VERTEX - piv) * k;

	// Wind: a slow gust that rolls over the city, plus a quick flutter per leaf.
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	vec2 dir = vec2(.83, .55);
	float gust = .45 + .55 * sin(TIME * .55 - dot(org.xz, dir) * .06 + sin(TIME * .21) * 2.);
	float reach = distance(VERTEX, piv) * CUSTOM0.z;
	float hgt = clamp((wp.y - org.y) * .10, 0., 1.);
	float lean = (sin(TIME * 1.15 + dot(wp.xz, dir) * .35 + seed * 6.) * .5 + .5) * gust;
	vec3 w = vec3(dir.x, 0., dir.y) * lean * (.05 * hgt + reach * .16);
	float fl = TIME * (3.1 + rnd * 1.7) + rnd * 40.;
	w += vec3(sin(fl), sin(fl * 1.31 + 1.), cos(fl * .87)) * reach * (.018 + .045 * gust);
	mat3 m = mat3(MODEL_MATRIX);
	VERTEX += w * m * sway / max(dot(m[0], m[0]), .001);
}

void fragment() {
	bool cut = false;   // discard only after the texture reads: a dropped neighbour ruins their mip level
	if (!IN_SHADOW_PASS && near_fade > 0.) {
		float dith = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(.06711056, .00583715))));
		float keep = smoothstep(near_fade * .45, near_fade, length(VERTEX));
		// and keep a window open between the camera and the robot
		for (int i = 0; i < 2; i++) {
			vec3 p = (VIEW_MATRIX * vec4((i == 0 ? player_pos : player_pos_2) + vec3(0., 1.2, 0.), 1.)).xyz;
			if (p.z < -1. && p.z > -12. && VERTEX.z > p.z + .4) {
				keep = min(keep, .12 + smoothstep(.7, 1.7, length(VERTEX.xy - p.xy * VERTEX.z / p.z) * p.z / min(VERTEX.z, -.1)));
			}
		}
		cut = keep < dith;
	}
	vec4 t = texture(atlas, UV);
	vec4 d = detail ? texture(atlas_data, UV) : vec4(.5, .5, .3, .6);
	vec2 dx = dFdx(UV) * 2048., dy = dFdy(UV) * 2048.;
	float mip = max(0., .5 * log2(max(dot(dx, dx), dot(dy, dy))));
	// Leaves of one card open one after another; mips lose coverage, so give it back.
	float gain = v_card.y < -1.5 ? .04 : .15;       // bare twigs must stay thin
	if (cut || t.a * (1. + mip * gain) < .45 || d.b * .55 > v_card.x * 1.2 + step(v_card.y, -.5)) {
		discard;
	}
	float ao = COLOR.a;
	vec3 col = t.rgb * pow(COLOR.rgb, vec3(2.2)) * v_tint * mix(.88, 1.12, v_card.z);
	float lum = dot(col, vec3(.3, .55, .15));
	float green = clamp((col.g - max(col.r, col.b) * .9) * 24., 0., 1.);
	if (v_card.y > -.5) {
		// young and thirsty growth is yellow-green, and only leaves are: petals keep their colour
		float thirsty = 1. - smoothstep(.35, .82, v_heal);
		col = mix(col, lum * vec3(1.55, 1.18, .42), thirsty * green * .6);
	} else {
		float dead = 1. - smoothstep(.2, .6, v_heal);
		col = mix(col, vec3(lum) * vec3(1.02, .95, .86), dead * .55);
		col *= 1. - dead * .22;
	}
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;       // the normal belongs to the crown, not to the card
	}
	if (detail) {
		vec3 p1 = dFdx(VERTEX), p2 = dFdy(VERTEX);
		vec2 u1 = dFdx(UV), u2 = dFdy(UV);
		vec3 T = p1 * u2.y - p2 * u1.y, B = p2 * u1.x - p1 * u2.x;
		float il = inversesqrt(max(max(dot(T, T), dot(B, B)), 1e-20));
		vec2 dn = (d.xy * 2. - 1.) * (1. - clamp(mip * .3, 0., 1.));
		NORMAL = normalize(NORMAL + (T * dn.x - B * dn.y) * il * .55);
	}
	ALBEDO = col * mix(.45, 1., ao) * (1. - wetness * .2);
	BACKLIGHT = col * vec3(1.05, 1.1, .7) * d.a * .85 * mix(.4, 1., ao);
	float blossom = smoothstep(.055, .30, col.r - col.g) * smoothstep(.04, .2, col.b) * v_heal;
	ALBEDO *= mix(vec3(1.), vec3(1.18, .82, .95), blossom);
	BACKLIGHT += col * vec3(1.25, .56, .48) * blossom * ao;
	ROUGHNESS = mix(.62, .32, wetness);
	SPECULAR = .28 * ao;
	AO = ao;
	AO_LIGHT_AFFECT = .35;
}
