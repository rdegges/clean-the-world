class_name ContactOverlay
extends CanvasLayer
## Enable with --contacts. Show the nearest machines and retain recent
## support changes so a sudden drop can be traced to a physics tick.

var _label := Label.new()
var _history := PackedStringArray()
var _previous := {}
var _delay := 0


func _ready() -> void:
	layer = 90
	_label.position = Vector2(20, 90)
	_label.add_theme_color_override("font_color", Color.AQUAMARINE)
	_label.add_theme_constant_override("outline_size", 5)
	add_child(_label)


func _physics_process(_dt: float) -> void:
	var world := get_parent() as CityWorld
	var lines := PackedStringArray()
	for p in world.players:
		lines.append(_row(world.trash, p, p._travel, "player"))
	for b in world.bots.bots:
		if lines.size() >= 9:
			break
		if b.position.distance_squared_to(world.nearest(b.position).position) < 900:
			lines.append(_row(world.trash, b, b._travel, b.kind))
	if _delay > 0:
		_delay -= 1
	else:
		_label.text = "\n".join(lines)
		_delay = 5
	_history.append("%d  %s" % [Engine.get_physics_frames(), "  ".join(lines)])
	if _history.size() > 12:
		_history.remove_at(0)


func _row(tf: TrashField, body: Node3D, travel: Travel, kind: String) -> String:
	var at := body.position
	var id := body.get_instance_id()
	var prior: Vector3 = _previous.get(id, at)
	if absf(at.y - prior.y) > .6:
		print("Contact correction ", kind, " ", prior, " -> ", at, "\n", "\n".join(_history))
	_previous[id] = at
	var floor_y := tf.support(at)
	var level := "ground"
	if tf is MetroTrash and tf.stream.deck(at.x, at.z, at.y + Travel.STEP) > -900:
		level = "deck"
	var lean := rad_to_deg(body.basis.y.angle_to(Vector3.UP))
	return "%s %s  %s %.2f m  lean %.1f°  move %.2f/%.2f m  %s" % [
		kind, at.snapped(Vector3.ONE * .01), level, floor_y, lean,
		at.distance_to(prior), travel.requested.length(), travel.reason]
