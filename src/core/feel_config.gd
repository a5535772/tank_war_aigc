class_name FeelConfig
extends BaseConfig

## Data-driven tuning for the Feel layer (ADR-0021) and its impact stack
## (ADR-0022).
##
## Every number the Feel adapter feeds Juicee lives here; call sites pass
## gameplay intent only. Defaults preserve the vertical-slice feel values that
## were validated before Juicee landed, so the migration does not silently
## change how the game plays. Live tuning (FEEL-04) reads the @export_range
## metadata below through the F1 panel and the Remote Inspector — the range is
## the single source of truth for both.
##
## Field naming follows ADR-0022's `{tier}_{channel}_{property}` scheme so the
## tuner can group rows without a separate schema: `fire_*` / `hit_*` /
## `kill_*` / `parry_*` / `hurt_*` / `impact_*` / `global_*`.
##
## Scope: presentation only. Damage, fire rate, ammo, enemy values and drop
## rates belong to their own configs and must not be added here.

# --- Fire (FEEL-01) ---
## Backward kick distance in px applied to the turret pivot.
@export_range(4.0, 24.0, 0.5) var fire_recoil_distance: float = 12.0
## Seconds the turret takes to spring back to rest.
@export_range(0.08, 0.35, 0.01) var fire_recoil_return_sec: float = 0.18
## Muzzle burst particle count per star level (FEEL-08, 2026-11-30 table):
## 0 -> 4 -> 8 -> 12. Lv0 fires no flame; upgrades add it smoothly.
@export_range(0, 24, 1) var fire_muzzle_particles_lv0: int = 0
@export_range(0, 24, 1) var fire_muzzle_particles_lv1: int = 4
@export_range(0, 24, 1) var fire_muzzle_particles_lv2: int = 8
@export_range(0, 24, 1) var fire_muzzle_particles_lv3: int = 12
## Muzzle burst colour. Playtest-tuned 2026-11-07 (warm yellow -> deep orange).
@export var fire_muzzle_color: Color = Color(0.94, 0.52, 0.07, 1.0)
## Muzzle flame speed in px/s (flame sprays along the barrel, unlike a kill burst).
## Playtest-tuned 2026-11-07 (340 -> 200).
@export_range(80.0, 900.0, 10.0) var fire_muzzle_speed: float = 200.0
## Half-width of the muzzle flame cone in degrees. Playtest-tuned 2026-11-07 (22 -> 16).
@export_range(5.0, 60.0, 1.0) var fire_muzzle_cone: float = 16.0
## Camera shake intensity in px on fire.
@export_range(0.0, 12.0, 0.5) var fire_shake_intensity: float = 4.0
## Camera shake duration in seconds on fire.
@export_range(0.02, 0.3, 0.01) var fire_shake_duration: float = 0.08
## Camera shake frequency in Hz on fire.
@export_range(5.0, 60.0, 1.0) var fire_shake_frequency: float = 24.0
## Bullet trail ghost tint. Multiplies the bullet's own sprite texture, so a warm
## tint on a blue bullet reads grey — leave it white and tune alpha only.
@export var fire_trail_color: Color = Color(1.0, 1.0, 1.0, 0.35)
## Simultaneous ghosts in the bullet trail, per star level (FEEL-08 table):
## Lv0/Lv1 = none, Lv2 = 1, Lv3 = 2. 0 = no trail at all.
@export_range(0, 16, 1) var fire_trail_ghosts_lv0: int = 0
@export_range(0, 16, 1) var fire_trail_ghosts_lv1: int = 0
@export_range(0, 16, 1) var fire_trail_ghosts_lv2: int = 1
@export_range(0, 16, 1) var fire_trail_ghosts_lv3: int = 2
## Seconds between trail ghosts. Lower = denser; below ~0.02 they merge into a smear.
@export_range(0.01, 0.1, 0.005) var fire_trail_interval_sec: float = 0.03
## Seconds the trail keeps laying ghosts. The tail then drains from the oldest.
@export_range(0.1, 1.5, 0.05) var fire_trail_duration_sec: float = 0.5

