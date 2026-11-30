extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for the Resources autoload (Resources #13 / ADR-0010).
##
## Drives settlement DIRECTLY by emitting CombatEventBus signals and then ticking
## Resources._physics_process(0) (frame-end aggregation runs at +1000). Decay is
## advanced deterministically via _test_advance_time()'s fixed 1/120s substeps.
##
## NOTE on starting energy: every test starts from ResourcesConfig.starting_energy
## (=20). Kills issued at delta=0 share the same combat clock, so combo stacks
## across them; the math below accounts for that.

const P1 := 0
const P2 := 1

var _next_target_id: int = 1000

# Every kill event here also reaches PowerupDirector's drop roll; pin it.
const DROP_RNG_SEED := 20261117


func before_each():
	super()
	_next_target_id = 1000
	var rng := RandomNumberGenerator.new()
	rng.seed = DROP_RNG_SEED
	PowerupDirector.test_set_rng(rng)
	# IsolatedGutTest already reset Resources; re-register the test player.
	Resources.register_player(P1)


func _fresh_target() -> int:
	_next_target_id += 1
	return _next_target_id


# ---------------------------------------------------------------------------
# Kill / damage event factories

func _kill_event(dmg := 18.0, player := P1, weakpoint := false,
		inst_pos := Vector2(500, 0), hit_pos := Vector2.ZERO,
		batch := -1, ram := false, profile := 0, action := -1) -> DamageEvent:
	var e := DamageEvent.new()
	e.final_damage = int(dmg)
	e.instigator_player_id = player
	e.target_id = _fresh_target()
	e.is_weakpoint = weakpoint
	e.instigator_position = inst_pos
	e.hit_position = hit_pos
	e.batch_id = batch
	e.feedback_profile = profile
	e.action_id = action
	e.is_killing_blow = true
	e.damage_type = DamageEvent.DamageType.RAM if ram else DamageEvent.DamageType.DIRECT
	return e


func _damage_event(amount := 5.0, weakpoint := false, killing := false,
		target := -1, profile := 0) -> DamageEvent:
	var e := DamageEvent.new()
	e.final_damage = int(amount)
	e.instigator_player_id = P1
	e.target_id = target if target != -1 else _fresh_target()
	e.is_weakpoint = weakpoint
	e.is_killing_blow = killing
	e.feedback_profile = profile
	return e


func _settle() -> void:
	Resources._physics_process(0.0)


# ---------------------------------------------------------------------------
# Consumption / query

func test_consume_energy_reduces_pool():
	Resources._test_reset()
	Resources.register_player(P1)
	assert_true(Resources.try_consume_energy(P1, 15), "starting 20 should afford 15")
	assert_eq(Resources.get_current_energy(P1), 5)


func test_consume_rejects_insufficient_energy():
	assert_false(Resources.try_consume_energy(P1, 25), "20 energy cannot afford 25")
	assert_eq(Resources.get_current_energy(P1), 20, "failed consume must not change energy")


func test_consume_rejects_unknown_player():
	assert_false(Resources.try_consume_energy(99, 1))


func test_unknown_player_energy_is_zero():
	assert_eq(Resources.get_current_energy(99), 0)
	assert_eq(Resources.get_energy_percentage(99), 0.0)


# ---------------------------------------------------------------------------
# Kill rewards (CR-1 priority)

func test_normal_kill_grants_ten_energy():
	CombatEventBus.combat_entity_died.emit(_kill_event())
	_settle()
	assert_eq(Resources.get_current_energy(P1), 30, "starting 20 + normal kill 10 = 30")


func test_close_range_kill_grants_twenty():
	CombatEventBus.combat_entity_died.emit(
		_kill_event(18.0, P1, false, Vector2(100, 0), Vector2.ZERO))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 40, "20 + close-range kill 20 = 40")


func test_ram_kill_grants_thirty():
	CombatEventBus.combat_entity_died.emit(
		_kill_event(20.0, P1, false, Vector2(500, 0), Vector2.ZERO, -1, true))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 50, "20 + ram kill 30 = 50")


