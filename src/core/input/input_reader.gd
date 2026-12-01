extends Node

## Minimal InputReader autoload (ADR-0002, Accepted).
##
## Phase 1 scope: single player (slot 0), keyboard + mouse, GAMEPLAY context.
## It collects raw events in _input(), accumulates them across the render frame,
## and publishes one immutable PlayerInputFrame at process_physics_priority = -100
## (before all default-priority gameplay nodes). This guarantees gameplay at
## priority 0 sees the current tick's frame with <= one tick latency.
##
## Grown later (not phase 1): per-slot device ownership for P2 gamepad, object
## pooling, rebinding, hot-plug, context gating, semantic UI signals. The public
## seam (get_frame / inject_event / _test_reset) already matches the ADR so
## downstream code does not change when those land.

enum InputContext { GAMEPLAY, MENU }

const ACT_FIRE := &"fire_primary"
const ACT_CHARGE := &"charge_weapon"
const ACT_DUANG := &"duang"
## Combat Loop v2 energy charge (GDD §3.2): keyboard Q hold / gamepad LB hold.
## Kept separate from ACT_CHARGE so the existing RMB laser mapping is untouched.
const ACT_COMBAT_CHARGE := &"combat_charge"

# Physical-key -> movement axis.
const _MOVE_KEYS := {
	KEY_W: Vector2(0.0, -1.0),
	KEY_S: Vector2(0.0, 1.0),
	KEY_A: Vector2(-1.0, 0.0),
	KEY_D: Vector2(1.0, 0.0),
}

## Gamepad slot -> device id. P1 owns pad 0; P2 arrives with the co-op input work.
const _PAD_SLOT_DEVICE := {0: 0}
## Left stick below this is treated as centred.
const PAD_MOVE_DEADZONE := 0.2
## Right stick must exceed this to aim (and hold-fire) like a twin-stick game.
const PAD_AIM_DEADZONE := 0.3

## Aim ownership: the mouse drives aim until the right stick moves; after that
## the stick drives aim and releasing it keeps the last stick aim (no snap back
## to the mouse cursor).
const AIM_MOUSE := 0
const AIM_STICK := 1

var _move_held: Vector2 = Vector2.ZERO
var _held: Dictionary = {}                # StringName action -> bool
var _pressed_edges: Array[StringName] = []
var _released_edges: Array[StringName] = []

var _frame: PlayerInputFrame = null
var _frame_version: int = 0

# Aim source (the player's Tank, a Node2D). Registered by gameplay. InputReader
# reads its get_global_mouse_position() and global_position at -100 to compute a
# world-space aim direction (1-frame origin lag at 60 FPS — imperceptible).
var _aim_source: Node2D = null
var _aim_accum: Vector2 = Vector2.ZERO
var _has_aim: bool = false
var _aim_mode: int = AIM_MOUSE

# Gamepad state sampled each tick (sticks are axes, not events).
var _pad_move: Vector2 = Vector2.ZERO
var _pad_fire: bool = false
var _pad_fire_prev: bool = false
var _pad_aim: Vector2 = Vector2.ZERO

# Test seam: drive sticks without the Godot Input singleton.
var _use_test_sticks: bool = false
var _test_left_stick: Vector2 = Vector2.ZERO
var _test_right_stick: Vector2 = Vector2.ZERO


func _ready() -> void:
	# Rule 25: must not read config before ConfigCatalog finishes loading.
	if not ConfigCatalog.is_ready():
		await ConfigCatalog.ready_completed
	process_physics_priority = -100
	_frame = PlayerInputFrame.new()
	_frame.player_slot = 0
	_frame.context = InputContext.GAMEPLAY


func _input(event: InputEvent) -> void:
	# Feed through the same inject path so real and injected events are handled
	# identically (and tests can drive the reader without the engine singleton).
	# NOTE: do NOT reset held keys on mouse motion — focus-loss handling lives in
	# _notification(); resetting here would drop WASD every time the mouse moves
	# in VISIBLE mode, causing keyboard/mouse conflict.
	_digest(event)


func _notification(what: int) -> void:
	# Window focus lost / game paused externally: drop held keys so movement
	# can't get stuck. WM_* constants differ across Godot 4 builds; match on
	# the documented focus-loss ids.
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			_reset_held()