# --- Star fire scaling (FEEL-08) ---
## Per-level values live on the knobs above (`fire_muzzle_particles_lv0..3`,
## `fire_trail_ghosts_lv0..3`). Recoil / shake / rumble stay flat across levels
## by design (2026-11-30 tuning table). Presentation only — damage and
## fire-rate multipliers live in `PickupConfig`, never here.

# --- Hit T1 (FEEL-02) ---
## Directional spark count on a solid hit.
@export_range(4, 24, 1) var hit_spark_amount: int = 10
## Directional spark speed in px/s.
@export_range(100.0, 900.0, 10.0) var hit_spark_speed: float = 420.0
## Half-width of the spark cone in degrees.
@export_range(0.0, 60.0, 1.0) var hit_spark_cone: float = 24.0
## Flash duration in seconds on the target's sprites.
## Playtest-verdict 2026-11-16 (FEEL-02 T1): 0.12 -> 0.18; the 0.12 s blink
## read too short against the 0.28 s jelly wobble.
@export_range(0.04, 0.2, 0.01) var hit_flash_duration: float = 0.18
## Camera shake intensity in px on a solid hit.
@export_range(0.0, 12.0, 0.5) var hit_shake_intensity: float = 4.0
## Camera shake duration in seconds on a solid hit.
@export_range(0.02, 0.4, 0.01) var hit_shake_duration: float = 0.1
## Camera shake frequency in Hz on a solid hit.
@export_range(5.0, 60.0, 1.0) var hit_shake_frequency: float = 20.0
## Weakpoint hit multiplies the hit shake intensity by this.
@export_range(1.0, 2.0, 0.05) var hit_weakpoint_shake_mult: float = 1.5
## Short global slow requested on a solid direct hit (0 disables; FEEL-02).
## Playtest-verdict 2026-11-07: the original 40 ms at 0.8 scale was
## imperceptible (only ~8 ms of real time removed). Verdict value 60 ms paired
## with global_slow_scale 0.3 — a deep, short punch that stays comfortable under
## sustained 0.16 s-interval fire. Upper bound kept at 200 for further tuning.
@export_range(0, 200, 1) var hit_stop_ms: int = 60
## Flash colour on a solid hit. Warm white rather than pure white so the hit
## reads as heat, not a UI blink (ADR-0022 §9).
@export var hit_flash_color: Color = Color(1.0, 0.95, 0.85, 1.0)
## Flash colour on a weakpoint hit — shifted white-hot (ADR-0022 T1+).
@export var hit_weakpoint_flash_color: Color = Color(1.0, 1.0, 1.0, 1.0)
## Weakpoint hit multiplies the spark count by this (ADR-0022: T1+ = ×1.5).
@export_range(1.0, 2.0, 0.05) var hit_weakpoint_spark_mult: float = 1.5
## Jelly-wobble squash depth applied to the target's sprite (0 disables).
## Lives on the sprite, never the physics body: scaling a CharacterBody2D
## would distort its collision.
@export_range(0.0, 0.4, 0.01) var hit_jelly_amount: float = 0.18
## Jelly-wobble lifetime in seconds.
@export_range(0.05, 0.6, 0.01) var hit_jelly_duration: float = 0.28
## Jelly-wobble oscillation frequency in Hz. 4 Hz ≈ one squash cycle in the
## 0.28 s window — a pop, not a shimmy.
@export_range(1.0, 12.0, 0.5) var hit_jelly_frequency: float = 4.0
## Jelly-wobble decay rate; higher settles faster.
@export_range(0.0, 10.0, 0.5) var hit_jelly_decay: float = 3.0

# --- SFX variance (ADR-0022 §4) ---
## Lowest playback pitch for the hit clang (±10 % default).
@export_range(0.5, 1.5, 0.01) var sfx_pitch_min: float = 0.90
## Highest playback pitch for the hit clang.
@export_range(0.5, 1.5, 0.01) var sfx_pitch_max: float = 1.10

