class_name RestorationSite
extends Node3D
## A shared order against the compound racks. Save it in the permanent city record.

const MATERIAL := {"foundry": "metals", "glass_furnace": "glass", "disassembler": "circuits", "composter": "organics", "shredder": "polymers"}

var world: MetroWorld
var job: Dictionary
var need: Dictionary
var icon: String
var title: String
var action: String
var signpost := Label3D.new()


func setup(id: String, recipe: Dictionary, symbol: String, name_: String, verb: String) -> void:
	need = recipe
	icon = symbol
	title = name_
	action = verb
	job = Game.record(world.key).get_or_add(id, {"on": false, "delivered": {}})
	signpost.position.y = 4
	signpost.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	signpost.font_size = 46
	signpost.pixel_size = .004
	signpost.visibility_range_end = 42
	signpost.outline_size = 10
	add_child(signpost)
	_refresh()


func remaining(id: String) -> int:
	return need[id] - int(job.delivered.get(id, 0))


func status() -> String:
	return title


func activate(_player: Player) -> void:
	pass


func ready_to_build() -> bool:
	for id in need:
		if remaining(id) > 0:
			return false
	return true


func _refresh() -> void:
	signpost.text = status() if job.on else title.to_upper() + "\n" + status()
	signpost.modulate = UiKit.LIFE if job.on else UiKit.AMBER


func offer(p: Player) -> Dictionary:
	if job.on or p.truck or p.carry.holding() or p.blocks.holding() or p.position.distance_to(position) > 5:
		return {}
	var text := action if ready_to_build() else "Send blocks from the compound"
	if not world.metro.near(position, 3).is_empty():
		text = "Clear the work site"
	return {"text": text, "priority": 12, "at": position, "run": work.bind(p)}


func work(p: Player) -> void:
	if offer(p).is_empty() or not world.metro.near(position, 3).is_empty():
		return
	if ready_to_build():
		job.on = true
		activate(p)
		Sfx.play("memory_found", -6)
		Game.toast.emit(status(), icon)
	else:
		job.tracking = true
		var count := 0
		for id in need:
			var n := world.compound.deliver(id, remaining(id))
			job.delivered[id] = int(job.delivered.get(id, 0)) + n
			count += n
		# Once all the streets are swept, reclaim missing supplies directly into the job.
		if count == 0 and Game.record(world.key).restored.count(true) == world.def.zones.size():
			job.delivered = need.duplicate()
			p.told.emit("Recovered the missing blocks from swept scrap", icon)
		elif count == 0:
			p.denied.emit("Make more blocks at the compound")
		else:
			p.told.emit("%d blocks delivered" % count, icon)
	_refresh()
