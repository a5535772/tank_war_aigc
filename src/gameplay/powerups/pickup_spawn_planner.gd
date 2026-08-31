class_name PickupSpawnPlanner
extends RefCounted

## Stateless placement for field pickups (#14, rules 18-19 / edge case 8).
##
## Wave-clear drops land in a center DISK via rejection sampling: a candidate
## must be (a) at least `clear_px` from the player (anti face-drop, rule 19)
## and (b) clear of static wall geometry (edge case 8 — never inside a wall or
## outside the map). After MAX_ATTEMPTS failed candidates the exact arena
## center is returned: level geometry is authored with a walkable center, so
## the fallback always yields a reachable pickup.
##
## Kill/barrel drops use the event position directly (the death happened in
## walkable space). [nudge_off_pickups] then resolves stacking: drops landing
## on an existing pickup get a tiny random offset instead of merging (rule 19).
##
## Collision-layer note: walls and enemies currently SHARE layer value 0x4
## (collision-layer ADR debt). Point queries therefore mask 0x4 but treat
## known ACTOR groups ("enemy"/"player"/"pickups") as non-blocking — only
## static geometry rejects a candidate. Barrels have no collision shape.

## Wall / blocking geometry layer (matches ArenaFloor collision_layer = 0x4
## and bullet.gd's wall test). Revisit when the collision-layer ADR lands.
const WALL_QUERY_MASK := 0x4
## Rejection-sample budget before falling back to the exact center.
const MAX_ATTEMPTS := 12
## Stacking: min distance between two pickups, and the per-roll nudge step.
const STACK_OVERLAP_PX := 28.0
## One nudge already exceeds the overlap radius, so a single roll clears a
## one-pickup overlap (further rolls only happen with clustered pickups).
const STACK_NUDGE_PX := 30.0
const STACK_MAX_NUDGES := 6

## Actor groups that share the wall layer but never block pickup placement.
const ACTOR_GROUPS := ["enemy", "player", "pickups"]


## Sample a wave-clear pickup position.
## [center] is the arena center; [radius] the center-disk radius;
## [clear_px] the minimum player distance; [space_state] the Arena's 2D space
## state; [rng] a duck-typed randf() source (production: RandomNumberGenerator).
func sample_wave_position(center: Vector2, radius: float, clear_px: float,
		player_pos: Vector2, space_state: PhysicsDirectSpaceState2D, rng) -> Vector2:
	for _i in MAX_ATTEMPTS:
		var candidate := _point_in_disk(center, radius, rng)
		if candidate.distance_to(player_pos) < clear_px:
			continue
		if not _overlaps_wall(candidate, space_state):
			return candidate
	# Edge case 8: the center is authored walkable — guaranteed reachable.
	return center


## Nudge [pos] until it no longer overlaps any existing pickup node (rule 19:
## overlapping pickups get a tiny offset, they never merge). [existing] are
## Node2D pickups (the "pickups" group). Returns the original pos when clear.
func nudge_off_pickups(pos: Vector2, existing: Array, rng) -> Vector2:
	var result := pos
	for _attempt in STACK_MAX_NUDGES:
		if not _overlaps_pickup(result, existing):
			return result
		var angle: float = rng.randf() * TAU
		result = result + Vector2.RIGHT.rotated(angle) * STACK_NUDGE_PX
	return result


# --- Internal ----------------------------------------------------------------

## Uniform point in a disk (sqrt radius avoids center clumping). Consumes two
## randf() rolls: angle, then radius.
func _point_in_disk(center: Vector2, radius: float, rng) -> Vector2:
	var angle: float = rng.randf() * TAU
	var dist: float = radius * sqrt(rng.randf())
	return center + Vector2.RIGHT.rotated(angle) * dist


func _overlaps_wall(point: Vector2, space_state: PhysicsDirectSpaceState2D) -> bool:
	if space_state == null:
		return false
	# Godot 4.6 signature: position lives on the params object and the call is
	# intersect_point(params, max_results) (the old (pos, n, params) form is gone).
	var params := PhysicsPointQueryParameters2D.new()
	params.position = point
	params.collide_with_bodies = true
	params.collide_with_areas = false
	params.collision_mask = WALL_QUERY_MASK
	var hits: Array[Dictionary] = space_state.intersect_point(params, 16)
	for hit in hits:
		var collider: Object = hit.get("collider")
		if collider is Node:
			var node := collider as Node
			var is_actor := false
			for group in ACTOR_GROUPS:
				if node.is_in_group(group):
					is_actor = true
					break
			if not is_actor:
				return true
	return false


func _overlaps_pickup(pos: Vector2, existing: Array) -> bool:
	for node in existing:
		if not is_instance_valid(node):
			continue
		if node is Node2D and (node as Node2D).global_position.distance_to(pos) < STACK_OVERLAP_PX:
			return true
	return false
