class_name LoadScreen
extends Control
## Covers the screen while a city is built: its name, how far it is, and one tip.
## CityWorld.pace() reports the progress and lets frames through, so the bar moves.

signal lifted                            ## the words are gone and the city begins to show

const BACK := Color(.02, .02, .022)      ## the colour of the engine's own start-up screen
const SETTLE := 3                        ## frames of the finished city to draw first: they are slow
const FADE := .5
const LEFT := 120.0
const BASICS := 3                        ## the first tips are for new players
const TIPS := [
	"Your battery charges inside the lit ring at the Drop-off machine.",
	"Stand still on the steel plate to unload your hopper.",
	"Clear 90% of a district, and life does the rest.",
	"Break things in quick succession for a bonus. Hits on something big keep the streak alive.",
	"Big wrecks have a glowing weak point. Punch it for at least double damage.",
	"Press punch just as an armful lands in the Drop-off machine. The next one is faster and pays more.",
	"Dig into the foot of a pile, and what lies on top comes down.",
	"Heavy trash crushes smaller things when it falls.",
	"Scrap you leave behind gathers into a bundle and waits for you.",
	"Circuits are worth the most. Look for old electronics.",
	"Wrecked signs, barriers and rubble in the streets pay too.",
	"Healed land earns Watts every second.",
	"Pick up a crate or a drum and throw it. Fuel, gas and toxic drums blow up where they land.",
	"Jump, then press punch: HOD-7 dives fist first. The higher the fall, the harder the blow.",
	"Zoom the camera all the way in to see through the robot's eyes.",
]

var share := 0.0                         ## of the work done, 0 to 1
var tip := -1
var _city := {}
var _title := ""
var _settle := -1                        ## frames left before it fades, -1 = still loading
var _shown := 1.0                        ## fades to 0 at the end
var _rng := RandomNumberGenerator.new()  ## its own, so that a seeded run stays the same
var _name_font := UiKit.spaced("Bold", 10)
var _place_font := UiKit.spaced("SemiBold", 5)
var _tip_font := UiKit.font("Medium")


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = PROCESS_MODE_ALWAYS
	hide()


func open(city: String, shift := 1) -> void:
	_city = Data.CITIES[city]
	_title = Game.city_title(city, shift)
	share = 0.0
	_settle = -1
	var last := tip
	while tip == last:
		tip = _rng.randi() % (BASICS if Game.tutorial < 4 else TIPS.size())
	_shown = 1.0
	show()
	queue_redraw()


func advance(to: float) -> void:
	share = maxf(share, to)
	queue_redraw()


## The city is ready: fade out once it has been drawn.
func close() -> void:
	advance(1.0)
	_settle = SETTLE


func _process(dt: float) -> void:
	if not visible or _settle < 0:
		return
	if _settle > 0:
		_settle -= 1
		return
	var was := _shown
	_shown -= minf(dt, .05) / FADE      # the first frames can take long: still show the fade
	if was > .5 and _shown <= .5:
		lifted.emit()
	queue_redraw()
	if _shown <= 0:
		hide()


func _draw() -> void:
	# The words go first, so that they never lie over the title menu.
	draw_rect(Rect2(Vector2.ZERO, size), Color(BACK, minf(1, _shown * 2)))
	var a := clampf(_shown * 2 - 1, 0, 1)
	if a <= 0:
		return
	var big: float = Game.settings.text_scale
	var y := size.y - 250
	draw_string(_name_font, Vector2(LEFT - 4, y), _title, HORIZONTAL_ALIGNMENT_LEFT, -1, 104, Color(UiKit.TEXT, a))
	draw_string(_place_font, Vector2(LEFT, y + 48), String(_city.place).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, int(26 * big), Color(UiKit.AMBER, a))
	var bar := Rect2(LEFT, y + 84, size.x - LEFT * 2, 5)
	draw_rect(bar, Color(.16, .155, .145, a))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * share, bar.size.y)), Color(UiKit.AMBER, a))
	draw_string(_tip_font, Vector2(LEFT, y + 142), TIPS[tip], HORIZONTAL_ALIGNMENT_LEFT, -1, int(28 * big), Color(UiKit.DIM, a))
