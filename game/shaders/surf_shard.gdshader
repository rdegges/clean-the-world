shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, diffuse_burley, specular_schlick_ggx;
// A piece of trash coming apart. All motion is computed here from the age: see scripts/world/shards.gd.
#define SHARD
#include "surf.gdshaderinc"
#include "surf_body.gdshaderinc"
