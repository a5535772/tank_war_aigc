# Config / Data-Driven System

> **Status**: Needs Revision — third-pass + closure patches applied (lean re-review)
> **Author**: User + Claude (`/design-system`)
> **Last Updated**: 2026-06-16
> **Last Verified**: 2026-06-16 — third revision pass + lean re-review closure (added `ModifierLayer` schema with `_source_id` propagation rule, pinned `layer_changed.affected_keys` as catalog-key payload, AC-Layer-03c compound-conflict masking case, AC-Budget-00 fixture cardinality, F-5 scale exclusive lower bound, `engine_safe_default` static-dispatch ADR annotation)
> **Implements Pillar**: Pillar 1 (高速重装), Pillar 2 (爆炸即反馈), Pillar 5 (易上手，可精通) — by making modifier outcomes deterministic, feedback tuning groupable AND bulk-tunable, and accessibility/user preferences runtime-adjustable with a guaranteed full-off path

## Summary

The Config / Data-Driven System is the project's central rule for keeping all
gameplay numbers, parameters, and reference data outside of code, in
version-controlled and Inspector-editable Godot Resources. It exists so designers
can re-tune tank handling, weapon balance, explosion feedback, enemy stats and
progression curves without recompiling — protecting the game's pillars (高速重装 /
爆炸即反馈 / 易上手可精通) from being slowed down by code changes. Players never
see this system directly, but every adjustable feel-affecting number in the game
flows through it.

> **Quick reference** — Layer: `Foundation` · Priority: `MVP` · Key deps: `None`

## Overview

The Config / Data-Driven System is the foundation layer that owns every gameplay
value the game uses at runtime — tank acceleration, primary weapon damage, charge
weapon cooldown, Duang reflection window, enemy AI tuning, drop rates, level
pacing, audio mix levels and VFX intensity. Values live in typed Godot `Resource`
files (`.tres`) on disk, are loaded once via a central catalog at game start, and
are read by gameplay systems through small typed accessor APIs. Designers and AI
agents tune the game by editing these `.tres` files in the Godot Inspector or in
plain text, never by editing scripts. The system also enforces the project's hard
rule from `CLAUDE.md`: **gameplay values must be data-driven and never
hardcoded**. By centralizing this rule into one mechanism, it gives the team a
single contract for what "config" means, a single audit trail for tuning changes,
and a single place to add validation, hot-reload and difficulty modifiers later.

## Player Fantasy

> *Indirect — players never see this system, but they experience what it makes
> possible. Config is a foundation system, so this section describes the player
> fantasy it protects rather than an interface the player directly touches.*

The player never opens a config file, but this system is what lets them feel:

- The tank's handling **stays coherent across tuning passes** because movement
  values have one canonical owner and deterministic modifier math — a movement
  upgrade never changes outcome just because it was picked before or after
  another upgrade.
- The Duang reflection window is **fair and learnable** because timing values are
  data-driven, validation catches impossible combinations, and cross-config
  invariants can compare the window against projectile speed, tank speed and
  enemy telegraphs.
- Explosions land **on the face** because hit-stop, screen shake, low-frequency
  audio and related feedback fields are bundled in named Feel Groups that
  designers tune **as a single coupled set** via a `feel_group.scale` macro
  knob — one slider scales every field in the bundle proportionally during
  modifier application (see F-5). Discovery (find every coupled knob) and
  bulk tuning (scale them together) are both delivered in MVP.
- Accessibility settings such as screen-shake intensity (including **full
  disable** for vestibular accessibility), input sensitivity, gamepad deadzone
  and audio volume can be changed by the player at runtime through a separate
  User Preferences layer. User-preference layer `Set` modifiers silently
  override designer `Set` on the same field (Rule 24) so a player can disable
  shake completely without colliding with designer-authored explosion shake
  values.

This system therefore protects the project's most tuning-sensitive pillars:
**爆炸即反馈 (Pillar 2)** and **易上手可精通 (Pillar 5)**. It also supports
**高速重装 (Pillar 1)** by ensuring movement and upgrade modifiers resolve
predictably and cheaply enough that speed/weight feel can be tuned without
breaking downstream systems.

## Designer Goals

> *This is not player fantasy; it is the experience the toolchain must give to
> designers and AI agents tuning the game.*

For the designer or AI agent doing the tuning, the system must deliver:

- *"Every number I want to tweak has exactly one canonical owner, and I can find
  it through the generated catalog index."*
- *"Turning one knob does not silently change another, unless both knobs belong
  to an explicitly named Feel Group."*
- *"If I break a value during iteration, the editor can clamp it and warn me so I
  can keep testing; CI and release validation still fail loudly when they must."*
- *"If an upgrade is capped out, I can see that it was capped instead of wondering
  why the player did not get stronger."*

This GDD no longer claims "Hades-grade polish" from data-driven values alone.
That level of polish also requires live-preview tooling (Open Question Q-6) and
will be revisited before the first polish-focused milestone. For MVP, the goal
is **safe, discoverable, deterministic, and bulk-tunable tuning** — discovery
via the Feel Groups index, bulk tuning via the `feel_group.scale` macro knob
(F-5), and per-field tuning via Inspector edits.

## Detailed Design

### Core Rules

1. **All gameplay-affecting numbers, parameters and reference data MUST live in
   external Config Resources** (`.tres`), never as literal tuning values in
   gameplay `.gd` scripts.
2. **Every gameplay value has exactly one canonical owner Config.** Other systems
   may reference that value, but MUST NOT duplicate it as an independent exported
   field. Example: if explosion hit-stop is owned by `ExplosionConfig`, VFX reads
   it from that config rather than exporting its own `hit_stop_ms`.
3. **Every Config Resource MUST extend `BaseConfig`**, which provides
   `id: StringName`, `version: int`, `validate() -> Array[String]`, and optional
   metadata used by the generated catalog index.
4. **`BaseConfig.validate()` is `@abstract func`** (Godot 4.5+). The engine
   refuses instantiation of any concrete `*Config` subclass that does not
   override `validate()`. There is no default-string return path; an
   un-overridden subclass fails at script-load / Resource-construction time and
   never reaches the catalog. `BaseConfig` itself MUST NOT be instantiated
   directly. Concrete subclasses MUST implement `_init()` with editor-safe
   defaults so the Inspector renders unsaved instances without errors.
5. **Config Resources are loaded once by `ConfigCatalog`**, the single production
   owner of catalog instances. Gameplay code reads config through a narrow
   `ConfigReader` interface rather than freely reaching into global state.
6. **Each Config has a logical name** (e.g., `"tank_movement"`,
   `"primary_weapon"`) independent from file path. Consumer code should use
   generated `ConfigKeys` constants where available rather than raw strings.
7. **All Config fields MUST use `@export` with typed declarations.** Where a
   value has a sane range, `@export_range` MUST be used for Inspector guidance;
   where a value is enumerative, `@export_enum` MUST be used.
8. **Inspector hints are not enforcement.** `@export_range` and `@export_enum`
   help designers avoid mistakes, but `validate()` is the canonical runtime and
   CI enforcement path.
9. **Validation is staged.** Field/type/range errors run first. Cross-field
   invariants run only if field validation succeeds. Catalog-level invariants run
   after all individual configs are valid.
10. **Validation has three modes:** `strict` for CI/pre-release failure,
    `clamp_and_warn` for designer/editor iteration, and `lenient_release` for
    last-known-good release fallback.
11. **Config Resources returned by the production catalog are treated as
    read-only.** Godot `Resource` does not provide true immutability for typed
    fields, so this is enforced through convention, static checks, tests and code
    review. Mutating a catalog-owned instance in gameplay is a P0 bug.
12. **Runtime-modified values use copied effective configs.** Systems that need
    upgraded, difficulty-adjusted or platform-adjusted values call the canonical
    modifier pipeline on a duplicate/cached effective config. Modifier
    application MUST NOT be recomputed every frame.
13. **`ConfigModifier` has one canonical type system.** Modifiers are typed
    Resource subclasses (`ConfigModifierAdd`, `ConfigModifierMul`,
    `ConfigModifierSet`, `ConfigModifierReplace`) or an ADR-approved equivalent.
    Ad-hoc dictionaries are forbidden.
14. **`apply_modifiers(...)` has one canonical owner.** The implementation lives
    in a dedicated `ConfigModifierEngine` (or ADR-approved equivalent), and
    consumer systems MUST NOT re-implement modifier semantics.
15. **Player-facing preferences are not designer configs.** Runtime-adjustable
    player settings (shake scale, input sensitivity, deadzone, audio volume,
    readability assists) live in `UserPreferences` and are applied as a final
    player-owned layer over designer-authored config values.
16. **Feel Groups are first-class tuning bundles.** A Feel Group names multiple
    fields that serve one experience target (e.g., explosion punch) so designers
    tune them together instead of hunting scattered knobs.
17. **CSV/TSV is permitted only as an authoring back-end for large homogeneous
    tables.** The import pipeline choice (EditorImportPlugin vs build script) is
    owned by the Config Catalog ADR; gameplay code never reads CSV directly.
18. **A debug-only namespace `debug_config` exists** (e.g., `god_mode`,
    `show_hitboxes`). Release builds MUST fail if debug config is referenced from
    non-debug code.
19. **Test seams are explicit.** Unit tests use injected `ConfigReader`,
    `MockLogger`, `MockBootHandler` and `MockClock` (or ADR-approved names), not
    production singletons mutated without cleanup.
20. **Effective config copies MUST use `Resource.duplicate_deep()`** (Godot
    4.5+). Plain `duplicate()` and `duplicate(true)` are forbidden because their
    nested-Resource semantics differ from `duplicate_deep()`.
21. **Numeric modifiers (`Add`, `Mul`) only target numeric fields.** A
    modifier-type × field-type compatibility matrix is enforced at modifier-list
    validation time: `Add` and `Mul` accept `int` / `float` / `Vector2` /
    `Vector3` / `Vector4`; `Set` accepts any `@export` type matching the target
    field's declared type (runtime type-check at `validate_modifier_list`);
    `Replace` accepts only sub-`Resource` fields. Vector field semantics are
    pinned in F-2's "Vector field semantics" subsection. Incompatible
    combinations are rejected at validation, never at runtime.
22. **`ConfigCatalog` is a Godot Autoload registered as the first entry in
    `project.godot`.** This is not deferred to ADR — Godot 4.6 has no viable
    alternative for a single-instance, signal-emitting, boot-time-loading
    service of this shape. The Config Catalog ADR formalises the CI check that
    asserts the autoload-list ordering and locks the autoload class path; it
    does not re-litigate the choice.
23. **Public API and Public Signals are enumerated in Section D.5
    "Public API Surface".** Any new method or signal added to `ConfigCatalog`,
    `ConfigReader`, `ConfigModifierEngine`, or `BaseConfig` requires updating
    that subsection; CI fails on undocumented public-API drift.
24. **User-preference layer `Set` silently overrides designer-side `Set` on
    the same field.** This is the canonical mechanism for player full-disable
    accessibility (e.g., `Set(screen_shake_amp, 0.0)` from `UserPreferences`
    must produce `effective.screen_shake_amp == 0.0`, not `effective: null`).
    The "layer Set conflict" rule (F-3, AC-Layer-03) applies only to conflicts
    between the four designer-side layers (`designer_base`, `difficulty`,
    `platform`, `run_or_upgrade`). When the `user_preference` layer emits a
    `Set` on any field, it wins unconditionally, regardless of any
    designer-side `Set` on the same field, with one INFO log entry recording
    the override. This rule encodes the project-wide invariant that the
    player's accessibility intent is the final word on player-facing values.
25. **Autoloads that read config MUST `await ConfigCatalog.await_ready()`**
    before their first `get_typed` / `has` / `list_all` call. Being first in
    the autoload list does not guarantee `ConfigCatalog` reaches `Ready`
    before downstream autoloads' `_ready()` runs (Godot multi-tick state
    machine). CI grep `tools/ci/check_autoload_await_ready.sh` enforces this
    on every autoload-registered script.
26. **`ConfigCatalog` registers on Godot 4.6 as a script-rooted Autoload**
    (`*ConfigCatalog="res://src/core/config/config_catalog.gd"`), not a
    scene-rooted Autoload. This makes the autoload entry trivially
    grep-able and avoids `_ready()` ordering interactions with child nodes.

### States and Transitions

The Config system has a small, deterministic lifecycle:

| State | Entry Condition | Exit Condition | Behavior |
|-------|----------------|----------------|----------|
| `Uninitialized` | Engine boot | `ConfigCatalog._ready()` runs | No config available; any read raises |
| `Loading` | `_ready()` begins | All configs loaded + validated | Configs being deserialized into memory |
| `ValidationFailed` | Any `validate()` returns errors during Loading while in `strict` mode | Test/CI/pre-release boot aborts through `BootHandler`; release uses fallback path | Errors logged; catalog does **not** enter `Ready` |
| `Ready` | All loads + validations succeed | Never (until app shutdown) | Configs available read-only via `ConfigCatalog.get(name)` |
| `ReadyDegraded` | `lenient_release` mode with one or more validation failures | Never (until shutdown) | Failed configs replaced by LKG or engine-safe defaults; warning logged once |

There are no other production transitions. Designer-authored Configs are **never hot-reloaded mid-game in release builds**. Player-owned `UserPreferences` are runtime-mutable and applied as a separate layer; they do not mutate catalog-owned Config instances.

### Interactions with Other Systems

