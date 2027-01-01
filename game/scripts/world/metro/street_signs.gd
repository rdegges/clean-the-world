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
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color("929894")
	steel.metallic = .55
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
	for at in posts.keys():
		if not seen.has(at):
			posts[at].queue_free()
			posts.erase(at)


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
