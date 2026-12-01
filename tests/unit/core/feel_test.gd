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

# `Feel._config` is the shared catalog resource and `_test_reset()` does not
# restore it — a test that tunes a value must not leak into the next file.
var _saved_hit_stop_ms: int = 0
var _saved_kill_ring_radius: float = 0.0
var _saved_kill_zoom_factor: float = 0.0


func before_all():
	_saved_hit_stop_ms = Feel._config.hit_stop_ms
	_saved_kill_ring_radius = Feel._config.kill_impact_ring_radius
	_saved_kill_zoom_factor = Feel._config.kill_zoom_factor


func before_each():
	super()
	_now_ms = 0
	_calls.clear()
	Feel._set_clock(func() -> int: return _now_ms)
	Feel._set_sink(func(intent, args): _calls.append([intent, args]))


func after_each():
	Feel._config.hit_stop_ms = _saved_hit_stop_ms
	Feel._config.kill_impact_ring_radius = _saved_kill_ring_radius
	Feel._config.kill_zoom_factor = _saved_kill_zoom_factor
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


## Regression (2026-11-07 playtest bug): the recoil used a constant local
## Vector2.LEFT, but recoil tweens `position` in the parent's frame and the
## Tank root never rotates, so every shot kicked screen-left regardless of
## barrel direction. The kick must be the negated WORLD aim.
func test_recoil_kick_dir_points_back_along_world_aim():
	assert_eq(Feel._recoil_kick_dir(Vector2.RIGHT, null), Vector2.LEFT)
	assert_eq(Feel._recoil_kick_dir(Vector2.UP, null), Vector2.DOWN)
	assert_eq(Feel._recoil_kick_dir(Vector2.DOWN, null), Vector2.UP)
	var diagonal := Feel._recoil_kick_dir(Vector2(1, 1), null)
	assert_almost_eq(diagonal.length(), 1.0, 0.0001, "the kick stays unit length")
	assert_almost_eq(diagonal.x, -sqrt(0.5), 0.0001)
	assert_almost_eq(diagonal.y, -sqrt(0.5), 0.0001)


# --- FEEL-08 star presentation ---------------------------------------------

func test_particles_ladder_clamps_out_of_range_levels():
	var cfg: FeelConfig = Feel._config
	assert_eq(Feel._particles_for(0), cfg.fire_muzzle_particles_lv0)
	assert_eq(Feel._particles_for(9), cfg.fire_muzzle_particles_lv3, "clamps at MAX")
	assert_eq(Feel._particles_for(-2), cfg.fire_muzzle_particles_lv0, "clamps at 0")


func test_fire_intent_carries_clamped_star_level():
	var tank: Node2D = autofree(Node2D.new())
	add_child(tank)
	Feel.fire(tank, Vector2.RIGHT, Vector2(40, 0), 7)
	var fires := _calls.filter(func(c): return c[0] == &"fire")
	assert_eq(fires.size(), 1)
	assert_eq(fires[0][1][3], Feel.MAX_STAR_LEVEL, "star clamps before the intent")


func test_fire_values_at_uses_the_explicit_star_ladder():
	# FEEL-08 2026-11-30 table: only the muzzle particle count varies per level;
	# recoil / shake / rumble stay flat across all levels.
	var cfg: FeelConfig = Feel._config
	var v0 := Feel.fire_values_at(0)
	assert_eq(v0.particles, cfg.fire_muzzle_particles_lv0, "Lv0 uses its own count")
	assert_almost_eq(float(v0.recoil), cfg.fire_recoil_distance, 0.0001, "flat recoil")
	assert_almost_eq(float(v0.shake), cfg.fire_shake_intensity, 0.0001, "flat shake")
	var v3 := Feel.fire_values_at(3)
	assert_eq(v3.particles, cfg.fire_muzzle_particles_lv3)
	assert_almost_eq(float(v3.recoil), cfg.fire_recoil_distance, 0.0001)
	assert_almost_eq(float(v3.shake), cfg.fire_shake_intensity, 0.0001)


