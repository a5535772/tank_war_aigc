extends "res://tests/mocks/isolated_gut_test.gd"

## WaveManager unit tests (wave-system vertical slice).
##
## Drives the manager with a fake clock (call _process manually) so no scene
## tree timers are needed. Covers: setup, pre-wave delay, spawn emission with
## counts/types, wave advance on all-killed, all_waves_completed, and the
## is_all_waves_spawned query used by the Arena win condition.

var _manager: WaveManager = null
var _spawns: Array = []
var _wave_starts: Array = []
var _wave_completes: Array = []
var _all_done: int = 0


func before_each() -> void:
	super()
	_manager = WaveManager.new()
	add_child(_manager)
	_spawns = []
	_wave_starts = []
	_wave_completes = []
	_all_done = 0
	_manager.spawn_requested.connect(_on_spawn)
	_manager.wave_started.connect(_on_wave_started)
	_manager.wave_completed.connect(_on_wave_completed)
	_manager.all_waves_completed.connect(_on_all_done)


func _on_wave_started(idx: int, total: int) -> void:
	_wave_starts.append([idx, total])


func _on_wave_completed(idx: int) -> void:
	_wave_completes.append(idx)


func _on_all_done() -> void:
	_all_done += 1


func after_each() -> void:
	if is_instance_valid(_manager):
		_manager.free()
	super()


func _on_spawn(enemy_type: StringName, pos: Vector2) -> void:
	_spawns.append([enemy_type, pos])


func _waves_1() -> Array[WaveDefinition]:
	var w := WaveDefinition.new()
	w.wave_number = 1
	w.turret_count = 2
	w.tank_count = 1
	w.spawn_delay = 0.5
	w.pre_wave_delay = 1.0
	return [w]


func _waves_3() -> Array[WaveDefinition]:
	var a := WaveDefinition.new()
	a.wave_number = 1
	a.turret_count = 1
	a.tank_count = 0
	a.spawn_delay = 0.1
	a.pre_wave_delay = 1.0
	var b := WaveDefinition.new()
	b.wave_number = 2
	b.turret_count = 1
	b.tank_count = 1
	b.spawn_delay = 0.1
	b.pre_wave_delay = 2.0
	var c := WaveDefinition.new()
	c.wave_number = 3
	c.turret_count = 0
	c.tank_count = 1
	c.spawn_delay = 0.1
	c.pre_wave_delay = 2.0
	return [a, b, c]


func _tick(seconds: float, steps: int = 10) -> void:
	var d := seconds / float(steps)
	for i in steps:
		_manager._process(d)


func test_setup_clears_state() -> void:
	_manager.setup(_waves_1(), [Vector2.ZERO])
	assert_eq(_manager.get_current_wave_index(), -1)
	assert_eq(_manager.get_total_waves(), 1)
	assert_false(_manager.is_all_waves_spawned())


func test_get_wave_definition_returns_configured_definition() -> void:
	var waves := _waves_3()
	_manager.setup(waves, [Vector2.ZERO])
	assert_eq(_manager.get_wave_definition(0), waves[0])
	assert_eq(_manager.get_wave_definition(2), waves[2])
	assert_null(_manager.get_wave_definition(3),
		"out-of-range index must return null")
	assert_null(_manager.get_wave_definition(-1),
		"negative index must return null")


func test_start_emits_wave_started_after_pre_wave_delay() -> void:
	_manager.setup(_waves_1(), [Vector2(10, 0)])
	_manager.start()
	# Before pre_wave_delay elapses: no spawns, but wave_started already fired
	# (we emit it at the start of the pre-wave beat for the banner).
	assert_eq(_wave_starts.size(), 1, "wave_started must fire at start()")
	_tick(0.5)
	assert_eq(_spawns.size(), 0, "no spawns before pre_wave_delay")
	# pre_wave_delay(1.0) + gaps(0.5 + 0.5) = 2.0s for all 3 enemies.
	_tick(2.0)
	assert_eq(_spawns.size(), 3, "all 3 enemies must spawn after pre_wave_delay + gaps")


func test_spawn_types_match_wave_definition() -> void:
	_manager.setup(_waves_1(), [Vector2(5, 5)])
	_manager.start()
	_tick(3.0)
	var turrets := 0
	var tanks := 0
	for s in _spawns:
		if s[0] == &"turret":
			turrets += 1
		elif s[0] == &"tank":
			tanks += 1
	assert_eq(turrets, 2, "wave has 2 turrets")
	assert_eq(tanks, 1, "wave has 1 tank")