# --- Boiling pitch spike (FEEL-SPIKE-01) ---
## Heat added per solid hit while the boiling model is active (0.16 ≈ 7 hits to boil).
@export_range(0.02, 0.5, 0.01) var sfx_heat_per_hit: float = 0.16
## Heat units cooled per second once hits stop (1.0 -> 0 in ~2.9 s at 0.35).
@export_range(0.0, 2.0, 0.01) var sfx_heat_decay_per_sec: float = 0.35
## Pitch multiplier at full heat. Playtested to 2.0: the top of the boil is
## meant to feel like a kettle screaming, not merely "higher".
@export_range(1.0, 2.0, 0.01) var sfx_pitch_ceiling: float = 2.0
## Random wobble added on top of the heat-mapped pitch (trend must stay readable).
@export_range(0.0, 0.1, 0.005) var sfx_heat_jitter: float = 0.01
## Which pitch model the game starts with: false = random jitter, true = boiling heat.
## Read once by Feel._ready; changing it at runtime needs a restart.
@export var sfx_boiling_default: bool = true
## Peak volume of the tonal "ding" layered on solid hits in boiling mode. The
## base hit sample is a pitch-sweeping thud, so the rising pitch is only audible
## through this layer. Actual volume = this × heat before the hit, so a cold
## first hit is the plain thud. Random mode never dings. 0 disables it.
@export_range(0.0, 1.0, 0.05) var sfx_ding_volume: float = 0.6

# --- Kill T2 (FEEL-03) ---
## Burst particle count at the default kill radius (scaled by radius).
@export_range(12, 60, 1) var kill_burst_amount: int = 30
## Burst colour for kills / barrel explosions.
@export var kill_burst_color: Color = Color(1.0, 0.62, 0.18, 1.0)
## Reference radius the kill burst count is tuned for (px).
@export_range(50.0, 400.0, 5.0) var kill_reference_radius: float = 170.0
## Camera shake intensity in px on a kill / explosion.
@export_range(6.0, 30.0, 0.5) var kill_shake_intensity: float = 16.0
## Camera shake duration in seconds on a kill / explosion.
@export_range(0.05, 0.8, 0.01) var kill_shake_duration: float = 0.35
## Camera shake frequency in Hz on a kill / explosion.
@export_range(5.0, 60.0, 1.0) var kill_shake_frequency: float = 20.0
## Global slow requested on a kill / explosion (0 disables).
## T2 must read heavier than T1: shared global_slow_scale means tier separation
## comes from duration, so the kill window is longer than a hit (60 ms).
@export_range(0, 200, 1) var kill_stop_ms: int = 90
## Impact-ring radius on a kill (0 disables the ring). Off by default: the
## spiked ring read as clip art on top of the burst (2026-11-27 playtest); the
## knob stays available in F1 if a later build wants it back.
@export_range(0.0, 160.0, 4.0) var kill_impact_ring_radius: float = 0.0
## Impact-ring spike count.
@export_range(6, 16, 1) var kill_impact_ring_spikes: int = 10
## Impact-ring colour (same hot family as the burst).
@export var kill_impact_ring_color: Color = Color(1.0, 0.62, 0.18, 1.0)
## Zoom punch: camera zoom factor temporarily applied on a kill (1.0 = off).
## Off by default (2026-11-27 playtest); knob retained for later experiments.
@export_range(1.0, 1.08, 0.01) var kill_zoom_factor: float = 1.0
## Zoom punch duration in seconds.
@export_range(0.05, 0.25, 0.01) var kill_zoom_duration: float = 0.12
## Music duck depth on a kill (dB, negative; 0 = off). Applied by the Arena to
## the Music bus through AudioRack, not by the Feel layer.
@export_range(-12.0, 0.0, 1.0) var kill_duck_db: float = -6.0
## Seconds the kill duck holds before the Music bus returns to its level.
@export_range(0.1, 1.5, 0.1) var kill_duck_duration: float = 0.5

