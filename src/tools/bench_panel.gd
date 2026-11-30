extends CanvasLayer

## F3 developer test-bench panel (BENCH-01).
##
## A thin view over the bench's [DummyTarget]: toggles immortal / normal mode,
## refills the dummy and shows live readouts (health, hit count, total damage).
## The dummy is looked up each frame via the "bench_dummy" group, so a respawned
## dummy is picked up automatically (counters reset and the damage_taken hook is
## re-attached). Debug builds with a real window only; headless and exported
## release builds never spawn it (see Arena._spawn_bench_panel).
##
## The 烧水参数 sliders are the `boiling` [TuningScope]: session-only scratch
## values for the FEEL-SPIKE-01 pitch model. They never touch a file — saving is
## F1's job, and F1 actively scrubs these fields back to defaults so nothing
## dragged here can leak into config/feel.tres.
##
## F3 toggles the panel. It stays responsive during a hit-stop
## (PROCESS_MODE_ALWAYS), the same guarantee the F1 / F2 panels make.

const PANEL_WIDTH := 320.0
const EMPTY_TEXT := "—"

var _font: SystemFont = null
var _mode_button: Button = null
var _health_label: Label = null
var _hits_label: Label = null
var _damage_label: Label = null
var _pitch_model_button: Button = null
var _heat_label: Label = null
var _pitch_label: Label = null
var _star_level_label: Label = null
var _star_values_label: Label = null

## Boiling scratch knobs. Rows keyed by field name for in-place readout updates.
var _boiling: TuningScope = null
var _boiling_rows: Dictionary = {}

# Keyed by instance id (never a Node reference) so a freed dummy is never touched.
var _tracked_id: int = 0
var _hits: int = 0
var _total_damage: int = 0


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = DevUi.cjk_font()
	var config := ConfigCatalog.get_typed(&"feel", FeelConfig) as FeelConfig
	if config == null:
		push_warning("BenchPanel: 'feel' config missing; using script defaults")
		config = FeelConfig.new()
	_boiling = TuningScopes.boiling(config)
	_build_ui()
	set_visible(false)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_F3:
		toggle()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	var dummy := _find_dummy()
	_track(dummy)
	_refresh(dummy)


## Show/hide the panel. Public so tests and other dev tools can drive it.
func toggle() -> void:
	set_visible(not visible)


# ---------------------------------------------------------------------------
# UI construction

func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.name = "BenchPanel"
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = -PANEL_WIDTH
	panel.offset_right = 0.0
	panel.offset_top = 300.0
	panel.offset_bottom = 700.0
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

	_mode_button = Button.new()
	_mode_button.add_theme_font_override("font", _font)
	_mode_button.pressed.connect(_on_mode_pressed)
	column.add_child(_mode_button)

	_health_label = _make_readout()
	column.add_child(_health_label)
	_hits_label = _make_readout()
	column.add_child(_hits_label)
	_damage_label = _make_readout()
	column.add_child(_damage_label)

	# FEEL-08: star-level preview. Lets the playtest judge Lv0-Lv3 muzzle
	# feel without collecting pickups; debug builds only (this whole panel is).
	column.add_child(HSeparator.new())
	column.add_child(_make_section_title("星级预览（FEEL-08）"))
	var star_row := HBoxContainer.new()
	for level in range(0, 4):
		var star_button := Button.new()
		star_button.text = "Lv%d" % level
		star_button.add_theme_font_override("font", _font)
		star_button.pressed.connect(_on_star_pressed.bind(level))
		star_row.add_child(star_button)
	column.add_child(star_row)
	_star_level_label = _make_readout()
	column.add_child(_star_level_label)
	# The recommended ladder, rendered from Feel so it matches the tuning table.
	_star_values_label = _make_readout()
	_star_values_label.add_theme_font_size_override("font_size", 12)
	column.add_child(_star_values_label)

	# Boiling-pitch A/B (FEEL-SPIKE-01). Readouts use the read-only Feel API so
	# an open panel never heats the pool itself.
	column.add_child(HSeparator.new())
	_pitch_model_button = Button.new()
	_pitch_model_button.add_theme_font_override("font", _font)
	_pitch_model_button.pressed.connect(_on_pitch_model_pressed)
	column.add_child(_pitch_model_button)
	_heat_label = _make_readout()
	column.add_child(_heat_label)
	_pitch_label = _make_readout()
	column.add_child(_pitch_label)

	column.add_child(HSeparator.new())
	_add_boiling_section(column)


## Boiling scratch knobs, one shared row per knob (ranges come from the config's
## @export_range, so this panel can no longer drift from FeelConfig).
func _add_boiling_section(column: VBoxContainer) -> void:
	column.add_child(_make_section_title("烧水参数（本次运行，不存盘）"))
	for knob in _boiling.knobs():
		var field_name := String(knob.name)
		# Startup default: only read when Feel boots, so a mid-session toggle
		# would silently do nothing. Fixed in FeelConfig instead.
		if field_name == "sfx_boiling_default":
			continue
		var built := DevUi.make_knob_row(knob, _font,
			func(value: Variant) -> void: _on_boiling_edited(field_name, value),
			func() -> void: _on_boiling_reset(field_name))
		column.add_child(built.row)
		_boiling_rows[field_name] = built


