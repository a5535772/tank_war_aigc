extends CanvasLayer

## F1 live tuning panel (FEEL-04 / ADR-0022).
##
## Debug-builds-only developer tool. It renders [TuningScope]s — the feel scope
## (FeelConfig presentation knobs) plus the magazine scope (MainGunConfig
## pacing) — one tab per group set (see TuningScopes.PAGES). Edits mutate the
## cached resource in place, so the very next shot already uses the new value.
##
## Deliberate boundaries:
##   * Only changed knobs are listed for saving; the file records deviations,
##     never a whole-resource snapshot (the old Save wiped main_gun.tres).
##   * `save()` scrubs TuningScopes.BOILING_FIELDS, which belong to the F3
##     bench as scratch — so an F3 drag can never reach config/feel.tres.
##   * The revert snapshot is retaken every time the panel opens, so 「还原」
##     really means "the values when I opened F1" and never yanks F3 values.
##
## F1 toggles the panel. It stays responsive during a hit-stop
## (PROCESS_MODE_ALWAYS) so you can tune the very effect that just froze time.

## Panel width. The star table (four SpinBoxes wide) sets the content minimum,
## so this tracks it rather than pretending 560 fits.
const PANEL_WIDTH := 600.0

var _feel: TuningScope = null
var _magazine: TuningScope = null
## Combat Loop v2 energy knobs (LOOP-01); null when its config is missing.
var _combat_loop: TuningScope = null
var _font: SystemFont = null

var _panel: PanelContainer = null
var _tab_bar: Container = null
var _search: LineEdit = null
var _only_dirty: CheckBox = null
var _count_label: Label = null
var _list: VBoxContainer = null
var _status: Label = null
var _error_label: Label = null
var _save_button: Button = null
var _confirm: ConfirmationDialog = null

var _page_id: StringName = &"fire"
var _query := ""
var _only_dirty_on := false
## name -> {row, control, value_label, scope}. Rebuilt with the list.
var _rows: Dictionary = {}
var _tab_buttons: Dictionary = {}
## Values at the moment the panel opened (for 还原).
var _open_snapshot: Dictionary = {}
var _open_magazine_snapshot: Dictionary = {}
var _open_loop_snapshot: Dictionary = {}


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	var feel_config := ConfigCatalog.get_typed(&"feel", FeelConfig) as FeelConfig
	if feel_config == null:
		push_warning("FeelTuner: 'feel' config missing; panel disabled")
		queue_free()
		return
	_feel = TuningScopes.feel(feel_config)
	var gun_config := ConfigCatalog.get_typed(&"main_gun", MainGunConfig) as MainGunConfig
	if gun_config != null:
		_magazine = TuningScopes.magazine(gun_config)
	var loop_config := ConfigCatalog.get_typed(&"combat_loop", CombatLoopConfig) as CombatLoopConfig
	if loop_config != null:
		_combat_loop = TuningScopes.combat_loop(loop_config)
	_page_id = _first_page_id()
	_font = DevUi.cjk_font()
	_build_ui()
	_take_open_snapshot()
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
		_take_open_snapshot()
		_refresh()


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
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_panel)

	var margin := MarginContainer.new()
	for side: StringName in [&"margin_left", &"margin_right", &"margin_top", &"margin_bottom"]:
		margin.add_theme_constant_override(side, 10)
	_panel.add_child(margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)

	column.add_child(_make_header())
	column.add_child(HSeparator.new())
	column.add_child(_make_toolbar())
	_column_add_tabs(column)
	column.add_child(_make_scroll())
	column.add_child(HSeparator.new())
	column.add_child(_make_footer())

	_confirm = ConfirmationDialog.new()
	_confirm.title = "保存确认"
	_confirm.ok_button_text = "写入"
	_confirm.confirmed.connect(_on_save_confirmed)
	add_child(_confirm)


func _make_header() -> Control:
	var header := HBoxContainer.new()
	var title := Label.new()
	title.text = "FEEL TUNER  ·  F1 关闭"
	title.add_theme_font_override("font", _font)
	title.add_theme_color_override("font_color", DevUi.TITLE_COLOR)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var reload := Button.new()
	reload.text = "还原"
	reload.tooltip_text = "丢弃本次打开后的改动（不会碰 F3 的试验值）"
	reload.pressed.connect(_on_revert_pressed)
	header.add_child(reload)

	_save_button = Button.new()
	_save_button.text = "保存"
	_save_button.tooltip_text = "只写入改动项，先列清单再确认"
	_save_button.pressed.connect(_on_save_pressed)
	header.add_child(_save_button)
	return header


