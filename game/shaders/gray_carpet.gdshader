// Trash from far away: one surface for a patch of 32 m, with 16 fields that sink when their trash is gone.
shader_type spatial;
render_mode diffuse_burley;
#include "surf.gdshaderinc"
instance uniform vec4 left_0 = vec4(1.);
instance uniform vec4 left_1 = vec4(1.);
instance uniform vec4 left_2 = vec4(1.);
instance uniform vec4 left_3 = vec4(1.);
varying vec3 v_p;
varying flat float v_layer;

void vertex() {
	int field = int(UV.x + .5);
	vec4 row = field < 4 ? left_0 : field < 8 ? left_1 : field < 12 ? left_2 : left_3;
	VERTEX.y = mix(-.6, VERTEX.y, row[field % 4]);
	v_p = VERTEX;
	v_layer = UV.y;
}

void fragment() {
	vec4 a = texture(surf_albedo, vec3(v_p.xz * .55, v_layer));
	float n = vnoise(v_p.xz * 3.1) * .7 + vnoise(v_p.xz * 9.7) * .6;
	ALBEDO = pow(COLOR.rgb * (.75 + .4 * vnoise(v_p.xz * .7)), vec3(2.2)) * (.35 + n) * (.5 + a.g);
	ROUGHNESS = .9;
}
