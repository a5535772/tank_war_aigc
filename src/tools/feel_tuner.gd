extends CanvasLayer

## F1 live tuning panel for `FeelConfig` (FEEL-04 / ADR-0022).
##
## Debug-builds-only developer tool. It auto-generates one row per editable
## field of the live `feel` config, grouped by ADR-0022's
## `{tier}_{channel}_{property}` prefix. Edits mutate the cached resource in
## place, so the very next shot / hit already uses the new value — there is no
## apply button. Values persist to `res://config/feel.tres` on Save.
##
## The main-gun magazine knobs (`FeelTunerModel.GUN_FIELDS`) ride along as one
## extra group bound to the live `main_gun` config and save to main_gun.tres.
##
## Because fields are discovered from `@export_range` metadata, a new channel
## knob appears in the panel with zero changes here.
##
## F1 toggles the panel. It stays responsive during a hit-stop
## (PROCESS_MODE_ALWAYS) so you can tune the very effect that just froze time.

const PANEL_WIDTH := 560.0

const FIELD_FONT_SIZE := 13

const GROUP_TITLE_COLOR := Color(0.78, 0.88, 1.0)
const FIELD_LABEL_COLOR := Color(0.86, 0.88, 0.92)
## The English field name under the Chinese label: present, but not competing.
const FIELD_NAME_COLOR := Color(0.55, 0.62, 0.7)
const ERROR_COLOR := Color(1.0, 0.45, 0.4)

## CJK-capable system font for the group titles (the default theme font has no
## CJK glyphs). Same list as HUD._ensure_wave_font.
const CJK_FONTS := [
	"Microsoft YaHei", "SimHei", "DengXian",
	"Noto Sans CJK SC", "Noto Sans SC",
]

var _model := FeelTunerModel.new()
var _config: FeelConfig = null
var _snapshot: Dictionary = {}
## Main-gun magazine knobs share the panel; null when the config is missing.
var _gun_config: MainGunConfig = null
var _gun_snapshot: Dictionary = {}

var _panel: PanelContainer = null
var _rows: Array[Dictionary] = []
var _status: Label = null
var _error_label: Label = null
var _font: SystemFont = null


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_config = ConfigCatalog.get_typed(&"feel", FeelConfig) as FeelConfig
	if _config == null:
		push_warning("FeelTuner: 'feel' config missing; panel disabled")
		queue_free()
		return
	_gun_config = ConfigCatalog.get_typed(&"main_gun", MainGunConfig) as MainGunConfig
	_font = _make_cjk_font()
	_build_ui()
	_take_snapshots()
	set_visible(false)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_F1:
		toggle()
		get_viewport().set_input_as_handled()


## Show/hide the panel. Public so tests and other dev tools can drive it.
func toggle() -> void:
	set_visible(not visible)
	if visible:
		_refresh_rows()


# ---------------------------------------------------------------------------
# UI construction

func _build_ui() -> void:
	_panel = PanelContainer.new()
	_panel.name = "FeelTunerPanel"
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_top = 0.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -PANEL_WIDTH
	_panel.offset_right = 0.0
	_panel.offset_top = 0.0
	_panel.offset_bottom = 0.0
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	_panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)

	column.add_child(_make_header())
	column.add_child(HSeparator.new())
	column.add_child(_make_scroll())
	column.add_child(HSeparator.new())
	column.add_child(_make_footer())


func _make_header() -> Control:
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "FEEL TUNER  ·  F1 关闭"
	title.add_theme_font_override("font", _font)
	title.add_theme_color_override("font_color", GROUP_TITLE_COLOR)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var reload := Button.new()
	reload.text = "还原"
	reload.tooltip_text = "丢弃面板打开后的改动"
	reload.pressed.connect(_on_reset_pressed)
	header.add_child(reload)

	var save := Button.new()
	save.text = "保存"
	save.tooltip_text = "写回 res://config/feel.tres 与 main_gun.tres"
	save.pressed.connect(_on_save_pressed)
	header.add_child(save)
	return header


func _make_scroll() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var list := VBoxContainer.new()
	list.name = "FieldList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)

	if _gun_config != null:
		var gun := _model.gun_group(_gun_config)
		list.add_child(_make_group_title(String(gun.label)))
		for field in gun.fields:
			list.add_child(_make_row(field, _gun_config))

	var groups := _model.grouped(_model.build_fields(_config))
	for group in groups:
		list.add_child(_make_group_title(String(group.label)))
		for field in group.fields:
			list.add_child(_make_row(field, _config))
	return scroll


func _make_group_title(text: String) -> Control:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", _font)
	label.add_theme_color_override("font_color", GROUP_TITLE_COLOR)
	label.add_theme_font_size_override("font_size", 15)
	var spacer := MarginContainer.new()
	spacer.add_theme_constant_override("margin_top", 10)
	spacer.add_child(label)
	return spacer


