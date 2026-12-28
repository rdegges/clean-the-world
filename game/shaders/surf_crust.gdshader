shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Slabs of packed scrap: the same look with cheaper texturing.
#define CRUST
#include "surf.gdshaderinc"
#include "surf_body.gdshaderinc"
