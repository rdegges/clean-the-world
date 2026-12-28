shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Kept apart from surf.gdshader: any shader with "discard" loses the cheap depth and shadow passes.
#define NEAR_FADE
#include "surf.gdshaderinc"
#include "surf_body.gdshaderinc"
