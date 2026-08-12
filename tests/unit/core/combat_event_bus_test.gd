extends "res://tests/mocks/isolated_gut_test.gd"

## CombatEventBus tests (ADR-0004 AC-Bus-001..005).

func test_allocate_action_ids_are_distinct_and_monotonic():
	var a: int = CombatEventBus.allocate_action_id()
	var b: int = CombatEventBus.allocate_action_id()
	assert_lt(a, b, "later action IDs must be strictly greater")
	assert_eq(b - a, 1, "IDs must increase by exactly 1")

func test_allocate_batch_ids_are_distinct_and_monotonic():
	var a: int = CombatEventBus.allocate_batch_id()
	var b: int = CombatEventBus.allocate_batch_id()
	assert_lt(a, b, "later batch IDs must be strictly greater")

func test_test_reset_restarts_counters_from_one():
	CombatEventBus.allocate_action_id()
	CombatEventBus.allocate_batch_id()
	CombatEventBus._test_reset()
	assert_eq(CombatEventBus.allocate_action_id(), 1, "action counter must reset to 1")
	assert_eq(CombatEventBus.allocate_batch_id(), 1, "batch counter must reset to 1")

func test_damage_resolved_carries_payload_fields():
	var received: Array = []
	CombatEventBus.combat_damage_resolved.connect(func(e): received.append(e))
	var event: DamageEvent = DamageEvent.new()
	event.action_id = 7
	event.batch_id = 9
	event.instigator_player_id = 2
	event.final_damage = 42
	CombatEventBus.combat_damage_resolved.emit(event)
	assert_eq(received.size(), 1, "subscriber must receive the event exactly once")
	var got: DamageEvent = received[0]
	assert_eq(got.action_id, 7, "action_id must survive the bus")
	assert_eq(got.batch_id, 9, "batch_id must survive the bus")
	assert_eq(got.instigator_player_id, 2, "instigator_player_id must survive the bus")

func test_multiple_subscribers_receive_same_instance():
	var got_a: Array = []
	var got_b: Array = []
	CombatEventBus.combat_damage_resolved.connect(func(e): got_a.append(e))
	CombatEventBus.combat_damage_resolved.connect(func(e): got_b.append(e))
	var event: DamageEvent = DamageEvent.new()
	CombatEventBus.combat_damage_resolved.emit(event)
	assert_eq(got_a.size(), 1, "subscriber A must receive")
	assert_eq(got_b.size(), 1, "subscriber B must receive")
	assert_same(got_a[0], got_b[0], "both subscribers must get the same event instance")

func test_entity_died_preserves_emission_order():
	var order: Array[StringName] = []
	CombatEventBus.combat_damage_resolved.connect(func(_e): order.append(&"damage"))
	CombatEventBus.combat_entity_died.connect(func(_e): order.append(&"died"))
	var event: DamageEvent = DamageEvent.new()
	# The publisher contract (ADR-0004 Rule 2) emits damage then died.
	CombatEventBus.combat_damage_resolved.emit(event)
	CombatEventBus.combat_entity_died.emit(event)
	assert_eq(order, [&"damage", &"died"], "died must follow damage for a killing blow")
