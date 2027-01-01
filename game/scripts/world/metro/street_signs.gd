extends Node3D
## Only nearby intersections need lettering. Both players share the same posts.

const FONT := preload("res://assets/fonts/BarlowCondensed-Bold.ttf")
const PAINT := preload("res://shaders/street_sign.gdshader")
const RANGE := 85.0
# Lean on two axes, lower and upper roll (degrees), lower blade drop (m),
# sideways slip (m), rust bias and corner dent (m). Assigned by street_signs() at bake time.
const DAMAGE := [
	[ 4,  5, -10,  7, .20,  .00,  .00,  .00], # twisted pair
	[-2, -4,  15,  0, .34,  .26, -.06,  .04], # loose lower clamp
	[ 7, -2,   4, -14, .29, -.10,  .02, -.08], # struck from behind
	[-5,  7,  -5, -6, .11, -.30, -.09,  .06], # slipped sideways
	[ 1, -3,  -4,  1, .44,  .09,  .08, -.03], # rusted down the pole
	[-7, -6,   8, 10, .24,  .15, -.04,  .00], # leaning pair
	[ 3,  2, -16, -2, .36, -.18,  .04,  .07], # hanging by one end
	[ 6, -7,   5,  3, .09,  .31, -.07, -.07], # bent post
	[-3,  3,   6, -9, .27, -.26,  .05,  .03], # split alignment
	[ 2,  6,  -7, 13, .31,  .07, -.02, -.06], # buckled upper blade
]
var posts := {}
var board := BoxMesh.new()
var pole := CylinderMesh.new()
var film := BoxMesh.new()
var delay := 0.0


func _ready() -> void:
	var enamel := ShaderMaterial.new()
	enamel.shader = PAINT
	board.material = enamel
	board.subdivide_width = 23
	board.size = Vector3(3, .5, .075)
	var steel := ShaderMaterial.new()
	steel.shader = PAINT
	steel.set_shader_parameter("pole", true)
	pole.material = steel
	pole.height = 3.35
	pole.top_radius = .033
	pole.bottom_radius = .075
	pole.radial_segments = 8
	var scuffs := ShaderMaterial.new()
	scuffs.shader = preload("res://shaders/street_letter_wear.gdshader")
	scuffs.render_priority = 2  # after the Label3D ink and its outline
	film.material = scuffs
	film.size = Vector3(2.92, .42, .098)


func update_near(stream: CityStream, dt: float) -> void:
	delay -= dt
	if delay > 0:
		return
	delay = .35
	var world := get_parent() as MetroWorld
	var seen := {}
	for eye in stream.eyes:
		var center := CityStream.chunk_of(eye.x, eye.y)
		for j in range(-1, 2):
			for i in range(-1, 2):
				var c := stream.chunk_at((center.x + i) * CityStream.CHUNK, (center.y + j) * CityStream.CHUNK)
				if not c or c.near < 2 or not c.data.has("signs"):
					continue
				for sign_data in c.data.signs:
					var at := Vector2(sign_data[0], sign_data[1])
					if eye.distance_squared_to(at) > RANGE * RANGE or seen.has(at):
						continue
					seen[at] = true
					if not posts.has(at):
						var post := _part(self, pole, Vector3(at.x, stream.ground(at.x, at.y) + 1.575, at.y))
						_blade(post, sign_data[2], sign_data[3], 1.92)
						_blade(post, sign_data[4], sign_data[5], 2.47)
						post.set_meta(&"pattern", sign_data[6] if sign_data.size() > 6 else 0)
						posts[at] = post
					_weather(posts[at], at, 1.0 - world.heal_at(at.x, at.y))
	for at in posts.keys():
		if not seen.has(at):
			posts[at].queue_free()
			posts.erase(at)


## The same battered corner after every visit. Pivot at the pavement, keeping
## both labels attached to each blade as it straightens.
func _weather(post: MeshInstance3D, at: Vector2, wear: float) -> void:
	if post.get_meta(&"weather", -1.0) == wear:
		return
	post.set_meta(&"weather", wear)
	var damage: Array = DAMAGE[post.get_meta(&"pattern")]
	post.rotation = Vector3(damage[0], 0, damage[1]) * deg_to_rad(wear)
	var offset := post.basis.y * 1.575
	post.position.x = at.x + offset.x
	post.position.z = at.y + offset.z
	post.set_instance_shader_parameter("wear", wear)
	for i in 2:
		var blade := post.get_child(i) as MeshInstance3D
		var slip := float(damage[5]) * wear * (1.0 if i == 0 else -.5)
		blade.position = Vector3(slip, 0, 0).rotated(Vector3.UP, blade.rotation.y)
		blade.position.y = 1.92 - damage[4] * wear if i == 0 else 2.47
		blade.rotation.z = deg_to_rad(damage[2 + i]) * wear
		blade.set_instance_shader_parameter("rust_bias", damage[6])
		blade.set_instance_shader_parameter("dent", damage[7] if i == 0 else -damage[7])
		blade.set_instance_shader_parameter("wear", wear)
		var scuffs := blade.get_node("Scuffs") as MeshInstance3D
		# Each blade has its own exposure, even on the same post.
		var exposure := clampf(.66 + damage[6] * 3.0 + (.12 if i == 0 else -.12), .25, 1.)
		for face in blade.get_children():
			if face is Label3D:
				face.modulate = Color.WHITE.lerp(Color("c2b392"), exposure * wear)
		scuffs.visible = wear > .001
		scuffs.set_instance_shader_parameter("abrasion", exposure * wear)
		scuffs.set_instance_shader_parameter("pattern_offset", at.posmod(53.) + Vector2(0, i * 7))


func _part(parent: Node3D, mesh: Mesh, pos: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = pos
	parent.add_child(part)
	return part


func _blade(post: Node3D, street: String, yaw: float, height: float) -> void:
	var blade := _part(post, board, Vector3.UP * height)
	blade.rotation.y = yaw
	var scuffs := _part(blade, film, Vector3.ZERO)
	scuffs.name = "Scuffs"
	scuffs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var width := FONT.get_string_size(street, HORIZONTAL_ALIGNMENT_LEFT, -1, 80).x
	for side in [-1, 1]:
		var letters := Label3D.new()
		letters.font = FONT
		letters.font_size = 80
		letters.pixel_size = minf(.0048, 2.78 / width)
		letters.outline_size = 4
		letters.outline_modulate = Color("102522")
		letters.double_sided = false
		letters.position.z = .046 * side
		letters.rotation.y = PI if side < 0 else 0.
		letters.text = street
		blade.add_child(letters)
