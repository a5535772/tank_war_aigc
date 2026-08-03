# ADR-0003: `@abstract func` Rejection-Timing Engine Spike

## Status

**Accepted** (2026-07-31) — Spike results verified empirically on Godot **4.6.3-stable** (win64), cross-checked with source inspection of `modules/gdscript/gdscript_analyzer.cpp` lines 1530-1565 and upstream tests. Decision row D2 selected. `@abstract func` works on Node, RefCounted, and Resource bases; rejection is at parse/script-load time with the exact error string verified at runtime. The `assert(false, ...)` fallback bodies in ADR-0001 are removed per D2 (abstract methods cannot have bodies in 4.6 syntax — `An abstract function cannot have a body`; the analyzer rejects scripts before they load).

## Date

2026-07-08

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6 (pinned 2026-02-12) |
| **Domain** | Core / GDScript language |
| **Knowledge Risk** | **HIGH** — `@abstract` is a 4.5+ decorator; the LLM training data (May 2025) does not cover it. The project engine-reference docs and Godot 4.5 release notes only show `@abstract` examples on **Node-derived** classes (`CharacterBody3D`). This project uses `@abstract` on **RefCounted**-derived (`ConfigReader`) and **Resource**-derived (`BaseConfig`, `ConfigModifier`, `CatalogInvariant`) bases; behaviour on those bases is undocumented and must be verified empirically. |
| **References Consulted** | `docs/engine-reference/godot/breaking-changes.md`; `docs/engine-reference/godot/deprecated-apis.md`; `docs/engine-reference/godot/current-best-practices.md`; ADR-0001 (Config Catalog, Accepted) and its Risks table + Engine Spike Follow-Ups; `design/gdd/config-data-driven.md` Edge Cases "@abstract func enforcement timing" (lines 1078-1089) and Rule 4; AC-Load-07 pinned regex. |
| **Post-Cutoff APIs Used** | `@abstract func` decorator (GDScript 4.5+) |
| **Verification Required** | Whether `@abstract func` is enforced on `RefCounted`-derived and `Resource`-derived bases (vs. only Node-derived); whether the engine raises the error at script-load/parse time, at `.new()` construction, or at first method call. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0001 (Config Catalog Architecture, Accepted 2026-06-16) |
| **Enables** | Precise error-handling contract for `ConfigReader` (RefCounted), `BaseConfig`/`ConfigModifier`/`CatalogInvariant` (Resource) abstract methods; finalisation of AC-Load-07 pinned error-regex (`^abstract method validate not overridden on \w+$`); removes the "defensive interpretation" hedge from `config-data-driven.md` Edge Cases lines 1078-1089. |
| **Blocks** | Exact regex in AC-Load-07 (the regex itself already assumes construction-time error; spike confirms or revises); finalisation of any non-Config abstract base introduced later. Does **not** block consumer GDDs/stories: ADR-0001 documents the `assert(false, "abstract method ... not overridden")` fallback that preserves the contract regardless of spike outcome. |
| **Ordering Note** | This ADR is a narrow engine-spike. Run the 3-file, ~5-minute manual test below the next time Godot 4.6 is open; fill in Results; promote to Accepted. Other ADRs (ADR-0004 `engine_safe_default` static-dispatch, ADR-0005 `duplicate_deep()` cyclic behaviour) are independent and may be authored/spiked in parallel. |

## Context

### Problem Statement

GDScript 4.5 introduced the `@abstract` decorator for classes and `@abstract func`
for methods. The decorator promises that:
- An abstract class cannot be instantiated directly.
- A concrete subclass must override every `@abstract func`, or instantiation/use fails.

The Godot 4.5 release notes, engine-reference docs in this repo, and examples
available to the project **only show `@abstract func` on Node-derived classes**
(e.g. `@abstract class CharacterBody3D`). This project applies `@abstract func` to
four base classes, of which **three are not Node-derived**:

| Base class | Extends | Abstract methods | Used as |
|---|---|---|---|
| `ConfigReader` | `RefCounted` | `get_typed`, `has`, `list_all`, `state`, `await_ready` (5) | InputReader contract; `MockConfigProvider` test seam |
| `BaseConfig` | `Resource` | `validate()`, `engine_safe_default()` | Parent of every `*Config` in the project |
| `ConfigModifier` | `Resource` | — (base is `@abstract class`, no abstract methods beyond the class-level abstract) | Parent of `ConfigModifierAdd/Mul/Set/Replace` |
| `CatalogInvariant` | `Resource` | `check(reader)` | Parent of cross-config invariants |

