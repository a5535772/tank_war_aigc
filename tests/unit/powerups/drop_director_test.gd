extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for PowerupDirector drop-source decisions (#14, M2 story 4).
##
## The director subscribes to CombatEventBus.combat_entity_died (enemy/player
## deaths) and explosion_detonated (barrel chains) directly, and receives wave
## clears via on_wave_cleared() from Arena. It DECIDES kind+position and emits
## pickup_spawn_requested — Arena owns instantiation and placement. All rolls
## use the injected scripted RNG for deterministic edge coverage (F-3).
##
## ADR-0016: no duplicate Arena enemy_killed signal — the bus DamageEvent
## already carries feedback_profile / is_player_target / hit_position.

const ExplosionEventScript := preload("res://src/gameplay/explosions/explosion_event.gd")
const PickupConfigScript := preload("res://src/gameplay/powerups/pickup_config.gd")

const PROFILE_AIRSTRIKE := 5
const WAVE_INDEX_0BASED := 0

var _requests: Array = []
var _cb: Callable


func before_each() -> void:
	super()
	PowerupDirector._test_reset()
	PowerupDirector.process_mode = Node.PROCESS_MODE_DISABLED
	PowerupDirector.test_set_star_level(0)
	_requests.clear()
	_cb = Callable(self, "_on_spawn_requested")
	PowerupDirector.pickup_spawn_requested.connect(_cb)


func after_each() -> void:
	if PowerupDirector.pickup_spawn_requested.is_connected(_cb):
		PowerupDirector.pickup_spawn_requested.disconnect(_cb)
	PowerupDirector._test_reset()
	PowerupDirector.process_mode = Node.PROCESS_MODE_INHERIT
	super()


func _on_spawn_requested(kind: int, pos: Vector2, is_wave_clear: bool) -> void:
	_requests.append({"kind": kind, "pos": pos, "wave": is_wave_clear})


class _ScriptedRng extends RefCounted:
	var values: Array[float] = []

	func randf() -> float:
		return values.pop_front()


func _rng(values: Array) -> void:
	var r := _ScriptedRng.new()
	r.values.assign(values)
	PowerupDirector.test_set_rng(r)


func _enemy_death_event(profile := 0, pos := Vector2(123, 456)) -> DamageEvent:
	var e := DamageEvent.new()
	e.is_player_target = false
	e.is_killing_blow = true
	e.feedback_profile = profile
	e.hit_position = pos
	return e


func _player_death_event() -> DamageEvent:
	var e := DamageEvent.new()
	e.is_player_target = true
	e.is_killing_blow = true
	return e


func _detonation(action_id: int, pos := Vector2(321, 654)) -> Object:
	var ev := ExplosionEventScript.new()
	ev.action_id = action_id
	ev.position = pos
	return ev


# --- AC-17: normal-enemy 5% Bernoulli ----------------------------------------

func test_enemy_death_roll_below_chance_requests_pickup_at_death_position() -> void:
	# Arrange
	_rng([0.03, 0.5])  # < 0.05 drop roll, then kind roll
	# Act
	CombatEventBus.combat_entity_died.emit(_enemy_death_event(0, Vector2(123, 456)))
	# Assert
	assert_eq(_requests.size(), 1)
	assert_eq(_requests[0].pos, Vector2(123, 456))
	assert_false(_requests[0].wave)


func test_enemy_death_roll_above_chance_requests_nothing() -> void:
	# Arrange
	_rng([0.08])  # >= 0.05
	# Act
	CombatEventBus.combat_entity_died.emit(_enemy_death_event())
	# Assert
	assert_eq(_requests.size(), 0)


func test_airstrike_kills_never_roll_drops() -> void:
	# AC-12: airstrike profile kills the "airstrike → loot → airstrike" loop.
	# Arrange: RNG that WOULD drop on any ordinary roll.
	_rng([0.01])
	# Act
	CombatEventBus.combat_entity_died.emit(_enemy_death_event(PROFILE_AIRSTRIKE))
	# Assert
	assert_eq(_requests.size(), 0, "airstrike kills must not drop pickups")


# --- Player death routes to the star penalty ----------------------------------

func test_player_death_drops_star_level_and_no_pickup() -> void:
	# Arrange
	PowerupDirector.test_set_star_level(2)
	_rng([0.01])  # would drop for an enemy
	# Act
	CombatEventBus.combat_entity_died.emit(_player_death_event())
	# Assert
	assert_eq(PowerupDirector.get_star_level(), 1, "player death triggers star penalty")
	assert_eq(_requests.size(), 0, "player death never spawns a pickup")


# --- AC-17: barrel 10% + per-chain cap of 2 ------------------------------------

func test_barrel_chain_caps_at_two_drops_per_action_id() -> void:
	# Arrange: 5 barrels in ONE chain (same action_id); every roll is a drop
	# (0.05 < 0.10), but the cap is max_drops_per_chain = 2.
	_rng([0.05, 0.05, 0.05, 0.05])  # 2 drops × (chance+kind) rolls; rest capped
	# Act
	for i in 5:
		CombatEventBus.explosion_detonated.emit(_detonation(77, Vector2(100 + i * 10, 0)))
	# Assert
	assert_eq(_requests.size(), 2, "same action_id caps at MAX_DROPS_PER_CHAIN")
	assert_eq(_requests[0].pos, Vector2(100, 0))
	assert_eq(_requests[1].pos, Vector2(110, 0))


func test_separate_chains_count_independently() -> void:
	# Arrange: 2 drops in chain 1 (cap reached), then a new chain (action 2).
	_rng([0.05, 0.05, 0.05, 0.05, 0.05, 0.05])  # 3 drops × (chance+kind) rolls
	# Act
	CombatEventBus.explosion_detonated.emit(_detonation(1))
	CombatEventBus.explosion_detonated.emit(_detonation(1))
	CombatEventBus.explosion_detonated.emit(_detonation(1))  # capped, no drop
	CombatEventBus.explosion_detonated.emit(_detonation(2))  # fresh chain → drop
	# Assert
	assert_eq(_requests.size(), 3)


func test_barrel_roll_above_chance_no_drop_and_cap_uses_drops_only() -> void:
	# A failed roll must NOT consume the chain's drop budget.
	# Arrange: barrel 1 fails (0.5), barrels 2-4 all pass — 3 drops, cap 2.
	_rng([0.5, 0.05, 0.05, 0.05, 0.05])  # miss + 2 drops × (chance+kind) rolls
	# Act
	for i in 4:
		CombatEventBus.explosion_detonated.emit(_detonation(9))
	# Assert
	assert_eq(_requests.size(), 2, "only successful rolls count toward the cap")


# --- Wave clears (rule 17, F-3) ------------------------------------------------

func test_wave_clear_always_drops_one_pickup_marked_wave_clear() -> void:
	# Arrange: even an RNG value past every weight boundary still drops.
	_rng([0.999])
	# Act
	PowerupDirector.on_wave_cleared(0, WAVE_INDEX_0BASED)
	# Assert
	assert_eq(_requests.size(), 1)
	assert_true(_requests[0].wave, "wave drops must be flagged for Arena placement")


func test_wave_overrides_force_star_on_level_1_wave_1() -> void:
	# AC-30: (1,1) = STAR, skipping the weight roll.
	_rng([0.999])  # would be FREEZE from the table — override wins
	# Act (Arena passes 0-based indices; (level 0, wave 0) == GDD (1,1)).
	PowerupDirector.on_wave_cleared(0, 0)
	# Assert
	assert_eq(_requests[0].kind, PickupConfigScript.PickupKind.STAR)


func test_wave_overrides_force_airstrike_on_level_3_wave_2() -> void:
	# Arrange
	_rng([0.0])  # would be STAR — override wins
	# Act (0-based (2,1) == GDD (3,2)).
	PowerupDirector.on_wave_cleared(2, 1)
	# Assert
	assert_eq(_requests[0].kind, PickupConfigScript.PickupKind.AIRSTRIKE)


func test_wave_without_override_uses_weight_table() -> void:
	# (level 2, wave 1) has no override; randf 0.999 → t=99.9 → FREEZE.
	# Arrange
	_rng([0.999])
	# Act
	PowerupDirector.on_wave_cleared(1, 0)
	# Assert
	assert_eq(_requests[0].kind, PickupConfigScript.PickupKind.FREEZE)


# --- Reset ---------------------------------------------------------------------

func test_test_reset_forgets_chain_counters() -> void:
	# Arrange: chain 5 uses up its cap …
	_rng([0.05, 0.05, 0.05, 0.05])  # 2 drops × (chance+kind) rolls
	CombatEventBus.explosion_detonated.emit(_detonation(5))
	CombatEventBus.explosion_detonated.emit(_detonation(5))
	assert_eq(_requests.size(), 2)
	# Act: reset, then the SAME action id appears again (fresh campaign).
	PowerupDirector._test_reset()
	_requests.clear()
	PowerupDirector.pickup_spawn_requested.disconnect(_cb)
	PowerupDirector.pickup_spawn_requested.connect(_cb)
	_rng([0.05, 0.05])  # 1 drop × (chance+kind) rolls
	CombatEventBus.explosion_detonated.emit(_detonation(5))
	# Assert
	assert_eq(_requests.size(), 1, "reset must forget per-chain drop counts")
