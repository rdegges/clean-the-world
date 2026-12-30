shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Bots that a camera sees through. Kept apart from surf.gdshader because of the "discard", see surf_fade.gdshader.
#define GHOST
#include "surf.gdshaderinc"
#include "surf_body.gdshaderinc"
