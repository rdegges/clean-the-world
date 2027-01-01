class_name UiKit
## Fonts, colours, the shared Theme and small vector icons.

const BG := Color(.035, .036, .038, .92)
const PANEL := Color(.075, .077, .080, .94)
const LINE := Color(.32, .30, .27)
const TEXT := Color(.90, .87, .80)
const DIM := Color(.76, .73, .67)
const AMBER := Color(.98, .66, .24)
const LIFE := Color(.62, .80, .38)
const WARN := Color(.90, .36, .22)
const CORE := Color(.45, .82, .88)
const CHIP := Color(.80, .66, 1.0)

static var _theme: Theme
static var _icons := {}

## 24 x 24 stroke icons.
const ICONS := {
	"socket": "M8 3v5M16 3v5M5 8h14v4a7 7 0 0 1-14 0zM12 19v3",
	"viewfinder": "M3 7h5l2-3h4l2 3h5v13H3zM12 9a4 4 0 1 0 .01 0",
	"lane": "M4 12h16M13 5l7 7-7 7M4 5v14",
	"valve": "M12 2v20M2 12h20M12 4a8 8 0 1 0 .01 0M12 10a2 2 0 1 0 .01 0",
	"bell": "M4 18h16l-2-4V9a6 6 0 0 0-12 0v5zM10 21h4",
	"rail": "M8 3L4 21M16 3l4 18M7 6h10M6 11h12M4 17h16",
	"fist": "M5 10V8a2 2 0 0 1 4 0V6a2 2 0 0 1 4 0v1a2 2 0 0 1 4 0v2a2 2 0 0 1 3 1v5a6 6 0 0 1-6 6h-3a6 6 0 0 1-6-6zM5 12h7a2 2 0 0 1 0 4h-2",
	"rate": "M4 17l5-5-5-5M12 17l5-5-5-5",
	"wide": "M12 5v14M5 12h14M8 8l-4 4 4 4M16 8l4 4-4 4",
	"reach": "M3 12h15M13 6l6 6-6 6M3 7v10",
	"slam": "M12 3v10M7 9l5 5 5-5M3 20h18M6 17l-2 3M18 17l2 3",
	"crit": "M12 2v5M12 17v5M2 12h5M17 12h5M12 9l3 3-3 3-3-3z",
	"combo": "M3 17c3 0 3-10 6-10s3 10 6 10 3-6 6-6",
	"wreck": "M3 16h18l-2-5-4-1-2-3H8l-2 4-3 1zM7 19a2 2 0 1 0 0-.1M17 19a2 2 0 1 0 0-.1",
	"small": "M8 4h8l-1 16H9zM8 8h8",
	"quake": "M12 3l-3 7 5 2-4 9M4 8l2 4-2 4M20 8l-2 4 2 4",
	"wave": "M4 12c0-5 3-8 3-8M4 12c0 5 3 8 3 8M10 12c0-4 2-6 2-6M10 12c0 4 2 6 2 6M16 8v8M20 10v4",
	"doctrine": "M12 2l8 4v6c0 5-4 8-8 10-4-2-8-5-8-10V6zM12 7v9M8.5 11h7",
	"hopper": "M4 6h16l-2 13H6zM8 6V3h8v3M9 10v5M15 10v5",
	"battery": "M4 8h14v9H4zM20 11v3M8 11v3M12 11v3",
	"legs": "M9 3v7l-3 4v6h5M15 3v7l3 4v6h-5",
	"eff": "M12 3a9 9 0 1 0 9 9M12 7v5l4 2M17 3l4 4M21 3l-4 4",
	"dash": "M9 6l6 6-6 6M3 9h4M2 12h5M3 15h4M15 6l6 6-6 6",
	"jump": "M12 21V8M6 13l6-6 6 6M5 3h14",
	"home": "M4 11l8-7 8 7M6 10v10h12V10M10 20v-6h4v6",
	"solar": "M12 8a4 4 0 1 0 .1 0M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M19 5l-2 2M7 17l-2 2",
	"box": "M4 7l8-4 8 4v10l-8 4-8-4zM4 7l8 4 8-4M12 11v10",
	"magnet": "M6 4v8a6 6 0 0 0 12 0V4h-4v8a2 2 0 0 1-4 0V4zM6 8h4M14 8h4",
	"bale": "M4 7h16v11H4zM8 7v11M16 7v11M4 12h16",
	"press": "M4 3h16v5H4zM12 8v5M7 13h10v3H7zM4 21h16",
	"scan": "M12 12l6-6M12 21a9 9 0 1 1 9-9M12 16a4 4 0 1 1 4-4",
	"grab": "M5 4v6l3 4M19 4v6l-3 4M9 4v5M15 4v5M8 15h8v5H8z",
	"tip": "M4 9l9-5 4 8-9 5zM17 14v2M14 16v3M19 17v3",
	"coin": "M12 3a9 9 0 1 0 .1 0M13 7l-4 6h6l-4 5",
	"leaf": "M5 19c0-10 6-14 15-14 0 9-4 15-13 14M5 19c2-5 5-7 9-9",
	"glass": "M7 3h10l-1 8a4 4 0 0 1-8 0zM12 15v6M8 21h8",
	"chip": "M7 7h10v10H7zM10 3v4M14 3v4M10 17v4M14 17v4M3 10h4M3 14h4M17 10h4M17 14h4",
	"plastic": "M10 2h4v4l2 3v12H8V9l2-3zM8 13h8",
	"metal": "M12 3l8 5v8l-8 5-8-5V8zM12 8a4 4 0 1 0 .1 0",
	"luck": "M12 3l2.5 6 6.5.5-5 4 1.5 6.500-5.500-3.500-5.500 3.500 1.500-6.500-5-4 6.500-.500z",
	"truck": "M2 7h11v9H2zM13 10h5l3 3v3h-8zM6 16a2 2 0 1 0 .1 0M17 16a2 2 0 1 0 .1 0",
	"crane": "M7 21V4M4 21h6M3 7h18M7 4l9 3M17 7v5M14 17c0-3 1-5 3-5s3 2 3 5M17 12v3",
	"pad": "M4 17h16M6 20h12M12 3v9M8 9l4 4 4-4",
	"bot": "M6 9h12v9H6zM12 9V5M12 4a1 1 0 1 0 .1 0M9 13h1M14 13h1M3 12v4M21 12v4",
	"drill": "M4 8h9v7H4zM13 9l8 2.500-8 2.500M6 15v5M10 15v5",
	"drone": "M8 11h8v4H8zM3 7h6M15 7h6M6 7l3 4M18 7l-3 4M10 18h4",
	"sprout": "M12 21v-9M12 12C12 7 8 5 4 5c0 5 3 7 8 7M12 14c0-4 3-6 8-6 0 4-3 6-8 6",
	"brain": "M12 5a3 3 0 0 0-6 1 3 3 0 0 0-1 6 3 3 0 0 0 3 5 3 3 0 0 0 4 1zM12 5a3 3 0 0 1 6 1 3 3 0 0 1 1 6 3 3 0 0 1-3 5 3 3 0 0 1-4 1z",
	"moon": "M19 15A8 8 0 1 1 10 4a6 6 0 0 0 9 11z",
	"root": "M12 3v8M12 11c-4 1-7 4-7 9M12 11c4 1 7 4 7 9M12 11v10",
	"rain": "M6 13a4 4 0 0 1 1-8 5 5 0 0 1 9 1 3.500 3.500 0 0 1 1 7zM8 17l-1 3M12 17l-1 3M16 17l-1 3",
	"bee": "M12 8c4 0 5 3 5 6s-2 6-5 6-5-3-5-6 1-6 5-6zM7 13h10M8 17h8M12 8C9 3 4 4 5 7s5 2 7 1zM12 8c3-5 8-4 7-1s-5 2-7 1z",
	"tree": "M12 21v-7M12 3l6 8H6zM12 8l7 7H5z",
	"bird": "M3 9c4-3 7-1 9 3 2-4 5-6 9-3-4 0-7 3-9 8-2-5-5-8-9-8z",
	"heart": "M12 20C4 14 3 10 5 7s6-2 7 1c1-3 5-4 7-1s1 7-7 13z",
	"core": "M12 2l9 10-9 10L3 12zM12 7l4.500 5-4.500 5-4.500-5z",
	"lock": "M6 11h12v9H6zM8 11V8a4 4 0 0 1 8 0v3",
	"pin": "M8 3h8M9 3v7l-3 4h12l-3-4V3M12 14v7",
	"check": "M4 12l5 5L20 6",
}
const SKILL_ICON := {
	"d_pow": "fist", "d_rate": "rate", "d_splash": "wide", "d_reach": "reach", "d_slam": "slam", "d_pow2": "fist", "d_slamp": "slam", "d_crit": "crit",
	"d_combo": "combo", "d_critm": "crit", "d_slamr": "wide", "d_big": "wreck", "d_small": "small", "d_quake": "quake", "d_wave": "wave", "d_wavep": "wave", "d_waver": "reach",
	"c_carry": "hopper", "c_batt": "battery", "c_legs": "legs", "c_eff": "eff", "c_carry2": "hopper", "c_sprint": "rate", "c_dash": "dash", "c_jump": "jump", "c_recall": "home",
	"c_batt2": "battery", "c_solar": "solar", "c_black": "box",
	"l_mag": "magnet", "l_val": "bale", "l_press": "press", "l_scan": "scan", "l_hand": "rate", "l_grab": "grab", "l_tip": "tip", "l_metal": "metal", "l_poly": "plastic", "l_org": "leaf", "l_glass": "glass", "l_circ": "chip",
	"l_pull": "magnet", "l_pullr": "reach", "l_lucky": "luck", "l_relay": "pad",
	"f_chassis": "truck",
	"f_mag": "magnet",
	"f_side": "wide",
	"f_coil": "battery",
	"f_crusher": "grab",
	"f_pulse": "wave",
	"f_vortex": "quake",
	"f_dock": "bot",
	"f_docks": "hopper",
	"f_deploy": "rate",
	"f_scavenge": "small",
	"f_break": "drill",
	"f_fly": "drone",
	"f_hive": "brain",
	"f_ram": "wreck",
	"f_jaw": "grab",
	"f_gun": "reach",
	"f_bomb": "slam",
	"f_cluster": "crit",
	"f_sonic": "wave",
	"f_siege": "quake",
	"f_spring": "legs",
	"f_compact": "hopper",
	"f_trailer": "truck",
	"f_sort": "box",
	"f_press": "press",
	"f_factory": "bale",
	"f_gps": "scan",
	"f_summon": "home",
	"f_auto": "rate",
	"f_second": "truck",
	"f_loader": "grab",
	"f_route": "pad",
	"f_fleet": "brain",
	"f_implosion": "quake",
	"f_mdrone": "drone",
	"f_botbomb": "slam",
	"f_vacuum": "magnet",
	"f_convoy": "bot",
	"f_artillery": "reach",
	"f_bed": "truck", "f_motor": "rate", "f_scoop": "hopper", "f_plow": "wreck",
	"s_solar": "solar", "s_pick": "bot", "s_bin": "hopper", "s_speed": "rate", "s_break": "drill", "s_power": "drill", "s_haul": "drone", "s_sow": "sprout", "s_brain": "brain", "s_away": "moon",
	"b_soil": "sprout", "b_photo": "solar", "b_root": "root", "b_rain": "rain", "b_pollen": "bee", "b_canopy": "tree", "b_species": "bird", "b_mem": "heart"}


