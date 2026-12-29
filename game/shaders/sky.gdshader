shader_type sky;
render_mode use_half_res_pass;

uniform vec3 top_color : source_color = vec3(.2);
uniform vec3 horizon_color : source_color = vec3(.5);
uniform vec3 sun_color : source_color = vec3(1.);
uniform float clouds = .5;
uniform float ruin = 1.;
uniform float stars = 0.;

float h2(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float vn(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y); }
float fb(vec2 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vn(p); p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p; a *= .5; } return s; }

void sky() {
	if (AT_HALF_RES_PASS) {
		// Below the horizon the cloud blend has exactly zero weight, including
		// in the radiance cubemap. Keep edge texel RGB for bilinear filtering.
		if (EYEDIR.y < -.05) {
			COLOR = horizon_color;
			ALPHA = 0.;
		} else {
			vec2 uv = EYEDIR.xz / max(EYEDIR.y + .12, .05);
			float t = TIME * .004;
			float d = fb(uv * .8 + t) * .65 + fb(uv * 2.3 - t * 1.7 + 9.) * .35;
			float cov = smoothstep(.62 - clouds * .34, .80 - clouds * .16, d);
			vec2 sd = LIGHT0_DIRECTION.xz * .12;
			float d2 = fb((uv + sd) * .8 + t) * .65 + fb((uv + sd) * 2.3 - t * 1.7 + 9.) * .35;
			float lit = clamp(.55 + (d - d2) * 3.5, 0., 1.);
			vec3 c = mix(mix(top_color, horizon_color, .35) * mix(.75, .45, ruin), mix(horizon_color, sun_color, .5) * mix(1.25, .85, ruin), lit);
			// Bright sunward cloud rims above cooler shaded bases.
			float rim = pow(max(dot(EYEDIR, LIGHT0_DIRECTION), 0.), 5.);
			vec3 daylight = mix(vec3(.31, .49, .68), vec3(1.8, 1.65, 1.4), lit);
			daylight += vec3(1.2, .94, .63) * (1. - cov) * rim;
			COLOR = mix(daylight, c, ruin);
			ALPHA = cov * smoothstep(.015, .165, EYEDIR.y);
		}
	} else {
		float y = max(EYEDIR.y, 0.);
		vec3 c = mix(horizon_color, top_color, pow(y, mix(.34, .8, ruin)));
		float s = LIGHT0_ENABLED ? max(dot(EYEDIR, LIGHT0_DIRECTION), 0.) : 0.;
		c += sun_color * (pow(s, 14.) * .12 + pow(s, 95.) * .48) * mix(1., 1.25, ruin);
		float disc = smoothstep(.9993, .9997, s) * (1. - ruin * .55);
		if (stars > 0.) {
			vec2 q = EYEDIR.xz / (EYEDIR.y + .3) * 90.;
			float r = h2(floor(q));
			c += step(.994, r) * smoothstep(.35, .0, length(fract(q) - .5)) * stars * y;
		}
		c = mix(c, HALF_RES_COLOR.rgb, HALF_RES_COLOR.a * mix(.92, .7, ruin * .5));
		if (!AT_CUBEMAP_PASS) c += sun_color * disc * 7. * (1. - HALF_RES_COLOR.a * .85);
		// Layered ridgelines behind the river. Sample direction so the horizon wraps.
		if (ruin < 1. && y < .20 && EYEDIR.y >= 0.) {
			vec2 q = normalize(EYEDIR.xz) * 5.;
			float ridge = fb(q) * .17 + fb(q * 6.) * .022;
			float foothills = fb(q * 1.7 + 5.) * .098 + vn(q * 100.) * .006;
			c = mix(c, vec3(.23, .40, .52), (1. - smoothstep(ridge, ridge + .003, y)) * (1. - ruin) * .78);
			c = mix(c, vec3(.105, .23, .30), (1. - smoothstep(foothills, foothills + .002, y)) * (1. - ruin) * .84);
		}
		// Smog bank
		float sm = exp(-y * 9.) * ruin;
		c = mix(c, horizon_color * .82, sm * .8);
		if (EYEDIR.y < 0.) {
			// Ground irradiance in the environment map. Diffuse reflections
			// pick up warmer pavement and cool grass as the smog clears.
			vec3 ground = mix(vec3(.235, .255, .18), vec3(.115, .097, .078), ruin);
			vec3 bounced = ground * (horizon_color * .64 + sun_color * LIGHT0_ENERGY * .28);
			c = mix(c, bounced, smoothstep(0., .23, -EYEDIR.y));
		}
		COLOR = c;
	}
}
