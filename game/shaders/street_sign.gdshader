shader_type spatial;
#include "surf.gdshaderinc"

uniform bool pole = false;
instance uniform float wear = 1.;
instance uniform float rust_bias = 0.;
instance uniform float dent = 0.;
varying vec2 local;
varying vec2 corner;

void vertex() {
	// Crumple the outer lip only. Leave both faces flat under the lettering.
	if (!pole) {
		float end = smoothstep(1.34, 1.5, VERTEX.x * sign(dent));
		VERTEX.y -= sign(VERTEX.y) * abs(dent) * wear * end;
	}
	local = VERTEX.xy;
	corner = MODEL_MATRIX[3].xz;
}

void fragment() {
	vec2 edge = vec2(1.5, .25) - abs(local);
	float rim = min(edge.x, edge.y);
	float chip = fbm(local * vec2(14., 30.) + corner);
	float streak = vnoise(local * vec2(37., 3.) + corner);
	float rust = smoothstep(.49, .66, chip + rust_bias + .16 * streak + .25 * (1. - smoothstep(.0, .11, rim)));
	vec3 oxide = mix(vec3(.065, .022, .009), vec3(.41, .105, .023), chip);
	if (pole) {
		ALBEDO = mix(vec3(.287, .314, .296), oxide, rust * wear);
		METALLIC = .55 * (1. - rust * wear);
	} else {
		float stripe = smoothstep(.012, .018, rim) * (1. - smoothstep(.029, .035, rim));
		vec3 paint = mix(vec3(.006, .25, .12), vec3(.92), stripe);
		// Vertical runoff below the rim and exposed metal around chipped paint.
		vec3 faded = mix(vec3(.015, .073, .066), vec3(.09, .19, .135), streak);
		vec3 worn = mix(mix(faded, vec3(.54), stripe), oxide, rust);
		ALBEDO = mix(paint, worn, wear);
		EMISSION = ALBEDO * (.5 - .26 * wear);
	}
	ROUGHNESS = mix(.38, .94, wear);
}
