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
	_frame.move = _move_held if _move_held.length() <= 1.0 else _move_held.normalized()

	# Aim: world mouse position relative to the registered aim source.
	if _aim_source != null and is_instance_valid(_aim_source):
		var mouse_world: Vector2 = _aim_source.get_global_mouse_position()
		var origin: Vector2 = _aim_source.global_position
		var to_mouse: Vector2 = mouse_world - origin
		if to_mouse.length_squared() > 0.001:
			_frame.aim_direction = to_mouse.normalized()
			_has_aim = true
	_frame.has_aim = _has_aim

	# Build button snapshot, then clear edges for next tick.
	_frame.buttons.clear()
	for action in [ACT_FIRE, ACT_CHARGE, ACT_DUANG, ACT_COMBAT_CHARGE]:
		var bs := ButtonState.new()
		bs.pressed = bool(_held.get(action, false))
		bs.just_pressed = _pressed_edges.has(action)
		bs.just_released = _released_edges.has(action)
		_frame.buttons[action] = bs
	_pressed_edges.clear()
	_released_edges.clear()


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
	elif event is InputEventJoypadButton:
		# Combat Loop v2 charge (GDD §3.2): LB hold charges the energy bar. Only
		# the charge action maps to a pad button in this phase; movement/aim pads
		# land with CTRL-02.
		var jb: InputEventJoypadButton = event
		if jb.button_index == JOY_BUTTON_LEFT_SHOULDER:
			if jb.pressed:
				_press(ACT_COMBAT_CHARGE)
			else:
				_release(ACT_COMBAT_CHARGE)
