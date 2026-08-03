# Damage Resolution Review Log
---
## Review — 2026-07-14 — Verdict: APPROVED
Scope signal: M
Specialists: game-designer, systems-designer, qa-lead, godot-specialist, gameplay-programmer, creative-director
Blocking items: 10 | Recommended: 10 | Nice-to-have: 5
Summary: Core design is sound and strongly aligned with project pillars (explosion feedback, offensive play priority, control preservation). All blocking issues were implementation specification gaps: fixed invulnerability damage calculation bug, aligned knockback interface with movement system, corrected timer lifecycle management (child Timer nodes instead of SceneTreeTimer), replaced mutable Resource DamageEvent with immutable RefCounted, fixed signal entity references to use instance IDs, resolved ram deduplication cross-system coupling, defined hit-stop global/local rules, added invulnerability source to block_type mapping, defined explosion AOE query architecture (intersect_shape with dedicated physics layer), and adjusted default i-frame duration/cooldown to 0.3s/0.8s. Added self-damage immunity, chain explosion instigator inheritance, 36 total automated test cases.
Prior verdict resolved: First review

## Review — 2026-07-20 — Verdict: NEEDS REVISION
Scope signal: XL
Specialists: none (lean mode; findings originated from verified /review-all-gdds contract review)
Blocking items: 6 | Recommended: 5
Summary: The approved damage model remained sound, but live cross-GDD verification exposed unresolved event-payload and ownership contracts: CombatEventBus fields were missing, Ram deduplication was simultaneously owned by Movement and Damage, Ram zero/negative behavior conflicted, explosion spatial-query ownership was duplicated, and stale default/feedback text remained. All six blockers were corrected in-session by extending immutable DamageEvent, assigning Damage sole Ram correctness ownership, assigning Explosions spatial-query ownership, and reconciling formulas, defaults, ACs, Resources, and Tank Movement; CombatEventBus ADR acceptance remains an implementation prerequisite.
Prior verdict resolved: Yes — all lean re-review blockers revised; pending approval/re-review.
