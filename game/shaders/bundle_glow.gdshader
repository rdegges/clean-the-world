shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// Marks scrap left behind: a warm haze around the bundle and a thin shaft of light with embers rising in it.
// One quad that turns to the camera around the vertical axis. Its size does not follow the bundle's scale.

uniform vec3 hot : source_color = vec3(1., .56, .18);
instance uniform float phase = 0.0;
varying float far;
const vec2 SIZE = vec2(2.6, 4.2);

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 side = normalize(cross(vec3(0., 1., 0.), CAMERA_POSITION_WORLD - at));
	float k = length(MODEL_MATRIX[0].xyz);
	vec3 w = at + side * VERTEX.x * SIZE.x * min(1., k * 1.6) + vec3(0., (VERTEX.y + .5) * SIZE.y * min(1., k * 1.6) - .5, 0.);
	far = distance(CAMERA_POSITION_WORLD, at);
	// Towards the camera a little, so rubble around the bundle does not cut the haze.
	w += normalize(CAMERA_POSITION_WORLD - w) * min(.5, far * .1);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(w, 1.);
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 43758.5); }

void fragment() {
	vec2 q = vec2((UV.x - .5) * SIZE.x, (1. - UV.y) * SIZE.y - .5);
	float t = TIME + phase * 20.;
	float breathe = .85 + .15 * sin(t * 2.2);
	float haze = exp(-dot(vec2(q.x, q.y - .35), vec2(q.x, q.y - .35)) * 3.2) * .26 * breathe;
	float up = clamp(q.y / 3.4, 0., 1.);
	float shaft = exp(-q.x * q.x * mix(60., 260., up)) * pow(1. - up, 1.6) * smoothstep(0., .4, q.y) * .30 * breathe;
	vec2 g = vec2(q.x * 9., q.y * 3. - t * .9);
	vec2 c = floor(g);
	float r = hash(c + phase);
	vec2 o = fract(g) - .5 - (vec2(r, fract(r * 7.)) - .5) * .5;
	float ember = step(.80, r) * smoothstep(.20, .0, length(o * vec2(1., 3.))) * exp(-q.x * q.x * 9.) * (1. - up) * smoothstep(.1, .5, q.y);
	float edge = smoothstep(.5, .3, abs(UV.x - .5)) * smoothstep(0., .08, 1. - UV.y);
	ALBEDO = hot * (haze + shaft + ember * .8) * edge * smoothstep(110., 60., far);
}
