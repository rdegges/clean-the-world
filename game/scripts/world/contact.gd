class_name Contact
## Where a blow lands on a trash model. Many wrecks are hollow or ragged, so a point on their box can hang a metre
## in front of anything you see. These functions find the drawn surface. Everything is in the axes of the model.

const POINTS := 48

static var _shape := {}              ## trash type -> {"box", "tri", "points"}


## Called while the city loads, so that no punch has to wait for it.
static func prepare(t: int) -> void:
	if _shape.has(t):
		return
	var mesh := Mats.mesh(Data.model_path(t))
	var faces := mesh.get_faces()
	var points := PackedVector3Array()
	var step := maxi(1, faces.size() / 3 / POINTS)
	for k in range(0, faces.size() / 3, step):
		points.append((faces[k * 3] + faces[k * 3 + 1] + faces[k * 3 + 2]) / 3.0)
	_shape[t] = {"box": mesh.get_aabb(), "tri": mesh.generate_triangle_mesh(), "points": points}


static func box(t: int) -> AABB:
	prepare(t)
	return _shape[t].box


## Any point on the model.
static func some(t: int, rng: RandomNumberGenerator) -> Vector3:
	prepare(t)
	var points: PackedVector3Array = _shape[t].points
	return points[rng.randi() % points.size()]


## The visible surface near p: straight in from the box, towards the middle, or the closest known point.
static func surface(t: int, p: Vector3) -> Vector3:
	prepare(t)
	var s: Dictionary = _shape[t]
	var box: AABB = s.box
	var q := p.clamp(box.position, box.end)
	var best := box.get_center()
	var bd := INF
	for c in s.points:
		var d := q.distance_squared_to(c)
		if d < bd:
			bd = d
			best = c
	for dir in [q - p, box.get_center() - q]:
		if dir.length_squared() < 1e-6:
			continue
		var hit: Dictionary = s.tri.intersect_ray(q - dir.normalized() * .02, dir.normalized())
		if hit and q.distance_squared_to(hit.position) < bd:
			bd = q.distance_squared_to(hit.position)
			best = hit.position
	return best


## The first visible point on a ray, or Vector3.INF.
static func ray(t: int, from: Vector3, dir: Vector3) -> Vector3:
	prepare(t)
	var hit: Dictionary = _shape[t].tri.intersect_ray(from, dir.normalized())
	return hit.position if hit else Vector3.INF
