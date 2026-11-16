extends "res://tests/mocks/isolated_gut_test.gd"

## DummyTarget unit tests (BENCH-01).
##
## Covers configure() driving both health cap and pool, immortal mode never
## dying while still reporting damage_taken (feedback must not be lost), normal
## mode emitting died exactly once, and set_immortal(true) refilling the pool.

const DUMMY_SCENE := preload("res://src/gameplay/enemies/dummy_target.tscn")

var _dummies: Array[DummyTarget] = []


func after_each() -> void:
	for d in _dummies:
		if is_instance_valid(d):
			d.free()
	_dummies.clear()
	super()


func _bench(health: int, immortal: bool) -> TestBenchDefinition:
	var bench := TestBenchDefinition.new()
	bench.bench_id = "unit_dummy"
	bench.display_name = "Unit Dummy"
	bench.dummy_health = health
	bench.start_immortal = immortal
	return bench


func _dummy_in_tree(health: int, immortal: bool) -> DummyTarget:
	var d := DUMMY_SCENE.instantiate() as DummyTarget
	add_child(d)
	_dummies.append(d)
	d.configure(_bench(health, immortal))
	return d


func _hit(d: DummyTarget, amount: float) -> void:
	d.get_damageable().take_damage(amount, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)


func test_configure_sets_max_and_current_health() -> void:
	var d := _dummy_in_tree(77, true)
	assert_eq(d.get_damageable().max_health, 77, "configure must set the health cap")
	assert_eq(d.get_damageable().current_health, 77, "configure must set the spawn pool")


func test_immortal_dummy_never_dies() -> void:
	var d := _dummy_in_tree(100, true)
	var deaths: Array[int] = [0]
	d.died.connect(func(_d) -> void: deaths[0] += 1)
	_hit(d, 9999.0)
	assert_eq(deaths[0], 0, "immortal dummy must not emit died")
	assert_false(d.get_damageable().is_dead, "immortal dummy must not be marked dead")
	assert_eq(d.get_damageable().current_health, d.get_damageable().max_health,
		"immortal dummy must be refilled after the hit")


func test_immortal_dummy_still_reports_damage_taken() -> void:
	var d := _dummy_in_tree(100, true)
	# Array (reference type): GDScript lambdas capture value-type locals by copy.
	var hits: Array[int] = [0]
	d.get_damageable().damage_taken.connect(func(_e, _ev) -> void: hits[0] += 1)
	_hit(d, 9999.0)
	assert_eq(hits[0], 1, "immortal mode must keep damage_taken so feedback still plays")


func test_normal_dummy_emits_died_exactly_once() -> void:
	var d := _dummy_in_tree(30, false)
	var deaths: Array[int] = [0]
	d.died.connect(func(_d) -> void: deaths[0] += 1)
	_hit(d, 20.0)
	assert_eq(deaths[0], 0, "dummy must survive a non-lethal hit")
	_hit(d, 20.0)
	assert_eq(deaths[0], 1, "killing blow must emit died exactly once")
	_hit(d, 20.0)
	assert_eq(deaths[0], 1, "hits after death must not re-emit died")


func test_set_immortal_true_refills_health() -> void:
	var d := _dummy_in_tree(100, false)
	_hit(d, 60.0)
	assert_eq(d.get_damageable().current_health, 40, "sanity: normal mode takes damage")
	d.set_immortal(true)
	assert_eq(d.get_damageable().current_health, 100, "set_immortal(true) must refill the pool")
	assert_true(d.get_damageable().immortal, "set_immortal(true) must enable immortal")


func test_dummy_joins_bench_group_and_is_not_a_player() -> void:
	var d := _dummy_in_tree(100, true)
	assert_true(d.is_in_group("bench_dummy"), "panel lookup relies on the bench_dummy group")
	assert_eq(d.get_player_index(), -1, "dummy must report -1 so friendly-fire rules never apply")