func test_weakpoint_kill_grants_twenty_not_stacked():
	CombatEventBus.combat_entity_died.emit(
		_kill_event(18.0, P1, true, Vector2(500, 0)))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 40, "20 + weakpoint kill 20 (no stack) = 40")


# ---------------------------------------------------------------------------
# Combo (CR-2)

func test_second_kill_applies_combo_multiplier():
	CombatEventBus.combat_entity_died.emit(_kill_event())
	_settle()
	assert_eq(Resources.get_combo_count(P1), 1)
	CombatEventBus.combat_entity_died.emit(_kill_event())
	_settle()
	assert_eq(Resources.get_combo_count(P1), 2)
	# 30 + (10*1.2=12) = 42
	assert_eq(Resources.get_current_energy(P1), 42)


func test_combo_resets_after_window():
	CombatEventBus.combat_entity_died.emit(_kill_event())
	_settle()  # 30, combo 1
	# Advance past the 2.5s combo window (no OOC decay yet at 2.6s < 6s timeout).
	Resources._test_advance_time(2.6)
	CombatEventBus.combat_entity_died.emit(_kill_event())
	_settle()
	assert_eq(Resources.get_combo_count(P1), 1, "combo must reset after the window")
	assert_eq(Resources.get_current_energy(P1), 40, "30 + reset kill 10 = 40")


func test_batch_kills_apply_incremental_combo_and_chain_bonus():
	# One explosion (same batch_id) kills 4 enemies: sorted by target_id, each
	# gets 1.0/1.2/1.5/2.0 and +5 chain bonus: 15+18+22+30 = 85.
	var batch := CombatEventBus.allocate_batch_id()
	for tid in [1, 2, 3, 4]:
		var e := _kill_event(60.0, P1, false, Vector2(500, 0),
			Vector2(tid * 10, 0), batch)
		e.target_id = tid
		CombatEventBus.combat_entity_died.emit(e)
	_settle()
	assert_eq(Resources.get_current_energy(P1), 105,
		"20 starting + 85 from 4 chained kills = 105")
	assert_eq(Resources.get_combo_count(P1), 4)


# ---------------------------------------------------------------------------
# Duang / kill same-action suppression (CR-1)

func test_duang_parry_suppresses_same_action_kill_base():
	# A Duang parry whose reflected bullet then kills shares the action_id.
	# Only the Duang reward (70) must pay; the kill base is suppressed.
	var action := CombatEventBus.allocate_action_id()
	CombatEventBus.armor_counter_succeeded.emit(action, P1, [1001])
	CombatEventBus.combat_entity_died.emit(
		_kill_event(18.0, P1, false, Vector2(500, 0), Vector2.ZERO, -1, false, 0, action))
	_settle()
	# 20 + 70 Duang = 90 (kill base 10 suppressed).
	assert_eq(Resources.get_current_energy(P1), 90,
		"Duang must own the reward for its action; kill base suppressed")
	assert_eq(Resources.get_combo_count(P1), 1,
		"the parry-induced kill still advances combo")


func test_duang_three_reflects_grant_ninety_scaled():
	# GDD D.3: 3 reflected bullets -> min(100, 70 + 10*2) = 90.
	var action := CombatEventBus.allocate_action_id()
	CombatEventBus.armor_counter_succeeded.emit(action, P1, [2001, 2002, 2003])
	_settle()
	assert_eq(Resources.get_current_energy(P1), 110,
		"20 start + 90 scaled Duang reward (70 + 10*2) = 110")


func test_duang_parry_still_allows_chain_bonus_on_same_action():
	# A parried shot that chains a barrel explosion (same action, same batch)
	# suppresses the kill BASE but the +5 chain bonus still applies.
	var action := CombatEventBus.allocate_action_id()
	var batch := CombatEventBus.allocate_batch_id()
	CombatEventBus.armor_counter_succeeded.emit(action, P1, [3001])
	for tid in [1, 2]:
		var e := _kill_event(60.0, P1, false, Vector2(500, 0),
			Vector2(tid * 10, 0), batch, false, 0, action)
		e.target_id = tid
		CombatEventBus.combat_entity_died.emit(e)
	_settle()
	# Duang 70 + two chain bonuses 5*1.0 + 5*1.2 = 70 + 5 + 6 = 81, + 20 start.
	assert_eq(Resources.get_current_energy(P1), 101)


