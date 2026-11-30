# ADR-0022: Impact Juice Stack — Tiered, Multi-Channel Hit Feedback

## Status

**Proposed** (2026-11-05 — Sprint-01. Depends on ADR-0021: `Feel` remains the
only game code that calls Juicee. This ADR changes *what* `Feel` fires per
intent, not *who* fires it.)

> **Implementation note — 2026-11-30 (FEEL-03 pass):** T2 shipped with
> `kill_impact_ring_radius = 0` and `kill_zoom_factor = 1.0`, i.e. impact ring
> and zoom punch **default-off**. Both were removed during the 2026-11-27
> playtest: the ring overlays the same-orange burst and muddies readability,
> and zoom punch costs target tracking. Fields remain in `FeelConfig` and can be
> re-enabled from the F1 panel. Every other part of this ADR stands; T2 in
> practice lights five channels (particle / camera / time / audio / haptic).
> Evidence: `production/qa/evidence/feel-03-t2.md`.

## Date

2026-11-05

## Last Verified

2026-11-30 (T2 implementation note added after FEEL-03 playtest pass)

## Decision Makers

creative-director (feel direction), technical-director (approval),
godot-specialist (engine compatibility), gameplay-programmer (implementation),
audio-director (sound layering), producer (sprint scope)

## Summary

