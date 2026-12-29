class_name Fittings
## The parts that single upgrade ranks bolt onto HOD-7 and the bots (tools/blender/fits.py).
## Every fitting in a fit_*.glb is named <upgrade>__<rank> and hangs on the robot part with the name of its parent.
## All bought fittings of one robot part become one mesh, so a full set costs one draw call per part.

const REACH := .055        ## each rank of Long Arms pushes the fist out by this share of the forearm

static var _files := {}    ## file -> {part: [[upgrade, rank, mesh], ...]}
static var _merged := {}


static func _catalogue(file: String) -> Dictionary:
	if _files.has(file):
		return _files[file]
	var out := {}
	var root: Node = load(RobotParts.DIR + file + ".glb").instantiate()
	for n in root.find_children("*__*", "MeshInstance3D", true, false):
		var name_ := String(n.name).split("__")
		var part := String(n.get_parent().name)
		if not out.has(part):
			out[part] = []
		out[part].append([name_[0], name_[1].to_int(), n.mesh])
	root.free()
	_files[file] = out
	return out


## Highest rank of an upgrade that a file has a fitting for, and whether no rank is missing.
static func ranks_shown(file: String, id: String) -> int:
	var have := {}
	var cat := _catalogue(file)
	for part in cat:
		for f in cat[part]:
			if f[0] == id:
				have[f[1]] = true
	return have.size() if have.is_empty() or have.keys().max() == have.size() else 0


## Adds what `ranks` has bought to the parts of a robot. Fittings above the ranks in `fresh` ({upgrade: old rank})
## stay separate and get fresh_mat. Returns those.
static func mount(file: String, parts: Dictionary, ranks: Dictionary, mat: Material, fresh := {}, fresh_mat: Material = null) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var cat := _catalogue(file)
	for part in cat:
		if not parts.has(part):
			continue
		var old := []
		var new := []
		for f in cat[part]:
			if f[1] <= int(ranks.get(f[0], 0)):
				(new if fresh.has(f[0]) and f[1] > int(fresh[f[0]]) else old).append(f)
		for q in [[old, mat, false], [new, fresh_mat if fresh_mat else mat, true]]:
			if q[0].is_empty():
				continue
			var m := MeshInstance3D.new()
			m.name = "Fit"
			m.mesh = _merge(file, part, q[0])
			m.material_override = q[1]
			parts[part].add_child(m)
			if q[2]:
				out.append(m)
	return out


static func _merge(file: String, part: String, fits: Array) -> Mesh:
	if fits.size() == 1:
		return fits[0][2]
	var key := file + part
	for f in fits:
		key += "%s%d" % [f[0], f[1]]
	if not _merged.has(key):
		if _merged.size() > 120:   # robots keep the meshes they use
			_merged.clear()
		var st := SurfaceTool.new()
		for f in fits:
			st.append_from(f[2], 0, Transform3D())
		_merged[key] = st.commit()
	return _merged[key]
