class_name NeighborhoodJob
extends RestorationSite
## Local interactions, independent of the district mass target or the compound's block orders.

const IRON := Color("304655")
const BRASS := Color("db9638")
const BLUE := Color("38abc2")
const GREEN := Color("67df97")


var story := ""
var cue := ""
var _next_sound := 3.0


func _process(dt: float) -> void:
	if not world.player:
		return
	_next_sound -= dt
	if _next_sound > 0:
		return
	_next_sound = 2.0
	if world.nearest(position).position.distance_squared_to(position) > 65 * 65:
		return
	if not job.get("discovered", false):
		Game.diary.event("discovery", title)
	job.discovered = true
	if not job.on:
		Sfx.play_at(cue, position, -8, .8)
		_next_sound = 14.0
	elif icon == "bell":
		Sfx.play_at(cue, position, -6)
		_next_sound = 60.0


func setup(id: String, recipe: Dictionary, symbol: String, name_: String, verb: String) -> void:
	super(id, recipe, symbol, name_, verb)
	signpost.pixel_size = .006
	signpost.visibility_range_end = 55


func offer(p: Player) -> Dictionary:
	if p.truck or p.carry.holding() or p.blocks.holding():
		return {}
	var at := target(p)
	if p.position.distance_squared_to(at) > 4.5 * 4.5:
		return {}
	var text := prompt(p)
	if text.is_empty():
		return {}
	var left := 0 if job.on else world.metro.near(at, 2.0).size()
	if left:
		return {"text": "Clear %d around the marker" % left, "priority": 9, "at": at, "run": blocked.bind(p)}
	return {"text": text, "priority": 12, "at": at, "run": work.bind(p)}


func blocked(p: Player) -> void:
	Game.diary.event("attempt", title)
	for i in world.metro.near(target(p), 2.0):
		world.fx.ring(world.metro.pos[i], maxf(.5, world.metro.rad[i]), 1.2, BRASS)
	p.denied.emit("Break the marked scrap first")


func target(_p: Player) -> Vector3:
	return position


func prompt(_p: Player) -> String:
	return action if not job.on else ""


func work(p: Player) -> void:
	var entry := offer(p)
	if entry.is_empty():
		return
	if not job.on and not world.metro.near(target(p), 2.0).is_empty():
		return
	var was_on: bool = job.on
	if not was_on:
		Game.diary.event("attempt", title)
	activate(p)
	_refresh()
	if not was_on and job.on:
		Game.diary.event("complete", title)
		world.fx.life(position)
		Sfx.play("memory_found", -6)
		Game.toast.emit(status(), icon)


func part(mesh: PrimitiveMesh, at: Vector3, ink: Color, parent: Node3D = self) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = ink
	mat.metallic = .38
	mat.roughness = .42
	node.material_override = mat
	node.position = at
	node.visibility_range_end = 125
	parent.add_child(node)
	return node


func beam(at: Vector3, dims: Vector3, ink: Color, parent: Node3D = self) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = dims
	return part(mesh, at, ink, parent)


func drum(at: Vector3, low: float, high: float, height: float, ink: Color, parent: Node3D = self) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 20
	mesh.bottom_radius = low
	mesh.top_radius = high
	mesh.height = height
	return part(mesh, at, ink, parent)