# --- Parry T3 (FEEL-06 migrates the ring; FEEL-00 adds the pulse) ---
## Burst particle count on a successful Duang. Off by default: the blue dot
## burst read as a puff of smoke next to the native rings (2026-11-27 playtest).
## Knob retained; raise it in F1 to bring the burst back.
@export_range(0, 40, 1) var parry_burst_amount: int = 0
## Parry burst colour (matches the tank-blue parry flash).
@export var parry_color: Color = Color(0.36, 0.72, 1.0, 1.0)
## Camera shake intensity in px on a successful Duang.
@export_range(0.0, 30.0, 0.5) var parry_shake_intensity: float = 16.0
## Camera shake duration in seconds on a successful Duang.
@export_range(0.05, 0.8, 0.01) var parry_shake_duration: float = 0.25
## Camera shake frequency in Hz on a successful Duang.
@export_range(5.0, 60.0, 1.0) var parry_shake_frequency: float = 18.0

# --- 疾影 Blink Strike performance (LOOP-02) ---
## Fading tank copies painted along the dash (count includes the landing pose).
## Presentation only: the dash distance/timing stay in CombatLoopConfig.
@export_range(2, 8, 1) var blink_ghost_count: int = 5
## Seconds each dash ghost takes to fade out.
@export_range(0.15, 0.6, 0.01) var blink_ghost_lifetime_sec: float = 0.35
## Starting opacity of each ghost (0 = invisible).
@export_range(0.0, 1.0, 0.05) var blink_ghost_alpha: float = 0.6
## Ghost tint. Multiplies the tank sprite, so keep it bright and blue-ish.
@export var blink_ghost_color: Color = Color(0.62, 0.88, 1.0, 1.0)
## Distance from the turret pivot to the barrel tip, where the muzzle flare sits.
@export_range(20.0, 70.0, 1.0) var blink_muzzle_offset_px: float = 40.0
## Base scale of the muzzle flare (laser_muzzle_flare is 64 px at 1.0).
## Kept small: at 1.0+ the blue ring swelled over the tank and hid the shot.
@export_range(0.2, 1.0, 0.05) var blink_flare_scale: float = 0.45
## Seconds a scripted shot's visual travels from the muzzle to the target.
@export_range(0.05, 0.3, 0.01) var blink_shot_travel_sec: float = 0.12
## Seconds the muzzle flare lives on each scripted shot.
@export_range(0.05, 0.3, 0.01) var blink_shot_flare_sec: float = 0.14
## Spark count on the target when a scripted shot visually lands (no damage yet).
@export_range(0, 16, 1) var blink_shot_spark_amount: int = 5
## Charge window after the return flash: the muzzle flare swells for this long
## before the finisher blast.
@export_range(0.2, 1.0, 0.05) var blink_charge_sec: float = 0.5
## Finisher blast scale (shotOrange is 16x28 px at 1.0).
@export_range(2.0, 8.0, 0.1) var blink_finisher_scale: float = 4.5
## Finisher blast lifetime in seconds.
@export_range(0.1, 0.4, 0.01) var blink_finisher_sec: float = 0.22
## Camera shake intensity in px on the finisher blast.
@export_range(0.0, 20.0, 0.5) var blink_finisher_shake_intensity: float = 8.0
## Spark count on the target when the four damage segments settle.
@export_range(0, 24, 1) var blink_settle_spark_amount: int = 12
## Camera shake intensity in px when the settlement lands.
@export_range(0.0, 24.0, 0.5) var blink_settle_shake_intensity: float = 10.0
## Global slow requested at the settlement (0 disables).
@export_range(0, 300, 1) var blink_settle_stop_ms: int = 150

