class_name DevUi
extends RefCounted

## Shared chrome for the debug tuning panels (F1 feel / F2 audio / F3 bench):
## the CJK font, the colour palette, and one knob-row factory so every panel
## renders knobs identically from the same range metadata (TuningKnob).
##
## Keeping this in one place is what lets F3 drop its hand-written sliders with
## duplicated min/max/step and reuse F1's clamping-aware rows instead.

const CJK_FONTS := [
	"Microsoft YaHei", "SimHei", "DengXian",
	"Noto Sans CJK SC", "Noto Sans SC",
]

const TITLE_COLOR := Color(0.78, 0.88, 1.0)
const LABEL_COLOR := Color(0.86, 0.88, 0.92)
## The English field name under the Chinese label: present, not competing.
const NAME_COLOR := Color(0.55, 0.62, 0.7)
const ERROR_COLOR := Color(1.0, 0.45, 0.4)
const DIRTY_COLOR := Color(1.0, 0.82, 0.29)
const SESSION_COLOR := Color(0.89, 0.64, 0.36)

const FIELD_FONT_SIZE := 13
const LABEL_COLUMN_WIDTH := 250.0


static func cjk_font() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(CJK_FONTS)
	font.antialiasing = TextServer.FONT_ANTIALIASING_LCD
	font.hinting = TextServer.HINTING_LIGHT
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return font


## One panel row for [param knob]: two-line label, type-appropriate control,
## value readout and a per-row undo button.
##
## Returns {row, control, value_label, reset} — the caller keeps this to refresh
## the readout / dirty state without rebuilding the row.
##
## [param on_edit] receives the new value; [param on_reset] takes none.
static func make_knob_row(knob: Dictionary, font: Font, on_edit: Callable,
		on_reset: Callable) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var names := VBoxContainer.new()
	names.custom_minimum_size = Vector2(LABEL_COLUMN_WIDTH, 0)
	names.add_theme_constant_override("separation", 0)
	names.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(names)

	var label := Label.new()
	label.text = String(knob.get("label", knob.name))
	label.tooltip_text = "%s  ·  %s" % [label.text, String(knob.name)]
	label.add_theme_font_override("font", font)
	label.add_theme_color_override("font_color", LABEL_COLOR)
	label.add_theme_font_size_override("font_size", FIELD_FONT_SIZE)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	names.add_child(label)

	if label.text != String(knob.name):
		var english := Label.new()
		english.text = String(knob.name)
		english.add_theme_color_override("font_color", NAME_COLOR)
		english.add_theme_font_size_override("font_size", FIELD_FONT_SIZE - 3)
		english.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		names.add_child(english)

	var control := make_control(knob, on_edit)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)

	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(64, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.text = TuningKnob.format(knob.value)
	row.add_child(value_label)

	var reset := Button.new()
	reset.text = "↺"
	reset.flat = true
	reset.tooltip_text = "恢复默认值 %s" % TuningKnob.format(knob.default)
	reset.focus_mode = Control.FOCUS_NONE
	reset.add_theme_font_override("font", font)
	reset.add_theme_font_size_override("font_size", FIELD_FONT_SIZE)
	reset.add_theme_color_override("font_color", NAME_COLOR)
	reset.disabled = not on_reset.is_valid()
	if on_reset.is_valid():
		reset.pressed.connect(on_reset)
	row.add_child(reset)

	return {"row": row, "control": control, "value_label": value_label,
		"reset": reset}


## Input control for a knob: colour picker, checkbox, spin box (int) or slider.
static func make_control(knob: Dictionary, on_edit: Callable) -> Control:
	var field_type := int(knob.type)
	if field_type == TYPE_COLOR:
		var picker := ColorPickerButton.new()
		picker.color = knob.value
		picker.edit_alpha = true
		picker.custom_minimum_size = Vector2(0, 26)
		if on_edit.is_valid():
			picker.color_changed.connect(func(v: Color) -> void: on_edit.call(v))
		return picker
	if field_type == TYPE_BOOL:
		var check := CheckBox.new()
		check.button_pressed = bool(knob.value)
		if on_edit.is_valid():
			check.toggled.connect(func(v: bool) -> void: on_edit.call(v))
		return check
	if field_type == TYPE_INT:
		var spin := SpinBox.new()
		if bool(knob.has_range):
			spin.min_value = float(knob.min)
			spin.max_value = float(knob.max)
			spin.step = maxf(float(knob.step), 1.0)
		spin.value = float(knob.value)
		spin.allow_greater = false
		spin.allow_lesser = false
		if on_edit.is_valid():
			spin.value_changed.connect(func(v: float) -> void: on_edit.call(int(v)))
		return spin
	var slider := HSlider.new()
	if bool(knob.has_range):
		slider.min_value = float(knob.min)
		slider.max_value = float(knob.max)
		slider.step = maxf(float(knob.step), 0.001)
	else:
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.01
	slider.value = float(knob.value)
	slider.custom_minimum_size = Vector2(0, 22)
	if on_edit.is_valid():
		slider.value_changed.connect(func(v: float) -> void: on_edit.call(v))
	return slider


## Push [param value] back into [param control] without firing its signal
## (used by reset / restore / page rebuild).
static func sync_control(control: Control, value: Variant) -> void:
	if control is HSlider:
		(control as HSlider).set_value_no_signal(float(value))
	elif control is SpinBox:
		(control as SpinBox).set_value_no_signal(float(value))
	elif control is ColorPickerButton:
		(control as ColorPickerButton).color = value
	elif control is CheckBox:
		(control as CheckBox).set_pressed_no_signal(bool(value))


## Tint a row's readout when it differs from the saved baseline.
static func set_row_dirty(value_label: Label, dirty: bool) -> void:
	if value_label == null:
		return
	value_label.add_theme_color_override("font_color",
		DIRTY_COLOR if dirty else LABEL_COLOR)