func _make_toolbar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)

	_search = LineEdit.new()
	_search.placeholder_text = "搜旋钮中文名，如：顿帧 / 震屏 / 残影"
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.add_theme_font_override("font", _font)
	_search.text_changed.connect(_on_search_changed)
	bar.add_child(_search)

	_only_dirty = CheckBox.new()
	_only_dirty.text = "只看改动项"
	_only_dirty.add_theme_font_override("font", _font)
	_only_dirty.toggled.connect(_on_only_dirty_toggled)
	bar.add_child(_only_dirty)

	_count_label = Label.new()
	_count_label.add_theme_color_override("font_color", DevUi.NAME_COLOR)
	_count_label.add_theme_font_size_override("font_size", 11)
	bar.add_child(_count_label)
	return bar


func _column_add_tabs(column: VBoxContainer) -> void:
	# HFlow wraps instead of clipping when five long CJK tab titles outgrow the
	# 560 px panel on a narrow window.
	_tab_bar = HFlowContainer.new()
	_tab_bar.add_theme_constant_override("h_separation", 3)
	_tab_bar.add_theme_constant_override("v_separation", 3)
	column.add_child(_tab_bar)


func _make_scroll() -> Control:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	_list = VBoxContainer.new()
	_list.name = "FieldList"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 2)
	scroll.add_child(_list)
	return scroll


func _make_footer() -> Control:
	var footer := VBoxContainer.new()
	_status = Label.new()
	_status.text = "改动即时生效 · ↺ 单独回默认值"
	_status.add_theme_font_override("font", _font)
	footer.add_child(_status)

	_error_label = Label.new()
	_error_label.add_theme_color_override("font_color", DevUi.ERROR_COLOR)
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(_error_label)
	return footer


# ---------------------------------------------------------------------------
# List building

func _rebuild_tabs() -> void:
	for child in _tab_bar.get_children():
		_tab_bar.remove_child(child)
		child.queue_free()
	_tab_buttons.clear()
	if not _query.is_empty():
		return
	for entry in TuningScopes.PAGES:
		var page_id: StringName = entry.get("id", &"")
		var button := Button.new()
		button.text = String(entry.get("title", String(page_id)))
		button.toggle_mode = true
		button.button_pressed = page_id == _page_id
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_override("font", _font)
		button.add_theme_font_size_override("font_size", 12)
		button.pressed.connect(_on_tab_pressed.bind(page_id))
		_tab_bar.add_child(button)
		_tab_buttons[page_id] = button
	_update_tab_badges()


func _rebuild_list() -> void:
	# Detach before freeing so last frame's rows cannot linger in the layout
	# (search rebuilds on every keystroke).
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_rows.clear()

	if not _query.is_empty():
		_build_search_results()
		return
	var entry := TuningScopes.page(_page_id)
	if entry.is_empty():
		return
	if bool(entry.get("star", false)):
		if not _only_dirty_on or _any_star_dirty():
			_add_section_title("★ 星级手感表  ·  存盘 feel.tres", true)
			_add_star_table()
	for group: StringName in entry.get("groups", []):
		_add_group(group)
	var extra: StringName = entry.get("extra_scope", &"")
	if extra == &"magazine" and _magazine != null:
		_add_scope_section(_magazine)
	elif extra == &"combat_loop" and _combat_loop != null:
		_add_scope_section(_combat_loop)


func _build_search_results() -> void:
	var hits: Array[Dictionary] = []
	for scope in _scopes():
		for knob in scope.knobs():
			if not _matches_query(knob):
				continue
			if _only_dirty_on and not scope.is_dirty(String(knob.name)):
				continue
			hits.append({"knob": knob, "scope": scope})
	_add_section_title("搜索「%s」 · %d 项 · 跨全部页" % [_query, hits.size()], false)
	if hits.is_empty():
		var none := Label.new()
		none.text = "没找到。中文名和英文名都能搜。"
		none.add_theme_color_override("font_color", DevUi.NAME_COLOR)
		none.add_theme_font_override("font", _font)
		_list.add_child(none)
		return
	for hit in hits:
		_add_knob_row(hit.knob, hit.scope)


