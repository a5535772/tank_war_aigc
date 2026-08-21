# Review Log — Primary Weapon (#2)

## Review — 2026-08-21 — Verdict: NEEDS REVISION → REVISED (same session)

Scope signal: M (doc revision)
Specialists: game-designer, systems-designer, qa-lead, godot-gdscript-specialist, gameplay-programmer (of 6); creative-director synthesis
Blocking items: 5 (documentation) | Recommended: ~5 | Prior verdict: N/A (first review of reverse-documented doc)

Document is reverse-documented from a shipped, playtest-verified vertical slice.
Creative-director ruling: the "burst-then-reload" rhythm is recorded behavior;
whether that rhythm is the *desired* fantasy is an MVP design question, not a doc
error. The one genuine contradiction (fantasy prose vs. formula section) was fixed.

### Key Findings → Resolution

| # | Finding | Source | Resolution |
|---|---|---|---|
| 1 | §2 Player Fantasy said "steady bullet rain" while §4 admitted "burst-then-wait" pulsing | game-designer | §2 rewritten to "six-round burst + reposition-to-regen pulse rhythm", consistent with formulas |
| 2 | Seam under-specified: only player-faction bullets detonate barrels (`arena.gd` skips `instigator_player_id<0`) | gameplay-programmer | §3.3 states player-faction-only; enemy-bullet detonation deferred to Follow-up; AC11 added |
| 3 | 950px/s Area2D manual integration, signal-based collision, no CCD — tunneling risk undocumented | gdscript | §5 edge case added (~15.8px/frame; current 22px-radius targets safe); CCD in Follow-up |
| 4 | `ammo_regen_per_sec=0` → `1/0=inf` silent jam; negative → fire-rate blowup | systems-designer | §5 documents it; noted `MainGunConfig.validate()` already enforces `>0` (verified in main_gun_config.gd) |
| 5 | Bullets pass through explosion fireballs (explosion doesn't clear projectiles) | gameplay-programmer | §5 known-seam note + Follow-up |
| 6 | Untestable ACs ("约4.3s回满", "高速移动漂移", "火花/弹孔") | qa-lead | §8 rewritten to typed Logic/Visual criteria with exact derived values (6/1.4≈4.286s; tangential 460×0.3≈138px/s) |

### Deferred to MVP (design decisions, not doc defects)

- Sustained-fire vs. burst pacing: 6-round mag / 1.4 per sec gives 18% duty cycle (0.96s firing / 4.29s regen). game-designer flagged this encourages kiting against Pillar 3; filed as MVP balance topic (options: larger mag/regen, hit/kill ammo refund, enemy pressure).
- Allow enemy bullets to detonate barrels; explosion clears bullets passing through.
- CCD / shape-cast for smaller faster projectiles; bullet-vs-bullet cancellation.
