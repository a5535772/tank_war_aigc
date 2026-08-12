extends "res://tests/mocks/isolated_gut_test.gd"

## Integration: InputReader at process_physics_priority=-100 publishes its frame
## BEFORE a default-priority (0) consumer's _physics_process runs (ADR-0002
## scheduling guarantee, ADR-0007 ladder). The consumer must see the current
## tick's frame, not a one-tick-stale one.

var _consumer: _Consumer
var _captured_frames: int = 0
var _last_move: Vector2 = Vector2.ZERO


func after_each():
	super()
	if _consumer != null and is_instance_valid(_consumer):
		# Free synchronously (not queue_free) so GUT's orphan check is clean.
		remove_child(_consumer)
		_consumer.free()
	_consumer = null


func test_priority_zero_consumer_sees_published_frame_same_tick():
	_consumer = _Consumer.new()
	add_child(_consumer)

	# Inject a held-D move event. physics_frame fires at the START of a step
	# (before nodes' _physics_process), so await two frames to guarantee the
	# priority-0 consumer has actually ticked and read the published frame.
	var e := InputEventKey.new()
	e.physical_keycode = KEY_D
	e.pressed = true
	InputReader.inject_event(e)

	await get_tree().physics_frame
	await get_tree().physics_frame

	assert_gt(_consumer.ticks_seen, 0, "consumer must have run at least one physics tick")
	assert_gt(_consumer.last_move.x, 0.0,
		"priority-0 consumer must see InputReader's move vector on the same tick")


class _Consumer extends Node2D:
	var ticks_seen: int = 0
	var last_move: Vector2 = Vector2.ZERO

	func _physics_process(_delta: float) -> void:
		# Default priority 0; InputReader runs at -100 first.
		var f: PlayerInputFrame = InputReader.get_frame(0)
		ticks_seen += 1
		last_move = f.move