func _add_group(group: StringName) -> void:
	var knobs := _visible_knobs(_feel.knobs_in_group(group), _feel)
	if knobs.is_empty():
		return
	_add_section_title("%s  ·  存盘 feel.tres" % String(TuningKnob.GROUP_TITLES.get(group, String(group))), false)
	for knob in knobs:
		_add_knob_row(knob, _feel)


func _add_scope_section(scope: TuningScope) -> void:
	var knobs := _visible_knobs(scope.knobs(), scope)
	if knobs.is_empty():
		return
	var suffix := "仅本次运行" if scope.is_session_only() else "存盘 %s" % scope.save_path
	_add_section_title("%s  ·  %s" % [scope.title, suffix], false)
	for knob in knobs:
		_add_knob_row(knob, scope)


## Drops knobs the 只看改动项 filter would hide, so a section never renders as
## a lone header with no rows under it.
func _visible_knobs(knobs: Array[Dictionary], scope: TuningScope) -> Array[Dictionary]:
	if not _only_dirty_on:
		return knobs
	var out: Array[Dictionary] = []
	for knob in knobs:
		if scope.is_dirty(String(knob.name)):
			out.append(knob)
	return out


func _any_star_dirty() -> bool:
	for field_name in TuningScopes.STAR_FIELDS:
		if _feel.is_dirty(field_name):
			return true
	return false


func _add_section_title(text: String, spaced: bool) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", _font)
	label.add_theme_color_override("font_color", DevUi.TITLE_COLOR)
	label.add_theme_font_size_override("font_size", 15)
	_list.add_child(label)
	if spaced:
		var spacer := Control.new()
		spacer.custom_minimum_size = Vector2(0, 4)
		_list.add_child(spacer)


func _add_knob_row(knob: Dictionary, scope: TuningScope) -> void:
	var field_name := String(knob.name)
	var built := DevUi.make_knob_row(knob, _font,
		func(value: Variant) -> void: _on_knob_edited(value, field_name, scope),
		func() -> void: _on_knob_reset(field_name, scope))
	_list.add_child(built.row)
	_rows[field_name] = built.merged({"scope": scope})
	_apply_row_visibility(field_name)


## FEEL-08 ladder as a compact table instead of eight loose sliders. The last
## column resets one level-row (all four stars) to their script defaults.
func _add_star_table() -> void:
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 4)
	grid.add_child(_cell_label(""))
	for level in range(0, 4):
		grid.add_child(_cell_label("Lv%d" % level))
	grid.add_child(_cell_label(""))
	var rows := [
		["炮口焰粒子", "fire_muzzle_particles_lv"],
		["拖尾残影", "fire_trail_ghosts_lv"],
	]
	for row_def in rows:
		var prefix := String(row_def[1])
		grid.add_child(_cell_label(String(row_def[0])))
		for level in range(0, 4):
			grid.add_child(_make_star_cell("%s%d" % [prefix, level]))
		grid.add_child(_make_star_row_reset(prefix))
	_list.add_child(grid)


func _make_star_row_reset(prefix: String) -> Button:
	var reset := Button.new()
	reset.text = "↺"
	reset.flat = true
	reset.tooltip_text = "四档一起回默认值"
	reset.focus_mode = Control.FOCUS_NONE
	reset.add_theme_font_override("font", _font)
	reset.add_theme_font_size_override("font_size", 12)
	reset.add_theme_color_override("font_color", DevUi.NAME_COLOR)
	reset.pressed.connect(func() -> void: _on_star_row_reset(prefix))
	return reset


func _on_star_row_reset(prefix: String) -> void:
	for level in range(0, 4):
		var field_name := "%s%d" % [prefix, level]
		_feel.reset_one(field_name)
		_refresh_row(field_name)
	_update_counts()


func _cell_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_override("font", _font)
	label.add_theme_color_override("font_color",
		DevUi.NAME_COLOR if text.begins_with("Lv") or text.is_empty() else DevUi.LABEL_COLOR)
	label.add_theme_font_size_override("font_size", 12)
	label.custom_minimum_size = Vector2(96 if not text.begins_with("Lv") else 40, 0)
	return label


func _make_star_cell(field_name: String) -> Control:
	var knob := _knob_named(_feel, field_name)
	var spin := SpinBox.new()
	spin.min_value = float(knob.get("min", 0.0))
	spin.max_value = float(knob.get("max", 24.0))
	spin.step = 1.0
	spin.value = float(knob.get("value", 0))
	spin.custom_minimum_size = Vector2(64, 0)
	spin.value_changed.connect(
		func(v: float) -> void: _on_knob_edited(int(v), field_name, _feel))
	# in_grid: the dirty filter must not hide individual matrix cells (a hidden
	# cell leaves a hole), so visibility is decided per table, not per knob.
	_rows[field_name] = {"row": spin, "control": spin, "value_label": null,
		"scope": _feel, "in_grid": true}
	_refresh_row(field_name)
	return spin


