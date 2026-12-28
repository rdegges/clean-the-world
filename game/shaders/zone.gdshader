shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// The charging ring: a lit line on the ground, sweeps running inwards while it charges, and a low curtain of light.
// UV.x = angle 0..1, UV.y = distance from the middle / radius on the ground, or 1 + height on the curtain.

uniform vec3 idle : source_color = vec3(1., .55, .16);
uniform vec3 live : source_color = vec3(.25, .95, 1.);
instance uniform float on = 0.0;        // 0 = nobody inside .. 1 = charging
instance uniform float flash = 0.0;
instance uniform float fade = 1.0;
varying float curtain;

void vertex() { curtain = step(1.02, UV.y); }

void fragment() {
	vec3 col = mix(idle, live, on);
	float a;
	if (curtain > .5) {
		float h = UV.y - 1.02;                  // 0..1
		float bars = .65 + .35 * sin(UV.x * 6.2832 * 60. + TIME * 1.5);
		a = pow(1. - h, 2.6) * (.10 + .08 * on + .45 * flash) * bars;
		a += (.05 * on + .35 * flash) * smoothstep(.06, .0, abs(h - fract(TIME * .55)));
	} else {
		float r = UV.y;
		float line = smoothstep(.955, .965, r) * smoothstep(1., .99, r);
		float dash = step(.35, fract(UV.x * 48. + TIME * .04 * (1. + on)));
		a = line * (.50 + .10 * on) + smoothstep(.90, .905, r) * smoothstep(.935, .93, r) * dash * .40;
		a += smoothstep(.55, 1., r) * (.012 + .004 * on);
		float sweep = fract(-r * 1.0 - TIME * .7);
		a += on * smoothstep(.55, .95, sweep) * smoothstep(1., .95, sweep) * .018 * smoothstep(.15, .5, r);
		a += flash * .30 * smoothstep(.3, 1., r);
	}
	ALBEDO = col * a * fade * 1.3;
}