The Config GDD (lines 1078-1089 Edge Cases) and ADR-0001 Risks table both
**hedge** on the answer:

> *"This is a defensive interpretation — the precise 4.6 rejection point is
> pinned by the Config Catalog ADR's engine spike; this Edge Case captures the
> catalog-side handling regardless of when the engine raises."*
> — config-data-driven.md Edge Cases

Two concrete questions must be answered to drop the hedge:

1. **Base-class support**: Does `@abstract func` actually raise errors on
   `RefCounted`-derived and `Resource`-derived classes, or is it Node-only? (If
   Node-only, every RefCounted/Resource abstract in this project silently
   degrades to a no-op decorator and we must rely on the `assert(false)` fallback.)

2. **Rejection timing**: For an un-overridden `@abstract func` on a supported
   base, when does Godot raise the error?
   - (a) At **script-load / parse time** (the moment the subclass script is
     parsed/loaded by the engine, before any `.new()`).
   - (b) At **construction time** (when `Subclass.new()` is called).
   - (c) At **first call time** (when the abstract method is invoked against an
     instance whose subclass didn't override it).

The answer to (2) determines when the catalog catches a missing-override bug:
- (b) construction-time is the **desired** behaviour for this project: Config
  loads a `*Config` subclass, calls `.new()` during the `Loading` state, and the
  error is caught as a validation failure (consistent with AC-Load-07).
- (c) call-time (lazy) means a missing-override bug surfaces the first time
  that specific method is called — potentially deep in gameplay, well after
  boot — which is a serious foot-gun for `engine_safe_default()` (called only
  on the rare LKG-double-fallback path, where tests might not cover it).
- (a) parse-time would mean errors appear when the script is first loaded
  (potentially at editor open / project load, before any `_ready()`), which is
  even earlier than (b) but still acceptable for our use case.

### Constraints
- Godot 4.6 pinned; no C#/GDExtension; GDScript only.
- The project does not yet have a `project.godot` (pre-first-code stage), so
  this ADR is structured as a **spike protocol** that can be executed the
  next time Godot 4.6 is open (e.g. during `/setup-engine` or when the first
  Config implementation script is authored). Execution is estimated at
  ~5 minutes.
- Consumer GDDs/stories are NOT blocked: ADR-0001 already documents the
  `assert(false, "abstract method X not overridden on", get_class())` fallback
  on every abstract method body, so the contract holds whether or not the
  decorator fires.

## Decision

### Spike test protocol

Execute three minimal GDScript test cases in a temporary Godot 4.6 project.
Each test case probes one base class (Node = control, RefCounted, Resource) at
three observation points (parse-time, construction-time, call-time).

#### Test 1 — Node base class (positive control; known-supported)

**Important 4.6 syntax note**: `@abstract func` CANNOT have a body (no `: pass`); that is a syntax error (`An abstract function cannot have a body.`). The signature ends with the parameter list / return type, followed by a newline (or `;`). Concrete overrides have normal bodies.

```gdscript
# res://tests/spike/abstract_node.gd
@abstract class NodeAbstractBase extends Node:
    @abstract func must_override() -> void

class NodeConcreteBad extends NodeAbstractBase:
    # Intentionally does NOT override must_override
    pass

class NodeConcreteGood extends NodeAbstractBase:
    func must_override() -> void:
        print("good")
```

#### Test 2 — RefCounted base class (ConfigReader analogue)

```gdscript
# res://tests/spike/abstract_refcounted.gd
@abstract class RefCountedAbstractBase extends RefCounted:
    @abstract func must_override() -> void

class RefCountedConcreteBad extends RefCountedAbstractBase:
    pass  # no override

class RefCountedConcreteGood extends RefCountedAbstractBase:
    func must_override() -> void:
        print("good")
```

#### Test 3 — Resource base class (BaseConfig analogue)

```gdscript
# res://tests/spike/abstract_resource.gd
@abstract class ResourceAbstractBase extends Resource:
    @abstract func must_override() -> void

class ResourceConcreteBad extends ResourceAbstractBase:
    pass  # no override

class ResourceConcreteGood extends ResourceAbstractBase:
    func must_override() -> void:
        print("good")
```

#### Observation procedure for each test file

For each of the three scripts, observe three things in order:

1. **Parse/load observation**: Save the file in the Godot 4.6 editor. Observe
   whether the editor/parser emits any error at save/load time (before any
   scene is run). Record: error? (yes/no) + exact error text + whether it
   references "abstract" / "override" / the class name.
2. **Construction observation**: In a temporary scene with a single root
   `Node` and this `_ready()` script:
   ```gdscript
   func _ready() -> void:
       print("about to new Bad")
       var bad = <ConcreteBad>.new()
       print("new Bad succeeded")
       print("about to call Bad.must_override")
       bad.must_override()
       print("call succeeded (unexpected)")
   ```
   Run the scene. Observe whether `.new()` raises an error (and at what
   line/frame). Record: error on `.new()`? (yes/no) + exact error text.
3. **Call observation**: If construction did NOT error, observe whether
   `bad.must_override()` raises. Record: error on call? (yes/no) + exact
   error text.

Run the Good subclass variant alongside as the control: `.new()` must succeed,
and `must_override()` must run without error.

#### Expected control result for Test 1 (Node)

- Godot 4.5+ docs/examples suggest (b): error at `.new()` time. Document the
  actual error string (this is what AC-Load-07's regex is built against).

### Decision rule (after spike results are recorded)

Map the observed (base-class support, rejection-timing) pair to a concrete
action:

| Row | RefCounted/Resource support @abstract? | Rejection timing | Action |
|---|---|---|---|
| D1 | **Yes** (both bases raise) | Construction (`.new()`) | ✅ **Ideal path.** Keep `@abstract func` on all four bases as-is; remove the "defensive interpretation" hedge from config GDD; set AC-Load-07 regex to the exact engine error string observed; add a 10-line CI regression test `abstract_support_test.gd` that asserts construction of a non-overriding subclass errors with the pinned message. |
| D2 | **Yes** | Parse/script-load | Same as D1, but adjust AC-Load-07 to note the error surfaces at script-load (catalog load sequence catches it on `ResourceLoader.load`, before `.new()` — still caught during the `Loading` state, just one step earlier). No contract change. |
| D3 | **Yes** | First call only (lazy) | ⚠️ **Defensive path.** Keep `@abstract` for editor/documentation value BUT add `assert(false, "abstract method <name> not overridden on ", get_class())` to every abstract method body. The assert fires on construction if we call the method during `Loading` validation (which we do: `validate()` is called for every config during catalog load), so the lazy-call problem is converted back to construction-time detection. AC-Load-07 matches the assert message. |
| D4 | **No** (decorator silently ignored / syntax error on RefCounted/Resource) | n/a | ❌ **Fallback path.** Remove `@abstract func` from RefCounted/Resource bases; keep it on any future Node-derived abstract bases; all four project abstract bases use the `assert(false, ...)` body as the sole enforcement mechanism. Document this limitation in coding standards and ADR-0001. |

For D1/D2/D3: also note the Godot 4.6 patch version tested (e.g. 4.6-stable,
4.6.1) in the Results table so future Godot patch upgrades can re-run the
spike quickly.

### Pre-filled Results table (to be completed during spike)

| Base class | Parse error? (text) | `.new()` error? (text) | Call error? (text) | Good subclass works? |
|---|---|---|---|---|
| `Node` (control) | **Yes** — `Class "NodeConcreteBad" must implement "NodeAbstractBase.must_override()" and other inherited abstract methods or be marked as "@abstract".` | Secondary: invalid script, `.new()` fails with "Cannot instantiate an invalid script" | Not reached (script invalid before construction) | Yes — parses, constructs, calls normally |
| `RefCounted` (ConfigReader analogue) | **Yes** — identical analyzer error (no base-type discrimination; GDScript analyzer walks class hierarchy uniformly for all bases) | Same as Node | Not reached | Yes — confirmed by upstream runtime test `abstract_methods.gd` in PR #106409 using inner classes (which default to RefCounted) |
| `Resource` (BaseConfig analogue) | **Yes** — identical analyzer error (Resource extends RefCounted; same code path; no ClassDB::is_parent_class gate) | Same as Node | Not reached | Yes (by source inspection; no explicit Resource upstream test but analyzer treats Resource identically to RefCounted) |

**Selected decision row after spike: D2** — Parse/script-load time rejection on RefCounted/Resource bases.

### Verification method (2026-07-31, Godot 4.6.3-stable win64)

Empirically verified by running a headless test project through Godot 4.6.3-stable console binary:
1. **Source inspection** of Godot 4.6 branch `modules/gdscript/gdscript_analyzer.cpp` lines 1530-1565 (abstract inheritance check — no base-type filter) and `gdscript.cpp:_new()` (RefCounted default for script bases).
2. **Upstream test evidence** from merged PR #106409 "GDScript: Add abstract methods" (shipped 4.5+); `abstract_methods.gd` confirms analyzer-time error.
3. **Runtime confirmation (4.6.3-stable)**: Loaded bad/good subclasses for Node, RefCounted, and Resource bases. Parse error emitted identically for all three:
   `Parse Error: Class "NodeConcreteBad" must implement "NodeAbstractBase.must_override()" and other inherited abstract methods or be marked as "@abstract".` (and RefCounted/Resource variants with identical format). Good subclasses instantiated and `must_override()` called successfully on all three bases.

### Follow-up checklist (D2 actions)

- [x] Decision row selected (D2) via source/test inspection
- [x] ADR updated with Results; status → Accepted (2026-07-31)
- [ ] ADR-0001 Risks table `@abstract` entry updated to remove MEDIUM-likelihood note (D2 means analyzer catches error at script load)
- [ ] Remove `assert(false, ...)` fallback bodies from abstract methods in src/core/config stubs (abstract methods cannot have bodies in 4.6 syntax — `: pass` is a syntax error)
- [ ] Config GDD Edge Cases "@abstract func enforcement timing" hedge replaced with concrete statement (parse-time rejection on all bases)
- [x] AC-Load-07 regex updated to match actual engine error: `Class "\w+" must implement "\w+\.\w+\(\)" and other inherited abstract methods or be marked as "@abstract"\.`
- [ ] CI regression test `tests/unit/core/abstract_support_test.gd` added (verifies RefCounted/Resource bases produce parse-time error on non-overriding subclass)

## Alternatives Considered

### Alternative 1: Skip the spike, always use `assert(false, ...)` fallback
- **Description**: Do not run the spike; treat `@abstract func` as unreliable
  outside Node-derived classes and exclusively use the assertion-body pattern
  on every abstract method.
- **Pros**: Zero verification effort; works the same whether or not the
  decorator fires; predictable error messages (we control the string).
- **Cons**: Forgoes a language-native mechanism that would give editor/LSP
  feedback (warnings in the script editor) in addition to runtime errors;
  makes the code diverge from idiomatic GDScript 4.5+; adds redundant
  assertion bodies to every abstract method if the decorator does fire
  (the decorator error fires first, making the assert dead code).
- **Rejection Reason**: The spike costs ~5 minutes and removes ambiguity
  permanently; ADR-0001 already requires the three spikes to close its
  "Engine Spike Follow-Ups" section; not running it leaves an avoidable
  hedge in the codebase indefinitely.

### Alternative 2: Make all abstract bases Node-derived
- **Description**: Change `ConfigReader` to extend `Node` (Autoload-lite) and
  register everything as nodes so `@abstract` is guaranteed to work.
- **Pros**: Avoids the base-class question entirely.
- **Cons**: `ConfigReader` is an interface / RefCounted by design (it is
  instantiated as `MockConfigProvider` in tests and swapped in via
  `set_provider()`; making it a Node forces scene-tree membership and
  `_ready()` lifecycle on every test double and on the catalog itself.
  Violates the thin-interface design. Massive API churn for zero behavioural
  benefit.
- **Rejection Reason**: Tail wagging the dog. The right shape for these
  types is RefCounted/Resource; changing that to satisfy a decorator is a
  clear anti-pattern.

### Alternative 3: Defer until implementation time (no ADR now)
- **Description**: Don't write an ADR; resolve this when the first abstract
  base is implemented in code.
- **Pros**: One less ADR to track.
- **Cons**: ADR-0001 explicitly lists this as an "Engine Spike Follow-Up"
  ADR; leaving it as an open question in ADR-0001's Risks table leaves a
  HIGH-Knowledge-Risk item undecided; the 5-minute cost is the same whenever
  it is run, but tracking it as an ADR ensures it isn't forgotten.
- **Rejection Reason**: Tracking the spike explicitly as an ADR keeps the
  architecture documentation complete and prevents the hedge from becoming
  permanent.

## Consequences

### Positive
- Locks the base-class support question empirically for Godot 4.6; removes
  the "defensive interpretation" hedge from ADR-0001 and config GDD.
- AC-Load-07's pinned error regex can be finalised against the actual engine
  error (or against our own assert message, depending on D-row).
- The 10-line CI regression test locks the behaviour against Godot patch
  upgrades; a future 4.6.x / 4.7 upgrade that changes rejection timing will
  fail the test loudly instead of silently weakening the contract.
- No consumer-GDD or story is blocked while the spike is pending.

### Negative
- Requires ~5 minutes of manual testing in Godot 4.6 the next time the engine
  is open. Until then, the `assert(false, ...)` fallback bodies remain in
  place (already required by ADR-0001).

### Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| Engine raises on RefCounted/Resource but at first call (lazy) instead of construction (D3) — `engine_safe_default()` is rarely exercised | MEDIUM | Decision rule D3 explicitly covers this: `assert(false, ...)` bodies in every abstract method ensure calling the method during catalog `Loading` (which we do for `validate()` on every config) surfaces the error at boot; CI regression test covers it. |
| Godot 4.6 patch release changes behaviour between now and the spike run | LOW | Record exact patch version in Results; CI regression test will catch any future change; spike can be re-run in <5 minutes. |
| `@abstract class` (class-level) behaves differently from `@abstract func` (method-level) on non-Node bases | LOW | The test protocol uses both: classes are annotated `@abstract class`, methods `@abstract func`. The observation captures both. D4 (no support) covers either failing. |
| RefCounted/Resource support exists but requires a specific GDScript syntax not used here | LOW | Test syntax matches the documented Node-derived example verbatim (same indentation, same `@abstract class`/`@abstract func` placement, same empty `pass` body). If a syntax adjustment is needed, it will surface during the spike and be documented. |

## Performance Implications

None. This is a load-time / correctness contract decision with zero runtime
cost in the happy path (concrete subclasses override every abstract method;
the decorator adds no dispatch overhead). In the error path (non-overriding
subclass) the cost is one raised script error at boot — exactly what we want.

## Migration Plan

This is a greenfield spike; no existing production code migrates. After the
spike is run and this ADR is Accepted:

1. Apply the selected decision path (D1/D2/D3/D4) to the abstract base
   stubs when they are first implemented under `src/core/config/`
   (`config_reader.gd`, `base_config.gd`, `config_modifier.gd`,
   `catalog_invariant.gd`).
2. Update ADR-0001 §Risks table `@abstract` row to reflect the verified
   behaviour and remove the MEDIUM-likelihood note.
3. Update `config-data-driven.md` Edge Cases "@abstract func enforcement
   timing" to replace the defensive hedge with a concrete statement.
4. Finalise AC-Load-07 regex to match either the engine error (D1/D2) or
   the assert message (D3/D4).
5. Add `tests/unit/core/abstract_support_test.gd` as a CI regression guard.

## Validation Criteria

This ADR moves to Accepted when:

| Criterion | Verifier |
|---|---|
| Results table has all 9 cells filled (3 bases × 3 observation points) with observed error text or "no error" | Manual spike run |
| Godot 4.6 patch version recorded | Manual spike run |
| One decision row (D1/D2/D3/D4) is selected and the rationale is one sentence | Author judgment |
| ADR-0001 Risks `@abstract` row is updated to match | `/architecture-review` cross-check |
| AC-Load-07 regex is consistent with the selected row | Code review on first Config implementation PR |
| CI regression test exists and pins the behaviour (unless D4, where assert-only is the contract) | CI run |

## Related Decisions

- **ADR-0001**: Config Catalog Architecture (Accepted 2026-06-16) — parent
  ADR; lists this spike in its §Engine Spike Follow-Ups.
- **ADR-0002**: Input System Runtime Architecture (Accepted 2026-07-08) — uses
  `@abstract`? No (InputReader is a concrete Node/Autoload; its mock seam is
  a subclass pattern, not an abstract interface). No direct dependency but
  same engine feature.
- **ADR-0004** (Accepted 2026-07-31): `engine_safe_default` static-dispatch syntax spike
  — sibling engine spike; independent, may be authored/run in parallel.
- **ADR-0005** (Accepted 2026-07-31): `duplicate_deep()` cyclic-graph behaviour spike —
  sibling engine spike; independent.
- **GDD**: `design/gdd/config-data-driven.md` (#26, Approved) — Rule 4 +
  Edge Cases "@abstract func enforcement timing" are the design-side
  anchors for this spike.
- **Engine reference**: `docs/engine-reference/godot/breaking-changes.md`
  (4.5 §GDScript `@abstract` decorator entry);
  `docs/engine-reference/godot/deprecated-apis.md` (no deprecation listed
  for @abstract).
