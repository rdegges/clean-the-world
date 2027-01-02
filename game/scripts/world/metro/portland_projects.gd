class_name PortlandProjects
extends RefCounted
## Reconstruct the original city's public works from permanent achievements.
## A later shift gets its own optional site challenge without replacing the first map.

const TARGETS := [3, 9, 18, 36]
const TITLES := ["River lights", "Pearl streetcar", "Old Town beacon", "Festival of lights"]
const TASKS := [
	"Fix the river pipe or lift the Lloyd lane arrow",
	"Find any time capsule or repair the bridge camera",
	"Choose Habitat at any bench or plant the community garden",
	"Restore every district in Portland"]
const REWARDS := [
	"Matching lanterns mark the bridge camera and Lloyd lane",
	"Relay riders can visit Pearl siding from any connected pad",
	"A crown of lights shines above the Old Town bell",
	"Lanterns at every district pad, two postcards and a celebration at the yard fountain"]

var count: int
var tasks: Array[bool]
var done: Array[bool] = []


func _init(st: Dictionary) -> void:
	count = st.restored.count(true)
	tasks = [
		st.get("river_pipe", {}).get("on", false) or st.get("night_lane", {}).get("on", false),
		not st.capsules.is_empty() or st.get("night_camera", {}).get("on", false),
		"habitat" in st.get("gardens", {}).values() or st.get("community_garden", {}).get("on", false),
		true]
	for i in 4:
		done.append(count >= TARGETS[i] and tasks[i])


func summary() -> String:
	for i in 4:
		if not done[i]:
			return "%s   •   %d / %d districts" % [TITLES[i], count, TARGETS[i]] if count < TARGETS[i] else TITLES[i] + "   •   One task left"
	return "Festival of lights   •   All four projects complete"


static func shift_goal(n: int, st: Dictionary) -> String:
	var quiet := n % 2 == 0
	var number: int = st.get("gardens", {}).values().count("habitat" if quiet else "salvage")
	var name_ := "Quiet streets   •   Grow three habitats" if quiet else "Precision salvage   •   Open three salvage stops"
	return "%s   %d / 3%s" % [name_, mini(number, 3), "   •   Complete" if number >= 3 else ""]


static func lantern(site: NeighborhoodJob, at: Vector3, height: float, color: Color) -> void:
	var post := site.beam(at + Vector3.UP * height * .5, Vector3(.16, height, .16), NeighborhoodJob.IRON)
	post.visibility_range_end = 550
	var lamp := site.drum(at + Vector3.UP * height, .6, .46, 1.25, color)
	lamp.visibility_range_end = 550
	var mat := lamp.material_override as StandardMaterial3D
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 3


func station(w: MetroWorld) -> Vector3:
	var at := w.siding.position + Vector3(0, 0, -3)
	at.y = w.stream.ground(at.x, at.z)
	return at


func build(w: MetroWorld, i: int) -> void:
	match i:
		0:
			for stop in [w.stops[1], w.stops[2]]:
				for side in [-1, 1]:
					lantern(stop, Vector3(side * 2.8, 0, 0), 6, UiKit.AMBER)
		1:
			var s := w.siding
			for side in [-1, 1]:
				lantern(s, Vector3(side * 3, 0, -3), 4, UiKit.CORE)
			s.beam(Vector3(0, 4.6, -3), Vector3(7, .25, 3), NeighborhoodJob.BLUE)
			var sign_ := Label3D.new()
			sign_.text = "PEARL  •  STREETCAR"
			sign_.font_size = 72
			sign_.position = Vector3(0, 5.4, -3)
			sign_.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			sign_.visibility_range_end = 100
			s.add_child(sign_)
		2:
			for k in 8:
				var point := Vector3(3, 0, 0).rotated(Vector3.UP, k * TAU / 8)
				lantern(w.bell, point, 22 if k % 2 else 27, UiKit.LIFE if k % 2 else UiKit.AMBER)
		3:
			for z in w.def.zones.size():
				var q := w.outpost_point(z)
				var pad := Vector3(q.x, w.stream.ground(q.x, q.y), q.y)
				lantern(w.bell, pad - w.bell.position + Vector3(3, 0, 3), 8, UiKit.CORE)