func _make_header() -> Control:
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "BENCH  ·  F3 关闭"
	title.add_theme_font_override("font", _font)
	title.add_theme_color_override("font_color", DevUi.TITLE_COLOR)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var reset := Button.new()
	reset.text = "重置"
	reset.tooltip_text = "木桩回满血并清零命中 / 伤害计数"
	reset.add_theme_font_override("font", _font)
	reset.pressed.connect(_on_reset_pressed)
	header.add_child(reset)
	return header


func _make_section_title(text: String) -> Label:
	var title := Label.new()
	title.text = text
	title.add_theme_font_override("font", _font)
	title.add_theme_color_override("font_color", DevUi.TITLE_COLOR)
	return title


func _make_readout() -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", _font)
	label.add_theme_color_override("font_color", DevUi.LABEL_COLOR)
	label.add_theme_font_size_override("font_size", 14)
	return label


# ---------------------------------------------------------------------------
# Dummy tracking / value plumbing

func _find_dummy() -> DummyTarget:
	var node := get_tree().get_first_node_in_group("bench_dummy")
	if node == null or node.is_queued_for_deletion():
		return null
	return node as DummyTarget


## Re-attach the hit counter whenever a different (respawned) dummy appears.
func _track(dummy: DummyTarget) -> void:
	var id := dummy.get_instance_id() if dummy != null else 0
	if id == _tracked_id:
		return
	_tracked_id = id
	_reset_counters()
	if dummy != null and dummy.get_damageable() != null:
		dummy.get_damageable().damage_taken.connect(_on_dummy_damage_taken)


func _refresh(dummy: DummyTarget) -> void:
	_refresh_pitch()
	_star_level_label.text = "当前星级 Lv%d" % PowerupDirector.get_star_level()
	_star_values_label.text = _star_ladder_text()
	var dmg: DamageableComponent2D = dummy.get_damageable() if dummy != null else null
	if dmg == null:
		_mode_button.text = "模式：%s" % EMPTY_TEXT
		_mode_button.disabled = true
		_health_label.text = "血量 %s" % EMPTY_TEXT
		_hits_label.text = "命中 %s" % EMPTY_TEXT
		_damage_label.text = "累计伤害 %s" % EMPTY_TEXT
		return
	_mode_button.disabled = false
	_mode_button.text = "模式：无敌" if dmg.immortal else "模式：普通"
	_health_label.text = "血量 %d/%d" % [dmg.current_health, dmg.max_health]
	_hits_label.text = "命中 %d" % _hits
	_damage_label.text = "累计伤害 %d" % _total_damage


## FEEL-08 recommended ladder, rendered from Feel.fire_values_at so the panel
## always shows what the current gains actually produce at each star level.
func _star_ladder_text() -> String:
	var lines := PackedStringArray()
	for level in range(0, 4):
		var v := Feel.fire_values_at(level)
		lines.append("Lv%d 粒%d 后%.1f 震%.1f 弱%.2f/强%.2f" % [
			level, int(v.particles), float(v.recoil), float(v.shake),
			float(v.rumble_weak), float(v.rumble_strong)])
	return "\n".join(lines)


func _refresh_pitch() -> void:
	_pitch_model_button.text = "音高模型：烧水" if Feel.is_boiling_enabled() else "音高模型：随机"
	_heat_label.text = "热度 %d%%" % int(round(Feel.get_hit_heat() * 100.0))
	_pitch_label.text = "音高 %.2f" % Feel.peek_pitch()


func _reset_counters() -> void:
	_hits = 0
	_total_damage = 0


func _on_dummy_damage_taken(_entity_id: int, event: DamageEvent) -> void:
	# Grazing / blocked contacts report final_damage 0 and are not hits.
	if event.final_damage <= 0:
		return
	_hits += 1
	_total_damage += event.final_damage


func _on_mode_pressed() -> void:
	var dummy := _find_dummy()
	if dummy == null:
		return
	dummy.set_immortal(not dummy.get_damageable().immortal)
	_reset_counters()


## Debug-only: reuses PowerupDirector's public test seam so the panel can show
## Lv0-Lv3 without a real pickup run. Never called from production code.
func _on_star_pressed(level: int) -> void:
	PowerupDirector.test_set_star_level(level)
	_reset_counters()


func _on_pitch_model_pressed() -> void:
	Feel.set_boiling_enabled(not Feel.is_boiling_enabled())
	Feel.reset_hit_heat()


func _on_boiling_edited(field_name: String, value: Variant) -> void:
	_boiling.apply(field_name, value)
	_refresh_boiling_row(field_name)


func _on_boiling_reset(field_name: String) -> void:
	_boiling.reset_one(field_name)
	var entry: Dictionary = _boiling_rows.get(field_name, {})
	if not entry.is_empty():
		DevUi.sync_control(entry.control, _boiling.config.get(field_name))
	_refresh_boiling_row(field_name)


func _refresh_boiling_row(field_name: String) -> void:
	var entry: Dictionary = _boiling_rows.get(field_name, {})
	if entry.is_empty():
		return
	(entry.value_label as Label).text = TuningKnob.format(_boiling.config.get(field_name))


func _on_reset_pressed() -> void:
	var dummy := _find_dummy()
	if dummy != null:
		dummy.refill()
	_reset_counters()
