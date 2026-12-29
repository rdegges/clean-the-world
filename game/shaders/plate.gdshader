shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;
// Follow the hazard stripes, with a pair of chevrons pointing into the tread.
instance uniform float glow = 0.0;

void fragment() {
	vec2 p = abs(UV - .5) * vec2(3.4, 2.6);
	vec2 inset = vec2(1.7, 1.3) - p;
	float edge = min(inset.x, inset.y);
	float rim = 1.0 - smoothstep(.04, .09, abs(edge - .10));
	float arrow = 1.0 - smoothstep(.075, .13, abs(p.x - .57 - .7 * p.y));
	arrow *= 1.0 - smoothstep(.50, .56, p.y);
	ALBEDO = vec3(1.5, .85, .14) * (.09 + .85 * rim + arrow) * glow;
}
