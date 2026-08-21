# Review Log — Enemies System (#11)

## Review — 2026-08-21 — Verdict: NEEDS REVISION → REVISED (same session)

Scope signal: M (doc revision); follow-up backlog L (AI robustness + RedTurret test debt)
Specialists: game-designer, systems-designer, ai-programmer, qa-lead, godot-gdscript-specialist, gameplay-programmer (6); creative-director synthesis
Blocking items: 6 (all documentation) | Recommended: ~9 | Prior verdict: N/A (first review of reverse-documented doc)

Document is reverse-documented from a shipped, playtest-verified vertical slice.
Creative-director ruling: review judged the doc *as an implementation record*,
not as forward design; balance/direction findings (kiting, enemy bullet speed,
drift states) were filed as MVP design decisions, not doc blockers.

### Key Findings → Resolution

| # | Finding | Source | Resolution |
|---|---|---|---|
| 1 | LOS doc falsely said barrels block sight; ExplosiveComponent is a Node2D with no collision body | gdscript (主审核验 confirmed) | §4 corrected to "wall/enemies block; barrels do not participate in LOS"; added known-limitation note |
| 2 | Bomber "impact = point-blank center damage" contradicted `fuse_warn_sec=0.22s` delayed detonation | gameplay-programmer | §3.4 + bomber-enemy.md record true trigger→fuse→damage timing, ~101px escape window at 460px/s; AC updated |
| 3 | Two knockback models not declared across docs (enemy instantaneous `force*0.02` vs player sustained `force/mass`) | gameplay-programmer, systems-designer | §4 cross-system decision-of-record added; tank-system §3.4 cross-ref |
| 4 | ~10 untestable ACs ("肉眼可区分", "切换正确", "不崩溃") | qa-lead | §8 rewritten as typed Logic/Integration/CI criteria with concrete thresholds |
| 5 | AI limits undocumented (Bomber no pathfinding, enemy-tank wallhack during lost-sight, enemies block each other's LOS, turret fires through walls) | ai-programmer | §5 Edge Cases records all four as known limitations |
| 6 | 18Hz contact pulse near photosensitivity range | systems-designer | §4 note + recommend cap ~13Hz MVP |
| — | Spawn spec missing; no EnemyBase class; 0x4 magic collision mask | ai-programmer | Added to Follow-up |
| — | RedTurret has no unit test (1/3 of enemy types) | qa-lead | **RESOLVED** 2026-08-21 (commit e36007b): 9 cases added in `tests/unit/enemies/red_turret_test.gd` (contract + config validation + timer fire / no-target / dead guards); enemies dir 25/25 green, full suite 173/173 |
| — | `floor_stop_on_slope` "doesn't exist in 4.6" claim | gdscript | **Rejected as false positive** — verified present via Godot 4.6.3 console; kept as-is |

### Deferred to MVP (design decisions, not doc defects)

- Anti-kiting: player 460 speed outclasses all enemies + 1520px main-gun range vs 600 detection (creative-director recommends enemy anti-kite tools over raw speed buff).
- Unify knockback model; allow enemy bullets to detonate barrels.
- ~~AI robustness fixes (LOS flicker resetting lost-sight timer, PATROL concave-corner oscillation, Bomber U-wall stuck).~~ **RESOLVED** 2026-08-21: LOS enemy-penetration + debounce (`7f66d16`), Bomber wall-slide (`84dafb6`), patrol tangent-slide + stuck escape (`4965c7c`); +15 tests, full suite 188/188 green, playtest手感 confirmed.
