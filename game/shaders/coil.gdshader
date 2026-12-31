shader_type spatial;
render_mode unshaded, shadows_disabled;

instance uniform bool arc = false;
instance uniform float charge = 0.0;
varying float level;

void vertex() {
	// Mesh coordinates are in the Reclaimer's space. Keep each tube section together.
	level = (VERTEX.y - 5.58) / 1.32;
	if (arc) {
		float section = round((7.23 - VERTEX.y) * (16.0 / 1.32));
		float seed = section * 47.3 + floor(TIME * 18.0) * 13.7 + sign(VERTEX.x + 0.6);
		vec2 jitter = fract(sin(seed * vec2(1.0, 2.17)) * 4375.3) - 0.5;
		VERTEX.xz += jitter * 0.36 * sin(section * PI / 16.0);
	}
}

void fragment() {
	vec3 blue = vec3(0.09, 0.62, 1.0);
	if (arc) {
		ALBEDO = blue * (2.0 + 8.0 * charge);
	} else {
		float fill = 1.0 - smoothstep(charge - 0.06, charge + 0.06, level);
		ALBEDO = blue * (0.16 + fill * (0.9 + 5.0 * charge));
	}
}
