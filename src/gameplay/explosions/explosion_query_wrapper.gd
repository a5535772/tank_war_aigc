class_name ExplosionQueryWrapper
extends RefCounted

## Injectable physics query wrapper for ExplosionSystem (ADR-0013 test seam).
##
## Production delegates to PhysicsDirectSpaceState2D for circle intersect_shape
## (damage zone + chain discovery) and raycast (occlusion). GUT tests set canned
## results via set_*_stub(), making spatial queries deterministic without real
## level geometry or the physics server.

## When true, all query methods return stubbed results.
var _use_stubs: bool = false

## Canned results for intersect_shape: Array of collider Nodes.
## One entry per call; calls beyond the array length return [].
var _shape_stubs: Array = []
var _shape_call_index: int = 0

## Canned results for intersect_ray: Dictionary per call (empty = no hit).
## One entry per call; calls beyond the array length return {}.
var _ray_stubs: Array = []
var _ray_call_index: int = 0


## Set canned intersect_shape results. Each element is an Array of collider Nodes
## returned by successive intersect_shape calls.
func set_shape_stubs(results: Array) -> void:
	_shape_stubs = results.duplicate()
	_shape_call_index = 0
	_use_stubs = true


## Set canned intersect_ray results. Each element is a Dictionary (empty = no hit)
## returned by successive intersect_ray calls.
func set_ray_stubs(results: Array) -> void:
	_ray_stubs = results.duplicate()
	_ray_call_index = 0
	_use_stubs = true


## Clear all stubs so subsequent calls use the real physics server.
func clear_stubs() -> void:
	_use_stubs = false
	_shape_stubs.clear()
	_shape_call_index = 0
	_ray_stubs.clear()
	_ray_call_index = 0


## Circle overlap query at [position] with [radius] px.
## Returns Array of collider Node2Ds within the circle.
## [mask] = collision layer mask; [exclude] = Array[RID] to exclude.
func intersect_shape(world: World2D, position: Vector2, radius: float,
		mask: int, exclude: Array) -> Array[Node2D]:
	if _use_stubs:
		if _shape_call_index < _shape_stubs.size():
			var result: Array = _shape_stubs[_shape_call_index]
			_shape_call_index += 1
			return result
		return []

	var circle := CircleShape2D.new()
	circle.radius = radius

	var params := PhysicsShapeQueryParameters2D.new()
	params.shape = circle
	params.transform = Transform2D(0.0, position)
	params.collision_mask = mask
	params.collide_with_areas = false
	params.collide_with_bodies = true
	params.exclude = exclude

	var raw: Array[Dictionary] = world.direct_space_state.intersect_shape(params, 256)
	var result: Array[Node2D] = []
	for entry in raw:
		var collider: Object = entry.get("collider", null)
		if collider != null and collider is Node2D:
			result.append(collider)
	return result


## Raycast from [origin] to [target] against [mask] layer.
## Returns Dictionary with "position" (Vector2) if a wall is hit, or {} if clear.
## [exclude] = Array[RID] to exclude (the barrel itself + the target).
func intersect_ray(world: World2D, origin: Vector2, target: Vector2,
		mask: int, exclude: Array) -> Dictionary:
	if _use_stubs:
		if _ray_call_index < _ray_stubs.size():
			var result: Dictionary = _ray_stubs[_ray_call_index]
			_ray_call_index += 1
			return result
		return {}

	var params := PhysicsRayQueryParameters2D.create(origin, target, mask, exclude)
	params.hit_from_inside = true
	params.collide_with_areas = false
	params.collide_with_bodies = true
	return world.direct_space_state.intersect_ray(params)
