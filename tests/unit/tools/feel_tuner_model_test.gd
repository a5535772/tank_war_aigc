extends "res://tests/mocks/isolated_gut_test.gd"

## FeelTunerModel tests (FEEL-04 / ADR-0022).
##
## The model is pure: field discovery, ADR-0022 prefix grouping, clamped
## application, and snapshot/restore. The F1 panel itself is a thin view over
## this, so these tests cover the behaviour that matters without a SceneTree.

var _model: FeelTunerModel
var _config: FeelConfig


func before_each():
	super()
	_model = FeelTunerModel.new()
	_config = FeelConfig.new()


func after_each():
	# Drop the test-owned config so GUT does not report it at exit.
	_config = null
	_model = null
	super()


func _field_named(fields: Array[Dictionary], field_name: String) -> Dictionary:
	for field in fields:
		if String(field.name) == field_name:
			return field
	return {}


# --- Discovery -------------------------------------------------------------

func test_build_fields_excludes_schema_version_and_resource_builtins():
	var names: Array[String] = []
	for field in _model.build_fields(_config):
		names.append(String(field.name))
	assert_false(names.has("version"), "schema version is not a tuning knob")
	assert_false(names.has("script"))
	assert_false(names.has("resource_path"))
	assert_false(names.has("resource_name"))


func test_build_fields_reports_tier_prefixed_knobs():
	var fields := _model.build_fields(_config)
	assert_true(fields.size() > 30, "FeelConfig exposes its tuning surface")
	assert_true(_field_named(fields, "fire_recoil_distance").size() > 0)
	assert_true(_field_named(fields, "hit_stop_ms").size() > 0)
	assert_true(_field_named(fields, "kill_stop_ms").size() > 0)


func test_every_numeric_field_declares_a_range():
	# ADR-0022 requires the range metadata to be the single source of truth
	# for both the Inspector and the F1 panel. A numeric field without one
	# would render as an unclamped slider.
	for field in _model.build_fields(_config):
		var field_type: int = int(field.type)
		if field_type != TYPE_INT and field_type != TYPE_FLOAT:
			continue
		assert_true(bool(field.has_range),
			"%s must declare @export_range" % String(field.name))
		assert_true(float(field.max) > float(field.min),
			"%s must declare a non-empty range" % String(field.name))


func test_every_knob_has_a_chinese_label():
	# The panel is read mid-play, so an English-only row is a speed bump. A knob
	# added to FeelConfig must ship with a FIELD_LABELS entry in the same change.
	var untranslated: Array[String] = []
	for field in _model.build_fields(_config):
		if String(field.get("label", "")) == String(field.name):
			untranslated.append(String(field.name))
	assert_true(untranslated.is_empty(),
		"missing FeelTunerModel.FIELD_LABELS: %s" % ", ".join(untranslated))


func test_field_label_is_chinese_and_keeps_the_english_name():
	var fields := _model.build_fields(_config)
	var recoil := _field_named(fields, "fire_recoil_distance")
	assert_eq(String(recoil.label), "后坐距离")
	assert_eq(String(recoil.name), "fire_recoil_distance", "the config key stays English")


func test_colour_fields_are_exposed_without_ranges():
	var fields := _model.build_fields(_config)
	var muzzle := _field_named(fields, "fire_muzzle_color")
	assert_false(muzzle.is_empty(), "colour knobs are tunable")
	assert_eq(int(muzzle.type), TYPE_COLOR)
	assert_false(bool(muzzle.has_range))


# --- Grouping --------------------------------------------------------------

func test_grouping_uses_tier_prefix():
	var fields := _model.build_fields(_config)
	assert_eq(String(_field_named(fields, "hit_stop_ms").group), "hit")
	assert_eq(String(_field_named(fields, "kill_shake_intensity").group), "kill")
	assert_eq(String(_field_named(fields, "impact_spark_amount").group), "impact")
	assert_eq(String(_field_named(fields, "global_slow_scale").group), "global")