| System | Direction | Interface |
|--------|-----------|-----------|
| **Tank Movement (#1)** | reads from Config | reads `tank_movement: TankMovementConfig` (acceleration, max_speed, drift_factor, brake_rate, etc.) |
| **Damage Resolution (#12)** | reads from Config | reads `damage_resolution: DamageResolutionConfig` (formulas, caps, crit rules) |
| **Resources (#13)** | reads from Config | reads `resources: ResourcesConfig` (max_ammo, max_charge, regen rates, refill amounts on Duang) |
| **Primary Weapon (#2)** | reads from Config | reads `weapons.primary[id]: PrimaryWeaponConfig` (damage, fire_rate, reload, projectile speed) |
| **Charged Weapon (#3)** | reads from Config | reads `weapons.charged[id]: ChargedWeaponConfig` (charge_time, damage, AoE radius) |
| **Armor Counter / Duang (#4)** | reads from Config | reads `armor_counter: ArmorCounterConfig` (judgment_window_ms, reflect_damage_multiplier, refund_amounts) |
| **Explosions (#5)** | reads from Config | reads `explosions: ExplosionConfig` (radius_curves, knockback, hit_stop_ms, screen_shake) |
| **Upgrades (#6)** | reads from Config | reads `upgrade_pool: UpgradeListConfig` (modifier definitions; data-driven upgrades) |
| **Enemy AI (#11)** | reads from Config | reads `enemies: EnemyListConfig`, `bosses: BossListConfig` (stats, behaviour params, drop tables) |
| **Boss Encounter (#9)** | reads from Config | reads `bosses[id]: BossConfig` (phases, weak points, processing windows) |
| **Loot / Pickups (#14)** | reads from Config | reads `drop_tables: DropTableConfig` (rarity weights, refill amounts) |
| **Local Co-op (#7)** | reads from Config | reads `co_op: CoOpConfig` (camera bounds, resource sharing rules, revive timing) |
| **Camera (#15)** | reads from Config | reads `camera: CameraConfig` (smoothing, zoom_range, multi-player bounds) |
| **VFX (#24)** | reads from Config | reads `vfx: VFXConfig` (particle density caps, shader/VFX intensity); reads explosion-owned hit-stop/shake through the Explosion Feel Group contract |
| **Audio Feedback (#23)** | reads from Config | reads `audio_mix: AudioMixConfig` (bus levels, ducking, priority) |
| **Save / Persistence (#22)** | reads from Config | reads structural config to know what fields to serialize; does NOT write Config |
| **Test Infrastructure (#27)** | substitutes Config | tests inject `MockConfigProvider` to isolate units under test |

> No system **writes** to Config at runtime. Tools (Inspector, dev hot-reload)
> may write at edit time only. This invariant is what makes Config safe to
> share across systems without locking or duplication.

### Public API Surface

This subsection enumerates every public method, signal, seam, and supporting
type. Per Rule 23, adding to this surface requires updating this subsection.

#### Class relationship

```text
ConfigReader (@abstract class_name extends RefCounted)
    │
    ├─ ConfigCatalog (extends ConfigReader; production singleton, Autoload)
    │      └─ has-a ConfigModifierEngine  (single canonical owner of F-2 / F-3)
    │      └─ has-a CatalogConfig         (its own bootstrap config)
    │      └─ has-a BootHandler           (slim production wrapper; see below)
    │      └─ has-a Logger                (slim production wrapper; see below)
    │      └─ field _provider: ConfigReader = self
    │             (read methods route through _provider; lifecycle methods
    │              operate on self directly. set_provider(mock) swaps _provider
    │              only — production catalog state is untouched.)
    │
    └─ MockConfigProvider (extends ConfigReader; test double in tests/**)

ConfigModifier (@abstract class_name extends Resource)
    ├─ ConfigModifierAdd
    ├─ ConfigModifierMul
    ├─ ConfigModifierSet
    └─ ConfigModifierReplace

CatalogInvariant (@abstract class_name extends Resource)
    └─ concrete subclass per invariant (e.g., DuangVsProjectileInvariant)
       — each subclass overrides check(reader) -> Array[String]
```

`ConfigReader` is an `@abstract class_name ConfigReader extends RefCounted`
with five abstract methods (`get_typed`, `has`, `list_all`, `state`,
`await_ready`). GDScript 4.6 does not have an `interface` keyword — abstract
class is the canonical substitute. Both `ConfigCatalog` and
`MockConfigProvider` extend it; `set_provider(reader: ConfigReader)` is
statically type-checked.

`ConfigCatalog.set_provider(reader: ConfigReader) -> void` swaps the active
reader. Production code MUST NOT call `set_provider`; CI greps `set_provider`
references outside `tests/**/` and fails on direct hits (indirect routing
through wrappers is detected at code review per AC-Seams-02).

#### `ConfigReader` interface (consumer-facing)

| Method | Signature | Legal states | Behavior |
|--------|-----------|--------------|----------|
| `get_typed` | `get_typed(key: StringName, expected: Script) -> BaseConfig` | `Ready`, `ReadyDegraded` | Canonical typed read. Returns the catalog instance whose `class_name` matches `expected`; rejects mismatch with `null` + logged error. Pre-`Ready` calls are a `BootHandler` ordering error. |
| `get_list` | `get_list(key: StringName, row_expected: Script) -> Array[BaseConfig]` | `Ready`, `ReadyDegraded` | Returns the rows of a list-typed config (e.g., `EnemyListConfig.rows`); each row's class must match `row_expected`. Used by catalog invariants that iterate enumerated content (AC-Inv-03). Returns empty array for non-list keys; errors on type mismatch. |
| `has` | `has(key: StringName) -> bool` | `Ready`, `ReadyDegraded` | Non-throwing existence check. |
| `list_all` | `list_all() -> Array[StringName]` | `Ready`, `ReadyDegraded` | All registered logical names. |
| `state` | `state() -> CatalogState` | any | Current state-machine value. |
| `await_ready` | `await_ready() -> Signal` | any | Returns a `Signal` that resolves at `Ready` / `ReadyDegraded`. **If state is already terminal**, the implementation calls `call_deferred("emit_signal", "ready_completed", _last_degraded, _last_keys)` so awaiters resolve within one frame instead of hanging on a signal that already fired. Late consumers (post-boot scenes) MUST be safe. |

`ConfigKeys` constants (Rule 6) are passed as `key`. Untyped reads (`get(key)`)
are NOT part of the contract — `get_typed` is canonical.

**Consumer call-site boilerplate (acknowledged):** GDScript 4.6 lacks generics,
so every consumer site reads:

```gdscript
var cfg := ConfigCatalog.get_typed(ConfigKeys.TANK_MOVEMENT, TankMovementConfig) as TankMovementConfig
if cfg == null:
    return  # error already logged; degraded path
```

A generated typed-accessor pattern (`ConfigCatalog.tank_movement -> TankMovementConfig`)
is deferred to the Config Catalog ADR's codegen subsection. Until then, accept
the verbosity. Consumer GDD authors should expect this pattern at every read site.

#### `ConfigCatalog` lifecycle methods (production-only)

| Method | Signature | Behavior |
|--------|-----------|----------|
| `load_all` | `load_all() -> bool` | Idempotent. First call drives `Uninitialized → Loading → Ready`/`ReadyDegraded`/`ValidationFailed`. Subsequent calls return `true` immediately and emit no extra signals. |
| `reload` | `reload(key: StringName) -> bool` | Editor/debug only. Re-loads one config and re-runs catalog invariants involving it. Release builds return `false`, emit one error, leave state unchanged (AC-Build-02). In MVP, `reload` is callable only programmatically (e.g., from a debug console or `EditorPlugin` script). The live-preview filewatch hook is deferred to Q-6. |
| `set_provider` | `set_provider(reader: ConfigReader) -> void` | Test seam only. Swap active `_provider` field; production catalog state untouched. CI rejects production references. `set_provider(null)` (or `reset_provider()`) restores `_provider = self`. |

#### `BootHandler` (Config-owned production wrapper)

`BootHandler` is owned by Config and lives at `src/core/config/boot_handler.gd`
as `class_name BootHandler extends RefCounted`. It is a thin abort/recovery
indirection so tests can swap behavior without `OS.crash`-style hard exits.

| Method | Signature | Behavior |
|--------|-----------|----------|
| `abort` | `abort(reason: String) -> void` | Production: logs `CRITICAL` and calls `get_tree().quit(1)`. Tests: substituted by `MockBootHandler` which sets `abort_called = true; abort_reason = reason` and does not exit. |

`MockBootHandler` mirrors this surface (`abort_called: bool`,
`abort_reason: String`) and is owned by Test Infrastructure (#27) per AC-Seams-00.

#### `Logger` (Config-owned production wrapper)

`Logger` is owned by Config and lives at `src/core/config/logger.gd` as
`class_name Logger extends RefCounted`. It wraps Godot's natives so tests can
intercept without monkey-patching.

| Method | Signature | Behavior |
|--------|-----------|----------|
| `info` | `info(message: String) -> void` | Production: `print(message)`. Tests: `MockLogger` records to `info_calls: Array[Dictionary]`. |
| `warn` | `warn(message: String) -> void` | Production: `push_warning(message)`. Tests: `MockLogger.warn_calls`. |
| `error` | `error(message: String) -> void` | Production: `push_error(message)`. Tests: `MockLogger.error_calls`. |

`MockLogger` mirrors this surface and is owned by Test Infrastructure (#27)
per AC-Seams-00.

#### Public signals

| Signal | Payload | Emitting transition | Idempotency |
|--------|---------|---------------------|-------------|
| `state_changed` | `(old: int, new: int)` (`CatalogState` enum: 0=Uninitialized, 1=Loading, 2=ValidationFailed, 3=Ready, 4=ReadyDegraded — order is part of the public contract) | every state transition | exactly once per transition |
| `ready_completed` | `(degraded: bool, degraded_keys: Array[StringName])` | `Loading → Ready` (degraded=false, keys=[]) AND `Loading → ReadyDegraded` (degraded=true, keys=failed configs) | exactly once per `load_all()` invocation; **plus** one deferred re-emit when a late caller invokes `await_ready()` after state is already terminal (per `await_ready` row above) |
| `validation_failed` | `(errors: Array[String])` | `Loading → ValidationFailed` (strict mode only) | exactly once per `load_all()` invocation |
| `layer_changed` | `(layer_id: StringName, affected_keys: Array[StringName])` where `affected_keys` are **catalog config keys** (e.g., `[&"explosions", &"controls"]`) — NOT field names. Consumers cache `effective_cfg` keyed on the catalog key they read; invalidation triggers when their key appears in `affected_keys`. The owning system aggregates field-level changes into the union of catalog keys those fields belong to before emitting. | Whenever a modifier-layer-owning system (UserPreferences, DifficultyManager, UpgradeManager, PlatformProfile) mutates its layer | once per discrete layer change; consumers caching `effective_cfg` invalidate when `affected_keys` overlaps their config's key |
| `config_changed` (debug-only) | `(key: StringName)` | `reload(key)` succeeds in editor/debug; never in release | one per successful reload |

`ready_completed` always fires for both `Ready` and `ReadyDegraded` so
`await catalog.await_ready()` resolves in both — degraded callers inspect
`degraded` in the payload.

#### `ConfigModifier` subclass schemas

All four `ConfigModifier` subclasses extend `@abstract class_name ConfigModifier extends Resource`.
Common field on the base: `target_field: StringName`.

```gdscript
ConfigModifier (abstract base):
    @export var target_field: StringName
    # Engine-populated identity fields (NOT author-facing — see ModifierLayer below):
    var modifier_uid: int           # stable per-instance UID; assigned at construction
    var _source_id: StringName      # stamped from parent ModifierLayer at flatten time

ConfigModifierAdd:
    @export var delta: float

ConfigModifierMul:
    @export var factor: float
    @export var allow_signed: bool = false  # opt-in for signed-range fields per F-2

ConfigModifierSet:
    @export var value: Variant  # GDScript 4.6: must be Variant; runtime
                                # type-check against target field's declared
                                # type at validate_modifier_list (AC-Mod-10)

ConfigModifierReplace:
    @export var value: Resource
    @export var shared: bool = false  # if true, retains reference;
                                      # CI requires non-trivial rationale comment
```

#### `ModifierLayer` schema (canonical owner of `source_id`)

`ModifierLayer` is a typed Resource that wraps a list of `ConfigModifier` with
the layer's identity. It is the canonical home of `source_id` — modifier
authors never set source_id manually; the engine stamps it at flatten time.

```gdscript
class_name ModifierLayer extends Resource:
    @export var id: StringName               # layer id, e.g. &"designer_base",
                                             # &"difficulty", &"platform",
                                             # &"run_or_upgrade", &"user_preference"
    @export var modifiers: Array[ConfigModifier] = []
```

**`source_id` propagation rule (locked):** `ConfigModifierEngine.apply_layers`
iterates each `ModifierLayer` in the input array and, before flattening into
the merged modifier list, stamps each modifier's `_source_id` field with its
parent layer's `id`. After flatten, every modifier carries the id of the
layer that emitted it. This is what F-2's deterministic sort tiebreaker
(`(source_id ASC, target_field ASC, modifier_uid ASC)`) and F-3's
`FailedField.sources` enumeration rely on — both populate from `_source_id`.
Modifiers passed directly to `ConfigModifierEngine.apply` (single-list, no
layers) carry `_source_id = &""` and do not participate in cross-layer
conflict detection.

The five canonical layer ids correspond to F-3's layer table: `&"designer_base"`,
`&"difficulty"`, `&"platform"`, `&"run_or_upgrade"`, `&"user_preference"`.
The Rule 24 user-pref override path tests `_source_id == &"user_preference"`
explicitly. AC-Layer-03a fixture's `sources` array is populated from
`_source_id`; AC-Mod-05b's `source_id` tagging is populated by constructing
each modifier inside its `ModifierLayer.modifiers` array (no per-modifier
manual source_id assignment).

#### `ApplyResult` / `FailedField` typed Resources

`ApplyResult` and `FailedField` are typed Resources, not ad-hoc dictionaries
(consistent with Rule 13's no-dictionary discipline):

```gdscript
class_name FailedField extends Resource:
    @export var field: StringName
    @export var reason: StringName  # &"non_finite" / &"underflow" / &"layer_set_conflict" /
                                    # &"unknown_field" / &"type_mismatch"
    @export var sources: Array[StringName] = []  # layer/source ids when applicable

class_name ApplyResult extends Resource:
    @export var effective: BaseConfig          # null on failure; else duplicate_deep copy
    @export var clamped_fields: Array[StringName] = []
    @export var failed_fields: Array[FailedField] = []
```

#### `ConfigModifierEngine` API (single canonical owner of F-2 / F-3)

`ConfigModifierEngine` is `class_name ConfigModifierEngine extends RefCounted`
declaring only `static func` methods. Production code calls these as
`ConfigModifierEngine.apply(...)`. Instantiation is discouraged by convention
but not engine-prevented (GDScript has no `final`); CI grep
`tools/ci/check_modifier_engine_stateless.sh` rejects any non-static `var`
declaration in the engine source file. The engine is **mode-blind by
contract** — it MUST NOT reach into the `ConfigCatalog` singleton; CI grep
asserts zero `ConfigCatalog` references in the engine source.

| Method | Signature | Behavior |
|--------|-----------|----------|
| `apply` | `apply(base: BaseConfig, modifiers: Array[ConfigModifier]) -> ApplyResult` | Implements F-2 on a single modifier list. Calls `_deep_copy(base)` (the seam wrapper around `Resource.duplicate_deep()`) exactly once per non-failure call. |
| `apply_layers` | `apply_layers(base: BaseConfig, layers: Array[ModifierLayer]) -> ApplyResult` | Implements F-3 (merged-once strategy: stamps each modifier's `_source_id` from its parent `ModifierLayer.id`, flattens all layers into one modifier list, calls `apply` once → exactly one `_deep_copy`). Resolves user_preference Set precedence per Rule 24 before merge by inspecting `_source_id`. |
| `validate_modifier_list` | `validate_modifier_list(target: Script, modifiers: Array[ConfigModifier]) -> Array[String]` | Pre-flight type-compatibility + duplicate-Set + Set-type-match + `Mul(0)` + 64-cap checks (Rules 13, 21, 24). |
| `_deep_copy` | `static _deep_copy(base: BaseConfig) -> BaseConfig` | Production: `return base.duplicate_deep()`. Test seam: `MockResourceDuplicateSpy` substitutes via `set_deep_copy_seam(callable)` to count invocations and verify deep-vs-shallow semantics (AC-Layer-01). |

Callers MUST construct typed arrays explicitly — inline literals decay to
`Array[Variant]` in 4.6:

```gdscript
var mods: Array[ConfigModifier] = []
mods.append(ConfigModifierAdd.new())  # populate fields after construction
ConfigModifierEngine.apply(base, mods)  # Inline `[m1, m2]` will fail type-check.
```

#### `BaseConfig` extensible methods

| Method | Signature | Override required? |
|--------|-----------|--------------------|
| `validate` | `validate() -> Array[String]` | YES (`@abstract func` per Rule 4 — see Edge Cases for exact engine rejection-timing semantics) |
| `engine_safe_default` | `static engine_safe_default() -> <ConcreteSubclass>` | YES — concrete subclasses MUST provide hand-tuned safe values (NOT zeros) so `lenient_release` double-fallback path produces a playable game (Edge Cases). The return type is the concrete subclass type; GDScript 4.6 has no `Self` keyword. The catalog dispatches polymorphically via the `expected: Script` argument already passed to `get_typed`: `var inst = expected.engine_safe_default()`. **Static-dispatch syntax pending engine spike** — whether `Script.method_name()` resolves a `static func` directly in GDScript 4.6 (vs. requiring `expected.call("engine_safe_default")` or `expected.new().engine_safe_default()`-with-non-static fallback) is pinned by the Config Catalog ADR's engine spike alongside the `@abstract func` rejection-timing spike. The catalog-side contract (the dispatch point and the playable-default obligation) is locked here; the literal call syntax may shift one line based on spike output. |

#### `ConfigKeys` generation (MVP)

`ConfigKeys` is a hand-authored `class_name` script at
`src/core/config/config_keys.gd`. Each key follows the pattern:

```gdscript
class_name ConfigKeys
const TANK_MOVEMENT: StringName = &"tank_movement"
const PRIMARY_WEAPON: StringName = &"primary_weapon"
# ...
```

The leading `&` makes the literal a `StringName` allocated once at script-load
(avoiding per-call hashtable inserts). CI grep
`tools/ci/check_config_keys_format.sh` rejects any constant not matching
`^const \w+:\s*StringName\s*=\s*&"[a-z_.]+"`. Sync with the catalog manifest is
enforced by AC-API-02. Codegen (auto-generation from the manifest) is deferred
to the Config Catalog ADR.

**Manifest source of truth.** `res://config/catalog_manifest.tres` is the
hand-authored manifest enumerating every catalog entry as a `CatalogEntry`
typed Resource (`key: StringName`, `script_path: String`, `tres_path: String`).
The catalog uses this manifest to drive `load_all()` AND to support the
`engine_safe_default` polymorphic dispatch (it provides the `key → Script`
registry).

#### Catalog invariants (declared on `CatalogConfig`)

| Method | Signature | Behavior |
|--------|-----------|----------|
| `catalog_invariants` | `static catalog_invariants() -> Array[CatalogInvariant]` | Declares cross-config invariants. Each `CatalogInvariant` is a concrete subclass with `id: StringName`, `spans: Array[StringName]` (the keys it touches), and `check(reader: ConfigReader) -> Array[String]` overridden per subclass. Invariants run after every individual config validates (F-1, see categories taxonomy below). |

Adding a new invariant requires (a) authoring a new `CatalogInvariant`
subclass, (b) appending its `.new()` to `catalog_invariants()`. Runtime
registration is not supported — invariants encode safety properties, not
designer-tunable rules. The static-only registration is intentional.

`static func catalog_invariants() -> Array[CatalogInvariant]` returning an
empty list MUST cast: `return [] as Array[CatalogInvariant]` to avoid 4.6
typed-array decay.

## Formulas

> Config / Data-Driven does **not** own gameplay formulas (damage, charge, drop
> chance, etc.). Those formulas live in the GDDs of the systems that own them.
> This GDD owns structural formulas that move designer-authored values into safe,
> deterministic runtime values.

### F-1. Staged Validation Composition

Validation is staged so invariants never run against nonsensical field values.

```text
field_errors(cfg) = ordered field/type/range errors in declaration order

if field_errors(cfg) is not empty:
    validate(cfg) = field_errors(cfg)
else:
    validate(cfg) = invariant_errors(cfg)

catalog_validate(catalog) =
    concat(validate(cfg) for cfg in catalog)
    + catalog_invariant_errors(catalog)  # only if every cfg is individually valid
```

| Variable | Type | Range | Description |
|----------|------|-------|-------------|
| `cfg` | `BaseConfig` | any subclass instance | The Config being validated |
| `field_errors` | `Array[String]` | `0 ≤ size ≤ #fields(cfg)` | Type/range/enum/null errors in deterministic field order |
| `invariant_errors` | `Array[String]` | `0 ≤ size ≤ #invariants(cfg)` | Cross-field errors inside one config |
| `catalog_invariant_errors` | `Array[String]` | finite | Cross-config errors, e.g. timing windows vs projectile speeds |
| Output | `Array[String]` | finite | Empty array means valid |

**Example (TankMovementConfig)**
- Fields: `acceleration ∈ [0, 5000]`, `brake_rate ∈ [0, 5000]`.
- Invariant: `brake_rate ≥ acceleration * 0.5`.
- Worked valid-field / invalid-invariant case: `acceleration = 4000`,
  `brake_rate = 1000` → field errors `[]`; invariant fails because
  `1000 < 4000 * 0.5`; result:
  `["brake_rate must be at least 50% of acceleration"]`.
- Worked field-error case: `acceleration = 6000` → result:
  `["acceleration must be in [0, 5000]"]`. The brake-rate invariant is skipped
  because field validation already failed.

**Staging granularity (cross-config):** the staging rule is **per-config**.
A field error in `TankMovementConfig` does NOT prevent `ResourcesConfig` from
running its own invariant stage. The catalog invariant stage (the third
stage in `catalog_validate`) is the only one skipped when ANY individual
config has a field error anywhere — this is what AC-Inv-04 verifies. AC-Inv-05
verifies the per-config independence: when one config has a field error, the
*per-config* invariant stages of other clean configs still run.

**`CatalogConfig` self-validation (chicken-and-egg):** `CatalogConfig` is
itself a `BaseConfig` subclass and must `validate()`. It is validated under
hardcoded `strict` mode using bootstrap defaults (Section "Tuning Knobs →
Source of truth") for any catalog knobs it consults. If `CatalogConfig`
itself fails to validate, the catalog enters `ValidationFailed` immediately
and per-config validation never runs (no invariants execute, no `Ready`).
This is the only literal-default exception, justified because Config cannot
depend on Config to validate Config.

### F-1.1 Cross-config invariant categories (taxonomy)

Catalog invariants must be O(N) over catalog size (or O(N log N) via hash
lookup); quadratic invariants require an explicit ADR exception. The
following are the expected categories downstream GDD authors should declare
as they recognize the need. Each category is illustrated with one stub
example and its Big-O class:

| Category | Pattern | Example | Cost class |
|----------|---------|---------|-----------|
| **Timing-vs-projectile** | timing windows must accommodate projectile travel | `armor_counter.judgment_window_ms ≥ k × min(weapons.primary[*].projectile_travel_ms)` | O(W) where W = weapon count (single pass with running min) |
| **Boss-pacing** | per-phase HP / processing-window monotonicity | `bosses[*].phases[i].hp_max ≤ 1.5 × phases[i-1].hp_max`; `processing_window_ms ≥ player_charge_time_ms / 2` | O(B × P) where B = boss count, P = avg phases — typically tiny |
| **Weapon-vs-armor coverage** | every armor type has at least one viable weapon | for each `armor_kind` in enemies, ∃ weapon w in primaries: `w.damage_kind` ∈ armor's allowed counters | O(E + W) via hash sets |
| **Player-vs-enemy speed** | enemy chase speed bounded relative to player tank | `max(enemies[*].chase_speed) ≤ tank_movement.max_speed × 0.95` | O(E) |
| **Drop-table coverage** | every rarity tier has a non-empty pool; pity timer ≤ session length | `len(drop_tables[rarity].entries) ≥ 1` for each rarity in enum; `drop_tables.pity_timer_ms ≤ level_progression.target_session_ms` | O(R + 1) |
| **Co-op symmetry** | per-player resource/respawn bounds are equal across players | `co_op.player_resource_share == "equal" → ∀ p: resources.starting_pool[p] == resources.starting_pool[0]` | O(P) |
| **Resource sink/faucet** | refill on Duang × judgment frequency ≥ ammo consumption rate × combat duration | sustained-combat closure check across `armor_counter`, `resources`, and a typical encounter | O(1) for direct math; O(E) if averaging across encounter list |
| **Referential integrity** | every id referenced by name resolves to a real config | `upgrades[*].weapon_id` references actual `weapons.primary[id]` or `weapons.charged[id]` | O(U + W) via hash set of valid ids |

These are advisory authoring guidance, not mandatory checks. Each category's
invariant lives on the GDD that owns the cross-cutting concern (e.g.,
boss-pacing invariants on the Boss Encounter GDD; Duang-vs-projectile on the
Armor Counter GDD). The `CatalogInvariant` subclass implementing each lives
under `src/core/config/invariants/`.

**Optimization recipe:** when a naive invariant looks O(N×M), build a hash
set of valid keys/ids in one pass (O(N)) and check membership in the second
pass (O(M)) → O(N+M) total. This is the standard pattern for referential
integrity invariants.

### F-2. Deterministic Modifier Application

Modifier application is deterministic and independent of pickup/order insertion.
Consumers MUST use the canonical modifier engine
(`ConfigModifierEngine.apply(...)`).

```text
# Numeric scalar fields (Add / Mul / Set):
base_value     = Set.value if any Set targets field else cfg[field]
flat_sum       = 0 if no Add modifiers else Σ modifier.delta for Add(field)
mul_product    = 1 if no Mul modifiers else Π modifier.factor for Mul(field)
pre_clamp      = (base_value + flat_sum) * mul_product
final_value    = clamp(pre_clamp, range(field))

# Sub-resource fields (Replace):
final_subres   = duplicate_deep(Replace.value) if Replace.shared == false
                 else Replace.value (shared reference, requires explicit flag)

# Composition order across all four modifier types on the same field:
1. Set establishes base_value (multiple Sets without priority rule = invalid)
2. Add accumulates onto base_value
3. Mul scales the (base + Σ Add) sum
4. Replace operates only on sub-Resource fields, after all scalar work
```

**Identity rules (must be stated explicitly):**

- `flat_sum = 0` when no `Add` modifiers target the field (additive identity).
- `mul_product = 1` when no `Mul` modifiers target the field (multiplicative
  identity). An empty modifier list returns a `duplicate_deep()` of `base` with
  empty `clamped_fields` — verified by AC-Mut-02.

**Forbidden modifier values (rejected at modifier-list validation, Rule 21 +
`validate_modifier_list`):**

- `ConfigModifierMul.factor == 0` is forbidden — silent zero collapse is too
  easy to author by accident. Use `ConfigModifierSet(field, 0)` if zero is the
  intended outcome.
- `ConfigModifierMul` on a signed-range field (`range(field).min < 0`) is
  forbidden by default; opt in with explicit `allow_signed: true` flag and a
  rationale comment in the modifier definition.
- `Set` on the same field by two modifiers within the same layer (or across
  designer-side layers) without a declared priority rule is invalid (Rule 13).
  **Exception (Rule 24):** a `Set` from the `user_preference` layer silently
  overrides any designer-side `Set` on the same field with one INFO log entry;
  this is not a conflict and produces a non-null `effective`.
- `Set` with a `value` whose runtime type does not match the target field's
  declared type is invalid (rejected with error matching pinned regex
  `^Set type mismatch on (\w+): expected (\w+), got (\w+)$`). This is a runtime
  type-check at `validate_modifier_list` because `ConfigModifierSet.value` must
  be `Variant` (GDScript 4.6 has no generics).

**Vector field semantics (Rule 21, F-2):**

`Mul`, `Add`, `Set`, and `Replace` interact with `Vector2` / `Vector3` /
`Vector4` typed fields per these rules:

| Modifier shape | Semantics |
|----------------|-----------|
| `Mul(field: Vector*, factor: float)` | Component-wise scalar broadcast: every component multiplied by `factor`. |
| `Mul(field: Vector*, factor: Vector*)` | Component-wise per-component multiply. Dimensions must match. |
| `Mul(field: Vector*, factor: int)` | Coerced to `float` → scalar broadcast. |
| `Add(field: Vector*, delta: Vector*)` | Component-wise add. Dimensions must match; mismatch rejected. |
| `Add(field: Vector*, delta: scalar)` | **Forbidden** at `validate_modifier_list` — ambiguous; use `Vector*(scalar, scalar, ...)` explicitly. |
| `Set(field: Vector*, value: Vector*)` | Same-dimension overwrite. |
| `clamp(Vector*, range)` | `range` is `(min: Vector*, max: Vector*)`; component-wise clamp. Each Vector* field requiring clamp MUST declare a `range_min` and `range_max` of the same Vector* type via `@export` (no `@export_range` on Vector fields — Godot does not parse Vector ranges from `@export_range`). |

`Mul` on `Vector*` fields with `factor < 0` requires `allow_signed: true`
(consistent with the scalar signed-range rule). Underflow rules apply
component-wise (see Numeric stability below).

**Numeric stability:**

If `pre_clamp` is **non-finite** (`+inf`, `-inf`, or `NaN`) the engine treats
the field as a strict-mode validation failure regardless of the active
`validation_mode`: the apply call returns `null` for `effective` and records
the field as a `FailedField` with `reason = &"non_finite"` in
`ApplyResult.failed_fields`. This protects against the
`64 × Add(1e10) × Mul(1e10)` overflow path and the `Mul(0) + Add(inf)` NaN path.

If `abs(mul_product) < mul_product_underflow_epsilon` (default `1e-12`,
configurable via `CatalogConfig.mul_product_underflow_epsilon` knob) the field
is treated as a strict-mode validation failure and recorded as a `FailedField`
with `reason = &"underflow"`. This protects against the
`[Mul(x, 1e-30), Mul(x, 1e-30), ...]` engineered-zero path that would otherwise
silently produce 0 with no clamp flag.

For `Vector*` fields, both checks apply component-wise: any non-finite OR
underflow component fails the whole field with the corresponding reason.

| Variable | Type | Range | Description |
|----------|------|-------|-------------|
| `base_cfg` | `BaseConfig` | catalog-owned instance | Read-only production config |
| `modifier_list` | `Array[ConfigModifier]` | `0 ≤ size ≤ 64` hard safety cap | Active upgrades, difficulty, platform and preference modifiers |
| `effective_cfg` | `BaseConfig` | caller-owned `duplicate_deep()` copy | Modified value snapshot; safe for caller-owned mutation |
| `clamped_fields` | `Array[StringName]` | finite | Fields whose intended value exceeded safe range |
| `failed_fields` | `Array[FailedField]` | finite | Typed Resource per failure: `{field, reason, sources}` for non-finite / underflow / type-mismatch / conflict |

**Output guarantee**: same `base_cfg` + same set of modifiers = same result,
regardless of pickup/insertion order, except where a system explicitly declares
a priority rule for mutually-exclusive Sets.

**Worked examples**

*Add + Mul (existing case):*
- `base_cfg.damage = 25.0`, `damage_range = [0, 999]`
- `M = [Mul(damage, 1.5), Add(damage, 5)]`
- `flat_sum = 5`, `mul_product = 1.5`
- `pre_clamp = (25 + 5) * 1.5 = 45` → `effective.damage = 45`

*Set + Add + Mul (new):*
- `base_cfg.damage = 25.0`
- `M = [Set(damage, 100), Add(damage, 10), Mul(damage, 2.0)]`
- `base_value = 100` (from Set)
- `pre_clamp = (100 + 10) * 2.0 = 220` → `effective.damage = 220`

*Negative modifier (debuff stacking, new):*
- `base_cfg.damage = 25.0`, `damage_range = [0, 999]`
- `M = [Mul(damage, 1.5), Mul(damage, 0.75), Add(damage, -5)]`
- `flat_sum = -5`, `mul_product = 1.5 * 0.75 = 1.125`
- `pre_clamp = (25 + -5) * 1.125 = 22.5` → `effective.damage = 22.5`

*Clamp case (existing):*
- `base_cfg.damage = 25.0`, `damage_range = [0, 50]`
- `M = [Mul(damage, 4.0), Add(damage, 20)]`
- `pre_clamp = (25 + 20) * 4.0 = 180` → `final = 50`, `clamped_fields = [&"damage"]`

*Forbidden Mul(0) (new, rejected at validation):*
- `M = [Mul(damage, 0)]` is rejected by `validate_modifier_list(...)` with
  error `"Mul(damage, 0) forbidden — use Set(damage, 0) for zero outcomes"`.

*Negative-Add hitting min-clamp (new):*
- `base_cfg.damage = 25.0`, `damage_range = [0, 999]`
- `M = [Add(damage, -100)]`
- `pre_clamp = (25 + -100) * 1 = -75` → `final = 0`, `clamped_fields = [&"damage"]`

*Vector field — scalar broadcast (new):*
- `base_cfg.shake_amp = Vector2(8.0, 6.0)`, `range_min = Vector2.ZERO`, `range_max = Vector2(20, 20)`
- `M = [Mul(shake_amp, 0.5)]`
- Component-wise: `pre_clamp = Vector2(4.0, 3.0)` → `final = Vector2(4.0, 3.0)`

*Vector field — per-component multiply (new):*
- `base_cfg.shake_amp = Vector2(8.0, 6.0)`
- `M = [Mul(shake_amp, Vector2(0.5, 0.0))]`
- `pre_clamp = Vector2(4.0, 0.0)` → `final = Vector2(4.0, 0.0)`. Note: this is NOT
  the rejected scalar `Mul(0)` case because `factor` is a Vector, not a scalar
  zero. (The "scalar Mul(0) forbidden" rule does not extend to Vector factors;
  authors who want full-zero on a Vector use `Set(shake_amp, Vector2.ZERO)`.)

*Underflow rejection (new):*
- `base_cfg.damage = 25.0`
- `M = [Mul(damage, 1e-30), Mul(damage, 1e-30)]`
- `mul_product = 1e-60 < epsilon (1e-12)` → `effective: null`, `failed_fields = [{field: &"damage", reason: &"underflow"}]`. AC-Mod-12 covers.

**Modifier sort tie-breaker (release deterministic-sort path, AC-Mod-05b):**
when more than 64 modifiers target one effective config in release, the engine
sorts by `(source_id ASC, target_field ASC, modifier_uid ASC)` and applies the
first 64. `modifier_uid` is a stable per-instance integer assigned at modifier
construction (auto-incremented by `ConfigModifierEngine`). This guarantees a
total ordering even when two modifiers from the same upgrade roll share both
`source_id` and `target_field`.

**Performance rule and cache invalidation:** `apply_modifiers(...)` is not a
per-frame operation. Consumers cache `effective_cfg` and recompute only when
they receive a `layer_changed(layer_id, affected_keys)` signal whose
`affected_keys` includes their config's key. The signal is emitted by
whichever system owns each modifier layer (`UserPreferences`,
`DifficultyManager`, `UpgradeManager`, `PlatformProfile`). Consumers
ignoring this signal and recomputing every frame violate AC-Budget-04
(promoted to BLOCKING in revision).

### F-3. Derived Effective Config Layers

Runtime effective values compose layers using the **merged-once** strategy:
modifiers from all five layers are flattened into a single
`Array[ConfigModifier]`, then F-2 is applied **once** with one
`duplicate_deep()`. This is order-independent (consistent with F-2's
guarantee), bounds the cost at 1× duplicate per `apply_layers` call, and makes
the layered semantics testable as a single F-2 application.

```text
apply_layers(base, [L1, L2, L3, L4, L5]) =
    let merged = L1.modifiers + L2.modifiers + L3.modifiers + L4.modifiers + L5.modifiers
    return ConfigModifierEngine.apply(base, merged)
```

| Layer | Owner | Runtime mutable? | Examples |
|-------|-------|------------------|----------|
| `designer_base_cfg` | Designer / source control | No | weapon damage, enemy HP, boss phases |
| `difficulty_modifiers` | Difficulty system | At run start only | hard-mode enemy HP multiplier |
| `platform_modifiers` | Platform profile | At boot / settings reload | Steam Deck shake scale, handheld UI scale |
| `run_or_upgrade_modifiers` | Gameplay systems | On modifier-set changes | upgrades, powerups, temporary buffs |
| `user_preference_modifiers` | Player settings | Yes | shake scale, sensitivity, deadzone, volume |

**UserPreferences mechanism is canonical (resolved):** UserPreferences are
emitted as `ConfigModifier` objects (typically `Mul` on shake amplitude,
sensitivity, etc.) and participate in `apply_layers` like every other layer.
There is no separate "presentation-layer scale at read time" path; every
consumer reads its `effective_cfg` and is unaware of where modifiers came from.
This unifies the contract — the prior dual-mechanism wording is replaced by
this single rule. Consumers never modify designer-owned catalog instances; the
effective copy is always a `duplicate_deep()` from F-2.

**Set conflict across layers (Rule 24 splits this into two paths):**

- **Designer-side Set conflict** (within or across the four designer-side
  layers — `designer_base`, `difficulty`, `platform`, `run_or_upgrade`):
  if two such layers both emit `Set` for the same field, the merged-once
  flatten produces an invalid modifier list and `apply_layers` returns
  `null` for `effective` with a `FailedField` recorded:
  `{field, reason: &"layer_set_conflict", sources: [<layer_ids>]}`.
  Owning systems must declare priority rules per Rule 13 to resolve.
  AC-Layer-03a covers this.
- **User-preference Set override (Rule 24):** when the `user_preference`
  layer emits a `Set` on a field that any designer-side layer also Sets,
  the user_preference Set silently wins, the designer-side Set is dropped
  from the merged list with one INFO log entry matching pinned regex
  `^user_preference Set wins on \w+ over <layer_id>$`, and `apply_layers`
  returns a non-null `effective` with the user_preference value clamped
  per F-2. AC-Layer-03b covers this and AC-Pref-04 covers the
  accessibility-full-off path. This is the canonical mechanism for
  player full-disable accessibility (e.g., shake = 0).
- **Recommended layer-priority precedence** when authors need a default
  beyond user-preference precedence:
  `user_preference > run_or_upgrade > platform > difficulty > designer_base`.
  This is advisory only for designer-side layer conflicts; explicit
  priority rules override.

**UserPreferences scope (per-controller vs per-session):**

UserPreferences fields declare a `scope` attribute on the `UserPreferences`
config class (declared per-field via metadata on the canonical owner).
Fields fall into one of two scopes:

| Scope | Fields | Behaviour in single-player | Behaviour in 2-player co-op |
|-------|--------|----------------------------|-----------------------------|
| `per_controller` | `shake_scale`, `move_deadzone`, `aim_deadzone`, `move_response_curve`, `move_sensitivity`, `aim_mouse_sensitivity`, `move_invert_x`, `move_invert_y`, `aim_stick_invert_x`, `aim_stick_invert_y`, `toggle_charge`, `input_buffer_ms`, `ui_repeat_delay_ms`, `colourblind_palette`, `aim_assist_amount`, `motion_blur` | Single instance | One `UserPreferences` instance per active controller; modifier list is keyed on `controller_id`. Each consumer reads its scope's `effective_cfg`. |
| `per_session` | `master_volume`, `music_volume`, `sfx_volume`, `language` | Single instance | Single shared instance; modifier list applies globally. |

In single-player, both scopes collapse to the single active controller.
The Co-op GDD (#7) specifies how the active controller set is enumerated;
this GDD only specifies the layer mechanism. AC-Pref-03 covers per-controller
shake_scale; AC-Pref-04 covers full-off accessibility.

**Input / Controls config key (Input #25 handoff):** the canonical catalog key for
Input / Remapping defaults is `&"controls"`, implemented by a `ControlsConfig` (or
ADR-approved equivalent) owned by the Input system. It contains default binding
sets, locked fallbacks, default input preferences, hard ranges, capture policy,
join policy, prompt-label token policy, and emergency engine-safe fallback values.
UserPreferences modifiers target fields under this `controls` config key; consumers
listen for `layer_changed(..., affected_keys)` containing `&"controls"` before
refreshing cached effective input preferences. This handoff closes the Input GDD
contract that Input reads effective values from Config rather than owning a
separate preference pipeline.

**Worked example (cross-layer determinism):**
- `base.damage = 25`, `damage_range = [0, 999]`
- Difficulty layer: `[Mul(damage, 0.8)]`
- Run/upgrade layer: `[Add(damage, 10)]`
- User preferences layer: `[]`
- Merged list: `[Mul(damage, 0.8), Add(damage, 10)]` (in any order)
- `flat_sum = 10`, `mul_product = 0.8`
- `pre_clamp = (25 + 10) * 0.8 = 28.0` → `effective.damage = 28.0`
- The result is identical regardless of which layer is "applied first" because
  F-2 is order-independent on Add+Mul. AC-Mod-01 verifies this property.

### F-4. Boot Load Time Budget

```text
total_load_ms = Σ file_load_ms(resource_file)
              + Σ validate_ms(config_instance)
              + Σ catalog_invariant_ms(check)
```

| Variable | Type | Range | Description |
|----------|------|-------|-------------|
| `file_load_ms` | `float` ms | `0 < x` | Resource deserialize/imported file load time |
| `validate_ms` | `float` ms | `0 ≤ x` | Per-instance validation cost |
| `catalog_invariant_ms` | `float` ms | `0 ≤ x` | Cross-config validation checks |
| `total_load_ms` | `float` ms | CI safety ≤ 500 (warm target deferred to ADR after measurement) | Catalog warm-up cost |

**Budget policy** (revised: per-instance vs aggregate distinction):

- **CI safety ceiling (aggregate)**: cold/headless CI median load
  ≤ **500 ms** with the test fixture's catalog scale. This is the only
  blocking gate during MVP. Aggregate sub-budgets pinned for AC-Budget-05:
  `Σ file_load_ms ≤ 300 ms`, `Σ validate_ms ≤ 100 ms`,
  `Σ catalog_invariant_ms ≤ 50 ms`. Sum bounded at 450 ms with 50 ms
  headroom toward the 500 ms cap.
- **Per-instance ceilings (regression-attribution alarms — NOT authoring
  targets):** these flag *one config behaving suspiciously*, not whether
  the catalog as a whole fits the budget. The aggregate budget is the
  authoring target; per-instance ceilings only fire when a single config
  is anomalously heavy.
  - `file_load_ms ≤ 15 ms` per `.tres` cold (alarm); `≤ 5 ms` warm.
  - `validate_ms_simple ≤ 1 ms` per concrete `*Config` instance with only
    range/type/enum checks (alarm).
  - `validate_ms_with_invariants ≤ 5 ms` per `*Config` instance whose
    `validate()` runs cross-field invariants spanning ≥3 fields (alarm).
  - `validate_ms_per_row ≤ 0.05 ms` per row in a list-typed config; aggregate
    per-list `≤ 5 ms`. List configs (e.g., `EnemyListConfig.rows`) count
    each row as a row-instance, not as a separate `.tres` file.
  - `catalog_invariant_ms` total ≤ 50 ms (aggregate); each individual
    `CatalogInvariant.check` ≤ 5 ms (alarm). Invariants MUST be O(N) or
    O(N log N) over catalog size — quadratic invariants require an explicit
    ADR exception. See F-1.1 categories taxonomy and the optimization recipe.
- **Warm-cache target deferred (ADR-blocked):** the original 200 ms warm
  target is removed from this GDD until a measurement spike on selected
  reference hardware produces an evidence-backed number. The Config Catalog
  ADR pins reference hardware spec (provisional placeholder: Steam Deck
  OLED — Zen 2 4C/8T, RDNA 2, 16 GB LPDDR5) and replaces this with measured
  values before Polish phase.
- **Cold-cache measurement methodology (resolves AC-Budget-01 placeholder):**
  Godot 4.6 has no public single-process API to clear `ResourceLoader`'s
  cache (`_clear_cache` is editor-internal). The measurement protocol uses
  separate-process invocations: each of N samples is a fresh
  `godot --headless --quit-after 1` process; the CI orchestrator collects
  and computes statistics. AC-Budget-01 specifies N=11 with trimmed-mean
  (drop top 2 + bottom 1) for noise tolerance.
- **LKG fallback load timing:** LKG copies (`<config>_safe_default.tres`)
  are loaded **lazily**, only when a primary `.tres` fails. The boot
  budget assumes the happy path; failure-path boot is bounded by
  `2 × happy-path budget = 1000 ms` and is acceptable as a release-mode
  rarity. Eager-load mode is forbidden by ADR.
- **Verbose logging variance:** in editor with `verbose_load_logging = true`,
  total boot may exceed `1.5 × boot_budget_ms_ci_safety = 750 ms`. This is
  acceptable in editor iteration. Downstream Autoloads MUST `await_ready`
  per Rule 25 — they cannot rely on a fixed boot window.

### F-5. Feel Groups

A Feel Group is a named bundle of canonical config fields that serve one feel
objective, with a single `scale` knob that bulk-tunes every numeric field in
the bundle.

```text
feel_group = {
    id: StringName,
    purpose: String,
    fields: Array[ConfigFieldRef],
    scale: float = 1.0  # macro knob, range (0.0, 4.0] — 0 explicitly excluded
                        # to match the F-2 Mul(0) rejection rule (see below)
}
```

**Example: `explosion_punch_heavy`**

| Field ref | Canonical owner | Purpose | Numeric? |
|-----------|-----------------|---------|----------|
| `explosions.hit_stop_ms` | `ExplosionConfig` | Impact pause | Yes |
| `explosions.screen_shake_ms` | `ExplosionConfig` | Shake duration | Yes |
| `explosions.screen_shake_amp` | `ExplosionConfig` | Shake strength before user preference scaling | Yes |
| `audio_mix.low_frequency_boost` | `AudioMixConfig` | Bass impact accent | Yes |

Feel Groups do not duplicate values. They index canonical owners so designers
can find AND bulk-tune coupled knobs together.

**`feel_group.scale` macro modifier (Pillar 2 obligation, MVP):**

When a Feel Group's `scale` knob is non-1.0, the catalog emits one synthetic
`ConfigModifierMul(field, scale)` per numeric field in the bundle, injected
into the appropriate modifier layer at apply time. This delivers the Player
Fantasy bullet 3 promise — one slider tunes all 4 explosion-punch fields
proportionally — without requiring a custom EditorInspectorPlugin.

- **Scope of synthesis:** Only numeric fields (`int` / `float` / `Vector*`)
  in the Feel Group are scaled. Non-numeric fields (e.g., `feel.audio_bus_id`
  if it were `StringName`) are skipped silently with no error.
- **Layer assignment:** synthetic Feel Group modifiers ride the
  `designer_base` layer at apply time (they are designer-authored bulk
  multipliers). They DO NOT override user_preference scaling per Rule 24.
- **Identity behaviour:** `scale = 1.0` synthesizes no modifiers (consistent
  with F-2 multiplicative identity). `scale < 0` is forbidden by validation.
  `scale = 0` is rejected with the same `Mul(0)` error from F-2 — designers
  wanting "off-by-default" should remove fields from the Feel Group, not
  zero the scale.
- **Worked example:** `explosion_punch_heavy.scale = 1.2` produces 4
  synthetic modifiers: `[Mul(hit_stop_ms, 1.2), Mul(screen_shake_ms, 1.2),
  Mul(screen_shake_amp, 1.2), Mul(low_frequency_boost, 1.2)]`. AC-Feel-03
  verifies.
- **Tooling deferred (Q-7 reframed):** the *Inspector slider UI* for live
  bulk-tuning is still deferred to first polish milestone; for MVP,
  designers edit the `scale` field on each `FeelGroup.tres` directly. The
  iteration cost is one number per coupled set, not four files.

**Storage location (pinned):** Feel Groups live as `FeelGroup` Resources
under `res://config/feel_groups/<id>.tres`. `CatalogConfig` owns the
registered list via an exported `feel_groups: Array[FeelGroup]` field. The
catalog index generator (Rule 6, see ConfigKeys pipeline) emits a derived
`design/generated/feel-groups-index.md` for designer discoverability.

**`ConfigFieldRef` path syntax:** a `ConfigFieldRef` is a dotted path
`<config_logical_name>.<field>[.<subfield>...]` — at most 3 segments deep
in MVP. Examples: `explosions.hit_stop_ms` (2-deep, top-level field on
ExplosionConfig); `explosions.feel.hit_stop_ms` (3-deep, sub-Resource
field). Paths deeper than 3 segments are forbidden to keep the drift-check
parser bounded.

**Field-ref drift detection (CI gate):** every `ConfigFieldRef` string in a
Feel Group MUST resolve to an actual `@export` field on the named canonical
owner (or sub-Resource) at catalog load. Unresolved refs fail catalog
validation in `strict` (matching pinned regex
`^Feel Group '\w+' has unresolved ref: [\w.]+$` — widened to accept dotted
paths) and log a CRITICAL warning in `lenient_release`. AC-Feel-02 covers.

**MVP scope (revised):** Feel Groups in MVP are both *discovery* artefacts
(designer-facing index of coupled knobs) AND *bulk-tuning* artefacts (one
`scale` field per group multiplies all numeric fields proportionally). The
Inspector slider UI for live-tuning during play-in-editor is still deferred
to Q-7 (first polish milestone), but the bulk-tuning *mechanism* ships in
MVP. This is the Pillar 2 obligation closure.

## Edge Cases

> Resolution philosophy follows the state machine:
> **CI/pre-release fails loudly; editor iteration may clamp-and-warn so designers
> can keep testing; release degrades safely so players do not see a hard failure
> from one bad number.**

### Load-time and validation

- **If a referenced `.tres` file is missing on disk**: catalog logs
  `ERROR: Config "<name>" missing at <path>`. In `strict`, load enters
  `ValidationFailed` and boot is aborted through `BootHandler`. In
  `lenient_release`, the catalog enters `ReadyDegraded` and substitutes
  `<config>_safe_default.tres`; if that is also missing or corrupt, it calls
  `<TargetClass>.engine_safe_default()` (Rule per Public API surface — every
  concrete `*Config` MUST provide this static factory returning **hand-tuned
  playable values**, NOT zeros) and logs one `CRITICAL` double-fallback message.
  "Engine-safe" means the game boots into a playable state, not merely a
  not-crashing state.
- **If a `.tres` file is corrupt or fails Godot resource deserialization**: same
  as missing file. No partial-load is exposed to gameplay code.
- **If `validate()` returns errors in `strict`**: errors are aggregated across all
  configs, `validation_failed(errors)` is emitted, state becomes
  `ValidationFailed`, and `Ready` is never emitted.
- **If `validate()` returns errors in `clamp_and_warn`**: errors are sorted into
  *clampable* and *non-clampable*. **Clampable** errors are numeric/`Vector*`
  fields with declared `@export_range` bounds — these are clamped to the
  nearest in-range value and each clamp is logged with original value, clamped
  value, and field name. **Non-clampable** errors include: missing required
  sub-resource (`null`), wrong-type deserialization, missing `@export_range`
  on an out-of-range numeric, structural shape mismatches, and any field
  flagged `non_clampable: true` in metadata. Non-clampable errors still emit
  `validation_failed` and prevent the catalog from entering `Ready`.
- **If `validate()` returns errors in `lenient_release`**: failed configs are
  replaced by LKG or engine-safe defaults; state becomes `ReadyDegraded`.
- **If two configs declare the same logical name**: debug/CI aborts. Release uses
  `first_wins` only if the Config Catalog ADR explicitly allows it; the ignored
  config is logged once.
- **If a value appears as an exported field in two config classes** without an
  explicit alias entry: CI fails the one-knob-one-place check. This prevents
  duplicate canonical owners.
- **If `CatalogConfig` itself fails `validate()`**: catalog enters
  `ValidationFailed` immediately and per-config validation never runs (no
  invariants execute, no `Ready`). The catalog uses bootstrap defaults from
  the Tuning Knobs "Source of truth" table for any catalog knobs needed to
  log the failure (the only literal-default exception, justified because
  Config cannot depend on Config to validate Config). One CRITICAL log entry
  matching pinned regex `^CatalogConfig validation failed: .+ \(using
  bootstrap defaults\)$`.
- **`@abstract func` enforcement timing (Rule 4 reconciliation):** Godot 4.6's
  `@abstract func` is enforced **at the point the abstract method would be
  called against an instance whose concrete subclass did not override it**.
  Because `BaseConfig.validate()` is called by the catalog during the
  `Loading` state, an un-overriding concrete subclass surfaces the error
  during catalog load (not at script-parse time of an unrelated subclass).
  The catalog treats this as a strict-mode validation failure with a pinned
  error message matching `^abstract method validate not overridden on \w+$`.
  AC-Load-07 verifies. (This is a *defensive interpretation* — the precise
  4.6 rejection point is pinned by the Config Catalog ADR's engine spike;
  this Edge Case captures the catalog-side handling regardless of when the
  engine raises.)

### Lookup-time

- **If `ConfigCatalog.get_typed(...)` is called before state is `Ready` or
  `ReadyDegraded`**: debug/CI reports an ordering error through `BootHandler`
  and `MockLogger` in tests. Release logs once and returns `null`. Downstream
  Autoloads MUST `await ConfigCatalog.await_ready()` per Rule 25 to avoid this.
- **If `ConfigCatalog.get_typed(...)` is called with an unknown name**:
  debug/CI fails fast. Release logs once per unknown name and returns `null`.
  Consumer code should use generated `ConfigKeys` to prevent typos.
- **If a typed accessor or `get_typed(...)` sees the wrong subclass**: catalog
  rejects registration at load time; lookup never sees a wrong-typed result.
- **If `await catalog.await_ready()` is called when state is already terminal
  (`Ready` or `ReadyDegraded`)**: per the `await_ready` row in D.5, the
  implementation calls `call_deferred("emit_signal", "ready_completed", ...)`
  so the awaiter resolves within one frame instead of hanging on a signal
  that already fired. Late consumers (post-boot scenes) are safe. AC-Lookup-04
  verifies.

### Mutation and effective config copies

- **If gameplay code mutates a catalog-owned Config instance**: this is a P0 bug.
  Godot does not guarantee true Resource immutability, so enforcement is layered:
  code review, static checks for common patterns, debug diagnostics where
  possible, and tests that prove consumers use injected/effective copies.
- **If a system needs modified values**: it must request or cache an
  `effective_cfg` via the canonical modifier pipeline. It must not mutate the
  catalog-owned instance.
- **If modifiers are applied every frame**: this violates the performance rule.
  Consumers must recompute only when modifier layers change.
- **If a modifier target field does not exist**: debug/CI fails with
  `ERROR: field "<name>" not found on <Class>`. Release skips the modifier,
  logs once per field per session, and leaves unrelated fields unaffected.
- **If the final value clamps**: not an error, but the field name is recorded in
  `clamped_fields` so UI/tools can show that the intended upgrade was capped.
  The modifier engine logs each clamped field at INFO level once per
  modifier-set change with original, intended pre-clamp, and clamped values
  (e.g., `INFO: damage clamped 25→180→50 by upgrade pipeline`). This satisfies
  the Designer Goal "I can see that it was capped instead of wondering why
  the player did not get stronger."
- **If a modifier list contains `ConfigModifierMul.factor == 0`**: rejected at
  `validate_modifier_list(...)` with error `"Mul(<field>, 0) forbidden — use
  Set(<field>, 0) for zero outcomes"`.
- **If `apply_layers` produces a designer-side layer-Set conflict** (two of the
  four designer-side layers — `designer_base`, `difficulty`, `platform`,
  `run_or_upgrade` — both emit `Set` for the same field, no priority rule):
  `apply_layers` returns `effective: null` and records `failed_fields`
  containing one `FailedField{field, reason: &"layer_set_conflict",
  sources: [<layer_ids>]}`. Consumers must handle the null path; debug/CI
  fail loudly. AC-Layer-03a covers.
- **If the `user_preference` layer Sets a field that a designer-side layer
  also Sets** (Rule 24): the user_preference Set silently wins, the
  designer-side Set is dropped from the merged list with one INFO log entry,
  and `apply_layers` returns a non-null `effective` with the user_preference
  value clamped per F-2. This is the canonical accessibility-full-off path
  (e.g., player sets `screen_shake_amp = 0`). AC-Layer-03b + AC-Pref-04 cover.
- **If `pre_clamp` is non-finite** (`+inf` / `-inf` / `NaN`): F-2's numeric
  stability rule applies; the field is recorded in `failed_fields` with
  `reason: &"non_finite"` and `effective` is `null` regardless of
  `validation_mode`.
- **If `mul_product` underflows below `mul_product_underflow_epsilon`**
  (default `1e-12`): F-2's numeric stability rule applies; the field is
  recorded in `failed_fields` with `reason: &"underflow"` and `effective`
  is `null`. This protects against engineered-zero stacks like
  `[Mul(x, 1e-30), Mul(x, 1e-30), ...]`. AC-Mod-12 covers.
- **If a `Set` modifier's `value` type does not match the target field's
  declared type**: rejected at `validate_modifier_list` with error matching
  pinned regex `^Set type mismatch on (\w+): expected (\w+), got (\w+)$`.
  AC-Mod-10 covers.
- **If more than 64 modifiers target one config layer**: debug/CI fails. Release
  applies the first 64 in deterministic sorted order and logs once. The 64 cap is
  a safety ceiling; consumer GDDs should target far fewer active modifiers.
- **If `duplicate_deep()` is used on cyclic Resource graphs**: behavior must be
  empirically verified in the Godot 4.6 engine spike before any cyclic nested
  config graph is allowed into the catalog. Until then, cyclic config graphs
  are forbidden by `BaseConfig.validate()` doing a marker-set walk over typed
  `Resource` `@export` fields with a depth limit of 8 (deeper-than-8 chains
  are also rejected as a heuristic against undeclared cycles). Engine
  spike + ADR pin the final policy.

### CSV import

- **If a CSV row has fewer columns than required**: strict import fails; no
  partial row is converted.
- **If a CSV cell is outside declared range**: import may succeed, but catalog
  validation catches or clamps it according to validation mode.
- **If a CSV table is empty or comment-only**: import emits an empty list-typed
  config. Downstream consumers must define their own empty-list behavior.
- **If two CSV rows declare the same `id`**: import fails with duplicate-id error.
- **If gameplay code reads CSV directly**: CI fails. CSV is authoring-only.
- **CSV row-to-config schema mapping (GDD-level rule):** CSV header column
  names MUST exactly match `@export` field names on the row config class
  (e.g., `EnemyConfig`). Type coercion follows GDScript's standard
  `str_to_var` rules. Columns without a matching field cause import failure.
  Fields without a matching column receive `_init()` defaults. An `id`
  column is required and `EnemyListConfig.rows` is sorted by `id`. The
  Config Catalog ADR pins the import pipeline (EditorImportPlugin vs
  build-script) per AC-CSV-00, but the schema-mapping rule is locked here.

### Boot budget and performance

- **If aggregate sub-budgets exceed F-4 ceilings** (`Σ file_load_ms > 300 ms`,
  `Σ validate_ms > 100 ms`, or `Σ catalog_invariant_ms > 50 ms`) but
  `total_load_ms` remains within the 500 ms cap: CI warns with per-config
  breakdown but does not block. AC-Budget-05 covers.
- **If cold/headless CI median exceeds 500 ms**: CI fails until the bottleneck
  is fixed or the Config Catalog ADR intentionally revises the safety ceiling.
- **If a per-instance regression-attribution alarm fires** (one config heavier
  than its alarm threshold per F-4): CI logs the offending config and budget
  category but does NOT block; promotion to blocking is only via aggregate
  budget. The per-instance alarms exist to point at *which* config to
  optimize, not to gate boot.
- **If `verbose_load_logging = true` in editor iteration**: total boot may
  exceed `1.5 × 500 = 750 ms`. Acceptable in editor; downstream Autoloads
  rely on Rule 25's `await_ready()` rather than a fixed boot window.
- **If `verbose_load_logging` is enabled in release**: export fails per
  AC-Build-03. Verbose load logs are debug/editor-only.
- **If a downstream Autoload reads config in `_ready()` without
  `await ConfigCatalog.await_ready()`** (Rule 25): debug build aborts via
  BootHandler with ordering error; release returns `null` and logs once. CI
  grep prevents this entirely.

### Build-mode invariants

- **If non-debug code references `ConfigCatalog.debug_config` in release**:
  export fails and prints offending paths/lines.
- **If hot-reload is requested in release**: no-op, returns `false`, emits one
  error, and leaves catalog state unchanged.
- **If player `UserPreferences` change at runtime**: only user-preference-derived
  effective values change. Designer-owned catalog instances remain unchanged.

## Dependencies

### Upstream dependencies

**None.** Config / Data-Driven is a Foundation-layer system with no runtime
dependencies on other gameplay systems. It depends only on the Godot engine's
resource subsystem (`Resource`, `ResourceLoader`, `@abstract`, `@export`,
`@export_range`).

The build-time CSV importer additionally depends on the `Tools / Pipeline`
infrastructure (#27 category — CI grep + import scripts) but this is a *tool*
dependency, not a runtime one.

### Downstream dependents

Every gameplay system that owns tunable values is a downstream dependent. Each
entry below cites the same interface name as Section C, then classifies the
link.

| # | Dependent System | Link Type | Failure mode if Config absent |
|---|------------------|-----------|-------------------------------|
| 1 | **Tank Movement** | hard | Tank cannot move; no acceleration / max_speed source. |
| 2 | **Primary Weapon** | hard | Cannot fire; damage / fire_rate undefined. |
| 3 | **Charged Weapon** | hard | Cannot charge; charge_time / damage / AoE undefined. |
| 4 | **Armor Counter / Duang** | hard | Judgment window undefined → mechanic non-functional. |
| 5 | **Explosions** | hard | No radius_curves / hit_stop / shake → no Pillar 2 feedback. |
| 6 | **Upgrades** | hard | No upgrade pool to roll from. |
| 7 | **Local Co-op** | hard | Camera bounds, resource sharing rules undefined. |
| 9 | **Boss Encounter** | hard | Phase tables / weak points undefined. |
| 11 | **Enemy AI** | hard | Stats and behaviour params undefined. |
| 12 | **Damage Resolution** | hard | Formulas / caps / crit rules undefined. |
| 13 | **Resources (ammo/charge)** | hard | Caps / regen / refill amounts undefined. |
| 14 | **Loot / Pickups** | hard | Drop tables undefined. |
| 15 | **Camera** | hard | Smoothing / zoom range undefined. |
| 22 | **Save / Persistence** | soft | Reads structural metadata; can fall back to last-saved schema if Config catalog is degraded. |
| 23 | **Audio Feedback** | soft | Bus levels / ducking can fall back to engine defaults; mix is wrong but audio plays. |
| 24 | **VFX** | soft | Density caps / shake amp can fall back to engine defaults; visuals less polished but functional. |
| 27 | **Test Infrastructure** | bidirectional | Tests inject `MockConfigProvider` (Config supplies `set_provider` API to enable this); Test Infrastructure also runs the catalog's load-budget assertion in CI. |

**Hard vs soft classification rule**: a link is `hard` if the consumer's primary
user-facing behaviour ceases when Config returns nothing. A link is `soft` if the
consumer degrades to a sensible engine default. The `ReadyDegraded` last-known-good
fallback (Section E) is what makes the *system as a whole* never fully fail — but
individual subsystems still classify their dependence here, because if the LKG
also vanishes, this column tells the team which subsystems shipping is impossible
without.

### Cross-cutting dependencies

These are not 1:1 system links but project-wide invariants Config establishes:

- **User Preferences layer**: player-adjustable settings are a sibling layer, not
  designer-authored balance config. Any system exposing accessibility or input
  settings must declare whether the field is user-overridable and how it composes
  with designer config.
- **Feel Groups**: feedback-heavy systems (Explosions, VFX, Audio, Camera) must
  register coupled-tuning bundles rather than duplicating fields across configs.

- **Autoload load order**: `ConfigCatalog` MUST be the **first Autoload
  registered** in `project.godot`. Every other gameplay Autoload that reads
  config in its `_ready()` (e.g., `EventBus`, `SaveSystem`) implicitly depends
  on this ordering. Captured here, enforced in the `/setup-engine` step and
  the matching architecture decision.
- **CI grep step**: the `debug_config` reference scanner (Section E
  "Build-mode invariants") and the `cfg.<field> =` mutation scanner (Section E
  "Mutation / modifier-time") are pipeline jobs Config OWNS — they must exist
  before downstream gameplay code is allowed in. Listed as a Tools / Pipeline
  obligation.
- **Coding-standards rule**: `CLAUDE.md` already forbids hardcoded gameplay
  values. Config is the **canonical implementation** of that rule. Any new
  gameplay system inherits a dependency on Config simply by trying to satisfy
  that rule.

### Reverse-direction obligations

Every downstream GDD MUST include in **its own** Dependencies section:

- `depends on Config / Data-Driven (#26)` — direction `reads from`
- the specific interface name (e.g., `tank_movement: TankMovementConfig`)
- whether the link is `hard` or `soft` per the table above

This satisfies the design-doc rule "Dependencies must be bidirectional" from
`.claude/rules/design-docs.md`. The full set of bidirectional updates will be
enforced by `/consistency-check` once any downstream GDD is authored.

### Provisional notes

Since none of the downstream GDDs exist yet (Config is the first system being
designed), every entry above is **structurally provisional**: the *interface
name* is locked, but the exact field set inside each `*Config` resource will be
filled in by the owning GDD. When `tank-movement.md` is authored next, its
Dependencies section will close the loop with the matching `reads from Config`
entry, and any new fields beyond the placeholders will land there — never here.

## Tuning Knobs

These are **catalog-level** knobs — they govern how the Config system itself
behaves. Per-system gameplay knobs live in consumer GDDs.

| Knob | Type / Range | Default | Affects | Breaks if too low/off | Breaks if too high/on |
|------|--------------|---------|---------|-----------------------|------------------------|
| `validation_mode` | enum: `strict` / `clamp_and_warn` / `lenient_release` | `strict` in CI, `clamp_and_warn` in editor iteration, `lenient_release` in release | Validation failure behavior | `lenient_release` in CI hides broken configs | `strict` during design blocks fast iteration |
| `boot_budget_ms_ci_safety` | `float`, `[200, 2000]` | `500` | Cold/headless CI safety ceiling during MVP measurement | Too low flakes on CI | Too high hides real regressions |
| `lkg_fallback_enabled` | `bool` | `true` release, `false` CI/editor strict | Last-known-good substitution in degraded release mode | Release may fail hard on one bad config | Debug may hide authoring errors if enabled accidentally |
| `csv_import_strict_columns` | `bool` | `true` | CSV row/schema mismatch handling | `false` may hide malformed rows | n/a |
| `catalog_mutation_diagnostics_enabled` | `bool` | `true` editor/debug, `false` release | Best-effort diagnostics for catalog-owned mutation | Off in debug hides common mistakes | On in release adds overhead without full safety |
| `duplicate_id_policy` | enum: `abort` / `first_wins` | `abort` CI/editor, `first_wins` release only if ADR-approved | Duplicate logical IDs | `first_wins` in authoring hides collisions | `abort` in release may refuse to launch on one bad duplicate |
| `verbose_load_logging` | `bool` | `false` | Per-config load/validate logging | Harder to diagnose budget breaches | Release boot/log spam; forbidden in release |
| `max_modifiers_per_effective_config` | `int`, `[8, 128]` | `64` hard safety ceiling | Modifier pipeline safety | Too low blocks late-run builds | Too high invites hot-path allocation spikes |
| `mul_product_underflow_epsilon` | `float`, `[1e-30, 1e-3]` | `1e-12` | Threshold below which `Π Mul.factor` is treated as engineered-zero failure (F-2 numeric stability) | Too low (`1e-30`) lets silent zeros through | Too high blocks legitimate small-multiplier stacks |

### Knob interactions

- `validation_mode = clamp_and_warn` is for editor iteration only. CI and
  pre-release must use `strict`; release fallback must use `lenient_release`.
- `verbose_load_logging` is debug/editor-only regardless of stored value.
- `boot_budget_ms_ci_safety = 500` is the only blocking budget gate. The
  warm-cache design target is deferred to the Config Catalog ADR until
  measured on reference hardware (see F-4).
- `catalog_mutation_diagnostics_enabled = false` AND missing static checks creates
  a silent-corruption risk. Release accepts this risk only because catalog-owned
  mutation is forbidden by API contract and code review.

### Source of truth

These knobs live in **`config_catalog.tres`** — itself a `BaseConfig` subclass
(`CatalogConfig`) loaded first by `ConfigCatalog`. If `config_catalog.tres` is
invalid or missing, the catalog uses bootstrap defaults for catalog knobs only.
This is the only allowed literal-default exception, because Config cannot depend
on Config to load itself.

| Knob | Bootstrap default |
|------|-------------------|
| `validation_mode` | `strict` in CI, `clamp_and_warn` in editor, `lenient_release` in release (matches main Tuning Knobs table — single source of truth) |
| `boot_budget_ms_ci_safety` | `500` |
| `lkg_fallback_enabled` | `false` in CI/editor, `true` in release |
| `csv_import_strict_columns` | `true` |
| `catalog_mutation_diagnostics_enabled` | `true` in debug/editor, `false` in release |
| `duplicate_id_policy` | `abort` |
| `verbose_load_logging` | `false` |
| `max_modifiers_per_effective_config` | `64` |
| `mul_product_underflow_epsilon` | `1e-12` |

## Visual/Audio Requirements

> **N/A — pure infrastructure.** Config / Data-Driven has no player-facing
> visual or audio surface. It produces no particles, sounds, animations, or
> UI.

Note: this system *carries* the data that drives VFX intensity, audio mix
levels, and screen shake amplitude (see Section C interaction table for VFX
(#24) and Audio Feedback (#23)) — but the visual/audio decisions themselves
belong to those consumer systems. Config is the transport layer, not the
producer.

Per `/design-system` skill rules, this system's category (Foundation /
Infrastructure) does not trigger an `art-director` spawn.

## Game Feel

> **N/A — pure infrastructure.** Config has no game-feel surface in the
> traditional sense (no input response, no kinematic feedback, no
> readability concerns).

The closest analogue is **designer feel** — the iteration speed and
diagnostic clarity established in Section B "What the designer feels".
That is captured there and not duplicated here.

## UI Requirements

**Inspector UI only — no in-game UI.**

All authoring happens through Godot's existing **Inspector** for `.tres`
resource files. No custom in-engine editor plugin is planned for MVP. Once
per-system Configs are authored, the Inspector renders `@export` /
`@export_range` / `@export_enum` declarations as standard property fields
automatically — this is the entire UI surface designers and AI agents see.

**In-game UI**: none. Players never interact with this system.

**Future** (post-MVP, NOT in scope here): a custom **modifier preview tool**
mentioned in Section E may eventually warrant a small editor plugin to show
"what does this upgrade combination evaluate to" without launching the game.
If that lands, it gets its own GDD or ADR — it does not retroactively change
this section's "Inspector only" answer for MVP.

*No `📌 UX Flag` raised — this system has no player-facing UI.*

## Cross-References

> Cross-References is not one of the 8 *required* sections — it's an auxiliary
> forward-pointer to consumer GDDs that do not yet exist. Each row will be
> filled in as its corresponding GDD is authored. `/consistency-check` (and
> the bidirectional-dependency rule in `.claude/rules/design-docs.md`) flags
> any row left empty after its consumer GDD is approved.

| # | Consumer GDD | Path | Interface name (from §C) | Status |
|---|--------------|------|--------------------------|--------|
| 1 | Tank Movement | `design/gdd/tank-movement.md` | `tank_movement: TankMovementConfig` | not yet authored |
| 2 | Primary Weapon | `design/gdd/primary-weapon.md` | `weapons.primary[id]: PrimaryWeaponConfig` | not yet authored |
| 3 | Charged Weapon | `design/gdd/charged-weapon.md` | `weapons.charged[id]: ChargedWeaponConfig` | not yet authored |
| 4 | Armor Counter / Duang | `design/gdd/armor-counter.md` | `armor_counter: ArmorCounterConfig` | not yet authored |
| 5 | Explosions | `design/gdd/explosions.md` | `explosions: ExplosionConfig` | not yet authored |
| 6 | Upgrades | `design/gdd/upgrades.md` | `upgrade_pool: UpgradeListConfig` | not yet authored |
| 7 | Local Co-op | `design/gdd/local-co-op.md` | `co_op: CoOpConfig` | not yet authored |
| 9 | Boss Encounter | `design/gdd/boss-encounter.md` | `bosses[id]: BossConfig` | not yet authored |
| 11 | Enemy AI | `design/gdd/enemy-ai.md` | `enemies: EnemyListConfig`, `bosses: BossListConfig` | not yet authored |
| 12 | Damage Resolution | `design/gdd/damage-resolution.md` | `damage_resolution: DamageResolutionConfig` | not yet authored |
| 13 | Resources | `design/gdd/resources.md` | `resources: ResourcesConfig` | not yet authored |
| 14 | Loot / Pickups | `design/gdd/loot-pickups.md` | `drop_tables: DropTableConfig` | not yet authored |
| 15 | Camera | `design/gdd/camera.md` | `camera: CameraConfig` | not yet authored |
| 22 | Save / Persistence | `design/gdd/save-persistence.md` | reads schema metadata only | not yet authored |
| 23 | Audio Feedback | `design/gdd/audio-feedback.md` | `audio_mix: AudioMixConfig` | not yet authored |
| 24 | VFX | `design/gdd/vfx.md` | `vfx: VFXConfig` | not yet authored |
| 27 | Test Infrastructure | `design/gdd/test-infrastructure.md` | substitutes `MockConfigProvider` via `ConfigCatalog.set_provider(...)` | not yet authored |

### Related project artefacts

- **Systems index**: `design/gdd/systems-index.md` — Config is system #26.
- **Project standards**: `CLAUDE.md` ("Gameplay values must be data-driven, never hardcoded") — Config is the canonical implementation of this rule.
- **Coding standards**: `.claude/docs/coding-standards.md` — Config's DI pattern (`set_provider`) satisfies "All public methods must be unit-testable".
- **Forthcoming ADR**: a Config Catalog ADR is expected when `/architecture-decision` is run for this system. It will pin Autoload load order, file layout under `res://config/`, the CSV importer location, and the CI grep job paths.

## Acceptance Criteria

> Every criterion uses GIVEN-WHEN-THEN form and is written for a concrete test
> or CI artifact. Engine-abort behavior is observed through injected test
> seams (`MockBootHandler`, `MockLogger`, `MockBuildMode`, `MockReloadSpy`,
> `MockResourceDuplicateSpy`, `MockConfigProvider`) rather than fictional
> engine APIs.
>
> **Test seam precondition (AC-Seams-00, BLOCKING)**: every BLOCKING AC in
> this chapter that names a `Mock*` is implicitly blocked until the Test
> Infrastructure GDD (#27) defines those mocks' contracts. This GDD names the
> *expected* mock surface in each AC; the Test Infrastructure GDD owns the
> actual interface definitions. The full mock enumeration is in AC-Seams-00.
>
> **CI-grep AC convention (BLOCKING for the chapter):** every CI-grep AC
> requires both `should_fail` AND `should_pass` fixture directories under
> `tests/fixtures/ci/<script_name>/` so the script itself cannot silently
> regress. This applies to all `ci-grep` test-type ACs.
>
> **ADR-blocked ACs**: AC-CSV-00 is marked
> `BLOCKING (ADR-blocked: Config Catalog ADR)`. AC-Budget-02 is
> `ADVISORY (ADR-blocked: reference hardware)`. AC-Schema-02 is
> `ADVISORY (gated on #22 Save GDD)`. See per-AC rows.
>
> **Total counts:** ~54 ACs total — ~50 BLOCKING / ~3 ADVISORY / 2 gated (third-pass closure: AC-Layer-03c + AC-Budget-00 added).

### AC-Flow — Positive Data Flow

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Flow-01 | **GIVEN** `tank_movement.tres` contains `acceleration = 1450` and a consumer scene's `_ready()` includes `await ConfigCatalog.await_ready()` followed by `var cfg := ConfigCatalog.get_typed(ConfigKeys.TANK_MOVEMENT, TankMovementConfig) as TankMovementConfig`, **WHEN** `ConfigCatalog.load_all()` completes, **THEN** the consumer's recorded `cfg.acceleration` equals `1450.0` exactly. | integration | `tests/integration/config/config_positive_flow_test.gd` | BLOCKING |

### AC-Load — Boot, Validation, Fallback, Loaded-Once

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Load-01 | **GIVEN** a valid fixture catalog, **WHEN** `ConfigCatalog.load_all()` completes, **THEN** state changes `Uninitialized → Loading → Ready`, `state_changed` emits twice with payload `(0,1)` then `(1,3)`, `ready_completed` emits once with `(degraded=false, degraded_keys=[])`, and `get_typed(ConfigKeys.TANK_MOVEMENT, TankMovementConfig)` returns a non-null `TankMovementConfig`. | unit | `tests/unit/config/config_catalog_lifecycle_test.gd` | BLOCKING |
| AC-Load-02 | **GIVEN** `TankMovementConfig.acceleration = 6000` and `validation_mode = strict`, **WHEN** loading runs, **THEN** `validation_failed(errors)` emits once with errors containing `"acceleration must be in [0, 5000]"`, `MockBootHandler.abort_called == true`, state is `ValidationFailed`, and `ready_completed` is never emitted (signal-spy assertion). | unit | `tests/unit/config/config_catalog_validation_test.gd` | BLOCKING |
| AC-Load-03 | **GIVEN** `TankMovementConfig.acceleration = 6000` (clampable, has `@export_range(0, 5000)`) and `validation_mode = clamp_and_warn`, **WHEN** loading runs in editor-iteration mode, **THEN** `acceleration` is clamped to `5000`, `MockLogger.warn_calls` contains an entry whose message matches pinned regex `^clamped tank_movement\.acceleration: 6000 -> 5000$`, and state is `Ready`. | unit | `tests/unit/config/config_catalog_validation_test.gd` | BLOCKING |
| AC-Load-03b | **GIVEN** a non-clampable structural error (a required sub-resource set to `null`) and `validation_mode = clamp_and_warn`, **WHEN** loading runs, **THEN** `validation_failed(errors)` emits, errors contain `"non-clampable: <field> is null"`, state is `ValidationFailed`, and `ready_completed` is never emitted — confirming clamp_and_warn does NOT mask structural errors. | unit | `tests/unit/config/config_catalog_validation_test.gd` | BLOCKING |
| AC-Load-04 | **GIVEN** the same out-of-range config and `validation_mode = lenient_release` with LKG enabled, **WHEN** release loading runs, **THEN** state is `ReadyDegraded`, `state_changed` emits twice with payloads `(0,1)` then `(1,4)`, `ready_completed` emits once with `(degraded=true, degraded_keys=[&"tank_movement"])`, the LKG config is returned by `get_typed`, and exactly one warning is logged. | unit | `tests/unit/config/config_catalog_validation_test.gd` | BLOCKING |
| AC-Load-05 | **GIVEN** a missing primary `.tres` AND missing/corrupt LKG fallback in `lenient_release`, **WHEN** loading runs, **THEN**: (a) `get_typed(name, ExpectedClass)` returns a non-null instance whose class matches `ExpectedClass`; (b) `instance.validate()` returns `[]` (the engine-safe default itself passes validation); (c) state is `ReadyDegraded`; (d) exactly one log entry at `CRITICAL` level whose message matches pinned regex `^double-fallback: (.+) using engine-safe default$`. Each `*Config` class MUST declare `static func engine_safe_default() -> <ConcreteSubclass>` returning playable values; the catalog dispatches via the `expected: Script` argument (`expected.engine_safe_default()`). | unit | `tests/unit/config/config_catalog_missing_file_test.gd` | BLOCKING |
| AC-Load-06 | **GIVEN** two configs declare the same logical id, **WHEN** loading runs in strict mode, **THEN** loading fails with duplicate-id error listing both paths. | unit | `tests/unit/config/config_catalog_duplicate_id_test.gd` | BLOCKING |
| AC-Load-07 | **GIVEN** a concrete `*Config` subclass that does NOT override the `@abstract func validate()`, **WHEN** the catalog calls `validate()` against an instance of the subclass during the `Loading` state, **THEN** the catalog records a strict-mode validation failure with error matching pinned regex `^abstract method validate not overridden on \w+$`, state becomes `ValidationFailed`, and `ready_completed` is never emitted. (Engine spike pinned by Config Catalog ADR; this AC verifies catalog-side handling regardless of when the engine raises — see Edge Cases "@abstract func enforcement timing".) | unit | `tests/unit/config/base_config_abstract_test.gd` | BLOCKING |
| AC-Load-08 | **GIVEN** every concrete `*Config` script under `src/**/*config*.gd`, **WHEN** `tools/ci/check_config_exports.sh` runs, **THEN** it applies pinned regex `^@export(?:_range\([^)]+\)|_enum\([^)]+\))?\s+var\s+\w+\s*:\s*\w+` (literal alternation `|`, not shell-quoted `\|`) and exits non-zero on positive-control fixture `tests/fixtures/ci/check_config_exports/should_fail/` and zero on `should_pass/`. | ci-grep | `tools/ci/check_config_exports.sh` | BLOCKING |
| AC-Load-09 | **GIVEN** catalog is `Ready` and `var ref_before = ConfigCatalog.get_typed(ConfigKeys.TANK_MOVEMENT, TankMovementConfig)`, **WHEN** `load_all()` is called again, **THEN** the call returns `true` immediately, `ConfigCatalog.get_typed(ConfigKeys.TANK_MOVEMENT, TankMovementConfig) == ref_before` (same object instance), and `ready_completed` total emit count remains 1. | unit | `tests/unit/config/config_catalog_lifecycle_test.gd` | BLOCKING |

### AC-Invariant — Field and Catalog Invariants

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Inv-01 | **GIVEN** `acceleration = 4000` and `brake_rate = 1000` (both field-valid), **WHEN** validation runs, **THEN** field errors are empty and invariant errors contain `"brake_rate must be at least 50% of acceleration"`. | unit | `tests/unit/config/config_invariant_test.gd` | BLOCKING |
| AC-Inv-02 | **GIVEN** `acceleration = 6000`, **WHEN** validation runs, **THEN** field errors contain the range error and the brake-rate invariant is skipped. | unit | `tests/unit/config/config_invariant_test.gd` | BLOCKING |
| AC-Inv-03 | **GIVEN** a `CatalogConfig.catalog_invariants()` registration containing one `CatalogInvariant` with `id = &"duang_vs_projectile"` and `spans = [&"armor_counter", &"weapons.primary"]` whose `check(reader)` returns an error when `armor_counter.judgment_window_ms > min(weapons.primary[*].projectile_speed_ratio_ms)`, **WHEN** the invariant fails, **THEN** the catalog returns a catalog-level error matching pinned regex `^catalog_invariant 'duang_vs_projectile': .+ \(spans: armor_counter, weapons\.primary\)$`. | unit | `tests/unit/config/catalog_invariant_test.gd` | BLOCKING |
| AC-Inv-04 | **GIVEN** `CatalogConfig.catalog_invariants() -> Array[CatalogInvariant]` returns N declared invariants, **WHEN** F-1's catalog stage runs after every individual config validates, **THEN** each invariant's `check(reader)` is invoked exactly once with the production `ConfigReader` (verified via `MockCatalogInvariantSpy.check_call_count == N`), errors are aggregated, and any field-error in any individual config skips the catalog stage entirely (`MockCatalogInvariantSpy.check_call_count == 0` in that scenario). | unit | `tests/unit/config/catalog_invariant_registration_test.gd` | BLOCKING |
| AC-Inv-05 | **GIVEN** `TankMovementConfig` has a field error (`acceleration = 6000`) AND `ResourcesConfig` has clean fields but a per-config invariant that would fail (e.g., `max_ammo < starting_ammo`), **WHEN** F-1 staged validation runs across the catalog, **THEN** `TankMovementConfig.validate()` returns the field error, `ResourcesConfig.validate()` runs its per-config invariant stage and returns the invariant error (per-config staging is independent across configs), and the catalog-level invariant stage is skipped (per AC-Inv-04). | unit | `tests/unit/config/catalog_invariant_test.gd` | BLOCKING |

### AC-Lookup — Catalog Read API

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Lookup-01-debug | **GIVEN** `MockBuildMode.is_debug = true` and catalog state in `Uninitialized` or `Loading`, **WHEN** caller invokes `get_typed(ConfigKeys.TANK_MOVEMENT, TankMovementConfig)`, **THEN** `MockBootHandler.abort_called == true` with reason matching pinned regex `^ordering error: get_typed before Ready$`. | unit | `tests/unit/config/config_catalog_lookup_test.gd` | BLOCKING |
| AC-Lookup-01-release | **GIVEN** `MockBuildMode.is_debug = false` and catalog state in `Uninitialized` or `Loading`, **WHEN** caller invokes `get_typed(ConfigKeys.TANK_MOVEMENT, TankMovementConfig)`, **THEN** `MockLogger.error_calls.size() == 1` and the call returns `null`. | unit | `tests/unit/config/config_catalog_lookup_test.gd` | BLOCKING |
| AC-Lookup-02-debug | **GIVEN** `MockBuildMode.is_debug = true` with `Ready` catalog and no config under unknown key, **WHEN** caller invokes `get_typed(unknown_key, T)`, **THEN** `MockBootHandler.abort_called == true`. | unit | `tests/unit/config/config_catalog_lookup_test.gd` | BLOCKING |
| AC-Lookup-02-release | **GIVEN** `MockBuildMode.is_debug = false` with `Ready` catalog and no config under unknown key, **WHEN** caller invokes `get_typed(unknown_key, T)` twice, **THEN** `MockLogger.error_calls.size() == 1` (logged exactly once per unknown key per session) and both calls return `null`. | unit | `tests/unit/config/config_catalog_lookup_test.gd` | BLOCKING |
| AC-Lookup-03 | **GIVEN** a `.tres` with class `PrimaryWeaponConfig` registered under key `&"tank_movement"` (mismatched expected type `TankMovementConfig`), **WHEN** catalog loads, **THEN** registration fails at load time with error matching pinned regex `^type mismatch for '\w+': expected \w+, got \w+$`. | unit | `tests/unit/config/config_catalog_typed_accessor_test.gd` | BLOCKING |
| AC-Lookup-04 | **GIVEN** catalog has already reached `Ready` (or `ReadyDegraded`) and `ready_completed` already fired, **WHEN** a late consumer calls `await ConfigCatalog.await_ready()`, **THEN** the await resolves within one frame (verified via a frame counter), the consumer does not hang, and a follow-up `get_typed(...)` returns the production fixture. | integration | `tests/integration/config/config_await_ready_late_test.gd` | BLOCKING |

### AC-Mutation — Read-Only Contract and Effective Copies

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Mut-01 | **GIVEN** code mutates a catalog-owned config through a `_set`-routed path (`set("not_a_real_field", 9999)` against an unknown property name) in debug with diagnostics enabled, **WHEN** the call runs, **THEN** `MockLogger.error_calls` contains `"catalog-owned mutation attempt for unknown field"`. *Note: typed `@export var` direct assignment bypasses `_set` in Godot 4.6 and is covered by AC-Mut-04 (CI grep). This AC's coverage is narrow — it only catches the dynamic-set escape hatch. **Demoted from BLOCKING to ADVISORY** in third revision because AC-Mut-04 is the canonical mutation guard.* | unit | `tests/unit/config/base_config_mutation_diagnostics_test.gd` | ADVISORY |
| AC-Mut-02 | **GIVEN** `base = ConfigCatalog.get_typed(ConfigKeys.PRIMARY_WEAPON, PrimaryWeaponConfig)`, **WHEN** `result = ConfigModifierEngine.apply(base, [])` returns, **THEN** `result.effective` is a different instance from `base` (`result.effective != base` by reference), all fields equal `base`, `result.clamped_fields` is empty, and mutating `result.effective.damage` does not change `base.damage`. | unit | `tests/unit/config/config_modifier_engine_test.gd` | BLOCKING |
| AC-Mut-03 | **GIVEN** a config graph containing a cycle, **WHEN** validation runs before catalog registration, **THEN** the graph is rejected with error matching pinned regex `^cyclic config graph: (.+) -> (.+)$` (until Godot 4.6 cycle behavior has an approved engine spike — see Edge Cases). The marker-set walk has a depth limit of 8; deeper-than-8 chains also reject as a heuristic. | unit | `tests/unit/config/config_resource_cycle_test.gd` | BLOCKING |
| AC-Mut-04 | **GIVEN** source files under `src/gameplay/**/*.gd`, **WHEN** `tools/ci/check_config_mutation.sh` runs, **THEN** it applies pinned forbidden-pattern list at `tools/ci/forbidden_mutation_patterns.txt` covering at minimum: (a) `\bConfigCatalog\.get_typed\([^)]+\)\.\w+\s*=` (chained mutation); (b) `\bConfigCatalog\.[a-z_]+\.\w+\s*=` (direct member chain); (c) `\.set\("[^"]+",` against catalog-typed identifiers; (d) **local-variable aliasing** — any line of shape `(var\|const)\s+\w+\s*:\s*\w*Config\s*=\s*ConfigCatalog\.` followed within 50 lines by `<that-variable-name>\.\w+\s*=` is flagged. The script exits non-zero on positive-control fixture `tests/fixtures/ci/check_config_mutation/should_fail/` and zero on `should_pass/`. **BLOCKING** because typed-export direct assignment is not catchable at runtime; CI grep is the only enforcement path. | ci-grep | `tools/ci/check_config_mutation.sh` | BLOCKING |

### AC-Modifier — F-2 / F-3 Semantics

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Mod-01 | **GIVEN** `base.damage = 25`, range `[0, 999]`, modifiers `[Mul(1.5), Add(5)]` in any insertion order, **WHEN** `ConfigModifierEngine.apply(...)` runs, **THEN** `result.effective.damage == 45.0` in both orders (order-independence of Add+Mul). | unit | `tests/unit/config/config_modifier_engine_test.gd` | BLOCKING |
| AC-Mod-02 | **GIVEN** `base.damage = 25`, range `[0, 50]`, modifiers `[Mul(4.0), Add(20)]`, **WHEN** apply runs, **THEN** `result.effective.damage == 50.0` AND `result.clamped_fields == [&"damage"]` AND `MockLogger.info_calls` contains an entry matching pinned regex `^damage clamped 25\.0->180\.0->50\.0 by upgrade pipeline$`. | unit | `tests/unit/config/config_modifier_engine_test.gd` | BLOCKING |
| AC-Mod-03 | **GIVEN** two `Set` modifiers target the same field without explicit priority, **WHEN** `validate_modifier_list(...)` runs, **THEN** the modifier list is rejected with error matching `^Set conflict on (\w+) without priority rule$`. | unit | `tests/unit/config/config_modifier_engine_test.gd` | BLOCKING |
| AC-Mod-04 | **GIVEN** `Replace(projectile, proj_b)` with default copy semantics (`shared = false`), **WHEN** apply runs, **THEN** `result.effective.projectile` is field-equal to `proj_b` but `result.effective.projectile != proj_b` by reference (duplicate_deep was applied). | unit | `tests/unit/config/config_modifier_replace_test.gd` | BLOCKING |
| AC-Mod-04b | **GIVEN** `Replace(projectile, proj_b, shared = true)`, **WHEN** apply runs, **THEN** `result.effective.projectile == proj_b` (same reference) AND a CI gate (`tools/ci/check_shared_replace_rationale.sh`) verifies the modifier definition file contains a `# shared:` rationale comment matching pinned regex `^# shared:\s+\S{20,}` (at least 20 non-whitespace characters of rationale, prevents `# shared: x` defeats). Positive/negative-control fixtures cover both. | unit + ci-grep | `tests/unit/config/config_modifier_replace_test.gd` | BLOCKING |
| AC-Mod-05 | **GIVEN** 65 modifiers target one effective config, **WHEN** apply runs in strict mode, **THEN** the operation fails with `max_modifiers_per_effective_config exceeded`. | unit | `tests/unit/config/config_modifier_limit_test.gd` | BLOCKING |
| AC-Mod-05b | **GIVEN** 65 modifiers in release organised across multiple `ModifierLayer` instances (each with distinct `id` A..ZZ) so that after `apply_layers` flatten every modifier carries `_source_id` from its parent layer, with unique `modifier_uid` per instance, **WHEN** apply runs, **THEN** exactly 64 modifiers with sort-key first-64 by `(_source_id ASC, target_field ASC, modifier_uid ASC)` are applied (tertiary sort key prevents ties when two modifiers from the same upgrade share `_source_id` and `target_field`), the 65th is omitted, and `MockLogger.warn_calls` contains an entry matching pinned regex `^modifier cap reached: dropped 1 modifier\(s\)$`. | unit | `tests/unit/config/config_modifier_limit_test.gd` | BLOCKING |
| AC-Mod-06 | **GIVEN** `base.damage = 25`, range `[0, 999]`, modifiers `[Set(damage, 100), Add(damage, 10), Mul(damage, 2.0)]`, **WHEN** apply runs in any of the 6 permutations of insertion order, **THEN** `result.effective.damage == 220.0` in every permutation (Set establishes base 100, Add → 110, Mul → 220 — order-independent per F-2). | unit | `tests/unit/config/config_modifier_engine_test.gd` | BLOCKING |
| AC-Mod-07 | **GIVEN** modifier list `[Mul(damage, 0)]`, **WHEN** `validate_modifier_list(...)` runs, **THEN** the list is rejected with error matching pinned regex `^Mul\(\w+, 0\) forbidden — use Set\(\w+, 0\) for zero outcomes$`. | unit | `tests/unit/config/config_modifier_validation_test.gd` | BLOCKING |
| AC-Mod-08 | **GIVEN** `base.damage = 25`, modifiers producing `pre_clamp = +inf` (e.g., `[Mul(damage, 1e30), Mul(damage, 1e30)]`), **WHEN** apply runs under each `validation_mode` (`strict`, `clamp_and_warn`, `lenient_release`), **THEN** in every mode `result.effective` is `null` AND `result.failed_fields` contains exactly one `FailedField` with `field == &"damage"` and `reason == &"non_finite"`. | unit | `tests/unit/config/config_modifier_numeric_stability_test.gd` | BLOCKING |
| AC-Mod-09 | **GIVEN** parameterized fixtures of `(modifier_kind, field_type)` rejection pairs from the Rule 21 compatibility matrix — at minimum `Add(String)`, `Add(bool)`, `Mul(String)`, `Mul(bool)`, `Mul(Resource)`, `Replace(int)`, `Replace(float)`, `Replace(StringName)`, `Add(scalar)→Vector*` ambiguous-scalar — **WHEN** `validate_modifier_list(...)` runs against each pair, **THEN** every pair is rejected with error matching pinned regex `^\w+ on \w+ field forbidden: target type \w+, modifier kind \w+$`. | unit | `tests/unit/config/config_modifier_compatibility_matrix_test.gd` | BLOCKING |
| AC-Mod-10 | **GIVEN** modifier list `[Set(damage, "hello")]` where `damage: float`, **WHEN** `validate_modifier_list(...)` runs, **THEN** the list is rejected with error matching pinned regex `^Set type mismatch on \w+: expected \w+, got \w+$`. | unit | `tests/unit/config/config_modifier_validation_test.gd` | BLOCKING |
| AC-Mod-11 | **GIVEN** parameterized Vector-field fixtures: (a) `Mul(shake_amp: Vector2(8, 6), 0.5)` → `Vector2(4, 3)` (scalar broadcast); (b) `Mul(shake_amp, Vector2(0.5, 0))` → `Vector2(4, 0)` (per-component); (c) `Add(velocity: Vector2(10, 0), Vector2(5, 5))` → `Vector2(15, 5)` (component-wise add); (d) `Add(Vector2(10, 0), 5)` (scalar Add to Vector) is rejected at validation, **WHEN** apply runs against each scenario, **THEN** the numeric outcomes match the table and the rejection produces error `^Add scalar to Vector\* forbidden$`. | unit | `tests/unit/config/config_modifier_vector_test.gd` | BLOCKING |
| AC-Mod-12 | **GIVEN** `base.damage = 25` and modifiers `[Mul(damage, 1e-30), Mul(damage, 1e-30)]` so `mul_product = 1e-60 < mul_product_underflow_epsilon (1e-12)`, **WHEN** apply runs, **THEN** `result.effective` is `null` AND `result.failed_fields` contains exactly one `FailedField` with `field == &"damage"` and `reason == &"underflow"` regardless of `validation_mode`. | unit | `tests/unit/config/config_modifier_numeric_stability_test.gd` | BLOCKING |
| AC-Mod-13 | **GIVEN** `base.damage = 25`, range `[0, 999]`, modifiers `[Add(damage, -100)]`, **WHEN** apply runs, **THEN** `result.effective.damage == 0.0` AND `result.clamped_fields == [&"damage"]` (negative-Add hits min-clamp, recorded). | unit | `tests/unit/config/config_modifier_engine_test.gd` | BLOCKING |

### AC-Layer — F-3 Merged-Once Layer Composition

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Layer-01 | **GIVEN** `base.damage = 25`, difficulty `[Mul(damage, 0.8)]`, run/upgrades `[Add(damage, 10)]`, user-prefs `[]`, **WHEN** `ConfigModifierEngine.apply_layers(base, [...])` runs, **THEN** `result.effective.damage == 28.0` AND `MockResourceDuplicateSpy` reports `deep_copy_count == 1` and `shallow_copy_count == 0` across the call (verifies merged-once strategy AND that `_deep_copy` seam was used, not `duplicate(true)`). | unit | `tests/unit/config/config_modifier_layer_test.gd` | BLOCKING |
| AC-Layer-02 | **GIVEN** the same base and modifiers as AC-Layer-01 but with layers reordered to any permutation, **WHEN** `apply_layers` runs, **THEN** every permutation produces `result.effective.damage == 28.0` (merged-once strategy means layer order does not affect numeric outcome for Add+Mul). | unit | `tests/unit/config/config_modifier_layer_test.gd` | BLOCKING |
| AC-Layer-03a | **GIVEN** a `ModifierLayer{id=&"difficulty", modifiers=[Set(enemy_hp, 100)]}` and a `ModifierLayer{id=&"run_or_upgrade", modifiers=[Set(enemy_hp, 150)]}` with no priority rule (BOTH designer-side layers; `_source_id` is stamped from each parent layer's `id` at flatten), **WHEN** `apply_layers` runs, **THEN** `result.effective` is `null` and `result.failed_fields` contains exactly one `FailedField` with `field == &"enemy_hp"`, `reason == &"layer_set_conflict"`, and `sources == [&"difficulty", &"run_or_upgrade"]` (populated from each conflicting modifier's `_source_id`). | unit | `tests/unit/config/config_modifier_layer_test.gd` | BLOCKING |
| AC-Layer-03b | **GIVEN** a `ModifierLayer{id=&"designer_base", modifiers=[Set(screen_shake_amp, 6.0)]}` and a `ModifierLayer{id=&"user_preference", modifiers=[Set(screen_shake_amp, 0.0)]}` (Rule 24 user-pref override path; both Sets carry their parent layer's `_source_id` after flatten), **WHEN** `apply_layers` runs, **THEN** `result.effective.screen_shake_amp == 0.0`, `result.effective` is **not null**, `result.failed_fields` is empty, and `MockLogger.info_calls` contains an entry matching pinned regex `^user_preference Set wins on screen_shake_amp over designer_base$`. | unit | `tests/unit/config/config_modifier_layer_test.gd` | BLOCKING |
| AC-Layer-03c | **GIVEN** three `ModifierLayer` instances Setting the same field — `&"designer_base"` Sets `screen_shake_amp = 6.0`, `&"difficulty"` Sets `screen_shake_amp = 8.0` (would-be designer-side conflict per AC-Layer-03a), AND `&"user_preference"` Sets `screen_shake_amp = 0.0` (Rule 24 override) — **WHEN** `apply_layers` runs, **THEN** Rule 24 user-preference resolution runs **before** the merged-once flatten: both designer-side Sets are silently dropped, the user-preference Set wins, `result.effective.screen_shake_amp == 0.0`, `result.effective` is **not null**, `result.failed_fields` is empty (the would-be designer-side conflict is masked by user-pref override, not raised), and `MockLogger.info_calls` contains exactly one entry matching pinned regex `^user_preference Set wins on screen_shake_amp over (designer_base, difficulty\|difficulty, designer_base)$` (deterministic source-id ordering, comma-separated). | unit | `tests/unit/config/config_modifier_layer_test.gd` | BLOCKING |
| AC-Layer-04 | **GIVEN** all five layers empty (`[[], [], [], [], []]`), **WHEN** `apply_layers(base, layers)` runs, **THEN** `result.effective` field-equals `base` (identity), `result.clamped_fields == []`, `result.failed_fields == []`, AND `MockResourceDuplicateSpy.deep_copy_count == 1`. | unit | `tests/unit/config/config_modifier_layer_test.gd` | BLOCKING |

### AC-Schema — Schema Versioning (placeholder for later)

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Schema-01 | **GIVEN** the schema-version manifest at `src/core/config/SCHEMA_VERSIONS.md` (a Markdown table listing each `*Config` and its current `version: int`) AND a `.tres` saved with `BaseConfig.version = 1` against a current schema where `SCHEMA_VERSIONS.md` lists `version = 2` adding a new `@export` field with declared default, **WHEN** loaded against the current schema, **THEN** the new field receives its declared default and validation passes (additive change is non-breaking). A CI grep `tools/ci/check_schema_version_sync.sh` asserts every `*Config` source has `BaseConfig.version` matching the manifest. | unit | `tests/unit/config/base_config_schema_version_test.gd` | BLOCKING |
| AC-Schema-02 | **GIVEN** a `.tres` saved with `version = N` against a current schema with `version = M` where `M > N + 1` (gap exceeds one major version), **WHEN** loaded, **THEN** validation fails with error `"schema gap: saved version N, expected N+1 to M"` — the schema migration path is owned by Save / Persistence (#22) when it lands. | unit | `tests/unit/config/base_config_schema_version_test.gd` | ADVISORY (gated on #22 Save GDD) |

### AC-Preferences and Feel Groups

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Pref-01 | **GIVEN** base `ExplosionConfig.screen_shake_amp = 6.0` and a UserPreferences modifier emitting `[Mul(screen_shake_amp, 0.5)]` as the user-preference layer, **WHEN** `apply_layers(base, [...])` runs (merged-once with shake_amp's only modifier from the user-pref layer), **THEN** `result.effective.screen_shake_amp == 3.0` AND the catalog-owned `ConfigCatalog.get_typed(ConfigKeys.EXPLOSIONS, ExplosionConfig).screen_shake_amp` remains `6.0` (designer-owned instance untouched). | unit | `tests/unit/config/user_preferences_layer_test.gd` | BLOCKING |
| AC-Pref-02 | **GIVEN** a release build, **WHEN** user changes input deadzone or shake scale in settings, **THEN** UserPreferences emits new modifier objects, dependent consumers receive `layer_changed(&"user_preference", affected_keys)` where `affected_keys` is the union of **catalog config keys** whose fields were touched (e.g., `[&"explosions", &"controls"]` — NOT field names like `&"screen_shake_amp"`; UserPreferences aggregates `screen_shake_amp` to `&"explosions"` and `input_sensitivity` / `deadzone` to `&"controls"`), recompute on next-frame boundary (frame coherence, F-3), and `MockReloadSpy.reload_calls.is_empty() == true` after the preference change (no `ConfigCatalog.reload(...)` call). | integration | `tests/integration/config/user_preferences_runtime_test.gd` | BLOCKING |
| AC-Pref-03 | **GIVEN** local 2-player co-op with two gamepads, **WHEN** P1 sets `shake_scale = 0.5` and P2 keeps `shake_scale = 1.0`, **THEN** P1's effective camera shake amplitude is half of P2's (per-controller UserPreferences scope per F-3 prose). Per-session fields (`master_volume` etc.) remain shared. | integration | `tests/integration/config/user_preferences_coop_test.gd` | BLOCKING |
| AC-Pref-04 | **GIVEN** designer-base `ExplosionConfig.screen_shake_amp = 6.0` AND user_preference layer emits `[Set(screen_shake_amp, 0.0)]` (accessibility full-disable for vestibular sensitivity), **WHEN** `apply_layers` runs (Rule 24 user-pref Set precedence), **THEN** `result.effective.screen_shake_amp == 0.0`, `result.effective` is **not null**, `result.failed_fields` is empty, and the consumer receives a fully-functional config (designer Set is silently overridden, not in conflict). This is the canonical Pillar 5 accessibility full-off mechanism. | integration | `tests/integration/config/user_preferences_full_off_test.gd` | BLOCKING |
| AC-Feel-01 | **GIVEN** `explosion_punch_heavy` Feel Group registered in `CatalogConfig.feel_groups`, **WHEN** the catalog index generator runs, **THEN** the generated `design/generated/feel-groups-index.md` lists hit-stop, shake duration, shake amplitude and audio boost with canonical owner paths and no duplicated exported fields. **BLOCKING** because Feel Groups are a Pillar 2 obligation. | ci-grep | `tools/ci/check_config_feel_groups.sh` | BLOCKING |
| AC-Feel-02 | **GIVEN** a Feel Group `ConfigFieldRef` like `&"explosions.hit_stop_ms"` or 3-deep `&"explosions.feel.hit_stop_ms"`, **WHEN** catalog validation runs, **THEN** the ref resolves to an actual `@export` field on `ExplosionConfig` (or its declared sub-Resource). Unresolved refs fail catalog validation in `strict` (matching widened pinned regex `^Feel Group '\w+' has unresolved ref: [\w.]+$`) and log CRITICAL in `lenient_release`. Paths deeper than 3 segments are forbidden by F-5 syntax rule and rejected with `^Feel Group '\w+' ref too deep: [\w.]+$`. | unit | `tests/unit/config/feel_group_field_ref_test.gd` | BLOCKING |
| AC-Feel-03 | **GIVEN** `explosion_punch_heavy` Feel Group with 4 numeric fields (hit_stop_ms, screen_shake_ms, screen_shake_amp, low_frequency_boost) and `scale = 1.2`, **WHEN** the catalog synthesizes Feel Group modifiers and `apply_layers` runs against a baseline ExplosionConfig + AudioMixConfig, **THEN** all 4 fields scale by `1.2` proportionally (e.g., `hit_stop_ms: 100 → 120`), the synthetic modifiers ride the `designer_base` layer, and a user_preference `[Mul(screen_shake_amp, 0.5)]` AFTER the macro produces `screen_shake_amp = original × 1.2 × 0.5`. With `scale = 1.0` no synthetic modifiers are emitted (identity). With `scale = 0` validation rejects with `^feel_group '\w+' scale=0 forbidden — use Mul\(field, 0\) per-field rules$`. | unit | `tests/unit/config/feel_group_scale_test.gd` | BLOCKING |

### AC-CSV — Authoring Back-End

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-CSV-00 | **GIVEN** the Config Catalog ADR has selected a CSV pipeline, **WHEN** project setup runs, **THEN** the pipeline entry point exists and is documented. *Status: BLOCKING (ADR-blocked: Config Catalog ADR — pipeline choice is `EditorImportPlugin` vs build-script; ADR must address (a) headless-CI execution path, (b) imported-artifact VCS policy, (c) determinism of import output).* | integration | `tests/integration/config/csv_pipeline_presence_test.gd` | BLOCKING (ADR-blocked) |
| AC-CSV-01 | **GIVEN** valid `enemies.csv`, **WHEN** the import pipeline runs, **THEN** the catalog exposes `EnemyListConfig` containing one validated config instance per row. | integration | `tests/integration/config/csv_import_test.gd` | BLOCKING |
| AC-CSV-02 | **GIVEN** gameplay scripts under `src/gameplay/**`, **WHEN** `tools/ci/check_no_gameplay_csv_loads.sh` runs, **THEN** it applies pinned regex `\b(load\|preload\|ResourceLoader\.load)\s*\(\s*"res://[^"]*\.csv"` (literal alternation; covers `load(...)`, `preload(...)`, and `ResourceLoader.load(...)`) and exits non-zero if any matches occur outside `tools/import/` and `tests/`. Positive- and negative-control fixtures cover all three forms under `tests/fixtures/ci/check_no_gameplay_csv_loads/`. | ci-grep | `tools/ci/check_no_gameplay_csv_loads.sh` | BLOCKING |
| AC-CSV-03 | **GIVEN** duplicate CSV row ids, **WHEN** import runs, **THEN** import fails with duplicate-id error. | integration | `tests/integration/config/csv_import_test.gd` | BLOCKING |

### AC-Budget — F-4 Boot and Modifier Performance

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Budget-00 | **GIVEN** the boot-budget test fixture catalog at `tests/fixtures/config/mvp_catalog/`, **WHEN** the fixture inventory is enumerated, **THEN**: (a) the fixture contains **≥17 distinct `*Config` instances** covering every canonical owner listed in §C's Interactions table (TankMovementConfig, DamageResolutionConfig, ResourcesConfig, PrimaryWeaponConfig, ChargedWeaponConfig, ArmorCounterConfig, ExplosionConfig, UpgradeListConfig, EnemyListConfig, BossListConfig, BossConfig, DropTableConfig, CoOpConfig, CameraConfig, VFXConfig, AudioMixConfig, CatalogConfig); (b) **≥1 list-typed config has ≥30 rows** (e.g., `EnemyListConfig.rows`) so per-row validation cost is exercised against F-4's `validate_ms_per_row ≤ 0.05 ms` alarm; (c) ≥1 config registers cross-config invariants spanning ≥2 keys so the catalog-invariant stage is exercised; (d) a manifest at `tests/fixtures/config/mvp_catalog/MANIFEST.md` enumerates exact cardinalities so AC-Budget-01's measurements are reproducible cross-machine. **Required because AC-Budget-01's trimmed-mean assertion is meaningless without a fixed fixture scale.** | unit | `tests/unit/config/mvp_catalog_fixture_inventory_test.gd` | BLOCKING |
| AC-Budget-01 | **GIVEN** the MVP catalog (per AC-Budget-00 fixture) and a CI orchestrator that invokes `godot --headless --quit-after 1` as a fresh process per measurement (the documented cold-cache mechanism — F-4 specifies; Godot 4.6 has no public single-process cache-clear API), **WHEN** the orchestrator runs 1 warm-up invocation followed by 11 measurement invocations with `verbose_load_logging = false`, **THEN**: (a) compute trimmed-mean (drop top 2 + bottom 1, average remaining 8) and assert `trimmed_mean(samples) < 0.8 × boot_budget_ms_ci_safety` (default 500 ms → target 400 ms = 20% headroom); (b) `p90(samples) < 1.2 × trimmed_mean` (noise tolerance); (c) report includes per-config `file_load_ms` / `validate_ms` / `catalog_invariant_ms` breakdown; (d) on failure, report writes to `production/qa/evidence/boot-budget-[date].md`. | integration | `tests/integration/config/config_boot_budget_test.gd` + `tools/ci/run_boot_budget.sh` orchestrator | BLOCKING |
| AC-Budget-02 | **GIVEN** warm-cache reference hardware measurement (provisional baseline: Steam Deck OLED — Zen 2 4C/8T, RDNA 2, 16 GB LPDDR5; final spec pinned in Config Catalog ADR), **WHEN** release-readiness smoke runs, **THEN** catalog load is recorded with: hardware spec, build commit hash, sample count, median, p95, max, screenshot of profiler, sign-off line in `production/qa/evidence/boot-budget-reference.md`. | manual | `production/qa/evidence/boot-budget-reference.md` | ADVISORY (gated on ADR reference-hardware decision) |
| AC-Budget-03 | **GIVEN** modifiers have not changed AND no `layer_changed` signal has fired, **WHEN** a consumer requests effective config across 60 frames, **THEN** `ConfigModifierEngine.apply(...)` is called once, not once per frame. | unit | `tests/unit/config/config_modifier_cache_test.gd` | BLOCKING |
| AC-Budget-04 | **GIVEN** source files under `src/gameplay/**`, **WHEN** `tools/ci/check_no_per_frame_apply.sh` runs against `_process(`/`_physics_process(` bodies with pinned regex `ConfigModifierEngine\.apply(?:_layers)?\s*\(`, **THEN** any hit fails CI on positive-control fixture; zero hits on approved control. **Promoted from ADVISORY to BLOCKING** because CI grep is the only enforcement seam against per-frame `apply` regressions (same logic that promoted AC-Mut-04). | ci-grep | `tools/ci/check_no_per_frame_apply.sh` | BLOCKING |
| AC-Budget-05 | **GIVEN** the MVP catalog measurement from AC-Budget-01, **WHEN** the orchestrator's per-config breakdown is summed by category, **THEN**: (a) `Σ file_load_ms ≤ 300 ms`; (b) `Σ validate_ms ≤ 100 ms`; (c) `Σ catalog_invariant_ms ≤ 50 ms`. Aggregate sub-budgets are the AUTHORING targets (per-instance ceilings in F-4 are regression-attribution alarms only). On any sub-budget breach, CI logs the breaching category and offending configs but does NOT fail unless the total `total_load_ms` also breaches AC-Budget-01. | integration | `tests/integration/config/config_boot_budget_aggregate_test.gd` | BLOCKING |
| AC-Budget-06 | **GIVEN** a consumer subscribed to `ConfigCatalog.layer_changed` with a cached `effective_cfg` for catalog key `&"explosions"`, **WHEN** the orchestrator runs 60 idle frames with no `layer_changed` emission, **THEN** `MockResourceDuplicateSpy.deep_copy_count == 0` across the 60-frame window (cache invalidation contract — consumers do not recompute without signal). After one `layer_changed(&"user_preference", [&"explosions"])` emission (catalog-key payload per D.5), `deep_copy_count == 1` on the next frame's apply call. A `layer_changed(&"user_preference", [&"controls"])` emission to the same consumer triggers NO recompute (key does not overlap). | integration | `tests/integration/config/config_cache_invalidation_test.gd` | BLOCKING |

### AC-Build-Mode and Public API

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Build-01 | **GIVEN** non-debug code references `debug_config`, **WHEN** export CI runs `tools/ci/check_debug_config_refs.sh` with pinned regex `\bdebug_config\b` scoped against files NOT under `src/**/debug/**` and NOT under `tests/**`, **THEN** export aborts with offending file paths and line numbers. Positive- and negative-control fixtures under `tests/fixtures/ci/check_debug_config_refs/`. | ci-grep | `tools/ci/check_debug_config_refs.sh` | BLOCKING |
| AC-Build-02 | **GIVEN** release export, **WHEN** any code calls `ConfigCatalog.reload(...)`, **THEN** it returns `false`, emits one error, and leaves catalog state unchanged. | unit | `tests/unit/config/config_catalog_hot_reload_test.gd` | BLOCKING |
| AC-Build-03 | **GIVEN** release export with `verbose_load_logging = true`, **WHEN** export CI runs `tools/ci/check_catalog_release_invariants.sh` (which loads `res://config/catalog_config.tres` via `ConfigFile.load("res://config/catalog_config.tres")` then asserts `verbose_load_logging == false` on the parsed resource — NOT a regex grep, because `.tres` files are structured), **THEN** build aborts with error `^catalog release invariant: verbose_load_logging must be false in release$`. Positive- and negative-control fixtures under `tests/fixtures/ci/check_catalog_release_invariants/`. | ci-grep | `tools/ci/check_catalog_release_invariants.sh` | BLOCKING |
| AC-API-01 | **GIVEN** the public-API manifest at `src/core/config/PUBLIC_API.md` containing one row per public symbol in a Markdown table with columns `Symbol \| Kind \| Stability` (where `Symbol` is the fully-qualified name like `ConfigCatalog.get_typed`, `Kind` ∈ `{class, func, signal, const}`, `Stability` ∈ `{stable, beta}`), **WHEN** `tools/ci/check_config_api_docs.sh` runs, **THEN** it parses the `Symbol` column and asserts each appears in `src/core/config/**/*.gd` preceded by a `##` doc comment line. Symbols in source not listed in the manifest also fail. Positive- and negative-control fixtures under `tests/fixtures/ci/check_config_api_docs/`. | ci-grep | `tools/ci/check_config_api_docs.sh` | BLOCKING |
| AC-API-02 | **GIVEN** generated `ConfigKeys` constants and the catalog manifest at `res://config/catalog_manifest.tres`, **WHEN** `tools/ci/check_config_keys_sync.sh` runs, **THEN** every `key` field in the manifest's `entries: Array[CatalogEntry]` exists as a `ConfigKeys` constant (and vice versa), failing on any mismatch. **BLOCKING** because out-of-sync `ConfigKeys` produces silent `null` returns at consumer sites. Positive/negative-control fixtures under `tests/fixtures/ci/check_config_keys_sync/`. | ci-grep | `tools/ci/check_config_keys_sync.sh` | BLOCKING |
| AC-API-03 | **GIVEN** `project.godot`, **WHEN** `tools/ci/check_autoload_order.sh` runs, **THEN** the script uses `godot --headless --script tools/ci/check_autoload_order.gd` (which loads `project.godot` via `ConfigFile.load(...)` then iterates `get_section_keys("autoload")`) and asserts `keys[0] == "ConfigCatalog"` AND the value matches `^\*?res://src/core/config/config_catalog\.gd$` (script-rooted Autoload per Rule 26; leading `*` enable prefix accepted). Positive/negative-control fixtures under `tests/fixtures/ci/check_autoload_order/`. | ci-grep | `tools/ci/check_autoload_order.sh` + `.gd` helper | BLOCKING |
| AC-API-04 | **GIVEN** every Autoload registered in `project.godot`'s `[autoload]` section EXCEPT `ConfigCatalog` itself, **WHEN** `tools/ci/check_autoload_await_ready.sh` runs, **THEN** for each such autoload's `.gd` source: if the `_ready()` body contains `ConfigCatalog.get_typed`/`has`/`list_all`, the body MUST also contain `await ConfigCatalog.await_ready()` BEFORE that call (Rule 25). The script applies pinned regex `func _ready\(\)` block extraction and asserts ordering. Positive/negative-control fixtures under `tests/fixtures/ci/check_autoload_await_ready/`. | ci-grep | `tools/ci/check_autoload_await_ready.sh` | BLOCKING |

### AC-Seams — Test Seam Substitution

| ID | Criterion | Test type | Location | Gate |
|----|-----------|-----------|----------|------|
| AC-Seams-00 | **GIVEN** the Test Infrastructure GDD (#27) has defined contracts for the following mocks: `MockBootHandler` (`abort_called: bool`, `abort_reason: String`); `MockLogger` (`info_calls`, `warn_calls`, `error_calls: Array[Dictionary]`); `MockConfigProvider` (extends `ConfigReader`, returns fixture configs); `MockReloadSpy` (`reload_calls: Array[Dictionary]`); `MockResourceDuplicateSpy` (`deep_copy_count: int`, `shallow_copy_count: int`, `last_subject: Resource`; substitutes `ConfigModifierEngine._deep_copy` via `set_deep_copy_seam(Callable)`); `MockBuildMode` (`is_debug: bool`); `MockCatalogInvariantSpy` (`check_call_count: int`, `last_invariant_id: StringName`), **WHEN** these mocks are used in any AC above, **THEN** their interface contracts are honored. *Status: precondition-marker; until #27 is authored, all `Mock*`-dependent BLOCKING ACs are gated on it. `MockClock` is NOT required for Config — removed from this list (was in second-pass enumeration); ownership belongs to consumer GDDs that need it.* | precondition | (Test Infrastructure GDD #27) | BLOCKING (gates AC-Load/Lookup/Mut/Inv/Layer/Pref/Budget) |
| AC-Seams-01 | **GIVEN** a `MockConfigProvider` returning a fixture `TankMovementConfig` with `acceleration = 9999`, **WHEN** test calls `ConfigCatalog.set_provider(mock)` then `ConfigCatalog.get_typed(ConfigKeys.TANK_MOVEMENT, TankMovementConfig)`, **THEN** the returned config's `acceleration == 9999`. AND `ConfigCatalog.set_provider(null)` (or `reset_provider()`) restores production behavior verified by a follow-up `get_typed` returning the production fixture. | unit | `tests/unit/config/config_provider_substitution_test.gd` | BLOCKING |
| AC-Seams-02 | **GIVEN** source files outside `tests/**`, **WHEN** `tools/ci/check_set_provider_isolated.sh` runs with pinned regex `\bConfigCatalog\.set_provider\b`, **THEN** zero hits (production code MUST NOT call `set_provider`). | ci-grep | `tools/ci/check_set_provider_isolated.sh` | BLOCKING |

### Coverage Map

| Section C Rule / Formula | Covered by |
|---|---|
| No hardcoded gameplay values + positive flow (Rule 1) | AC-Flow-01, AC-Load-08, AC-Mut-04 |
| One canonical owner / catalog index (Rules 2, 6) | AC-Feel-01, AC-API-02 |
| BaseConfig + `@abstract func validate()` (Rule 4) | AC-Load-01, AC-Load-07 |
| Staged validation (F-1, including per-config independence) | AC-Inv-01..05, AC-Load-02..03b |
| Loaded once via catalog (Rule 5) | AC-Load-01, AC-Load-09 |
| Lookup API (get_typed) (Rules 7-8) | AC-Lookup-01-debug/release, AC-Lookup-02-debug/release, AC-Lookup-03 |
| `await_ready` terminal-state safety (D.5) | AC-Lookup-04 |
| Read-only catalog + effective copies (Rules 11, 12) | AC-Mut-01 (advisory), AC-Mut-02, AC-Mut-04 |
| Cyclic graph rejection (Rule 20 cycle detection) | AC-Mut-03 |
| Deterministic modifiers (F-2) | AC-Mod-01..13 |
| Modifier-type compatibility matrix (Rule 21) | AC-Mod-09 |
| `Set` type-mismatch rejection | AC-Mod-10 |
| Vector field semantics (F-2 Vector subsection) | AC-Mod-11 |
| Numeric stability — non-finite + underflow (F-2) | AC-Mod-08, AC-Mod-12 |
| Negative-Add min-clamp coverage | AC-Mod-13 |
| Modifier cap (release deterministic-sort with `modifier_uid` tiebreaker) | AC-Mod-05, AC-Mod-05b |
| Shared:true Replace path | AC-Mod-04b |
| Mul(0) rejection | AC-Mod-07 |
| F-3 layer composition (merged-once + identity) | AC-Layer-01..04 |
| Designer-side layer Set conflict | AC-Layer-03a |
| User-preference Set override (Rule 24) | AC-Layer-03b |
| User-preference Set masks compound designer-side conflict | AC-Layer-03c |
| `ModifierLayer` + `_source_id` propagation contract (D.5) | AC-Layer-03a, AC-Layer-03b, AC-Layer-03c, AC-Mod-05b |
| User Preferences layer + per-controller scope | AC-Pref-01..03 |
| Pillar 5 accessibility full-off | AC-Pref-04 |
| Feel Groups + field-ref drift + bulk tuning | AC-Feel-01, AC-Feel-02, AC-Feel-03 |
| Schema versioning + manifest sync | AC-Schema-01..02 |
| CSV authoring-only | AC-CSV-00..03 |
| Boot/perf budgets — aggregate + per-instance + cache invalidation | AC-Budget-00..06 |
| Per-frame apply ban (BLOCKING) | AC-Budget-04 |
| Debug/release invariants | AC-Build-01..03 |
| Public API docs/keys/autoload + downstream `await_ready` | AC-API-01..04 |
| Test seams (mocks + DI) | AC-Seams-00..02 |
| Catalog invariant registration + spy | AC-Inv-04 |
| `clamped_fields` log emission | AC-Mod-02 |

## Open Questions

- **Q-1: ~~Should `ConfigCatalog` be a true Godot Autoload, or a script-side
  service-locator singleton?~~ — RESOLVED in revision.**
  Per Rule 22, `ConfigCatalog` is a Godot Autoload registered as the first
  entry in `project.godot`. Godot 4.6 has no viable alternative for a
  single-instance, signal-emitting, boot-time-loading service of this shape.
  The Config Catalog ADR formalises the CI ordering check and locks the
  autoload class path; it does not re-litigate the choice. **No longer blocks
  consumer GDDs.**

- **Q-2: How are platform-conditional defaults expressed?** (e.g.,
  `screen_shake_amp` should default lower on Steam Deck handheld than on a 32"
  desktop monitor.)
  *Why open*: the catalog is currently single-instance. Choices are (a)
  per-platform `.tres` overrides selected at boot via `OS.get_name()`, (b) a
  `platform_overrides:` block inside each config, or (c) deferring the problem
  until accessibility settings exist (Pillar 5 obligation).
  *Owner*: `game-designer` + `godot-specialist`.
  *Resolution target*: before Camera, VFX or Audio Feedback GDDs are authored.

- **Q-3: How does the modifier preview tool (Section E "clamped-out",
  Section J "Future") integrate with the catalog?**
  *Why open*: it's currently described as a vague "future editor plugin".
  Whether it ships as a Godot editor plugin, a CLI script, or as part of the
  Inspector via `EditorInspectorPlugin` will be decided when the Upgrades GDD
  makes the modifier UX a real concern.
  *Owner*: `tools-programmer` + `economy-designer`.
  *Resolution target*: Upgrades GDD Phase 3.

- **Q-4: What is the audit-trail expectation for tuning changes?**
  *Why open*: the Section A "single audit trail for tuning changes" claim
  assumes git diff is the audit trail (since `.tres` is text). If the team
  eventually wants per-knob change logs, balance-history graphs, or
  A/B-tested release branches, additional tooling is needed.
  *Owner*: `producer` + `analytics-engineer`.
  *Resolution target*: post-MVP, before live-ops planning.

- **Q-5: Translation / localization of human-readable strings inside
  Configs.**
  *Why open*: a few configs may contain player-visible strings (upgrade
  names, boss names, dialogue tags). Currently no rule about whether those
  live in Config or in `tr()` keys.
  *Owner*: `localization-lead` (when one exists).
  *Resolution target*: when the Localization system enters design.

- **Q-6: Does the catalog support "live preview" mode for Inspector edits
  during a running play-in-editor session?**
  *Why open*: stronger than `reload(name)`, this would re-emit a
  `config_changed(name)` signal that gameplay listens to in debug. Useful
  for tweaking explosion shake while a tank is mid-explosion. Decision
  deferred to first time it's actually needed; the architecture (read-only
  at runtime, copies via `duplicate_deep`) is signal-bus-friendly so adding
  this later is non-breaking.
  *Owner*: `gameplay-programmer` + `godot-specialist`.
  *Resolution target*: Polish phase, but `clamp_and_warn` editor iteration mode must exist before feel-critical tuning begins.

- **Q-7: ~~Does the Feel Group system get a bulk-tuning Inspector plugin?~~ —
  PARTIALLY RESOLVED in third revision.**
  Bulk-tuning *mechanism* now ships in MVP via the `feel_group.scale` macro
  modifier (F-5): a single `scale: float` field on each `FeelGroup` resource
  multiplies all numeric fields in the bundle proportionally during apply.
  AC-Feel-03 verifies. The custom `EditorInspectorPlugin` slider UI for
  *live* bulk-tuning during play-in-editor is still deferred to first
  polish milestone — but the underlying mechanism is no longer the
  blocker. AC-Feel-01 and AC-Feel-02 are both BLOCKING in MVP.
  *Owner*: `tools-programmer` + `game-designer`.
  *Remaining work*: live-tuning slider UI (Polish phase).
