// A thin film over both printed faces. Leave the glyphs and their dark outlines
// intact underneath so even the smallest street suffix survives the damage.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never;
#include "surf.gdshaderinc"

instance uniform float abrasion = 0.;
instance uniform vec2 pattern_offset = vec2(0.);
varying vec2 local;

void vertex() {
	local = VERTEX.xy;
}

void fragment() {
	vec2 p = local + pattern_offset;
	float mottling = vnoise(p * vec2(5., 9.));
	float flakes = vnoise(p * vec2(29., 48.));
	float chips = smoothstep(.61, .75, flakes + .19 * (mottling - .5));
	float scrapes = smoothstep(.69, .85, vnoise(vec2(p.x * 6., (p.y + .13 * p.x) * 76.)));
	float damage = max(chips, scrapes);
	// Ease out fine scratches before they can shimmer or swallow distant letters.
	float detail = 1. - smoothstep(.008, .03, length(fwidth(local)));
	float fade = .06 + .24 * mottling;
	ALBEDO = mix(vec3(.19, .128, .064), vec3(.016, .009, .005), damage * detail);
	ALPHA = abrasion * (fade + .53 * damage * detail) * (1. - smoothstep(.14, .2, abs(local.y))) * (1. - smoothstep(1.36, 1.46, abs(local.x)));
}
