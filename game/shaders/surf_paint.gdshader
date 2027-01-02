shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;
// The second robot in split screen: ochre paint and amber lights become blue. Steel stays steel.
uniform vec4 crew_color : source_color = vec4(0.0);
#define REPAINT
#include "surf.gdshaderinc"
#include "surf_body.gdshaderinc"
