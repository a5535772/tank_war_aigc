class_name HUD
extends CanvasLayer

## In-game HUD for the minimal playable level.
##
## Pure presentation: the Arena wires combat signals to these setters; the HUD
## holds no gameplay state. All text is ASCII so the default theme font renders
## it without a bundled CJK font (the main menu owns the Chinese title).
##
## Layout (1920x1080 design size; canvas_items stretch scales it):
##   top-left  : HP / Energy bars + Ammo
##   top-right : enemies remaining, kills, combo
##   upper-mid : transient banner (energy gains / state messages)
##   center    : win/lose overlay (hidden until show_result())

# --- Palette ---
const C_TRACK := Color(0.06, 0.07, 0.10, 0.92)
const C_BORDER := Color(0.35, 0.42, 0.55, 0.9)
const C_HP := Color("#E0463C")
const C_HP_LOW := Color("#FF2A1A")
const C_ENERGY := Color("#2F6BFF")
const C_OVERFLOW := Color("#FFD24A")
const C_TEXT := Color(0.93, 0.95, 1.0)
const C_DIM := Color(0.6, 0.66, 0.78)
const C_GOLD := Color("#FFD24A")
const C_CLEAR := Color("#7CFFB2")
const C_DEAD := Color("#FF5A3C")
## Danger accent for the final-wave preview (gold otherwise).
const C_DANGER := Color("#FF5A3C")

const BAR_W := 320.0
const BAR_H := 22.0
const MARGIN := 32.0

var _hp_fill: ColorRect
var _hp_label: Label
var _energy_fill: ColorRect
var _energy_label: Label
var _ammo_label: Label
var _level_label: Label
var _wave_label: Label
var _enemies_label: Label
var _kills_label: Label
var _combo_label: Label
var _duang_label: Label
var _laser_label: Label
var _banner: Label
var _banner_timer: float = 0.0
var _banner_tween: Tween = null

# --- Wave-transition preview (big stamped card; separate from the small banner) ---
var _wave_band: Panel
var _wave_title: Label
var _wave_hint: Label
var _wave_rule: ColorRect
var _wave_font: SystemFont
var _wave_tween: Tween = null

const C_BANNER_DMG := Color("#FF6A4A")
const C_BANNER_SYS := Color(0.93, 0.95, 1.0)

var _overlay: Control
var _result_title: Label
var _result_hint: Label


func _ready() -> void:
	layer = 10
	_ensure_wave_font()
	_build_left_panel()
	_build_right_panel()
	_build_banner()
	_build_overlay()


## CJK + emoji-capable system font, used by the wave/level banner and the
## persistent level label. Built once before the panels so both can reuse it.
func _ensure_wave_font() -> void:
	if _wave_font != null:
		return
	_wave_font = SystemFont.new()
	_wave_font.font_names = PackedStringArray([
		"Microsoft YaHei", "SimHei", "DengXian",
		"Noto Sans CJK SC", "Noto Sans SC", "Segoe UI Emoji",
	])
	_wave_font.antialiasing = TextServer.FONT_ANTIALIASING_LCD
	_wave_font.hinting = TextServer.HINTING_LIGHT
	_wave_font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO


func _process(delta: float) -> void:
	# Banner lifetime drives nothing now (the tween handles fade-out); kept as a
	# simple guard so callers can still pass durations without errors.
	if _banner_timer > 0.0:
		_banner_timer -= delta


# ---------------------------------------------------------------------------
# Public setters (called by Arena signal handlers)

func set_health(hp: int, max_hp: int) -> void:
	var ratio: float = clamp(float(hp) / float(max(max_hp, 1)), 0.0, 1.0)
	_hp_fill.size.x = BAR_W * ratio
	_hp_fill.color = C_HP_LOW if ratio < 0.3 else C_HP
	_hp_label.text = "HP   %d / %d" % [hp, max_hp]


func set_energy(energy: int, base_cap: int, max_cap: int) -> void:
	var ratio: float = clamp(float(energy) / float(max(max_cap, 1)), 0.0, 1.0)
	_energy_fill.size.x = BAR_W * ratio
	_energy_fill.color = C_OVERFLOW if energy > base_cap else C_ENERGY
	var tag := "OVERFLOW" if energy > base_cap else ""
	_energy_label.text = "EN   %d / %d   %s" % [energy, max_cap, tag]


