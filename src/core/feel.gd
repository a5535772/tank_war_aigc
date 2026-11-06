extends Node

## Single game-code entry point for game feel (ADR-0021).
##
## Maps gameplay intents (fire / hit / kill / parry / hurt) to Juicee 2.0
## effects and keeps ADR-0014's hit-stop tier arbitration. This adapter holds
## NO effect implementation: Juicee owns camera shake, time scale, flashes,
## particles and haptics; this node only decides WHICH intent maps to WHICH
## effect, with values from `FeelConfig` (config/feel.tres, key `feel`).
##
## Juicee is an autoload registered before this one. Game code never calls
## Juicee directly (structural check in ADR-0021) — it calls Feel.
##
## Test seams: `_set_sink()` captures intents without touching Juicee;
## `_set_clock()` makes tier arbitration deterministic. `_test_*` is reserved
## for tests.
##
## NOTE: autoloads cannot declare `class_name` (it would hide the singleton),
## so tests reach this through the `Feel` autoload identifier.

## Hit-stop strength tiers (ADR-0014 semantics, retained by this adapter).
enum Tier {
	GLOBAL_SLOW = 2,  # Engine.time_scale = config.global_slow_scale
	FULL_FREEZE = 3,  # Engine.time_scale = 0.0 — Duang success
}

## No active tier sentinel (lower than any real tier).
const TIER_NONE := -1

var _config: FeelConfig = null

# Active tier window. Wall clock, not scaled time: a FULL_FREEZE stops
# _physics_process, so gameplay time cannot measure its own freeze.
var _active_tier: int = TIER_NONE
var _active_until_ms: int = 0

# Injected wall-clock source (tests). Production = Time.get_ticks_msec.
var _clock: Callable = Callable()
# Injected intent sink (tests). Empty in production.
var _sink: Callable = Callable()

# Reusable world-space anchor for positional Juicee effects. Juicee reads
# context.global_position at apply time and does not follow the node, so one
# anchor is enough for bursts/sparks at arbitrary points.
var _anchor: Node2D = null
# Reusable buffer for sprite collection (no per-hit allocation).
var _sprite_buf: Array[CanvasItem] = []

# Strong refs to live bullet trails, effect -> release-at ms. See
# `_trail_hold_ms()` for why these are needed at all.
var _trail_keepers: Dictionary[JuiceeTrailEffect, int] = {}

# Bounded variance source for repeated-SFX pitch (ADR-0022 §4). Seeded in
# `_ready`; tests pin it through `_set_rng_seed()` so assertions stay stable.
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_config = ConfigCatalog.get_typed(&"feel", FeelConfig) as FeelConfig
	if _config == null:
		push_warning("Feel: 'feel' config not found; using defaults")
		_config = FeelConfig.new()
	if not _clock.is_valid():
		_clock = func() -> int: return Time.get_ticks_msec()
	_rng.randomize()


func _process(_delta: float) -> void:
	_prune_trail_keepers()


# ---------------------------------------------------------------------------
# Chain intents (FEEL-01 / 02 / 03)

## Player main gun fired. Kicks the turret backward along its barrel, emits a
## muzzle burst, and adds a small camera shake + rumble.
func fire(tank: Node2D, aim_dir: Vector2, muzzle: Vector2) -> void:
	if not is_instance_valid(tank):
		return
	if _emit(&"fire", [tank, aim_dir, muzzle]):
		return

	var turret: Node2D = null
	if tank.has_method("get_turret_pivot"):
		turret = tank.get_turret_pivot() as Node2D
	var recoil_target: Node2D = turret if is_instance_valid(turret) else tank
	# turret_pivot's local +X follows the aim, so a local LEFT kick travels
	# backward along the barrel regardless of world aim. The tank body never
	# rotates (ADR-0009), which keeps this stable.
	var kick_dir: Vector2 = Vector2.LEFT if is_instance_valid(turret) else -aim_dir.normalized()
	Juicee.recoil(recoil_target, kick_dir, _config.fire_recoil_distance,
		_config.fire_recoil_return_sec)

	var anchor := _anchor_at(muzzle)
	if anchor != null and _config.fire_muzzle_particles > 0:
		_muzzle_flame(anchor, aim_dir)
	Juicee.shake_camera(self, _config.fire_shake_intensity,
		_config.fire_shake_duration, _config.fire_shake_frequency)
	_rumble(_config.fire_rumble_weak, _config.fire_rumble_strong,
		_config.fire_rumble_duration)


