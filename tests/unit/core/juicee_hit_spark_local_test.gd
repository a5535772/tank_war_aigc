extends "res://tests/mocks/isolated_gut_test.gd"

## Regression tests for the `local_space` switch added to the vendored
## JuiceeHitSparkEffect (muzzle-flash-follows-turret fix, 2026-11-07).
##
## The addon is vendored and patched in-repo, so both parenting paths are
## pinned here: a future Juicee upgrade must not silently revert the local
## path or change the default world-space behaviour existing call sites rely
## on (impact / hit sparks at static points).

const SPARK_GLOB := "*_juicee_hit_spark_*"


func after_all():
	# The effect parks its pooled CPUParticles2D in a static pool by design
	# (reuse across scenes); GUT would otherwise count the parked node as an
	# orphan for the whole run. This is the addon's own shutdown hook.
	JuiceeNodePool.free_all()


func _world_sparks() -> Array:
	return get_tree().root.find_children(SPARK_GLOB, "CPUParticles2D", true, false)


func _local_spark(parent: Node) -> CPUParticles2D:
	for child in parent.get_children():
		if child is CPUParticles2D and String(child.name).begins_with("_juicee_hit_spark_"):
			return child
	return null


## Wait long enough for the effect coroutine to park its pooled node
## (lifetime 0.05 + the effect's fixed 0.1 s tail), so tests do not leak
## in-flight emitters into each other.
func _wait_for_release() -> void:
	await get_tree().create_timer(0.2, true, false, true).timeout


func test_local_space_parents_particles_to_context_with_offset():
	# Arrange: a "turret" rotated away from identity so local != world.
	var turret := Node2D.new()
	add_child(turret)
	turret.global_rotation = PI / 2.0
	var flame := JuiceeHitSparkEffect.new()
	flame.lifetime = 0.05
	flame.local_space = true

	# Act
	flame.apply(turret, {
		"hit_direction": Vector2.RIGHT,
		"local_offset": Vector2(48, 0),
	})

	# Assert: the emitter rides the turret and sprays along its LOCAL axes.
	var spark := _local_spark(turret)
	assert_not_null(spark, "the emitter is parented to the turret, not the scene root")
	if spark != null:
		assert_eq(spark.get_parent(), turret)
		assert_eq(spark.position, Vector2(48, 0))
		assert_true(spark.local_coords, "emitted particles must follow the moving turret")
		assert_eq(spark.direction, Vector2.RIGHT, "local RIGHT rotates with the turret")
	await _wait_for_release()
	turret.queue_free()


func test_local_space_runtime_param_matches_export_flag():
	# The export defaults to false; the runtime param must switch paths too,
	# because Feel configures the effect per shot rather than per scene.
	var turret := Node2D.new()
	add_child(turret)
	var flame := JuiceeHitSparkEffect.new()
	flame.lifetime = 0.05
	flame.apply(turret, {
		"hit_direction": Vector2.RIGHT,
		"local_space": true,
		"local_offset": Vector2(12, -3),
	})
	var spark := _local_spark(turret)
	assert_not_null(spark)
	if spark != null:
		assert_eq(spark.position, Vector2(12, -3))
	await _wait_for_release()
	turret.queue_free()


func test_default_path_keeps_world_space_parenting():
	# Arrange
	var origin := Node2D.new()
	origin.position = Vector2(120, 80)
	add_child(origin)
	var flame := JuiceeHitSparkEffect.new()
	flame.lifetime = 0.05

	# Act: no local_space — the historical path.
	flame.apply(origin, {"hit_direction": Vector2.RIGHT})

	# Assert: reparented to the scene root, positioned once in world space.
	assert_null(_local_spark(origin), "world-space emitters must not stay under the origin")
	var sparks := _world_sparks()
	assert_eq(sparks.size(), 1)
	if sparks.size() == 1:
		var spark: CPUParticles2D = sparks[0]
		assert_ne(spark.get_parent(), origin)
		assert_eq(spark.global_position, Vector2(120, 80))
		assert_false(spark.local_coords, "world path must reset a pooled local-space node")
	await _wait_for_release()
	origin.queue_free()
