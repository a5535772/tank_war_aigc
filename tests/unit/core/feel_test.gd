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

# `Feel._config` is the shared catalog resource, and `_test_reset()` does not
# restore it — a test that tunes a value must not leak into the next file.
var _saved_hit_stop_ms: int = 0
var _saved_jelly_amount: float = 0.0


func before_all():
	_saved_hit_stop_ms = Feel._config.hit_stop_ms
	_saved_jelly_amount = Feel._config.hit_jelly_amount


func before_each():
	super()
	_now_ms = 0
	_calls.clear()
	Feel._set_clock(func() -> int: return _now_ms)
	Feel._set_sink(func(intent, args): _calls.append([intent, args]))


func after_each():
	Feel._config.hit_stop_ms = _saved_hit_stop_ms
	Feel._config.hit_jelly_amount = _saved_jelly_amount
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


## Regression: a bullet killed mid-trail used to leave every ghost on screen
## forever. The ad-hoc trail effect was only referenced by Juicee's own
## keep-alive, which `stop()` (fired when the bullet leaves the tree) drops, so
## the effect was freed while its coroutine was suspended and the block that
## frees the ghosts never ran. `Feel` now holds each trail for its whole life.
func test_bullet_trail_ghosts_do_not_outlive_the_bullet():
	# Real Juicee path: clear the intent sink so an effect actually runs, and use
	# the real clock so the keeper's hold window really elapses.
	Feel._set_sink(Callable())
	Feel._set_clock(Callable())
	var bullet := _spawn_trail_bullet()
	Feel.bullet_trail(bullet)
	assert_eq(Feel._trail_keepers.size(), 1, "the ad-hoc trail effect must be held")

	# Let it lay at least one ghost before the bullet dies.
	var waited := 0.0
	while _count_trail_ghosts() == 0 and waited < 1.0:
		await get_tree().create_timer(0.02, true, false, true).timeout
		waited += 0.02
	assert_gt(_count_trail_ghosts(), 0, "the trail laid a ghost")

	bullet.queue_free()
	# The drain runs on the effect's next interval; poll with a generous window
	# so a slow machine cannot make this flaky.
	waited = 0.0
	while _count_trail_ghosts() > 0 and waited < 2.0:
		await get_tree().create_timer(0.05, true, false, true).timeout
		waited += 0.05
	assert_eq(_count_trail_ghosts(), 0, "no ghost may outlive its bullet")

	# And the keeper entry itself is released once the trail cannot own ghosts.
	waited = 0.0
	while Feel._trail_keepers.size() > 0 and waited < 2.0:
		await get_tree().create_timer(0.05, true, false, true).timeout
		waited += 0.05
	assert_eq(Feel._trail_keepers.size(), 0, "the keeper entry is released")


func _spawn_trail_bullet() -> Sprite2D:
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var bullet := Sprite2D.new()
	bullet.texture = ImageTexture.create_from_image(image)
	add_child(bullet)
	return bullet


func _count_trail_ghosts() -> int:
	var count := 0
	for node in get_tree().root.find_children("*", "Sprite2D", true, false):
		if String(node.name).begins_with("_juicee_trail_"):
			count += 1
	return count


func test_hit_laser_intent_is_flagged():
	var target: Node2D = autofree(Node2D.new())
	add_child(target)
	Feel.hit(target, Vector2.RIGHT, false, true)
	var hits := _calls.filter(func(c): return c[0] == &"hit")
	assert_eq(hits.size(), 1)
	assert_true(hits[0][1][3], "laser flag reaches the adapter")


# ---------------------------------------------------------------------------
# FEEL-02 — full T1 hit kit (ADR-0022)

func _make_hit_target() -> Node2D:
	var target := Node2D.new()
	var body := Sprite2D.new()
	body.name = "BodySprite"
	var image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	body.texture = ImageTexture.create_from_image(image)
	target.add_child(body)
	add_child(target)
	autofree(target)
	return target


## The reason FEEL-02 exists: a routine hit must light the time channel.
## Before this it fired every other channel and stayed flat. Verified on the
## real Juicee path — the intent sink short-circuits `hit()` before the kit.
func test_hit_requests_the_t1_slow():
	Feel._set_sink(Callable())
	var target := _make_hit_target()
	Feel.hit(target, Vector2.RIGHT, false, false)
	assert_almost_eq(Engine.time_scale, Feel._config.global_slow_scale, 0.001,
		"a routine hit must slow time")
	assert_eq(Feel.get_active_tier(), Feel.Tier.GLOBAL_SLOW)