## Player bullet spawned (FEEL-07). Leaves a capped string of fading ghosts
## behind [bullet] so speed reads at a glance. Ghosts live in world space and
## drain on their own; a bullet freed by a hit stops laying ghosts on the next
## interval (Juicee checks the target's validity).
##
## The effect is held in `_trail_keepers` for its whole life: without that,
## killing the bullet frees the effect before its drain code runs and every
## ghost stays on screen forever (see `_trail_hold_ms()`).
func bullet_trail(bullet: Node2D) -> void:
	if not is_instance_valid(bullet):
		return
	if _emit(&"bullet_trail", [bullet]):
		return
	var trail := JuiceeTrailEffect.new()
	trail.interval = _config.fire_trail_interval_sec
	trail.max_ghosts = _config.fire_trail_ghosts
	trail.duration = _config.fire_trail_duration_sec
	trail.ghost_modulate = _config.fire_trail_color
	_trail_keepers[trail] = _now() + _trail_hold_ms()
	trail.apply(bullet)


## A solid hit landed on [target] — the T1 kit (ADR-0022): directional sparks,
## tinted flash, jelly squash, camera shake, weak rumble and a short slow.
##
## Laser hits are exempt from the time and camera channels (the beam already
## reads as continuous; a per-tick freeze would stutter the weapon) and still
## keep their own beam visual and audio.
##
## Weakpoint escalation is intentionally not extended here yet — the existing
## shake multiplier is kept as-is and the rest lands with the weakpoint system
## pass. Killing blows do not come through here either: the target is freed
## that frame, so the T2 kit owns their feedback.
func hit(target: Node2D, normal: Vector2, is_weakpoint: bool, is_laser: bool) -> void:
	if not is_instance_valid(target):
		return
	if _emit(&"hit", [target, normal, is_weakpoint, is_laser]):
		return
	if is_laser:
		return

	var dir: Vector2 = normal
	if dir.length_squared() < 0.0001:
		dir = Vector2.RIGHT
	Juicee.hit_spark(target, dir, _config.hit_spark_amount,
		_config.hit_spark_speed, _config.hit_spark_cone)

	_flash_sprites(target, _config.hit_flash_color, _config.hit_flash_duration)
	_wobble(target)

	var amp: float = _config.hit_shake_intensity
	if is_weakpoint:
		amp *= _config.hit_weakpoint_shake_mult
	Juicee.shake_camera(self, amp, _config.hit_shake_duration,
		_config.hit_shake_frequency)
	_rumble(_config.hit_rumble_weak, _config.hit_rumble_strong,
		_config.hit_rumble_duration)
	# The time channel is what turns "sparks appeared" into "I hit something
	# solid" (ADR-0022 §Context). 0 fully disables it for tuning.
	slow(_config.hit_stop_ms, Tier.GLOBAL_SLOW)


