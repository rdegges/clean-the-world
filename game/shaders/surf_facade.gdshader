shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
#include "surf.gdshaderinc"
#define FACADE
#include "surf_body.gdshaderinc"
