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


func _joy(button: int, pressed: bool) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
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


# --- Combat Loop v2 charge mapping (GDD §3.2, LOOP-01) -----------------------

func test_q_key_maps_to_combat_charge_action():
	InputReader.inject_event(_key(KEY_Q, true))
	_publish()
	var bs: ButtonState = InputReader.get_frame(0).buttons[InputReader.ACT_COMBAT_CHARGE]
	assert_true(bs.pressed, "Q must drive the Combat Loop charge action")
	assert_true(bs.just_pressed)
	InputReader.inject_event(_key(KEY_Q, false))
	_publish()
	var bs2: ButtonState = InputReader.get_frame(0).buttons[InputReader.ACT_COMBAT_CHARGE]
	assert_false(bs2.pressed)
	assert_true(bs2.just_released)


func test_q_key_does_not_touch_move_or_laser_actions():
	InputReader.inject_event(_key(KEY_Q, true))
	_publish()
	var f: PlayerInputFrame = InputReader.get_frame(0)
	assert_eq(f.move, Vector2.ZERO, "Q is not a movement key")
	assert_false((f.buttons[InputReader.ACT_CHARGE] as ButtonState).pressed,
		"Q must not fire the RMB laser charge action")


func test_right_mouse_button_still_maps_to_laser_not_combat_charge():
	InputReader.inject_event(_mouse(MOUSE_BUTTON_RIGHT, true))
	_publish()
	var f: PlayerInputFrame = InputReader.get_frame(0)
	assert_true((f.buttons[InputReader.ACT_CHARGE] as ButtonState).pressed,
		"RMB laser mapping is unchanged")
	assert_false((f.buttons[InputReader.ACT_COMBAT_CHARGE] as ButtonState).pressed,
		"RMB must not charge the Combat Loop bar")


# --- CTRL-02: gamepad sticks ------------------------------------------------

func test_left_stick_moves_the_tank():
	InputReader.set_mock_sticks(Vector2(0.8, 0.0), Vector2.ZERO)
	_publish()
	var f := InputReader.get_frame(0)
	assert_almost_eq(f.move.x, 0.8, 0.001, "left stick X drives movement")
	assert_almost_eq(f.move.y, 0.0, 0.001)


func test_left_stick_movement_is_normalized_when_it_overshoots():
	InputReader.set_mock_sticks(Vector2(1.0, 1.0), Vector2.ZERO)
	_publish()
	var f := InputReader.get_frame(0)
	assert_almost_eq(f.move.length(), 1.0, 0.001, "diagonal stick is normalized")


func test_right_stick_aims_and_holds_fire():
	InputReader.set_mock_sticks(Vector2.ZERO, Vector2(1.0, 0.0))
	_publish()
	var f := InputReader.get_frame(0)
	assert_true(f.has_aim, "right stick supplies aim")
	assert_almost_eq(f.aim_direction.x, 1.0, 0.001)
	var fire := f.buttons[InputReader.ACT_FIRE] as ButtonState
	assert_true(fire.pressed, "right stick holds fire")
	assert_true(fire.just_pressed, "first stick tick reports just_pressed")

	# Held: pressed stays, edge clears.
	_publish()
	var fire2 := InputReader.get_frame(0).buttons[InputReader.ACT_FIRE] as ButtonState
	assert_true(fire2.pressed)
	assert_false(fire2.just_pressed)

	# Released: fire drops with a release edge.
	InputReader.set_mock_sticks(Vector2.ZERO, Vector2.ZERO)
	_publish()
	var fire3 := InputReader.get_frame(0).buttons[InputReader.ACT_FIRE] as ButtonState
	assert_false(fire3.pressed, "releasing the stick stops fire")
	assert_true(fire3.just_released)


func test_stick_aim_stays_after_release():
	InputReader.set_mock_sticks(Vector2.ZERO, Vector2(0.0, -1.0))
	_publish()
	assert_almost_eq(InputReader.get_frame(0).aim_direction.y, -1.0, 0.001)
	InputReader.set_mock_sticks(Vector2.ZERO, Vector2.ZERO)
	_publish()
	assert_almost_eq(InputReader.get_frame(0).aim_direction.y, -1.0, 0.001,
		"releasing the stick keeps the last stick aim, not the mouse cursor")


func test_gamepad_rb_maps_to_duang():
	InputReader.inject_event(_joy(JOY_BUTTON_RIGHT_SHOULDER, true))
	_publish()
	var duang := InputReader.get_frame(0).buttons[InputReader.ACT_DUANG] as ButtonState
	assert_true(duang.pressed, "RB must drive the Duang action")
	InputReader.inject_event(_joy(JOY_BUTTON_RIGHT_SHOULDER, false))
	_publish()
	assert_false((InputReader.get_frame(0).buttons[InputReader.ACT_DUANG] as ButtonState).pressed)


func test_gamepad_face_buttons_do_not_duang():
	# The face buttons stay free for CTRL-02's twin-stick layout.
	InputReader.inject_event(_joy(JOY_BUTTON_B, true))
	_publish()
	assert_false((InputReader.get_frame(0).buttons[InputReader.ACT_DUANG] as ButtonState).pressed,
		"B is not Duang any more")


func test_left_shoulder_maps_to_combat_charge_action():
	InputReader.inject_event(_joy(JOY_BUTTON_LEFT_SHOULDER, true))
	_publish()
	var bs: ButtonState = InputReader.get_frame(0).buttons[InputReader.ACT_COMBAT_CHARGE]
	assert_true(bs.pressed, "LB must drive the Combat Loop charge action (gamepad)")
	InputReader.inject_event(_joy(JOY_BUTTON_LEFT_SHOULDER, false))
	_publish()
	var bs2: ButtonState = InputReader.get_frame(0).buttons[InputReader.ACT_COMBAT_CHARGE]
	assert_false(bs2.pressed, "LB release must clear the charge action")
