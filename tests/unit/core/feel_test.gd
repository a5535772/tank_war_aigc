extends "res://tests/mocks/isolated_gut_test.gd"

## Feel adapter tests (ADR-0021).
##
## ADR-0014's tier arbitration now lives in the Feel adapter:
##   - strongest tier wins;
##   - same-tier concurrent requests take the MAX end time (not the sum);
##   - a weaker request during an active stronger tier is ignored;
##   - zero/negative requests are no-ops.
##
## A fake wall clock + intent sink make the policy deterministic; one test
## clears the sink and verifies the real Juicee wiring (time_scale applies
## immediately and restores after the freeze).

var _now_ms: int = 0
var _calls: Array = []


func before_each():
	super()
	_now_ms = 0
	_calls.clear()
	Feel._set_clock(func() -> int: return _now_ms)
	Feel._set_sink(func(intent, args): _calls.append([intent, args]))


func after_each():
	Feel._set_clock(Callable())
	super()


func _slow_calls() -> Array:
	return _calls.filter(func(c): return c[0] == &"slow")


func _ignored_calls() -> Array:
	return _calls.filter(func(c): return c[0] == &"ignored")


func test_full_freeze_posts_full_freeze_tier():
	Feel.freeze(85)
	var slows := _slow_calls()
	assert_eq(slows.size(), 1)
	assert_eq(slows[0][1][0], 85)
	assert_eq(slows[0][1][1], Feel.Tier.FULL_FREEZE)
	assert_eq(Feel.get_active_tier(), Feel.Tier.FULL_FREEZE)


func test_global_slow_posts_global_slow_tier():
	Feel.slow(60)
	var slows := _slow_calls()
	assert_eq(slows.size(), 1)
	assert_eq(slows[0][1][0], 60)
	assert_eq(slows[0][1][1], Feel.Tier.GLOBAL_SLOW)


func test_stronger_tier_wins_in_same_frame():
	Feel.slow(60)
	Feel.freeze(85)
	var slows := _slow_calls()
	assert_eq(slows.size(), 2, "both requests are observed; state ends strongest")
	assert_eq(slows[1][1][1], Feel.Tier.FULL_FREEZE)
	assert_eq(Feel.get_active_tier(), Feel.Tier.FULL_FREEZE)


func test_slow_during_active_freeze_is_ignored():
	Feel.freeze(85)
	_now_ms = 10
	Feel.slow(60)
	assert_eq(_slow_calls().size(), 1, "weaker request must not reach Juicee")
	assert_eq(_ignored_calls().size(), 1)
	assert_eq(Feel.get_active_tier(), Feel.Tier.FULL_FREEZE)


func test_same_tier_concurrent_takes_max_end_not_sum():
	Feel.slow(60)
	Feel.slow(60)
	var slows := _slow_calls()
	assert_eq(slows.size(), 2)
	assert_eq(slows[0][1][2], 60, "first request ends at 60")
	assert_eq(slows[1][1][2], 60, "second same-frame request must not extend to 120")
	_now_ms = 60
	assert_eq(Feel.get_active_tier(), Feel.TIER_NONE)


func test_same_tier_extends_via_max_end_across_frames():
	Feel.slow(60)
	_now_ms = 30
	Feel.slow(60)
	var slows := _slow_calls()
	assert_eq(slows[1][1][2], 90, "later same-tier request ends at max(60, 30+60)")
	_now_ms = 60
	assert_eq(Feel.get_active_tier(), Feel.Tier.GLOBAL_SLOW)
	_now_ms = 90
	assert_eq(Feel.get_active_tier(), Feel.TIER_NONE)


func test_weaker_request_after_expiry_is_accepted():
	Feel.freeze(85)
	_now_ms = 85
	Feel.slow(60)
	assert_eq(_slow_calls().size(), 2, "expired stronger tier no longer suppresses")
	assert_eq(Feel.get_active_tier(), Feel.Tier.GLOBAL_SLOW)


func test_zero_or_exempt_requests_are_noops():
	Feel.slow(0)
	Feel.slow(85, 0)
	assert_eq(_calls.size(), 0)


func test_fire_posts_intent():
	var tank: Node2D = autofree(Node2D.new())
	add_child(tank)
	Feel.fire(tank, Vector2.RIGHT, Vector2(40, 0))
	var fires := _calls.filter(func(c): return c[0] == &"fire")
	assert_eq(fires.size(), 1)
	assert_eq(fires[0][1][0], tank)
	assert_eq(fires[0][1][1], Vector2.RIGHT)


func test_bullet_trail_posts_intent():
	var bullet: Node2D = autofree(Node2D.new())
	add_child(bullet)
	Feel.bullet_trail(bullet)
	var trails := _calls.filter(func(c): return c[0] == &"bullet_trail")
	assert_eq(trails.size(), 1)
	assert_eq(trails[0][1][0], bullet)


func test_hit_laser_intent_is_flagged():
	var target: Node2D = autofree(Node2D.new())
	add_child(target)
	Feel.hit(target, Vector2.RIGHT, false, true)
	var hits := _calls.filter(func(c): return c[0] == &"hit")
	assert_eq(hits.size(), 1)
	assert_true(hits[0][1][3], "laser flag reaches the adapter")


func test_real_juicee_full_freeze_sets_and_restores():
	# Clear the sink so the adapter calls Juicee for real. Juicee applies
	# Engine.time_scale synchronously before its first await.
	Feel._set_sink(Callable())
	Feel.freeze(85)
	assert_eq(Engine.time_scale, 0.0, "Juicee must apply the full freeze immediately")
	# Real-time timer (ignore_time_scale) because time itself is frozen.
	await get_tree().create_timer(0.12, true, false, true).timeout
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "Juicee restores after the freeze")