func test_trail_ghosts_follow_the_star_ladder():
	var cfg: FeelConfig = Feel._config
	assert_eq(Feel._trail_ghosts_for(0), cfg.fire_trail_ghosts_lv0)
	assert_eq(Feel._trail_ghosts_for(1), cfg.fire_trail_ghosts_lv1)
	assert_eq(Feel._trail_ghosts_for(3), cfg.fire_trail_ghosts_lv3)
	assert_eq(Feel._trail_ghosts_for(9), cfg.fire_trail_ghosts_lv3, "levels clamp at MAX")


func test_bullet_trail_intent_carries_star_level():
	var bullet: Node2D = autofree(Node2D.new())
	add_child(bullet)
	Feel.bullet_trail(bullet, 3)
	var trails := _calls.filter(func(c): return c[0] == &"bullet_trail")
	assert_eq(trails.size(), 1)
	assert_eq(trails[0][1][1], 3)


func test_recoil_kick_dir_zero_aim_uses_turret_barrel_axis():
	var turret := Node2D.new()
	add_child(turret)
	turret.global_rotation = PI / 2.0  # local +X now points world DOWN
	var kick := Feel._recoil_kick_dir(Vector2.ZERO, turret)
	assert_almost_eq(kick.x, 0.0, 0.001)
	assert_almost_eq(kick.y, -1.0, 0.001, "kick is opposite the turret barrel")
	turret.queue_free()


func test_recoil_kick_dir_without_turret_falls_back_to_left():
	assert_eq(Feel._recoil_kick_dir(Vector2.ZERO, null), Vector2.LEFT)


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
	Feel.bullet_trail(bullet, 3)  # Lv3 lays ghosts; Lv0/Lv1 are trail-less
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
# FEEL-02 — T1 time channel (ADR-0022)
#
# `hit()` still runs the time-channel arbitration under a test sink (only the
# Juicee visual calls are skipped), so these tests never spawn particles and
# stay deterministic regardless of Engine.time_scale.

## The reason FEEL-02 exists: a routine hit must light the time channel.
func test_hit_requests_the_t1_slow():
	var target: Node2D = autofree(Node2D.new())
	add_child(target)
	Feel.hit(target, Vector2.RIGHT, false, false)
	var slows := _slow_calls()
	assert_eq(slows.size(), 1, "a routine hit must request the T1 slow")
	assert_eq(slows[0][1][0], Feel._config.hit_stop_ms, "duration comes from config")
	assert_eq(slows[0][1][1], Feel.Tier.GLOBAL_SLOW)


func test_hit_stop_zero_fully_disables_the_time_channel():
	Feel._config.hit_stop_ms = 0
	var target: Node2D = autofree(Node2D.new())
	add_child(target)
	Feel.hit(target, Vector2.RIGHT, false, false)
	assert_eq(_slow_calls().size(), 0, "hit_stop_ms = 0 must request no slow at all")
	assert_eq(Feel.get_active_tier(), Feel.TIER_NONE)


func test_laser_hit_requests_no_time_channel():
	var target: Node2D = autofree(Node2D.new())
	add_child(target)
	Feel.hit(target, Vector2.RIGHT, false, true)
	assert_eq(_slow_calls().size(), 0, "laser stays exempt from the time channel")
	assert_eq(Feel.get_active_tier(), Feel.TIER_NONE)


# ---------------------------------------------------------------------------
# FEEL-02 — T1 target / audio channels
#
# These cover the pure decision helpers; the Juicee calls themselves are
# presentation and are verified in playtest, not headlessly.

func test_hit_flash_colour_is_warm_white():
	var c: Color = Feel._config.hit_flash_color
	assert_true(c.r >= c.g and c.g >= c.b, "warm white has an R>=G>=B falloff")
	assert_true(c.b < 1.0, "pure white reads as a UI blink, not heat")


func test_weakpoint_promotes_spark_count_and_flash():
	var normal: Dictionary = Feel._hit_visuals(false)
	var weak: Dictionary = Feel._hit_visuals(true)
	assert_eq(int(normal.amount), Feel._config.hit_spark_amount)
	var expected := int(round(float(Feel._config.hit_spark_amount)
		* Feel._config.hit_weakpoint_spark_mult))
	assert_eq(int(weak.amount), expected, "weakpoint spark count comes from the T1+ multiplier")
	assert_eq(normal.flash_color, Feel._config.hit_flash_color)
	assert_eq(weak.flash_color, Feel._config.hit_weakpoint_flash_color)
	assert_true(weak.flash_color.v >= normal.flash_color.v, "weakpoint flash is whiter")


