# Vertical Slice Prototype

**Status**: in-progress
**Date**: 2026-08-07
**Throwaway** — lives in `prototypes/`, must NOT be imported by production code.

## Hypothesis

The Duang-parry → explosion-chain → resource → charged-shot loop, already
validated as individually fun in `feel-loop-concept/` (PROCEED 2026-08-04),
holds together as a **scripted ~30-second combat encounter** that reads as the
game we want to make — not a sandbox. Concretely:

1. Within 30 seconds a player experiences parry pressure, an unparriable
   threat (purple heavies), a chainable climax, and a reward payoff (laser).
2. Real `Engine.time_scale` hit-stop sells the moments without ever freezing
   the game permanently.
3. The win/lose structure gives the loop a clear beginning, middle, and end.

This also **validates ADR-0014's blocking 4.6.3 spike by running it**:
- Does `Time.get_ticks_msec()` wall-clock correctly clear a `time_scale = 0.0`
  freeze from `_process`?
- Does the synthesized Duang beep stay audible during the 85 ms full-freeze,
  or does `time_scale = 0` also choke the audio?

## How to run

Open this folder as a Godot 4.6 project and run, or from the console:

```bash
"<godot-console.exe>" --path prototypes/vertical-slice
```

**Controls**
- `WASD` — move (direct 4/8-direction, body auto-faces travel)
- Mouse — aim turret
- `LMB` — main cannon (spends ammo, which regenerates)
- `SPACE` — Duang parry (reflects orange shells; purple heavy shells pass through)
- `RMB` — charged laser (when charge is full)
- `R` — reset (works even during a full-freeze hit-stop)

## Encounter structure

- `0–3s` INTRO — warm-up against 6 red turrets.
- `6s` WAVE2 — 2 purple heavy turrets (unparriable shells; must dodge).
- `14s` CLIMAX — 2 more reds, a pink elite (parriable 3-shot spread, bulky),
  and a tight 3-barrel cluster to chain.
- Clear all spawned enemies → **CLEARED** with clear time. Die → **DEAD**.
- Target: clear under 30s.

## Tuning carried over from feel-loop-concept

Movement 460/1500/1200; parry window 0.22s, cooldown 0.45s, radius 78px;
full-freeze 85ms; reflected bullets ×1.9 speed / ×2.5 damage; laser 26px wide,
0.22s linger, 90 dmg, 170px endpoint blast; SoR3-style free-parry stock
(recharge 5s) or 30 energy, success grants +70 energy + full ammo.

## Deliberately NOT in scope

No CombatEventBus, frame-priority ladder, raw-geometry `take_damage`, 4-tuple
dedup, PhotosafetyBudget, components, or GUT. Those belong to the ADR-0013/0014
production rewrite into `src/` AFTER the feel here is confirmed.

## Iteration log

- **2026-08-07 (build 1):** 30–38s clear time, enemy distribution and core feel
  accepted. Two issues:
  1. **Duang audio** — the 880Hz sine beep was audible but thin. First attempt was
     a metallic bell clang; user redirected to **Doom (2016)-style heavy impact**.
     Rewrote as a chest-thumping sub-low body (pitch drops 130→55Hz, 48Hz sub),
     low thud harmonics, an 8ms saturated grit transient, and tanh soft-clip for
     weight. The 85ms full-freeze itself was judged "just right" and untouched.
  2. **Barrel chains felt weak** — old code blew up every barrel in an explosion
     radius on essentially the same frame, so there was no readable chain.
     Redesigned Gangplank-style: barrels now have an **armed → fusing → boom**
     state. A player shot ignites a 0.22s visible fuse (shrinking ring); a blast
     ignites nearby barrels with a distance-scaled ~0.13s hop delay, so the
     explosion **walks visibly along a line** of barrels. Faint gold lines
     pre-draw the chain network so players can plan. Climax now has a 5-barrel
     line leading straight into the pink elite. Only the root barrel and the
     laser endpoint trigger 0.8× slow-mo (chain ripples don't, so the fuse line
     moves briskly instead of stuttering).

## Findings

- **2026-08-07 (build 2):** Gangplank-style barrel chain **feels right** — user
  confirmed "油桶的爆炸味道对了". The validated recipe: barrels are armed→fusing→boom
  (visible shrinking ring); a blast ignites neighbors with a distance-scaled hop
  delay so the explosion walks along a line rather than blowing a cluster in one
  frame; faint gold pre-lines show the chain network; only the root barrel and
  laser endpoint trigger 0.8× slow-mo so ripples stay brisk. This is the model to
  carry into production (it also naturally maps to ADR-0013's per-chain `visited`
  and ordered detonation).
- **2026-08-07 (build 3):** Replaced synthesized Duang with imported ULTRAKILL
  parry MP3 (`assets/audio/duang_parry.mp3`) and added sci-fi laser MP3
  (`assets/audio/laser_biu.mp3`) on charged-shot release. The ULTRAKILL clip has
  ~2/3 silent tail; rather than trim the file (no ffmpeg on this machine), both
  SFX use a dedicated reused `AudioStreamPlayer` — `play()` restarts from the top,
  so rapid parries/shots don't stack and the silent tail is cut by the next play.
  The 85ms full-freeze is judged "just right" and untouched.
