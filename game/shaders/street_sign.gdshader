shader_type spatial;
#include "surf.gdshaderinc"

varying vec2 local;
varying vec2 corner;

void vertex() {
	local = VERTEX.xy;
	corner = MODEL_MATRIX[3].xz;
}

void fragment() {
	float clean = heal_at(corner);
	vec2 edge = vec2(1.5, .25) - abs(local);
	float rim = min(edge.x, edge.y);
	float chip = fbm(local * vec2(14., 30.) + corner);
	float rust = smoothstep(.62, .8, chip + .28 * (1. - smoothstep(.0, .09, rim)));
	float stripe = smoothstep(.012, .018, rim) * (1. - smoothstep(.029, .035, rim));
	vec3 enamel = mix(vec3(.012, .105, .085), vec3(.006, .25, .12), clean);
	vec3 paint = mix(enamel, vec3(.92), stripe);
	ALBEDO = mix(paint, vec3(.25, .077, .023), rust * (1. - clean));
	ROUGHNESS = mix(.94, .38, clean);
	EMISSION = ALBEDO * (.24 + .26 * clean);
}
