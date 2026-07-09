# Review Log — Config / Data-Driven System

Tracks all `/design-review` runs against `design/gdd/config-data-driven.md`.
New entries are appended at the top.

---

## Review — 2026-06-16 (lean closure pass) — Verdict: APPROVED

**Scope signal:** XL (cross-cutting concern) for the system as a whole; closure surface was S (≈half a session of authoring against the third-pass revision).
**Specialists:** none (lean — single-session structural verification only).
**Blocking items:** 2 (both inline-fixed in same session) | **Recommended:** 4 (all applied) | **Nice-to-have:** 6 (deferred — see below).
**Prior verdict resolved:** Yes — third-pass closure verified all ~19 third-pass BLOCKING items landed cleanly.

### Summary of key findings

Lean structural verification confirmed the third revision landed substantively and on-target. Every Bucket 1–6 item from the third-pass review log was verified in its intended location with the right gating level (Rules 24–26, F-1.1 invariant categories, F-2 Vector semantics + underflow + sort tiebreaker, F-3 user-pref split + per-controller scope, F-4 alarm-vs-aggregate reframe, F-5 macro modifier, AC promotions/demotions, AC-Seams-00 mock enumeration including dropped MockClock).

Two genuinely BLOCKING gaps surfaced — neither a redesign:

1. **`source_id` / `ModifierLayer` contract gap.** F-2's sort tiebreaker, AC-Mod-05b, AC-Layer-03a all referenced `source_id` but no schema declared it; `ModifierLayer` itself appeared nowhere in D.5.
2. **`layer_changed.affected_keys` semantics contradicted F-2 contract.** F-2 prose said "config keys"; AC-Pref-02 fixture asserted field names (`&"screen_shake_amp"`). Consumer caches keyed on config keys would never invalidate.

### Closure patches applied (same session)

- D.5 — `ModifierLayer` schema added; `_source_id` engine-stamped field added to `ConfigModifier` base; propagation rule pinned (engine stamps from parent layer at flatten); `apply_layers` row updated; AC-Mod-05b, AC-Layer-03a, AC-Layer-03b rewrites use `ModifierLayer` construction.
- D.5 signal table — `layer_changed.affected_keys` pinned as catalog config keys, NOT field names; AC-Pref-02 fixture rewritten; AC-Budget-06 tightened with concrete payload.
- AC-Layer-03c added — compound case (designer multi-Set + user-pref override) silently masks designer-side conflict.
- F-5 — `scale` range `[0.0, 4.0]` → `(0.0, 4.0]` exclusive lower bound (matches F-2 Mul(0) rejection).
- D.5 BaseConfig.engine_safe_default — annotated "static-dispatch syntax pending engine spike" alongside `@abstract func` spike (Config Catalog ADR).
- AC-Budget-00 added — pins MVP fixture catalog cardinality (`≥17 *Config` instances, `≥1 list-typed config with ≥30 rows`, `≥1 cross-config invariant`, `MANIFEST.md`); makes AC-Budget-01 reproducible cross-machine.
- Coverage Map updated with AC-Layer-03c, ModifierLayer contract row, AC-Budget-00.
- AC chapter total: ~52 → ~54 ACs (~50 BLOCKING / ~3 ADVISORY / 2 gated).

### Deferred to ADR / nice-to-have

These were noted by the lean review but not applied — none gate consumer GDD authoring:

- AC-Load-10 (instantiation-rejection of `BaseConfig` itself, complementing AC-Load-07).
- AC-Mod-04b `# shared:` rationale tightening to require ≥1 alpha character.
- F-1.1 cardinality variable legend (N, W, B, P, E, R, U).
- ConfigKeys regex narrowing if dotted keys aren't valid (ADR-blocked: depends on manifest format).
- AC-Mod-08 split into 08a/b/c per validation_mode for failure-attribution clarity.
- `boot_budget_ms_ci_safety` Tuning-Knob `[200, 2000]` floor relaxation post measurement.

### Verdict

**APPROVED** — third-pass + lean closure. The architecture is sound, contracts are downstream-authorable, ADR-blocked items are correctly tagged so the Config Catalog ADR is the right next step. Consumer GDDs may author against this contract in parallel with ADR resolution.