# ---------------------------------------------------------------------------
# Editing

func _on_knob_edited(value: Variant, field_name: String, scope: TuningScope) -> void:
	scope.apply(field_name, value)
	_refresh_row(field_name)
	_update_counts()


func _on_knob_reset(field_name: String, scope: TuningScope) -> void:
	scope.reset_one(field_name)
	_refresh_row(field_name)
	_update_counts()


## Push the clamped config value back into its row without rebuilding (a
## rebuild mid-drag would free the slider under the mouse).
func _refresh_row(field_name: String) -> void:
	var entry: Dictionary = _rows.get(field_name, {})
	if entry.is_empty():
		return
	var scope: TuningScope = entry.scope
	var actual: Variant = scope.config.get(field_name)
	var control: Control = entry.control
	DevUi.sync_control(control, actual)
	if entry.value_label != null:
		(entry.value_label as Label).text = TuningKnob.format(actual)
		DevUi.set_row_dirty(entry.value_label as Label, scope.is_dirty(field_name))
	elif control is SpinBox:
		_tint_spin(control as SpinBox, scope.is_dirty(field_name))
	_apply_row_visibility(field_name)


## Grid cells have no readout label; tint the spin box's text instead so a
## changed star level still stands out.
func _tint_spin(spin: SpinBox, dirty: bool) -> void:
	spin.get_line_edit().add_theme_color_override("font_color",
		DevUi.DIRTY_COLOR if dirty else DevUi.LABEL_COLOR)


func _apply_row_visibility(field_name: String) -> void:
	var entry: Dictionary = _rows.get(field_name, {})
	if entry.is_empty() or bool(entry.get("in_grid", false)):
		return
	var scope: TuningScope = entry.scope
	(entry.row as CanvasItem).visible = not _only_dirty_on or scope.is_dirty(field_name)


func _on_search_changed(text: String) -> void:
	_query = text.strip_edges()
	_rebuild_tabs()
	_rebuild_list()
	_update_counts()


func _on_only_dirty_toggled(pressed: bool) -> void:
	_only_dirty_on = pressed
	_rebuild_list()
	_update_counts()


func _on_tab_pressed(page_id: StringName) -> void:
	_page_id = page_id
	_query = ""
	if _search != null:
		_search.text = ""
	_rebuild_tabs()
	_rebuild_list()
	_update_counts()


## 还原: back to the values this panel opened with. Only the feel and magazine
## scopes are touched, so F3's session values survive.
func _on_revert_pressed() -> void:
	_feel.restore(_open_snapshot)
	if _magazine != null:
		_magazine.restore(_open_magazine_snapshot)
	if _combat_loop != null:
		_combat_loop.restore(_open_loop_snapshot)
	_rebuild_list()
	_update_counts()
	if _status != null:
		_status.text = "已还原到本次打开 F1 时的值"


func _take_open_snapshot() -> void:
	_open_snapshot = _feel.snapshot()
	if _magazine != null:
		_open_magazine_snapshot = _magazine.snapshot()
	if _combat_loop != null:
		_open_loop_snapshot = _combat_loop.snapshot()


# ---------------------------------------------------------------------------
# Saving

func _on_save_pressed() -> void:
	var errors := _all_errors()
	if not errors.is_empty():
		_set_status("校验未通过，先修好再保存：" + "；".join(errors))
		return
	var changed := _changed_entries()
	if changed.is_empty():
		_set_status("没有改动，无需保存。F3 的试验值不算。")
		return
	if _confirm == null:
		_do_save()
		return
	_confirm.dialog_text = _save_summary(changed)
	_confirm.popup_centered()


func _on_save_confirmed() -> void:
	_do_save()


func _do_save() -> void:
	var results: Array[String] = []
	var failed := false
	for scope in _scopes():
		if scope.is_session_only():
			continue
		if scope.changed().is_empty():
			continue
		var err := scope.save()
		if err == OK:
			results.append(scope.save_path)
		else:
			failed = true
			results.append("%s 失败 error %d" % [scope.save_path, err])
	_rebuild_list()
	_update_counts()
	_take_open_snapshot()
	if failed:
		_set_status("保存失败：" + "、".join(results))
	else:
		_set_status("已按当前值写回 " + "、".join(results))


