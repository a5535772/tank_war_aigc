class_name DummyTarget
extends StaticBody2D

## Stationary practice target for the test-bench levels.
##
## Takes damage and plays the full feel kit through the normal DamageableComponent2D
## pipeline, but never moves, never fires and is controlled by a
## [TestBenchDefinition]. In immortal mode it reports every hit yet refills
## before death; in normal mode it dies and the Arena respawns it.

signal died(dummy: DummyTarget)

const OUTER_R := 24.0
const C_RING := Color(0.62, 0.62, 0.62)
const C_RING_DARK := Color(0.32, 0.32, 0.32)
const C_AMBER := Color(1.0, 0.72, 0.2)

var _damageable: DamageableComponent2D
var _bench: TestBenchDefinition
var _dead := false


func _ready() -> void:
	add_to_group("bench_dummy")
	_damageable = $DamageableComponent2D
	_damageable.entity_died.connect(_on_entity_died)


## Apply the bench definition (health cap + starting immortal mode).
func configure(bench: TestBenchDefinition) -> void:
	_bench = bench
	_damageable.apply_max_health(bench.dummy_health)
	_damageable.immortal = bench.start_immortal
	queue_redraw()


## Toggle immortal mode at runtime (F3 panel). Turning it on refills the pool.
func set_immortal(enabled: bool) -> void:
	_damageable.immortal = enabled
	if enabled:
		refill()


## Restore full health.
func refill() -> void:
	_damageable.current_health = _damageable.max_health


## Accessor for the F3 panel readouts.
func get_damageable() -> DamageableComponent2D:
	return _damageable


## Duck-typed enemy contract shared with RedTurret / EnemyTank.
func get_player_index() -> int:
	return -1


## Called by DamageableComponent2D after a killing blow (normal mode only).
## Guarded because the component both calls this directly and emits entity_died.
func on_death() -> void:
	if _dead:
		return
	_dead = true
	died.emit(self)


func _on_entity_died(_entity_id: int, _killer_id: int, _damage_type: int, _pos: Vector2) -> void:
	on_death()


func _draw() -> void:
	draw_circle(Vector2.ZERO, OUTER_R, C_RING_DARK)
	draw_arc(Vector2.ZERO, OUTER_R, 0.0, TAU, 40, C_RING, 3.0, true)
	draw_arc(Vector2.ZERO, OUTER_R * 0.66, 0.0, TAU, 32, C_RING, 2.0, true)
	draw_arc(Vector2.ZERO, OUTER_R * 0.33, 0.0, TAU, 24, C_AMBER, 2.0, true)
	draw_circle(Vector2.ZERO, 3.0, C_AMBER)
	var arm := OUTER_R + 6.0
	draw_line(Vector2(-arm, 0.0), Vector2(arm, 0.0), C_AMBER, 1.5, true)
	draw_line(Vector2(0.0, -arm), Vector2(0.0, arm), C_AMBER, 1.5, true)
