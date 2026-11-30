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

## Highest gameplay star level (PickupConfig.max_star_level is pinned to 3).
## FEEL-08's presentation multipliers clamp here so a stray level cannot scale
## effects past the tuned tables.
const MAX_STAR_LEVEL := 3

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

# Sprites that currently own a jelly wobble, instance id -> owner (sprite ref
# + expiry in wall ms). Two overlapping wobbles on one sprite would fight over
# its base scale and restore it to the wrong value, so a second hit waits its
# turn. Keyed by id so pruning never has to validate a freed Node2D as a typed
# dictionary key (see `_prune_wobble_targets`).
class WobbleOwner:
	extends RefCounted
	var sprite: Node2D
	var expires_ms: int

	func _init(visual: Node2D, expires: int) -> void:
		sprite = visual
		expires_ms = expires


var _wobble_targets: Dictionary[int, WobbleOwner] = {}

# One RNG for bounded variance (ADR-0022 §4). Tests pin a seed through
# `_set_rng_seed()` so audio variance assertions stay deterministic.
var _rng := RandomNumberGenerator.new()

# Boiling-pitch spike state. Heat decays lazily against the injected clock, so
# there is no per-frame cost and tests can advance time deterministically.
# _heat_last_ms uses -1 as "never stamped" so a fake clock starting at 0 decays.
var _heat: float = 0.0
var _heat_last_ms: int = -1
var _boiling: bool = false
var _last_pitch: float = 1.0


func _ready() -> void:
	_config = ConfigCatalog.get_typed(&"feel", FeelConfig) as FeelConfig
	if _config == null:
		push_warning("Feel: 'feel' config not found; using defaults")
		_config = FeelConfig.new()
	if not _clock.is_valid():
		_clock = func() -> int: return Time.get_ticks_msec()
	_rng.randomize()
	_boiling = _config.sfx_boiling_default


func _process(_delta: float) -> void:
	_prune_trail_keepers()
	_prune_wobble_targets()


# ---------------------------------------------------------------------------
# Chain intents (FEEL-01 / 02 / 03)

## Player main gun fired. Kicks the turret backward along its barrel, emits a
## muzzle burst, and adds a small camera shake + rumble.
func fire(tank: Node2D, aim_dir: Vector2, muzzle: Vector2,
		star_level: int = 0) -> void:
	if not is_instance_valid(tank):
		return
	var star := clampi(star_level, 0, MAX_STAR_LEVEL)
	if _emit(&"fire", [tank, aim_dir, muzzle, star]):
		return

	var turret: Node2D = null
	if tank.has_method("get_turret_pivot"):
		turret = tank.get_turret_pivot() as Node2D
	var recoil_target: Node2D = turret if is_instance_valid(turret) else tank
	# Recoil tweens `position`, an offset in the target's PARENT frame. The Tank
	# root never rotates (ADR-0009), so that frame is world space; a constant
	# local LEFT would always kick screen-left regardless of the barrel. Derive
	# the kick from the world aim (playtest bug fixed 2026-11-07).
	var kick_dir := _recoil_kick_dir(aim_dir, turret)
	var impact_mult := _star_mult(_config.fire_star_impact_gain, star)
	Juicee.recoil(recoil_target, kick_dir,
		_config.fire_recoil_distance * impact_mult,
		_config.fire_recoil_return_sec)

	var particle_mult := _star_mult(_config.fire_star_particle_gain, star)
	if _config.fire_muzzle_particles > 0:
		if is_instance_valid(turret):
			_muzzle_flame_on_turret(turret, muzzle, particle_mult)
		else:
			var anchor := _anchor_at(muzzle)
			if anchor != null:
				_muzzle_flame(anchor, aim_dir, particle_mult)
	# FEEL-08: each star level adds a distinct muzzle element (sparks -> ring ->
	# light lance) instead of only scaling the base flame. Local space keeps the
	# extra layers glued to a moving turret.
	if is_instance_valid(turret):
		_star_layers_local(turret, muzzle, star)
	else:
		var star_anchor := _anchor_at(muzzle)
		if star_anchor != null:
			_star_layers_world(star_anchor, aim_dir, star)
	Juicee.shake_camera(self, _config.fire_shake_intensity * impact_mult,
		_config.fire_shake_duration, _config.fire_shake_frequency)
	_rumble(_config.fire_rumble_weak * impact_mult,
		_config.fire_rumble_strong * impact_mult,
		_config.fire_rumble_duration)