Hit feedback is promoted from "a few effects per call site" to a **nine-channel,
four-tier impact stack**: every meaningful event fires time, target, particle,
camera, light, audio and haptic channels on the same frame, scaled by an
importance tier (graze / hit / kill / event). `Feel` resolves one intent into a
full *kit* from `FeelConfig`, applies bounded variance, throttles repeats, and
gates every channel behind an accessibility switch. Two missing channels are
added in Sprint-01: bullet trails (readability of "fast") and kill shock-rings
plus zoom punch. Damage numbers and combo text are designed here but land after
Sprint-01.

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6.3-stable |
| **Domain** | Rendering / Core / Audio / Input |
| **Knowledge Risk** | MEDIUM — Godot 4.6 reworked glow (see `docs/engine-reference/godot/VERSION.md`); bloom/glow requires verification before enablement |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`; Juicee 2.0.0 source (`addons/juicee/core/juicee.gd` and `effects/`) |
| **Post-Cutoff APIs Used** | `WorldEnvironment` glow rework (4.6) if bloom is enabled; `Camera2D.offset` / `CanvasItem.modulate` / `Engine.time_scale` are stable 4.x |
| **Verification Required** | (1) CanvasItem glow behaviour in Forward+ 2D on 4.6.3; (2) shake and particles keep animating while `Engine.time_scale = 0`; (3) audio keeps playing during a full freeze; (4) no per-frame allocation in the impact path |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0021 (Juicee sole feel layer, `Feel` adapter), ADR-0014 (tier arbitration semantics retained by `Feel`) |
| **Enables** | FEEL-01/02/03/05/06/07, M3 enemy variety feedback, M5 accessibility settings, SCORE-01 |
| **Blocks** | FEEL-02 and FEEL-03 cannot be finished to acceptance until the tier table below is implemented |
| **Ordering Note** | `FeelConfig` gains its tier blocks before FEEL-02; trails (FEEL-07) ride the bullet spawn path and are independent of the tier work |

## Context

### Problem statement

The vertical slice's hit feedback reads *flat*. Effects exist — sparks, flashes,
bursts, shake, slow-motion — but they are applied per call site, with no
relationship to each other and no differentiation by event importance. The
player-reported result after FEEL-00 was: **"打到坦克的效果我觉得一般般"**
(hitting a tank feels merely OK), while kill feedback was already acceptable.

Inspecting the channel coverage for a routine hit shows why:

| Channel | State after FEEL-00 |
|---|---|
| Time (hit-stop) | **absent** — the strongest single "weight" cue is silent on hits |
| Target flash | present, but hardcoded pure white, no tint, no deformation |
| Particle | present (10 sparks), no trail, no ring |
| Camera | present (shake 4), no directional or zoom |
| Audio | present (clang), identical every time, no pitch variance |
| Haptic | present, undifferentiated |
| Light / colour | absent |
| Numbers / score | absent |

A hit therefore fires **5 of 9 channels**, and the missing one (time) is the
one that most reliably translates "I hit something solid".

### Current state

- `Feel` (`src/core/feel.gd`) maps `fire / hit / kill / parry / player_hurt /
  impact` to 2–4 Juicee calls each, reading single flat values from `FeelConfig`.
- ADR-0014 tier arbitration lives in `Feel.slow()` / `Feel.freeze()`.
- `DamageableComponent2D` already emits gameplay knockback (damage-derived
  impulse, `DamageConfig.knockback_per_damage = 20`, 100 ms) — so *target
  displacement* exists physically, it just has no visual partner.
- Bullets have no trail effect.
- Audio is six long-lived `AudioStreamPlayer`s in `arena.gd`, each playing one
  fixed stream at fixed pitch.

### Constraints

- **ADR-0021**: `Feel` is the only game code allowed to call Juicee; no second
  writer for `Engine.time_scale` or `Camera2D.offset`.
- **Sprint-01 scope**: no damage / fire-rate / enemy / level-layout / wave /
  drop-rate changes. Effects only.
- **Readability budget**: the arena already has a "can't find the enemies"
  problem (backlog `READ-01`). Effects must not obscure the play field.
- **Accessibility**: shake and flash are motion-sickness and photosensitivity
  hazards; every new channel needs an off switch from day one (FEEL-06).
- **Performance**: 60 FPS / 16.6 ms budget. The impact path runs on every
  bullet hit; it must not allocate per hit.
- **Determinism**: tests must not depend on random variance.

### Requirements

- Every gameplay-meaningful impact fires at least 5 channels on the same frame.
- Feedback strength is separated by tier; a graze and a kill must not look alike.
- Repeated identical impacts must vary enough to stay legible.
- The same event under `reduced_motion` / `no_flash` / `no_screenshake` degrades
  gracefully rather than disappearing.
- All values are tunable at runtime through `FeelConfig` (FEEL-04).
- The stack is unit-testable through `Feel._set_sink()` without real Juicee
  timers.

## Decision

### 1. Nine channels

Every channel has a Juicee primitive, a `FeelConfig` block, and an accessibility
gate. `Feel` is the only caller.

| # | Channel | Juicee primitive(s) | Purpose |
|---|---|---|---|
| 1 | **Time** | `hit_stop`, `slow_mo`, `freeze_frame` | Weight; the "this mattered" beat |
| 2 | **Target** | `flash`, `jelly_wobble`, `squash_land`, `punch_position` | Confirms *which* thing was hit |
| 3 | **Displacement** | gameplay knockback (existing) + `knockback`/`punch_position` visual echo | Momentum transfer |
| 4 | **Particle** | `hit_spark`, `burst`, `sparkle`, `impact_ring`, `shockwave`, `trail`, `afterimage` | Direction and scale of the impact |
| 5 | **Camera** | `shake_camera`, `directional_shake`, `zoom_camera` | Screen-level emphasis |
| 6 | **Light / colour** | `glow_pulse`, `bloom` (deferred), `chromatic`, `screen_tint`, `vignette` | Energy and valence |
| 7 | **Audio** | `play_sound`, existing SFX players + pitch variance, `music_duck` | Layer and confirm |
| 8 | **Haptic** | `rumble` | Contact sense on the primary input device |
| 9 | **Information** | `damage_number`, `floating_text`, `count_to` | Score / combo legibility (SCORE-01) |

Channels 1–8 land in Sprint-01. Channel 9 is designed here but deferred to
SCORE-01 so the sprint does not grow a second design surface.

### 2. Four tiers

Tier is a property of the *event*, decided by the caller, not by effect size.

| Tier | Event | Time | Target | Particle | Camera | Audio | Haptic |
|---|---|---|---|---|---|---|---|
| **T0 GRAZE** | bullet hits wall / steel / prop | none | none | 6 sparks, cone 28° | none | light clang (pitch ±10%) | none |
| **T1 HIT** | solid hit on an enemy (non-lethal) | **40 ms** `GLOBAL_SLOW` | tinted flash + jelly wobble | 10 directional sparks | shake 4 / 0.10 s | clang, pitch ±10% | weak 0.35 |
| **T2 KILL** | enemy death, barrel, player death | **60–80 ms** `GLOBAL_SLOW` | flash then despawn | 30 burst + **impact ring** + debris | shake 16 / 0.35 s + **zoom punch 1.03×** | boom + duck −6 dB | strong 0.6 |
| **T3 EVENT** | Duang success, player hurt, airstrike | `freeze_frame` / `FULL_FREEZE` | player flash red / gold ring | burst, gold ring | directional shake | dedicated SFX | strong 0.8 |

**Escalation**, not new tiers:
- **Weakpoint** promotes T1 to T1+ (shake × `hit_weakpoint_shake_mult`, spark
  count ×1.5, flash colour shifted toward white-hot). It never promotes to T2.
- **Laser beam** is exempt from channel 1 (time) and channel 5 (camera) — the
  beam already reads as continuous and a per-tick freeze would stutter the
  weapon. It keeps its own beam visual and audio.
- **Same-frame multi-kill** merges: one T2 kit per `action_id`/batch, routed
  through the existing `Feel.slow()` tier arbitration.

### 3. One kit per intent

`Feel`'s public API is unchanged in shape; each method now fires its whole tier
kit from `FeelConfig` blocks rather than a handful of scattered values.

```gdscript
# feel.gd — API shape after ADR-0022 (autoload; no class_name)
enum Tier { GLOBAL_SLOW = 2, FULL_FREEZE = 3 }   # time-scale arbitration (ADR-0014)
enum Impact { GRAZE = 0, HIT = 1, KILL = 2, EVENT = 3 }  # feedback tier

