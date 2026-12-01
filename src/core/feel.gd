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

## 疾影 art (LOOP-02), all from the shared art pools:
## - blink_shot.png is Kenney Top-down Tanks Redux shotOrange (CC0), copied
##   from leo_files/ source packs into assets/art/vfx at import time.
## - The bullet and muzzle-flare textures are the ones the laser already uses.
const TEX_BLINK_SHOT := preload("res://assets/art/vfx/blink_shot.png")
const TEX_BLINK_BULLET := preload("res://assets/art/weapons/bulletBlue1.png")
const TEX_BLINK_FLARE := preload("res://assets/art/vfx/laser_muzzle_flare.png")
## Kenney's shot art points up (-Y) at rotation 0, so align it with aim by
## adding a quarter turn.
const BLINK_SHOT_ANGLE_OFFSET := PI * 0.5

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
# Sprite2D-only buffer for 疾影 ghost copies (world-space Sprite2D snapshots).
var _ghost_buf: Array[Sprite2D] = []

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
	Juicee.recoil(recoil_target, kick_dir, _config.fire_recoil_distance,
		_config.fire_recoil_return_sec)

	# FEEL-08 (2026-11-30 tuning table): the star level selects an explicit
	# muzzle particle count (0/4/8/12). Recoil, shake and rumble stay flat —
	# upgrades read through the flame and the weapon's own fire-rate, not by
	# inflating every channel.
	var particles := _particles_for(star)
	if particles > 0:
		if is_instance_valid(turret):
			_muzzle_flame_on_turret(turret, muzzle, particles)
		else:
			var anchor := _anchor_at(muzzle)
			if anchor != null:
				_muzzle_flame(anchor, aim_dir, particles)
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
func bullet_trail(bullet: Node2D, star_level: int = 0) -> void:
	if not is_instance_valid(bullet):
		return
	var star := clampi(star_level, 0, MAX_STAR_LEVEL)
	if _emit(&"bullet_trail", [bullet, star]):
		return
	# FEEL-08 table: no trail at Lv0/Lv1, one ghost at Lv2, two at Lv3.
	var ghosts := _trail_ghosts_for(star)
	if ghosts <= 0:
		return
	var trail := JuiceeTrailEffect.new()
	trail.interval = _config.fire_trail_interval_sec
	trail.max_ghosts = ghosts
	trail.duration = _config.fire_trail_duration_sec
	trail.ghost_modulate = _config.fire_trail_color
	_trail_keepers[trail] = _now() + _trail_hold_ms(ghosts)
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
# 疾影 Blink Strike performance (LOOP-02)
#
# The performance is a 3 s scripted beat owned by CombatLoop; this section only
# turns its geometry into readable motion. All values come from FeelConfig's
# blink_* block, and every Juicee call stays inside this adapter (ADR-0021).

## Dash beat (t=0): a string of fading tank copies along the dash path plus an
## arrival flash on the real tank at [param end]. The copies are plain Sprite2D
## snapshots because the tank teleports (JuiceeAfterimageEffect needs continuous
## motion, which a scripted teleport never produces).
func blink_dash(tank: Node2D, start: Vector2, end: Vector2) -> void:
	if _emit(&"blink_dash", [tank, start, end]):
		return
	if not is_instance_valid(tank):
		return
	var count: int = maxi(2, _config.blink_ghost_count)
	for i in range(count - 1):
		var t: float = float(i) / float(count - 1)
		_spawn_tank_ghost(tank, start.lerp(end, t))
	_flash_sprites(tank, Color(0.80, 0.94, 1.0, 1.0), 0.12)


## One flash-shot beat (steps 1-3): ghost at the departure point, arrival
## flash, muzzle flare, and a bullet visual that flies to [param target] and
## lands with a spark + target flash. No damage here — CombatLoop settles all
## four segments at the end of the performance (GDD §3.3).
func blink_shot(tank: Node2D, target: Node2D, from_pos: Vector2,
		to_pos: Vector2) -> void:
	if _emit(&"blink_shot", [tank, target, from_pos, to_pos]):
		return
	if not is_instance_valid(tank):
		return
	_spawn_tank_ghost(tank, from_pos)
	_flash_sprites(tank, Color(0.80, 0.94, 1.0, 1.0), 0.10)
	if not is_instance_valid(target):
		return
	var dir: Vector2 = target.global_position - to_pos
	if dir.length_squared() < 0.001:
		return
	dir = dir.normalized()
	var muzzle := _muzzle_point(tank, dir)
	_spawn_flare(muzzle, _config.blink_shot_flare_sec)
	_spawn_shot_visual(muzzle, target, dir)


