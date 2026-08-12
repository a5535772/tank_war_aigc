extends Node2D

## Dev spike for ADR-0014's blocking 4.6.3 verification (HitStopManager).
##
## A square drifts across the screen at constant velocity. During an 85ms full
## freeze its motion stops (physics/sim frozen) and the banner reads FROZEN, then
## it resumes. This proves on 4.6.3 that:
##   1. Engine.time_scale=0 freezes the simulation visibly,
##   2. the manager's wall-clock _process reset restores it (never sticks),
##   3. stronger freeze suppresses a slow request (no trailing 0.8x),
##   4. audio is audible during freeze — play the Duang SFX in phase 3 here.
##
## Controls:
##   SPACE            request FULL_FREEZE 85ms
##   R                request GLOBAL_SLOW 60ms
##   SPACE then R     freeze-suppresses-slow (no trailing slow after clear)
##   hold an arrow    move the square faster to see freeze contrast

var _block: ColorRect
var _label: Label
var _velocity: Vector2 = Vector2(220.0, 90.0)
var _elapsed: float = 0.0


func _ready() -> void:
	# Background.
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.07, 0.10)
	bg.size = Vector2(1280, 720)
	bg.position = Vector2(-640, -360)
	add_child(bg)

	_block = ColorRect.new()
	_block.color = Color(1.0, 0.35, 0.2)
	_block.size = Vector2(56, 56)
	_block.position = Vector2(-28, -28)
	add_child(_block)

	_label = Label.new()
	_label.position = Vector2(-620, -350)
	_label.add_theme_font_size_override("font_size", 24)
	_label.add_theme_color_override("font_color", Color.WHITE)
	add_child(_label)

	HitStopManager.hitstop_applied.connect(_on_hitstop_applied)
	HitStopManager.hitstop_cleared.connect(_on_hitstop_cleared)


func _process(delta: float) -> void:
	# _process ticks even at time_scale=0; use it for the banner and bounce.
	_elapsed += delta
	var dir: Vector2 = Vector2(
		Input.get_axis("ui_left", "ui_right"),
		Input.get_axis("ui_up", "ui_down")
	)
	_block.position += (_velocity + dir * 260.0) * delta
	# Wrap around the viewport.
	if _block.position.x > 640:
		_block.position.x = -640
	elif _block.position.x < -640:
		_block.position.x = 640
	if _block.position.y > 360:
		_block.position.y = -360
	elif _block.position.y < -360:
		_block.position.y = 360

	var state_text := "RUNNING (time_scale=1.0)"
	if Engine.time_scale == 0.0:
		state_text = "FROZEN (time_scale=0.0) — wall-clock reset pending"
	elif Engine.time_scale < 1.0:
		state_text = "SLOW (time_scale=%.1f)" % Engine.time_scale
	_label.text = "SPACE = 85ms full freeze\nR = 60ms slow (0.8x)\nSPACE then R = freeze suppresses slow\n%s" % state_text


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_accept"):
		HitStopManager.request_hitstop(HitStopManager.Tier.FULL_FREEZE, 85)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_R:
		HitStopManager.request_hitstop(HitStopManager.Tier.GLOBAL_SLOW, 60)


func _on_hitstop_applied(tier: int, duration_ms: int) -> void:
	var name := "FULL_FREEZE" if tier == HitStopManager.Tier.FULL_FREEZE else "GLOBAL_SLOW"
	print("[hitstop_spike] applied %s for %dms" % [name, duration_ms])


func _on_hitstop_cleared() -> void:
	print("[hitstop_spike] cleared — time_scale restored to 1.0")
