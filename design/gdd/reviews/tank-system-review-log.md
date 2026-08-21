# Review Log — Tank Entity (#1)

## Review — 2026-08-21 — Verdict: NEEDS REVISION → REVISED (same session)

Scope signal: M (doc revision); follow-up L (movement-state implementation + knockback unification)
Specialists: game-designer, systems-designer, qa-lead, godot-gdscript-specialist, gameplay-programmer (of 6); creative-director synthesis
Blocking items: 3 (documentation) | Recommended: ~4 | Prior verdict: tank-movement.md was separately NEEDS REVISION→REVISED 2026-07-13 (this is a new entity-assembly doc)

Document is reverse-documented from a shipped, playtest-verified vertical slice.
tank-movement.md holds the forward-designed movement math; tank-system.md records
the implemented player-tank entity (node assembly, mounted components, calibrated
values) and honestly flags that 4 of 7 movement states are unimplemented.

### Key Findings → Resolution

| # | Finding | Source | Resolution |
|---|---|---|---|
| 1 | Player damage/knockback had two undocumented paths: Damageable auto-knockback (force=dmg×20×0.5, triggers=false) + Arena manual knockback (2200, triggers=true) | gameplay-programmer | New §3.4 documents both, the Duang/DASH invuln exception, vector superposition, and missing 3× cap |
| 2 | Two knockback models across docs not reconciled (player sustained acceleration vs enemy instantaneous 0.02 impulse) | gameplay-programmer, systems-designer | §3.4 cross-ref to enemies-system.md §4 decision-of-record |
| 3 | Untestable ACs ("失控并恢复", "四组件协同工作" — and it listed five components), "车体朝移动方向转" too vague | qa-lead | §8 rewritten to typed Logic/Integration/Config criteria with concrete values; four-state scope note added |
| 4 | §2 "中弹时被震退" but doc never said what triggers player knockback | game-designer | Resolved by new §3.4 (Arena 2200 path is the visible knockback; Damageable path is minor) |

### Notable adjudication

- **`floor_stop_on_slope` exists in Godot 4.6** — the gdscript specialist claimed it
  should be deleted (confusing it with 3.x `stop_on_slope`). The main reviewer verified
  via the Godot 4.6.3 console that the property exists, set/get works, and appears in
  `get_property_list()`. **False positive — code and doc kept unchanged.** Follow-up
  clarifies the 3.x-vs-4.6 naming so it isn't re-flagged.
- **Four unimplemented movement states are NOT a doc defect** — game-designer rated
  their absence MAJOR REVISION vs. the core fantasy; creative-director ruled the
  honest §3.2 status table is exactly correct reverse-doc posture. The states
  (STUN/DASH_RAM/HANDBRAKE_DRIFT/AUTO_DRIFT) remain MVP roadmap; DASH_RAM + one drift
  mode recommended as the Pillar 1 mechanism landing.

### Deferred to MVP (design/roadmap, not doc defects)

- Implement DASH_RAM + one drift state (HANDBRAKE_DRIFT or AUTO_DRIFT); `is_invulnerable()` and `drift_intensity` already stubbed.
- Unify knockback model with enemies; add MAX_EXTERNAL_SPEED_MULT 3× cap and multi-explosion stacking cap.
- Sync ADR-0009 prose (3.x property names) to the 4.6-verified names.