func fire(tank: Node2D, aim_dir: Vector2, muzzle: Vector2) -> void
func hit(target: Node2D, normal: Vector2, is_weakpoint: bool,
        is_laser: bool) -> void            # fires the T1 kit
func kill(pos: Vector2, radius: float) -> void   # fires the T2 kit
func parry(pos: Vector2) -> void                 # T3
func player_hurt(tank: Node2D = null) -> void    # T3
func impact(pos: Vector2, normal: Vector2) -> void  # T0
```

`Impact` is documented for readability and for future `impact(tier, ...)` style
callers; Sprint-01 keeps explicit named methods because they are already tested
and because each tier needs different arguments (target node vs world position).

### 4. Bounded variance

Identical repeats become invisible to the brain within a few frames. Every kit
applies bounded, seeded variance:

| Parameter | Variance |
|---|---|
| Shake intensity | ±15 % |
| Spark / burst amount | ±20 % (integer, minimum 1) |
| Spark cone direction | ±8° |
| SFX pitch | 0.90–1.10 |
| Kill burst rotation | full 360° |

`Feel` owns one `RandomNumberGenerator`. Tests inject a fixed seed through
`_set_rng_seed(seed)`, so assertions stay deterministic.

### 5. Throttle and budget

Juice turns to mush when everything fires at once. Three budgets:

| Budget | Rule |
|---|---|
| Time budget | One active tier window (ADR-0014 arbitration, already implemented). A T2 kill during a T3 Duang freeze is ignored. |
| Camera budget | Minimum `shake_cooldown_ms` (default 90 ms) between shake starts; the strongest request in the window wins. |
| Readability budget | Particle effects must not cover the aim line: muzzle burst ≤ 24 particles, kill burst ≤ 60. No full-screen opaque flash; `screen_tint` alpha ≤ 0.25. |
| Info budget | (SCORE-01) damage numbers merge per target within 120 ms. |

### 6. Juicee presets are forbidden

`Juicee.preset_hit_crit`, `preset_explosion`, `preset_combo`, etc. build a
`JuiceeSequence` that **contains its own `hit_stop`**. Calling them would create
a second `Engine.time_scale` writer and bypass the ADR-0014 arbitration. `Feel`
must compose primitives explicitly and call `Juicee.hit_stop` only through
`Feel.slow()` / `Feel.freeze()`.

This is enforceable by grep: no `Juicee.preset_` call may exist in `src/`.

### 7. Accessibility is per channel, not per event

`Feel` consults `Juicee.accessibility` before each channel:

| Flag | Channels suppressed | Degradation |
|---|---|---|
| `reduced_motion` | camera shake, zoom punch, directional shake | replaced by a static 1-frame glow pulse on the target |
| `no_flash` | target flash, bloom, chromatic, screen tint | replaced by a 1.06× scale punch |
| `no_screenshake` | all camera position effects | time + particle channels still fire |

The three flags are wired to real settings in FEEL-06 / M5. Until then they are
honoured if set programmatically, and unit-tested through the sink.

### 8. Sprint-01 scope

Landing order (one channel bundle at a time, play-tested between each):

| Item | New channels | Notes |
|---|---|---|
| FEEL-04 | — | Makes every knob live-tunable first; nothing else is worth tuning without it |
| FEEL-01 | fire kit | Recoil + muzzle burst + small shake + rumble |
| FEEL-07 | **bullet trail** | `Juicee.trail(bullet, duration, max_ghosts)`; makes "fast" readable |
| FEEL-02 | **full T1 kit** | Adds hit-stop 40 ms, tinted flash, jelly wobble, pitch variance |
| FEEL-03 | **full T2 kit** | Adds impact ring, zoom punch, music duck, larger burst |
| FEEL-05 | haptic tiers | Differentiate fire / hit / kill magnitudes |

**Deferred (designed, not built):** bloom (needs 4.6 glow verification and a
render-budget check), damage numbers / combo text / score (SCORE-01), parry ring
migration (FEEL-06).

### 9. Data-driven config

`FeelConfig` grows per-tier blocks. Naming is `{tier}_{channel}_{property}`, so
the config reads as the tier table above.

```gdscript
# T1 HIT
@export var hit_stop_ms: int = 40
@export var hit_flash_color: Color = Color(1.0, 0.95, 0.85)  # warm white, not pure
@export var hit_flash_duration: float = 0.10
@export var hit_jelly_amount: float = 0.18
@export var hit_jelly_duration: float = 0.28
@export var hit_spark_amount: int = 10
@export var hit_shake_intensity: float = 4.0

