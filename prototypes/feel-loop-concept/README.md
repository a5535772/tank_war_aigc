# Feel-Loop Concept Prototype

> **PROTOTYPE — NOT FOR PRODUCTION.** Throwaway code. Will not be migrated into `src/`.

## Question being tested

Does the unique-hook loop actually feel good?

> If the player, under enemy fire, presses Duang on a precise timing window to
> **parry a shell → screen-shake/hit-stop/knockback/explosion → instantly refill
> main-cannon ammo AND fully charge the charged weapon → fire a chained
> explosion**, they feel the power fantasy of *aggressive parry*.
>
> **Success signal (self-play, 2 minutes):** you voluntarily RAM INTO enemy
> shells to parry (instead of dodging), and you chain this loop 5+ times without
> being told to.

Also answers two open questions from `game-concept.md`:
- **What does Duang refresh?** Currently BOTH full ammo + full charge. Test which payoff feels better.
- **Drift vs pivot turning?** Currently "drift / heavy sports car" model. Decide if it has the right weight.

## How to run

Open this folder as a Godot 4.6 project and run `main.tscn`, or:

```bash
"D:/work/godot/Godot_v4.6.3-stable_win64/Godot_v4.6.3-stable_win64_console.exe" \
  --path prototypes/feel-loop-concept res://main.tscn
```

## Controls

| Input | Action |
|---|---|
| W / S | throttle forward / reverse |
| A / D | turn left / right (speed-dependent, drift model) |
| Mouse | aim turret |
| Left mouse | main cannon (6 shots, regens) |
| Right mouse | charged shot (only when charge = 100%) |
| Space | **Duang parry** (0.22s window, reflects enemy shells, refills ammo+charge) |
| R | reset arena |

## What's in it

- 1 player tank, 8 enemy turrets (fire parryable shells), 9 explosive barrels (chain)
- On a successful parry: shell reflects back boosted, full ammo, full charge,
  i-frames, knockback ring, hit-stop, gold flash, debris
- Charged shot explodes on impact (chain into barrels)
- Minimal debug HUD: HP/ammo/charge, parry count, average parry timing

## Status

- 2026-08-04: Initial build. Parses + runs headless 90 frames without error.
  Awaiting first human feel test.

## Findings

**Verdict: PROCEED (2026-08-04).** Full report: [REPORT.md](REPORT.md).

- Duang parry → full charge → piercing laser loop confirmed fun (player voluntarily rammed shells to parry).
- Best moment = the parry hit-flash + 0.085s hit-stop; laser is the "reward payoff" and must not outshine it.
- WS-throttle/AD-turn rejected in favor of direct WASD 4-direction movement.
- Reflected bullets must home to the nearest enemy (radial scatter felt like billiards).
- Parry needs an unparriable counter-threat (purple heavy shells) or it becomes a universal solve.
- Caveat: single internal playtester; get 1–2 fresh players before the vertical slice.
