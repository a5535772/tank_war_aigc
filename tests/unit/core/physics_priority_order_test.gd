extends "res://tests/mocks/isolated_gut_test.gd"

## Verifies Node.process_physics_priority is the correct, deterministic tick
## ordering mechanism on Godot 4.6.3 (ADR-0007, validation criterion;
## lower number runs earlier).
##
## A "frame marker" node at priority +1001 appends a sentinel LAST each tick, so
## we can chunk the recorded sequence into per-tick groups without depending on
## the exact number of physics frames that elapse during the awaits. Every
## complete group must be exactly [-100, 0, 1000].

const MARK := 9999
const MIN_EXPECTED_TICKS := 30

var _order: Array[int] = []
var _nodes: Array[Node] = []


func after_each():
	super()
	for n in _nodes:
		if is_instance_valid(n):
			n.queue_free()
	_nodes.clear()
	_order.clear()


func test_physics_priority_lower_runs_earlier_each_tick():
	# Add the three rungs of the priority ladder; tree order deliberately does
	# NOT match priority order (0 added first) to prove priority wins over order.
	var priorities: Array[int] = [0, -100, 1000]
	for p in priorities:
		var n := _OrderNode.new()
		n.priority = p
		n.order_ref = _order
		n.process_physics_priority = p
		add_child(n)
		_nodes.append(n)

	# Marker runs last every tick (after +1000).
	var marker := _OrderNode.new()
	marker.priority = MARK
	marker.order_ref = _order
	marker.process_physics_priority = 1001
	add_child(marker)
	_nodes.append(marker)

	# Wait for a generous number of real physics frames. Exact count is not
	# asserted (it can vary by one at the await boundary); the per-tick order is.
	for i in 60:
		await get_tree().physics_frame

	# Chunk by MARK and validate each complete group.
	var groups: Array = []
	var current: Array[int] = []
	for v in _order:
		if v == MARK:
			groups.append(current)
			current = []
		else:
			current.append(v)

	assert_gt(groups.size(), MIN_EXPECTED_TICKS,
		"must record enough complete ticks to trust the ordering (got %d)" % groups.size())
	for g in groups:
		assert_eq(g, [-100, 0, 1000],
			"every complete tick must run nodes in priority order -100 -> 0 -> +1000")


class _OrderNode extends Node:
	var priority: int = 0
	var order_ref: Array[int] = []

	func _physics_process(_delta: float) -> void:
		order_ref.append(priority)
