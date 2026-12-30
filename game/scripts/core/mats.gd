class_name Mats
## Shared materials. Compile only the surface features each draw family needs.

static var _cache := {}


static func surf(key := "default", params := {}) -> ShaderMaterial:
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	var variant := "surf"
	if key == "shard":
		variant = "surf_shard"
	elif key.begins_with("crust"):
		variant = "surf_crust"
	elif key.begins_with("rebuild"):
		variant = "surf_rebuild"
	elif params.has("repaint"):
		variant = "surf_paint"
	elif params.has("ghostly"):
		variant = "surf_ghost"
	elif params.has("near_fade"):
		variant = "surf_fade"
	elif params.has("ivy"):
		variant = "surf_facade"
	m.shader = load("res://shaders/%s.gdshader" % variant)
	m.set_shader_parameter("surf_albedo", load("res://assets/textures/surf_albedo.png"))
	m.set_shader_parameter("surf_detail", load("res://assets/textures/surf_detail.png"))
	m.set_shader_parameter("microdetail", load("res://assets/textures/microdetail.png"))
	for k in params:
		m.set_shader_parameter(k, params[k])
	_cache[key] = m
	return m


## Loads a .glb and puts our material on every mesh in it.
static func model(path: String, mat: Material = null, shadows := true) -> Node3D:
	var n: Node3D = load(path).instantiate()
	apply(n, mat if mat else surf(), shadows)
	return n


static func apply(n: Node, mat: Material, shadows := true) -> void:
	if n is MeshInstance3D:
		n.material_override = mat
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		apply(c, mat, shadows)


## First mesh found in a .glb, for MultiMesh use.
static func mesh(path: String) -> Mesh:
	var n: Node = load(path).instantiate()
	var found := _find(n)
	n.free()
	return found


static func _find(n: Node) -> Mesh:
	if n is MeshInstance3D and n.mesh:
		return n.mesh
	for c in n.get_children():
		var m := _find(c)
		if m:
			return m
	return null
