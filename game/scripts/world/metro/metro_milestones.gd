class_name MetroMilestones
extends Milestones
## Milestones of the districts of the streamed city. A bloom comes up near a player, because the district is too large to look for one.

const LOOK := 6                      ## squares around the player
const EARLY := [50, 250, 1000]
var firsts: Dictionary


func setup() -> void:
	firsts = Game.city_state(world.key).get_or_add("firsts", {})
	(world as MetroWorld).stream.field_changed.connect(_field_cleared)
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


## Shared across districts and both seats. Only actual removals count, including outside district hearts.
func cleared(units: float) -> void:
	var before := int(firsts.get("units", 0))
	if before >= EARLY.back():
		return
	var after := before + int(units)
	firsts.units = after
	for i in EARLY.size():
		if before < EARLY[i] and after >= EARLY[i]:
			_reward("%d units cleared" % EARLY[i], [10, 25, 50][i])


func next_goal() -> String:
	var total := int(firsts.get("units", 0))
	for goal in EARLY:
		if total < goal:
			return "%d / %d units cleared" % [total, goal]
	return ""


## An 8 m street section and a full 32 m cleanup block use the stream's remaining piece counts.
func _field_cleared(c: CityStream.Chunk, q: int, field: int) -> void:
	if c.left[q * 16 + field] or (firsts.has("street") and firsts.has("block")):
		return
	var center := LocalBloom.middle(Vector3i(c.at.x, c.at.y, q))
	var k := CityStream.patch_index(center.x, center.y)
	if not firsts.has("street") and k >= 0 and (world as MetroWorld).stream.ways[k] == 1:
		firsts.street = true
		_reward("First street section cleared", 0)
	if not firsts.has("block"):
		for i in 16:
			if c.left[q * 16 + i]:
				return
		firsts.block = true
		_reward("First block cleared", 0)


func _reward(label: String, watts: int) -> void:
	if watts:
		Game.add_watts(watts)
	else:
		Game.add_chips(1)
	Game.toast.emit(label + ("  +%d W" % watts if watts else "  +1 Chip"), "watts" if watts else "chips")
