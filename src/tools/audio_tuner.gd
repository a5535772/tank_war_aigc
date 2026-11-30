extends CanvasLayer

## F2 developer audio panel.
##
## A thin view over the `AudioRack` autoload: one volume slider and one mute
## checkbox per runtime bus (Music / SFX). It holds no state of its own — every
## widget writes straight through to AudioRack and re-reads from it on open, so
## the future in-game settings menu can reuse the same API with a different
## skin. Debug builds with a real window only; headless and exported release
## builds never spawn it (see Arena._spawn_audio_tuner).
##
## F2 toggles the panel. It stays responsive during a hit-stop
## (PROCESS_MODE_ALWAYS), the same guarantee the F1 feel panel makes.

const PANEL_WIDTH := 440.0

const C_TRACK := Color(0.06, 0.07, 0.10, 0.92)
const TITLE_COLOR := Color(0.78, 0.88, 1.0)
const LABEL_COLOR := Color(0.86, 0.88, 0.92)
const NAME_COLOR := Color(0.55, 0.62, 0.7)

## CJK-capable system font; same list as FeelTuner / HUD.
const CJK_FONTS := [
	"Microsoft YaHei", "SimHei", "DengXian",
	"Noto Sans CJK SC", "Noto Sans SC",
]

var _font: SystemFont = null
var _bgm_slider: HSlider = null
var _sfx_slider: HSlider = null
var _bgm_value: Label = null
var _sfx_value: Label = null
var _bgm_mute: CheckBox = null
var _sfx_mute: CheckBox = null


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = _make_cjk_font()
	_build_ui()
	set_visible(false)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_F2:
		toggle()
		get_viewport().set_input_as_handled()


## Show/hide the panel. Public so tests and other dev tools can drive it.
func toggle() -> void:
	set_visible(not visible)
	if visible:
		_sync_from_rack()


# ---------------------------------------------------------------------------
# UI construction

func _make_cjk_font() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(CJK_FONTS)
	font.antialiasing = TextServer.FONT_ANTIALIASING_LCD
	font.hinting = TextServer.HINTING_LIGHT
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return font


func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.name = "AudioTunerPanel"
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = -PANEL_WIDTH
	panel.offset_right = 0.0
	panel.offset_top = 40.0
	panel.offset_bottom = 300.0
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)

	var margin := MarginContainer.new()
	for side: StringName in [&"margin_left", &"margin_right", &"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 10)
	panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	column.add_child(_make_header())
	column.add_child(HSeparator.new())
	column.add_child(_make_bus_row(
		"背景音乐", "Music", true))
	column.add_child(_make_bus_row(
		"音效", "SFX", false))


func _make_header() -> Control:
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "AUDIO TUNER  ·  F2 关闭"
	title.add_theme_font_override("font", _font)
	title.add_theme_color_override("font_color", TITLE_COLOR)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var reset := Button.new()
	reset.text = "还原"
	reset.tooltip_text = "恢复默认音量（BGM 50% / 音效 100%）并取消静音"
	reset.pressed.connect(_on_reset_pressed)
	header.add_child(reset)
	return header


## One bus row: two-line label (Chinese name + English bus), 0-100 slider,
## percentage readout, mute checkbox. [is_bgm] selects which AudioRack state
## the row reads and writes.
func _make_bus_row(cn_name: String, bus_name: String, is_bgm: bool) -> Control:
	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 2)

	var names := HBoxContainer.new()
	var label := Label.new()
	label.text = cn_name
	label.add_theme_font_override("font", _font)
	label.add_theme_color_override("font_color", LABEL_COLOR)
	label.add_theme_font_size_override("font_size", 14)
	names.add_child(label)
	var english := Label.new()
	english.text = bus_name
	english.add_theme_color_override("font_color", NAME_COLOR)
	english.add_theme_font_size_override("font_size", 11)
	names.add_child(english)
	row.add_child(names)

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 8)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.custom_minimum_size = Vector2(240, 22)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_child(slider)

	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(48, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	controls.add_child(value_label)

	var mute := CheckBox.new()
	mute.text = "静音"
	mute.add_theme_font_override("font", _font)
	mute.add_theme_font_size_override("font_size", 13)
	controls.add_child(mute)
	row.add_child(controls)

	if is_bgm:
		_bgm_slider = slider
		_bgm_value = value_label
		_bgm_mute = mute
		slider.value_changed.connect(_on_bgm_volume_changed)
		mute.toggled.connect(AudioRack.set_bgm_muted)
	else:
		_sfx_slider = slider
		_sfx_value = value_label
		_sfx_mute = mute
		slider.value_changed.connect(_on_sfx_volume_changed)
		mute.toggled.connect(AudioRack.set_sfx_muted)
	return row


# ---------------------------------------------------------------------------
# Value plumbing

func _on_bgm_volume_changed(percent: float) -> void:
	AudioRack.set_bgm_volume(percent / 100.0)
	_bgm_value.text = "%d%%" % int(percent)


func _on_sfx_volume_changed(percent: float) -> void:
	AudioRack.set_sfx_volume(percent / 100.0)
	_sfx_value.text = "%d%%" % int(percent)


func _on_reset_pressed() -> void:
	AudioRack.set_bgm_volume(AudioRack.DEFAULT_BGM_VOLUME)
	AudioRack.set_sfx_volume(AudioRack.DEFAULT_SFX_VOLUME)
	AudioRack.set_bgm_muted(false)
	AudioRack.set_sfx_muted(false)
	_sync_from_rack()


## Re-read AudioRack state into every widget without firing value_changed
## (set_value_no_signal / set_pressed_no_signal).
func _sync_from_rack() -> void:
	_bgm_slider.set_value_no_signal(AudioRack.get_bgm_volume() * 100.0)
	_sfx_slider.set_value_no_signal(AudioRack.get_sfx_volume() * 100.0)
	_bgm_value.text = "%d%%" % int(_bgm_slider.value)
	_sfx_value.text = "%d%%" % int(_sfx_slider.value)
	_bgm_mute.set_pressed_no_signal(AudioRack.is_bgm_muted())
	_sfx_mute.set_pressed_no_signal(AudioRack.is_sfx_muted())