## Player bullet spawned (FEEL-07). Leaves a capped string of fading ghosts
## behind [bullet] so speed reads at a glance. Ghosts live in world space and
## drain on their own; a bullet freed by a hit stops laying ghosts on the next
## interval (Juicee checks the target's validity).
##
## The effect is held in `_trail_keepers` for its whole life: without that,
## killing the bullet frees the effect before its drain code runs and every
## ghost stays on screen forever (see `_trail_hold_ms()`).
func bullet_trail(bullet: Node2D, star_level: int = 0) -> void:
	if not is_instance_valid(bullet):
		return
	var star := clampi(star_level, 0, MAX_STAR_LEVEL)
	if _emit(&"bullet_trail", [bullet, star]):
		return
	var trail := JuiceeTrailEffect.new()
	trail.interval = _config.fire_trail_interval_sec
	trail.max_ghosts = _trail_ghosts_for(star)
	trail.duration = _config.fire_trail_duration_sec
	trail.ghost_modulate = _config.fire_trail_color
	_trail_keepers[trail] = _now() + _trail_hold_ms()
	trail.apply(bullet)


## A solid hit landed on [target]. Fires ADR-0022's full T1 kit: directional
## spark spray, warm-white flash, jelly wobble, camera shake, rumble and the
## T1 hit-stop — the beat that makes a routine hit read as "solid" instead of
## "sparks appeared". A weakpoint promotes the kit to T1+ (more sparks, a
## white-hot flash, stronger shake) but never to T2.
##
## Explosions and weakpoints also request their own global slow through
## Damageable; the same-tier arbitration takes the MAX end time, never the sum.
##
## Laser hits are exempt from every T1 channel: the beam already reads as a
## continuous hit, and a per-tick freeze would stutter the weapon.
func hit(target: Node2D, normal: Vector2, is_weakpoint: bool, is_laser: bool) -> void:
	if not is_instance_valid(target):
		return
	# A test sink captures the intent but must NOT skip the time-channel
	# arbitration below: the T1 wiring has to be testable without spawning real
	# Juicee particles (whose release timer is time-scaled and would leak across
	# test files). Only the Juicee calls are skipped.
	var sunk := _emit(&"hit", [target, normal, is_weakpoint, is_laser])
	if is_laser:
		return

	if not sunk:
		var dir: Vector2 = normal
		if dir.length_squared() < 0.0001:
			dir = Vector2.RIGHT
		var visuals := _hit_visuals(is_weakpoint)
		var spark_amount: int = int(visuals.amount)
		var flash_color: Color = visuals.flash_color
		Juicee.hit_spark(target, dir, spark_amount,
			_config.hit_spark_speed, _config.hit_spark_cone)
		_flash_sprites(target, flash_color, _config.hit_flash_duration)
		_wobble(target)
		var amp: float = _config.hit_shake_intensity
		if is_weakpoint:
			amp *= _config.hit_weakpoint_shake_mult
		Juicee.shake_camera(self, amp, _config.hit_shake_duration,
			_config.hit_shake_frequency)
		_rumble(_config.hit_rumble_weak, _config.hit_rumble_strong,
			_config.hit_rumble_duration)

	# T1 time channel (FEEL-02). Data-driven: hit_stop_ms = 0 fully disables
	# it while the rest of the kit keeps playing (F1 tuning / accessibility).
	slow(_config.hit_stop_ms, Tier.GLOBAL_SLOW)