static func font(w := "SemiBold") -> Font:
	return load("res://assets/fonts/BarlowCondensed-%s.ttf" % w)


static func icon(n: String, col := Color.WHITE, px := 48) -> Texture2D:
	var k := "%s%s%d" % [n, col.to_html(), px]
	if not _icons.has(k):
		var im := Image.new()
		im.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24"><path d="%s" fill="none" stroke="#%s" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>' % [ICONS.get(n, ICONS.doctrine), col.to_html(false)], px / 24.0)
		_icons[k] = ImageTexture.create_from_image(im)
	return _icons[k]


static func skill_icon(id: String, col := Color.WHITE, px := 48) -> Texture2D:
	return icon(SKILL_ICON.get(id, "doctrine"), col, px)


static func box(bg: Color, border := Color.TRANSPARENT, bw := 0, pad := 14, radius := 3) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font("Medium")
	t.default_font_size = 24
	t.set_color("font_color", "Label", TEXT)
	for c in ["Button", "OptionButton"]:
		var n := box(Color(.10, .10, .105, .85), Color(.25, .24, .22), 1, 12)
		n.content_margin_left = 22
		n.content_margin_right = 22
		var f := box(Color(.20, .15, .08, .95), AMBER, 2, 12)
		f.content_margin_left = 22
		f.content_margin_right = 22
		var h: StyleBoxFlat = n.duplicate()
		h.bg_color = Color(.16, .14, .11, .95)
		t.set_stylebox("normal", c, n)
		t.set_stylebox("hover", c, h)
		t.set_stylebox("pressed", c, f)
		t.set_stylebox("focus", c, f)
		t.set_stylebox("disabled", c, box(Color(.07, .07, .07, .6), Color(.16, .15, .14), 1, 12))
		t.set_color("font_color", c, TEXT)
		t.set_color("font_focus_color", c, Color(1, .93, .80))
		t.set_color("font_hover_color", c, Color(1, .95, .86))
		t.set_color("font_disabled_color", c, Color(.42, .40, .37))
		t.set_font("font", c, font())
		t.set_font_size("font_size", c, 26)
	t.set_stylebox("panel", "PanelContainer", box(PANEL, Color(.24, .225, .20), 1, 24))
	var g := box(Color(.18, .175, .165), Color.TRANSPARENT, 0, 0, 2)
	g.content_margin_top = 4
	g.content_margin_bottom = 4
	t.set_stylebox("slider", "HSlider", g)
	var ga := box(AMBER.darkened(.25), Color.TRANSPARENT, 0, 0, 2)
	ga.content_margin_top = 4
	ga.content_margin_bottom = 4
	t.set_stylebox("grabber_area", "HSlider", ga)
	t.set_stylebox("grabber_area_highlight", "HSlider", ga)
	t.set_stylebox("focus", "HSlider", box(Color(1, .7, .3, .08), AMBER, 2, 6))
	# A switch that is on must not look like the focused one.
	var off := box(Color(.10, .10, .105, .85), Color(.25, .24, .22), 1, 12)
	off.content_margin_left = 22
	off.content_margin_right = 22
	for n in ["normal", "pressed", "hover", "hover_pressed"]:
		t.set_stylebox(n, "CheckButton", off)
	t.set_stylebox("focus", "CheckButton", box(Color(1, .7, .3, .08), AMBER, 2, 6))
	t.set_stylebox("panel", "PopupMenu", box(Color(.08, .08, .085, .98), LINE, 1, 8))
	_theme = t
	return t


static func label(text: String, size := 24, col := TEXT, w := "SemiBold") -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", font(w))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


## Letter-spaced small capitals for headings.
static func spaced(w := "SemiBold", spacing := 4) -> Font:
	var f := FontVariation.new()
	f.base_font = font(w)
	f.spacing_glyph = spacing
	return f
