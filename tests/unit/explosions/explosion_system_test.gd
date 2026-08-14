extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for ExplosionSystem / ExplosiveComponent fuse-walk chain (ADR-0013).
##
## The ExplosionSystem autoload normally ticks itself at physics priority −100.
## For deterministic tests we disable its process_mode and manually step
## _physics_process(STEP) by hand. With fuse_warn_sec = fuse_hop_delay_sec = STEP
## and neighbors placed exactly chain_radius apart, each step detonates exactly
## one barrel (root wind-up is one step; each hop is one step), so detonation
## order and cross-frame settlement are fully deterministic.
##
## Damage targets use a lightweight _FakeDamageable (a real DamageableComponent2D
## subclass so the system's `is DamageableComponent2D` check passes) that records
## the raw geometry handed to take_damage — ExplosionSystem must pass raw
## distance/radius and never compute the F-7 falloff factor itself.

const STEP := 0.05

const ExplosionConfigScript := preload("res://src/gameplay/explosions/explosion_config.gd")
const ExplosiveComponentScript := preload("res://src/gameplay/explosions/explosive_component.gd")
const ExplosionQueryWrapperScript := preload("res://src/gameplay/explosions/explosion_query_wrapper.gd")
const DamageableScript := preload("res://src/combat/damageable_component_2d.gd")

var _root: Node2D
var _events: Array = []
var _cb: Callable
var _active_cfg = null


func before_each() -> void:
	super()
	# Take manual control of the autoload's tick.
	ExplosionSystem.process_mode = Node.PROCESS_MODE_DISABLED
	ExplosionSystem._test_reset()
	_root = Node2D.new()
	add_child(_root)
	_events.clear()
	_cb = Callable(self, "_on_explosion")
	CombatEventBus.explosion_detonated.connect(_cb)


func after_each() -> void:
	if _cb.is_valid() and CombatEventBus.explosion_detonated.is_connected(_cb):
		CombatEventBus.explosion_detonated.disconnect(_cb)
	if is_instance_valid(_root):
		_root.free()
	ExplosionSystem._test_reset()
	# Restore normal autoload ticking for subsequent test files.
	ExplosionSystem.process_mode = Node.PROCESS_MODE_INHERIT
	super()


func _on_explosion(event) -> void:
	_events.append(event)


# --- Fakes / helpers -------------------------------------------------------

## Records every take_damage call. A real subclass so the system's
## `is DamageableComponent2D` group filter and child lookup both succeed.
class _FakeDamageable extends DamageableScript:
	var calls: Array = []

	func _enter_tree() -> void:
		add_to_group("damageable")

	func _ready() -> void:
		current_health = max_health

	func take_damage(amount: float, instigator: Node = null, source: Node = null,
			damage_type: int = 0, hit_position: Vector2 = Vector2.ZERO,
			is_weakpoint: bool = false, knockback_override: float = -1.0,
			hit_normal: Vector2 = Vector2.ZERO, weapon_type: int = 0,
			dash_id: int = -1, action_id: int = -1, batch_id: int = -1,
			feedback_profile: int = 0, explosion_distance: float = 0.0,
			explosion_radius: float = 0.0):
		calls.append({
			"amount": amount,
			"distance": explosion_distance,
			"radius": explosion_radius,
			"action_id": action_id,
			"batch_id": batch_id,
			"profile": feedback_profile,
		})


func _cfg() -> ExplosionConfigScript:
	var c := ExplosionConfigScript.new()
	c.explosion_radius = 60.0
	c.base_damage = 50.0
	c.explosion_inner_ratio = 0.8
	c.chain_radius = 100.0
	c.max_chain_depth = 4
	c.max_total_explosions_per_chain = 32
	c.fuse_warn_sec = STEP
	c.fuse_hop_delay_sec = STEP
	c.max_raycasts_per_explosion = 8
	c.max_total_raycasts_per_frame = 512
	c.occlusion_raycast = false
	return c


