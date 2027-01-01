class_name FreightBin
extends Node3D
## One roadside consignment at a time. Its cargo is separate from the truck until collection.

const LIMIT := 700.0
const DELAY := 90.0
var left := 0.0
var cargo := PackedFloat32Array([0, 0, 0, 0, 0])
var sorted_load := false
var signpost := Label3D.new()


func _ready() -> void:
	top_level = true
	hide()
	for i in 4:
		var mesh := BoxMesh.new()
		mesh.size = Vector3(2.2, 1.5, 3.2) if i == 0 else Vector3(2.26, .16, 3.26)
		var panel := MeshInstance3D.new()
		panel.mesh = mesh
		panel.position.y = .8 if i == 0 else .1 + .7 * (i - 1)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("24838c") if i == 0 else Color("efb252")
		panel.material_override = mat
		panel.visibility_range_end = 120
		add_child(panel)
	signpost.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	signpost.position.y = 2.4
	signpost.pixel_size = .006
	signpost.font_size = 46
	signpost.visibility_range_end = 42
	add_child(signpost)


func detach(t: Truck) -> bool:
	if left > 0 or t.amount < 1 or t._tip >= 0 or absf(t.speed) > .5 or Game.rank("f_bed") < Truck.BIN_RANK or t.position.distance_to(t.bay()) < Truck.BAY_R:
		return false
	position = t.position
	rotation.y = t.yaw
	var share := minf(1, LIMIT / t.amount)
	t.amount = 0
	for m in 5:
		cargo[m] = t.load_[m] * share
		t.load_[m] -= cargo[m]
		t.amount += t.load_[m]
		t.tools.blocks[m] = mini(t.tools.blocks[m], floori(t.load_[m] / 20))
	sorted_load = Game.rank("f_sort") > 0
	left = DELAY
	t._show_load()
	t.store()
	Sfx.play_at("haul_drop", position)
	return true


func tick(t: Truck, dt: float) -> void:
	if left <= 0:
		return
	left = maxf(0, left - dt)
	visible = t.position.distance_squared_to(position) > 36
	signpost.text = "Freight pickup · %d s" % ceili(left)
	if left <= 0:
		hide()
		for m in 5:
			t.world.compound.route(m, cargo[m], t.world.heal, sorted_load)
		cargo.fill(0)
		t.world.store_scrap()
		Game.toast.emit("Freight bin delivered to the compound", "truck")


func snapshot() -> Dictionary:
	if left <= 0:
		return {}
	return {"cargo": Array(cargo), "left": left, "at": [position.x, position.y, position.z], "yaw": rotation.y, "sorted": sorted_load}


func restore(data: Dictionary) -> void:
	if data.is_empty():
		return
	cargo = PackedFloat32Array(data.cargo)
	left = data.left
	position = Vector3(data.at[0], data.at[1], data.at[2])
	rotation.y = data.yaw
	sorted_load = data.sorted