func _make_row(field: Dictionary, config: BaseConfig) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	# Two lines per knob: the Chinese short name is what you read while playing,
	# the English field name underneath is what you write in the config / notes.
	# Stacking them keeps the label column narrow instead of pushing the slider
	# off a 560px panel.
	var names := VBoxContainer.new()
	names.custom_minimum_size = Vector2(250, 0)
	names.add_theme_constant_override("separation", 0)
	names.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(names)

	var label := Label.new()
	label.text = String(field.get("label", field.name))
	label.tooltip_text = "%s  ·  %s" % [label.text, String(field.name)]
	label.add_theme_font_override("font", _font)
	label.add_theme_color_override("font_color", FIELD_LABEL_COLOR)
	label.add_theme_font_size_override("font_size", FIELD_FONT_SIZE)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	names.add_child(label)

	if label.text != String(field.name):
		var english := Label.new()
		english.text = String(field.name)
		english.add_theme_color_override("font_color", FIELD_NAME_COLOR)
		english.add_theme_font_size_override("font_size", FIELD_FONT_SIZE - 3)
		english.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		names.add_child(english)

	var control := _make_control(field, config)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)

	var value_label := Label.new()
	value_label.custom_minimum_size = Vector2(64, 0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.text = _format_value(field.value)
	row.add_child(value_label)

	_rows.append({
		"field": field,
		"name": String(field.name),
		"config": config,
		"control": control,
		"value_label": value_label,
	})
	return row


func _make_control(field: Dictionary, config: BaseConfig) -> Control:
	var field_name := String(field.name)
	match int(field.type):
		TYPE_COLOR:
			var picker := ColorPickerButton.new()
			picker.color = field.value
			picker.edit_alpha = true
			picker.custom_minimum_size = Vector2(0, 26)
			picker.color_changed.connect(_on_edited.bind(config, field_name))
			return picker
		TYPE_BOOL:
			var check := CheckBox.new()
			check.button_pressed = bool(field.value)
			check.toggled.connect(_on_edited.bind(config, field_name))
			return check
		TYPE_INT:
			var spin := SpinBox.new()
			if bool(field.has_range):
				spin.min_value = float(field.min)
				spin.max_value = float(field.max)
				spin.step = maxf(float(field.step), 1.0)
			spin.value = float(field.value)
			spin.allow_greater = false
			spin.allow_lesser = false
			spin.value_changed.connect(_on_edited.bind(config, field_name))
			return spin
		_:
			var slider := HSlider.new()
			if bool(field.has_range):
				slider.min_value = float(field.min)
				slider.max_value = float(field.max)
				slider.step = maxf(float(field.step), 0.001)
			else:
				slider.min_value = 0.0
				slider.max_value = 1.0
				slider.step = 0.01
			slider.value = float(field.value)
			slider.custom_minimum_size = Vector2(0, 22)
			slider.value_changed.connect(_on_edited.bind(config, field_name))
			return slider


func _make_footer() -> Control:
	var footer := VBoxContainer.new()
	_status = Label.new()
	_status.text = "改动即时生效"
	_status.add_theme_font_override("font", _font)
	footer.add_child(_status)

	_error_label = Label.new()
	_error_label.add_theme_color_override("font_color", ERROR_COLOR)
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(_error_label)
	return footer


# ---------------------------------------------------------------------------
# Value plumbing

func _on_edited(value: Variant, config: BaseConfig, field_name: String) -> void:
	_model.apply(config, field_name, value)
	_refresh_value_label(config, field_name)


func _take_snapshots() -> void:
	_snapshot = _model.snapshot(_config)
	if _gun_config != null:
		_gun_snapshot = _model.snapshot(_gun_config)


func _on_reset_pressed() -> void:
	_model.restore(_config, _snapshot)
	if _gun_config != null:
		_model.restore(_gun_config, _gun_snapshot)
	_refresh_rows()
	if _status != null:
		_status.text = "已还原到本次打开时的值"


func _on_save_pressed() -> void:
	var err := _model.save(_config)
	var saved: Array[String] = [FeelTunerModel.SAVE_PATH]
	if err == OK and _gun_config != null:
		err = _model.save(_gun_config, FeelTunerModel.GUN_SAVE_PATH)
		saved.append(FeelTunerModel.GUN_SAVE_PATH)
	if _status == null:
		return
	if err == OK:
		_status.text = "已写回 %s" % "、".join(saved)
		_take_snapshots()
	else:
		_status.text = "保存失败：error %d" % err


func _refresh_rows() -> void:
	for row in _rows:
		_refresh_value_label(row.config, String(row.name))
		_sync_control(row)


## Push the config's current value back into the row's widget (used by Reset).
func _sync_control(row: Dictionary) -> void:
	var control: Control = row.control
	var value: Variant = (row.config as BaseConfig).get(String(row.name))
	if control is HSlider:
		(control as HSlider).set_value_no_signal(float(value))
	elif control is SpinBox:
		(control as SpinBox).set_value_no_signal(float(value))
	elif control is ColorPickerButton:
		(control as ColorPickerButton).color = value
	elif control is CheckBox:
		(control as CheckBox).set_pressed_no_signal(bool(value))


func _refresh_value_label(config: BaseConfig, field_name: String) -> void:
	for row in _rows:
		if row.config == config and String(row.name) == field_name:
			(row.value_label as Label).text = _format_value(config.get(field_name))
			break
	_update_errors()


func _update_errors() -> void:
	if _error_label == null:
		return
	var errors := _model.errors(_config)
	if _gun_config != null:
		errors.append_array(_model.errors(_gun_config))
	_error_label.text = "" if errors.is_empty() else "校验：" + "；".join(errors)


func _format_value(value: Variant) -> String:
	if value is Color:
		return (value as Color).to_html(false)
	if typeof(value) == TYPE_INT:
		return str(int(value))
	if typeof(value) == TYPE_FLOAT:
		return "%.3f" % float(value)
	return str(value)


func _make_cjk_font() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(CJK_FONTS)
	font.antialiasing = TextServer.FONT_ANTIALIASING_LCD
	font.hinting = TextServer.HINTING_LIGHT
	return font
