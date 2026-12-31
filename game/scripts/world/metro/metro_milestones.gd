class_name MetroMilestones
extends Milestones
## Milestones of the districts of the streamed city. A bloom comes up near a player, because the district is too large to look for one.

const LOOK := 6                      ## squares around the player


func setup() -> void:
	var mix := []                    ## material share of each tier
	var n := [0, 0, 0, 0, 0, 0]
	for t in 6:
		mix.append(PackedFloat32Array([0, 0, 0, 0, 0]))
	for k in (world as MetroWorld).metro._kinds:
		var d: Dictionary = Data.trash[k[0]]
		n[d.tier - 1] += 1
		for m in 5:
			mix[d.tier - 1][m] += d.mix.get(Data.MATERIALS[m], 0.0)
	for z in world.def.zones.size():
		var sum := PackedFloat32Array([0, 0, 0, 0, 0])
		for t in 6:
			for m in 5:
				sum[m] += world.def.zones[z].tiers[t] * Data.TIER_UNITS[t] * mix[t][m] / maxi(1, n[t])
		_scrap.append(sum)
	if _past().size() < world.def.zones.size():
		skip()


func _best_ground(z: int) -> Vector2:
	var w := world as MetroWorld
	var best := Vector2.INF
	var most := LEAST
	for p in world.players:
		for j in range(-LOOK, LOOK + 1):
			for i in range(-LOOK, LOOK + 1):
				var at := Vector2(p.position.x + i * MetroWorld.SQUARE, p.position.z + j * MetroWorld.SQUARE)
				if world.zone_at(at.x, at.y) != z:
					continue
				var score := w.room(at.x, at.y) * (.6 + .4 * world.natural_at(at.x, at.y)) - .02 * Vector2(i, j).length()
				if score > most:
					most = score
					best = at
	return best
