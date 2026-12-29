class_name Interact
## Decides what the interact button does. A feature adds a source once, and the source is asked every frame. It returns {}, or
##   {"text": what the HUD shows after the button, "priority": int, "at": Vector3, "run": Callable}
## The highest priority wins, then the nearest place. An offer with an empty text works, but the HUD does not show it.

var player: Player
var best := {}
var _sources: Array[Callable] = []


func add(source: Callable) -> void:
	_sources.append(source)


func poll() -> void:
	best = {}
	if player.locked():
		return
	for source in _sources:
		var o: Dictionary = source.call()
		if not o.is_empty() and (best.is_empty() or _beats(o, best)):
			best = o


func use() -> void:
	if not best.is_empty():
		best.run.call()


func _beats(a: Dictionary, b: Dictionary) -> bool:
	if a.priority != b.priority:
		return a.priority > b.priority
	return player.position.distance_squared_to(a.at) < player.position.distance_squared_to(b.at)