# T2 KILL
@export var kill_stop_ms: int = 70
@export var kill_ring_color: Color = Color(1.0, 0.85, 0.35)
@export var kill_ring_spikes: int = 10
@export var kill_ring_radius: float = 56.0
@export var kill_zoom_boost: float = 1.03
@export var kill_zoom_duration: float = 0.12
@export var kill_duck_db: float = -6.0

# Variance / throttle
@export var shake_variance: float = 0.15
@export var amount_variance: float = 0.20
@export var shake_cooldown_ms: int = 90
@export var sfx_pitch_min: float = 0.90
@export var sfx_pitch_max: float = 1.10
```

Every field carries a `validate()` range check, and every channel has an `_enabled`
boolean so a full channel can be switched off during tuning without zeroing
individual values.

## Alternatives Considered

### A. Keep adding effects one at a time (status quo)

Rejected. It is what produced the current flat result: each call site adds the
one effect that seems missing, with no shared notion of tier or channel
coverage. Effects accumulate without differentiation, and the strongest cue
(time) stays absent on the most frequent event (a hit).

### B. Crank existing intensities instead

Rejected. Raising shake from 4 to 20 and flash from 0.12 s to 0.4 s makes hits
louder, not heavier; it also violates the readability budget and increases
motion-sickness risk. Weight comes from *timing* (hit-stop), not amplitude.

### C. Use Juicee's built-in presets

Rejected. `preset_hit_crit` / `preset_explosion` / `preset_combo` embed their own
`hit_stop`, bypassing ADR-0014's arbitration and creating a second
`Engine.time_scale` writer. They are also not data-driven.

### D. Ship damage numbers and combo text in Sprint-01

Deferred, not rejected. Number popups change the visual language of the game
and need their own tuning pass against readability (they compete with the
already-cluttered battlefield). SCORE-01 after Sprint-01.

### E. Skip hit-stop for sustained fire

Rejected as a blanket rule. The risk is real (repeated 40 ms freezes can feel
like stutter), so the mitigation is a tunable `hit_stop_ms` starting at 30–40 ms
with a 0 disable path, not omission.

## Consequences

### Positive

- A hit now fires 8 channels; the "weight" cue exists on the most frequent event.
- Feedback scales with importance, so kills still stand out after the buff.
- Variance keeps repeated fire from becoming wallpaper.
- Accessibility and readability have explicit budgets rather than good intentions.
- All tuning is live-editable and unit-tested through one seam.

### Negative

- More effects per event; the per-hit cost roughly doubles (still far inside the
  16.6 ms budget, but must be measured).
- More `FeelConfig` fields (≈35 → ≈55); FEEL-04 needs a usable panel or the
  config becomes a spreadsheet.
- Jelly/squash on 2D sprite tanks may look wrong on first try; expect one visual
  iteration.
- Adding hit-stop to routine fire increases the risk of a "stuttery" feel during
  rapid fire; mitigated by the tunable duration and the 10-minute stop test.

### Neutral

- `Feel`'s public method names do not change; only their internal kits grow.
- ADR-0021's "one adapter, one writer" invariants are unchanged and remain
  structurally checkable by grep.

## Risks and Mitigations

| Risk | Probability | Impact | Mitigation |
|---|---|---|---|
| Hit-stop on every hit makes sustained fire choppy | Medium | High | Start 30–40 ms; expose `hit_stop_ms`; disable path at 0; judge in the 10-min stop test |
| Effects obscure the battlefield (already a stated problem) | Medium | High | Readability budget in the throttle table; particle caps; no full-screen opaque flash; review together with `READ-01` |
| Motion sickness / photosensitivity | Medium | High | Per-channel accessibility flags from day one (FEEL-06); ≤0.25 alpha tints; reduced-motion fallbacks |
| Bloom breaks or looks wrong on 4.6's glow rework | Medium | Medium | Bloom explicitly deferred; requires a 4.6.3 visual spike before enablement |
| Per-hit allocation causes frame spikes under many enemies | Low | High | Reuse the existing `_sprite_buf` and anchor node; measure with 20+ simultaneous hits |
| Test suite becomes timing-dependent | Medium | Medium | All kits assert through `_set_sink()`; RNG seed injected via `_set_rng_seed()` |
| Presets creep back in and bypass arbitration | Low | High | Grep gate: no `Juicee.preset_` in `src/` |

## Implementation Plan

1. **FEEL-04** — extend `FeelConfig` with the per-tier blocks, `_enabled`
   switches, variance and throttle fields; add the live-tuning path.
2. **FEEL-01** — fire kit (recoil + muzzle burst + shake + rumble), already
   wired in `Feel.fire`; verify intensity.
3. **FEEL-07** — bullet trail: `Juicee.trail(bullet, duration, max_ghosts,
   color)` at spawn; knobs `bullet_trail_*`. Verify it reads as speed and does
   not obscure the aim line.
4. **FEEL-02** — full T1: add `Feel.slow(config.hit_stop_ms)`, tinted flash,
   jelly wobble, ±10 % pitch, weakpoint escalation. Laser exempt.
5. **FEEL-03** — full T2: impact ring, zoom punch, music duck, larger burst,
   merged per `action_id`.
6. **FEEL-05** — haptic tiers.
7. **FEEL-06 (partial)** — honour `reduced_motion` / `no_flash` /
   `no_screenshake` in `Feel`; full settings UI stays in M5.

Each step is play-tested before the next starts (Sprint-01's anti-mush rule).

## Validation Criteria

- [ ] A routine hit fires time + target + particle + camera + audio + haptic on
      the same frame (asserted via `Feel._set_sink()`).
- [ ] T0 / T1 / T2 / T3 produce visibly different feedback; a blind A/B between
      a graze and a kill is unambiguous.
- [ ] Repeated hits show variance: two consecutive hits differ in shake
      intensity, spark count, or pitch.
- [ ] `hit_stop_ms = 0` fully disables the time channel.
- [ ] Laser hits never request the time or camera channel.
- [ ] `reduced_motion` removes camera motion but keeps time + particle cues.
- [ ] Same-frame multi-kill produces exactly one T2 kit.
- [ ] No `Juicee.preset_` call exists in `src/`.
- [ ] No per-hit allocation: 20 simultaneous hits stay within frame budget.
- [ ] Full GUT suite green; new tests cover tier kits, variance determinism with
      an injected seed, and accessibility degradation.

## GDD Requirements Addressed

| GDD Document | System | Requirement | How This ADR Satisfies It |
|---|---|---|---|
| `design/gdd/game-concept.md` | Core fantasy / MDA | Sensation is priority 1: 爆炸、震屏、金属反冲、碎片、炮火、击退、音效反馈 | All seven named cues are mapped to explicit channels and fire together per tier |
| `design/gdd/game-concept.md` | Core mechanics | #4 连锁爆炸与战场反馈: 爆炸物、击退、碎片、焦痕和二次爆炸形成即时奖励 | T2 kit adds ring + zoom + duck; existing gameplay knockback gains a visual partner |
| `design/gdd/explosions.md` | Explosions (#5) | Global 0.8×/60 ms slow, laser exempt | `Feel.slow(GLOBAL_SLOW)` with tier arbitration retained |
| `design/gdd/armor-counter-duang.md` | Duang (#4) | FORCE_FULL_STOP 85 ms | T3 event tier; `Feel.freeze(FULL_FREEZE)` |
| `design/gdd/damage-resolution.md` | Damage Resolution (#12) | CR-3 step 9 hit-stop | T1/T2 request time through `Feel`, which arbitrates |
| `design/gdd/powerups.md` | Powerups (#6/#14) | Shell blast hit-stop via EXPLOSION path | Unchanged; routed through the same T2 kit |

## Related

- ADR-0021 — Juicee sole feel layer; `Feel` remains the only caller
- ADR-0014 — superseded tier semantics, retained inside `Feel`
- `production/sprints/sprint-01.md` — execution plan updated by this ADR
- `production/backlog.md` — FEEL-07 (trail), SCORE-01 (numbers/combo), READ-01 (readability)