## A barrel IS an ExplosiveComponent (it extends Node2D). Every barrel must
## carry the test config: without it, _ready() falls back to a default
## ExplosionConfig (chain_radius=200, fuse_hop=0.13) and _detonate_now prefers
## the barrel's own config over the injected system config.
func _barrel(pos: Vector2, cfg = null) -> ExplosiveComponentScript:
	var effective_cfg = cfg if cfg != null else _active_cfg
	var b := ExplosiveComponentScript.new()
	_root.add_child(b)
	b.global_position = pos
	if effective_cfg != null:
		b.test_set_config(effective_cfg)
	return b


## A damageable dummy entity at [pos]: Node2D parent + _FakeDamageable child.
func _target(pos: Vector2) -> _FakeDamageable:
	var e := Node2D.new()
	_root.add_child(e)
	e.global_position = pos
	var f := _FakeDamageable.new()
	e.add_child(f)
	return f


func _install(cfg) -> void:
	_active_cfg = cfg
	ExplosionSystem.test_set_config(cfg)
	# No real physics queries unless a test injects a query wrapper.
	var q := ExplosionQueryWrapperScript.new()
	ExplosionSystem.test_set_query(q)


## Advance the fuse-walk simulation [ticks] steps of STEP seconds each.
func _step(ticks: int = 1) -> void:
	for i in ticks:
		ExplosionSystem._physics_process(STEP)


## Pump one frame so call_deferred("queue_free") flushes.
func _pump() -> void:
	await get_tree().process_frame


func _trigger(cfg, barrel, profile: int = -1,
		batch_id: int = -1) -> void:
	barrel.trigger_explosion(null, barrel.global_position, cfg,
		-1, batch_id, profile, barrel.global_position)


# --- Fuse timing -----------------------------------------------------------

func test_bullet_root_fuses_for_warn_sec_before_detonating() -> void:
	var cfg := _cfg()
	# 0.13s sits strictly between 2 steps (0.10) and 3 steps (0.15), avoiding
	# any floating-point tie at an exact step boundary.
	cfg.fuse_warn_sec = 0.13
	_install(cfg)
	var root := _barrel(Vector2.ZERO)

	_trigger(cfg, root)
	_step(2)  # 0.10s elapsed < 0.13s: not yet.
	assert_eq(_events.size(), 0, "root must not detonate before fuse_warn_sec elapses")
	_step(1)  # 0.15s elapsed >= 0.13s: detonates.
	assert_eq(_events.size(), 1, "root must detonate once fuse_warn_sec elapses")
	assert_true(_events[0].is_chain_source, "the triggered barrel is the chain source")
	assert_eq(_events[0].depth, 0)


func test_laser_root_fuse_zero_detonates_first_tick() -> void:
	var cfg := _cfg()
	cfg.fuse_warn_sec = 0.20  # must be ignored for LASER_BEAM
	_install(cfg)
	var root := _barrel(Vector2.ZERO)

	_trigger(cfg, root, ExplosionSystem.PROFILE_LASER_BEAM)
	_step(1)
	assert_eq(_events.size(), 1, "laser root (fuse=0) must detonate on the first tick")
	assert_eq(_events[0].feedback_profile, ExplosionSystem.PROFILE_LASER_BEAM)


# --- Walk order ------------------------------------------------------------

func test_chain_walks_barrel_to_barrel_in_detonation_order() -> void:
	var cfg := _cfg()
	_install(cfg)
	# Root at the left end so it has exactly one idle neighbor when it blows,
	# giving a strictly sequential walk (one detonation per step).
	var a := _barrel(Vector2(0, 0))
	var b := _barrel(Vector2(100, 0))
	var c := _barrel(Vector2(200, 0))

	_trigger(cfg, a)
	_step(1)  # a (wind-up)
	_step(1)  # b (hop)
	_step(1)  # c (hop)

	assert_eq(_events.size(), 3, "all three barrels in line must detonate")
	assert_eq(_events[0].detonation_order, 0)
	assert_eq(_events[1].detonation_order, 1)
	assert_eq(_events[2].detonation_order, 2)
	assert_eq(_events[0].depth, 0)
	assert_eq(_events[1].depth, 1)
	assert_eq(_events[2].depth, 2)
	assert_eq(_events[0].position, a.global_position)
	assert_eq(_events[1].position, b.global_position)
	assert_eq(_events[2].position, c.global_position)
	# Same action_id ties the chain together.
	var aid: int = _events[0].action_id
	assert_true(aid > 0, "default trigger must allocate a positive action_id")
	for ev in _events:
		assert_eq(ev.action_id, aid, "every barrel in the chain shares one action_id")