## Charge beat (step 4, back beside the target): the muzzle flare swells for
## [member FeelConfig.blink_charge_sec] and the target gets a short highlight.
## Returns that duration so the Arena can schedule the finisher without
## reaching into Feel's config.
func blink_charge(tank: Node2D, target: Node2D) -> float:
	var duration: float = maxf(0.05, _config.blink_charge_sec)
	if _emit(&"blink_charge", [tank, target]):
		return duration
	if not is_instance_valid(tank) or not is_instance_valid(target):
		return duration
	var dir: Vector2 = target.global_position - tank.global_position
	if dir.length_squared() < 0.001:
		return duration
	dir = dir.normalized()
	_spawn_charge_flare(_muzzle_point(tank, dir), duration)
	_flash_sprites(target, Color(0.70, 0.90, 1.0, 1.0), 0.20)
	return duration


## Finisher blast (scheduled by the Arena after the charge): a scaled-up
## shotOrange at the muzzle, aimed at the target. No beam and no blast at the
## target — the target reacts at the settlement instead (user decision
## 2026-12-01).
func blink_finisher(tank: Node2D, target: Node2D) -> void:
	if _emit(&"blink_finisher", [tank, target]):
		return
	if not is_instance_valid(tank):
		return
	var dir: Vector2 = tank.turret_dir
	if is_instance_valid(target):
		dir = target.global_position - tank.global_position
	if dir.length_squared() < 0.001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var scene := _scene_root()
	if scene == null:
		return
	var blast := Sprite2D.new()
	blast.name = "FeelBlinkFinisher"
	blast.texture = TEX_BLINK_SHOT
	blast.rotation = dir.angle() + BLINK_SHOT_ANGLE_OFFSET
	blast.z_index = 20
	scene.add_child(blast)
	blast.global_position = _muzzle_point(tank, dir)
	var scale_to: float = maxf(1.0, _config.blink_finisher_scale)
	var life: float = maxf(0.05, _config.blink_finisher_sec)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(blast, "scale", Vector2(scale_to, scale_to), life * 0.45)
	tween.tween_property(blast, "modulate:a", 0.0, life)
	tween.chain().tween_callback(func() -> void:
		if is_instance_valid(blast):
			blast.queue_free())
	Juicee.shake_camera(self, _config.blink_finisher_shake_intensity,
		_config.hit_shake_duration, _config.hit_shake_frequency)


## Settlement beat (t=3.0): one strong hit reaction when all four damage
## segments land at once. The Arena calls this instead of the per-hit Feel
## path so four same-frame hits do not stack four shakes / four flashes.
func blink_settle(target: Node2D, dir: Vector2) -> void:
	# Sink captures the intent but must not skip the time channel, same rule as
	# hit(): the hit-stop wiring stays testable without spawning Juicee.
	var sunk := _emit(&"blink_settle", [target, dir])
	if not sunk:
		if is_instance_valid(target):
			var d: Vector2 = dir
			if d.length_squared() < 0.001:
				d = Vector2.RIGHT
			d = d.normalized()
			Juicee.hit_spark(target, d, _config.blink_settle_spark_amount,
				_config.hit_spark_speed, _config.hit_spark_cone)
			_flash_sprites(target, _config.hit_weakpoint_flash_color,
				_config.hit_flash_duration)
			Juicee.shake_camera(self, _config.blink_settle_shake_intensity,
				_config.hit_shake_duration, _config.hit_shake_frequency)
	slow(_config.blink_settle_stop_ms, Tier.GLOBAL_SLOW)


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
		amount: int) -> void:
	var flame := _make_muzzle_flame(amount)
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
func _muzzle_flame(anchor: Node2D, aim_dir: Vector2, amount: int) -> void:
	var flame := _make_muzzle_flame(amount)
	flame.apply(anchor, {"hit_direction": aim_dir})