## Changed knobs across persisted scopes, as {knob, scope}.
func _changed_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for scope in _scopes():
		if scope.is_session_only():
			continue
		for knob in scope.changed():
			out.append({"knob": knob, "scope": scope})
	return out


func _save_summary(changed: Array[Dictionary]) -> String:
	var by_file: Dictionary = {}
	for item in changed:
		var scope: TuningScope = item.scope
		var knob: Dictionary = item.knob
		var key := scope.save_path
		if not by_file.has(key):
			by_file[key] = []
		var current: Variant = scope.config.get(String(knob.name))
		by_file[key].append("· %s：%s → %s" % [
			String(knob.label), TuningKnob.format(scope.baseline_value(String(knob.name))),
			TuningKnob.format(current)])
	var lines := PackedStringArray(["本次改动 %d 项（改前 → 改后）：" % changed.size()])
	for path: String in by_file.keys():
		lines.append("")
		lines.append(path)
		for line: String in by_file[path]:
			lines.append(line)
	return "\n".join(lines)


# ---------------------------------------------------------------------------
# Status / counts

func _refresh() -> void:
	_rebuild_tabs()
	_rebuild_list()
	_update_counts()


func _update_counts() -> void:
	var changed := _changed_entries().size()
	var total := 0
	for scope in _scopes():
		total += scope.knobs().size()
	if _count_label != null:
		_count_label.text = "改动 %d / 共 %d" % [changed, total]
	if _save_button != null:
		_save_button.text = "保存 (%d)" % changed
	_update_errors()


func _update_tab_badges() -> void:
	for entry in TuningScopes.PAGES:
		var page_id: StringName = entry.get("id", &"")
		var button: Button = _tab_buttons.get(page_id)
		if button == null:
			continue
		var count := _count_dirty_in_page(entry)
		var base := String(entry.get("title", String(page_id)))
		button.text = base if count == 0 else "%s (%d)" % [base, count]


func _count_dirty_in_page(entry: Dictionary) -> int:
	var count := 0
	for group: StringName in entry.get("groups", []):
		for knob in _feel.knobs_in_group(group):
			if _feel.is_dirty(String(knob.name)):
				count += 1
	if entry.get("extra_scope", &"") == &"magazine" and _magazine != null:
		for knob in _magazine.knobs():
			if _magazine.is_dirty(String(knob.name)):
				count += 1
	if entry.get("extra_scope", &"") == &"combat_loop" and _combat_loop != null:
		for knob in _combat_loop.knobs():
			if _combat_loop.is_dirty(String(knob.name)):
				count += 1
	return count


func _all_errors() -> Array[String]:
	var errors: Array[String] = []
	errors.append_array(_feel.errors())
	if _magazine != null:
		errors.append_array(_magazine.errors())
	if _combat_loop != null:
		errors.append_array(_combat_loop.errors())
	return errors


## Surfaces validate() failures and disables 保存 while any remain: per-knob
## ranges cannot express cross-field rules, so a bad combination must not be
## written to res://config and reloaded on next boot.
func _update_errors() -> void:
	var errors := _all_errors()
	var invalid := not errors.is_empty()
	if _error_label != null:
		_error_label.text = "校验：" + "；".join(errors) if invalid else ""
	if _save_button != null:
		_save_button.disabled = invalid
		_save_button.tooltip_text = "校验未通过，先修好再保存" if invalid \
			else "只写入改动项，先列清单再确认"


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


# ---------------------------------------------------------------------------

func _scopes() -> Array[TuningScope]:
	var out: Array[TuningScope] = [_feel]
	if _magazine != null:
		out.append(_magazine)
	if _combat_loop != null:
		out.append(_combat_loop)
	return out


func _knob_named(scope: TuningScope, field_name: String) -> Dictionary:
	for knob in scope.knobs():
		if String(knob.name) == field_name:
			return knob
	return {}


func _matches_query(knob: Dictionary) -> bool:
	if _query.is_empty():
		return true
	var needle := _query.to_lower()
	return String(knob.label).contains(_query) \
		or String(knob.name).to_lower().contains(needle)


func _first_page_id() -> StringName:
	for entry in TuningScopes.PAGES:
		return entry.get("id", &"fire")
	return &"fire"
