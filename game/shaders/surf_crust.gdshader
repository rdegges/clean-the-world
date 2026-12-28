shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Junk slabs that lie on a heap and sink with it.
#define CRUST
#include "surf.gdshaderinc"
#include "surf_body.gdshaderinc"
