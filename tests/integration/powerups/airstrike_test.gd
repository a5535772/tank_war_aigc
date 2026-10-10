extends "res://tests/mocks/isolated_gut_test.gd"

## Integration tests for the AIRSTRIKE pickup execution (#6 power-ups, M2
## story 6 — rule 15, AC-10/11/17).
##
## Drives the real AirstrikeExecutor against REAL DamageableComponent2D
## entities mounted in the scene tree (full death path: damage events,
## hit-stop, energy settlement and drop filtering all run on the real
## pipeline). Covers: every normal enemy in the "enemy" group is executed
## by one shared action_id with EXPLOSION damage and feedback_profile 5;
## elites take the flat heavy hit and survive; the "explosives" group is
## NEVER touched (no chain detonation); the player is never a target; an
## empty arena is a safe no-op.

const AirstrikeExecutorScript := preload("res://src/gameplay/powerups/airstrike_executor.gd")

const AIRSTRIKE_PROFILE := 5
const LETHAL_AMOUNT := 999.0
const HEAVY_DAMAGE := 50.0


class _EnemyBody extends Node2D:
	var elite: bool = false

	func _ready() -> void:
		add_to_group("enemy")

	func is_airstrike_elite() -> bool:
		return elite


class _BarrelDummy extends Node2D:
	var trigger_calls: int = 0

	func _ready() -> void:
		add_to_group("explosives")

	# ExplosiveComponent.trigger_explosion stand-in: the executor must never
	# call anything on the explosives group.
	func trigger_explosion(_a = null, _b = null, _c = null, _d = null) -> void:
		trigger_calls += 1


class _PlayerBody extends Node2D:
	func _ready() -> void:
		add_to_group("player")

	func get_player_index() -> int:
		return 0


var _root: Node2D
var _tank: _PlayerBody
var _tank_comp: DamageableComponent2D
var _barrel: _BarrelDummy


func before_each() -> void:
	super()
	_root = Node2D.new()
	add_child(_root)
	_tank = _PlayerBody.new()
	_root.add_child(_tank)
	_tank_comp = DamageableComponent2D.new()
	_tank_comp.max_health = 100
	_tank.add_child(_tank_comp)
	_barrel = _BarrelDummy.new()
	_root.add_child(_barrel)
	await get_tree().process_frame  # _ready + group joins


func after_each() -> void:
	if is_instance_valid(_root):
		_root.free()
	await get_tree().process_frame
	super()


## Spawn an enemy entity (root in "enemy" group + real DamageableComponent2D).
func _spawn_enemy(health: int, pos: Vector2, elite := false) -> Dictionary:
	var body := _EnemyBody.new()
	body.elite = elite
	body.position = pos
	_root.add_child(body)
	var comp := DamageableComponent2D.new()
	comp.max_health = health
	body.add_child(comp)
	var events: Array = []
	comp.damage_taken.connect(func(_eid: int, ev: DamageEvent) -> void: events.append(ev))
	await get_tree().process_frame  # _ready + "enemy"/"damageable" group joins
	return {"body": body, "comp": comp, "events": events}


func _execute(is_elite: Callable = Callable()) -> int:
	var action_id := CombatEventBus.allocate_action_id()
	AirstrikeExecutorScript.execute(_root, _tank, action_id, LETHAL_AMOUNT,
		HEAVY_DAMAGE, is_elite)
	return action_id


# --- AC-10: every normal enemy is executed in one shared action --------------

func test_airstrike_executes_all_normal_enemies_with_lethal_explosion_damage() -> void:
	# Arrange
	var e1 := await _spawn_enemy(30, Vector2(100, 0))
	var e2 := await _spawn_enemy(50, Vector2(0, 100))
	var e3 := await _spawn_enemy(100, Vector2(-100, 0))
	# Act
	var action_id := _execute()
	# Assert
	for entry in [e1, e2, e3]:
		assert_true(entry.comp.is_dead, "normal enemy must be executed by the airstrike")
		assert_eq(entry.events.size(), 1, "exactly one damage event per enemy")
		var ev: DamageEvent = entry.events[0]
		assert_eq(ev.damage_type, DamageEvent.DamageType.EXPLOSION,
			"airstrike damage is EXPLOSION (drives explosion feedback/hit-stop)")
		assert_eq(ev.feedback_profile, AIRSTRIKE_PROFILE, "feedback_profile = AIRSTRIKE (5)")
		assert_eq(ev.action_id, action_id, "all executions share one airstrike action_id")
		assert_eq(ev.instigator_player_id, 0, "the player is the instigator (energy/drops attribute)")
		assert_true(ev.is_killing_blow, "normal enemies die from the hit")


# --- AC-10: elites take the flat heavy hit and survive (M3 seam) -------------

func test_airstrike_elite_takes_heavy_damage_and_survives() -> void:
	# Arrange: one flagged elite among two normal enemies.
	var grunt := await _spawn_enemy(30, Vector2(200, 0))
	var elite := await _spawn_enemy(200, Vector2(0, 200), true)
	var is_elite := func(enemy: Node) -> bool: return enemy is _EnemyBody and enemy.elite
	# Act
	var action_id := _execute(is_elite)
	# Assert
	assert_true(grunt.comp.is_dead, "normal enemy still executed")
	assert_false(elite.comp.is_dead, "elite survives the airstrike")
	assert_eq(elite.comp.current_health, 150, "elite takes the flat 50 heavy damage (200 - 50)")
	var ev: DamageEvent = elite.events[0]
	assert_eq(ev.final_damage, int(HEAVY_DAMAGE), "elite hit is the heavy-damage amount")
	assert_false(ev.is_killing_blow)
	assert_eq(ev.feedback_profile, AIRSTRIKE_PROFILE)
	assert_eq(ev.action_id, action_id)


# --- AC-11: explosives are never triggered; the player is never hit ----------

func test_airstrike_does_not_trigger_explosives_or_harm_player() -> void:
	# Arrange
	await _spawn_enemy(30, Vector2(100, 0))
	# Act
	_execute()
	# Assert
	assert_eq(_barrel.trigger_calls, 0,
		"hard rule: the airstrike must not walk into or detonate the explosives group")
	assert_eq(_tank_comp.current_health, 100, "the airstrike never damages the player")


# --- AC-17: empty arena is a safe no-op --------------------------------------

func test_airstrike_with_no_enemies_is_safe_noop() -> void:
	# Act (no enemies spawned): must not error, must not touch player/barrels.
	_execute()
	# Assert
	assert_eq(_tank_comp.current_health, 100)
	assert_eq(_barrel.trigger_calls, 0)
