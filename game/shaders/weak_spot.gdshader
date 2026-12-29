shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// The weak point of a big wreck: a white-hot core with cracks running out of it, and a ring that closes in on it.
// One quad that faces the camera, drawn a little in front of the metal so that dents do not cut it.

uniform vec3 hot : source_color = vec3(1., .16, .07);
uniform float ring = .45;                // same as WeakSpots.HIT, so what you see is what counts
instance uniform float power = 1.0;      // fades in and out
instance uniform float flare = 0.0;      // 1 = just struck
instance uniform float phase = 0.0;
const float SIZE = 1.9;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 to = CAMERA_POSITION_WORLD - at;
	vec3 w = at + (INV_VIEW_MATRIX * vec4(VERTEX.xy * SIZE, 0., 0.)).xyz + normalize(to) * min(.35, length(to) * .2);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(w, 1.);
}

float hash(float n) { return fract(sin(n * 91.7 + phase * 37.) * 43758.5); }

void fragment() {
	vec2 q = (UV - .5) * SIZE;
	float r = length(q);
	float beat = .5 + .5 * sin(TIME * 5. + phase * 6.);
	float core = exp(-r * r * 260.) * (1.0 + .5 * beat + flare * 2.);
	float haze = exp(-r * r * 13.) * (.14 + .08 * beat + flare * .5);
	// Seven crooked cracks, thick at the core and gone before the ring.
	float a = (atan(q.y, q.x) / 6.2832 + .5) * 7.;
	float n = floor(a);
	float bend = (hash(n) - .5) * .5 + sin(r * 26. + n * 2.3) * .10;
	float far = ring * (.55 + .5 * hash(n + 9.));
	float off = abs(fract(a) - .5 - bend) * r * .9;
	float crack = smoothstep(.022, .0, off) * smoothstep(far, far * .35, r) * smoothstep(.02, .06, r) * (.8 + .6 * beat + flare);
	float shrink = fract(TIME * .8 + phase);
	float closing = smoothstep(.020, .0, abs(r - mix(ring * 1.35, ring * .35, shrink))) * sin(shrink * 3.1416) * .4;
	float edge = smoothstep(.95, .7, r);
	vec3 c = hot * (haze + closing + crack * 1.2) + mix(hot, vec3(1., .85, .65), .75) * core;
	ALBEDO = c * edge * power * 1.25;
}
