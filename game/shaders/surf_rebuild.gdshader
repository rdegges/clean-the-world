shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// Only used while a building turns from ruin to whole.
#define FACADE
#define REBUILD
#include "surf.gdshaderinc"
#include "surf_body.gdshaderinc"