# --- Player hurt T3 (FEEL-06 screen tint lives in Arena for now) ---
## Camera shake intensity in px when the player takes damage.
@export_range(0.0, 20.0, 0.5) var hurt_shake_intensity: float = 8.0
## Camera shake duration in seconds when the player takes damage.
@export_range(0.02, 0.5, 0.01) var hurt_shake_duration: float = 0.18
## Camera shake frequency in Hz when the player takes damage.
@export_range(5.0, 60.0, 1.0) var hurt_shake_frequency: float = 22.0
## Flash colour applied to the player's sprites when hit.
@export var hurt_flash_color: Color = Color(1.0, 0.35, 0.3, 1.0)
## Player flash duration in seconds.
@export_range(0.02, 0.5, 0.01) var hurt_flash_duration: float = 0.14

# --- Wall / prop impacts T0 ---
## Spark count on a wall / prop impact.
@export_range(0, 16, 1) var impact_spark_amount: int = 6
## Spark speed in px/s on a wall / prop impact.
@export_range(100.0, 700.0, 10.0) var impact_spark_speed: float = 320.0
## Half-width of the impact spark cone in degrees.
@export_range(0.0, 60.0, 1.0) var impact_spark_cone: float = 28.0

# --- Time-scale arbitration (ADR-0014 semantics retained by Feel) ---
## Engine.time_scale during GLOBAL_SLOW (0-1). Shared by T1 hits, T2 kills and
## explosion slows — there is no per-tier scale, so tier separation on the time
## channel comes from duration. Playtest verdict 2026-11-07 (FEEL-02): 0.8 was
## too mild to read as hit-stop at any duration; 0.3 with a 60 ms window gives
## the deep, short punch. T1/T2 separation gets re-checked when FEEL-03 lands.
@export_range(0.0, 1.0, 0.05) var global_slow_scale: float = 0.3

# --- Gamepad rumble (FEEL-05) ---
## Fire rumble weak-motor magnitude (0-1).
@export_range(0.0, 1.0, 0.05) var fire_rumble_weak: float = 0.25
## Fire rumble strong-motor magnitude (0-1).
@export_range(0.0, 1.0, 0.05) var fire_rumble_strong: float = 0.15
## Fire rumble duration in seconds.
@export_range(0.0, 0.5, 0.01) var fire_rumble_duration: float = 0.08
## Hit rumble weak-motor magnitude (0-1).
@export_range(0.0, 1.0, 0.05) var hit_rumble_weak: float = 0.35
## Hit rumble strong-motor magnitude (0-1).
@export_range(0.0, 1.0, 0.05) var hit_rumble_strong: float = 0.25
## Hit rumble duration in seconds.
@export_range(0.0, 0.5, 0.01) var hit_rumble_duration: float = 0.1
## Kill rumble weak-motor magnitude (0-1).
@export_range(0.0, 1.0, 0.05) var kill_rumble_weak: float = 0.6
## Kill rumble strong-motor magnitude (0-1).
@export_range(0.0, 1.0, 0.05) var kill_rumble_strong: float = 0.45
## Kill rumble duration in seconds.
@export_range(0.0, 0.5, 0.01) var kill_rumble_duration: float = 0.18


