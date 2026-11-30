extends "res://tests/mocks/isolated_gut_test.gd"

## Integration tests for the Lv2 star-shell mini-blast (#6 power-ups, M2 story
## 8 — powerups.md F-2, AC-7).
##
## Drives the REAL Bullet._apply_damage against REAL DamageableComponent2D
## entities so the whole chain runs: the bullet-side star gate, the virtual
## shell explosion (ExplosionSystem.apply_shell_explosion), and #12's real F-7
## falloff numbers. Barrels are a stand-in that only counts trigger_explosion
## calls (the real fuse-walk chain is #5's own tested path).
##
## AC-7 asserts: the direct-hit target eats the bullet only (no single-shot
## double-dip); a 60px neighbor eats the F-7 outer-ring falloff; a 56px
## (0.8r) neighbor eats full; a >70px target eats nothing; a 35px barrel is
## triggered once while a 35-70px ring barrel is not; the player is untouched;
## and at Lv1 / reflected / enemy rounds the shell never fires.

const BULLET_SCENE := preload("res://src/gameplay/weapons/bullet.tscn")

const DIRECT := 0   # DamageEvent.DamageType.DIRECT
const EXPLOSION := 1  # DamageEvent.DamageType.EXPLOSION


class _PlayerBody extends Node2D:
	func _ready() -> void:
		add_to_group("player")

	func get_player_index() -> int:
		return 0


class _BarrelDummy extends Node2D:
	var trigger_calls: int = 0

	func _ready() -> void:
		add_to_group("explosives")

	# ExplosiveComponent.trigger_explosion stand-in: the shell must call this
	# exactly once for barrels in the 0.5r inner ring and never in the ring band.
	func trigger_explosion(_a = null, _b = null, _c = null, _d = null) -> void:
		trigger_calls += 1


var _root: Node2D
var _player: _PlayerBody
var _player_comp: DamageableComponent2D
var _shell_events: Array = []
var _cb: Callable


func before_each() -> void:
	super()
	_root = Node2D.new()
	add_child(_root)
	_player = _PlayerBody.new()
	_player.position = Vector2(0, -40)
	_root.add_child(_player)
	_player_comp = DamageableComponent2D.new()
	_player_comp.max_health = 100
	_player.add_child(_player_comp)
	_shell_events.clear()
	_cb = Callable(self, "_on_explosion")
	CombatEventBus.explosion_detonated.connect(_cb)


func after_each() -> void:
	if _cb.is_valid() and CombatEventBus.explosion_detonated.is_connected(_cb):
		CombatEventBus.explosion_detonated.disconnect(_cb)
	if is_instance_valid(_root):
		_root.free()
	await get_tree().process_frame
	super()


## The shell is a *virtual* explosion: it must NOT publish explosion_detonated
## (that would roll a spurious barrel drop). Only its ignited barrels do.
func _on_explosion(_event) -> void:
	_shell_events.append(_event)


## A damageable entity: Node2D root + real DamageableComponent2D child, the same
## shape the shell's "damageable" group walk sees. Joins the group on the next
## deferred flush.
func _target(pos: Vector2, health: int = 100) -> Dictionary:
	var body := Node2D.new()
	body.position = pos
	_root.add_child(body)
	var comp := DamageableComponent2D.new()
	comp.max_health = health
	body.add_child(comp)
	var events: Array = []
	comp.damage_taken.connect(func(_eid: int, ev: DamageEvent) -> void: events.append(ev))
	return {"body": body, "comp": comp, "events": events}


## A player-owned Lv2 shell round. The damage value is arbitrary for this blast
## test; the 2026-11-30 star table uses 24, but blasting does not depend on it.
func _bullet(instigator: Node, player_id: int, reflected := false) -> Bullet:
	var b := BULLET_SCENE.instantiate() as Bullet
	_root.add_child(b)
	b.global_position = Vector2.ZERO
	b.configure(Vector2.RIGHT, 950.0, 22.5, instigator, player_id,
		CombatEventBus.allocate_action_id(), 0, 0, false, 1.6)
	if reflected:
		b._is_reflected = true
	return b


func _barrel(pos: Vector2) -> _BarrelDummy:
	var b := _BarrelDummy.new()
	b.position = pos
	_root.add_child(b)
	return b


# --- AC-7: the full Lv2 scenario ---------------------------------------------