## Kill / explosion at a world position. Emits the debris burst, impact ring,
## zoom punch, camera shake and a short global slow. [radius] scales the burst
## count so a tank death reads bigger than a turret death. Music duck lives in
## the Arena (audio layer), not here.
func kill(pos: Vector2, radius: float) -> void:
	if _emit(&"kill", [pos, radius]):
		return

	var anchor := _anchor_at(pos)
	var v := _kill_visuals(radius)
	if anchor != null and v.burst_amount > 0:
		Juicee.burst(anchor, v.burst_amount, v.burst_color, 360.0)
	if anchor != null and v.ring_radius > 0.0:
		Juicee.impact_ring(anchor, v.ring_color, v.ring_spikes, v.ring_radius)
	Juicee.shake_camera(self, _config.kill_shake_intensity,
		_config.kill_shake_duration, _config.kill_shake_frequency)
	if v.zoom_factor > 1.0:
		Juicee.zoom_camera(self, v.zoom_factor, v.zoom_duration)
	slow(_config.kill_stop_ms, Tier.GLOBAL_SLOW)
	_rumble(_config.kill_rumble_weak, _config.kill_rumble_strong,
		_config.kill_rumble_duration)


## Kill/explosion visual parameters (ADR-0022 T2), pure for testability. The
## burst count is radius-scaled within [0.6, 1.8]; a 0 ring radius and 1.0 zoom
## factor both read as "off" at the call site.
func _kill_visuals(radius: float) -> Dictionary:
	var ref: float = maxf(_config.kill_reference_radius, 0.001)
	var scale: float = clampf(radius / ref, 0.6, 1.8)
	return {
		"burst_amount": int(round(float(_config.kill_burst_amount) * scale)),
		"burst_color": _config.kill_burst_color,
		"ring_radius": _config.kill_impact_ring_radius,
		"ring_spikes": _config.kill_impact_ring_spikes,
		"ring_color": _config.kill_impact_ring_color,
		"zoom_factor": _config.kill_zoom_factor,
		"zoom_duration": _config.kill_zoom_duration,
	}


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


## Bounded playback pitch for a repeated hit sound (ADR-0022 §4). The range
## comes from `sfx_pitch_min/max`; the RNG is this adapter's seeded one, so
## tests can pin the sequence through `_set_rng_seed()`.
func vary_pitch() -> float:
	var lo: float = minf(_config.sfx_pitch_min, _config.sfx_pitch_max)
	var hi: float = maxf(_config.sfx_pitch_min, _config.sfx_pitch_max)
	return _rng.randf_range(lo, hi)


## Playback pitch for a hit sound — the A/B entry point (FEEL-SPIKE-01).
##
## Random model (unchanged, the control): an independent draw inside
## sfx_pitch_min/max every call. Boiling model: each call counts as one solid
## hit, adds sfx_heat_per_hit, decays the pool against the injected clock first,
## and maps heat onto lerp(1.0, sfx_pitch_ceiling) plus a small jitter.
##
## Call this ONLY where a hit actually plays; reading the panel must use
## get_hit_heat() / peek_pitch(), which never add heat.
func hit_pitch() -> float:
	if not _boiling:
		_last_pitch = vary_pitch()
		return _last_pitch
	var heat := _current_heat() + _config.sfx_heat_per_hit
	_heat = minf(heat, 1.0)
	_heat_last_ms = _now()
	_last_pitch = _heat_mapped_pitch(_heat)
	return _last_pitch


## Read-only view of the hit pitch, WITHOUT counting a hit or consuming the RNG.
## Random mode returns the last pitch hit_pitch() produced (1.0 before any hit);
## boiling mode returns the jitter-free heat-mapped pitch for the current heat.
func peek_pitch() -> float:
	if not _boiling:
		return _last_pitch
	return lerpf(1.0, _config.sfx_pitch_ceiling, _current_heat())


## Current heat after applying lazy decay (0..1). Read-only.
func get_hit_heat() -> float:
	return _current_heat()


## Select the pitch model: true = boiling heat, false = random jitter (control).
func set_boiling_enabled(enabled: bool) -> void:
	_boiling = enabled


