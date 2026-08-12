extends "res://tests/mocks/isolated_gut_test.gd"

## HitStopManager tests (ADR-0014 AC-HS-001..005, AC-HS-007).
##
## A fake wall clock is injected and the manager's _physics_process/_process are
## driven manually so assertions are deterministic and independent of real time
## or the frame scheduler.

var _now_ms: int = 0


func before_each():
	super()
	_now_ms = 0
	HitStopManager._set_clock(func() -> int: return _now_ms)


func after_each():
	# IsolatedGutTest restores time_scale; also reset the manager once more.
	super()


# Drive one physics frame (apply pending) and one frame-tick (clear check).
func _physics_tick() -> void:
	HitStopManager._physics_process(0.0)


func _process_tick() -> void:
	HitStopManager._process(0.0)


func test_full_freeze_sets_time_scale_to_zero():
	HitStopManager.request_hitstop(HitStopManager.Tier.FULL_FREEZE, 85)
	_physics_tick()
	assert_eq(Engine.time_scale, 0.0, "FULL_FREEZE must set time_scale to 0")

func test_freezerestores_to_one_after_wall_clock_duration():
	HitStopManager.request_hitstop(HitStopManager.Tier.FULL_FREEZE, 85)
	_physics_tick()
	_now_ms = 84
	_process_tick()
	assert_eq(Engine.time_scale, 0.0, "must remain frozen before 85ms")
	_now_ms = 85
	_process_tick()
	assert_eq(Engine.time_scale, 1.0, "must restore to 1.0 at/after 85ms wall clock")

func test_global_slow_sets_point_eight():
	HitStopManager.request_hitstop(HitStopManager.Tier.GLOBAL_SLOW, 60)
	_physics_tick()
	assert_eq(Engine.time_scale, 0.8, "GLOBAL_SLOW must set time_scale to 0.8")

func test_stronger_tier_wins_in_same_frame():
	# AC-HS-001: both in one frame -> FREEZE, no trailing slow after.
	HitStopManager.request_hitstop(HitStopManager.Tier.GLOBAL_SLOW, 60)
	HitStopManager.request_hitstop(HitStopManager.Tier.FULL_FREEZE, 85)
	_physics_tick()
	assert_eq(Engine.time_scale, 0.0, "FULL_FREEZE must override GLOBAL_SLOW in the same frame")
	# At 85ms the freeze clears straight to 1.0 (suppressed slow does NOT resume).
	_now_ms = 85
	_process_tick()
	assert_eq(Engine.time_scale, 1.0, "suppressed GLOBAL_SLOW must not auto-restore after freeze")

func test_slow_during_active_freeze_is_suppressed():
	# AC-HS-002: slow arrives AFTER freeze is already active -> ignored.
	HitStopManager.request_hitstop(HitStopManager.Tier.FULL_FREEZE, 85)
	_physics_tick()
	assert_eq(Engine.time_scale, 0.0)
	# New frame: a slow request while freeze is active.
	HitStopManager.request_hitstop(HitStopManager.Tier.GLOBAL_SLOW, 60)
	_physics_tick()
	assert_eq(Engine.time_scale, 0.0, "weaker request during active freeze must be suppressed")
	_now_ms = 85
	_process_tick()
	assert_eq(Engine.time_scale, 1.0, "time must return to 1.0 with no trailing slow")

func test_same_tier_concurrent_takes_max_duration():
	# AC-HS-003: two GLOBAL_SLOW 60ms in one frame -> 60ms, not 120ms.
	HitStopManager.request_hitstop(HitStopManager.Tier.GLOBAL_SLOW, 60)
	HitStopManager.request_hitstop(HitStopManager.Tier.GLOBAL_SLOW, 60)
	_physics_tick()
	_now_ms = 59
	_process_tick()
	assert_eq(Engine.time_scale, 0.8, "two same-tier 60ms requests must still be active at 59ms")
	_now_ms = 60
	_process_tick()
	assert_eq(Engine.time_scale, 1.0, "same-tier concurrent duration is max (60), not sum (120)")

func test_same_tier_extends_via_max_end_time_across_frames():
	# A second same-tier request arriving later extends via max(end time).
	HitStopManager.request_hitstop(HitStopManager.Tier.GLOBAL_SLOW, 60)
	_physics_tick() # clears at 60
	_now_ms = 30
	HitStopManager.request_hitstop(HitStopManager.Tier.GLOBAL_SLOW, 60) # would clear at 90
	_physics_tick()
	_now_ms = 60
	_process_tick()
	assert_eq(Engine.time_scale, 0.8, "later same-tier request must extend via max end time")
	_now_ms = 90
	_process_tick()
	assert_eq(Engine.time_scale, 1.0, "must clear at the max end time")

func test_signals_fire_on_apply_and_clear():
	# Use reference-type containers: GDScript lambdas capture value-type locals
	# by copy, so an int counter mutated inside a lambda would not propagate.
	var applied: Array = []
	var cleared: Array = [0]
	HitStopManager.hitstop_applied.connect(func(tier, ms): applied.append([tier, ms]))
	HitStopManager.hitstop_cleared.connect(func(): cleared[0] = int(cleared[0]) + 1)
	HitStopManager.request_hitstop(HitStopManager.Tier.FULL_FREEZE, 85)
	_physics_tick()
	assert_eq(applied.size(), 1, "hitstop_applied must fire once on apply")
	assert_eq(applied[0], [HitStopManager.Tier.FULL_FREEZE, 85])
	_now_ms = 85
	_process_tick()
	assert_eq(cleared[0], 1, "hitstop_cleared must fire once on return to 1.0")

func test_exempt_and_nonpositive_requests_are_noop():
	HitStopManager.request_hitstop(HitStopManager.Tier.EXEMPT, 85)
	HitStopManager.request_hitstop(HitStopManager.Tier.FULL_FREEZE, 0)
	_physics_tick()
	assert_eq(Engine.time_scale, 1.0, "EXEMPT and zero-duration requests must do nothing")

func test_test_reset_restores_time_and_clears():
	HitStopManager.request_hitstop(HitStopManager.Tier.FULL_FREEZE, 85)
	_physics_tick()
	assert_eq(Engine.time_scale, 0.0)
	HitStopManager._test_reset()
	assert_eq(Engine.time_scale, 1.0, "_test_reset must restore time_scale to 1.0")
	# No lingering clear after reset.
	_now_ms = 1000
	_process_tick()
	assert_eq(Engine.time_scale, 1.0)
