class_name SplitView
extends Control
## Two cameras side by side on the same world. The main viewport stops drawing 3D while this exists.
## The viewports are sized in window pixels: a SubViewportContainer would use the scaled UI size and look blurry.

var views: Array[SubViewport] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = PROCESS_MODE_PAUSABLE      # the first-person arms live in here
	add_to_group("split")
	for i in 2:
		var v := SubViewport.new()
		v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		v.audio_listener_enable_3d = true
		add_child(v)
		views.append(v)
		var t := TextureRect.new()
		t.texture = v.get_texture()
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		t.anchor_left = i * .5
		t.anchor_right = i * .5 + .5
		t.anchor_bottom = 1
		add_child(t)
	var line := ColorRect.new()
	line.color = Color.BLACK
	line.anchor_left = .5
	line.anchor_right = .5
	line.anchor_bottom = 1
	line.offset_left = -2
	line.offset_right = 2
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(line)
	get_window().size_changed.connect(_fit)
	_fit()
	match_root()
	get_tree().root.disable_3d = true


func _exit_tree() -> void:
	get_tree().root.disable_3d = false


func _fit() -> void:
	var px := get_window().size
	for v in views:
		v.size = Vector2i(maxi(2, px.x / 2), maxi(2, px.y))


## Graphics settings are applied to the main viewport. Take them over.
func match_root() -> void:
	var r := get_tree().root
	for v in views:
		for k in ["use_taa", "screen_space_aa", "msaa_3d", "scaling_3d_scale", "scaling_3d_mode", "mesh_lod_threshold", "use_occlusion_culling",
				"positional_shadow_atlas_size", "use_debanding", "anisotropic_filtering_level"]:
			v.set(k, r.get(k))
