extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for DuangParryComponent (System #4 / ADR-0012).
##
## The component is mounted on a throwaway Node2D in the tree. Physics queries
## are injected via test_set_query so detection is deterministic; timing is
## driven through test_advance() (fixed physics steps) and test_press() (the
## exact payment path _physics_process uses). Resources + Feel are the real
## autoloads (reset by IsolatedGutTest) so economy and the hit-stop intent are
## exercised end to end; Feel's sink captures the tier without running Juicee.

const P1 := 0

var _root: Node2D
var _comp: DuangParryComponent
var _next_id: int = 5000


class FakeBullet extends Node2D:
	var parriable: bool = true
	var direction: Vector2 = Vector2.RIGHT
	var reflected: bool = false
	var ref_speed: float = -1.0
	var ref_damage: float = -1.0
	var ref_player_id: int = -999
	var ref_action_id: int = -1

	func reflect(new_dir: Vector2, new_speed: float, new_damage: float,
			new_instigator: Node, new_player_id: int, new_action_id: int) -> void:
		reflected = true
		parriable = false  # mirrors Bullet.reflect: cannot be parried twice
		direction = new_dir
		ref_speed = new_speed
		ref_damage = new_damage
		ref_player_id = new_player_id
		ref_action_id = new_action_id


class FakeDamageable extends Node:
	var invuln_calls: Array = []
	func add_invulnerability(ms: int, source: StringName) -> void:
		invuln_calls.append([ms, source])


class FakeEnemy extends Node2D:
	var force_calls: Array = []
	func apply_external_force(direction: Vector2, force: float, duration_ms: int,
			_source: StringName, _triggers: bool) -> void:
		force_calls.append([direction, force, duration_ms])


func after_each():
	# Free synchronously (queue_free would defer a frame and trip GUT's
	# "unfreed children" check). Freeing _root recursively frees the component,
	# fake bullets/enemies, and the fake damageable child.
	if _root != null and is_instance_valid(_root):
		_root.free()
	_root = null
	_comp = null
	super()


# ---------------------------------------------------------------------------
# Helpers

## Mount a fresh component and wait one frame so _ready runs, then inject the
## default config and register the test player. Matches the damageable test's
## mount-and-await pattern (GUT before_each does not reliably await).
func _make_comp() -> DuangParryComponent:
	_next_id = 5000
	_root = Node2D.new()
	add_child(_root)
	var comp := DuangParryComponent.new()
	_root.add_child(comp)
	await get_tree().process_frame
	Resources.register_player(P1)
	comp.test_set_config(DuangConfig.new())
	_comp = comp
	return comp


func _bullet(_comp_node: Node, parriable := true, pos := Vector2(50, 0)) -> FakeBullet:
	var b := FakeBullet.new()
	b.name = "Bullet%d" % _next_id
	_next_id += 1
	_root.add_child(b)
	b.global_position = pos
	b.parriable = parriable
	b.add_to_group("projectiles")
	return b


func _enemy(pos: Vector2) -> FakeEnemy:
	var e := FakeEnemy.new()
	_root.add_child(e)
	e.global_position = pos
	e.add_to_group("enemy")
	return e


# ---------------------------------------------------------------------------
# Payment (AC-Duang-01..04)

func test_free_stock_consumed_without_energy():
	var comp := await _make_comp()
	comp.set_free_stock(1)
	var energy_before := Resources.get_current_energy(P1)
	comp.test_press()
	assert_eq(comp.get_state(), DuangParryComponent.DuangState.ACTIVE, "stock opens the window")
	assert_eq(comp.get_free_stock(), 0, "free stock is spent")
	assert_eq(Resources.get_current_energy(P1), energy_before, "stock parry costs no energy")
	assert_gt(comp.get_remaining_window_frames(), 0, "window is counting down")


func test_paid_parry_consumes_thirty_energy():
	var comp := await _make_comp()
	comp.set_free_stock(0)
	Resources._gain_energy(P1, 10, Resources.EnergySource.NORMAL_KILL, -1)  # 20 -> 30
	assert_eq(Resources.get_current_energy(P1), 30)
	comp.test_press()
	assert_eq(comp.get_state(), DuangParryComponent.DuangState.ACTIVE)
	assert_eq(Resources.get_current_energy(P1), 0, "paid parry deducts 30")


func test_insufficient_energy_rejects_with_zero_side_effects():
	var comp := await _make_comp()
	comp.set_free_stock(0)  # only 20 energy (< 30)
	assert_eq(Resources.get_current_energy(P1), 20)
	comp.test_press()
	assert_eq(comp.get_state(), DuangParryComponent.DuangState.NO_ENERGY)
	assert_eq(Resources.get_current_energy(P1), 20, "no energy deducted on reject")
	assert_eq(comp.get_remaining_window_frames(), 0, "no window opens")
	assert_eq(comp.last_hitstop_duration_ms, 0, "no hitstop on reject")
	assert_eq(comp.parry_no_energy_call_count, 1, "NO_ENERGY signal fires once")


func test_exactly_thirty_energy_opens_window():
	var comp := await _make_comp()
	comp.set_free_stock(0)
	Resources._gain_energy(P1, 10, Resources.EnergySource.NORMAL_KILL, -1)  # exactly 30
	comp.test_press()
	assert_eq(comp.get_state(), DuangParryComponent.DuangState.ACTIVE,
		"exactly PARRY_COST must be accepted (AC-Duang-04)")
	assert_eq(Resources.get_current_energy(P1), 0)


# ---------------------------------------------------------------------------
# Success settlement (AC-Duang-05/06/07/17/28)

func test_single_reflect_grants_seventy_and_iframes_and_hitstop():
	var comp := await _make_comp()
	var b := _bullet(comp, true, Vector2(60, 0))
	comp.test_set_query(func(_o, _r): return [b])
	var dmg := FakeDamageable.new()
	comp.add_child(dmg)
	comp.test_set_damageable(dmg)
	var ok: Array = [null]
	comp.parry_succeeded.connect(func(ids, _pos, _aid): ok[0] = ids)
	var feel_calls: Array = []
	Feel._set_sink(func(intent, args): feel_calls.append([intent, args]))

	comp.test_press()  # ACTIVE
	comp.test_advance(1.0 / 60.0)  # first active frame detects + settles

	assert_true(b.reflected, "bullet must be reflected")
	assert_false(b.parriable, "reflected bullet cannot be parried again")
	assert_eq(b.ref_speed, 1805, "AC-Duang-28 reflect speed 1805 (fixed)")
	assert_eq(b.ref_damage, 45, "AC-Duang-28 reflect damage 45 (fixed)")
	assert_eq(b.ref_player_id, P1, "instigator switches to parrying player")
	assert_ne(b.ref_action_id, -1, "reflected bullet carries the parry action_id")
	assert_eq(ok[0].size(), 1, "parry_succeeded carries exactly one id")

	# i-frames source "duang".
	assert_eq(dmg.invuln_calls.size(), 1)
	assert_eq(dmg.invuln_calls[0][0], 300, "300ms i-frames")
	assert_eq(dmg.invuln_calls[0][1], &"duang")

	# Feel arbitrates the tier; Juicee owns the actual time_scale write.
	assert_eq(comp.last_hitstop_duration_ms, 85, "AC-Duang-27: 85ms")
	assert_eq(feel_calls.size(), 1, "exactly one hit-stop intent")
	assert_eq(feel_calls[0][0], &"slow")
	assert_eq(feel_calls[0][1][0], 85, "FULL_FREEZE duration 85ms")
	assert_eq(feel_calls[0][1][1], Feel.Tier.FULL_FREEZE, "strongest tier")
	assert_eq(comp.get_state(), DuangParryComponent.DuangState.COOLDOWN)


func test_three_reflects_grant_ninety_scaled_reward():
	var comp := await _make_comp()
	var bs := [_bullet(comp, true, Vector2(40, 0)), _bullet(comp, true, Vector2(-40, 0)),
		_bullet(comp, true, Vector2(0, 40))]
	comp.test_set_query(func(_o, _r): return bs)
	comp.test_press()
	comp.test_advance(1.0 / 60.0)
	Resources._physics_process(0.0)
	# 20 start + min(100, 70 + 10*2) = 110.
	assert_eq(Resources.get_current_energy(P1), 110, "GDD D.3: 3 reflects = +90")
	for b in bs:
		assert_true(b.reflected)


func test_reflected_bullet_count_payload_is_complete():
	var comp := await _make_comp()
	var bs: Array = []
	for i in range(5):
		bs.append(_bullet(comp, true, Vector2(20 + i * 8, 0)))
	comp.test_set_query(func(_o, _r): return bs)
	var got: Array = [-1]
	comp.parry_succeeded.connect(func(ids, _p, _a): got[0] = ids)
	comp.test_press()
	comp.test_advance(1.0 / 60.0)
	assert_eq(got[0].size(), 5, "AC-Duang-17: payload has all reflected ids, no dups")


# ---------------------------------------------------------------------------
# Whiff / cooldown (AC-Duang-08/24)

func test_whiff_consumes_payment_and_enters_cooldown_no_reward():
	var comp := await _make_comp()
	comp.set_free_stock(1)
	comp.test_set_query(func(_o, _r): return [])
	comp.test_press()
	comp.test_advance(0.23)  # past 220ms window
	assert_eq(comp.get_state(), DuangParryComponent.DuangState.COOLDOWN,
		"empty window -> MISS -> COOLDOWN")
	assert_eq(comp.get_free_stock(), 0, "whiff still spends the stock")
	Resources._physics_process(0.0)
	assert_eq(Resources.get_current_energy(P1), 20, "whiff grants no reward")


func test_cooldown_blocks_presses():
	var comp := await _make_comp()
	comp.set_free_stock(1)
	comp.test_set_query(func(_o, _r): return [])
	comp.test_press()
	comp.test_advance(0.23)  # whiff -> cooldown
	assert_eq(comp.get_state(), DuangParryComponent.DuangState.COOLDOWN)
	# Give a fresh stock and press during cooldown — must be ignored.
	comp.set_free_stock(1)
	comp.test_press()
	assert_eq(comp.get_state(), DuangParryComponent.DuangState.COOLDOWN,
		"AC-Duang-24: presses during cooldown are ignored")
	assert_eq(comp.get_free_stock(), 1, "cooldown press must not consume stock")


# ---------------------------------------------------------------------------
# Free stock recharge (AC-Duang-15)

func test_free_stock_recharges_after_five_seconds_capped_at_one():
	var comp := await _make_comp()
	comp.set_free_stock(0)
	comp.test_advance(4.9)
	assert_eq(comp.get_free_stock(), 0, "not recharged before 5s")
	comp.test_advance(0.2)  # 5.1s total
	assert_eq(comp.get_free_stock(), 1, "stock recharges at 5s")
	comp.test_advance(10.0)
	assert_eq(comp.get_free_stock(), 1, "stock never accumulates beyond 1")


# ---------------------------------------------------------------------------
# Parry radius boundary (AC-Duang-13) via the manual-distance fallback

func test_seventy_eight_px_boundary():
	var comp := await _make_comp()
	# Empty injected query so the manual group fallback does the distance work.
	comp.test_set_query(func(_o, _r): return [])
	var on_edge := _bullet(comp, true, Vector2(78.0, 0.0))
	var just_out := _bullet(comp, true, Vector2(0.0, 78.001))

	var hits := comp._collect_parriable()
	var ids: Dictionary = {}
	for h in hits:
		ids[h.get_instance_id()] = true
	assert_true(ids.has(on_edge.get_instance_id()), "exactly 78.0px is parried")
	assert_false(ids.has(just_out.get_instance_id()), "78.001px is NOT parried")


# ---------------------------------------------------------------------------
# Knockback ring (AC-Duang-14)

func test_knockback_ring_falloff_and_outer_cutoff():
	var comp := await _make_comp()
	var at_50 := _enemy(Vector2(50, 0))
	var at_120 := _enemy(Vector2(0, 120))
	var at_150 := _enemy(Vector2(150, 0))  # > 140.4 radius
	var b := _bullet(comp, true, Vector2(30, 0))
	comp.test_set_query(func(_o, _r): return [b])
	comp.test_press()
	comp.test_advance(1.0 / 60.0)

	# A: 420*(1 - 0.8*50/140.4) ~ 300.3
	assert_eq(at_50.force_calls.size(), 1)
	assert_gt(at_50.force_calls[0][1], 295.0)
	assert_lt(at_50.force_calls[0][1], 305.0)
	assert_eq(at_50.force_calls[0][2], 150, "knockback duration 150ms")
	# B: 420*(1 - 0.8*120/140.4) ~ 132.8
	assert_gt(at_120.force_calls[0][1], 128.0)
	assert_lt(at_120.force_calls[0][1], 138.0)
	# C: beyond radius -> zero force (no call).
	assert_eq(at_150.force_calls.size(), 0, "AC-Duang-14: outer cutoff applies 0 force")


# ---------------------------------------------------------------------------
# NO_ENERGY debounce (AC-Duang-25)

func test_no_energy_debounce_volumes_never_silent():
	var comp := await _make_comp()
	comp.set_free_stock(0)  # 20 < 30
	var volumes: Array[float] = []
	comp.parry_no_energy.connect(func(_pid, vol): volumes.append(vol))
	comp.test_press()
	comp.test_press()  # within 500ms debounce
	comp.test_press()
	assert_eq(volumes.size(), 3)
	assert_eq(volumes[0], 1.0, "first rejection full volume")
	assert_eq(volumes[1], 0.5, "second 50%")
	assert_gte(volumes[2], 0.15, "third is at least 15% — never fully silent")


# ---------------------------------------------------------------------------
# Hit-stop (AC-Duang-27)

func test_miss_does_not_trigger_hitstop():
	var comp := await _make_comp()
	comp.set_free_stock(1)
	comp.test_set_query(func(_o, _r): return [])
	var feel_calls: Array = []
	Feel._set_sink(func(intent, args): feel_calls.append([intent, args]))
	comp.test_press()
	comp.test_advance(0.23)
	assert_eq(comp.last_hitstop_duration_ms, 0, "MISS has zero hitstop")
	assert_eq(feel_calls.size(), 0, "MISS requests no time-scale change")