## Publish the frame at the START of each fixed tick (priority -100).
func _physics_process(_delta: float) -> void:
	if _frame == null:
		return
	_frame_version += 1
	_frame.frame_version = _frame_version

	# Movement: keyboard + left stick + D-pad, normalized only if it overshoots.
	var pad_device: int = _pad_device(0)
	_pad_move = _read_pad_move(pad_device)
	var move: Vector2 = _move_held + _pad_move
	_frame.move = move if move.length() <= 1.0 else move.normalized()

	# Aim / fire: the right stick is twin-stick aim + hold-fire. It takes over
	# aim ownership the moment it moves and keeps it after release (no snap back
	# to the mouse cursor). With no stick input, the mouse drives aim.
	_pad_aim = _stick_vector(pad_device, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y,
		_test_right_stick, _use_test_sticks)
	if _pad_aim.length() >= PAD_AIM_DEADZONE:
		_aim_mode = AIM_STICK
		_frame.aim_direction = _pad_aim.normalized()
		_has_aim = true
		_pad_fire = true
	else:
		_pad_fire = false
	if _aim_mode == AIM_MOUSE and _aim_source != null \
			and is_instance_valid(_aim_source):
		var mouse_world: Vector2 = _aim_source.get_global_mouse_position()
		var origin: Vector2 = _aim_source.global_position
		var to_mouse: Vector2 = mouse_world - origin
		if to_mouse.length_squared() > 0.001:
			_frame.aim_direction = to_mouse.normalized()
			_has_aim = true
	_frame.has_aim = _has_aim

	# Build button snapshot, then clear edges for next tick. Right-stick fire is
	# OR-ed with the mouse-fire held state and gets its own press/release edges.
	_frame.buttons.clear()
	for action in [ACT_FIRE, ACT_CHARGE, ACT_DUANG, ACT_COMBAT_CHARGE]:
		var pad_pressed: bool = action == ACT_FIRE and _pad_fire
		var pad_press_edge: bool = action == ACT_FIRE and _pad_fire and not _pad_fire_prev
		var pad_release_edge: bool = action == ACT_FIRE and not _pad_fire and _pad_fire_prev
		var bs := ButtonState.new()
		bs.pressed = bool(_held.get(action, false)) or pad_pressed
		bs.just_pressed = _pressed_edges.has(action) or pad_press_edge
		bs.just_released = _released_edges.has(action) or pad_release_edge
		_frame.buttons[action] = bs
	_pressed_edges.clear()
	_released_edges.clear()
	_pad_fire_prev = _pad_fire


## Returns the current tick's frame for [player_slot].
func get_frame(player_slot: int) -> PlayerInputFrame:
	# Phase 1 only supports slot 0; return a neutral empty frame for unknown
	# slots rather than crashing (P2 lands with the co-op input work).
	if player_slot != 0 or _frame == null:
		var empty := PlayerInputFrame.new()
		empty.player_slot = player_slot
		empty.context = InputContext.GAMEPLAY
		return empty
	return _frame


## Register the player's world node so mouse aim can be resolved in world space.
## Pass null to clear.
func register_aim_source(node: Node2D) -> void:
	_aim_source = node


## Test seam: inject a raw input event (bypasses the Godot Input singleton).
func inject_event(event: InputEvent, _player_slot_override: int = -1) -> void:
	_digest(event)


## Test seam: inject a monotonic clock (phase 1 has no timed input logic; kept
## for ADR-0002 parity / future edge-debounce work).
func set_mock_clock(_time_seconds: float) -> void:
	pass


## Test seam (TR-test-004): reset all per-player state.
func _test_reset() -> void:
	_move_held = Vector2.ZERO
	_held.clear()
	_pressed_edges.clear()
	_released_edges.clear()
	_aim_source = null
	_aim_accum = Vector2.ZERO
	_has_aim = false
	_aim_mode = AIM_MOUSE
	_pad_move = Vector2.ZERO
	_pad_aim = Vector2.ZERO
	_pad_fire = false
	_pad_fire_prev = false
	_use_test_sticks = false
	_test_left_stick = Vector2.ZERO
	_test_right_stick = Vector2.ZERO
	_frame_version = 0
	if _frame != null:
		_frame.frame_version = 0
		_frame.move = Vector2.ZERO
		_frame.aim_direction = Vector2.RIGHT
		_frame.has_aim = false
		_frame.buttons.clear()