func set_ammo(cur: int, max_ammo: int) -> void:
	_ammo_label.text = "AMMO  %d / %d" % [cur, max_ammo]


func set_enemies_remaining(n: int) -> void:
	_enemies_label.text = "HOSTILES  %d" % n


## Show the persistent level name in the top-right (e.g. "1-1  前哨接触").
## Uses the CJK wave font so the Chinese name renders. [progress] is the
## "x/total" suffix appended dimly.
func set_level(name: String, progress: String = "") -> void:
	if _level_label == null:
		return
	_level_label.text = name if progress == "" else "%s   %s" % [name, progress]


## Show the current wave number (1-based) vs total.
func set_wave(current: int, total: int) -> void:
	_wave_label.text = "WAVE  %d / %d" % [current, total]


func set_kills(n: int) -> void:
	_kills_label.text = "KILLS  %d" % n


func set_combo(count: int, mult: float) -> void:
	if count >= 2:
		_combo_label.text = "COMBO  x%d   (%.1f)" % [count, mult]
		_combo_label.modulate.a = 1.0
	else:
		_combo_label.text = ""


func set_duang_state(text: String) -> void:
	_duang_label.text = "DUANG  %s" % text


func set_laser_ready(ready: bool) -> void:
	_laser_label.text = "LASER  READY" if ready else "LASER  charging"
	_laser_label.modulate = C_GOLD if ready else C_DIM