## Kill / explosion at a world position. Emits the debris burst, shakes the
## camera and requests a short global slow. [radius] scales the burst count so
## a tank death reads bigger than a turret death.
func kill(pos: Vector2, radius: float) -> void:
	if _emit(&"kill", [pos, radius]):
		return

	var anchor := _anchor_at(pos)
	if anchor != null:
		var ref: float = maxf(_config.kill_reference_radius, 0.001)
		var scale: float = clampf(radius / ref, 0.6, 1.8)
		var amount: int = int(round(float(_config.kill_burst_amount) * scale))
		if amount > 0:
			Juicee.burst(anchor, amount, _config.kill_burst_color, 360.0)
	Juicee.shake_camera(self, _config.kill_shake_intensity,
		_config.kill_shake_duration, _config.kill_shake_frequency)
	slow(_config.kill_stop_ms, Tier.GLOBAL_SLOW)
	_rumble(_config.kill_rumble_weak, _config.kill_rumble_strong,
		_config.kill_rumble_duration)


## Successful Duang. The gold ring itself stays native until FEEL-06; this adds
## the pulse, shake and rumble.
func parry(pos: Vector2) -> void:
	if _emit(&"parry", [pos]):
		return
	var anchor := _anchor_at(pos)
	if anchor != null and _config.parry_burst_amount > 0:
		Juicee.burst(anchor, _config.parry_burst_amount, _config.parry_color, 360.0)
	Juicee.shake_camera(self, _config.parry_shake_intensity,
		_config.parry_shake_duration, _config.parry_shake_frequency)
	_rumble(_config.kill_rumble_weak, _config.kill_rumble_strong,
		_config.parry_shake_duration)


## The player took damage. Shakes the camera, flashes the tank sprites and
## rumbles. The red full-screen tint stays in Arena until FEEL-06.
func player_hurt(tank: Node2D = null) -> void:
	if _emit(&"player_hurt", [tank]):
		return
	Juicee.shake_camera(self, _config.hurt_shake_intensity,
		_config.hurt_shake_duration, _config.hurt_shake_frequency)
	if is_instance_valid(tank):
		_flash_sprites(tank, _config.hurt_flash_color, _config.hurt_flash_duration)
	_rumble(_config.hit_rumble_weak, _config.hit_rumble_strong,
		_config.hurt_shake_duration)


## A bullet hit a wall / prop. Small directional sparks; no shake.
func impact(pos: Vector2, normal: Vector2) -> void:
	if _emit(&"impact", [pos, normal]):
		return
	var anchor := _anchor_at(pos)
	if anchor == null or _config.impact_spark_amount <= 0:
		return
	var dir: Vector2 = normal
	if dir.length_squared() < 0.0001:
		dir = Vector2.UP
	Juicee.hit_spark(anchor, dir, _config.impact_spark_amount,
		_config.impact_spark_speed, _config.impact_spark_cone)


# ---------------------------------------------------------------------------
# Time-scale arbitration (ADR-0014 retained; Juicee owns the write)

## Request a hit-stop. Strongest tier wins; same-tier requests take the MAX end
## time (never the sum); a weaker request during an active stronger tier is
## ignored. Laser exemption is the caller's job (do not call).
func slow(duration_ms: int, tier: int = Tier.GLOBAL_SLOW) -> void:
	if tier <= 0 or duration_ms <= 0:
		return

	var now := _now()
	if _active_tier != TIER_NONE and now >= _active_until_ms:
		_active_tier = TIER_NONE
		_active_until_ms = 0

	if _active_tier != TIER_NONE and tier < _active_tier:
		_post(&"ignored", [duration_ms, tier])
		return

	var end_at: int = now + duration_ms
	if _active_tier == tier:
		end_at = maxi(_active_until_ms, end_at)
	_active_tier = tier
	_active_until_ms = end_at

	if _sink.is_valid():
		_post(&"slow", [duration_ms, tier, end_at])
		return

	var scale_during: float = 0.0 if tier == Tier.FULL_FREEZE else _config.global_slow_scale
	# Juicee's JuiceeStateStack ref-counts the time_scale capture, so nested
	# same-tier requests restore only after the last hold releases.
	Juicee.hit_stop(self, float(duration_ms) / 1000.0, scale_during)


## Full freeze (Duang success). Shorthand for the strongest tier.
func freeze(duration_ms: int) -> void:
	slow(duration_ms, Tier.FULL_FREEZE)