func request_context_change(_new_context: int) -> void:
	# Context gating lands with the menu/pause system (Phase: UI). Phase 1 is
	# always GAMEPLAY.
	pass


## Drop all held movement/button state. Used when the window loses focus so a
## stuck key can't leave the tank moving forever.
func _reset_held() -> void:
	_move_held = Vector2.ZERO
	_held.clear()
	_pressed_edges.clear()
	_released_edges.clear()
	_pad_move = Vector2.ZERO
	_pad_aim = Vector2.ZERO
	_pad_fire = false
	_pad_fire_prev = false


## Test seam: drive the sticks without the Godot Input singleton.
func set_mock_sticks(left_stick: Vector2, right_stick: Vector2) -> void:
	_test_left_stick = left_stick
	_test_right_stick = right_stick
	_use_test_sticks = true


## Gamepad slot -> connected device id (or -1). P1 takes the first pad; P2 slots
## arrive with the co-op input work.
func _pad_device(slot: int) -> int:
	var pads: Array = Input.get_connected_joypads()
	if slot < pads.size():
		return int(pads[slot])
	return -1


## Left stick + D-pad, deadzoned. Test sticks bypass the D-pad path.
func _read_pad_move(device: int) -> Vector2:
	var stick := _stick_vector(device, JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y,
		_test_left_stick, _use_test_sticks)
	var dpad := Vector2.ZERO
	if not _use_test_sticks and device >= 0:
		if Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_LEFT):
			dpad.x -= 1.0
		if Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_RIGHT):
			dpad.x += 1.0
		if Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_UP):
			dpad.y -= 1.0
		if Input.is_joy_button_pressed(device, JOY_BUTTON_DPAD_DOWN):
			dpad.y += 1.0
	var out: Vector2 = stick + dpad
	return out if out.length() >= PAD_MOVE_DEADZONE else Vector2.ZERO


func _stick_vector(device: int, axis_x: int, axis_y: int,
		test_value: Vector2, use_test: bool) -> Vector2:
	if use_test:
		return test_value
	if device < 0 or not Input.get_connected_joypads().has(device):
		return Vector2.ZERO
	return Vector2(Input.get_joy_axis(device, axis_x),
		Input.get_joy_axis(device, axis_y))


# ---------------------------------------------------------------------------

func _press(action: StringName) -> void:
	if not bool(_held.get(action, false)):
		_pressed_edges.append(action)
	_held[action] = true


func _release(action: StringName) -> void:
	if bool(_held.get(action, false)):
		_released_edges.append(action)
	_held[action] = false


func _digest(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_event: InputEventKey = event
		if _MOVE_KEYS.has(key_event.physical_keycode):
			var dir: Vector2 = _MOVE_KEYS[key_event.physical_keycode]
			if key_event.pressed and not key_event.echo:
				_move_held += dir
			elif not key_event.pressed:
				_move_held -= dir
		elif key_event.physical_keycode == KEY_SPACE:
			if key_event.pressed and not key_event.echo:
				_press(ACT_DUANG)
			elif not key_event.pressed:
				_release(ACT_DUANG)
		elif key_event.physical_keycode == KEY_Q:
			if key_event.pressed and not key_event.echo:
				_press(ACT_COMBAT_CHARGE)
			elif not key_event.pressed:
				_release(ACT_COMBAT_CHARGE)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed: _press(ACT_FIRE)
				else: _release(ACT_FIRE)
			MOUSE_BUTTON_RIGHT:
				if mb.pressed: _press(ACT_CHARGE)
				else: _release(ACT_CHARGE)
	elif event is InputEventMouseMotion:
		# Mouse movement takes aim ownership back from the right stick.
		_aim_mode = AIM_MOUSE
	elif event is InputEventJoypadButton:
		var jb: InputEventJoypadButton = event
		match jb.button_index:
			JOY_BUTTON_LEFT_SHOULDER:
				# Combat Loop v2 charge (GDD §3.2): LB hold charges the bar.
				if jb.pressed:
					_press(ACT_COMBAT_CHARGE)
				else:
					_release(ACT_COMBAT_CHARGE)
			JOY_BUTTON_RIGHT_SHOULDER:
				# Duang on RB (2026-12-01): keeps the face buttons free for the
				# twin-stick layout and makes 破军 a natural LB + RB.
				if jb.pressed:
					_press(ACT_DUANG)
				else:
					_release(ACT_DUANG)