func validate() -> Array[String]:
	var errors: Array[String] = []
	if global_slow_scale < 0.0 or global_slow_scale > 1.0:
		errors.append("global_slow_scale must be within 0..1")
	if fire_recoil_distance < 0.0:
		errors.append("fire_recoil_distance must be >= 0")
	if fire_recoil_return_sec <= 0.0:
		errors.append("fire_recoil_return_sec must be > 0")
	if fire_muzzle_particles_lv0 < 0 or fire_muzzle_particles_lv1 < 0 \
			or fire_muzzle_particles_lv2 < 0 or fire_muzzle_particles_lv3 < 0:
		errors.append("fire_muzzle_particles_lv0..3 must be >= 0")
	if fire_trail_ghosts_lv0 < 0 or fire_trail_ghosts_lv1 < 0 \
			or fire_trail_ghosts_lv2 < 0 or fire_trail_ghosts_lv3 < 0:
		errors.append("fire_trail_ghosts_lv0..3 must be >= 0")
	if fire_shake_duration < 0.0 or fire_shake_intensity < 0.0:
		errors.append("fire shake values must be >= 0")
	if hit_spark_amount < 0 or hit_spark_speed < 0.0 or hit_spark_cone < 0.0:
		errors.append("hit spark values must be >= 0")
	if hit_flash_duration < 0.0:
		errors.append("hit_flash_duration must be >= 0")
	if hit_shake_duration < 0.0 or hit_shake_intensity < 0.0:
		errors.append("hit shake values must be >= 0")
	if hit_stop_ms < 0 or kill_stop_ms < 0:
		errors.append("hit_stop_ms / kill_stop_ms must be >= 0")
	if hit_weakpoint_spark_mult < 1.0:
		errors.append("hit_weakpoint_spark_mult must be >= 1")
	if hit_jelly_amount < 0.0 or hit_jelly_duration <= 0.0:
		errors.append("hit jelly amount/duration must be >= 0 and > 0")
	if hit_jelly_frequency <= 0.0 or hit_jelly_decay < 0.0:
		errors.append("hit jelly frequency must be > 0 and decay >= 0")
	if sfx_pitch_min <= 0.0 or sfx_pitch_max < sfx_pitch_min:
		errors.append("sfx pitch range must be positive and ordered")
	if sfx_heat_per_hit < 0.0 or sfx_heat_decay_per_sec < 0.0:
		errors.append("sfx heat values must be >= 0")
	if sfx_pitch_ceiling < 1.0:
		errors.append("sfx_pitch_ceiling must be >= 1")
	if sfx_heat_jitter < 0.0:
		errors.append("sfx_heat_jitter must be >= 0")
	if kill_burst_amount < 0 or kill_reference_radius <= 0.0:
		errors.append("kill burst values invalid")
	if kill_shake_duration < 0.0 or kill_shake_intensity < 0.0:
		errors.append("kill shake values must be >= 0")
	if kill_impact_ring_radius < 0.0 or kill_impact_ring_spikes < 0:
		errors.append("kill impact ring values must be >= 0")
	if kill_zoom_factor < 1.0 or kill_zoom_duration <= 0.0:
		errors.append("kill zoom factor must be >= 1 and duration > 0")
	if kill_duck_db > 0.0 or kill_duck_duration <= 0.0:
		errors.append("kill duck db must be <= 0 and duration > 0")
	if parry_burst_amount < 0 or parry_shake_duration < 0.0:
		errors.append("parry values must be >= 0")
	if blink_ghost_count < 0 or blink_ghost_lifetime_sec <= 0.0:
		errors.append("blink ghost values must be >= 0 and lifetime > 0")
	if blink_ghost_alpha < 0.0 or blink_ghost_alpha > 1.0:
		errors.append("blink_ghost_alpha must be within 0..1")
	if blink_muzzle_offset_px < 0.0 or blink_shot_travel_sec <= 0.0 \
			or blink_shot_flare_sec < 0.0 or blink_shot_spark_amount < 0:
		errors.append("blink shot values invalid")
	if blink_flare_scale < 0.0:
		errors.append("blink_flare_scale must be >= 0")
	if blink_charge_sec < 0.0 or blink_finisher_sec <= 0.0 \
			or blink_finisher_scale < 1.0:
		errors.append("blink finisher values invalid")
	if blink_finisher_shake_intensity < 0.0 \
			or blink_settle_shake_intensity < 0.0 or blink_settle_stop_ms < 0:
		errors.append("blink shake/stop values must be >= 0")
	if blink_settle_spark_amount < 0:
		errors.append("blink_settle_spark_amount must be >= 0")
	if hurt_shake_duration < 0.0 or hurt_flash_duration < 0.0:
		errors.append("hurt values must be >= 0")
	if impact_spark_amount < 0 or impact_spark_speed < 0.0:
		errors.append("impact spark values must be >= 0")
	for v: float in [fire_rumble_weak, fire_rumble_strong, hit_rumble_weak,
			hit_rumble_strong, kill_rumble_weak, kill_rumble_strong]:
		if v < 0.0 or v > 1.0:
			errors.append("rumble magnitudes must be within 0..1")
			break
	return errors
