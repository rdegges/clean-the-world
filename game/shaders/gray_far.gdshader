// Merged houses and coarse ground of the gray city. A tile has four quarters, and each one hides when the finer ring has it.
shader_type spatial;
render_mode diffuse_burley;
instance uniform int hidden = 0;
varying vec3 v_wall;

void vertex() {
	int quarter = int(COLOR.a * 3.99);
	if ((hidden >> quarter & 1) == 1) VERTEX = vec3(0.);
	v_wall = vec3(UV, step(.5, UV.x));
}

void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	vec2 w = fract(v_wall.xy / vec2(2.6, 3.2));
	float soft = max(fwidth(v_wall.x), fwidth(v_wall.y));
	float pane = step(.28, w.x) * step(w.x, .72) * step(.3, w.y) * step(w.y, .8) * v_wall.z;
	pane = mix(pane, .22 * v_wall.z, smoothstep(.6, 2.4, soft));
	ALBEDO = mix(c * .75, vec3(.03, .04, .05), pane);
	ROUGHNESS = mix(.92, .3, pane);
}