## Show a short upper-center message (energy gains, parry result, etc.).
## [tint] recolors the banner; pops in scale and floats up while fading.
func show_banner(text: String, duration_sec: float = 1.6,
		tint: Color = C_GOLD) -> void:
	_banner.text = text
	_banner.add_theme_color_override("font_color", tint)
	_banner_timer = duration_sec
	_banner.modulate.a = 1.0
	_banner.pivot_offset = _banner.size * 0.5
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.set_parallel(true)
	var pop := _banner_tween.tween_property(_banner, "scale", Vector2.ONE, 0.18)
	pop.from(Vector2(1.5, 1.5)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var rise := _banner_tween.tween_property(_banner, "position:y", 110.0, duration_sec)
	rise.from(140.0).set_trans(Tween.TRANS_SINE)
	_banner_tween.chain().tween_property(_banner, "modulate:a", 0.0, 0.25)


## Wave-transition preview: a big stamped card (dark band + accent border) with a
## huge title, a sweeping accent rule, and the warning hint — the "readable in one
## glance" beat players won't miss. Transient combat messages still use show_banner()
## (small, top). [is_final] switches the accent to danger red for the climax wave.
func show_wave_banner(title: String, hint: String, duration_sec: float = 2.5,
		is_final: bool = false) -> void:
	var accent := C_DANGER if is_final else C_GOLD
	_wave_title.text = title
	_wave_title.add_theme_color_override("font_color", accent)
	_wave_hint.text = hint
	_wave_band.add_theme_stylebox_override("panel", _wave_style(accent))
	_wave_rule.color = accent

	if _wave_tween != null and _wave_tween.is_valid():
		_wave_tween.kill()
	for n in [_wave_band, _wave_title, _wave_hint, _wave_rule]:
		n.modulate.a = 0.0
	_wave_band.scale = Vector2(0.82, 0.82)
	_wave_title.scale = Vector2(1.6, 1.6)
	_wave_rule.scale = Vector2(0.05, 1.0)

	_wave_tween = create_tween()
	_wave_tween.set_parallel(true)
	# Band stamps in, title slams on top, accent rule sweeps out from center, then
	# the hint fades in after the title lands.
	_wave_tween.tween_property(_wave_band, "scale", Vector2.ONE, 0.22) \
		.from(Vector2(0.82, 0.82)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_wave_tween.tween_property(_wave_band, "modulate:a", 1.0, 0.12)
	_wave_tween.tween_property(_wave_title, "scale", Vector2.ONE, 0.26) \
		.from(Vector2(1.6, 1.6)).set_delay(0.05) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_wave_tween.tween_property(_wave_title, "modulate:a", 1.0, 0.14).set_delay(0.05)
	_wave_tween.tween_property(_wave_rule, "scale", Vector2.ONE, 0.30) \
		.from(Vector2(0.05, 1.0)).set_delay(0.10) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_wave_tween.tween_property(_wave_rule, "modulate:a", 1.0, 0.16).set_delay(0.10)
	_wave_tween.tween_property(_wave_hint, "modulate:a", 1.0, 0.18).set_delay(0.24)

	# Hold for the read time, then the whole card fades out together.
	_wave_tween.chain().tween_interval(duration_sec)
	_wave_tween.chain().tween_property(_wave_band, "modulate:a", 0.0, 0.30)
	_wave_tween.parallel().tween_property(_wave_title, "modulate:a", 0.0, 0.30)
	_wave_tween.parallel().tween_property(_wave_hint, "modulate:a", 0.0, 0.30)
	_wave_tween.parallel().tween_property(_wave_rule, "modulate:a", 0.0, 0.30)


func show_result(won: bool, win_title: String = "AREA  CLEARED") -> void:
	_overlay.visible = true
	if won:
		_result_title.text = win_title
		_result_title.add_theme_color_override("font_color", C_CLEAR)
	else:
		_result_title.text = "YOU  DIED"
		_result_title.add_theme_color_override("font_color", C_DEAD)
	_result_hint.text = "R  —  restart      Esc  —  main menu"


func hide_result() -> void:
	_overlay.visible = false


# ---------------------------------------------------------------------------
# Build helpers

func _make_label(x: float, y: float, size: int, color: Color,
		align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.position = Vector2(x, y)
	l.size = Vector2(BAR_W + 80, size * 1.5)
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 4)
	add_child(l)
	return l


## Build a labeled bar (track + fill + centered label) at [y]. Returns the fill
## ColorRect and Label so setters can update them.
func _make_bar(y: float, fill_color: Color) -> Dictionary:
	var x := MARGIN
	var track := ColorRect.new()
	track.position = Vector2(x, y)
	track.size = Vector2(BAR_W, BAR_H)
	track.color = C_TRACK
	add_child(track)
	var border := ColorRect.new()
	border.position = Vector2(x - 1, y - 1)
	border.size = Vector2(BAR_W + 2, BAR_H + 2)
	border.color = Color(0, 0, 0, 0)  # transparent fill...
	# Draw a thin frame by adding four 1px rects (ColorRect has no per-side border).
	var frame_col := C_BORDER
	for edge in [
		{"p": Vector2(x - 1, y - 1), "s": Vector2(BAR_W + 2, 1)},
		{"p": Vector2(x - 1, y + BAR_H), "s": Vector2(BAR_W + 2, 1)},
		{"p": Vector2(x - 1, y - 1), "s": Vector2(1, BAR_H + 2)},
		{"p": Vector2(x + BAR_W, y - 1), "s": Vector2(1, BAR_H + 2)},
	]:
		var fr := ColorRect.new()
		fr.position = edge.p
		fr.size = edge.s
		fr.color = frame_col
		add_child(fr)
	var fill := ColorRect.new()
	fill.position = Vector2(x, y)
	fill.size = Vector2(0, BAR_H)
	fill.color = fill_color
	add_child(fill)
	var label := _make_label(x + 8, y - 1, 16, C_TEXT)
	label.size = Vector2(BAR_W - 16, BAR_H + 4)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	return {"fill": fill, "label": label}


func _build_left_panel() -> void:
	var y := MARGIN + 8.0
	var hp := _make_bar(y, C_HP)
	_hp_fill = hp.fill
	_hp_label = hp.label
	y += BAR_H + 10.0

	var en := _make_bar(y, C_ENERGY)
	_energy_fill = en.fill
	_energy_label = en.label
	y += BAR_H + 14.0

	_ammo_label = _make_label(MARGIN, y, 22, C_TEXT)
	y += 32.0
	_duang_label = _make_label(MARGIN, y, 18, C_GOLD)
	y += 26.0
	_laser_label = _make_label(MARGIN, y, 18, C_DIM)
	_laser_label.text = "LASER  charging"


func _build_right_panel() -> void:
	var x := 1920.0 - MARGIN - 300.0
	# Persistent level name (top-right) so the player always knows which level
	# they are on — the big level-intro banner only flashes for a few seconds.
	_level_label = _make_label(x, MARGIN + 6.0, 24, C_GOLD,
		HORIZONTAL_ALIGNMENT_RIGHT)
	_level_label.size.x = 300.0
	_level_label.add_theme_font_override("font", _wave_font)
	_level_label.text = "LEVEL"
	_wave_label = _make_label(x, MARGIN + 40.0, 24, C_TEXT,
		HORIZONTAL_ALIGNMENT_RIGHT)
	_wave_label.size.x = 300.0
	_enemies_label = _make_label(x, MARGIN + 72.0, 22, C_DEAD,
		HORIZONTAL_ALIGNMENT_RIGHT)
	_enemies_label.size.x = 300.0
	_kills_label = _make_label(x, MARGIN + 102.0, 20, C_TEXT,
		HORIZONTAL_ALIGNMENT_RIGHT)
	_kills_label.size.x = 300.0
	_combo_label = _make_label(x, MARGIN + 130.0, 22, C_GOLD,
		HORIZONTAL_ALIGNMENT_RIGHT)
	_combo_label.size.x = 300.0
	_combo_label.modulate.a = 0.0


func _build_banner() -> void:
	# Transient combat banner (small, top-center). ASCII-only, default theme font.
	_banner = Label.new()
	_banner.position = Vector2(0, 130.0)
	_banner.size = Vector2(1920, 48)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override("font_size", 26)
	_banner.add_theme_color_override("font_color", C_GOLD)
	_banner.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_banner.add_theme_constant_override("outline_size", 5)
	add_child(_banner)

	# Wave-transition preview: dark band + huge title + hint + accent rule. Built
	# once, hidden (alpha 0) until show_wave_banner(). CJK + emoji-capable font so
	# the Chinese warning copy and warning emoji render on target Windows PCs.
	# (_wave_font is built once in _ensure_wave_font(), before the panels.)

	const BAND_POS := Vector2(300, 360)
	const BAND_SIZE := Vector2(1320, 230)
	_wave_band = Panel.new()
	_wave_band.position = BAND_POS
	_wave_band.size = BAND_SIZE
	_wave_band.pivot_offset = BAND_SIZE * 0.5
	_wave_band.modulate.a = 0.0
	add_child(_wave_band)

	_wave_title = _make_wave_label(Vector2(BAND_POS.x, 392), Vector2(1320, 120), 76, C_GOLD)
	_wave_hint = _make_wave_label(Vector2(BAND_POS.x, 522), Vector2(1320, 60), 38, C_TEXT)

	# Accent rule sweeping out from center under the title.
	_wave_rule = ColorRect.new()
	_wave_rule.position = Vector2(680, 508)
	_wave_rule.size = Vector2(560, 4)
	_wave_rule.pivot_offset = Vector2(280, 2)
	_wave_rule.color = C_GOLD
	_wave_rule.modulate.a = 0.0
	add_child(_wave_rule)


## Centered wave-preview label (CJK font, strong outline, starts hidden).
func _make_wave_label(pos: Vector2, size: Vector2, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = size
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", _wave_font)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.add_theme_constant_override("outline_size", 8)
	l.modulate.a = 0.0
	add_child(l)
	return l


## Rounded dark band with an accent border for the wave-preview card. The fill is
## semi-transparent so tanks/turret fire stay visible behind it; the strong text
## outlines carry readability. (Tuned by playtest: 0.92 was a solid wall.)
func _wave_style(accent: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.035, 0.07, 0.60)
	sb.border_color = accent
	sb.set_border_width_all(4)
	sb.set_corner_radius_all(16)
	return sb


func _build_overlay() -> void:
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.62)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(dim)

	_result_title = Label.new()
	_result_title.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_title.offset_top = -60.0
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_result_title.add_theme_font_size_override("font_size", 96)
	_result_title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_result_title.add_theme_constant_override("outline_size", 10)
	_overlay.add_child(_result_title)

	_result_hint = Label.new()
	_result_hint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_hint.offset_top = 60.0
	_result_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_result_hint.add_theme_font_size_override("font_size", 28)
	_result_hint.add_theme_color_override("font_color", C_TEXT)
	_result_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_result_hint.add_theme_constant_override("outline_size", 5)
	_overlay.add_child(_result_hint)

	_overlay.visible = false
