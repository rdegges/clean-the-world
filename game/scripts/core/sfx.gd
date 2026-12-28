extends Node
## Sound: pooled one-shots with random variants, named loops, ambience beds and the adaptive score.

const DIR := "res://assets/audio/"
const PENTA := [1.0, 1.122, 1.26, 1.498, 1.682, 2.0]

var _banks := {}
var _p2: Array[AudioStreamPlayer] = []
var _p3: Array[AudioStreamPlayer3D] = []
var _i2 := 0
var _i3 := 0
var _loops := {}
var _amb := {}
var _music: AudioStreamPlayer
var _sync: AudioStreamSynchronized
var _mood := 0.0
var _mood_goal := 0.0
var _track := ""
var _chain := 0
var _chain_t := 0.0


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	for b in ["Music", "SFX", "Ambience"]:
		if AudioServer.get_bus_index(b) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, b)
	var rv := AudioEffectReverb.new()
	rv.room_size = .5
	rv.wet = .10
	rv.damping = .7
	AudioServer.add_bus_effect(AudioServer.get_bus_index("SFX"), rv)
	var lim := AudioEffectHardLimiter.new()
	AudioServer.add_bus_effect(0, lim)
	for f in ResourceLoader.list_directory(DIR + "sfx") if DirAccess.dir_exists_absolute(DIR + "sfx") else PackedStringArray():
		if f.ends_with(".ogg"):
			var n := f.trim_suffix(".ogg")
			var u := n.rfind("_")
			if u > 0 and n.substr(u + 1).is_valid_int():
				n = n.substr(0, u)
			if not _banks.has(n):
				_banks[n] = []
			_banks[n].append(load(DIR + "sfx/" + f))
	for i in 14:
		var a := AudioStreamPlayer.new()
		a.bus = "SFX"
		add_child(a)
		_p2.append(a)
	for i in 26:
		var a := AudioStreamPlayer3D.new()
		a.bus = "SFX"
		a.unit_size = 7
		a.max_distance = 90
		a.attenuation_filter_cutoff_hz = 9000
		add_child(a)
		_p3.append(a)
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)
	apply_volumes()


func apply_volumes() -> void:
	for b in [["Master", "master"], ["Music", "music"], ["SFX", "sfx"], ["Ambience", "ambience"]]:
		var i := AudioServer.get_bus_index(b[0])
		var v: float = Game.settings[b[1]]
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v * v, .0001)))
		AudioServer.set_bus_mute(i, v <= .001)


func _pick(n: String) -> AudioStream:
	var b: Array = _banks.get(n, [])
	return b[randi() % b.size()] if b.size() else null


func play(n: String, db := 0.0, pitch := 1.0) -> void:
	var s := _pick(n)
	if s:
		_i2 = (_i2 + 1) % _p2.size()
		_p2[_i2].stream = s
		_p2[_i2].volume_db = db
		_p2[_i2].pitch_scale = pitch
		_p2[_i2].play()


func play_at(n: String, at: Vector3, db := 0.0, pitch := 1.0) -> void:
	var s := _pick(n)
	if s:
		_i3 = (_i3 + 1) % _p3.size()
		_p3[_i3].stream = s
		_p3[_i3].global_position = at
		_p3[_i3].volume_db = db + 2
		_p3[_i3].pitch_scale = pitch * randf_range(.93, 1.07)
		_p3[_i3].play()


## Quick pickups climb a pentatonic scale.
func pickup() -> void:
	_chain = _chain + 1 if _chain_t > 0 else 0
	_chain_t = .9
	play("pickup", -13, PENTA[mini(_chain / 3, 5)])


func loop(n: String, on: bool, db := 0.0) -> void:
	if not _loops.has(n):
		if not on or not _banks.has(n):
			return
		var a := AudioStreamPlayer.new()
		a.bus = "SFX"
		a.stream = _banks[n][0]
		a.stream.loop = true
		a.volume_db = -60
		add_child(a)
		_loops[n] = {"p": a, "on": false, "db": db}
	var l: Dictionary = _loops[n]
	l.on = on
	l.db = db
	if on and not l.p.playing:
		l.p.play()


## beds: {name: volume 0..1}
func ambience(beds: Dictionary) -> void:
	for n in beds:
		if not _amb.has(n):
			var path := DIR + "amb/%s.ogg" % n
			if not ResourceLoader.exists(path):
				continue
			var a := AudioStreamPlayer.new()
			a.bus = "Ambience"
			a.stream = load(path)
			a.stream.loop = true
			a.volume_db = -60
			add_child(a)
			_amb[n] = {"p": a, "goal": 0.0}
	for n in _amb:
		_amb[n].goal = beds.get(n, 0.0)


## Plays the four moods of a city's score in sync. set_mood() moves between them.
func music_city(city: String) -> void:
	if _track == city:
		return
	_track = city
	_sync = AudioStreamSynchronized.new()
	_sync.stream_count = 4
	for i in 4:
		var path := DIR + "music/%s_%d.ogg" % [city, i]
		if not ResourceLoader.exists(path):
			return
		var s: AudioStream = load(path)
		s.loop = true
		_sync.set_sync_stream(i, s)
	_mood = _mood_goal
	_mix()
	_fade_to(_sync)


func music_single(n: String, looped := true) -> void:
	if _track == n:
		return
	_track = n
	_sync = null
	var path := DIR + "music/%s.ogg" % n
	if ResourceLoader.exists(path):
		var s: AudioStream = load(path)
		s.loop = looped
		_fade_to(s)


func _fade_to(s: AudioStream) -> void:
	var t := create_tween()
	if _music.playing:
		t.tween_property(_music, "volume_db", -50.0, 1.6)
	t.tween_callback(func():
		_music.stream = s
		_music.volume_db = -30
		_music.play())
	t.tween_property(_music, "volume_db", 0.0, 2.5)


func set_mood(heal: float) -> void:
	_mood_goal = clampf(heal * 3.3, 0, 3)


func _mix() -> void:
	if _sync:
		for i in 4:
			var d := absf(_mood - i)
			_sync.set_sync_stream_volume(i, linear_to_db(maxf(cos(clampf(d, 0, 1) * PI * .5), .0005)))


func _process(dt: float) -> void:
	_chain_t -= dt
	if absf(_mood - _mood_goal) > .001:
		_mood = move_toward(_mood, _mood_goal, dt * .12)
		_mix()
	for n in _loops:
		var l: Dictionary = _loops[n]
		l.p.volume_db = lerpf(l.p.volume_db, l.db if l.on else -60.0, 1.0 - exp(-7.0 * dt))
		if not l.on and l.p.volume_db < -55:
			l.p.stop()
	for n in _amb:
		var a: Dictionary = _amb[n]
		var goal := linear_to_db(maxf(a.goal, .0001))
		a.p.volume_db = lerpf(a.p.volume_db, maxf(goal, -60), 1.0 - exp(-1.2 * dt))
		if a.goal > 0 and not a.p.playing:
			a.p.play(randf() * 8)
		elif a.goal <= 0 and a.p.volume_db < -55:
			a.p.stop()
