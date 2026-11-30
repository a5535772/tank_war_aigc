extends "res://tests/mocks/isolated_gut_test.gd"

## TuningScope / TuningScopes tests (FEEL-04).
##
## These pin the ownership + persistence policy that replaced the old
## cross-panel denylist: which fields each scope owns, that scratch values can
## never reach config/feel.tres, that save writes only the owning file, and that
## the F1 tabs cover every feel group exactly once.

const TMP_FEEL := "user://tuning_scope_test_feel.tres"
const TMP_GUN := "user://tuning_scope_test_gun.tres"


func after_each():
	for path in [TMP_FEEL, TMP_GUN]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	super()


func _names(knobs: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for knob in knobs:
		out.append(String(knob.name))
	return out


## A value inside the declared range but different from the current one.
func _alternate(config: BaseConfig, field_name: String) -> Variant:
	var range_info := TuningKnob.range_for(config, field_name)
	var current: Variant = config.get(field_name)
	var lo := float(range_info.get("min", 0.0))
	var hi := float(range_info.get("max", 1.0))
	var candidate := (lo + hi) * 0.5
	if is_equal_approx(float(current), candidate):
		candidate = lo if not is_equal_approx(float(current), lo) else hi
	return int(candidate) if typeof(current) == TYPE_INT else candidate


# --- Ownership -------------------------------------------------------------

func test_feel_scope_excludes_boiling_scratch_fields():
	var scope := TuningScopes.feel(FeelConfig.new())
	assert_false(scope.has("sfx_pitch_ceiling"), "boiling knobs belong to F3")
	assert_false(scope.has("sfx_boiling_default"))
	assert_true(scope.has("fire_recoil_distance"))
	assert_true(scope.has("global_slow_scale"))
	assert_true(scope.has("sfx_pitch_min"), "random-mode pitch stays on F1")


func test_boiling_scope_owns_exactly_the_six_scratch_fields():
	var scope := TuningScopes.boiling(FeelConfig.new())
	assert_eq(_names(scope.knobs()).size(), TuningScopes.BOILING_FIELDS.size())
	for name in TuningScopes.BOILING_FIELDS:
		assert_true(scope.has(name), "%s must be on the F3 scope" % name)
	assert_false(scope.has("fire_recoil_distance"))


func test_magazine_scope_owns_only_pacing_knobs():
	var scope := TuningScopes.magazine(MainGunConfig.new())
	assert_eq(_names(scope.knobs()), ["ammo_max", "ammo_regen_per_sec", "fire_cooldown"])
	assert_false(scope.has("bullet_damage"), "damage is balance, not feel")
	assert_false(scope.has("bullet_speed"))


# --- Apply -----------------------------------------------------------------

func test_magazine_scope_clamps_to_declared_ranges():
	var gun := MainGunConfig.new()
	var scope := TuningScopes.magazine(gun)
	assert_true(scope.apply("ammo_max", 0))
	assert_eq(gun.ammo_max, 1, "a zero-round magazine is never reachable")
	assert_true(scope.apply("ammo_regen_per_sec", 999.0))
	assert_eq(gun.ammo_regen_per_sec, 10.0)


func test_scope_apply_rejects_a_field_it_does_not_own():
	var scope := TuningScopes.magazine(MainGunConfig.new())
	assert_false(scope.apply("bullet_damage", 99.0))
	assert_eq(MainGunConfig.new().bullet_damage, 18.0)


# --- Dirty tracking / reset / restore --------------------------------------

func test_fresh_scope_has_no_changes():
	assert_eq(TuningScopes.feel(FeelConfig.new()).changed().size(), 0)


func test_apply_marks_dirty_and_reset_one_clears_it():
	var config := FeelConfig.new()
	var scope := TuningScopes.feel(config)
	var tuned: Variant = _alternate(config, "hit_shake_intensity")
	assert_true(scope.apply("hit_shake_intensity", tuned))
	assert_eq(scope.changed().size(), 1)
	assert_true(scope.is_dirty("hit_shake_intensity"))
	scope.reset_one("hit_shake_intensity")
	assert_eq(config.hit_shake_intensity, TuningKnob.default_value(config, "hit_shake_intensity"))
	assert_eq(scope.changed().size(), 0, "back at default == back at baseline")


func test_mark_saved_rebaselines_the_scope():
	var config := FeelConfig.new()
	var scope := TuningScopes.feel(config)
	scope.apply("hit_shake_intensity", _alternate(config, "hit_shake_intensity"))
	assert_eq(scope.changed().size(), 1)
	scope.mark_saved()
	assert_eq(scope.changed().size(), 0)


func test_restore_returns_to_snapshot():
	var config := FeelConfig.new()
	var scope := TuningScopes.feel(config)
	var snap := scope.snapshot()
	var before: float = config.hit_shake_intensity
	scope.apply("hit_shake_intensity", _alternate(config, "hit_shake_intensity"))
	scope.restore(snap)
	assert_eq(config.hit_shake_intensity, before)


# --- Persistence -----------------------------------------------------------

func test_session_only_scope_refuses_to_save():
	var scope := TuningScopes.boiling(FeelConfig.new())
	assert_true(scope.is_session_only())
	assert_eq(scope.save(), ERR_UNAVAILABLE)


func test_validation_errors_mark_the_scope_invalid():
	var config := FeelConfig.new()
	var scope := TuningScopes.feel(config)
	assert_true(scope.is_valid(), "a stock config is valid")
	config.global_slow_scale = 2.0
	assert_false(scope.is_valid(), "out-of-range values are caught")
	assert_true(scope.errors().size() > 0)
	config.global_slow_scale = 0.3
	assert_true(scope.is_valid())


func test_save_scrubs_session_only_fields_to_default():
	var config := FeelConfig.new()
	config.sfx_pitch_ceiling = 1.1
	var tuned: Variant = _alternate(config, "fire_recoil_distance")
	config.fire_recoil_distance = tuned

	var scope := TuningScope.new(&"feel", "测试", config, TMP_FEEL)
	scope.session_only_foreign = TuningScopes.BOILING_FIELDS.duplicate()
	assert_eq(scope.save(), OK)

	var loaded := load(TMP_FEEL) as FeelConfig
	assert_not_null(loaded)
	assert_eq(loaded.fire_recoil_distance, tuned, "owned knob round-trips")
	assert_eq(loaded.sfx_pitch_ceiling, 2.0,
		"a scratch drag must not leak into feel.tres")


func test_save_resets_baseline_after_writing():
	var config := FeelConfig.new()
	var scope := TuningScope.new(&"feel", "测试", config, TMP_FEEL)
	scope.apply("hit_shake_intensity", _alternate(config, "hit_shake_intensity"))
	assert_eq(scope.changed().size(), 1)
	assert_eq(scope.save(), OK)
	assert_eq(scope.changed().size(), 0, "a successful save is the new baseline")


func test_magazine_save_writes_its_own_file():
	var gun := MainGunConfig.new()
	gun.ammo_max = 9
	var scope := TuningScope.new(&"magazine", "测试", gun, TMP_GUN)
	scope.only = TuningScopes.MAGAZINE_FIELDS.duplicate()
	assert_eq(scope.save(), OK)
	var loaded := load(TMP_GUN) as MainGunConfig
	assert_not_null(loaded)
	assert_eq(loaded.ammo_max, 9)
	assert_eq(loaded.bullet_damage, MainGunConfig.new().bullet_damage,
		"fields outside the scope keep their default")


func test_save_ignores_foreign_fields_changed_at_runtime():
	# Regression: save() used to copy every editable field, so a balance value
	# tweaked elsewhere would be baked into main_gun.tres by an unrelated save.
	var gun := MainGunConfig.new()
	gun.ammo_max = 8
	gun.bullet_damage = 99.0
	gun.bullet_speed = 1200.0
	var scope := TuningScope.new(&"magazine", "测试", gun, TMP_GUN)
	scope.only = TuningScopes.MAGAZINE_FIELDS.duplicate()
	assert_eq(scope.save(), OK)

	var loaded := load(TMP_GUN) as MainGunConfig
	assert_eq(loaded.ammo_max, 8, "the owned knob is written")
	assert_eq(loaded.bullet_damage, MainGunConfig.new().bullet_damage,
		"a runtime balance tweak must not reach main_gun.tres")
	assert_eq(loaded.bullet_speed, MainGunConfig.new().bullet_speed)


func test_feel_save_ignores_foreign_fields_changed_at_runtime():
	var config := FeelConfig.new()
	config.hit_stop_ms = 120
	config.sfx_pitch_ceiling = 1.1
	var scope := TuningScope.new(&"feel", "测试", config, TMP_FEEL)
	scope.session_only_foreign = TuningScopes.BOILING_FIELDS.duplicate()
	assert_eq(scope.save(), OK)

	var loaded := load(TMP_FEEL) as FeelConfig
	assert_eq(loaded.hit_stop_ms, 120, "the owned knob is written")
	assert_eq(loaded.sfx_pitch_ceiling, 2.0, "F3 scratch never leaks in")


# --- Page coverage ---------------------------------------------------------

func test_pages_cover_every_feel_group_exactly_once():
	var scope := TuningScopes.feel(FeelConfig.new())
	var groups: Array = []
	for knob in scope.knobs():
		var group := StringName(String(knob.group))
		if not groups.has(group):
			groups.append(group)

	var page_groups: Array = []
	for entry in TuningScopes.PAGES:
		for group in entry.get("groups", []):
			assert_false(page_groups.has(group),
				"group %s is listed on two tabs" % group)
			page_groups.append(group)
			assert_false(scope.knobs_in_group(group).is_empty(),
				"tab section %s would render empty" % group)

	for group in groups:
		assert_true(page_groups.has(group), "group %s is unreachable from any tab" % group)
	assert_eq(page_groups.size(), groups.size(), "no phantom tab groups")


func test_every_page_resolves():
	for entry in TuningScopes.PAGES:
		assert_false(TuningScopes.page(entry.id).is_empty(),
			"page %s must resolve by id" % entry.id)
	assert_true(TuningScopes.page(&"nope").is_empty())
