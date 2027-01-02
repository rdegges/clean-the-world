class_name PlayDiary
extends RefCounted
## Session only. No save setting, account, network, coordinates or free text.
## Aggregate repeated pickups and damage over one second of active play.

var file: FileAccess
var elapsed := 0.0
var _start := 0
var _last := 0.0
var _flows := {}
var _visits := {}
var _broken := {}
var _hits := {}
var _preview := ""
var failed := false


func start(path := "") -> void:
	if file:
		return
	if path == "":
		path = "user://playtest-%d.jsonl" % int(Time.get_unix_time_from_system() * 1000)
	failed = FileAccess.file_exists(path)
	if failed:
		return
	file = FileAccess.open(path, FileAccess.WRITE)
	failed = file == null
	if failed:
		return
	elapsed = 0
	_last = 0
	_start = Time.get_ticks_msec()
	_preview = ""
	_hits.clear()
	_visits.clear()
	_broken.clear()
	event("start", ProjectSettings.get_setting("application/config/version"))
	if file:
		file.flush()


func event(kind: String, detail := "", actor := "", value := 0.0) -> void:
	if not file:
		return
	file.store_line(JSON.stringify({"ms": Time.get_ticks_msec() - _start, "play": snappedf(elapsed, .001),
		"event": kind, "detail": detail, "actor": actor, "value": value, "city": Game.city, "shift": Game.shift, "cores": Game.cores,
		"watts": Game.watts, "earned": Game.total_watts, "chips": Game.chips, "districts": Game.total_restored()}))
	if file.get_error() != OK:
		failed = true
		file.close()
		file = null
		_flows.clear()


func flow(kind: String, actor: String, value: float) -> void:
	if file and value > 0:
		var key := kind + "/" + actor
		_flows[key] = _flows.get(key, 0.0) + value


func flush() -> void:
	var batch := _flows
	_flows = {}
	for key: String in batch:
		event(key.get_slice("/", 0), "", key.get_slice("/", 1), batch[key])
	if file:
		file.flush()
		if file.get_error() != OK:
			failed = true
			file.close()
			file = null


func stop() -> void:
	if file:
		flush()
		event("stop")
		if file:
			file.close()
			file = null


func tick(dt: float) -> void:
	elapsed += dt
	if elapsed - _last >= 1:
		_last = elapsed
		flush()


func depart() -> void:
	if file:
		flush()
		event("depart")
		_hits.clear()
		_visits.clear()
		_preview = ""


func first_break(seat: int) -> void:
	if file and not _broken.has(seat):
		_broken[seat] = true
		event("break", "", str(seat))


func visit(p: Player, site: LocalBloom) -> void:
	var key := site.key if site else ""
	var seat := p.seat.index
	if key != _visits.get(seat, ""):
		_visits[seat] = key
		_hits.erase(seat)
		event("enter" if site else "exit", key, str(seat))


func hit(p: Player, w: CityWorld, at: Vector3) -> void:
	if not w is MetroWorld:
		return
	visit(p, (w as MetroWorld).local_site(p.position))
	if _hits.has(p.seat.index):
		return
	var site := (w as MetroWorld).local_site(at)
	if site and _visits.get(p.seat.index) == site.key:
		_hits[p.seat.index] = true
		event("first_hit", site.key, str(p.seat.index))


func preview(id: String) -> void:
	if file and id != _preview:
		_preview = id
		event("preview", id)