### File state at review

- `design/gdd/config-data-driven.md` — third-pass + closure-patch revision applied; status `Needs Revision → Approved`.
- `design/gdd/systems-index.md` — Config (#26) status updated `NEEDS REVISION → Approved`; reviewed/approved counters incremented.
- `design/registry/entities.yaml` — `boot_load_budget = 200 ms` entry remains stale; ADR pass to remove or mark deferred.

### Next step

Run `/architecture-decision` for the Config Catalog ADR. Per session-state Open Question 2, the ADR must lock: CSV import pipeline, ConfigKeys codegen, reference hardware spec, schema migration policy (`BaseConfig.version`), `@abstract func` rejection-timing spike, `engine_safe_default` static-dispatch syntax spike, `duplicate_deep()` cyclic graph behaviour spike, LKG lazy-load policy confirmation, and mock seam interface contracts (handoff to Test Infrastructure GDD #27).

---

## Review — 2026-06-16 (third pass) — Verdict: NEEDS REVISION (concentrated)

**Scope signal:** XL (cross-cutting concern, 17+ downstream dependents); fix surface is concentrated, no redesign required (~3-4 days authoring).
**Specialists:** godot-specialist, systems-designer, qa-lead, performance-analyst, lead-programmer, game-designer, creative-director (synthesis)
**Blocking items:** ~19 organized into 5 buckets | **Recommended:** ~13 | **Nice-to-have:** ~6
**Prior verdict resolved:** Bucket A & B (mock seams, public API surface) — partial; pillar contract failures (P2 bulk-tune, P5 accessibility) — NOT in prior review's scope.

### Summary of key findings (creative-director synthesis)

The architecture is sound. There is no proposed mechanism that needs redesign, no pillar that requires a different system to deliver, no foundational contract wrongly framed. What remains is concentrated:

1. **Pillar 5 accessibility full-off broken** — `Mul(field, 0)` rejected; `Set(field, 0)` from user-pref collides with designer Set, returns `effective: null`. No canonical mechanism for "shake completely off."
2. **Pillar 2 Explosions-on-the-face not delivered** — Feel Groups are discovery-only in MVP; iteration loop is functionally identical to a non-Feel-Group world.
3. **Boot budget arithmetic doesn't close at MVP scale** — per-instance ceilings × MVP catalog sum to 640 ms vs 500 ms cap. Per-instance ceilings must be reframed as regression-attribution thresholds, not authoring targets.
4. **Public API "interface mechanism unspecified" cluster** — `ConfigReader` (abstract class vs duck-typed), `engine_safe_default()` dispatch, `ConfigKeys` generation, `BootHandler` ownership, `Logger` ownership, `ConfigModifier` subclass schemas, `await_ready` deadlock when state is terminal, `StringName &"..."` literal pinning, `_deep_copy` seam, `MockReloadSpy`/`MockResourceDuplicateSpy`/`MockBuildMode` enumeration.
5. **Modifier algebra not closed** — `Mul × Vector*` semantics undefined, type compatibility matrix untested, underflow-to-zero gap, sort tiebreaker on shared `(source_id, target_field)`.
6. **Cache invalidation contract missing** — F-2 says "cache effective values" but no `layer_changed` signal documented.

### Pillar Risk Update (creative-director adjudication: prior reverted)

| Pillar | Pass 2 verdict | Pass 3 (this) | Movement |
|---|---|---|---|
| P1 高速重装 | MEDIUM | MEDIUM | unchanged |
| P2 爆炸即反馈 | MEDIUM-HIGH (claimed improvement) | **MEDIUM-HIGH (or HIGH if Issue 2 unfixed)** — REVERTED from claimed improvement | Feel Groups deliver discovery, not tuning, in pass 2 wording |
| P3 主动进攻 | LOW | LOW | unchanged |
| P4 关卡高潮 | MEDIUM | MEDIUM | unchanged |
| P5 易上手可精通 | MEDIUM (claimed improvement) | **MEDIUM-HIGH** — REVERTED | Full-off accessibility pattern undefined |

### Specialist disagreements adjudicated

1. **Pillar 2 prior improvement claim**: REVERSED. Feel Groups as specified in pass 2 deliver discovery only; bulk-tune fantasy is the actual Pillar 2 obligation.
2. **Pillar 5 prior improvement claim**: REVERSED. UserPreferences layer existence does not solve accessibility unless full-off mechanism is canonical.
3. **AC-Mut-01**: DEMOTE to ADVISORY (qa-lead + godot-specialist agreed it is mostly redundant after narrowing).
4. **AC-Budget-04**: PROMOTE to BLOCKING (qa-lead + performance-analyst agreed CI grep is sole enforcement).
5. **F-4 boot budget arithmetic**: not a judgment call — math error. Per-instance ceilings reframed as alarms; aggregate budget AC added.

### User-approved third-pass design defaults

- **Issue 1 (Pillar 5 full-off)**: chose option **(a)** — canonicalize user-pref Set precedence (Rule 24). Smallest semantic change. AC-Layer-03 split into 03a/03b; AC-Pref-04 added.
- **Issue 2 (Pillar 2 bulk-tune)**: chose option **(b)** — `feel_group_scale` macro modifier. Single-knob bulk tuning at apply time; one slider scales all numeric fields in a Feel Group proportionally. AC-Feel-03 added.
- **Issue 4 (BootHandler/Logger)**: chose option **(a)** — Config owns thin wrappers in `src/core/config/`. MockBootHandler + MockLogger live in Test Infrastructure (#27).
- **Issue 5 (Vector mul)**: chose option **(a)** — component-wise scalar broadcast and per-component multiply. New F-2 "Vector field semantics" subsection + AC-Mod-11.

### Verdict

**NEEDS REVISION (concentrated, third pass)** — not MAJOR REVISION NEEDED. Author chose "Revise the GDD now" path; third-pass revisions applied in same session covering all 6 buckets:

- Header / Player Fantasy revised (bullets 3-4 reflect new mechanisms; pillar risk acknowledged).
- Rules 24-26 added (user-pref Set precedence, Autoload await_ready, script-rooted Autoload).
- D.5 Public API Surface massively expanded: ConfigReader as `@abstract class_name`; BootHandler + Logger ownership and interfaces; ConfigModifier subclass schemas table; ApplyResult + FailedField typed Resources; `_deep_copy` seam; `await_ready` terminal-state semantics; ConfigKeys generation pipeline pin; manifest source of truth; `layer_changed` signal added; `state_changed` enum order pinned; static-only invariant registration.
- F-1 staging granularity rule + Cross-config invariant categories taxonomy (8 categories with Big-O class).
- F-2 Vector field semantics subsection; underflow rule; sort tiebreaker (`modifier_uid`); Set type-mismatch validation; Mul×Vector forbidden Add(scalar)→Vector* path.
- F-3 split user-preference precedence from designer-side conflict; UserPreferences scope subsection (per-controller vs per-session).
- F-4 rewritten with per-instance regression alarms (NOT authoring targets) + aggregate sub-budgets (300/100/50 ms) + cold-cache separate-process measurement protocol + LKG lazy-load policy + reference hardware placeholder.
- F-5 `feel_group.scale` macro modifier; `ConfigFieldRef` 3-deep path syntax; widened drift regex.
- Edge Cases: CatalogConfig self-validation; `@abstract func` enforcement timing; `await_ready` already-Ready; user-pref Set override; underflow path; CSV row-to-config mapping.
- Tuning Knobs: `mul_product_underflow_epsilon` knob added.
- AC chapter overhauled: ~52 ACs total. New: AC-Inv-05, AC-Lookup-04, AC-Mod-09..13, AC-Layer-03a/03b/04, AC-Pref-04, AC-Feel-03, AC-Budget-05/06, AC-API-04. Updated: AC-Load-04 (state_changed payload), AC-Load-07 (`@abstract` reconciliation), AC-Load-08 regex Bash-escape fixed, AC-Mut-01 demoted ADVISORY, AC-Mut-04 forbidden patterns expanded with local-variable aliasing, AC-Mod-04b rationale length pinned, AC-Mod-08 multi-mode, AC-Lookup-01/02 use MockBuildMode, AC-Pref-02 layer_changed payload, AC-Feel-01 BLOCKING, AC-Feel-02 widened regex, AC-CSV-02 includes preload+ResourceLoader, AC-Build-01/03 pinned mechanisms, AC-API-01/03 pinned parsing, AC-Budget-01 (separate-process N=11 trimmed-mean), AC-Budget-04 promoted BLOCKING, AC-Schema-01 schema manifest pinned, AC-Seams-00 enumerates new mocks (MockReloadSpy, MockResourceDuplicateSpy, MockBuildMode, MockCatalogInvariantSpy; dropped MockClock).
- Q-7 partially resolved (mechanism shipped; live-tuning UI deferred).

Recommendation: targeted re-review scoped to the BLOCKING items in this entry (NOT a fourth full adversarial run). If clean, APPROVE and unblock consumer GDD authoring in parallel with Bucket 2 ADR work.

### File state at review

- `design/gdd/config-data-driven.md` — third-pass revision applied; status `Needs Revision — third-pass revision after re-review`.
- `design/registry/entities.yaml` — `boot_load_budget` entry should be removed/marked deferred during ADR pass; F-4 no longer carries the warm-cache 200 ms target.
- New synthetic mechanisms introduced: `Rule 24` (user-pref Set precedence), `Rule 25` (downstream Autoload await_ready), `Rule 26` (script-rooted Autoload), `feel_group.scale` macro modifier, `_deep_copy` seam, `layer_changed` signal, `mul_product_underflow_epsilon` knob, `FailedField` typed Resource, `MockReloadSpy`/`MockResourceDuplicateSpy`/`MockBuildMode`/`MockCatalogInvariantSpy` mocks.

---

## Review — 2026-06-16 (second pass) — Verdict: MAJOR REVISION NEEDED

**Scope signal:** XL (cross-cutting concern; second-pass revision still touched modifier-math foundations and full Public API surface)
**Specialists:** godot-specialist, systems-designer, qa-lead, performance-analyst, game-designer, lead-programmer, creative-director (synthesis)
**Blocking items:** ~30 (8 truly gating) | **Recommended:** ~10 | **Nice-to-have:** ~3
**Prior verdict resolved:** Partially — see bucket map below.

### Summary of key findings (creative-director synthesis)

The revised GDD made real progress: Pillar P2 risk dropped HIGH → MEDIUM-HIGH, P5 dropped HIGH → MEDIUM, the 5 missing ACs were restored, Feel Groups exist as a concept, and `clamp_and_warn` is now defined. **However, 0 of 6 prior blocker buckets fully resolved (4 partial, 2 not resolved):**

- **Bucket 1 (modifier math)**: PARTIALLY — F-2 still omitted Set/Replace from formula, allowed silent `Mul(0)`, had no empty-list identity, no NaN guard. F-3's `apply_layers` had no math at all (sequential vs merged-once → 4× cost difference + different numerical outputs).
- **Bucket 2 (mutation enforcement)**: NOT — AC-Mut-01 still tested fictional `_set` interception of typed `@export` fields (Godot 4.6 doesn't dispatch). `@abstract` semantics misapplied (Rule 4 ↔ AC-Load-07 contradiction).
- **Bucket 3 (UserPreferences + Feel Groups + clamp_and_warn)**: PARTIALLY — UserPreferences described two ways (layer vs presentation-scale); Feel Group storage location undefined; "non-clampable structural errors" undefined; "engine-safe default" produced unplayable game.
- **Bucket 4 (Public API surface)**: NOT — ConfigCatalog/ConfigReader/MockConfigProvider named without relationship; `set_provider` declared in Cross-References but absent from Detailed Design; signal contract incomplete (`ready_completed` payload for ReadyDegraded undefined); `get` vs `get_typed` ambiguous.
- **Bucket 5 (AC suite)**: PARTIALLY — 5 ACs restored in surface form, but 14 BLOCKING testability gaps (CI-grep no regex pinned, mock seams precondition not flagged, AC-Mut-04/AC-API-02/AC-Feel-01 wrongly ADVISORY).
- **Bucket 6 (catalog index)**: PARTIALLY — bootstrap defaults table contradicted main Tuning Knobs on editor default.

### Specialist disagreements adjudicated

- **Q-1 status**: godot-specialist said "collapse to Autoload, no debate"; lead-programmer treated as real ADR question. **Adjudication**: both right in their lane — engine answer is unambiguous, but it must land in the GDD or ADR, not stay open.
- **Severity framing**: game-designer said "NEEDS REVISION (tight scoped)"; qa-lead/lead-programmer/systems-designer/performance-analyst implied MAJOR. **Adjudication**: game-designer correct on player-facing pillar lane (P2/P5 genuinely improved); the four others correct on contract-fidelity lane (downstream consumers cannot author against current spec). Verdict resolved on contract-fidelity lane because this is a foundation document.

### Cross-cutting symptoms (multiple specialists, same hit)

1. F-3 layer composition math undefined — flagged by 4 specialists.
2. Cross-config invariant declaration mechanism undefined — flagged by 4 specialists.
3. `ready_completed` signal payload for ReadyDegraded — flagged by 2 specialists.
4. CatalogConfig bootstrap defaults vs main Tuning Knobs contradiction — flagged by 2 specialists.

### Pillar risk update

| Pillar | Prior | Current | Net |
|---|---|---|---|
| P1 高速重装 | MEDIUM | MEDIUM | unchanged (Set+Add semantics undefined) |
| P2 爆炸即反馈 | HIGH | MEDIUM-HIGH | improved (Feel Groups exist, tooling deferred) |
| P3 主动进攻 | LOW | LOW | unchanged |
| P4 关卡高潮 | MEDIUM | MEDIUM | unchanged (depends on cross-config invariants) |
| P5 易上手可精通 | HIGH | MEDIUM | improved (clamp_and_warn + UserPrefs landed) |

### Truly gating items (8) for next revision

1. F-2 formula must include Set, Replace, empty-list identity, Mul(0) policy.
2. F-3 layer composition math (sequential vs merged-once) + UserPreferences mechanism unification.
3. Public API Surface enumerated subsection with relationship diagram.
4. Mutation-enforcement strategy aligned with Godot 4.6 reality (AC-Mut-01 rewritten or replaced).
5. Cross-config invariant API declared (or marked ADR-blocked).
6. `@abstract` Rule 4 ↔ AC-Load-07 reconciliation.
7. `ready_completed` payload for ReadyDegraded.
8. CatalogConfig defaults vs Tuning Knobs single source of truth.

### Verdict

**MAJOR REVISION NEEDED** — second pass. Author chose "Revise the GDD now" path; second-pass revisions applied in same session covering all 8 gating items plus user-approved defaults (F-3 merged-once, UserPreferences as final modifier layer, catalog invariants centralized on CatalogConfig, get_typed canonical). Recommend re-review in fresh session.

### File state at review

- `design/gdd/config-data-driven.md` — second-pass revision applied; status `Needs Revision — second-pass revision after re-review`.
- `design/registry/entities.yaml` — `boot_load_budget = 200 ms` entry now stale (warm target removed from GDD); ADR will replace with measured value.

---

## Review — 2026-06-16 — Verdict: MAJOR REVISION NEEDED

**Scope signal:** XL (cross-cutting concern, 17 downstream dependents, multiple new ADRs likely)
**Specialists:** godot-specialist, systems-designer, qa-lead, performance-analyst, game-designer, lead-programmer, creative-director (synthesis)
**Blocking items:** 32 (grouped into 6 buckets) | **Recommended:** 15 | **Nice-to-have:** 8
**Prior verdict resolved:** First review

### Summary of key findings (creative-director synthesis)

The 70+ specialist findings collapse into **five structural failures plus two cross-cutting symptoms**:

1. **Modifier math contract is broken** (F-2): left-to-right ordering nondeterminism, `Set` semantics that break the upgrade contract, silent clamping with no diagnostic, undefined `ConfigModifier` type, undefined `apply_modifiers` ownership, no cross-config invariants story, no derived-config formula.
2. **Mutation enforcement built on fictional engine API**: `Engine.is_in_assert()` does not exist; `_set` cannot intercept typed `@export var` direct assignment; `@export_range` is Inspector-only; `@abstract class` vs `@abstract func` conflated.
3. **Player Fantasy promises that the spec cannot deliver — pillar violations**: P5 (易上手可精通 / accessibility) violated by read-only-at-runtime (no user-prefs layer for Steam Deck/accessibility); P2 (爆炸即反馈) violated by absence of "tune the trio" / feel-group concept; punitive debug abort kills designer iteration loop.
4. **Public API surface undefined**: DI is singleton-with-extra-steps; no `IConfigCatalog` interface; `has`/`list_all`/`state`/`subscribe`/schema-migration all unspecified; CatalogConfig bootstrap defaults missing.
5. **Performance budgets are placeholders**: F-3 confuses files vs instances (CSV-imported lists explode at MVP scale); `duplicate_deep` hot-path unconstrained; mutation guard misfires on duplicate copies.

**Cross-cutting symptoms:** Several ACs reference fictional or unworkable mechanisms (regex-only data-flow analysis, `Engine.is_in_assert()`); five ACs missing entirely (positive flow, "loaded once", validation-fail-blocks-ready, double-failure LKG, F-1 invariant_errors path).

### Pillar risk assessment

| Pillar | Risk | Cause |
|--------|------|-------|
| P1 高速重装 | MEDIUM | F-2 ordering nondeterminism = inconsistent upgrade feel; F-3 unverified |
| P2 爆炸即反馈 | **HIGH** | Coupled trio tuning promised but unsupported by spec |
| P3 主动进攻 | LOW | Mostly orthogonal |
| P4 关卡高潮 | MEDIUM | Punitive abort slows iteration-heavy level-climax tuning |
| P5 易上手可精通 | **HIGH** | Read-only-at-runtime forecloses player accessibility |

### Strongest part / Weakest part

**Strongest:** Sections D and E (Rules + Edge Cases) — mature mental model of boot-vs-runtime, LKG fallback, validation strictness, fail-loud-in-dev / fail-safe-in-release. ~80% of the document is salvageable.

**Weakest:** Gap between Section B's promises and Sections D-F's mechanisms. The mechanisms do not deliver what the fantasy claims (one-knob discoverability, Hades-grade polish, coupled trio tuning, accessibility). Author did not trace pillar promises through to mechanism — that is the work for revision.

### Sequencing recommendation (creative-director)

**Bucket 1 — Must fix in this GDD before downstream authoring** (BLOCKING):
- Modifier math contract (Issue A)
- Real mutation-enforcement story (Issue B)
- User-preferences layer + feel-groups + clamp_and_warn mode (Issue E)
- Public API surface enumeration
- AC suite fixes (5 missing ACs, regex pinning, headroom + median, split combined ACs)
- Catalog-index rule (one-knob-one-place)

**Bucket 2 — Resolve in Config Catalog ADR (Q-1), reference from GDD:**
- CSV import pipeline choice
- Autoload ordering enforcement
- `duplicate_deep()` benchmarked cost
- Performance budget actual values (after measurement spike)
- Mock injection points

**Bucket 3 — Acceptable to defer:**
- Live-preview tool (Q-6) → Polish phase, but flag clamp_and_warn as prerequisite
- Per-platform overrides (Q-2) → before Camera/VFX/Audio GDDs author
- Typed-accessor scaling solution → first consumer GDD that hits it

### Verdict

**MAJOR REVISION NEEDED** — Three of five structural issues require redesign, not editing. No consumer GDD should author against this contract until Bucket 1 is complete. Recommend Recommendation R-15: a 30-60 min Godot 4.6 spike (testing `_set` typed-assignment behavior, `@abstract` error timing, `duplicate_deep` cycle preservation) before the revision session — three empirical findings will collapse most of Bucket B's engine-API blockers.

Estimated revision effort: 2-3 focused sessions per creative-director.

### File state at review

- `design/gdd/config-data-driven.md` — 771 lines, 8 required sections + auxiliaries present; status changed `Designed (pending review)` → `NEEDS REVISION` in `systems-index.md`.
- `design/registry/entities.yaml` — `boot_load_budget = 200ms` registered (will need revision after measurement-driven re-budget per Bucket 2).