## Safety reset for scene transitions (GameDirector). Clears the arbitration
## window and guarantees Engine.time_scale is 1.0 so a hit-stop cannot freeze
## the next scene. Juicee's pending holds still release to their captured
## original (1.0), so this is idempotent.
func reset_time() -> void:
	_active_tier = TIER_NONE
	_active_until_ms = 0
	Engine.time_scale = 1.0


## Current active tier. Expires lazily, so callers get TIER_NONE once the wall
## clock passes the window.
func get_active_tier() -> int:
	if _active_tier != TIER_NONE and _now() >= _active_until_ms:
		_active_tier = TIER_NONE
		_active_until_ms = 0
	return _active_tier


# ---------------------------------------------------------------------------
# Internals

## Directional muzzle flame.
##
## Built from Juicee's hit-spark effect rather than `Juicee.burst()` for two
## reasons: `burst()` has no direction parameter, so a cone would always spray
## +X whichever way the barrel points; and `Juicee.hit_spark()` does not expose
## colour or gravity. Zero gravity keeps the flame shooting out of the barrel
## instead of arcing down like an impact spark.
func _muzzle_flame(anchor: Node2D, aim_dir: Vector2) -> void:
	var flame := JuiceeHitSparkEffect.new()
	flame.amount = _config.fire_muzzle_particles
	flame.speed = _config.fire_muzzle_speed
	flame.cone = _config.fire_muzzle_cone
	flame.color = _config.fire_muzzle_color
	flame.gravity = Vector2.ZERO
	flame.apply(anchor, {"hit_direction": aim_dir})


## Emit an intent to the test sink. Returns true when a sink is installed, in
## which case the caller must skip the real Juicee call.
func _emit(intent: StringName, args: Array) -> bool:
	if not _sink.is_valid():
		return false
	_sink.call(intent, args)
	return true


## Sink-only notification for the arbitration path (no Juicee call either way).
func _post(intent: StringName, args: Array) -> void:
	if _sink.is_valid():
		_sink.call(intent, args)


func _now() -> int:
	if _clock.is_valid():
		return int(_clock.call())
	return Time.get_ticks_msec()


## How long one trail can still own ghosts after it was started.
##
## A trail lays ghosts for `duration`, then drains them at one interval each;
## a stop that lands just before a wake-up adds one more interval. Anything the
## effect does is over by then.
func _trail_hold_ms() -> int:
	var seconds: float = _config.fire_trail_duration_sec \
		+ _config.fire_trail_interval_sec * float(_config.fire_trail_ghosts + 2)
	return int(seconds * 1000.0) + 1


## Drop trails that finished on their own.
##
## Why this exists: `_trail_keepers` is the only reference to each ad-hoc
## `JuiceeTrailEffect`. Juicee watches the bullet and calls `stop()` when it
## leaves the tree (a killing hit), and `stop()` drops Juicee's own keep-alive.
## With no other reference the effect is freed while its coroutine is suspended
## mid-`await`, so the block that fades and frees the ghosts never runs — and
## because the ghosts are world-space siblings of the bullet, they stay on
## screen for the rest of the run. Holding the effect until its longest possible
## life lets that block run (it frees them at once on a stop).
func _prune_trail_keepers() -> void:
	if _trail_keepers.is_empty():
		return
	var now := _now()
	for trail in _trail_keepers.keys():
		if now >= _trail_keepers[trail]:
			_trail_keepers.erase(trail)


## Reusable anchor at a world position, parented to the current scene so
## Juicee's particles land in world space. Null when no scene is running.
func _anchor_at(pos: Vector2) -> Node2D:
	var tree := get_tree()
	if tree == null:
		return null
	var scene: Node = tree.current_scene
	if scene == null:
		return null
	if _anchor == null or not is_instance_valid(_anchor) or _anchor.get_parent() != scene:
		_anchor = Node2D.new()
		_anchor.name = "FeelFxAnchor"
		scene.add_child(_anchor)
	_anchor.global_position = pos
	return _anchor