## Shared muzzle-flame configuration. All values come from `FeelConfig`.
func _make_muzzle_flame(amount: int) -> JuiceeHitSparkEffect:
	var flame := JuiceeHitSparkEffect.new()
	flame.amount = maxi(1, amount)
	flame.speed = _config.fire_muzzle_speed
	flame.cone = _config.fire_muzzle_cone
	flame.color = _config.fire_muzzle_color
	flame.gravity = Vector2.ZERO
	return flame


# ---------------------------------------------------------------------------
# FEEL-08 — star-level fire scaling (never gameplay)

## Muzzle particle count for [param star_level] (FEEL-08 explicit ladder).
func _particles_for(star_level: int) -> int:
	match clampi(star_level, 0, MAX_STAR_LEVEL):
		0: return _config.fire_muzzle_particles_lv0
		1: return _config.fire_muzzle_particles_lv1
		2: return _config.fire_muzzle_particles_lv2
		_: return _config.fire_muzzle_particles_lv3


## Trail ghost count for [param star_level]; 0 means "no trail spawned".
func _trail_ghosts_for(star_level: int) -> int:
	match clampi(star_level, 0, MAX_STAR_LEVEL):
		0: return _config.fire_trail_ghosts_lv0
		1: return _config.fire_trail_ghosts_lv1
		2: return _config.fire_trail_ghosts_lv2
		_: return _config.fire_trail_ghosts_lv3


## Effective fire-channel values at [param star_level] (FEEL-08), read-only.
## F3 renders the whole ladder from this so the in-game preview matches the
## tuning table exactly instead of the panel re-deriving it.
func fire_values_at(star_level: int) -> Dictionary:
	var star := clampi(star_level, 0, MAX_STAR_LEVEL)
	return {
		"particles": _particles_for(star),
		"recoil": _config.fire_recoil_distance,
		"shake": _config.fire_shake_intensity,
		"rumble_weak": _config.fire_rumble_weak,
		"rumble_strong": _config.fire_rumble_strong,
	}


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
func _trail_hold_ms(ghosts: int) -> int:
	var seconds: float = _config.fire_trail_duration_sec \
		+ _config.fire_trail_interval_sec * float(ghosts + 2)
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


# --- 疾影 performance internals ----------------------------------------------

## Current scene root (world-space parent for the transient sprites below).
func _scene_root() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	return tree.current_scene


## Barrel-tip world position for scripted shots.
func _muzzle_point(tank: Node2D, dir: Vector2) -> Vector2:
	var origin: Vector2 = tank.global_position
	if tank.has_method("get_turret_pivot"):
		var pivot := tank.get_turret_pivot() as Node2D
		if pivot != null and is_instance_valid(pivot):
			origin = pivot.global_position
	return origin + dir * _config.blink_muzzle_offset_px


## One fading copy of the tank's sprites at [param pos]. Copies the Sprite2D
## children's world transforms, so the barrel's current angle is preserved.
func _spawn_tank_ghost(tank: Node2D, pos: Vector2) -> void:
	var scene := _scene_root()
	if scene == null or not is_instance_valid(tank):
		return
	_ghost_buf.clear()
	if tank.has_method("get_ghost_sprites"):
		# Tank returns only chassis/turret sprites; generic Node2D fallbacks get
		# every Sprite2D (tests / stand-ins).
		for sprite in tank.call("get_ghost_sprites"):
			if sprite is Sprite2D:
				_ghost_buf.append(sprite as Sprite2D)
	else:
		_collect_sprite2d(tank, _ghost_buf)
	if _ghost_buf.is_empty():
		return
	var offset: Vector2 = pos - tank.global_position
	var ghosts: Array[Node2D] = []
	var tint: Color = _config.blink_ghost_color
	var alpha: float = _config.blink_ghost_alpha
	for src in _ghost_buf:
		if not is_instance_valid(src) or src.texture == null:
			continue
		var ghost := Sprite2D.new()
		ghost.texture = src.texture
		ghost.centered = src.centered
		ghost.offset = src.offset
		ghost.flip_h = src.flip_h
		ghost.flip_v = src.flip_v
		ghost.region_enabled = src.region_enabled
		ghost.region_rect = src.region_rect
		ghost.z_index = src.z_index
		ghost.rotation = src.global_rotation
		ghost.scale = src.global_scale
		ghost.modulate = Color(tint.r, tint.g, tint.b, alpha)
		scene.add_child(ghost)
		ghost.global_position = src.global_position + offset
		ghosts.append(ghost)
	_ghost_buf.clear()
	if ghosts.is_empty():
		return
	var life: float = maxf(0.05, _config.blink_ghost_lifetime_sec)
	var tween := create_tween()
	tween.set_parallel(true)
	for g in ghosts:
		tween.tween_property(g, "modulate:a", 0.0, life)
	tween.chain().tween_callback(func() -> void:
		for g in ghosts:
			if is_instance_valid(g):
				g.queue_free())


