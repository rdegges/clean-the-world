extends Node
## Sound: pooled one-shots with random variants, named loops, ambience beds and the adaptive score.
##
## Score: a city has four pieces, one per mood, and only one piece ever plays. A change waits for the start of a phrase,
## stops the old piece so that only its reverb rings, covers the gap with a short bridge, then starts the new piece
## from its beginning.

const DIR := "res://assets/audio/"
const PENTA := [1.0, 1.122, 1.26, 1.498, 1.682, 2.0]
const MOOD_UP := [.16, .42, .72]    ## heal value that lifts the score to mood 1, 2, 3
const MOOD_BACK := .05              ## and how far below it heal must fall to drop back
const MOOD_SETTLE := 4.0            ## seconds the wanted mood must stay the same, so a fast climb is one change
const MOOD_HOLD := 25.0             ## shortest time a mood plays
const CUE_LEAD := .75               ## leave this long before the phrase starts
const CUT := .6                     ## fade of the old piece, over before the new phrase; its reverb rings on
const GAP_MOOD := 4.4               ## from leaving a piece to starting the next, with the bridge
const GAP_TRACK := 3.0              ## the same between title and city
const RING := 1.4                   ## level of the ringing reverb

var _banks := {}
var _p2: Array[AudioStreamPlayer] = []
var _p3: Array[AudioStreamPlayer3D] = []
var _i2 := 0
var _i3 := 0
var _loops := {}
var _amb := {}
var _music: AudioStreamPlayer
var _bridge: AudioStreamPlayer
var _ring: AudioEffectReverb
var _cues := {}
var _track := ""
var _pieces: Array[AudioStream] = []    # the moods of a city, or one stream
var _names: Array[String] = []
var _heal := 0.0
var _mood := 0       # what plays
var _goal := 0       # what heal asks for
var _settled := 0.0
var _age := 0.0
var _leaving := -1.0    # seconds since the old piece was left; below 0 = playing
var _gap := 0.0
var _pos := 0.0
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
	AudioServer.add_bus()
	AudioServer.set_bus_name(AudioServer.bus_count - 1, "Score")
	AudioServer.set_bus_send(AudioServer.bus_count - 1, "Music")
	_ring = AudioEffectReverb.new()
	_ring.room_size = .86
	_ring.damping = .45
	_ring.hipass = .12
	_ring.wet = 0
	AudioServer.add_bus_effect(AudioServer.bus_count - 1, _ring)
	_music = AudioStreamPlayer.new()
	_music.bus = "Score"
	add_child(_music)
	_bridge = AudioStreamPlayer.new()
	_bridge.bus = "Music"
	add_child(_bridge)
	var cues := DIR + "music/cues.json"
	if ResourceLoader.exists(cues):
		_cues = load(cues).data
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


## Plays the score of a city. It starts in the mood that set_mood() asked for and follows it.
func music_city(city: String) -> void:
	if _track == city:
		return
	var names: Array[String] = []
	for i in 4:
		names.append("%s_%d" % [city, i])
	_music_track(city, names, true)


func music_single(n: String, looped := true) -> void:
	if _track != n:
		_music_track(n, [n], looped)


func _music_track(track: String, names: Array[String], looped: bool) -> void:
	_track = track
	_names = names
	_pieces.clear()
	for n in names:
		var path := DIR + "music/%s.ogg" % n
		var s: AudioStream = load(path) if ResourceLoader.exists(path) else null
		if s:
			s.loop = looped
		_pieces.append(s)
	_goal = _mood_for(_heal, 0)
	if _leaving < 0:
		_leave(GAP_TRACK)
	elif _bridge.playing:
		create_tween().tween_property(_bridge, "volume_db", -60, 1.0)


func set_mood(heal: float) -> void:
	_heal = clampf(heal, 0, 1)


## The mood for a heal value, with hysteresis around the mood that is wanted now.
func _mood_for(heal: float, now: int) -> int:
	if _pieces.size() < 2:
		return 0
	while now < 3 and heal >= MOOD_UP[now]:
		now += 1
	while now > 0 and heal < MOOD_UP[now - 1] - MOOD_BACK:
		now -= 1
	return now


## True in the frame in which the playing piece reaches the end of a phrase.
func _at_cue() -> bool:
	var was := _pos
	_pos = _music.get_playback_position()
	var length := _music.stream.get_length()
	var cues: Array = _cues.get(_names[_mood], [])
	if cues.is_empty():    # no written cues: eight equal parts always fall on bar lines
		cues = range(8).map(func(i): return length * i / 8)
	for c: float in cues:
		var t := fposmod(c - CUE_LEAD, length)
		if (was < t and t <= _pos) if _pos >= was else (t > was or t <= _pos):
			return true
	return false


func _leave(gap: float) -> void:
	if not _music.playing:
		_enter()
		return
	_leaving = 0
	_gap = gap


func _enter() -> void:
	_leaving = -1
	_ring.wet = 0
	_mood = _goal
	_age = 0
	_pos = 0
	_music.stop()
	if _pieces[_mood]:
		_music.stream = _pieces[_mood]
		_music.volume_linear = 0
		_music.play()


func _score(dt: float) -> void:
	if _pieces.is_empty():
		return
	var want := _mood_for(_heal, _goal)
	_settled = _settled + dt if want == _goal else 0.0
	_goal = want
	if _leaving >= 0:
		_leaving += dt
		_ring.wet = RING * smoothstep(0, CUT, _leaving) * smoothstep(_gap, _gap - 1.0, _leaving)
		_music.volume_linear = cos(minf(_leaving / CUT, 1) * PI * .5)
		if _leaving >= _gap:
			_enter()
		return
	_age += dt
	if not _music.playing:
		return
	# The files start with .6 s of room before the first beat, so this fade touches no note.
	_music.volume_linear = smoothstep(0, .5, _age)
	if _at_cue() and _goal != _mood and _settled >= MOOD_SETTLE and _age >= MOOD_HOLD:
		_leave(GAP_MOOD)
		var path := DIR + "music/%s_bridge.ogg" % _track
		if ResourceLoader.exists(path):
			_bridge.stream = load(path)
			_bridge.volume_db = 0
			_bridge.play()


func _process(dt: float) -> void:
	_chain_t -= dt
	_score(dt)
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