func test_hit_stop_zero_fully_disables_the_time_channel():
	Feel._set_sink(Callable())
	Feel._config.hit_stop_ms = 0
	var target := _make_hit_target()
	Feel.hit(target, Vector2.RIGHT, false, false)
	assert_eq(Engine.time_scale, 1.0, "hit_stop_ms = 0 must request no slow at all")
	assert_eq(Feel.get_active_tier(), Feel.TIER_NONE)


func test_laser_hit_requests_no_time_channel():
	Feel._set_sink(Callable())
	var target := _make_hit_target()
	Feel.hit(target, Vector2.RIGHT, false, true)
	assert_eq(Engine.time_scale, 1.0, "laser stays exempt from the time channel")
	assert_eq(Feel.get_active_tier(), Feel.TIER_NONE)


func test_hit_flash_colour_is_warm_white_not_pure():
	var c: Color = Feel._config.hit_flash_color
	assert_true(c.r >= c.g and c.g >= c.b,
		"hit flash must be warm white, not a cool or pure white")
	assert_true(c.b < 1.0, "a pure-white flash on every hit reads as an error light")


func test_vary_pitch_stays_inside_the_configured_range():
	Feel._set_rng_seed(11)
	for _i in 20:
		var p: float = Feel.vary_pitch()
		assert_between(p, Feel._config.sfx_pitch_min, Feel._config.sfx_pitch_max)


## Real Juicee path: the squash must actually deform the VISUAL node and put
## the scale back afterwards, and it must never touch the physics body.
func test_real_hit_kit_wobbles_visual_and_restores_scale():
	Feel._set_sink(Callable())
	Feel._set_rng_seed(3)
	var target := _make_hit_target()
	var body: Node2D = target.get_node("BodySprite")
	var original: Vector2 = body.scale
	Feel.hit(target, Vector2.RIGHT, false, false)
	assert_almost_eq(Engine.time_scale, Feel._config.global_slow_scale, 0.001,
		"Juicee applies the T1 slow immediately")
	await _tick_frames(60)
	assert_almost_eq(body.scale.x, original.x, 0.01,
		"the jelly wobble must return the visual to its original scale")
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "the T1 slow releases")


func test_jelly_is_skipped_when_amount_is_zero():
	Feel._set_sink(Callable())
	Feel._config.hit_jelly_amount = 0.0
	var target := _make_hit_target()
	var body: Node2D = target.get_node("BodySprite")
	Feel.hit(target, Vector2.RIGHT, false, false)
	await _tick_frames(4)
	assert_almost_eq(body.scale.x, 1.0, 0.001, "jelly_amount = 0 must disable the squash")


func test_jelly_is_skipped_under_reduced_motion():
	Feel._set_sink(Callable())
	Juicee.accessibility.reduced_motion = true
	var target := _make_hit_target()
	var body: Node2D = target.get_node("BodySprite")
	Feel.hit(target, Vector2.RIGHT, false, false)
	await _tick_frames(4)
	Juicee.accessibility.reduced_motion = false
	assert_almost_eq(body.scale.x, 1.0, 0.001,
		"reduced motion must degrade the squash, not move the target")


## A physics root must never be the squash target (scaling it would scale its
## collision shape — a gameplay change inside a feel sprint).
func test_wobble_target_is_never_a_physics_body():
	var body_node := CharacterBody2D.new()
	var pivot := Node2D.new()
	pivot.name = "chassis_pivot"
	body_node.add_child(pivot)
	add_child(body_node)
	autofree(body_node)
	var chosen := Feel._visual_scale_target(body_node)
	assert_eq(chosen, pivot, "the visual pivot must win over the body root")


func test_wobble_target_falls_back_to_the_first_sprite():
	var body_node := StaticBody2D.new()
	var sprite := Sprite2D.new()
	sprite.name = "BodySprite"
	body_node.add_child(sprite)
	add_child(body_node)
	autofree(body_node)
	assert_eq(Feel._visual_scale_target(body_node), sprite,
		"a turret without a pivot squashes its body sprite")


func test_wobble_target_is_null_without_any_visual():
	var body_node := StaticBody2D.new()
	add_child(body_node)
	autofree(body_node)
	assert_eq(Feel._visual_scale_target(body_node), null,
		"with nothing safe to scale, the hit simply has no squash")


func _tick_frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame


func test_real_juicee_full_freeze_sets_and_restores():
	# Clear the sink so the adapter calls Juicee for real. Juicee applies
	# Engine.time_scale synchronously before its first await.
	Feel._set_sink(Callable())
	Feel.freeze(85)
	assert_eq(Engine.time_scale, 0.0, "Juicee must apply the full freeze immediately")
	# Real-time timer (ignore_time_scale) because time itself is frozen.
	await get_tree().create_timer(0.12, true, false, true).timeout
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "Juicee restores after the freeze")