## True while the boiling heat model drives hit_pitch().
func is_boiling_enabled() -> bool:
	return _boiling


## Drop the heat pool to 0 (panel switches / scene resets).
func reset_hit_heat() -> void:
	_heat = 0.0
	_heat_last_ms = -1


# ---------------------------------------------------------------------------
# Internals

## Spark count and flash colour for a hit, with the weakpoint promotion
## (ADR-0022: spark count ×1.5, flash shifted white-hot). Pure so the
## escalation is testable without spawning Juicee particles.
func _hit_visuals(is_weakpoint: bool) -> Dictionary:
	var amount: int = _config.hit_spark_amount
	var flash_color: Color = _config.hit_flash_color
	if is_weakpoint:
		amount = int(round(float(amount) * _config.hit_weakpoint_spark_mult))
		flash_color = _config.hit_weakpoint_flash_color
	return {"amount": amount, "flash_color": flash_color}


## Sprite that carries the jelly wobble. Scaling a physics body would distort
## its collision shape, so the effect targets the first Sprite2D /
## AnimatedSprite2D under the hit node instead; no sprite means no wobble.
func _visual_scale_target(node: Node) -> Node2D:
	if node is Sprite2D or node is AnimatedSprite2D:
		return node as Node2D
	for child in node.get_children():
		if child is Node2D:
			var found := _visual_scale_target(child)
			if found != null:
				return found
	return null


## Jelly-wobble the hit target's sprite. Skipped while a previous wobble still
## owns that sprite: overlapping effects would each restore a different base
## scale and leave the sprite distorted.
func _wobble(target: Node2D) -> void:
	if _config.hit_jelly_amount <= 0.0 or _config.hit_jelly_duration <= 0.0:
		return
	var visual := _visual_scale_target(target)
	if visual == null:
		return
	var now := _now()
	var sprite_id := visual.get_instance_id()
	if _wobble_targets.has(sprite_id) and now < _wobble_targets[sprite_id].expires_ms:
		return
	_wobble_targets[sprite_id] = WobbleOwner.new(visual,
		now + int(_config.hit_jelly_duration * 1000.0))
	Juicee.jelly_wobble(visual, _config.hit_jelly_amount,
		_config.hit_jelly_frequency, _config.hit_jelly_duration,
		_config.hit_jelly_decay)


## Drop expired or freed wobble owners.
##
## Keyed by instance id, not by the Node2D reference: a killed enemy frees its
## sprite while the entry is still here, and every typed-dictionary operation
## (erase, even iteration) validates the key, so a freed object key logged
## "Attempted to erase an invalid (previously freed?) object instance" every
## frame (runtime error, 2026-11-16). An int key never validates against the
## object; the freed sprite is detected through `is_instance_valid` on the
## stored reference instead.
func _prune_wobble_targets() -> void:
	if _wobble_targets.is_empty():
		return
	var now := _now()
	var dropped := false
	for sprite_id in _wobble_targets.keys():
		var owner: WobbleOwner = _wobble_targets[sprite_id]
		if not is_instance_valid(owner.sprite) or now >= owner.expires_ms:
			_wobble_targets.erase(sprite_id)
			dropped = true
	if dropped and _wobble_targets.is_empty():
		_wobble_targets = {}  # release the bucket array early


## Directional muzzle flame attached to the moving turret.
##
## World-space emitters stay where the shot was fired: at 460 px/s tank speed
## and a 0.25 s flame life, the flash hangs ~100 px behind the barrel while
## driving (playtest bug, 2026-11-07). `local_space` parents the pooled
## particles to the turret instead, so they inherit both translation and
## rotation. The turret's local +X is the barrel axis, hence local RIGHT for
## the spray and a local-space muzzle offset.
func _muzzle_flame_on_turret(turret: Node2D, muzzle: Vector2,
		particle_mult: float = 1.0) -> void:
	var flame := _make_muzzle_flame(particle_mult)
	flame.local_space = true
	flame.apply(turret, {
		"hit_direction": Vector2.RIGHT,
		"local_offset": turret.to_local(muzzle),
	})


