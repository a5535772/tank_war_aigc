extends "res://tests/mocks/isolated_gut_test.gd"

## Bullet unit tests.
##
## Focuses on the cross-frame instigator-lifetime bug: enemy bullets live 2-3s,
## so the enemy that fired them can be freed while a round is still in flight.
## A freed Object passed into take_damage()'s Node-typed instigator argument
## raised a type error and the round failed to deal damage. A fired round must
## keep flying and resolve damage normally even after its firer is gone (a
## dying enemy's last shot is still a threat).

const BULLET_SCENE := preload("res://src/gameplay/weapons/bullet.tscn")

var _aux: Array[Node] = []


func after_each() -> void:
	for n in _aux:
		if is_instance_valid(n):
			n.free()
	_aux.clear()
	super()


## A damageable target: a Node2D root with a DamageableComponent2D child, the
## same shape the bullet's _find_damageable walks.
func _damageable_target(start_health: int = 100) -> Node2D:
	var root := Node2D.new()
	add_child(root)
	_aux.append(root)
	var comp := DamageableComponent2D.new()
	comp.name = "DamageableComponent2D"
	comp.max_health = start_health
	root.add_child(comp)
	return root


func _comp_of(root: Node2D) -> DamageableComponent2D:
	return root.get_node("DamageableComponent2D") as DamageableComponent2D


func _flying_bullet(instigator: Node) -> Bullet:
	var b: Node2D = BULLET_SCENE.instantiate() as Node2D
	add_child(b)
	_aux.append(b)
	# Aim straight right, baseline main-gun damage (18).
	(b as Bullet).configure(
		Vector2.RIGHT, 950.0, 18.0, instigator,
		-1, -1, 0, 0, false, 1.6)
	return b as Bullet


func test_bullet_deals_damage_with_living_instigator() -> void:
	# Baseline sanity: normal path works.
	var firer := Node2D.new()
	add_child(firer)
	_aux.append(firer)
	var target := _damageable_target()
	var b := _flying_bullet(firer)

	b._apply_damage(_comp_of(target), target)

	assert_eq(_comp_of(target).current_health, 82,
		"a clean hit must apply the bullet's damage")


func test_bullet_deals_damage_after_instigator_freed() -> void:
	# Regression: firer dies while the round is in flight. The round must still
	# hit and deal damage, not raise a freed-Object type error.
	var firer := Node2D.new()
	add_child(firer)
	_aux.append(firer)
	var target := _damageable_target()
	var b := _flying_bullet(firer)

	firer.queue_free()
	await get_tree().process_frame   # let the free actually finalize
	assert_false(is_instance_valid(firer), "setup: firer is gone")

	# Must not throw; must apply damage (100 - 18 = 82).
	b._apply_damage(_comp_of(target), target)

	assert_eq(_comp_of(target).current_health, 82,
		"a round whose firer was freed must still resolve its damage")