# ---------------------------------------------------------------------------
# Airstrike energy tier (#6 power-ups rule 15 / ADR-0018): flat 10 per kill,
# NO combo growth, NO chain/close/weakpoint/ram bonuses, NO assist; the star
# ENERGY_GAIN multiplier still applies via the single _gain_energy entry.

const AIRSTRIKE_PROFILE := 5


func test_airstrike_kills_grant_flat_ten_each_without_combo():
	watch_signals(Resources)
	for i in 3:
		CombatEventBus.combat_entity_died.emit(_kill_event(999.0, P1, false,
			Vector2.ZERO, Vector2(i * 100, 0), -1, false, AIRSTRIKE_PROFILE))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 50,
		"20 start + 3 airstrike kills at a FLAT 10 each = 50 (no combo scaling)")
	assert_eq(Resources.get_combo_count(P1), 0, "airstrike kills must not advance combo")
	assert_signal_emit_count(Resources, "combo_updated", 0,
		"airstrike kills must not emit combo_updated")


func test_airstrike_ignores_ram_close_range_and_weakpoint_flags():
	# Even when the event is RAM-typed, point-blank and weakpoint-flagged, the
	# airstrike tier pays the flat normal-kill base (10), never the bonus tiers.
	CombatEventBus.combat_entity_died.emit(_kill_event(999.0, P1, true,
		Vector2(10, 0), Vector2.ZERO, -1, true, AIRSTRIKE_PROFILE))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 30, "airstrike pays flat 10 regardless of kill context")
	assert_eq(Resources.get_combo_count(P1), 0)


func test_airstrike_batch_kills_get_no_chain_bonus():
	var batch := CombatEventBus.allocate_batch_id()
	for tid in [1, 2, 3, 4]:
		var e := _kill_event(999.0, P1, false, Vector2.ZERO,
			Vector2(tid * 10, 0), batch, false, AIRSTRIKE_PROFILE)
		e.target_id = tid
		CombatEventBus.combat_entity_died.emit(e)
	_settle()
	# 20 + 4*10 flat; no +5 chain bonus per kill, no combo multiplier.
	assert_eq(Resources.get_current_energy(P1), 60,
		"airstrike batch kills pay flat 10 each — chain bonus and combo do not apply")


func test_airstrike_energy_scales_with_star_multiplier():
	PowerupDirector.test_set_star_level(3)  # ENERGY_GAIN x1.3
	for i in 2:
		CombatEventBus.combat_entity_died.emit(_kill_event(999.0, P1, false,
			Vector2.ZERO, Vector2(i * 100, 0), -1, false, AIRSTRIKE_PROFILE))
	_settle()
	# 20 + 2 * round(10 * 1.3)=13 = 46.
	assert_eq(Resources.get_current_energy(P1), 46,
		"star ENERGY_GAIN multiplier applies to airstrike base energy")
	assert_eq(Resources.get_combo_count(P1), 0)


func test_airstrike_non_kill_damage_grants_no_energy():
	# Elites survive the airstrike (heavy 50 damage); such non-killing events
	# must pay zero NORMAL_DAMAGE energy.
	CombatEventBus.combat_damage_resolved.emit(_damage_event(50.0, false, false, -1, AIRSTRIKE_PROFILE))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 20, "survived airstrike hits grant no energy")


# ---------------------------------------------------------------------------
# Non-kill rewards / cooldown

func test_normal_damage_grants_one_energy():
	CombatEventBus.combat_damage_resolved.emit(_damage_event(5.0))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 21, "non-kill damage grants 1 energy")