## Directional muzzle flame at a fixed world point (fallback for contexts
## without a turret pivot).
##
## Built from Juicee's hit-spark effect rather than `Juicee.burst()` for two
## reasons: `burst()` has no direction parameter, so a cone would always spray
## +X whichever way the barrel points; and `Juicee.hit_spark()` does not expose
## colour or gravity. Zero gravity keeps the flame shooting out of the barrel
## instead of arcing down like an impact spark.
func _muzzle_flame(anchor: Node2D, aim_dir: Vector2,
		particle_mult: float = 1.0) -> void:
	var flame := _make_muzzle_flame(particle_mult)
	flame.apply(anchor, {"hit_direction": aim_dir})


## Shared muzzle-flame configuration. All values come from `FeelConfig`.
func _make_muzzle_flame(particle_mult: float = 1.0) -> JuiceeHitSparkEffect:
	var flame := JuiceeHitSparkEffect.new()
	flame.amount = maxi(1, int(round(_config.fire_muzzle_particles * particle_mult)))
	flame.speed = _config.fire_muzzle_speed
	flame.cone = _config.fire_muzzle_cone
	flame.color = _config.fire_muzzle_color
	flame.gravity = Vector2.ZERO
	return flame


# ---------------------------------------------------------------------------
# FEEL-08 — star-level presentation (never gameplay)

## Presentation multiplier for a per-level gain: 1 + gain × clamp(star, 0, 3).
static func _star_mult(gain: float, star_level: int) -> float:
	return 1.0 + gain * float(clampi(star_level, 0, MAX_STAR_LEVEL))


func _star_sparks_active(star: int) -> bool:
	return star >= _config.fire_star_spark_from and _config.fire_star_spark_amount > 0


func _star_ring_active(star: int) -> bool:
	return star >= _config.fire_star_ring_from and _config.fire_star_ring_radius > 0.0


func _star_beam_active(star: int) -> bool:
	return star >= _config.fire_star_beam_from and _config.fire_star_beam_amount > 0


## Extra muzzle layers for a turret mount: local space, local +X barrel axis.
func _star_layers_local(turret: Node2D, muzzle: Vector2, star: int) -> void:
	var offset := turret.to_local(muzzle)
	if _star_sparks_active(star):
		_apply_star_effect(_make_star_sparks(), turret, Vector2.RIGHT, offset, true)
	if _star_ring_active(star):
		Juicee.impact_ring(_ring_anchor(turret, offset),
			_config.fire_star_ring_color,
			_config.fire_star_ring_spikes,
			_config.fire_star_ring_radius)
	if _star_beam_active(star):
		_apply_star_effect(_make_star_beam(), turret, Vector2.RIGHT, offset, true)


## Extra muzzle layers at a fixed world point (no turret pivot available).
func _star_layers_world(anchor: Node2D, aim_dir: Vector2, star: int) -> void:
	if _star_sparks_active(star):
		_apply_star_effect(_make_star_sparks(), anchor, aim_dir, Vector2.ZERO, false)
	if _star_ring_active(star):
		Juicee.impact_ring(anchor, _config.fire_star_ring_color,
			_config.fire_star_ring_spikes, _config.fire_star_ring_radius)
	if _star_beam_active(star):
		_apply_star_effect(_make_star_beam(), anchor, aim_dir, Vector2.ZERO, false)


func _apply_star_effect(effect: JuiceeHitSparkEffect, target: Node2D,
		dir: Vector2, offset: Vector2, local: bool) -> void:
	effect.local_space = local
	if local:
		effect.apply(target, {"hit_direction": dir, "local_offset": offset})
	else:
		effect.apply(target, {"hit_direction": dir})


