extends "res://tests/mocks/isolated_gut_test.gd"

## Arena wave-3 barrel-chain regressions (user report 2026-08-17).
##
## Two bugs were reported in one playtest:
##   1. The battle BGM played only once (fixed in arena.gd, not covered here).
##   2. A barrel "in the middle" exploded but did not disappear, and the barrel
##      seemed to explode together with a bomber.
##
## Root cause of #2 (reproduced headless): a suicide Bomber triggers its own
## ExplosiveComponent with itself as instigator, then queue_frees itself in the
## same frame — but the barrel's fuse is 0.22s, so when it detonates the typed
## instigator param receives a FREED Object. GDScript aborts _detonate_now at
## take_damage: no damage dealt, no explosion event, no chain propagation, and
## the barrel leaks as DETONATED in the "explosives" group.
##
## Fix: ExplosionSystem._detonate_now collapses a freed instigator to null
## (take_damage guards null). These tests lock that behavior in:
##   - bomber-kill: barrel detonates, damages a point-blank target, frees clean.
##   - center ignition: the 3x3 cluster + reachable static line chain fully;
##     the only barrels left are the 3 geometrically-disconnected static ones.

const STEP := 0.05

const ExplosionConfigScript := preload("res://src/gameplay/explosions/explosion_config.gd")
const ExplosiveComponentScript := preload("res://src/gameplay/explosions/explosive_component.gd")
const ExplosionQueryWrapperScript := preload("res://src/gameplay/explosions/explosion_query_wrapper.gd")
const DamageableScript := preload("res://src/combat/damageable_component_2d.gd")
const BOMBER_SCENE := preload("res://src/gameplay/enemies/bomber.tscn")

# Real arena positions (arena.tscn + _spawn_wave3_barrel_cluster).
const CLUSTER := [
	Vector2(0, 0), Vector2(72, 0), Vector2(-72, 0), Vector2(0, 72), Vector2(0, -72),
	Vector2(72, 72), Vector2(-72, 72), Vector2(72, -72), Vector2(-72, -72),
]
const STATIC := [
	Vector2(-320, 200), Vector2(-180, 200), Vector2(-40, 200), Vector2(100, 200),
	Vector2(240, 200), Vector2(380, 220), Vector2(520, 240), Vector2(-520, -160),
	Vector2(420, -180),
]
# After igniting the center barrel: these 3 static barrels legitimately stay —
# (520,240) is past max_chain_depth=4, the other two are beyond chain_radius.
const EXPECTED_LEFT_OVER := [
	Vector2(520, 240), Vector2(-520, -160), Vector2(420, -180),
]

var _root: Node2D
var _bomber: Bomber = null
var _spawned: Array[ExplosiveComponent] = []


## Records take_damage calls (point-blank player surrogate).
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
		calls.append({"amount": amount})


func before_each() -> void:
	super()
	ExplosionSystem.process_mode = Node.PROCESS_MODE_DISABLED
	ExplosionSystem._test_reset()
	_root = Node2D.new()
	add_child(_root)


func after_each() -> void:
	if is_instance_valid(_bomber):
		_bomber.free()
	for b in _spawned:
		if is_instance_valid(b):
			b.free()
	_spawned.clear()
	if is_instance_valid(_root):
		_root.free()
	ExplosionSystem._test_reset()
	ExplosionSystem.process_mode = Node.PROCESS_MODE_INHERIT
	super()


## Real production config (config/explosions.tres), so geometry matches the game.
func _production_cfg() -> ExplosionConfigScript:
	var c := ExplosionConfigScript.new()
	c.explosion_radius = 120.0
	c.base_damage = 50.0
	c.explosion_inner_ratio = 0.8
	c.chain_radius = 200.0
	c.max_chain_depth = 4
	c.max_total_explosions_per_chain = 32
	c.fuse_warn_sec = 0.22
	c.fuse_hop_delay_sec = 0.13
	c.max_raycasts_per_explosion = 8
	c.max_total_raycasts_per_frame = 512
	c.occlusion_raycast = false
	return c


