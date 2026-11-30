class_name CombatLoopHUD
extends CanvasLayer

## Graybox Combat Loop v2 HUD (GDD §3.4, LOOP-01): energy bar + LV badge +
## state hint, drawn below the existing left panel. Pure presentation: Arena
## feeds it CombatLoop energy_changed() state; the HUD holds no gameplay state.
##
## ASCII-only copy so the default theme font renders it (matches hud.gd).

const C_TRACK := Color(0.06, 0.07, 0.10, 0.92)
const C_BORDER := Color(0.35, 0.42, 0.55, 0.9)
const C_CHARGE := Color("#37C6FF")
const C_HOLD := Color("#FFD24A")
const C_DECAY := Color(0.78, 0.46, 0.30)
const C_TEXT := Color(0.93, 0.95, 1.0)
const C_DIM := Color(0.60, 0.66, 0.78)
const C_GOLD := Color("#FFD24A")

const BAR_W := 320.0
const BAR_H := 22.0
const MARGIN := 32.0
## Below hud.gd's left panel (HP / EN bars, ammo, duang, laser end ~y=193).
const TOP := 214.0

var _fill: ColorRect
var _bar_label: Label
var _level_label: Label
var _hint: Label
var _max_level: int = 3


func _ready() -> void:
	layer = 11
	_build()


## Max level drives the "skills ready" vs "level up" hint (config-driven).
func set_max_level(max_level: int) -> void:
	_max_level = max_level


## Mirror one CombatLoop state snapshot.
func set_state(percent: float, level: int, phase: int) -> void:
	var ratio := clampf(percent / 100.0, 0.0, 1.0)
	_fill.size.x = BAR_W * ratio
	_level_label.text = "LV%d" % level

	var color := C_CHARGE
	var text := "CHARGE  %d%%" % int(round(percent))
	var hint := "stand still + hold Q (LB) to charge"
	var hint_color := C_DIM
	match phase:
		EnergyModel.Phase.HOLDING:
			color = C_HOLD
			text = "READY  %d%%" % int(round(percent))
			if level >= _max_level:
				hint = "LV MAX  -  skills ready"
			else:
				hint = "press W + Q (stick up + LB) to level up"
			hint_color = C_GOLD
		EnergyModel.Phase.DECAYING:
			color = C_DECAY
			text = "DECAY  %d%%" % int(round(percent))
			hint = "bar draining  -  refill to hold again"
			hint_color = C_DECAY
	_fill.color = color
	_bar_label.text = text
	_hint.text = hint
	_hint.add_theme_color_override("font_color", hint_color)


# --- Build -------------------------------------------------------------------

func _build() -> void:
	var track := ColorRect.new()
	track.position = Vector2(MARGIN, TOP)
	track.size = Vector2(BAR_W, BAR_H)
	track.color = C_TRACK
	add_child(track)

	_fill = ColorRect.new()
	_fill.position = Vector2(MARGIN, TOP)
	_fill.size = Vector2(0, BAR_H)
	_fill.color = C_CHARGE
	add_child(_fill)

	for edge in [
		{"p": Vector2(MARGIN - 1, TOP - 1), "s": Vector2(BAR_W + 2, 1)},
		{"p": Vector2(MARGIN - 1, TOP + BAR_H), "s": Vector2(BAR_W + 2, 1)},
		{"p": Vector2(MARGIN - 1, TOP - 1), "s": Vector2(1, BAR_H + 2)},
		{"p": Vector2(MARGIN + BAR_W, TOP - 1), "s": Vector2(1, BAR_H + 2)},
	]:
		var fr := ColorRect.new()
		fr.position = edge.p
		fr.size = edge.s
		fr.color = C_BORDER
		add_child(fr)

	_bar_label = _make_label(Vector2(MARGIN + 8, TOP - 1), 16, C_TEXT)
	_bar_label.size = Vector2(BAR_W - 16, BAR_H + 4)
	_bar_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	_level_label = _make_label(Vector2(MARGIN + BAR_W + 14, TOP - 3), 24, C_GOLD)

	_hint = _make_label(Vector2(MARGIN, TOP + BAR_H + 6), 16, C_DIM)


func _make_label(pos: Vector2, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = Vector2(BAR_W + 80, font_size * 1.5)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	add_child(l)
	return l
