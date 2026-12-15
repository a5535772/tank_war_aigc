class_name BlinkDebugPanel
extends CanvasLayer

## F4 developer overlay for the 疾影 performance (LOOP-02).
##
## Debug builds with a real window only — Arena spawns it under the same gate
## as F1/F2/F3. The world-space markers (lock line, dash reach, stance points)
## live in Arena._draw; this layer only prints the numbers a playtest needs:
##
##   - which enemy was locked and how far it is,
##   - how far the dash actually travelled and why it stopped,
##   - the three stance offsets around the target,
##   - how many damage segments settled and whether the target survived.
##
## It never touches gameplay state: Arena pushes a plain Dictionary, this panel
## formats it.

const FONT_SIZE := 14
const PANEL_OFFSET := Vector2(18.0, 292.0)

var _label: Label = null
var _state: Dictionary = {}
var _enabled: bool = false


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_label = Label.new()
	_label.position = PANEL_OFFSET
	_label.add_theme_font_size_override("font_size", FONT_SIZE)
	_label.add_theme_color_override("font_color", Color(0.85, 0.95, 1.0, 0.95))
	_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	_label.add_theme_constant_override("outline_size", 4)
	add_child(_label)
	visible = false
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == KEY_F4:
		_enabled = not _enabled
		visible = _enabled
		get_viewport().set_input_as_handled()


## True while the overlay is shown (Arena reads it to draw the world markers).
func is_enabled() -> bool:
	return _enabled


## Replace the readout. Keys are documented in Arena._update_blink_debug_panel.
func push_state(state: Dictionary) -> void:
	_state = state
	_refresh()


func _refresh() -> void:
	if _label == null:
		return
	if _state.is_empty():
		_label.text = "疾影 DEBUG  (F4)\n等待技能发动…"
		return
	if not bool(_state.get("has_target", false)):
		_label.text = "\n".join([
			"疾影 DEBUG  (F4)",
			"目标: 无（空挥 0.6s，无伤害）",
			"规则: 锁定最近的存活敌人；无目标 = 空挥",
		])
		return

	var target_name := String(_state.get("target_name", ""))
	if target_name.is_empty():
		target_name = "已失效/已被击毁"

	var cap_reason := "无截断"
	if bool(_state.get("wall", false)):
		cap_reason = "撞墙截断"
	elif bool(_state.get("capped", false)):
		cap_reason = "上限截断（%.0f px）" % float(_state.get("dash_distance", 0.0))

	var stance := _format_stance(_state)

	var hits: int = int(_state.get("settle_hits", 0))
	var total: float = float(_state.get("settle_damage", 0.0))
	var per: float = 0.0
	if hits > 0:
		per = total / float(hits)

	var settle := "演出中…"
	if bool(_state.get("active", false)):
		settle = "演出中…"
	elif hits > 0:
		settle = "已结算 · 目标存活 ✓"
	else:
		settle = "已结束 · 目标失效/击毁 → 无伤害"

	_label.text = "\n".join([
		"疾影 DEBUG  (F4)",
		"目标: %s   距离 %.0f px" % [target_name,
			float(_state.get("target_distance", 0.0))],
		"冲刺: 实际 %.0f px   落点距目标 %.0f px" % [
			float(_state.get("dash_distance", 0.0)),
			float(_state.get("dash_gap", 0.0))],
		"截断: %s" % cap_reason,
		"站位: %s" % stance,
		"结算: %s" % settle,
		"伤害: %d 段 × %.1f = %.1f" % [hits, per, total],
		"规则: 锁定最近的存活敌人；演出结束目标仍存活才掉 4 段伤害",
	])


## "P1(-60,+60) P2(+60,+60) P3(0,-80)" relative to the target.
func _format_stance(state: Dictionary) -> String:
	var target_pos: Vector2 = state.get("target_pos", Vector2.ZERO)
	var points: Array = state.get("flash_points", [])
	var parts: Array[String] = []
	for i in mini(points.size(), 3):
		var p: Vector2 = points[i]
		var off: Vector2 = p - target_pos
		parts.append("P%d(%+.0f,%+.0f)" % [i + 1, off.x, off.y])
	if parts.is_empty():
		return "—"
	return " ".join(parts)
