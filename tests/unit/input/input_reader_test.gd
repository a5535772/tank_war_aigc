extends "res://tests/mocks/isolated_gut_test.gd"

## InputReader tests (ADR-0002), phase-1 single-player scope.
##
## Events are injected through inject_event() (the same path _input uses) and the
## frame is published by calling the reader's -100 _physics_process directly.
## No real hardware / Godot Input singleton needed.

func _key(code: int, pressed: bool) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.pressed = pressed
	return e


func _mouse(button: int, pressed: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = button
	e.pressed = pressed
	return e


func _publish(delta: float = 1.0 / 60.0) -> void:
	InputReader._physics_process(delta)


func test_wasd_movement_published_in_frame():
	InputReader.inject_event(_key(KEY_D, true))
	InputReader.inject_event(_key(KEY_W, true))
	_publish()
	var f: PlayerInputFrame = InputReader.get_frame(0)
	assert_gt(f.move.x, 0.0, "D must produce +x move")
	assert_lt(f.move.y, 0.0, "W must produce -y move")
	assert_almost_eq(f.move.length(), 1.0, 0.001, "diagonal must be normalized to unit length")


func test_fire_button_press_edge_lasts_one_tick():
	InputReader.inject_event(_mouse(MOUSE_BUTTON_LEFT, true))
	_publish()
	var f: PlayerInputFrame = InputReader.get_frame(0)
	var bs: ButtonState = f.buttons[InputReader.ACT_FIRE]
	assert_true(bs.pressed, "fire must be pressed while held")
	assert_true(bs.just_pressed, "first held tick must report just_pressed")

	# Held (no new event) on the next tick: still pressed, edge cleared.
	_publish()
	var f2: PlayerInputFrame = InputReader.get_frame(0)
	var bs2: ButtonState = f2.buttons[InputReader.ACT_FIRE]
	assert_true(bs2.pressed, "fire stays pressed while held")
	assert_false(bs2.just_pressed, "just_pressed must clear after one tick")


func test_fire_release_edge():
	InputReader.inject_event(_mouse(MOUSE_BUTTON_LEFT, true))
	_publish()
	InputReader.inject_event(_mouse(MOUSE_BUTTON_LEFT, false))
	_publish()
	var f: PlayerInputFrame = InputReader.get_frame(0)
	var bs: ButtonState = f.buttons[InputReader.ACT_FIRE]
	assert_false(bs.pressed, "fire must be released")
	assert_true(bs.just_released, "release tick must report just_released")

	_publish()
	var bs2: ButtonState = InputReader.get_frame(0).buttons[InputReader.ACT_FIRE]
	assert_false(bs2.just_released, "just_released must clear after one tick")


func test_press_and_release_between_ticks_not_lost():
	# A full click within one render interval: both edges must survive.
	InputReader.inject_event(_mouse(MOUSE_BUTTON_LEFT, true))
	InputReader.inject_event(_mouse(MOUSE_BUTTON_LEFT, false))
	_publish()
	var f: PlayerInputFrame = InputReader.get_frame(0)
	var bs: ButtonState = f.buttons[InputReader.ACT_FIRE]
	assert_false(bs.pressed, "released before tick -> not held")
	assert_true(bs.just_pressed, "press edge must not be lost between ticks")
	assert_true(bs.just_released, "release edge must not be lost between ticks")


func test_duang_space_maps_to_action():
	InputReader.inject_event(_key(KEY_SPACE, true))
	_publish()
	var bs: ButtonState = InputReader.get_frame(0).buttons[InputReader.ACT_DUANG]
	assert_true(bs.pressed, "space must drive the duang action")


func test_frame_version_increments_each_publish():
	_publish()
	var v1: int = InputReader.get_frame(0).frame_version
	_publish()
	var v2: int = InputReader.get_frame(0).frame_version
	assert_eq(v2, v1 + 1, "frame_version must increment each published tick")


func test_unknown_slot_returns_neutral_frame():
	var f: PlayerInputFrame = InputReader.get_frame(1)
	assert_eq(f.player_slot, 1, "unknown slot returns a neutral frame, not null/crash")
	assert_eq(f.move, Vector2.ZERO)