func test_killing_blow_damage_event_does_not_double_dip():
	# A damage_resolved marked killing_blow must not ALSO pay the 1-energy
	# damage reward (the following entity_died pays the kill reward).
	CombatEventBus.combat_damage_resolved.emit(_damage_event(18.0, false, true))
	CombatEventBus.combat_entity_died.emit(_kill_event(18.0))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 30, "20 + 10 kill, no +1 damage double-dip")


func test_weakpoint_hit_reward_has_two_second_cooldown():
	var target := _fresh_target()
	# First weakpoint hit: +5.
	CombatEventBus.combat_damage_resolved.emit(_damage_event(5.0, true, false, target))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 25)
	# Immediate second hit same target: cooldown blocks it.
	CombatEventBus.combat_damage_resolved.emit(_damage_event(5.0, true, false, target))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 25, "same-target weakpoint within 2s gives 0")
	# After >2s it pays again.
	Resources._test_advance_time(2.1)
	CombatEventBus.combat_damage_resolved.emit(_damage_event(5.0, true, false, target))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 30, "weakpoint after cooldown grants 5 again")


# ---------------------------------------------------------------------------
# Decay (CR-3 / CR-5)

func test_out_of_combat_decays_eight_percent_per_second():
	# One kill -> exactly 30 energy, no combo stacking.
	CombatEventBus.combat_entity_died.emit(_kill_event())
	_settle()
	assert_eq(Resources.get_current_energy(P1), 30)
	# 6s no gain enters OOC; decay only runs from 6s onward. 30*0.08 over the
	# remaining 1s = 2.4 -> 2 points lost.
	Resources._test_advance_time(7.0)
	var energy: int = Resources.get_current_energy(P1)
	assert_lt(energy, 30, "OOC decay must reduce energy")
	assert_gte(energy, 27, "30 energy at 8%%/sec for ~1s should stay >= 27 (got %d)" % energy)


func test_overflow_decays_to_cap():
	# Repeated kills climb into overflow and clamp at 150.
	for i in 12:
		CombatEventBus.combat_entity_died.emit(_kill_event())
		_settle()
	var before: int = Resources.get_current_energy(P1)
	assert_eq(before, 150, "setup should fill to the overflow cap")
	# 3s of overflow decay at 20/s would reach 90; clamped at base cap 100.
	Resources._test_advance_time(3.0)
	assert_eq(Resources.get_current_energy(P1), 100,
		"overflow must decay 20/sec down to base cap 100 (not below)")


# ---------------------------------------------------------------------------
# Death retention (CR-7)

func test_death_retains_at_most_twenty():
	# Three stacked kills -> 57 energy.
	for i in 3:
		CombatEventBus.combat_entity_died.emit(_kill_event())
		_settle()
	assert_gt(Resources.get_current_energy(P1), 20)
	CombatEventBus.player_lifecycle_changed.emit(P1, Resources.LifecycleState.DIED)
	_settle()
	assert_eq(Resources.get_current_energy(P1), 20,
		"death must retain min(current, 20)")


func test_death_never_increases_low_energy():
	# Start at 20, spend to 5.
	assert_true(Resources.try_consume_energy(P1, 15))
	assert_eq(Resources.get_current_energy(P1), 5)
	CombatEventBus.player_lifecycle_changed.emit(P1, Resources.LifecycleState.DIED)
	_settle()
	assert_eq(Resources.get_current_energy(P1), 5, "death must not raise low energy to 20")


# ---------------------------------------------------------------------------
# Assist (CR-6) / laser hard rule (CR-1)

func test_assist_grants_thirty_percent_floor_one():
	Resources._test_reset()
	Resources.register_player(P1)
	Resources.register_player(P2)
	Resources.test_inject_assist_provider(
		func(_killer: int, assistant: int, _pos: Vector2) -> bool:
			return assistant == P2)
	# A ram kill grants 30; assistant gets floor(30*0.3)=9.
	CombatEventBus.combat_entity_died.emit(
		_kill_event(30.0, P1, false, Vector2(500, 0), Vector2.ZERO, -1, true))
	_settle()
	assert_eq(Resources.get_current_energy(P1), 50, "20 start + ram kill 30 = 50")
	assert_eq(Resources.get_current_energy(P2), 29, "20 start + assist 9 = 29")
	assert_eq(Resources.get_combo_count(P2), 0, "assist must not increase assistant combo")


