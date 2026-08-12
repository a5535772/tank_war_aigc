class_name PhysicsQueryWrapper
extends RefCounted

## Injectable physics query wrapper (ADR-0011 test seam).
##
## Production delegates to PhysicsDirectSpaceState2D for wall raycasts and
## CapsuleShape2D intersect_shape queries. GUT tests set canned results via
## set_wall_result / set_shape_result, making beam geometry and dedup assertions
## deterministic without real level geometry or the physics server.
##
## The CapsuleShape2D (radius=LASER_WIDTH/2=13px) is the PRIMARY approach per
## ADR-0011. If the 4.6.3 spike reveals broadphase issues with extreme-aspect
## capsules, this wrapper can switch to the manual point-to-segment fallback
## transparently — tests assert the same interface either way.

var _stub_wall: Dictionary = {}
var _stub_shape: Array = []
var _has_stub: bool = false


## Preload canned results: [wall] is a Dictionary (empty = no hit), [shape] is
## an Array of collider nodes ([] = nothing in beam).
func set_stub_results(wall: Dictionary, shape: Array) -> void:
	_stub_wall = wall
	_stub_shape = shape
	_has_stub = true


## Clear stubs so subsequent calls use the real physics server.
func clear_stubs() -> void:
	_has_stub = false
	_stub_wall = {}
	_stub_shape = []


## Raycast from [origin] along [direction] for [max_range] px.
## Returns Dictionary with "position" (Vector2) if a wall is hit, or {} if clear.
## Production uses PhysicsRayQueryParameters2D with hit_from_inside=true.
func wall_raycast(world: World2D, origin: Vector2, direction: Vector2,
		max_range: float, mask: int, exclude: Array) -> Dictionary:
	if _has_stub:
		return _stub_wall
	var target: Vector2 = origin + direction * max_range
	var params := PhysicsRayQueryParameters2D.create(origin, target, mask, exclude)
	params.hit_from_inside = true
	return world.direct_space_state.intersect_ray(params)


## Capsule overlap query along the beam segment [origin] → [beam_end].
## [capsule_radius] is LASER_WIDTH/2 (13px). [mask] = ENEMIES|PROJECTILES|EXPLOSIVES.
## Returns Array of collider nodes (may include duplicates — caller deduplicates).
## Production: single CapsuleShape2D intersect_shape. Fallback: manual distance
## check iterating relevant groups (prototype-proven, swapped transparently).
func beam_shape_query(world: World2D, origin: Vector2, beam_end: Vector2,
		capsule_radius: float, mask: int, exclude: Array) -> Array:
	if _has_stub:
		return _stub_shape

	var aim_dir: Vector2 = (beam_end - origin).normalized()
	if aim_dir.length_squared() < 0.0001:
		return []
	var beam_length: float = origin.distance_to(beam_end)
	var segment_center: Vector2 = (origin + beam_end) * 0.5

	var capsule := CapsuleShape2D.new()
	capsule.radius = capsule_radius
	capsule.height = max(beam_length, 0.001)

	var params := PhysicsShapeQueryParameters2D.new()
	params.shape = capsule
	# CapsuleShape2D's axis is along Y by default; rotate +90deg so the axis
	# aligns with the beam direction (aim_dir), not perpendicular to it.
	params.transform = Transform2D(aim_dir.angle() + PI / 2.0, segment_center)
	params.collision_mask = mask
	params.collide_with_areas = true
	params.exclude = exclude
	params.collide_with_bodies = true

	return world.direct_space_state.intersect_shape(params, 256)


## Manual point-to-segment distance fallback (ADR-0011 Alternative 4).
## Iterates nodes in [groups] (e.g. ["enemy", "projectiles"]), tests each node's
## global_position against the beam segment with [capsule_radius] tolerance.
## Returns Array of qualifying Node2Ds. Used when CapsuleShape2D is unavailable
## or the engine spike reveals broadphase problems with extreme-aspect capsules.
func manual_beam_query(world: World2D, origin: Vector2, beam_end: Vector2,
		capsule_radius: float, groups: Array[StringName]) -> Array:
	var aim_dir: Vector2 = (beam_end - origin)
	var beam_length: float = aim_dir.length()
	if beam_length < 0.0001:
		return []
	aim_dir = aim_dir / beam_length

	var hits: Array = []
	for group_name in groups:
		for node in Engine.get_main_loop().get_nodes_in_group(group_name):
			if not is_instance_valid(node) or not node is Node2D:
				continue
			var t: float = clamp(
				(node.global_position - origin).dot(aim_dir), 0.0, beam_length)
			var closest: Vector2 = origin + aim_dir * t
			if closest.distance_squared_to(node.global_position) <= capsule_radius * capsule_radius:
				hits.append(node)
	return hits