func test_groups_follow_tier_order():
	var groups := _model.grouped(_model.build_fields(_config))
	var order: Array[String] = []
	for group in groups:
		order.append(String(group.group))
	assert_eq(order.slice(0, 3), ["fire", "hit", "kill"],
		"panel order follows the tier ladder, not declaration order")


func test_unknown_prefix_is_appended_alphabetically():
	var fields: Array[Dictionary] = [
		{"name": "zeta_knob", "group": "zeta", "type": TYPE_FLOAT},
		{"name": "hit_knob", "group": "hit", "type": TYPE_FLOAT},
		{"name": "alpha_knob", "group": "alpha", "type": TYPE_FLOAT},
	]
	var groups := _model.grouped(fields)
	var order: Array[String] = []
	for group in groups:
		order.append(String(group.group))
	assert_eq(order, ["hit", "alpha", "zeta"])


# --- Apply -----------------------------------------------------------------

func test_apply_clamps_float_to_declared_range():
	var applied := _model.apply(_config, "hit_shake_intensity", 99.0)
	assert_true(applied)
	assert_eq(_config.hit_shake_intensity, 12.0, "upper bound of the declared range")


func test_apply_clamps_int_and_keeps_int_type():
	_model.apply(_config, "hit_stop_ms", 250.4)
	assert_eq(_config.hit_stop_ms, 200)
	assert_eq(typeof(_config.hit_stop_ms), TYPE_INT)


func test_apply_rejects_unknown_field():
	assert_false(_model.apply(_config, "hit_shake_intensity_typo", 5.0))
	assert_false(_model.apply(_config, "version", 9))


func test_apply_accepts_colour_without_clamping():
	var tint := Color(0.1, 0.2, 0.3, 1.0)
	assert_true(_model.apply(_config, "fire_muzzle_color", tint))
	assert_eq(_config.fire_muzzle_color, tint)


# --- Snapshot / restore / validation ---------------------------------------

func test_snapshot_restore_roundtrip():
	_model.apply(_config, "hit_shake_intensity", 9.0)
	var snap := _model.snapshot(_config)
	_model.apply(_config, "hit_shake_intensity", 1.0)
	_model.restore(_config, snap)
	assert_eq(_config.hit_shake_intensity, 9.0, "reset returns to the opening snapshot")


func test_errors_surface_config_validation_main_gun_is_separate():
	var gun := MainGunConfig.new()
	gun.ammo_regen_per_sec = 0.0
	assert_true(_model.errors(gun).size() > 0, "main-gun validation is surfaced too")


# --- Main-gun ammo group ---------------------------------------------------

func test_gun_group_exposes_only_the_reload_knobs():
	var group := _model.gun_group(MainGunConfig.new())
	assert_eq(String(group.label), "主炮弹药")
	var names: Array[String] = []
	for field in group.fields:
		names.append(String(field.name))
	assert_eq(names, ["ammo_max", "ammo_regen_per_sec", "fire_cooldown"],
		"damage/speed stay out of the panel")


func test_gun_knobs_have_ranges_and_chinese_labels():
	for field in _model.gun_group(MainGunConfig.new()).fields:
		assert_true(bool(field.has_range), "%s must declare @export_range" % String(field.name))
		assert_ne(String(field.label), String(field.name), "%s needs a Chinese label" % String(field.name))


func test_apply_clamps_gun_regen_to_declared_range():
	var gun := MainGunConfig.new()
	assert_true(_model.apply(gun, "ammo_regen_per_sec", 999.0))
	assert_eq(gun.ammo_regen_per_sec, 10.0)
	assert_true(_model.apply(gun, "ammo_max", 0))
	assert_eq(gun.ammo_max, 1, "a zero-round magazine is never reachable from the panel")


func test_errors_surface_config_validation():
	_config.global_slow_scale = 2.0
	assert_true(_model.errors(_config).size() > 0, "out-of-range values are reported")
	_config.global_slow_scale = 0.8
	assert_eq(_model.errors(_config).size(), 0, "valid config reports nothing")