## Small arcing sparks that outlive the flame (Lv1 element).
func _make_star_sparks() -> JuiceeHitSparkEffect:
	var sparks := JuiceeHitSparkEffect.new()
	sparks.amount = _config.fire_star_spark_amount
	sparks.speed = _config.fire_star_spark_speed
	sparks.cone = _config.fire_star_spark_cone
	sparks.lifetime = _config.fire_star_spark_lifetime
	sparks.color = _config.fire_muzzle_color
	sparks.gravity = Vector2(0, 240)
	sparks.spark_scale = 1.4
	return sparks


## Thin, fast lance along the barrel (Lv3 element). High speed + a 2° cone
## reads as a line instead of a puff — the direction version of "光柱".
func _make_star_beam() -> JuiceeHitSparkEffect:
	var beam := JuiceeHitSparkEffect.new()
	beam.amount = _config.fire_star_beam_amount
	beam.speed = _config.fire_star_beam_speed
	beam.cone = _config.fire_star_beam_cone
	beam.lifetime = _config.fire_star_beam_lifetime
	beam.color = _config.fire_star_beam_color
	beam.gravity = Vector2.ZERO
	beam.spark_scale = 1.0
	return beam


## Impact rings anchor to the muzzle in the turret's local frame; the temporary
## anchor is freed once the ring has expanded.
func _ring_anchor(turret: Node2D, offset: Vector2) -> Node2D:
	var anchor := Node2D.new()
	anchor.position = offset
	turret.add_child(anchor)
	var tree := get_tree()
	if tree != null:
		tree.create_timer(0.9, true).timeout.connect(func() -> void:
			if is_instance_valid(anchor):
				anchor.queue_free())
	return anchor


func _trail_ghosts_for(star_level: int) -> int:
	var ghosts := _config.fire_trail_ghosts
	if star_level >= _config.fire_trail_star_from:
		ghosts += _config.fire_trail_ghosts_star_bonus
	return clampi(ghosts, 2, 16)


## World-space direction of the recoil kick: straight back along the barrel.
##
## Juicee's recoil tweens `position`, an offset in the target node's PARENT
## frame rather than the node's own rotated frame. The Tank root never rotates
## (ADR-0009), so the parent frame is world space and the kick is the negated
## world aim — a hard-coded Vector2.LEFT always kicked screen-left even when
## the barrel pointed up or right (playtest bug, 2026-11-07). A zero aim falls
## back to the turret's current barrel axis (its local +X in world space); with
## no turret either, LEFT is the last-resort default.
static func _recoil_kick_dir(aim_dir: Vector2, turret: Node2D) -> Vector2:
	var barrel := aim_dir
	if barrel.length_squared() < 0.0001 and is_instance_valid(turret):
		barrel = turret.global_transform.x
	if barrel.length_squared() < 0.0001:
		return Vector2.LEFT
	return -barrel.normalized()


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


## Apply lazy decay and return the pool; does NOT add heat.
func _current_heat() -> float:
	var now := _now()
	if _heat_last_ms >= 0 and now > _heat_last_ms:
		var elapsed := float(now - _heat_last_ms) / 1000.0
		_heat = maxf(_heat - _config.sfx_heat_decay_per_sec * elapsed, 0.0)
	_heat_last_ms = now
	return _heat


func _heat_mapped_pitch(heat: float) -> float:
	var base := lerpf(1.0, _config.sfx_pitch_ceiling, heat)
	return base + _rng.randf_range(-_config.sfx_heat_jitter, _config.sfx_heat_jitter)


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


# ---------------------------------------------------------------------------
# Test seams (ADR-0021). Production code must never call these.

## Capture feel intents instead of running Juicee. Pass an empty Callable to
## restore production behavior.
func _set_sink(callable: Callable) -> void:
	_sink = callable


## Inject a deterministic wall clock (milliseconds). Empty restores real time.
func _set_clock(callable: Callable) -> void:
	_clock = callable


## Pin the variance RNG so pitch assertions are deterministic.
func _set_rng_seed(seed: int) -> void:
	_rng.seed = seed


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
	_wobble_targets.clear()
	_heat = 0.0
	_heat_last_ms = -1
	_boiling = false
	_last_pitch = 1.0
