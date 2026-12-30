class_name CityDef
extends RefCounted
## One city. Subclass it in scripts/world/cities/<key>.gd.
## The world is a square centred on the origin; X = east, Z = south (Godot axes, north = -Z).
## The player can walk inside `bounds`.

var key := ""
var half := 128.0                      ## half the side of the world square, m: a multiple of 64
var bounds := Rect2(-105, -105, 210, 210)
var core := Rect2()                    ## the part of a large city that is built and filled first, empty = all of it. Old saves count on its trash
var core_zones := 5                    ## the first districts of `zones`, which lie in it. They finish the city; the others are extra ground
var spawn := Vector3(0, 0, 0)          ## player start, close to the Drop-off machine
var spawn_yaw := 0.0                   ## degrees; 0 looks towards -Z. Pick the view that sells the city.
var base := Vector3(0, 0, 6)           ## middle of the base. Keep YARD clear around it, and all districts with their piles away from it
var base_yaw := 0.0                    ## degrees; at 0 the Drop-off machine faces -Z, and the belt runs to the Reclaimer at +Z
var water_level := -100.0
var water_color := Color(.05, .22, .30)  ## healed water
var item_count := 12000                ## trash items in the whole city
var bridges: Array[Rect2] = []         ## seen from above, x and z; only for the city map
var collision_boxes := {}            ## fixed local bounds for scenery that affects seeded trash placement
var peaks: Array = []                  ## trash mountains placed by hand: [x, z, radius, height]
var seed_ := 1

## What a new game in this city starts with, or empty: {"seconds": all of it, "path": camera keys [second, from, look at], ending beside
## the robot, "lines": [from, to, text], "wake": when the robot powers up}. The camera needs the last 1.3 s to reach the player's view.
var opening := {}

## Districts, in the order of difficulty: {"name", "pos": Vector2(x, z), "radius": m, "mounds": n, "bias": 0..1 (share of
## big trash), "memory": String, "capsules": three lines for the time capsules, "shot": the camera flight when it is restored, [from, to, first look at, last look at]}. Bias rises with distance from the base.
## Those after `core_zones` also have "items": pieces of trash, and "peaks": trash mountains as below. Only ever add at the end: saves count on the order.
var zones: Array[Dictionary] = []

## Atmosphere: every value is [ruined, healed] and is blended by the city's healing.
var air := {
	"sky_top": [Color("3b3630"), Color("3f78b5")], "sky_horizon": [Color("7a6a52"), Color("b9d2de")],
	"sun_color": [Color("d9a066"), Color("fff0d6")], "sun_energy": [1.3, 2.3], "sun_dir": Vector3(-38, -35, 0),
	"fog_color": [Color("6e604c"), Color("b4cbd8")], "fog_density": [.016, .0022],
	"ambient": [1.25, 1.0], "exposure": [1.72, 1.16], "clouds": [.9, .30], "volumetric": [.026, .0], "saturation": [.70, 1.30],
	"rain": [0.0, 0.0], "ash": [1.0, 0.0], "wet": [0.0, 0.0], "stars": 0.0}
var ambience_ruin := ["wind_wasteland"]
var ambience_heal := ["birds", "leaves"]


const YARD := Rect2(-5, -9.5, 10, 20)  ## the ground that the base covers, around `base`


## Is this place part of the base?
func in_yard(x: float, z: float) -> bool:
	return YARD.has_point(Vector2(x - base.x, z - base.z).rotated(deg_to_rad(base_yaw)))


## Terrain height in metres. Keep slopes walkable (< 35 degrees) where the player goes. Below water_level is water.
func height(_x: float, _z: float) -> float:
	return 0.0


## The ground without the bridges, which height() may add.
func land(x: float, z: float) -> float:
	return height(x, z)


## Ground cover as Color(asphalt, concrete, sand, 1). What is left over is natural soil, which grows grass.
func ground(_x: float, _z: float) -> Color:
	return Color(0, 0, 0, 1)


## Is there room for trash of this radius? Physics already keeps it out of houses.
func fillable(_x: float, _z: float, _r: float) -> bool:
	return true


## Place landmarks, buildings, trees and lights.
func build(_w: CityWorld) -> void:
	pass


## The same for what lies outside `core`. It comes after the trash of the core, which must not notice it.
func build_rest(_w: CityWorld) -> void:
	pass