func test_jelly_target_is_a_sprite_not_the_physics_body():
	var body: CharacterBody2D = autofree(CharacterBody2D.new())
	var sprite := Sprite2D.new()
	body.add_child(sprite)
	add_child(body)
	assert_eq(Feel._visual_scale_target(body), sprite,
		"scaling the physics body would distort its collision shape")


func test_jelly_target_can_be_the_hit_node_itself():
	var sprite: Sprite2D = autofree(Sprite2D.new())
	add_child(sprite)
	assert_eq(Feel._visual_scale_target(sprite), sprite)


func test_jelly_target_is_null_without_a_sprite():
	var body: Node2D = autofree(Node2D.new())
	add_child(body)
	assert_eq(Feel._visual_scale_target(body), null)


## Regression (runtime error 2026-11-16): a killed enemy frees its sprite, and
## the next prune pass passed that freed Node2D back into the typed key
## dictionary. TypedDictionary validates object keys on every operation —
## `erase` and even iteration — so the process logged "Attempted to erase an
## invalid (previously freed?) object instance" every frame. Keys are now
## instance ids, so a freed sprite is found via is_instance_valid on the stored
## reference and dropped without ever touching the typed key validation.
func test_prune_wobble_targets_survives_a_freed_target():
	var sprite: Sprite2D = autofree(Sprite2D.new())
	add_child(sprite)
	Feel._config.hit_jelly_amount = 0.18
	var sprite_id := sprite.get_instance_id()
	Feel._wobble_targets[sprite_id] = Feel.WobbleOwner.new(
		sprite, Feel._now() + 1000)
	assert_false(Feel._wobble_targets.is_empty(),
		"arrange: a live entry must be present before pruning")
	# Simulate the enemy dying: the sprite is freed while its entry survives.
	sprite.free()
	assert_false(Feel._wobble_targets.is_empty(),
		"arrange: the stale entry must still be present before pruning")
	Feel._prune_wobble_targets()
	assert_true(Feel._wobble_targets.is_empty(),
		"prune must drop the stale entry without erroring on the freed sprite")


## A sprite hit twice inside one wobble window must not stack a second wobble:
## overlapping effects restore different base scales and leave it distorted.
func test_jelly_wobble_does_not_stack_on_the_same_sprite():
	var body: Node2D = autofree(Node2D.new())
	var sprite := Sprite2D.new()
	body.add_child(sprite)
	add_child(body)
	var now := Feel._now()
	var sprite_id := sprite.get_instance_id()
	Feel._wobble_targets[sprite_id] = Feel.WobbleOwner.new(sprite, now + 1000)
	# Immediately re-wobbling must see the active owner and bail out.
	var before := Feel._wobble_targets.size()
	Feel._wobble(body)
	assert_eq(Feel._wobble_targets.size(), before,
		"an active wobble must swallow the second hit on the same sprite")
	assert_eq(Feel._wobble_targets[sprite_id].expires_ms, now + 1000,
		"the second hit must not rewrite the window")


func test_vary_pitch_stays_within_configured_bounds():
	Feel._set_rng_seed(123456)
	var lo: float = minf(Feel._config.sfx_pitch_min, Feel._config.sfx_pitch_max)
	var hi: float = maxf(Feel._config.sfx_pitch_min, Feel._config.sfx_pitch_max)
	for i in range(50):
		var pitch := Feel.vary_pitch()
		assert_true(pitch >= lo and pitch <= hi,
			"pitch %.4f outside [%.2f, %.2f]" % [pitch, lo, hi])


func test_vary_pitch_is_seeded_and_not_constant():
	Feel._set_rng_seed(42)
	var first: Array[float] = [Feel.vary_pitch(), Feel.vary_pitch(), Feel.vary_pitch()]
	Feel._set_rng_seed(42)
	var second: Array[float] = [Feel.vary_pitch(), Feel.vary_pitch(), Feel.vary_pitch()]
	assert_eq(first, second, "the same seed must replay the same pitch sequence")
	assert_true(first[0] != first[1] or first[1] != first[2],
		"bounded variance must actually vary")