# --- State guard / reentrancy ---------------------------------------------

func test_state_guard_prevents_double_trigger_same_frame() -> void:
	var cfg := _cfg()
	_install(cfg)
	var root := _barrel(Vector2.ZERO)

	_trigger(cfg, root)
	_trigger(cfg, root)  # state already EXPLODING → no-op
	_step(2)

	assert_eq(_events.size(), 1, "second trigger on a non-idle barrel must be ignored")


func test_cycle_pair_each_barrel_detonates_exactly_once() -> void:
	var cfg := _cfg()
	_install(cfg)
	# Two barrels mutually within chain_radius form a 2-cycle; the IDLE guard
	# must ensure neither is ignited twice.
	var a := _barrel(Vector2(0, 0))
	var b := _barrel(Vector2(100, 0))

	_trigger(cfg, a)
	_step(1)  # a blows, ignites b
	_step(1)  # b blows; a is already DETONATED → skip

	assert_eq(_events.size(), 2, "a 2-cycle must detonate each barrel exactly once")
	assert_eq(_events[0].position, a.global_position)
	assert_eq(_events[1].position, b.global_position)


# --- Caps ------------------------------------------------------------------

func test_depth_cap_stops_propagation_beyond_limit() -> void:
	var cfg := _cfg()
	cfg.max_chain_depth = 1  # root (depth 0) may ignite depth 1, which ignites nothing
	_install(cfg)
	var a := _barrel(Vector2(0, 0))
	var b := _barrel(Vector2(100, 0))
	var c := _barrel(Vector2(200, 0))

	_trigger(cfg, a)
	_step(1)  # a
	_step(1)  # b (depth 1, at the limit → does not ignite c)
	await _pump()

	assert_eq(_events.size(), 2, "root + one child blow; grandchild is cut off by depth cap")
	assert_eq(c.state, ExplosiveComponentScript.State.IDLE,
		"barrel beyond max_chain_depth must remain idle")


func test_total_cap_silently_stops_chain() -> void:
	var cfg := _cfg()
	cfg.max_chain_depth = 8
	cfg.max_total_explosions_per_chain = 2  # silent cap: no event, no fizzle
	_install(cfg)
	var a := _barrel(Vector2(0, 0))
	var b := _barrel(Vector2(100, 0))
	var c := _barrel(Vector2(200, 0))
	var d := _barrel(Vector2(300, 0))

	_trigger(cfg, a)
	_step(1)  # a (order 0)
	_step(1)  # b (order 1), ignites c
	_step(1)  # c hits the cap: freed silently, no event, does not ignite d
	await _pump()

	assert_eq(_events.size(), 2, "only the first N barrels publish events under the total cap")
	assert_eq(_events[0].detonation_order, 0)
	assert_eq(_events[1].detonation_order, 1)
	assert_eq(d.state, ExplosiveComponentScript.State.IDLE,
		"a barrel silently capped must not ignite further neighbors")


# --- Batch / profile propagation ------------------------------------------

func test_override_batch_id_used_by_root_children_allocate_their_own() -> void:
	var cfg := _cfg()
	_install(cfg)
	var a := _barrel(Vector2(0, 0))
	var b := _barrel(Vector2(100, 0))

	_trigger(cfg, a, -1, 42)  # laser endpoint reuses batch 42
	_step(2)

	assert_eq(_events[0].batch_id, 42, "root must honor override_batch_id")
	assert_true(_events[1].batch_id != 42,
		"chain children self-allocate a fresh batch_id (no override propagation)")
	assert_true(_events[1].batch_id > 0, "child batch_id must come from CombatEventBus")