## Short-lived muzzle flare at [param pos] (the laser's flare texture).
func _spawn_flare(pos: Vector2, duration: float) -> void:
	var scene := _scene_root()
	if scene == null:
		return
	var flare := Sprite2D.new()
	flare.name = "FeelBlinkFlare"
	flare.texture = TEX_BLINK_FLARE
	flare.z_index = 12
	scene.add_child(flare)
	flare.global_position = pos
	var base: float = maxf(0.05, _config.blink_flare_scale)
	var reach: float = base * 1.6
	flare.scale = Vector2(base, base)
	var life: float = maxf(0.05, duration)
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(flare, "scale", Vector2(reach, reach), life)
	tween.tween_property(flare, "modulate:a", 0.0, life)
	tween.chain().tween_callback(func() -> void:
		if is_instance_valid(flare):
			flare.queue_free())


## Swelling flare that holds through the charge window, then snaps out.
func _spawn_charge_flare(pos: Vector2, duration: float) -> void:
	var scene := _scene_root()
	if scene == null:
		return
	var flare := Sprite2D.new()
	flare.name = "FeelBlinkChargeFlare"
	flare.texture = TEX_BLINK_FLARE
	flare.z_index = 12
	scene.add_child(flare)
	flare.global_position = pos
	var base: float = maxf(0.05, _config.blink_flare_scale) * 1.2
	var reach: float = maxf(0.05, _config.blink_flare_scale) * 2.0
	flare.scale = Vector2(base, base)
	var life: float = maxf(0.05, duration)
	var tween := create_tween()
	tween.tween_property(flare, "scale", Vector2(reach, reach), life * 0.8)
	tween.tween_interval(life * 0.1)
	tween.tween_property(flare, "modulate:a", 0.0, life * 0.1)
	tween.tween_callback(func() -> void:
		if is_instance_valid(flare):
			flare.queue_free())


## Bullet visual flying from [param muzzle] to [param target]; lands with a
## spark + target flash, but deals no damage (settlement is at t=3.0).
func _spawn_shot_visual(muzzle: Vector2, target: Node2D, dir: Vector2) -> void:
	var scene := _scene_root()
	if scene == null:
		return
	var shot := Sprite2D.new()
	shot.name = "FeelBlinkShot"
	shot.texture = TEX_BLINK_BULLET
	shot.rotation = dir.angle()
	shot.z_index = 10
	scene.add_child(shot)
	shot.global_position = muzzle
	var travel: float = maxf(0.01, _config.blink_shot_travel_sec)
	var target_id: int = target.get_instance_id()
	var landing: Vector2 = target.global_position
	var tween := create_tween()
	tween.tween_property(shot, "global_position", landing, travel)
	tween.tween_callback(func() -> void:
		if is_instance_valid(shot):
			shot.queue_free()
		_blink_shot_landing(target_id, dir))


## A scripted shot connects: directional spark + short flash. No damage, no
## shake — three of these play before the single settlement beat.
func _blink_shot_landing(target_id: int, dir: Vector2) -> void:
	var target := instance_from_id(target_id) as Node2D
	if target == null or not is_instance_valid(target):
		return
	Juicee.hit_spark(target, dir, _config.blink_shot_spark_amount,
		_config.hit_spark_speed, _config.hit_spark_cone)
	_flash_sprites(target, _config.hit_flash_color, 0.12)


func _collect_sprite2d(node: Node, out: Array[Sprite2D]) -> void:
	if node is Sprite2D:
		out.append(node as Sprite2D)
	for child in node.get_children():
		_collect_sprite2d(child, out)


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
	_ghost_buf.clear()
	_trail_keepers.clear()
	_wobble_targets.clear()
	_heat = 0.0
	_heat_last_ms = -1
	_boiling = false
	_last_pitch = 1.0
