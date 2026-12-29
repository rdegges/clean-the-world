class_name RobotParts
## Puts HOD-7 together from three modules (body, arms, hopper; tiers 0..4) and small extras.
## See the note above SHOULDER in tools/blender/robots.py for how the modules fit.

const DIR := "res://assets/models/robots/"
const FIST_WIDTH := [1.0, 1.22, 1.52, 1.85, 2.26]   ## of each arms tier, relative to tier 0
const EXTRA_SOCKET := {
	"x_antenna_1": "SockMast", "x_antenna_2": "SockMast", "x_garden_1": "SockRear", "x_garden_2": "SockRear", "x_garden_3": "SockRear",
	"x_smelt": "SockRim", "x_over": "SockRim", "x_jug": "SockBelt", "x_cour": "Head",
	"x_sledge": "SockFist", "x_flurry": "SockFist"}


## Builds the robot under root. Returns every named part (Hips, Torso, UpperArmL, Load ...).
## `ranks` adds the fittings of those upgrades. For `fresh` and `fresh_mat` see Fittings.mount(); new_ collects what is fresh.
static func build(root: Node3D, mat: Material, body: int, arms: int, hopper: int, extras: Array = [], ranks := {},
		fresh := {}, fresh_mat: Material = null, new_: Array[MeshInstance3D] = []) -> Dictionary:
	var parts := {}
	var b := _load("hod_body_%d" % body, mat, parts)
	_hang(_load("hod_arms_%d" % arms, mat, parts), {"UpperArmL": "SockArmL", "UpperArmR": "SockArmR"}, parts)
	_hang(_load("hod_hopper_%d" % hopper, mat, parts), {"Hopper": "SockHopper"}, parts)
	root.add_child(b)
	for S in ["L", "R"]:   # Long Arms
		parts["Hand" + S].position.y *= 1.0 + Fittings.REACH * ranks.get("d_reach", 0)
	for f in ["fit_body_%d" % body, "fit_arms_%d" % arms, "fit_hopper_%d" % hopper]:
		new_.append_array(Fittings.mount(f, parts, ranks, mat, fresh, fresh_mat))
	for x in extras:
		var is_new: bool = fresh_mat and fresh.has(Evolution.DOCTRINES.find_key(x))
		var sock: String = EXTRA_SOCKET[x]
		var on := ["SockFistL", "SockFistR"] if sock == "SockFist" else [sock]
		for s in on:
			var n := Mats.model(DIR + x + ".glb", fresh_mat if is_new else mat)
			n.name = x
			if sock == "SockFist":
				n.scale = Vector3.ONE * FIST_WIDTH[arms]
			parts[s].add_child(n)
			if is_new:
				for m in n.find_children("*", "MeshInstance3D", true, false):
					new_.append(m)
	return parts


static func _load(file: String, mat: Material, parts: Dictionary) -> Node3D:
	var m := Mats.model(DIR + file + ".glb", mat)
	for n in m.find_children("*", "Node3D", true, false):
		if n.name != "Body":
			parts[String(n.name)] = n
	return m


## Moves the top parts of a module to the sockets of the body, scaled halfway to fit a bigger body, fully to fit a smaller one.
static func _hang(module: Node3D, on: Dictionary, parts: Dictionary) -> void:
	for k in on:
		var n: Node3D = parts[k]
		var s: Node3D = parts[on[k]]
		var r := _height(s) / n.position.y
		n.get_parent().remove_child(n)
		n.owner = null
		s.get_parent().add_child(n)
		n.position = s.position
		n.scale = Vector3.ONE * (lerpf(1.0, r, .5) if r > 1.0 else r)
	module.free()


static func _height(n: Node3D) -> float:
	var y := 0.0
	var c: Node = n
	while c is Node3D:
		y += c.position.y
		c = c.get_parent()
	return y


## Point both halves at the opposite pin after either the body animation or hand IK.
## The chrome rod slides inside the sleeve as the elbow bends.
static func pose_ram(barrel: Node3D, rod: Node3D, fore_length: float) -> void:
	var delta := rod.global_position - barrel.global_position
	var d := barrel.get_parent_node_3d().global_basis.inverse() * delta
	if d.length_squared() < .00001:
		return
	var back := rod.get_parent_node_3d().global_basis.inverse() * -delta
	barrel.basis = Basis(Quaternion(Vector3.DOWN, d.normalized()))
	rod.basis = Basis(Quaternion(Vector3.DOWN, back.normalized()))
	# Near full flexion there is less space than the length of one housing.
	barrel.scale.y = minf(1.0, d.length() / (fore_length * .52))
	rod.scale.y = minf(1.0, back.length() / (fore_length * .55))
