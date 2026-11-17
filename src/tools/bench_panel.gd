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
## F3 toggles the panel. It stays responsive during a hit-stop
## (PROCESS_MODE_ALWAYS), the same guarantee the F1 / F2 panels make.

const PANEL_WIDTH := 320.0

const TITLE_COLOR := Color(0.78, 0.88, 1.0)
const LABEL_COLOR := Color(0.86, 0.88, 0.92)
const EMPTY_TEXT := "—"

## CJK-capable system font; same list as FeelTuner / HUD / AudioTuner.
const CJK_FONTS := [
	"Microsoft YaHei", "SimHei", "DengXian",
	"Noto Sans CJK SC", "Noto Sans SC",
]

var _font: SystemFont = null
var _mode_button: Button = null
var _health_label: Label = null
var _hits_label: Label = null
var _damage_label: Label = null
var _pitch_model_button: Button = null
var _heat_label: Label = null
var _pitch_label: Label = null

# Keyed by instance id (never a Node reference) so a freed dummy is never touched.
var _tracked_id: int = 0
var _hits: int = 0
var _total_damage: int = 0


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_font = _make_cjk_font()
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

func _make_cjk_font() -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray(CJK_FONTS)
	font.antialiasing = TextServer.FONT_ANTIALIASING_LCD
	font.hinting = TextServer.HINTING_LIGHT
	font.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
	return font


func _build_ui() -> void:
	var panel := PanelContainer.new()
	panel.name = "BenchPanel"
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.offset_left = -PANEL_WIDTH
	panel.offset_right = 0.0
	panel.offset_top = 320.0
	panel.offset_bottom = 520.0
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


func _make_header() -> Control:
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "BENCH  ·  F3 关闭"
	title.add_theme_font_override("font", _font)
	title.add_theme_color_override("font_color", TITLE_COLOR)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var reset := Button.new()
	reset.text = "重置"
	reset.tooltip_text = "木桩回满血并清零命中 / 伤害计数"
	reset.add_theme_font_override("font", _font)
	reset.pressed.connect(_on_reset_pressed)
	header.add_child(reset)
	return header


func _make_readout() -> Label:
	var label := Label.new()
	label.add_theme_font_override("font", _font)
	label.add_theme_color_override("font_color", LABEL_COLOR)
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


func _on_pitch_model_pressed() -> void:
	Feel.set_boiling_enabled(not Feel.is_boiling_enabled())
	Feel.reset_hit_heat()


func _on_reset_pressed() -> void:
	var dummy := _find_dummy()
	if dummy != null:
		dummy.refill()
	_reset_counters()