func test_star_shell_lv2_hits_direct_falloff_full_none_and_barrels() -> void:
	# Arrange
	PowerupDirector.test_set_star_level(2)
	var center := _target(Vector2(0, 0))
	var n60 := _target(Vector2(60, 0))    # outer ring (56 < 60 <= 70)
	var n56 := _target(Vector2(56, 0))   # 0.8r inner boundary -> full
	var outside := _target(Vector2(80, 0))  # beyond radius
	var barrel_in := _barrel(Vector2(35, 0))   # <= 0.5r -> triggered
	var barrel_ring := _barrel(Vector2(50, 0))  # 0.5r < d <= r -> not triggered
	await get_tree().process_frame  # flush "damageable" group joins

	var bullet := _bullet(_player, 0)
	var action_id: int = bullet.action_id

	# Act: the bullet lands on the center target.
	bullet._apply_damage(center["comp"], center["body"])

	# Assert (a) direct-hit target eats the bullet only, no single-shot double-dip.
	assert_eq(center["comp"].current_health, 78,
		"center eats the DIRECT bullet only: 100 - floor(22.5)=78")
	assert_eq(center["events"].size(), 1, "exactly one damage event reaches the center")
	assert_eq(center["events"][0].damage_type, DIRECT,
		"the center hit is DIRECT, never EXPLOSION (excluded from the shell set)")

	# Assert (b) 60px neighbor eats the F-7 outer-ring falloff = 16.
	assert_eq(n60["comp"].current_health, 84,
		"60px neighbor eats 22.5*falloff(60,70) = floor(16.07) = 16")
	assert_eq(n60["events"].size(), 1, "the 60px neighbor eats one shell event")
	assert_eq(n60["events"][0].damage_type, EXPLOSION)
	assert_eq(n60["events"][0].final_damage, 16)

	# Assert (c) 56px (0.8r) neighbor eats full = 22.
	assert_eq(n56["comp"].current_health, 78, "56px (0.8r) neighbor eats full 22")
	assert_eq(n56["events"].size(), 1, "the 56px neighbor eats one shell event")
	assert_eq(n56["events"][0].final_damage, 22)

	# Assert (d) beyond 70px eats nothing.
	assert_eq(outside["comp"].current_health, 100, ">70px target takes no damage")
	assert_eq(outside["events"].size(), 0)

	# Assert (e) barrels: inner ring triggered once, ring band untouched.
	assert_eq(barrel_in.trigger_calls, 1, "35px (0.5r) barrel is triggered exactly once")
	assert_eq(barrel_ring.trigger_calls, 0, "35-70px ring barrel is NOT triggered")

	# Assert (f) the player is never hurt (friendly fire #12).
	assert_eq(_player_comp.current_health, 100, "the firing player is untouched")

	# The shell itself must not publish a barrel event.
	assert_eq(_shell_events.size(), 0,
		"a virtual shell explosion must not publish explosion_detonated")

	# Shell attribution: the blast shares the bullet's action_id.
	assert_eq(n60["events"][0].action_id, action_id,
		"the shell blast reuses the firing bullet's action_id")


# --- Gate: Lv1 never fires the shell -----------------------------------------

func test_star_shell_lv1_does_not_fire() -> void:
	PowerupDirector.test_set_star_level(1)
	var center := _target(Vector2(0, 0))
	var neighbor := _target(Vector2(40, 0))
	var barrel := _barrel(Vector2(20, 0))
	await get_tree().process_frame

	var bullet := _bullet(_player, 0)
	bullet._apply_damage(center["comp"], center["body"])

	assert_eq(center["comp"].current_health, 78, "Lv1 direct hit still applies")
	assert_eq(neighbor["comp"].current_health, 100, "Lv1 does not blast the neighbor")
	assert_eq(neighbor["events"].size(), 0)
	assert_eq(barrel.trigger_calls, 0, "Lv1 does not trigger any barrel")


# --- Gate: reflected (Duang) rounds never fire the shell ---------------------

func test_star_shell_reflected_round_does_not_fire() -> void:
	PowerupDirector.test_set_star_level(2)
	var center := _target(Vector2(0, 0))
	var neighbor := _target(Vector2(40, 0))
	var barrel := _barrel(Vector2(20, 0))
	await get_tree().process_frame

	# A reflected round is player-owned but flagged _is_reflected -> no shell.
	var bullet := _bullet(_player, 0, true)
	bullet._apply_damage(center["comp"], center["body"])

	assert_eq(neighbor["comp"].current_health, 100, "reflected round does not blast")
	assert_eq(barrel.trigger_calls, 0, "reflected round does not trigger barrels")


# --- Gate: enemy rounds never fire the shell ---------------------------------

func test_star_shell_enemy_round_does_not_fire() -> void:
	PowerupDirector.test_set_star_level(2)
	var center := _target(Vector2(0, 0))
	var neighbor := _target(Vector2(40, 0))
	var barrel := _barrel(Vector2(20, 0))
	await get_tree().process_frame

	# Enemy round: instigator_player_id = -1 -> the star gate is off.
	var bullet := _bullet(_player, -1)
	bullet._apply_damage(center["comp"], center["body"])

	assert_eq(neighbor["comp"].current_health, 100, "an enemy round never blasts")
	assert_eq(barrel.trigger_calls, 0, "an enemy round never triggers barrels")