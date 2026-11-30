extends "res://tests/mocks/isolated_gut_test.gd"

## TuningKnob tests (FEEL-04 / ADR-0022).
##
## The knob layer is the single source of truth the panels render: field
## discovery, prefix grouping, range-driven clamping, Chinese labels and
## script defaults. A break here silently mislabels or mis-clamps every panel,
## so these cover the contract rather than the panel chrome.

var _config: FeelConfig


func before_each():
	super()
	_config = FeelConfig.new()


func after_each():
	_config = null
	super()


func _knob(fields: Array[Dictionary], field_name: String) -> Dictionary:
	for field in fields:
		if String(field.name) == field_name:
			return field
	return {}


# --- Discovery -------------------------------------------------------------

func test_excludes_schema_version_and_resource_builtins():
	var names: Array[String] = []
	for field in TuningKnob.build_all(_config):
		names.append(String(field.name))
	assert_false(names.has("version"), "schema version is not a tuning knob")
	assert_false(names.has("script"))
	assert_false(names.has("resource_path"))
	assert_false(names.has("resource_name"))


func test_discovers_the_whole_tuning_surface():
	var fields := TuningKnob.build_all(_config)
	assert_true(fields.size() >= 74, "FeelConfig exposes its tuning surface")
	assert_true(_knob(fields, "fire_recoil_distance").size() > 0)
	assert_true(_knob(fields, "hit_stop_ms").size() > 0)
	assert_true(_knob(fields, "kill_stop_ms").size() > 0)
	assert_true(_knob(fields, "fire_trail_ghosts_lv0").size() > 0)


func test_every_numeric_field_declares_a_range():
	for field in TuningKnob.build_all(_config):
		var field_type: int = int(field.type)
		if field_type != TYPE_INT and field_type != TYPE_FLOAT:
			continue
		assert_true(bool(field.has_range),
			"%s must declare @export_range" % String(field.name))
		assert_true(float(field.max) > float(field.min),
			"%s must declare a non-empty range" % String(field.name))


func test_every_knob_has_a_chinese_label():
	var untranslated: Array[String] = []
	for field in TuningKnob.build_all(_config):
		if String(field.get("label", "")) == String(field.name):
			untranslated.append(String(field.name))
	assert_true(untranslated.is_empty(),
		"missing TuningKnob.LABELS: %s" % ", ".join(untranslated))


func test_colour_fields_have_no_range():
	var muzzle := _knob(TuningKnob.build_all(_config), "fire_muzzle_color")
	assert_false(muzzle.is_empty(), "colour knobs are tunable")
	assert_eq(int(muzzle.type), TYPE_COLOR)
	assert_false(bool(muzzle.has_range))


# --- Grouping --------------------------------------------------------------

func test_group_for_splits_trail_from_fire():
	assert_eq(TuningKnob.group_for("fire_trail_ghosts_lv0"), &"trail")
	assert_eq(TuningKnob.group_for("fire_muzzle_color"), &"fire")
	assert_eq(TuningKnob.group_for("hit_stop_ms"), &"hit")
	assert_eq(TuningKnob.group_for("impact_spark_amount"), &"impact")
	assert_eq(TuningKnob.group_for("global_slow_scale"), &"global")


func test_group_for_unknown_prefix_falls_back_to_token():
	assert_eq(TuningKnob.group_for("zeta_knob"), &"zeta")


func test_every_discovered_knob_has_a_group_title():
	for field in TuningKnob.build_all(_config):
		var group := StringName(String(field.group))
		assert_true(TuningKnob.GROUP_TITLES.has(group),
			"group %s needs a GROUP_TITLES entry" % group)


# --- Apply -----------------------------------------------------------------

func test_apply_clamps_float_to_declared_range():
	var range_info := TuningKnob.range_for(_config, "hit_shake_intensity")
	assert_true(TuningKnob.apply(_config, "hit_shake_intensity",
		float(range_info.max) + 99.0))
	assert_eq(_config.hit_shake_intensity, float(range_info.max))


func test_apply_clamps_int_and_keeps_int_type():
	var range_info := TuningKnob.range_for(_config, "hit_stop_ms")
	TuningKnob.apply(_config, "hit_stop_ms", float(range_info.max) + 40.6)
	assert_eq(_config.hit_stop_ms, int(range_info.max))
	assert_eq(typeof(_config.hit_stop_ms), TYPE_INT)


func test_apply_rejects_unknown_and_hidden_fields():
	assert_false(TuningKnob.apply(_config, "hit_shake_intensity_typo", 5.0))
	assert_false(TuningKnob.apply(_config, "version", 9))


func test_apply_accepts_colour_without_clamping():
	var tint := Color(0.1, 0.2, 0.3, 1.0)
	assert_true(TuningKnob.apply(_config, "fire_muzzle_color", tint))
	assert_eq(_config.fire_muzzle_color, tint)


# --- Defaults / formatting -------------------------------------------------

func test_default_value_is_the_script_default_not_the_live_value():
	_config.hit_shake_intensity = 1.0
	assert_ne(TuningKnob.default_value(_config, "hit_shake_intensity"), 1.0,
		"default must come from a fresh script instance")
	assert_eq(TuningKnob.default_value(_config, "hit_shake_intensity"),
		FeelConfig.new().hit_shake_intensity)


func test_format_renders_each_type():
	assert_eq(TuningKnob.format(7), "7")
	assert_eq(TuningKnob.format(1.5), "1.500")
	assert_eq(TuningKnob.format(Color(1, 0, 0, 1)), "ff0000")


func test_boiling_defaults_carry_the_playtested_values():
	# Deliberate: the ceiling stays at 2.0 and boiling starts on. Synced into the
	# script default so they survive a lost/edited config file.
	assert_eq(_config.sfx_pitch_ceiling, 2.0)
	assert_eq(_config.sfx_heat_jitter, 0.01)
	assert_true(_config.sfx_boiling_default)