func test_bomber_count_spawns_bomber_type() -> void:
	var w := WaveDefinition.new()
	w.wave_number = 1
	w.turret_count = 1
	w.tank_count = 0
	w.bomber_count = 2
	w.spawn_delay = 0.1
	w.pre_wave_delay = 0.0
	_manager.setup([w], [Vector2(5, 5)])
	_manager.start()
	_tick(2.0)
	var turrets := 0
	var tanks := 0
	var bombers := 0
	for s in _spawns:
		match s[0]:
			&"turret": turrets += 1
			&"tank": tanks += 1
			&"bomber": bombers += 1
	assert_eq(turrets, 1, "wave has 1 turret")
	assert_eq(tanks, 0, "wave has 0 tanks")
	assert_eq(bombers, 2, "wave has 2 bombers")
	assert_eq(w.total_enemies(), 3, "total_enemies must include bombers")


func test_spawn_positions_come_from_points_list() -> void:
	var points: Array[Vector2] = [Vector2(100, 0), Vector2(0, 100), Vector2(-100, 0)]
	_manager.setup(_waves_1(), points)
	_manager.start()
	_tick(3.0)
	for s in _spawns:
		var p: Vector2 = s[1]
		var found := false
		for q in points:
			if p.distance_to(q) < 0.01:
				found = true
				break
		assert_true(found, "spawn position must be one of the configured points")


func test_notify_killed_advances_wave_when_all_dead() -> void:
	_manager.setup(_waves_3(), [Vector2.ZERO])
	_manager.start()
	_tick(2.0)  # wave 1: 1 turret spawns
	assert_eq(_manager.get_current_wave_index(), 0)
	_manager.notify_enemy_killed()
	_tick(3.5)  # wave 2 pre-delay (2s) + spawns (0.1s*2)
	assert_eq(_manager.get_current_wave_index(), 1,
		"wave must advance after every enemy of wave 1 is killed")
	assert_eq(_wave_completes.size(), 1)


func test_all_waves_completed_emits_after_last_wave_cleared() -> void:
	_manager.setup(_waves_3(), [Vector2.ZERO])
	_manager.start()
	# Run through all 3 waves, killing all as they spawn.
	for wave in 3:
		_tick(3.0)
		var count := 0
		match wave:
			0: count = 1
			1: count = 2
			2: count = 1
		for k in count:
			_manager.notify_enemy_killed()
	assert_eq(_all_done, 1, "all_waves_completed must fire exactly once")
	assert_eq(_manager._test_get_state(), WaveManager.State.ALL_DONE)


func test_is_all_waves_spawned_true_only_after_last_wave_begins_spawning() -> void:
	_manager.setup(_waves_3(), [Vector2.ZERO])
	_manager.start()
	_tick(2.0)  # wave 1 spawning
	assert_false(_manager.is_all_waves_spawned(),
		"not all-spawned during wave 1")
	# Finish wave 1.
	_manager.notify_enemy_killed()
	_tick(3.5)  # wave 2
	assert_false(_manager.is_all_waves_spawned(),
		"not all-spawned during wave 2")
	for k in 2:
		_manager.notify_enemy_killed()
	_tick(3.5)  # wave 3 (final) starts spawning
	# Need to tick long enough for the single tank spawn to fire.
	_tick(1.0)
	assert_true(_manager.is_all_waves_spawned(),
		"all-spawned once the final wave has emitted all its spawns")


func test_is_all_waves_spawned_false_during_final_wave_gap() -> void:
	# Regression: after the second-to-last wave is cleared, the manager is in
	# BETWEEN_WAVES — the final wave's _current_wave is already the last index
	# and _pending_spawns is empty, but the final wave hasn't begun spawning.
	# is_all_waves_spawned() must NOT report true here, or the Arena fires the
	# win early and then the final wave spawns on top of "AREA CLEARED".
	_manager.setup(_waves_3(), [Vector2.ZERO])
	_manager.start()
	_tick(2.0)  # wave 1 spawns
	_manager.notify_enemy_killed()
	_tick(3.5)  # wave 2 spawns (2 enemies)
	for k in 2:
		_manager.notify_enemy_killed()
	# Final wave (index 2) is now in its pre-wave gap.
	assert_eq(_manager.get_current_wave_index(), 2)
	assert_eq(_manager._test_get_state(), WaveManager.State.BETWEEN_WAVES)
	assert_false(_manager.is_all_waves_spawned(),
		"not all-spawned while the final wave is still in its pre-wave gap")


func test_start_with_no_waves_completes_immediately() -> void:
	_manager.setup([], [])
	_manager.start()
	assert_eq(_all_done, 1, "empty wave set must complete immediately")
	assert_eq(_manager._test_get_state(), WaveManager.State.ALL_DONE)


func test_partial_kills_dont_advance_wave() -> void:
	# Wave 1 has 3 enemies; killing only 2 must not advance.
	_manager.setup(_waves_1(), [Vector2.ZERO])
	_manager.start()
	_tick(2.0)
	_manager.notify_enemy_killed()
	_manager.notify_enemy_killed()
	_tick(1.0)
	assert_eq(_wave_completes.size(), 0,
		"wave must not complete until every enemy is killed")
	assert_eq(_manager.get_current_wave_index(), 0)
