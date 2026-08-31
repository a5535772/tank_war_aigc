extends "res://tests/mocks/isolated_gut_test.gd"

## Integration tests for PickupSpawnPlanner (#14, M2 story 4 — AC-18).
##
## Wave-clear drops land in a center disk via rejection sampling against the
## REAL 2D physics space: a candidate must be (a) >= pickup_spawn_clear_px from
## the player and (b) clear of static wall geometry. Actors share the wall
## layer today (collision-layer ADR debt — enemies sit on layer value 4 just
## like ArenaFloor walls), so "wall" means a collider that is NOT a known actor
## group (enemy/player/pickups); barrels have no collision shape at all.
##
## RNG is a scripted stub (duck-typed randf()) so candidate geometry is exact:
## angle = randf()*TAU, dist = radius*sqrt(randf()).

const PlannerScript := preload("res://src/gameplay/powerups/pickup_spawn_planner.gd")

const CENTER := Vector2.ZERO
const RADIUS := 300.0
const CLEAR := 200.0

var _root: Node2D
var _planner


func before_each() -> void:
	super()
	_root = Node2D.new()
	add_child(_root)
	_planner = PlannerScript.new()


func after_each() -> void:
	if is_instance_valid(_root):
		_root.free()
	await get_tree().process_frame
	super()


# --- Fakes -------------------------------------------------------------------

class _ScriptedRng extends RefCounted:
	var values: Array[float] = []

	func randf() -> float:
		return values.pop_front()


func _rng(values: Array) -> _ScriptedRng:
	var r := _ScriptedRng.new()
	r.values.assign(values)
	return r


## A real static body on the wall layer (0x4 — matches ArenaFloor today).
func _wall(at: Vector2, radius: float = 40.0, in_enemy_group := false) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.collision_layer = 0x4
	body.collision_mask = 0
	body.position = at
	if in_enemy_group:
		body.add_to_group("enemy")
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = radius
	shape.shape = circle
	body.add_child(shape)
	_root.add_child(body)
	# Bodies need physics frames to become visible to space-state queries.
	await get_tree().physics_frame
	await get_tree().physics_frame
	return body


func _space_state() -> PhysicsDirectSpaceState2D:
	return _root.get_world_2d().direct_space_state


# --- AC-18: center disk + player clear distance ------------------------------

func test_wave_position_accepts_candidate_inside_disk_and_far_from_player() -> void:
	# Arrange: angle = 0.25*TAU (straight down), dist = 300 → (0, 300);
	# player at (0, 500) is exactly CLEAR px away (strict `<` passes).
	var rng := _rng([0.25, 1.0])
	# Act
	var pos: Vector2 = _planner.sample_wave_position(
		CENTER, RADIUS, CLEAR, Vector2(0, 500), _space_state(), rng)
	# Assert
	assert_almost_eq(pos.x, 0.0, 0.5)
	assert_almost_eq(pos.y, 300.0, 0.5)
	assert_lte(pos.distance_to(CENTER), RADIUS + 0.5, "stays inside the center disk")


func test_rejects_candidate_too_close_to_player_and_retries() -> void:
	# Arrange: player at (150, 0). Attempt 1: angle 0, dist 300 → (300, 0),
	# 150px from player → reject. Attempt 2: angle PI, dist 300 → (-300, 0),
	# 450px → accept.
	var rng := _rng([0.0, 1.0, 0.5, 1.0])
	# Act
	var pos: Vector2 = _planner.sample_wave_position(
		CENTER, RADIUS, CLEAR, Vector2(150, 0), _space_state(), rng)
	# Assert
	assert_almost_eq(pos.x, -300.0, 0.5, "rejected the too-close candidate and retried")


func test_rejects_candidate_overlapping_wall_geometry() -> void:
	# Arrange: wall circle covers the first candidate (300, 0); player far.
	await _wall(Vector2(300, 0))
	var rng := _rng([0.0, 1.0, 0.5, 1.0])
	# Act
	var pos: Vector2 = _planner.sample_wave_position(
		CENTER, RADIUS, CLEAR, Vector2(0, 500), _space_state(), rng)
	# Assert
	assert_almost_eq(pos.x, -300.0, 0.5, "candidate inside a wall was rejected")


func test_enemy_bodies_do_not_count_as_wall_geometry() -> void:
	# Collision-layer debt: enemies share layer 0x4 with walls. A body in the
	# "enemy" group must NOT block pickup placement (GDD only requires WALLS).
	# Arrange
	await _wall(Vector2(300, 0), 40.0, true)
	var rng := _rng([0.0, 1.0])
	# Act
	var pos: Vector2 = _planner.sample_wave_position(
		CENTER, RADIUS, CLEAR, Vector2(0, 500), _space_state(), rng)
	# Assert
	assert_almost_eq(pos.x, 300.0, 0.5, "enemy bodies are actors, not walls")


func test_falls_back_to_center_when_every_attempt_fails() -> void:
	# Edge case 8: player standing dead-center makes every candidate (all
	# zeros → center itself) too close; after MAX_ATTEMPTS the exact center is
	# returned (level geometry guarantees the center is walkable).
	var rng := _rng([])
	for i in 40:
		rng.values.append(0.0)
	# Act
	var pos: Vector2 = _planner.sample_wave_position(
		CENTER, RADIUS, CLEAR, CENTER, _space_state(), rng)
	# Assert
	assert_eq(pos, CENTER, "fallback is the exact arena center")


# --- Rule 19: stacking nudge ---------------------------------------------------

func test_nudge_off_pickups_moves_position_off_overlapping_pickup() -> void:
	# Arrange: an existing pickup at (100, 100); a new drop lands on the same
	# spot. angle 0 → nudges +X by STACK_NUDGE_PX (30 > the 28 overlap radius,
	# so a single roll clears it).
	var existing := Node2D.new()
	existing.position = Vector2(100, 100)
	_root.add_child(existing)
	var rng := _rng([0.0])
	# Act
	var pos: Vector2 = _planner.nudge_off_pickups(Vector2(100, 100), [existing], rng)
	# Assert
	assert_almost_eq(pos.x, 130.0, 0.5, "overlapping pickup nudged aside (rule 19: never merge)")
	assert_almost_eq(pos.y, 100.0, 0.5)


func test_nudge_off_pickups_unchanged_when_no_overlap() -> void:
	# Arrange
	var existing := Node2D.new()
	existing.position = Vector2(900, 0)
	_root.add_child(existing)
	var rng := _rng([])  # must not roll at all
	# Act
	var pos: Vector2 = _planner.nudge_off_pickups(Vector2.ZERO, [existing], rng)
	# Assert
	assert_eq(pos, Vector2.ZERO)
	assert_eq(rng.values.size(), 0, "no RNG consumed when nothing overlaps")
