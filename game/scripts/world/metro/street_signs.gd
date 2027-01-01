extends Node3D
## Only nearby intersections need lettering. Both players share the same posts.

const FONT := preload("res://assets/fonts/BarlowCondensed-Bold.ttf")
const PAINT := preload("res://shaders/street_sign.gdshader")
const RANGE := 85.0
var posts := {}
var board := BoxMesh.new()
var pole := CylinderMesh.new()
var delay := 0.0


func _ready() -> void:
	var enamel := ShaderMaterial.new()
	enamel.shader = PAINT
	board.material = enamel
	board.size = Vector3(3, .5, .075)
	var steel := ShaderMaterial.new()
	steel.shader = PAINT
	steel.set_shader_parameter("pole", true)
	pole.material = steel
	pole.height = 3.35
	pole.top_radius = .055
	pole.bottom_radius = .075
	pole.radial_segments = 8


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
	var seed_ := hash(at)
	var lean := Vector3(.06 if seed_ & 1 else -.06, 0, .08 if seed_ & 2 else -.08)
	post.rotation = lean * wear
	var offset := post.basis.y * 1.575
	post.position.x = at.x + offset.x
	post.position.z = at.y + offset.z
	post.set_instance_shader_parameter("wear", wear)
	for i in 2:
		var blade := post.get_child(i) as MeshInstance3D
		if i == 0:
			blade.position.y = 1.92 - .18 * wear
		var direction := 1.0 if seed_ & (4 << i) else -1.0
		blade.rotation.z = direction * (.10 + .012 * ((seed_ >> (4 + i * 3)) & 7)) * wear
		blade.set_instance_shader_parameter("wear", wear)


func _part(parent: Node3D, mesh: Mesh, pos: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = pos
	parent.add_child(part)
	return part


func _blade(post: Node3D, street: String, yaw: float, height: float) -> void:
	var blade := _part(post, board, Vector3.UP * height)
	blade.rotation.y = yaw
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