func test_real_juicee_full_freeze_sets_and_restores():
	# Clear the sink so the adapter calls Juicee for real. Juicee applies
	# Engine.time_scale synchronously before its first await.
	Feel._set_sink(Callable())
	Feel.freeze(85)
	assert_eq(Engine.time_scale, 0.0, "Juicee must apply the full freeze immediately")
	# Real-time timer (ignore_time_scale) because time itself is frozen.
	await get_tree().create_timer(0.12, true, false, true).timeout
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "Juicee restores after the freeze")


# ---------------------------------------------------------------------------
# Boiling pitch spike (FEEL-SPIKE-01)

func _boil_to_full() -> void:
	for i in range(20):
		Feel.hit_pitch()


func test_random_mode_hit_pitch_matches_vary_pitch():
	Feel.set_boiling_enabled(false)
	Feel._set_rng_seed(42)
	var hits: Array[float] = []
	for i in range(8):
		hits.append(Feel.hit_pitch())
	Feel._set_rng_seed(42)
	var control: Array[float] = []
	for i in range(8):
		control.append(Feel.vary_pitch())
	assert_eq(hits, control, "random mode must replay vary_pitch() exactly (A/B control)")


func test_boiling_single_hit_raises_heat():
	Feel.set_boiling_enabled(true)
	var pitch := Feel.hit_pitch()
	var cfg: FeelConfig = Feel._config
	assert_almost_eq(Feel.get_hit_heat(), cfg.sfx_heat_per_hit, 0.0001,
		"one hit adds exactly sfx_heat_per_hit")
	var base := lerpf(1.0, cfg.sfx_pitch_ceiling, cfg.sfx_heat_per_hit)
	assert_almost_eq(pitch, base, cfg.sfx_heat_jitter + 0.0001,
		"pitch is the heat-mapped base within jitter")


func test_boiling_heat_caps_at_one():
	Feel.set_boiling_enabled(true)
	_boil_to_full()
	assert_eq(Feel.get_hit_heat(), 1.0, "heat caps at exactly 1.0")


func test_boiling_heat_decays_to_zero_over_time():
	Feel.set_boiling_enabled(true)
	_boil_to_full()
	_now_ms += 5000
	assert_eq(Feel.get_hit_heat(), 0.0, "5 s of silence cools the pool to 0")


func test_boiling_decay_is_linear_in_elapsed_time():
	Feel.set_boiling_enabled(true)
	_boil_to_full()
	var initial := Feel.get_hit_heat()
	_now_ms += 1000
	var expected := maxf(initial - Feel._config.sfx_heat_decay_per_sec * 1.0, 0.0)
	assert_almost_eq(Feel.get_hit_heat(), expected, 0.02,
		"decay is decay_per_sec x elapsed seconds")


func test_hit_pitch_decays_before_adding_heat():
	Feel.set_boiling_enabled(true)
	_boil_to_full()
	_now_ms += 2000
	var cfg: FeelConfig = Feel._config
	var cooled := maxf(1.0 - cfg.sfx_heat_decay_per_sec * 2.0, 0.0)
	Feel.hit_pitch()
	assert_almost_eq(Feel.get_hit_heat(), minf(cooled + cfg.sfx_heat_per_hit, 1.0), 0.0001,
		"the first hit after a pause cools first, then adds heat")


func test_peek_pitch_does_not_add_heat():
	Feel.set_boiling_enabled(true)
	Feel.hit_pitch()
	var heat := Feel.get_hit_heat()
	for i in range(10):
		Feel.peek_pitch()
	assert_eq(Feel.get_hit_heat(), heat, "peek_pitch() must never add heat")
	# Random mode: peeking must not consume the RNG either.
	Feel.set_boiling_enabled(false)
	Feel._set_rng_seed(7)
	for i in range(10):
		Feel.peek_pitch()
	var after_peek: Array[float] = [Feel.vary_pitch(), Feel.vary_pitch(), Feel.vary_pitch()]
	Feel._set_rng_seed(7)
	var untouched: Array[float] = [Feel.vary_pitch(), Feel.vary_pitch(), Feel.vary_pitch()]
	assert_eq(after_peek, untouched, "random-mode peek_pitch() must not consume the RNG")


func test_reset_hit_heat_zeroes_the_pool():
	Feel.set_boiling_enabled(true)
	_boil_to_full()
	Feel.reset_hit_heat()
	assert_eq(Feel.get_hit_heat(), 0.0, "reset_hit_heat() drops the pool to 0")


