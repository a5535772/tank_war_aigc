# ADR-0001: Config Catalog Architecture

## Status

**Accepted** (2026-06-16 — engine-specialist validation: APPROVE_WITH_NOTES, 5 notes incorporated, 0 blocking; user approval recorded via `/architecture-review` Phase 8).

**Amendment 2026-07-31**: Added `_test_reset()` to the ConfigCatalog public interface per Test Infrastructure GDD #27 CR-6a / TR-test-004. This is a narrow additive-only change (Decision 4 additive policy); no existing signature changes. See Decision 7.

## Date

2026-06-16

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6 (pinned 2026-02-12) |
| **Domain** | Core (Resources / Autoload / Scripting) |
| **Knowledge Risk** | **HIGH** — 4.4 / 4.5 / 4.6 are all post-LLM-cutoff (May 2025) |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`; `docs/engine-reference/godot/breaking-changes.md`; `docs/engine-reference/godot/deprecated-apis.md`; `design/gdd/config-data-driven.md` (Approved 2026-06-16); `design/gdd/systems-index.md` |
| **Post-Cutoff APIs Used** | `Resource.duplicate_deep()` (4.5+); `@abstract func` decorator (4.5+); `FileAccess.store_*` returning `bool` (4.4+, used in build-script CSV path) |
| **Verification Required** | Three engine-spike ADRs follow this one (see "ADR Dependencies → Enables"): `@abstract func` rejection-timing; `engine_safe_default` static-dispatch syntax; `duplicate_deep()` cyclic-graph behaviour. None block this ADR being Accepted because it locks the structural decisions only; spike outcomes will land as separate ADRs and revise specific call-site syntax (not the contract). |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | None (Foundation-tier; first project ADR) |
| **Enables** | Engine-spike follow-up ADRs (numbers TBD); every consumer GDD's implementation phase (Tank Movement #1, Damage Resolution #12, Resources #13, Primary Weapon #2, Charged Weapon #3, Armor Counter #4, Explosions #5, Upgrades #6, Local Co-op #7, Boss Encounter #9, Enemy AI #11, Loot #14, Camera #15, VFX #24, Audio #23, Save #22); Test Infrastructure GDD #27 (which owns Mock* implementations whose contracts are locked here) |
| **Blocks** | Test Infrastructure GDD #27 authoring (must consume the seam contracts in Decision 6 below); any consumer-system implementation story that reads config |
| **Ordering Note** | This ADR is the structural lock for `config-data-driven.md`. The three engine spikes (`@abstract func`, `engine_safe_default` dispatch, `duplicate_deep()` cyclic) are recorded as follow-up ADR placeholders in §"Engine Spike Follow-Ups"; their outcomes will revise specific call-site syntax in this ADR via amendment, not by re-litigation. Consumer GDDs may proceed once this ADR is `Accepted` even if the spike ADRs are still `Proposed`. |

## Context

### Problem Statement

The Config / Data-Driven GDD (`design/gdd/config-data-driven.md`, system #26, Approved 2026-06-16) locks the runtime contract for the catalog: 26 Core Rules, 5 Formulas (F-1 through F-5), ~54 Acceptance Criteria, and a complete Public API Surface (D.5).

The GDD intentionally defers six architecture-level decisions to this ADR because those decisions cannot be made by the design layer alone — they constrain tooling, CI, hardware reference, schema evolution, and test seam ownership. Without this ADR Accepted:

- **AC-CSV-00** is ADR-blocked (BLOCKING) — the CSV import pipeline choice is undefined.
- **AC-Budget-01** uses only the 500 ms safety cap — no warm-cache target exists because reference hardware is unspecified.
- **AC-Schema-02** is ADVISORY-gated on Save GDD #22 — but the policy for what counts as "additive" must be locked here so AC-Schema-01's manifest gate is enforceable.
- `ConfigKeys` codegen-vs-hand-authored choice (D.5 explicit hand-off).
- LKG fallback is GDD-locked as lazy-load (F-4); ADR formalises and bans eager-load.
- Mock seam interface contracts (BootHandler / Logger / six others) are sketched in D.5 but their formal interface lock and ownership handoff to GDD #27 happens here.

Three additional engine-behaviour questions (the 4.6 spikes) are scoped *out* of this ADR by design: this ADR locks the contract; spike ADRs lock the syntax that satisfies the contract.

### Constraints

- **Engine-pinned**: Godot 4.6, GDScript only (no C# or GDExtension dependency).
- **No third-party addons**: technical-preferences.md `Allowed Libraries / Addons` is empty; build-time tools may use Python via the host runtime, but runtime code is GDScript-only.
- **PC target (Steam / Epic)**: gamepad-first, but hardware spread is wide. Steam Deck Verified is a project goal (informs hardware reference choice).
- **MVP first**: the simplest path that satisfies the GDD's ACs ships now; richer tooling (live-preview hot-reload, Inspector slider UI for Feel Groups, full schema migrator) is explicitly deferred.
- **CI must run headless**: `godot --headless --quit-after 1` is the universal CI invocation; any pipeline step that needs an editor running is a CI risk.
- **Coding-standards rule (CLAUDE.md)**: gameplay values data-driven, never hardcoded — this ADR is the canonical implementation of that rule.

### Requirements

The ADR must:

1. Lock a CSV import pipeline that runs deterministically in headless CI and writes reproducible artifacts.
2. Lock a `ConfigKeys` constants-emission pipeline whose drift-detection is automated.
3. Pin reference hardware so AC-Budget-01 can produce an evidence-backed warm-cache number.
4. Lock a schema-evolution policy that AC-Schema-01 (manifest sync) and AC-Schema-02 (gap detection) can enforce, while deferring full migration to Save GDD #22.
5. Formalise lazy-load LKG fallback (GDD F-4) and ban eager-load.
6. Lock the interface contracts of every Mock* seam referenced in `config-data-driven.md` D.5 / AC-Seams-00, and hand off ownership of the implementations to Test Infrastructure GDD #27.

The ADR must NOT:

- Re-litigate `ConfigCatalog` being a Godot Autoload (Rule 22 locked at GDD layer).
- Re-litigate runtime API shape (D.5 locked at GDD layer).
- Decide engine-spike outcomes (`@abstract func` timing, `engine_safe_default` dispatch syntax, `duplicate_deep()` cyclic) — those are follow-up ADRs.

## Decision

### Decision 1 — CSV Import Pipeline

**Choice: Build-script + headless CI.**

A standalone GDScript at `tools/import/csv_to_tres.gd` is the single canonical converter. It is invoked two ways:

- **Designer-side**: `tools/import.sh` (or `.bat`) wraps `godot --headless --script tools/import/csv_to_tres.gd -- --input <csv-glob> --output <tres-dir>` so designers run one command after editing CSV.
- **CI-side**: the pre-build step in CI runs the same wrapper with `--check` (regenerate to a tempdir, byte-compare against committed `.tres` artifacts, fail on diff). This guarantees committed `.tres` artifacts are reproducible from committed `.csv` source.

**Pipeline contract:**

| Aspect | Lock |
|---|---|
| Conversion entry point | `tools/import/csv_to_tres.gd` (GDScript, headless-runnable) |
| Designer invocation | `tools/import.sh` / `.bat` — wraps `godot --headless --script ...` |
| CI invocation | Pre-build step: `tools/import.sh --check` — fails build on artifact drift |
| Conversion mode | `.csv` (source) → `.tres` (artifact). One CSV file produces exactly one `.tres` file (a list-typed config like `EnemyListConfig`). Filename mapping: `<name>.csv` → `<name>.tres` in the same directory tree under `res://config/`. |
| VCS policy | **Both `.csv` and `.tres` are committed.** `.tres` is the runtime read path (the GDD assumes `ResourceLoader` loads `.tres`). `.csv` is the human-editable source. CI's `--check` mode prevents drift. |
| Determinism | Required. Output `.tres` byte-identical across machines for identical `.csv` input. Achieved by: stable row ordering (sort by `id` per the GDD's CSV row-to-config schema mapping rule), no timestamps in output, no random IDs. The script's golden-file test (`tests/integration/config/csv_pipeline_determinism_test.gd`) runs the same input twice and asserts byte equality. |
| Headless CI guarantee | The script uses only `FileAccess`, `ResourceSaver`, and pure GDScript — no editor-only APIs (no `EditorImportPlugin`, no `EditorInterface`, no `EditorPlugin`). Wrappers `cd` to the project root (where `project.godot` lives) before invoking; running outside a Godot project context is unsupported (`res://` and `class_name` autoload resolution require it). Args after `--` are read via `OS.get_cmdline_user_args()` (not `OS.get_cmdline_args()`, which includes engine flags). Any direct `FileAccess.store_*` calls in the script must check the returned `bool` (changed from `void` in 4.4) — required to keep warnings-as-errors CI clean. |
| Schema mapping rule | Inherited from `config-data-driven.md` Edge Cases "CSV import": column names match `@export` field names exactly; `id` column required; `EnemyListConfig.rows` sorted by `id`. |
| Error handling | Strict by default (Edge Cases CSV section): missing columns, duplicate ids, type-coercion failures all abort the import with non-zero exit code. |
| Gameplay isolation | `tools/ci/check_no_gameplay_csv_loads.sh` (per AC-CSV-02) prevents gameplay code reading `.csv` files. |

**Why not `EditorImportPlugin`**: would require editor running for re-import (CI must launch editor with side effects); makes deterministic byte-identical output harder (Godot's importer adds `.import` metadata files); couples CI to editor licensing/version drift. The simpler standalone script wins on determinism and headless-friendliness.

**Why not hybrid**: building both costs DX investment we don't need. Designers running `tools/import.sh` after CSV edits is one extra step; in MVP at ~17 configs, the friction is acceptable. If designer DX becomes a bottleneck, an `EditorImportPlugin` thin wrapper can be added later that calls the same `csv_to_tres.gd` code path — no contract revision needed.

**Closes**: AC-CSV-00 (BLOCKING).

---

### Decision 2 — `ConfigKeys` Generation Pipeline

**Choice: Hand-authored, manifest-CI-grep enforced (MVP-fit).**

`src/core/config/config_keys.gd` remains a hand-authored `class_name ConfigKeys` script per `config-data-driven.md` D.5. The catalog manifest at `res://config/catalog_manifest.tres` is the source of truth for which keys exist; sync between manifest and `config_keys.gd` is enforced by:

| Check | Tool | Enforces |
|---|---|---|
| AC-API-02 (existing) | `tools/ci/check_config_keys_format.sh` | Each constant matches `^const \w+:\s*StringName\s*=\s*&"[a-z_.]+"` |
| New CI grep | `tools/ci/check_config_keys_manifest_sync.sh` | For each `CatalogEntry.key` in `catalog_manifest.tres`, an identically-named constant exists in `config_keys.gd` AND vice-versa. Failure prints both sides of the diff and exits non-zero. |

**Codegen explicitly deferred**: at MVP catalog cardinality (~17 configs per AC-Budget-00), drift cost is negligible and codegen tooling is overhead. **Re-evaluation trigger**: if catalog cardinality exceeds 30 configs OR a second drift incident is recorded in QA evidence within one release cycle, open a follow-up ADR to add `tools/codegen/gen_config_keys.gd`.

**Why not codegen now**: codegen tool would itself need writing/testing/maintenance, and the .gd file's gitignore-vs-commit decision (commit and accept "is this regenerated?" reviews; gitignore and accept first-build-after-clone friction) is a non-trivial choice. Defer until friction demands it.

**Why not deferred entirely**: AC-API-02 already requires the file exists; "deferred" would leave format unenforced.

**Closes**: D.5 hand-off ("Codegen deferred to the Config Catalog ADR").

---

### Decision 3 — Reference Hardware Spec

**Choice: Two-tier reference (TARGET + FLOOR).**

| Tier | Hardware | Role | Used For |
|---|---|---|---|
| **TARGET** | **Steam Deck OLED** — Zen 2 4C/8T 2.4–3.5 GHz, RDNA 2 1.6 GHz GPU, 16 GB LPDDR5x-6400, NVMe storage, SteamOS 3.x | Ship goal (Steam Deck Verified is a project objective per technical-preferences.md). Warm-cache budget is **measured here** before Polish phase. | F-4 warm-cache target (deferred from GDD); AC-Budget-01's evidence-backed number once measured |
| **FLOOR** | **Low-end-PC composite** — equivalent to 2026 Steam Hardware Survey ~25th-percentile: GPU ≈ GTX 1060 6GB / RX 580; CPU ≈ Ryzen 5 1600 / i5-7400; 8 GB DDR4-2400; SATA SSD; Windows 10/11 | Lower-bound CI safety. Also the reference for AC-Budget-01's 500 ms cold-cache CI cap. | `boot_budget_ms_ci_safety = 500` is anchored to FLOOR-class measurement; CI runs on cloud agents whose performance is approximately FLOOR-equivalent (no specialised perf hardware in CI). |

**Measurement protocol**:

- AC-Budget-01's 500 ms CI safety cap is the FLOOR-anchored gate (CI runs there, fails there).
- Warm-cache TARGET budget is **measured-not-stated**: when the MVP catalog is fixture-complete (per AC-Budget-00), a Steam Deck OLED is borrowed/ordered, the measurement protocol from F-4 is run, and the resulting `trimmed_mean × 1.25` becomes the warm budget. This produces a follow-up ADR amendment (or a quick-design tuning entry, depending on size) — **not** a re-litigation of this ADR's structure.
- If a Steam Deck OLED is unavailable when measurement is due, the project may substitute a Steam Deck LCD (Zen 2 4C/8T, RDNA 2, 16 GB LPDDR5-5500; the only differences from OLED are clock speeds and RAM speed, both ≤15 % delta). Any other substitution is an ADR amendment.

**Why two-tier**: Steam Deck alone bounds "the system feels good on the ship-target device" but says nothing about whether the broad PC long-tail can boot at all. FLOOR alone (CI agents) doesn't represent the gameplay device. Both bound different failure modes.

**Why not Steam Deck only**: leaves "what about a 6-year-old PC?" undefined; CI would have to either run on Steam Deck (operationally hard) or use an unspecified proxy.

**Why not defer**: AC-Budget-01's BLOCKING gate exists; without a hardware reference, "the warm-cache target is meaningless" stays open and consumer GDD authors can't reason about per-config performance budgets.

**Closes**: F-4 "Warm-cache target deferred (ADR-blocked)".

---

### Decision 4 — Schema Migration Policy for `BaseConfig.version`

**Choice: Additive-only until Save GDD #22 lands.**

The `BaseConfig.version: int` field's semantics through MVP and until Save GDD #22 is Accepted:

| Schema change | Allowed? | `version` action | Test coverage |
|---|---|---|---|
| Add a new `@export` field with declared default | YES | bump `version` by 1 | AC-Schema-01 (manifest sync gate) |
| Add a new optional sub-Resource field | YES | bump `version` by 1 | AC-Schema-01 |
| Rename a field | **NO** (until #22) | n/a | manual block in code review until #22 |
| Change a field's type | **NO** (until #22) | n/a | manual block until #22 |
| Remove a field | **NO** (until #22) | n/a | manual block until #22 |
| Re-bind a field's `@export_range` (widen / tighten) | YES | bump `version` if range tightens (could invalidate saved values) | AC-Schema-01 |

**Manifest of record**: `src/core/config/SCHEMA_VERSIONS.md` (per AC-Schema-01) is a Markdown table listing each `*Config` and its current `version: int`. The CI grep `tools/ci/check_schema_version_sync.sh` asserts every `*Config` source declares `BaseConfig.version` matching the manifest.

**AC-Schema-02 status**: stays **ADVISORY (gated on Save GDD #22)**. AC-Schema-02 verifies catalog-side handling of "saved version N, current version M, M > N+1" — that is a Save-system migration concern. The catalog reports the gap; it does not migrate. Save GDD #22 will own:

- the migrator framework (likely a pattern of `migrate_v<N>_to_v<N+1>(saved: Dictionary) -> Dictionary` hooks per `*Config`);
- the policy for what happens when a migration step is missing;
- the upgrade ladder (run migrators sequentially, not jump-version).

**Until #22**: non-additive changes are forbidden in code review. The `version` field is *informational+manifest-sync* only during MVP. Promoting AC-Schema-02 to BLOCKING is owned by Save GDD #22.

**Why not build a migrator now**: duplicates work the Save system will redo; migrator semantics depend on save-format semantics that don't exist yet (binary? JSON-encoded `.tres`? versioned snapshots?).

**Why not defer all version semantics**: AC-Schema-01 already exists and depends on `version` having meaning. Locking "additive-only" gives that AC something concrete to enforce.

**Closes**: AC-Schema-02 ADR-block resolved (status remains ADVISORY-gated-on-#22 by design).

---

### Decision 5 — LKG Fallback Policy

**Choice: Lazy-load (formalisation; eager-load banned).**

GDD F-4 states: *"LKG copies (`<config>_safe_default.tres`) are loaded **lazily**, only when a primary `.tres` fails."* This ADR formalises the rule:

| Aspect | Lock |
|---|---|
| LKG file naming | `<original_filename>_safe_default.tres` co-located with the primary `.tres` (same directory). The catalog's `lazy LKG resolver` derives the LKG path from the failing primary's path; no separate LKG manifest. |
| When loaded | Only when a primary `.tres` fails to deserialise OR fails `validate()` in `lenient_release` mode. The `Loading` state's happy path NEVER touches LKG files. |
| Boot budget framing | Happy-path boot is bounded by AC-Budget-01's 500 ms CI safety cap. Failure-path boot is bounded by `2 × happy-path budget = 1000 ms` and is acceptable as a release-mode rarity (per F-4). Eager-loading would force every boot to the failure-path budget. |
| Eager-load | **Forbidden.** A future ADR cannot reverse this without explicit supersedence; the naive "preload all LKG copies on boot" optimisation is rejected because it doubles happy-path boot for a failure case that should be vanishingly rare. CI grep `tools/ci/check_no_eager_lkg.sh` rejects any code path that opens an `_safe_default.tres` outside the lazy resolver. |
| Double-fallback | If the LKG `.tres` is also missing or corrupt, the catalog calls `<TargetClass>.engine_safe_default()` (per `config-data-driven.md` D.5 "BaseConfig extensible methods" + Edge Cases "Load-time and validation"). One CRITICAL log entry; state becomes `ReadyDegraded`. |
| State machine impact | LKG substitution does NOT prevent `Ready` (it produces `ReadyDegraded`). Per GDD state table. |

**Why not eager-load**: see "boot budget framing" above. Eager-load also doubles disk I/O on the happy path; for the MVP fixture (~17 configs), that's ~17 extra `.tres` opens for no benefit unless something fails.

**Closes**: F-4 LKG-eager-load ADR question; sets up CI grep gate.

---

### Decision 6 — Mock Seam Interface Contracts (handoff to Test Infrastructure GDD #27)

This ADR locks the **interface contracts** for every Mock* seam referenced in `config-data-driven.md` D.5 / AC-Seams-00. **Test Infrastructure GDD #27 owns the implementations.** Production code is forbidden to reference `tests/**` paths (CI grep enforces).

#### Seam roster

| Seam | Mirrors production wrapper | Owner GDD | Used by AC |
|---|---|---|---|
| `MockBootHandler` | `BootHandler` (D.5) | #27 | AC-Seams-00, AC-Load-* |
| `MockLogger` | `Logger` (D.5) | #27 | AC-Seams-00, AC-Log-* |
| `MockConfigProvider` | `ConfigReader` (D.5) | #27 | AC-Seams-01..02, every consumer-system unit test |
| `MockReloadSpy` | `ConfigCatalog.reload` observation surface | #27 | AC-Build-02 |
| `MockResourceDuplicateSpy` | `ConfigModifierEngine._deep_copy` seam | #27 | AC-Layer-01 (counts deep-vs-shallow copies) |
| `MockBuildMode` | Build-mode probe (debug/editor/release) | #27 | AC-Build-01..03 |
| `MockCatalogInvariantSpy` | `CatalogInvariant.check` observation | #27 | AC-Inv-* |

#### Interface contracts (mirror production)

These are the seam **signatures** — the obligations GDD #27's implementations must satisfy. Public observation surface is `Array[Dictionary]` per call type for record-and-replay test patterns; use of `Dictionary` here is a deliberate exception to Rule 13's no-dictionary discipline because the `*_calls` arrays are test-record observation, not gameplay state.

```gdscript
# tests/mocks/mock_boot_handler.gd  — owned by GDD #27
class_name MockBootHandler extends RefCounted
    # Mirrors BootHandler; replaces get_tree().quit() with state recording.
    var abort_called: bool = false
    var abort_reason: String = ""
    func abort(reason: String) -> void:
        abort_called = true
        abort_reason = reason

# tests/mocks/mock_logger.gd  — owned by GDD #27
class_name MockLogger extends RefCounted
    # Mirrors Logger; records to public arrays for test assertions.
    var info_calls: Array[Dictionary] = []   # [{message: String}]
    var warn_calls: Array[Dictionary] = []
    var error_calls: Array[Dictionary] = []
    func info(message: String) -> void: info_calls.append({"message": message})
    func warn(message: String) -> void: warn_calls.append({"message": message})
    func error(message: String) -> void: error_calls.append({"message": message})

# tests/mocks/mock_config_provider.gd  — owned by GDD #27
class_name MockConfigProvider extends ConfigReader
    # Implements ConfigReader (D.5 abstract class) for unit-isolation.
    var _entries: Dictionary = {}            # StringName -> BaseConfig
    var _state: int = 3                      # default = Ready
    func set_entry(key: StringName, cfg: BaseConfig) -> void: _entries[key] = cfg
    func set_state(s: int) -> void: _state = s
    func get_typed(key: StringName, expected: Script) -> BaseConfig: ...
    func get_list(key: StringName, row_expected: Script) -> Array[BaseConfig]: ...
    func has(key: StringName) -> bool: return _entries.has(key)
    func list_all() -> Array[StringName]: return _entries.keys()
    func state() -> int: return _state
    func await_ready() -> Signal: ...        # immediately-resolving signal

# tests/mocks/mock_reload_spy.gd  — owned by GDD #27
class_name MockReloadSpy extends RefCounted
    var reload_calls: Array[Dictionary] = [] # [{key: StringName, returned: bool}]

# tests/mocks/mock_resource_duplicate_spy.gd  — owned by GDD #27
class_name MockResourceDuplicateSpy extends RefCounted
    var deep_copy_count: int = 0
    var shallow_copy_count: int = 0
    func deep_copy_seam(base: BaseConfig) -> BaseConfig:
        deep_copy_count += 1
        return base.duplicate_deep()
    func shallow_copy_seam(base: BaseConfig) -> BaseConfig:
        shallow_copy_count += 1
        return base.duplicate(true)  # for negative-control tests

# tests/mocks/mock_build_mode.gd  — owned by GDD #27
class_name MockBuildMode extends RefCounted
    var mode: StringName = &"debug"          # debug | editor | release
    func is_debug() -> bool: return mode == &"debug"
    func is_editor() -> bool: return mode == &"editor"
    func is_release() -> bool: return mode == &"release"

# tests/mocks/mock_catalog_invariant_spy.gd  — owned by GDD #27
class_name MockCatalogInvariantSpy extends CatalogInvariant
    var check_calls: Array[Dictionary] = []  # [{spans: Array[StringName], errors_returned: int}]
    var fixed_errors: Array[String] = []     # if non-empty, returned by check()
    func check(reader: ConfigReader) -> Array[String]:
        check_calls.append({"spans": spans, "errors_returned": fixed_errors.size()})
        return fixed_errors
```

#### Seam wiring rules

| Rule | Lock |
|---|---|
| Production code MUST NOT reference `tests/**` mock paths | CI grep `tools/ci/check_no_test_imports_in_src.sh` rejects any `preload("res://tests/...")` or `class_name Mock*` reference in `src/**`. |
| Production seams swap via dependency injection only | `ConfigCatalog.set_provider(reader: ConfigReader)` is the only sanctioned mock-injection point at the catalog level; `ConfigModifierEngine.set_deep_copy_seam(callable)` for the modifier engine. |
| Mock implementation ownership | All seven Mock* scripts live under `tests/mocks/` and are owned by GDD #27. Their commit history is GDD-#27-driven; this ADR pins only their interface obligations. |
| Test-only assertion helpers | GDD #27 may add richer assertion helpers (e.g., `MockLogger.assert_warn_count(n: int)`) on top of these contracts. New helpers do NOT require ADR amendment; new public observation fields DO (because they expand the contract surface). |

**Why lock contracts here, not in #27**: production wrappers (`BootHandler`, `Logger`) are owned by Config; their Mock* counterparts must mirror them or the test injection breaks. Locking the mirror obligation in this ADR prevents drift across the Config / Test-Infra boundary.

**Why not lock implementations here**: GDD #27 needs design freedom on assertion helpers, fixtures, and patterns shared across the test suite. Locking implementations here couples Config to test-suite design choices.

**Closes**: AC-Seams-00 contract; sets up GDD #27 to be authored.

---

### Decision 7 — `_test_reset()` Test Seam (Additive Amendment 2026-07-31)

**Choice: Add `_test_reset()` as a narrow additive method on ConfigCatalog's public interface.**

Test Infrastructure GDD #27 (CR-6a / Q-4) requires every autoload with mutable state to implement a `_test_reset()` method that `IsolatedGutTest.before_each` calls to guarantee test isolation. ConfigCatalog owns mutable state (the loaded-configs cache, state machine, current provider reference, reload counters, catalog-invariant results) that would otherwise leak between unit tests.

**Contract:**

```gdscript
# ConfigCatalog.gd — test seam, additive per Decision 4 policy
# Called by IsolatedGutTest.before_each between unit tests.
# Production code MUST NOT call this.
func _test_reset() -> void:
    # Resets catalog to pre-load state:
    #   - Clears loaded config cache (all _entries entries dropped)
    #   - Resets state machine to Loading (tests call load_all() or set_provider() to re-init)
    #   - Restores production ConfigReader (undoes any set_provider() MockConfigProvider injection)
    #   - Clears reload counters / invariant-check results
    # Does NOT reset the static ConfigKeys constants or schema-version table (immutable after script load).
    # Does NOT emit signals; test spies re-subscribe after reset.
    pass
```

**Why this is non-breaking:** The method is purely additive (new public method name starting with `_test_`, reserved prefix for test seams per GDD #27 CR-6a). No existing API signature changes; no existing caller is affected. This is consistent with Decision 4's additive-only schema-migration policy extended to public-interface additive changes.

**Why not implement `_test_reset()` via a separate test subclass:** ConfigCatalog is an Autoload (singleton Node registered in `project.godot`); production code references it by its autoload name (`ConfigCatalog.foo()`). A test subclass would require swapping the autoload registration in test runs, which Godot's headless CI does not support cleanly. An additive method on the production class is the idiomatic pattern and matches ADR-0004's approach.

**Closes**: TR-test-004 (Q-4) for the ConfigCatalog autoload.

### Architecture Diagram

```text
                 ┌────────────────────── boot ────────────────────────────┐
                 │                                                        │
                 ▼                                                        │
        ┌────────────────────┐    @abstract func validate()               │
        │  ConfigCatalog     │◄────────────  BaseConfig (abstract)        │
        │  (Autoload, first) │       ▲                                    │
        │  extends           │       │                                    │
        │   ConfigReader     │       │ extends                            │
        │                    │       │                                    │
        │  has ConfigModifier│       │                                    │
        │      Engine (static│  TankMovementConfig, ExplosionConfig, ...  │
        │      methods only) │  EnemyListConfig (CSV-imported), ...       │
        │                    │                                            │
        │  has CatalogConfig │                                            │
        │  has BootHandler   │                                            │
        │  has Logger        │                                            │
        └─────────┬──────────┘                                            │
                  │                                                       │
   ┌──── load_all() ──────────────────────────────────────────────┐       │
   │  manifest:        catalog_manifest.tres (CatalogEntry list)  │       │
   │  primary load:    ResourceLoader.load("res://config/<x>.tres")       │
   │  validate:        per-instance + cross-config invariants     │       │
   │  failure path:    lazy LKG resolver → engine_safe_default()  │       │
   └──────────────────────────────────────────────────────────────┘       │
                                                                          │
   ┌─── consumer-side reads ─────────────────────────────────────┐        │
   │  await ConfigCatalog.await_ready()                          │        │
   │  cfg := ConfigCatalog.get_typed(ConfigKeys.X, XConfig)      │◄───────┘
   │  effective := ConfigModifierEngine.apply_layers(cfg, [...]) │
   └─────────────────────────────────────────────────────────────┘

   ┌─── tools / pipeline (build-time; no runtime touch) ─────────┐
   │  tools/import/csv_to_tres.gd                                │ (Decision 1)
   │  tools/ci/check_config_keys_format.sh           (AC-API-02) │ (Decision 2)
   │  tools/ci/check_config_keys_manifest_sync.sh                │ (Decision 2, NEW)
   │  tools/ci/check_schema_version_sync.sh         (AC-Schema-01)│(Decision 4)
   │  tools/ci/check_no_eager_lkg.sh                             │ (Decision 5, NEW)
   │  tools/ci/check_no_test_imports_in_src.sh                   │ (Decision 6, NEW)
   │  tools/ci/run_boot_budget.sh                   (AC-Budget-01)│(Decision 3)
   └─────────────────────────────────────────────────────────────┘
```

### Key Interfaces

This ADR introduces **no new runtime interfaces** — the runtime API surface is locked by `config-data-driven.md` D.5. It introduces three new tooling/CI surfaces:

1. **`tools/import/csv_to_tres.gd` CLI**:
   ```text
   godot --headless --script tools/import/csv_to_tres.gd -- \
       --input <csv-glob>           # source files
       --output <tres-dir>          # destination
       [--check]                    # regen-and-compare mode (CI)
       [--strict | --lenient]       # error-handling mode (default: --strict)
   ```
2. **`tools/ci/check_config_keys_manifest_sync.sh`**: stdout = unified diff of manifest-vs-keys; exit 0 = sync, exit 1 = drift.
3. **`tools/ci/check_no_eager_lkg.sh`**: greps `src/**` for `_safe_default\.tres` outside the lazy resolver function (`ConfigCatalog._lazy_lkg_resolve`); exit 0 if clean.

## Alternatives Considered

### Alternative 1 (CSV pipeline): `EditorImportPlugin`

- **Description**: register a custom `EditorImportPlugin` that converts `.csv` → `.tres` on save in the editor.
- **Pros**: best designer DX (auto-import on file change); idiomatic Godot.
- **Cons**: requires editor running for re-import; CI must launch editor in `--headless --quit-after` mode (works but adds 5-15 s editor-init overhead per CI run); deterministic byte-identical output is harder (Godot writes `.import` metadata files alongside); ties CI to editor licensing/version drift.
- **Rejection Reason**: determinism and headless-friendliness outweigh designer DX convenience at MVP scale (~17 configs). The hybrid path (Alternative 2 for CSV, below) leaves the door open if DX becomes a bottleneck.

### Alternative 2 (CSV pipeline): Hybrid (importer + headless CLI)

- **Description**: `EditorImportPlugin` for in-editor convenience PLUS the same conversion code exposed as a CLI for CI.
- **Pros**: best DX + deterministic CI.
- **Cons**: most code to write & maintain; two invocation paths to keep in sync; double the test surface.
- **Rejection Reason**: build-script alone is sufficient at MVP scale; the hybrid is a strict superset that can be added later without contract revision.

### Alternative 3 (ConfigKeys): Build-time codegen from manifest

- **Description**: `tools/codegen/gen_config_keys.gd` generates `config_keys.gd` from `catalog_manifest.tres`; `.gd` becomes a generated artifact.
- **Pros**: zero drift, single source of truth.
- **Cons**: codegen tool to write/test/maintain; the .gd-gitignore-vs-commit decision is non-trivial; adds a build step before any consumer can read a new config.
- **Rejection Reason**: at ~17 configs, drift cost is negligible; CI grep (`check_config_keys_manifest_sync.sh`) catches drift cheaply. Re-evaluation trigger documented in Decision 2.

### Alternative 4 (Reference hardware): Steam Deck OLED only (single tier)

- **Description**: pin Steam Deck OLED as the sole reference; no FLOOR.
- **Pros**: well-defined; ties to Steam Deck Verified ship goal.
- **Cons**: doesn't bound the long-tail of older PCs; CI agent performance has no anchor.
- **Rejection Reason**: leaves "what about a 6-year-old PC?" structurally undefined; CI's 500 ms cap becomes "a number we picked" instead of "anchored to FLOOR-class hardware".

### Alternative 5 (Schema migration): Build a Config-owned migrator now

- **Description**: `BaseConfig` gets a `migrate_from(saved: Dictionary, saved_version: int) -> Dictionary` virtual method.
- **Pros**: no design changes blocked by missing migrator.
- **Cons**: duplicates work Save GDD #22 will redo; migrator semantics depend on save-format semantics that don't exist yet.
- **Rejection Reason**: premature; additive-only is sufficient until #22 lands. Save #22 will design the canonical migrator.

### Alternative 6 (LKG): Eager-load all LKG copies on boot

- **Description**: load `_safe_default.tres` for every config during the `Loading` state regardless of primary success.
- **Pros**: failure-path is one branch instead of a re-load; no boot-time-spike on degradation.
- **Cons**: doubles happy-path I/O; failure-path is a release-rarity (LKG was designed for it); inflates AC-Budget-01 on every boot.
- **Rejection Reason**: optimising for the rare path at the cost of the common path is backwards. Banned by CI grep so future drift is prevented.

### Alternative 7 (Mock seams): Lock implementations here

- **Description**: this ADR contains the full Mock* implementation source, not just the contracts.
- **Pros**: ADR is testable on its own; no cross-ADR-#27 dependency.
- **Cons**: couples Config ADR to test-suite design choices; assertion helpers, shared fixtures, and test patterns belong to GDD #27's domain; locks them prematurely.
- **Rejection Reason**: clean separation of concerns. Config owns the production contract (BootHandler / Logger signatures); GDD #27 owns the test-side mirror's implementation and assertion ergonomics.

## Consequences

### Positive

- **Six BLOCKING ADR-blocked items unblock**: AC-CSV-00, AC-Schema-02 (advisory-gated, but contract locked), AC-Budget-01 (FLOOR anchor + TARGET measurement protocol), `ConfigKeys` codegen choice, LKG policy, mock seam contracts.
- **Consumer GDDs unblocked**: every system from §C of `config-data-driven.md` can now be authored knowing the catalog will load deterministically, validate predictably, and produce effective configs through a locked modifier pipeline.
- **Test Infrastructure GDD #27 has a complete contract handoff**: the seam roster + interface obligations are locked; #27 picks up implementations.
- **Headless CI determinism**: every step in the pipeline (CSV import, ConfigKeys sync, schema sync, no-eager-LKG, no-test-imports) runs without an editor and with deterministic output.
- **No third-party dependencies**: pure GDScript + `bash`/`sh` for CI; matches technical-preferences.md "Allowed Libraries / Addons: None".

### Negative

- **Designer DX cost (CSV)**: designers must run `tools/import.sh` after editing `.csv` source instead of getting auto-import. Mitigation: `tools/import.sh` is a one-line invocation; if friction emerges, hybrid path (importer + CLI) can be added without contract revision.
- **Reference hardware procurement**: Steam Deck OLED must be available when warm-cache measurement is due. Mitigation: Steam Deck LCD is a documented fallback (≤15 % spec delta).
- **Schema rigidity through MVP**: rename / type-change / removal of `*Config` fields is forbidden until Save GDD #22 lands. Mitigation: additive-only covers the common case; non-additive changes are infrequent and worth the design cost of waiting for #22's migrator.
- **CI grep tooling additions**: three new CI greps (`check_config_keys_manifest_sync`, `check_no_eager_lkg`, `check_no_test_imports_in_src`). Mitigation: small bash scripts; covered by positive/negative-control fixtures per the project's CI-grep convention (matches AC-CSV-02 / AC-Build-01 / AC-Build-03 patterns).

### Risks

| Risk | Likelihood | Mitigation |
|---|---|---|
| **Engine spike outcome contradicts D.5 syntax** (e.g., `Script.method_name()` static dispatch fails in 4.6, requiring `.call("...")`) | MEDIUM (HIGH risk band per Engine Compatibility) | Spike ADRs are scoped to syntax-only revisions of D.5 / this ADR's call sites. Contract (the dispatch point + obligation) is unaffected. |
| **`@abstract` decorator on `RefCounted`-derived bases** — `ConfigReader extends RefCounted`, `BaseConfig`/`ConfigModifier`/`CatalogInvariant` extending `Resource`, all use `@abstract`. The 4.5 release notes and project engine-reference best-practices doc only show `@abstract` examples on `CharacterBody3D` (Node-derived). | MEDIUM | The `@abstract func` rejection-timing spike (ADR-0002 placeholder) MUST explicitly cover `RefCounted`/`Resource` bases, not only Node-derived ones; LLM training data does not include `@abstract` at all. If the spike finds `@abstract` is Node-only in 4.6, fall back to `assert(false, "abstract")` stubs in `ConfigReader.get_typed` etc. — the contract is unchanged; only the enforcement mechanism shifts. |
| **`duplicate_deep()` cyclic-graph behaviour rejects current cycle-prevention heuristic** (depth-8 marker walk, per GDD Edge Cases) | LOW–MEDIUM | GDD already forbids cyclic config graphs as the safe stance; spike ADR will pin the final policy. Worst case: heuristic tightens. |
| **CSV golden-file determinism breaks on platform line-ending differences** | MEDIUM | `csv_to_tres.gd` writes LF-only line endings explicitly; `.gitattributes` pins `*.tres` and `*.csv` as `text eol=lf` (belt-and-suspenders — Godot's `ResourceSaver.save()` writes LF on all platforms for `.tres`, but the pin protects against future format drift). AC-CSV pipeline test asserts byte-equality across two runs. |
| **Steam Deck procurement slips past Polish-phase milestone** | LOW (project-management risk, not technical) | LCD fallback documented; if both fail, ADR amendment substitutes the closest available reference. |
| **Manifest-vs-keys grep produces false positives** (e.g., regex doesn't handle a corner case) | LOW | Positive- and negative-control fixtures under `tests/fixtures/ci/check_config_keys_manifest_sync/` per project CI-grep convention. |
| **Test-Infra GDD #27 redesigns Mock* signatures inconsistently with this ADR** | LOW | This ADR is the contract; #27 must consume it. `/architecture-review` Phase 8 will catch divergence. |

## GDD Requirements Addressed

| GDD System | Requirement | How This ADR Addresses It |
|---|---|---|
| `config-data-driven.md` (#26) | Rule 17 — CSV/TSV permitted only as authoring back-end; pipeline choice deferred to ADR | Decision 1 locks build-script + headless CI; AC-CSV-00 closed |
| `config-data-driven.md` (#26) | D.5 `ConfigKeys` codegen deferred to ADR | Decision 2 locks hand-authored + manifest-CI-grep enforcement; re-evaluation triggers documented |
| `config-data-driven.md` (#26) | F-4 warm-cache target deferred (ADR-blocked: reference hardware) | Decision 3 locks two-tier reference (Steam Deck OLED TARGET + low-end-PC FLOOR); measurement protocol pinned |
| `config-data-driven.md` (#26) | AC-Schema-02 ADR-blocked: schema migration policy | Decision 4 locks additive-only until Save GDD #22; AC-Schema-02 stays ADVISORY-gated-on-#22 by design |
| `config-data-driven.md` (#26) | F-4 LKG fallback timing — lazy vs eager | Decision 5 formalises lazy-load; eager-load banned via CI grep |
| `config-data-driven.md` (#26) | D.5 / AC-Seams-00 mock seam contracts (BootHandler, Logger, +5 others) | Decision 6 locks all seven seam interfaces; implementation handed off to GDD #27 |
| `config-data-driven.md` (#26) | Rule 22 `ConfigCatalog` autoload-list-first invariant | This ADR formalises the CI check (`tools/ci/check_autoload_first.sh`) — see "Implementation hand-off" below |
| `test-infrastructure.md` (#27) | CR-6a / Q-4 every autoload with mutable state implements `_test_reset()` called by `IsolatedGutTest.before_each` | Decision 7 (additive amendment 2026-07-31) adds `_test_reset()` to ConfigCatalog public interface; clears cache, resets state machine, restores production provider |

## Engine Spike Follow-Ups

Three engine-behaviour questions are scoped *out* of this ADR and recorded as follow-up ADR placeholders. Each is unambiguous in scope: pin the engine-side syntax/behaviour; revise the affected D.5 call site by amendment; do not re-litigate the contract.

| Spike | Scope | Affects | Contract impact |
|---|---|---|---|
| **`@abstract func` rejection-timing** | Verify Godot 4.6 raises the abstract-method error at script-load, Resource-construction, or first-call time. **Spike MUST explicitly cover `RefCounted` and `Resource` bases**, not only Node-derived classes — LLM training data does not include `@abstract` at all and 4.5 release notes show only Node-derived examples. | `BaseConfig.validate()` (Rule 4), `ConfigReader` (D.5 abstract methods), `ConfigModifier`, `CatalogInvariant` | None on contract. Affects AC-Load-07's pinned-regex-and-state-transition assertion details. If `@abstract` is Node-only in 4.6, fall back to `assert(false, "abstract")` stubs — same contract, different enforcement mechanism. |
| **`engine_safe_default` static-dispatch syntax** | Verify whether `Script.method_name()` resolves a `static func` in GDScript 4.6 OR if `expected.call("engine_safe_default")` / `expected.new().engine_safe_default()` is required. | `BaseConfig.engine_safe_default()` (D.5 BaseConfig extensible methods); LKG double-fallback path (Edge Cases) | None on contract. Affects exactly one line of catalog code. |
| **`duplicate_deep()` cyclic-graph behaviour** | Verify whether `Resource.duplicate_deep()` raises, hangs, or silently shallow-copies on cyclic Resource graphs. | `_deep_copy` seam (D.5); `BaseConfig.validate()` cycle-prevention heuristic | None on contract. Affects whether the depth-8 heuristic stays as-is or tightens. |

Each spike will produce a follow-up ADR (recommended numbers: ADR-0003, ADR-0004, ADR-0005 — assigned after the 2026-07-08 reconciliation; ADR-0002 is the Input Architecture ADR and is no longer a placeholder). This ADR (ADR-0001) does NOT block on them; consumer GDDs may proceed once this ADR is `Accepted`.

## Performance Implications

- **CPU**:
  - Build-script CSV import runs at build/CI time only; zero runtime cost.
  - CI grep tooling adds ~3 short script invocations per CI run (each <100 ms on FLOOR hardware); negligible.
  - LKG lazy-load adds zero cost on the happy path (the dominant case).
- **Memory**:
  - `catalog_manifest.tres` adds one small typed Resource at boot (~17 entries × CatalogEntry struct ≈ <1 KB).
  - LKG files are NOT pre-loaded; zero memory overhead until a primary fails.
- **Load Time**:
  - Decision 5 (lazy LKG) preserves AC-Budget-01's 500 ms CI safety cap on the happy path; failure path bounded by 1000 ms (per F-4).
  - CSV import is build-time; zero runtime load impact (only the resulting `.tres` is loaded).
  - Decision 3 (two-tier reference) doesn't change load time; it gives AC-Budget-01 measurement anchors.
- **Network**:
  - N/A. Config is local-disk only.
  - No third-party services or remote configs.

## Migration Plan

This is the first ADR; there is no prior decision to migrate from. Work to perform once `Accepted`:

1. **Tooling** (in order, can be parallelised):
   - `tools/import/csv_to_tres.gd` + `tools/import.sh`/`.bat` (Decision 1)
   - `tools/ci/check_config_keys_manifest_sync.sh` (Decision 2)
   - `tools/ci/check_no_eager_lkg.sh` (Decision 5)
   - `tools/ci/check_no_test_imports_in_src.sh` (Decision 6)
   - `tools/ci/check_autoload_first.sh` (Rule 22 formalisation; not in the 6 decisions but called out in §"GDD Requirements Addressed")
2. **Hardware**:
   - Document the FLOOR composite spec on the project's `docs/` index.
   - Schedule Steam Deck OLED procurement before Polish phase milestone.
3. **Test seams**:
   - Test Infrastructure GDD #27 authoring begins; consumes Decision 6's contract list. The seven Mock* scripts land under `tests/mocks/`.
4. **Schema**:
   - `src/core/config/SCHEMA_VERSIONS.md` initialised with each `*Config` at `version = 1`.
5. **Stale registry hygiene** (noted in session state):
   - Remove or mark `deferred` the `boot_load_budget = 200 ms` entry in `design/registry/entities.yaml` (it predates F-4's deferral).
6. **Test seam for reset (Decision 7, added 2026-07-31 amendment)**:
   - Implement `ConfigCatalog._test_reset()` per the Decision 7 contract (clear cache, reset state machine to Loading, restore production provider).
   - Implementation is additive; no existing API changes.

No production code is migrated by this ADR; consumer-system implementation stories are unblocked once it's `Accepted`.

## Validation Criteria

This ADR is validated when all of the following hold:

| Criterion | Verifier |
|---|---|
| AC-CSV-00 passes (BLOCKING ADR-blocked → BLOCKING) | `tests/integration/config/csv_pipeline_presence_test.gd` |
| AC-CSV-01..03 pass | per existing CSV ACs |
| AC-Budget-01 produces a measured warm-cache TARGET on Steam Deck OLED before Polish phase | `tools/ci/run_boot_budget.sh` — Steam Deck run logged to `production/qa/evidence/boot-budget-steamdeck-[date].md` |
| AC-Schema-01 enforces manifest sync for additive changes | `tools/ci/check_schema_version_sync.sh` |
| AC-Schema-02 stays ADVISORY-gated-on-#22 (no false BLOCKING) | sprint-status review |
| LKG eager-load attempts are rejected at CI | `tools/ci/check_no_eager_lkg.sh` positive-control fixture |
| Production code references no `tests/**` paths | `tools/ci/check_no_test_imports_in_src.sh` positive-control fixture |
| `ConfigKeys` ↔ manifest stay in sync | `tools/ci/check_config_keys_manifest_sync.sh` positive- and negative-control fixtures |
| GDD #27 authored against the seam contracts in Decision 6, with no signature drift | `/architecture-review` Phase 8 cross-check |

If any criterion fails after implementation lands and the cause is a contract gap (not a tooling bug), this ADR is amended; if the cause is an engine-spike outcome, the corresponding spike ADR amends specific call sites.

## Related Decisions

- **GDD**: `design/gdd/config-data-driven.md` (#26, Approved 2026-06-16) — the design contract this ADR implements.
- **GDD pending**: `design/gdd/test-infrastructure.md` (#27) — owns Decision 6's Mock* implementations.
- **GDD pending**: `design/gdd/save-persistence.md` (#22) — owns the schema migrator framework that lifts AC-Schema-02 from ADVISORY to BLOCKING.
- **ADR pending**: `@abstract func` rejection-timing spike (recommended **ADR-0003** — placeholder renumbered 2026-07-08; ADR-0002 is now Input Architecture).
- **ADR pending**: `engine_safe_default` static-dispatch syntax spike (recommended **ADR-0004**).
- **ADR pending**: `duplicate_deep()` cyclic-graph behaviour spike (recommended **ADR-0005**).
- **Coding standard**: `.claude/docs/coding-standards.md` "gameplay values must be data-driven" — this ADR is the canonical implementation.
- **Engine reference**: `docs/engine-reference/godot/breaking-changes.md` (4.4 / 4.5 / 4.6 sections); `docs/engine-reference/godot/deprecated-apis.md` (`duplicate_deep()` deprecation of `duplicate(true)` for nested resources).
