# Architecture Traceability Index

> **Last Updated**: 2026-08-03
> **Engine**: Godot 4.6 (pinned 2026-02-12; spike-verified 4.6.3-stable)
> **Generator**: `/architecture-review` Phase 8
> **Source review**: `docs/architecture/architecture-review-2026-08-03.md`
> **Previous review**: `docs/architecture/architecture-review-2026-07-31.md`

## Coverage Summary

- Total architecturally-deferred requirements: **50**
- ✅ Covered: **49** (98%)
- ⚠️ Partial: **1** (2%)
- ❌ Gaps: **0** (0%)

> GDDs reviewed: config-data-driven (#26), input-remapping (#25), test-infrastructure (#27), tank-movement (#1), damage-resolution (#12), resources (#13).
> All 10 ADRs (ADR-0001 ~ ADR-0010) are Accepted. Three engine spikes (ADR-0003/0005/0006) executed on Godot 4.6.3-stable.
> Foundation layer complete. Core layer complete (Tank Movement, Damage Resolution, Resources all architecturally locked).
> Verdict: CONCERNS - all requirements covered, no blocking conflicts; remaining issues are documentation drift (stale "Proposed" labels, GDD `physics_frame` text disproven by ADR-0007). See source review.

## Full Matrix

### Config / Data-Driven (#26) - ADR-0001 (Accepted) + spike ADRs 0003/0005/0006 (Accepted)

| TR-ID | GDD | System | Requirement | ADR | Status |
|---|---|---|---|---|---|
| TR-config-001 | config-data-driven.md | Config | CSV import pipeline (headless CI / VCS / determinism) | ADR-0001 Decision 1 | ✅ |
| TR-config-002 | config-data-driven.md | Config | `ConfigKeys` generation pipeline (hand-authored + manifest CI grep) | ADR-0001 Decision 2 | ✅ |
| TR-config-003 | config-data-driven.md | Config | Reference hardware spec for boot-budget measurement (Steam Deck OLED TARGET / FLOOR) | ADR-0001 Decision 3 | ✅ |
| TR-config-004 | config-data-driven.md | Config | Schema migration additive-only until Save GDD #22 | ADR-0001 Decision 4 | ✅ |
| TR-config-005 | config-data-driven.md | Config | LKG fallback lazy-load (eager-load banned by CI grep) | ADR-0001 Decision 5 | ✅ |
| TR-config-006 | config-data-driven.md | Config | Mock seam interface contracts (7 mocks, handoff to Test Infra #27) | ADR-0001 Decision 6 | ✅ |
| TR-config-007 | config-data-driven.md | Config | `@abstract func` rejection-timing on `Resource`/`RefCounted` bases | ADR-0003 (Accepted - spike executed, D2 parse-time rejection) | ✅ |
| TR-config-008 | config-data-driven.md | Config | `engine_safe_default` static-dispatch syntax in GDScript 4.6 | ADR-0005 (Accepted - spike executed, D1 `call()` recommended) | ✅ |
| TR-config-009 | config-data-driven.md | Config | `duplicate_deep()` cyclic-graph behaviour | ADR-0006 (Accepted - spike executed, D1 native cycle handling) | ✅ |
| TR-config-010 | config-data-driven.md | Config | `ConfigCatalog` autoload-list-first invariant | ADR-0001 Migration Plan + AC-API-03 | ✅ |
| TR-config-011 | config-data-driven.md | Config | Script-rooted Autoload (`res://src/core/config/config_catalog.gd`) | ADR-0001 architecture diagram + AC-API-03 | ✅ |

### Input / Remapping (#25) - ADR-0002 (Accepted 2026-07-08; amended 2026-07-31)

| TR-ID | GDD | System | Requirement | ADR | Status |
|---|---|---|---|---|---|
| TR-input-001 | input-remapping.md | Input | Godot event entry points & scheduling (`process_physics_priority = -100`) | ADR-0002 §Scheduling; ADR-0007 | ✅ |
| TR-input-002 | input-remapping.md | Input | Event accumulation - no lost button edges between physics ticks | ADR-0002 §Event Accumulation | ✅ |
| TR-input-003 | input-remapping.md | Input | Max input->gameplay latency (≤1 tick / 16.6ms) | ADR-0002 §Scheduling | ✅ |
| TR-input-004 | input-remapping.md | Input | `PlayerInputFrame` immutability strategy (contract + version + pool + review) | ADR-0002 §Immutability | ✅ |
| TR-input-005 | input-remapping.md | Input | Godot Input/InputMap/raw-event API allowlist outside `src/core/input/**` | ADR-0002 §Allowlist | ✅ |
| TR-input-006 | input-remapping.md | Input | UI router boundary - safe-escape, per-player focus, 4.6 dual-focus | ADR-0002 §UI Router Boundary | ✅ |
| TR-input-007 | input-remapping.md | Input | Semantic event signal shape (single signal + documented payload) | ADR-0002 §Semantic Event Shape | ✅ |
| TR-input-008 | input-remapping.md | Input | `ControlsConfig` lifecycle + Config/UserPreferences handoff for `&"controls"` | ADR-0002 §ControlsConfig Lifecycle | ✅ |
| TR-input-009 | input-remapping.md | Input | Hot-plug & device lifecycle (100ms debounce, 100ms glitch grace, SDL3 GUID ladder) | ADR-0002 §Hot-Plug | ✅ |
| TR-input-010 | input-remapping.md | Input | `InputBindingProfile` schema versioning & migration (`_extras` forward-compat) | ADR-0002 §Schema Migration | ✅ |
| TR-input-011 | input-remapping.md | Input | Performance allocation measurement mechanism (AC-Perf-02, <0.5KB/tick) | ADR-0002 §Pooling + Performance | ✅ |
| TR-input-012 | input-remapping.md | Input | Test seam strategy (MockInputProxy unit / `parse_input_event` integration) | ADR-0002 §Key Interfaces | ✅ |

### Test Infrastructure (#27) - ADR-0001/0002 contracts; GDD-locked conventions

| TR-ID | GDD | System | Requirement | ADR | Status |
|---|---|---|---|---|---|
| TR-test-001 | test-infrastructure.md | Test | GUT headless invocation, exit-code semantics, order-randomization verified via Q-1 engine spike | - | ⚠️ Partial - Q-1 spike pending (non-architecture; blocks impl stories) |
| TR-test-002 | test-infrastructure.md | Test | Directory=classification with strict unit/integration boundary | GDD-locked | ✅ |
| TR-test-003 | test-infrastructure.md | Test | Shared Mock library + bidirectional conformance test | ADR-0001 D6 (contracts); impl owned by GDD #27 | ✅ |
| TR-test-004 | test-infrastructure.md | Test | `IsolatedGutTest` global state reset with `_test_reset()` on all autoloads | ADR-0001 D7; ADR-0002 (_test_reset amendment) | ✅ |
| TR-test-005 | test-infrastructure.md | Test | CI grep guards with self-verifying fixtures | GDD-locked | ✅ |
| TR-test-006 | test-infrastructure.md | Test | Flaky quarantine: GUT Skip + `#NNN` issue ref + 1-milestone SLA | GDD-locked | ✅ |
| TR-test-007 | test-infrastructure.md | Test | Structural T-1a (config count + validation) vs advisory wall-clock T-1b boot gate | ADR-0001 D3 (hardware); split locked in GDD | ✅ |
| TR-test-008 | test-infrastructure.md | Test | Empty vs FilteredEmpty exit-code distinction | GDD-locked | ✅ |

### Tank Movement (#1) - ADR-0009 (Accepted) + ADR-0007

| TR-ID | GDD | System | Requirement | ADR | Status |
|---|---|---|---|---|---|
| TR-move-001 | tank-movement.md | Tank Movement | `CharacterBody2D` acceleration-driven physics; `self.velocity`; `physics_material_override.friction/bounce=0`; `stop_on_slope=false` | ADR-0009 Decision 1 | ✅ |
| TR-move-002 | tank-movement.md | Tank Movement | Node hierarchy: `turret_pivot` global rotation vs `chassis_pivot` chassis visual | ADR-0009 Architecture Diagram | ✅ |
| TR-move-003 | tank-movement.md | Tank Movement | 7-state machine with explicit priority; dash_ram composite button (press-trigger + hold-cancels-to-drift at 180ms) | ADR-0009 Decision 3 | ✅ |
| TR-move-004 | tank-movement.md | Tank Movement | Second-pass cooperative push resolution via `process_physics_priority = +500` PushSettlement node | ADR-0009; ADR-0007 | ✅ |
| TR-move-005 | tank-movement.md | Tank Movement | Dash substep `move_and_collide()` tunneling prevention (per-substep `KinematicCollision2D`, not `get_slide_collision_*`); Area2D fallback; dash_speed ≤ 2.0× max_speed | ADR-0009 Dash Tunneling Prevention | ✅ |
| TR-move-006 | tank-movement.md | Tank Movement | `apply_external_force()` contract: raw force, mass division/32px cap in Movement; `triggers_knockback` flag | ADR-0009 Key Interfaces; reciprocal TR-dam-008 | ✅ |
| TR-move-007 | tank-movement.md | Tank Movement | facing=input-driven (not velocity); drift as first-class state | ADR-0009 Facing-Velocity-Drift Rule | ✅ |

### Damage Resolution (#12) - ADR-0008 (Accepted) + ADR-0004 (Accepted)

| TR-ID | GDD | System | Requirement | ADR | Status |
|---|---|---|---|---|---|
| TR-dam-001 | damage-resolution.md | Damage | `DamageableComponent2D` mounted Node (not Autoload); `_enter_tree`/`_exit_tree` auto-group; multi-instance guard; child-Timer invulnerability lifecycle | ADR-0008 | ✅ |
| TR-dam-002 | damage-resolution.md | Damage | `DamageEvent` RefCounted immutable payload with `target_id`, `instigator_player_id`, `instigator_position`, `action_id`, `batch_id`, `dash_id` | ADR-0004 | ✅ |
| TR-dam-003 | damage-resolution.md | Damage | 4-tier Feedback Tier System (A/B/C/D) as single source of truth for feedback classification | ADR-0008 | ✅ |
| TR-dam-004 | damage-resolution.md | Damage | Per-source invulnerability tracking (`StringName` key dict; same-source no-refresh; cross-source stacks by max remaining) | ADR-0008 | ✅ |
| TR-dam-005 | damage-resolution.md | Damage | CombatEventBus publish order: local signals -> `combat_damage_resolved(event)` -> knockback/hitstop -> `combat_entity_died(event)` | ADR-0004; ADR-0008 (emission order) | ✅ |
| TR-dam-006 | damage-resolution.md | Damage | Ram dedup correctness ownership: `(dash_id, target_id)` + 500ms TTL; Damage sole owner; Movement owns feedback-only set | ADR-0008 | ✅ |
| TR-dam-007 | damage-resolution.md | Damage | Hit-stop merge rule: 50ms per-entity window, max-not-sum, does not extend window | ADR-0008 | ✅ |
| TR-dam-008 | damage-resolution.md | Damage | Knockback force-unit contract: raw acceleration output; mass division/32px cap in Movement; `triggers_knockback` flag differentiates player/enemy | ADR-0008; reciprocal TR-move-006 | ✅ |
| TR-dam-009 | damage-resolution.md | Damage | Explosion spatial query ownership: Explosions (#5) owns `intersect_shape()`/occlusion/outer ring; Damage owns falloff pure function | ADR-0008 | ✅ |

### Resources (#13) - ADR-0010 (Accepted) + ADR-0004 (Accepted)

| TR-ID | GDD | System | Requirement | ADR | Status |
|---|---|---|---|---|---|
| TR-res-001 | resources.md | Resources | Resources Autoload singleton with `_test_reset()`, ConfigReader injection, `_test_advance_time()` (fixed 1/120s substeps) | ADR-0010 | ✅ |
| TR-res-002 | resources.md | Resources | CombatEventBus subscription: cache same-frame events, aggregate at `process_physics_priority = +1000`; deterministic ordering; `call_deferred` forbidden | ADR-0004; ADR-0010; ADR-0007 | ✅ |
| TR-res-003 | resources.md | Resources | `AssistEligibilityProvider` injected seam (co-op vision owned by future Local Co-op/Camera GDD) | ADR-0010 | ✅ |
| TR-res-004 | resources.md | Resources | Fractional accumulator for framerate-independent decay (8%/sec OOC, 20/sec overflow; <1 point delta across 30/60/120 FPS) | ADR-0010 | ✅ |
| TR-res-005 | resources.md | Resources | Death retention rule: `retained = min(current_energy, 20)`; combo reset on death | GDD-locked (balance rule) | ✅ |
| TR-res-006 | resources.md | Resources | Duang action_id dedup chain reward (Duang success + parry-kill share chain -> highest-priority base reward only) | ADR-0004 (action_id allocation) | ✅ |

## Known Gaps

**None.** All 50 TRs have architectural coverage.

### Partial coverage

- ⚠️ TR-test-001 - Q-1 GUT headless spike (non-architecture; ~5min engine verification; blocks Test Infrastructure implementation stories)

## Documentation Drift (non-blocking, recommended cleanup before implementation)

See source review `architecture-review-2026-08-03.md` Conflict section for full detail:
1. Stale "Proposed" labels in `tr-registry.yaml` notes (ADRs 0003-0010 all Accepted)
2. Stale "Proposed" cross-references in ADR-0008/0009/0010 bodies
3. 🔴 GDD `physics_frame` text in resources.md:147, tank-movement.md:665/684 contradicts ADR-0007 (use `process_physics_priority`)
4. Stale ADR numbers: tank-movement.md ADR-0006->0009; damage-resolution.md ADR-000x placeholders
5. systems-index.md:44 "ADR-0004 (Proposed)" -> Accepted
6. ADR-0010 internal diagram text + "Pending spike ADR-0007" stale vs its own correct code

## Superseded Requirements

None.

## History

| Date | Total | ✅ | ⚠️ | ❌ | Notes |
|---|---|---|---|---|---|
| 2026-06-16 | 11 | 8 | 3 | 0 | Initial index. ADR-0001 (Config Catalog) Accepted. |
| 2026-07-08 | 23 | 20 | 3 | 0 | Input #25 added: 12 TR-input-* registered, all covered by ADR-0002 (Accepted). Foundation layer complete. |
| 2026-07-31 | 50 | 23 | 13 | 14 | Core layer GDDs reviewed: Test Infra (#27), Tank Movement (#1), Damage Resolution (#12), Resources (#13). 30 new TRs. ADR-0003/0004 Proposed. Verdict: CONCERNS. |
| 2026-08-03 | 50 | 49 | 1 | 0 | Full review of all 10 ADRs. ADR-0003/0004/0005/0006/0008/0009/0010 all promoted to Accepted; 3 engine spikes executed on 4.6.3-stable. Core layer fully covered. Remaining: 1 non-architecture spike (TR-test-001) + documentation drift (stale "Proposed" labels, GDD `physics_frame` text). Verdict: CONCERNS. |