func _barrel(pos: Vector2, cfg) -> ExplosiveComponentScript:
	var b := ExplosiveComponentScript.new()
	_root.add_child(b)
	b.global_position = pos
	b.test_set_config(cfg)
	_spawned.append(b)
	return b


func _bomber_at(pos: Vector2) -> void:
	_bomber = BOMBER_SCENE.instantiate() as Bomber
	_root.add_child(_bomber)
	_bomber.global_position = pos


func _target(pos: Vector2) -> _FakeDamageable:
	var e := Node2D.new()
	_root.add_child(e)
	e.global_position = pos
	var f := _FakeDamageable.new()
	e.add_child(f)
	return f


func _step(ticks: int) -> void:
	for i in ticks:
		ExplosionSystem._physics_process(STEP)


func _pump() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func _leftover_positions() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("explosives"):
		if is_instance_valid(n) and n is ExplosiveComponentScript:
			out.append(Vector2(roundi((n as Node2D).global_position.x),
				roundi((n as Node2D).global_position.y)))
	return out


# --- Regression: bomber barrel must not leak / must still deal damage ---------

func test_bomber_killed_reparented_barrel_detonates_damages_and_frees() -> void:
	var cfg := _production_cfg()
	ExplosionSystem.test_set_config(cfg)
	ExplosionSystem.test_set_query(ExplosionQueryWrapperScript.new())

	_bomber_at(Vector2(0, 0))
	var barrel := _bomber.get_node("ExplosiveComponent") as ExplosiveComponent
	var t := _target(Vector2(0, 30))  # the player the bomber just rammed

	_bomber.on_death()  # player bullet kills it
	await _pump()

	_step(8)   # 0.22s fuse ≈ 5 steps, + detonation
	await _pump()

	assert_eq(t.calls.size(), 1,
		"the bomber's explosion must damage the point-blank target even though "
		+ "the instigator (bomber body) was freed before the fuse elapsed")
	assert_false(is_instance_valid(barrel),
		"the reparented bomber barrel must be freed after detonation, not leak")
	assert_eq(_leftover_positions().size(), 0,
		"no explosive may remain in the group after the bomber's barrel settles")


# --- Regression: center ignition chains the cluster + reachable static line ----

func test_center_ignition_chains_cluster_and_reachable_static_barrels() -> void:
	var cfg := _production_cfg()
	ExplosionSystem.test_set_config(cfg)
	ExplosionSystem.test_set_query(ExplosionQueryWrapperScript.new())

	for p in STATIC:
		_barrel(p, cfg)
	for p in CLUSTER:
		_barrel(p, cfg)
	# Wave-3: a bomber kiting the player through the center cluster.
	_bomber_at(Vector2(0, 2))
	# Let the bomber's DamageableComponent2D finish its deferred "damageable"
	# group join before the chain queries it (production pumps frames naturally).
	await _pump()

	var center := _spawned[STATIC.size()]  # CLUSTER[0] == (0,0)
	center.trigger_explosion(null, center.global_position, cfg,
		-1, -1, -1, center.global_position)

	_step(40)  # root warn (5 steps) + full depth-4 walk (4×3 hops)
	await _pump()

	assert_false(is_instance_valid(center), "the ignited center barrel must be freed")
	var leftovers := _leftover_positions()
	assert_eq(leftovers.size(), EXPECTED_LEFT_OVER.size(),
		"only the 3 geometrically-disconnected static barrels may remain")
	for p in EXPECTED_LEFT_OVER:
		assert_true(leftovers.has(p),
			"expected leftover barrel at %s to stay (seen %s)" % [p, leftovers])
	# The bomber must also be gone (killed by its own chain-ignited barrel).
	assert_true(not is_instance_valid(_bomber),
		"a bomber in the cluster must be destroyed by the chain, not linger")
