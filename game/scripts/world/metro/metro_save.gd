class_name MetroSave
extends RefCounted
## What the players changed in the streamed city, in a file of its own beside the save: which pieces are gone, which lie elsewhere,
## which patches are clean, and how open each square of the ground is. The main thread only packs the chunks that changed since the
## last time. A thread writes the file, because it can be large.
##
## The save has the name of the file's contents (`trash_id`), so a file of an older game counts for nothing.

const SCHEMA := 1

static var _task := -1


## One file for each shift of a city, next to the save.
static func path(key: String) -> String:
	return "%s-%s%s.city" % [Game.save_path.get_basename(), key, "-%d" % Game.shift if Game.shift > 1 else ""]


static func read(t: MetroTrash) -> void:
	finish()
	var w := t.world as MetroWorld
	var st := Game.city_state(w.key)
	var d := _open(path(w.key))
	if st.has("trash_id") and d.get("id") == st.trash_id and d.get("schema") == SCHEMA and d.get("layout") == t.stream.layout():
		var at: PackedInt32Array = d.at
		for i in d.chunks.size():
			t.stream.states[Vector2i(at[i * 2], at[i * 2 + 1])] = _unpack(d.chunks[i])
		w._open = d.open
		for z in mini(d.mass.size(), t.zone_mass.size() - 1):
			t.zone_mass[z] = clampf(d.mass[z], 0, t.zone_mass0[z])
			t.zone_left[z] = d.left[z]
	# A district that was restored has no trash, also when this version puts the trash elsewhere.
	for z in t.zone_mass0.size() - 1:
		if st.restored[z]:
			t.zone_mass[z] = 0.0
			t.zone_left[z] = 0
			t._wipe(z)
	t.alive_total = 0
	for z in t.zone_mass0.size() - 1:
		t.alive_total += t.zone_left[z]


static func _open(file: String) -> Dictionary:
	if not FileAccess.file_exists(file):
		return {}
	var f := FileAccess.open_compressed(file, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var d = f.get_var() if f else null
	if not d is Dictionary or not d.get("open") is PackedByteArray or d.open.size() != MetroWorld.WIDE * MetroWorld.DEEP:
		push_warning("The file of the city cannot be read: " + file)
		return {}
	return d


static func write(t: MetroTrash) -> void:
	if not Game.save_enabled:
		return
	finish()
	var w := t.world as MetroWorld
	var st := Game.city_state(w.key)
	if not st.has("trash_id"):
		st.trash_id = "%x%x" % [int(Time.get_unix_time_from_system()), randi()]
	var at := PackedInt32Array()
	var chunks: Array[PackedByteArray] = []
	for c: Vector2i in t.stream.states:
		var s: CityStream.State = t.stream.states[c]
		if s.packed.is_empty():
			s.packed = _pack(s)
		at.append_array([c.x, c.y])
		chunks.append(s.packed)
	var d := {"schema": SCHEMA, "layout": t.stream.layout(), "id": st.trash_id, "at": at, "chunks": chunks, "mass": t.zone_mass.slice(0, -1), "left": t.zone_left.slice(0, -1),
		"open": w._open.duplicate()}
	_task = WorkerThreadPool.add_task(_put.bind(path(w.key), d), false, "city save")


## In a thread. The new file takes the place of the old one only when all of it is there.
static func _put(file: String, d: Dictionary) -> void:
	var f := FileAccess.open_compressed(file + ".tmp", FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_warning("Could not save the city: %s" % error_string(FileAccess.get_open_error()))
		return
	f.store_var(d)
	var bad := f.get_error()
	f.close()
	if bad == OK:
		DirAccess.rename_absolute(file + ".tmp", file)
	else:
		push_warning("Could not save the city: %s" % error_string(bad))


## Waits until the file is written.
static func finish() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1


static func _pack(s: CityStream.State) -> PackedByteArray:
	var slots := PackedInt32Array(s.moved.keys())
	var places := PackedFloat32Array()
	for n in s.moved.values():
		places.append_array(n)
	return var_to_bytes([s.clean, s.gone, slots, places])


static func _unpack(b: PackedByteArray) -> CityStream.State:
	var d: Array = bytes_to_var(b)
	var s := CityStream.State.new()
	s.packed = b
	s.clean = d[0]
	s.gone = d[1]
	for i in d[2].size():
		s.moved[d[2][i]] = d[3].slice(i * 12, i * 12 + 12)
	return s