func test_laser_feedback_profile_propagates_through_entire_chain() -> void:
	var cfg := _cfg()
	_install(cfg)
	var a := _barrel(Vector2(0, 0))
	var b := _barrel(Vector2(100, 0))

	_trigger(cfg, a, ExplosionSystem.PROFILE_LASER_BEAM)
	_step(2)

	for ev in _events:
		assert_eq(ev.feedback_profile, ExplosionSystem.PROFILE_LASER_BEAM,
			"LASER_BEAM profile propagates to every barrel in the chain")


# --- Damage handoff (raw geometry) ----------------------------------------

func test_raw_geometry_passed_unchanged_to_take_damage() -> void:
	var cfg := _cfg()
	cfg.explosion_radius = 60.0
	cfg.base_damage = 50.0
	_install(cfg)
	var root := _barrel(Vector2(0, 0))
	# Target 30px away (inner ring, but that math is #12's job, not #5's).
	var t := _target(Vector2(30, 0))

	_trigger(cfg, root)
	_step(2)

	assert_eq(t.calls.size(), 1, "the target within explosion_radius takes one hit")
	var call: Dictionary = t.calls[0]
	assert_eq(call["amount"], 50.0, "base_damage is passed through unmodified")
	assert_eq(call["distance"], 30.0,
		"raw geometric distance is handed off (system must NOT compute F-7 factor)")
	assert_eq(call["radius"], 60.0, "raw explosion_radius is handed off")
	assert_eq(call["profile"], ExplosionSystem.PROFILE_EXPLOSION)
	assert_eq(_events[0].hit_count, 1, "event reports one damageable within radius")


# --- Occlusion -------------------------------------------------------------

func test_occluded_target_takes_no_damage() -> void:
	var cfg := _cfg()
	cfg.chain_radius = 0.0           # no chain neighbors, only one damageable ray
	cfg.occlusion_raycast = true
	_install(cfg)
	# First (only) ray reports a wall hit → target is occluded.
	var q := ExplosionQueryWrapperScript.new()
	q.set_ray_stubs([{"position": Vector2(15, 0)}])
	ExplosionSystem.test_set_query(q)

	var root := _barrel(Vector2(0, 0))
	var t := _target(Vector2(30, 0))

	_trigger(cfg, root)
	_step(2)

	assert_eq(t.calls.size(), 0, "an occluded target must take no damage")
	assert_eq(_events[0].hit_count, 1,
		"occluded targets are still counted in hit_count (VFX weight); only damage is skipped")


# --- Per-barrel config -----------------------------------------------------

func test_per_barrel_config_overrides_system_config_on_detonation() -> void:
	var cfg := _cfg()
	cfg.explosion_radius = 60.0
	cfg.base_damage = 50.0
	cfg.chain_radius = 100.0
	_install(cfg)

	# Root at 0, child barrel at 100. Child carries its OWN config with a
	# different base_damage; the system must use it when the child blows.
	var child_cfg := _cfg()
	child_cfg.explosion_radius = 60.0
	child_cfg.base_damage = 77.0
	child_cfg.chain_radius = 100.0

	var root = _barrel(Vector2(0, 0))
	var child_barrel = _barrel(Vector2(100, 0), child_cfg)
	# Target at 130: 130px from root (outside root radius 60) but 30px from
	# child (inside child radius 60) → only the child's explosion can hit it.
	var t = _target(Vector2(130, 0))

	_trigger(cfg, root)
	_step(1)  # root blows (cannot reach target at 130)
	_step(1)  # child blows using child_cfg

	assert_eq(t.calls.size(), 1, "only the child's own explosion reaches the target")
	assert_eq(t.calls[0]["amount"], 77.0,
		"the detonating barrel's own config base_damage must be applied")