func test_boiling_pitch_never_exceeds_ceiling_plus_jitter():
	Feel.set_boiling_enabled(true)
	Feel._set_rng_seed(99)
	_boil_to_full()
	var cfg: FeelConfig = Feel._config
	var upper := cfg.sfx_pitch_ceiling + cfg.sfx_heat_jitter
	for i in range(30):
		var pitch := Feel.hit_pitch()
		assert_true(pitch <= upper + 0.0001,
			"pitch %.4f above ceiling+jitter %.4f" % [pitch, upper])


func test_test_reset_clears_boiling_state():
	Feel.set_boiling_enabled(true)
	_boil_to_full()
	Feel._test_reset()
	Feel._set_clock(func() -> int: return _now_ms)
	assert_eq(Feel.get_hit_heat(), 0.0, "_test_reset() clears heat")
	assert_false(Feel.is_boiling_enabled(), "_test_reset() returns to the random model")
	assert_eq(Feel.peek_pitch(), 1.0, "_test_reset() restores the neutral last pitch")


# ---------------------------------------------------------------------------
# FEEL-03 — T2 kill visuals (impact ring + zoom punch)

func test_kill_visuals_reads_config_and_scales_at_reference_radius():
	var v := Feel._kill_visuals(Feel._config.kill_reference_radius)
	assert_eq(v.burst_amount, int(round(float(Feel._config.kill_burst_amount) * 1.0)),
		"reference radius keeps burst amount at its tuned value")
	assert_eq(v.ring_radius, Feel._config.kill_impact_ring_radius)
	assert_eq(v.ring_spikes, Feel._config.kill_impact_ring_spikes)
	assert_eq(v.zoom_factor, Feel._config.kill_zoom_factor)


func test_kill_visuals_zero_ring_and_neutral_zoom_pass_through():
	Feel._config.kill_impact_ring_radius = 0.0
	Feel._config.kill_zoom_factor = 1.0
	var v := Feel._kill_visuals(Feel._config.kill_reference_radius)
	assert_eq(v.ring_radius, 0.0, "0 radius reaches kill()'s off-guard")
	assert_eq(v.zoom_factor, 1.0, "1.0 factor reaches kill()'s off-guard")


func test_kill_visuals_burst_clamps_by_radius():
	var ref: float = Feel._config.kill_reference_radius
	var big := Feel._kill_visuals(ref * 2.0)   # 2.0 -> clamp 1.8
	var small := Feel._kill_visuals(ref * 0.4)  # 0.4 -> clamp 0.6
	assert_eq(big.burst_amount, int(round(float(Feel._config.kill_burst_amount) * 1.8)))
	assert_eq(small.burst_amount, int(round(float(Feel._config.kill_burst_amount) * 0.6)))


# ---------------------------------------------------------------------------
# 疾影 performance (LOOP-02) — intent seam

func _had_intent(intent: StringName) -> bool:
	return _calls.filter(func(c): return c[0] == intent).size() > 0


func test_blink_dash_posts_intent():
	Feel.blink_dash(null, Vector2.ZERO, Vector2(120, 0))
	assert_true(_had_intent(&"blink_dash"))


func test_blink_shot_posts_intent():
	Feel.blink_shot(null, null, Vector2(70, 60), Vector2(70, 60))
	assert_true(_had_intent(&"blink_shot"))


func test_blink_charge_reports_the_config_duration():
	var duration := Feel.blink_charge(null, null)
	assert_almost_eq(duration, Feel._config.blink_charge_sec, 0.001,
		"arena schedules the finisher from this return value")
	assert_true(_had_intent(&"blink_charge"))


func test_blink_finisher_posts_intent():
	Feel.blink_finisher(null, null)
	assert_true(_had_intent(&"blink_finisher"))


func test_blink_settle_posts_intent_and_time_channel():
	Feel.blink_settle(null, Vector2.RIGHT)
	assert_true(_had_intent(&"blink_settle"))
	var slows := _slow_calls()
	assert_eq(slows.size(), 1)
	assert_eq(slows[0][1][0], Feel._config.blink_settle_stop_ms)
	assert_eq(slows[0][1][1], Feel.Tier.GLOBAL_SLOW)
