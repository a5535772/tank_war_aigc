extends "res://tests/mocks/isolated_gut_test.gd"

## Tank movement math tests (ADR-0009).
##
## Drives the pure step_movement() directly with a config injected, so no scene
## tree / physics server is involved. The 460/1500/1200 numbers are the
## validated vertical-slice feel values carried into TankMovementConfig.

const EPS := 0.5

var _tanks: Array[Tank] = []


func after_each():
	super()
	for t in _tanks:
		if is_instance_valid(t):
			t.free()
	_tanks.clear()


func _tank() -> Tank:
	var t := Tank.new()
	t.test_set_config(TankMovementConfig.new())
	_tanks.append(t)
	return t


func test_combat_loop_suppression_zeroes_move_input_during_level_up():
	var t := _tank()
	var loop := CombatLoop.new()
	t.combat_loop = loop
	assert_eq(t._effective_move(Vector2.RIGHT), Vector2.RIGHT,
		"no suppression → movement passes through")
	# Charging is NOT an input lock (2026-12-01): moving just cancels it.
	loop.update(1.0, true, Vector2.ZERO, 0.0)
	assert_true(loop.is_charging())
	assert_eq(t._effective_move(Vector2.RIGHT), Vector2.RIGHT,
		"charging alone must not suppress movement")
	# The manual level-up action lock DOES suppress input for its window.
	loop.notify_star_pickup()
	loop.update(1.0 / 60.0, true, Vector2(0.0, -1.0), 0.0)
	assert_true(loop.is_action_locked())
	assert_eq(t._effective_move(Vector2.RIGHT), Vector2.ZERO,
		"level-up lock suppresses movement")
	# Lock expires and movement is allowed again.
	loop.update(1.0, false, Vector2.ZERO, 0.0)
	assert_eq(t._effective_move(Vector2.RIGHT), Vector2.RIGHT)
	t.combat_loop = null
	loop.free()


func test_no_input_decelerates_to_stop():
	var t := _tank()
	t.velocity = Vector2(200.0, 0.0)
	t.step_movement(Vector2.ZERO, Vector2.RIGHT, 0.1)
	assert_lt(t.velocity.x, 200.0, "no input must apply brake")
	# Run long enough to come to rest.
	for i in 30:
		t.step_movement(Vector2.ZERO, Vector2.RIGHT, 1.0 / 60.0)
	assert_lt(t.velocity.length(), EPS, "tank must come to a full stop with no input")


func test_input_accelerates_toward_max_speed():
	var t := _tank()
	for i in 60:
		t.step_movement(Vector2.RIGHT, Vector2.RIGHT, 1.0 / 60.0)
	assert_almost_eq(t.velocity.x, 460.0, 1.0, "held input must reach max_speed 460")
	assert_almost_eq(t.velocity.y, 0.0, 0.01, "no lateral velocity when moving straight")


func test_diagonal_input_is_normalized_to_circle():
	# Raw (1,1) input must not yield sqrt(2)*max_speed.
	var t := _tank()
	var diag := Vector2(1.0, 1.0)
	for i in 60:
		t.step_movement(diag, Vector2.RIGHT, 1.0 / 60.0)
	assert_almost_eq(t.velocity.length(), 460.0, 1.0,
		"diagonal input must be normalized to max_speed, not sqrt(2)*max_speed")


func test_turret_aim_independent_of_chassis():
	var t := _tank()
	# Move down but aim up-left: turret must follow aim, not travel.
	var aim := Vector2(-1.0, -1.0).normalized()
	for i in 10:
		t.step_movement(Vector2.DOWN, aim, 1.0 / 60.0)
	assert_almost_eq(t.turret_dir.x, aim.x, 0.001, "turret_dir must track aim x")
	assert_almost_eq(t.turret_dir.y, aim.y, 0.001, "turret_dir must track aim y")


func test_apply_external_force_adds_velocity_per_mass():
	var t := _tank()
	t.apply_external_force(Vector2.RIGHT, 600.0, 100, &"test", false)
	# Force/mass over 0.1s = 600/1 * 0.1 = 60 px/s added.
	t.integrate_external_forces(0.1)
	assert_almost_eq(t.velocity.x, 60.0, 1.0,
		"force/mass * duration must integrate correctly")


func test_apply_external_force_ignores_zero_vector_and_negative():
	var t := _tank()
	t.apply_external_force(Vector2.ZERO, 1000.0, 100, &"test")
	t.apply_external_force(Vector2.RIGHT, -500.0, 100, &"test")
	# Simulate a tick; nothing should have accumulated.
	t.integrate_external_forces(0.1)
	assert_almost_eq(t.velocity.length(), 0.0, 0.001,
		"zero-direction and negative-force calls must be no-ops")


# --- 疾影 forced pose (LOOP-02) ----------------------------------------------

func test_forced_pose_holds_facing_against_travel_heading():
	var t := _tank()
	t.set_forced_pose(Vector2.UP)
	# Residual dash velocity would normally turn the chassis toward the heading.
	t.velocity = Vector2(460.0, 0.0)
	t.step_movement(Vector2.ZERO, t.aim_override, 0.1)
	assert_almost_eq(t.facing.y, -1.0, 0.001,
		"scripted pose must keep the chassis aimed at the target")
	assert_almost_eq(t.turret_dir.y, -1.0, 0.001,
		"turret follows the forced pose, not the input aim")
	assert_true(t.aim_override.length_squared() > 0.0)


func test_clear_forced_pose_restores_input_aim():
	var t := _tank()
	t.set_forced_pose(Vector2.UP)
	t.clear_forced_pose()
	assert_eq(t.aim_override, Vector2.ZERO)
	t.step_movement(Vector2.ZERO, Vector2.RIGHT, 0.1)
	assert_almost_eq(t.turret_dir.x, 1.0, 0.001,
		"after clearing, aim is read from input again")