func test_laser_kills_grant_zero_energy():
	var before: int = Resources.get_current_energy(P1)  # 20
	CombatEventBus.combat_entity_died.emit(
		_kill_event(90.0, P1, false, Vector2(500, 0), Vector2.ZERO, -1, false, 4))
	_settle()
	assert_eq(Resources.get_current_energy(P1), before,
		"LASER_BEAM kills must grant 0 energy (AC-Res-27)")
	assert_eq(Resources.get_combo_count(P1), 0, "laser kills must not increase combo")


# ---------------------------------------------------------------------------
# Reset / determinism

func test_test_reset_clears_all_state():
	CombatEventBus.combat_entity_died.emit(_kill_event())
	_settle()
	assert_gt(Resources.get_current_energy(P1), 20)
	Resources._test_reset()
	assert_eq(Resources.get_current_energy(P1), 0, "reset must unregister all players")
	Resources.register_player(P1)
	assert_eq(Resources.get_current_energy(P1), 20, "re-register after reset starts fresh")


func test_decay_is_frame_rate_independent():
	# AC-Res-26: advancing the same elapsed time in different chunk sizes must
	# not diverge by more than 1 point (the internal 1/120s substep makes this
	# exact, but the test guards against anyone removing the substep).
	var snapshots: Array[int] = []
	for chunk in [1.0 / 30.0, 1.0 / 60.0, 1.0 / 120.0]:
		Resources._test_reset()
		Resources.register_player(P1)
		# One kill -> 30 energy, then idle long enough for OOC decay.
		CombatEventBus.combat_entity_died.emit(_kill_event())
		Resources._physics_process(0.0)
		var t := 0.0
		while t < 8.0:
			Resources._test_advance_time(chunk)
			t += chunk
		snapshots.append(Resources.get_current_energy(P1))
	var delta: int = snapshots.max() - snapshots.min()
	assert_lte(delta, 1,
		"decay must differ by <=1 point across FPS (got %s)" % str(snapshots))


func test_reset_player_restores_starting_energy_and_clears_combo():
	# reset_player() is the production run-restart seam (the autoload survives
	# scene reloads): energy returns to starting value, combo clears, and the
	# player stays registered.
	CombatEventBus.combat_entity_died.emit(_kill_event())
	CombatEventBus.combat_entity_died.emit(_kill_event())
	Resources._physics_process(0.0)
	assert_gt(Resources.get_current_energy(P1), 20, "setup: kills grant energy")
	assert_eq(Resources.get_combo_count(P1), 2, "setup: combo stacks within window")

	var ok: bool = Resources.reset_player(P1)
	assert_true(ok, "reset returns true for a registered player")
	assert_eq(Resources.get_current_energy(P1), 20, "energy restored to starting value")
	assert_eq(Resources.get_combo_count(P1), 0, "combo cleared")

	# Unknown player is a no-op returning false (membership unchanged).
	assert_false(Resources.reset_player(99), "unknown player reset returns false")


# ---------------------------------------------------------------------------
# Star energy-gain multiplier (#6 power-ups F-1, M2 story 2)

func test_energy_gain_at_star_zero_grants_base_amount():
	# AC-2: Lv0 energy_gain mult is 1.0 — zero regression.
	var gained: int = Resources._gain_energy(P1, 10, Resources.EnergySource.NORMAL_KILL, -1)
	assert_eq(gained, 10)
	assert_eq(Resources.get_current_energy(P1), 30, "starting 20 + base 10")


func test_energy_gain_scaled_by_star_multiplier():
	# F-1: Lv3 energy_gain mult is 1.30 → round(10*1.30) = 13.
	PowerupDirector.test_set_star_level(3)
	var gained: int = Resources._gain_energy(P1, 10, Resources.EnergySource.NORMAL_KILL, -1)
	assert_eq(gained, 13)
	assert_eq(Resources.get_current_energy(P1), 33, "starting 20 + scaled 13")