func _flash_sprites(node: Node, color: Color, duration: float) -> void:
	if not is_instance_valid(node):
		return
	_sprite_buf.clear()
	_collect_sprites(node, _sprite_buf)
	for sprite in _sprite_buf:
		if is_instance_valid(sprite):
			Juicee.flash(sprite, color, duration)


func _collect_sprites(node: Node, out: Array[CanvasItem]) -> void:
	if node is Sprite2D or node is AnimatedSprite2D:
		out.append(node as CanvasItem)
	for child in node.get_children():
		_collect_sprites(child, out)


func _rumble(weak: float, strong: float, duration: float) -> void:
	if duration <= 0.0:
		return
	Juicee.rumble(self, weak, strong, duration)


## Pitch scale for a repeated impact SFX, drawn from `sfx_pitch_min`..max
## (ADR-0022 §4). Callers ask Feel instead of rolling their own RNG so the
## variance source stays seedable and tests stay deterministic.
func vary_pitch() -> float:
	var lo: float = minf(_config.sfx_pitch_min, _config.sfx_pitch_max)
	var hi: float = maxf(_config.sfx_pitch_min, _config.sfx_pitch_max)
	return _rng.randf_range(lo, hi)


## Squash-and-stretch on the target's VISUAL node only.
##
## Never the body: enemy roots are StaticBody2D / CharacterBody2D, and scaling
## one would scale its CollisionShape2D too — a gameplay change in a feel
## sprint. The visual pivot is used when the entity exposes one, otherwise the
## first sprite child (turret: BodySprite; the barrel stays rigid, which reads
## correctly for metal). No pivot and no sprite -> no wobble.
func _wobble(target: Node2D) -> void:
	if _config.hit_jelly_amount <= 0.0 or _config.hit_jelly_duration <= 0.0:
		return
	if Juicee.accessibility.reduced_motion:
		return
	var visual := _visual_scale_target(target)
	if visual == null:
		return
	Juicee.jelly_wobble(visual, _config.hit_jelly_amount,
		_config.hit_jelly_frequency, _config.hit_jelly_duration,
		_config.hit_jelly_decay)


func _visual_scale_target(target: Node2D) -> Node2D:
	if target.has_method("get_feel_visual_pivot"):
		var pivot = target.call("get_feel_visual_pivot")
		if pivot is Node2D and is_instance_valid(pivot):
			return pivot as Node2D
	var chassis := target.get_node_or_null("chassis_pivot")
	if chassis is Node2D:
		return chassis as Node2D
	var body_sprite := target.get_node_or_null("BodySprite")
	if body_sprite is Node2D:
		return body_sprite as Node2D
	var first := target.get_child(0) if target.get_child_count() > 0 else null
	if first is Sprite2D:
		return first as Node2D
	return null


# ---------------------------------------------------------------------------
# Test seams (ADR-0021). Production code must never call these.

## Capture feel intents instead of running Juicee. Pass an empty Callable to
## restore production behavior.
func _set_sink(callable: Callable) -> void:
	_sink = callable


## Inject a deterministic wall clock (milliseconds). Empty restores real time.
func _set_clock(callable: Callable) -> void:
	_clock = callable


## Pin the pitch-variance source so assertions stay deterministic.
func _set_rng_seed(seed_value: int) -> void:
	_rng.seed = seed_value


## Reset arbitration + seams. Juicee's own state is restored by the test
## harness (`Engine.time_scale = 1.0` in after_each).
func _test_reset() -> void:
	_active_tier = TIER_NONE
	_active_until_ms = 0
	_sink = Callable()
	_clock = func() -> int: return Time.get_ticks_msec()
	_anchor = null
	_sprite_buf.clear()
	_trail_keepers.clear()
