extends "res://tests/mocks/isolated_gut_test.gd"

## Dev panel smoke tests (FEEL-04).
##
## The panels are thin views over TuningScope, but "thin view" still means
## Controls, lambdas and per-row bookkeeping that only fail at runtime. This
## builds each panel for real so a broken row factory or tab loop is caught
## here instead of when a designer presses F1 mid-run.
##
## Build-only on purpose: editing a knob would mutate the FeelConfig instance
## ConfigCatalog caches, leaking state into unrelated gameplay tests.

func test_feel_panel_builds_all_tabs():
	var panel: Variant = load("res://src/tools/feel_tuner.tscn").instantiate()
	add_child_autofree(panel)
	panel.toggle()
	assert_true(panel.visible)

	var list := panel.find_child("FieldList", true, false) as VBoxContainer
	assert_not_null(list, "the scrollable field list must exist")
	assert_true(list.get_child_count() > 20, "page 1 renders its sections")

	var rows: Dictionary = panel.get("_rows")
	assert_true(rows.size() > 20, "page 1 registers its knob rows")
	assert_true(rows.has("fire_recoil_distance"))
	assert_true(rows.has("fire_muzzle_particles_lv0"), "star table cells register as rows")


func test_feel_panel_pages_all_render():
	var panel: Variant = load("res://src/tools/feel_tuner.tscn").instantiate()
	add_child_autofree(panel)
	var list := panel.find_child("FieldList", true, false) as VBoxContainer
	for entry in TuningScopes.PAGES:
		panel.set("_page_id", entry.id)
		panel.call("_rebuild_list")
		assert_true(list.get_child_count() > 0,
			"tab %s must render at least one section" % entry.title)


func test_feel_panel_search_finds_knobs():
	var panel: Variant = load("res://src/tools/feel_tuner.tscn").instantiate()
	add_child_autofree(panel)
	var list := panel.find_child("FieldList", true, false) as VBoxContainer
	panel.set("_query", "顿帧")
	panel.call("_rebuild_list")
	var rows: Dictionary = panel.get("_rows")
	assert_true(rows.has("hit_stop_ms"))
	assert_true(rows.has("kill_stop_ms"))
	assert_true(list.get_child_count() >= 2)


func test_feel_panel_layout_fits_the_panel_width():
	var panel: Variant = load("res://src/tools/feel_tuner.tscn").instantiate()
	add_child_autofree(panel)
	panel.toggle()
	await get_tree().process_frame

	var root := panel.get("_panel") as Control
	var tabs := panel.get("_tab_bar") as Control
	assert_not_null(tabs)
	assert_true(tabs.size.x <= root.size.x + 0.5, "tab bar must not outgrow the panel")
	assert_true(tabs.size.y > 0.0, "tab bar must have laid out")

	var list := panel.find_child("FieldList", true, false) as Control
	assert_true(list.size.x > 300.0, "the field list must get real width, not collapse")
	assert_true(list.size.y > 0.0)


func test_save_button_is_disabled_while_validation_fails():
	var panel: Variant = load("res://src/tools/feel_tuner.tscn").instantiate()
	add_child_autofree(panel)
	panel.toggle()

	var scope: TuningScope = panel.get("_feel")
	var config := scope.config as FeelConfig
	var before := config.global_slow_scale
	config.global_slow_scale = 2.0
	panel.call("_update_errors")
	var save_button := panel.get("_save_button") as Button
	var disabled := save_button.disabled
	var status_after: String = String(panel.get("_error_label").text)
	# Restore immediately: this is ConfigCatalog's cached instance.
	config.global_slow_scale = before

	assert_true(disabled, "an invalid config must block 保存")
	assert_true(status_after.begins_with("校验："), "the reason must be shown")


func test_bench_panel_builds_boiling_rows():
	var panel: Variant = load("res://src/tools/bench_panel.tscn").instantiate()
	add_child_autofree(panel)
	panel.toggle()

	var rows: Dictionary = panel.get("_boiling_rows")
	assert_eq(rows.size(), TuningScopes.BOILING_FIELDS.size() - 1,
		"every boiling knob except the startup-only default gets a row")
	assert_false(rows.has("sfx_boiling_default"),
		"startup default is not a live knob")
	assert_true(rows.has("sfx_pitch_ceiling"))
