// Plain river of the streamed city: still water that reflects the sky, with slow ripples.
shader_type spatial;
render_mode specular_schlick_ggx;
varying vec3 v_wp;

void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

void fragment() {
	vec2 p = v_wp.xz;
	float fade = 1. / (1. + -VERTEX.z * .02);
	vec2 n = vec2(sin(p.x * .7 + p.y * .3 + TIME * .9) + sin(p.x * .23 - p.y * .51 + TIME * .6), sin(p.y * .8 - p.x * .2 + TIME) + sin(p.y * .31 + p.x * .43 - TIME * .7)) * .018 * fade;
	NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(n.x, 0., n.y));
	ALBEDO = vec3(.035, .05, .05);
	ROUGHNESS = .12;
	SPECULAR = .6;
}
