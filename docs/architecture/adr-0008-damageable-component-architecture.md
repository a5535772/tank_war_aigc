# ADR-0008: DamageableComponent2D Architecture

## Status

**Accepted** (2026-07-31 — godot-specialist architecture lock; covers 7 GDD-deferred technical requirements from damage-resolution.md. 2026-07-31 amendment: ordering mechanism corrected from hallucinated signal priority to `Node.process_physics_priority` per ADR-0007; emitters emit during default-priority `_physics_process(delta)`.)

## Date

2026-07-31

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6 |
| **Domain** | Core (Component Architecture / Combat / Signals) |
| **Knowledge Risk** | **LOW** — typed signals, `call_deferred`, `Timer` nodes, `CONNECT_ONE_SHOT`, `has_method()` are all established Godot patterns pre-dating the LLM cutoff. The only post-cutoff consideration is `RefCounted` as immutable event carrier (verified in ADR-0004, no blocker). |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`; `docs/engine-reference/godot/deprecated-apis.md` (no string-based connects); `docs/architecture/adr-0001-config-catalog-architecture.md` (established ADR style); `docs/architecture/adr-0004-combat-event-bus.md` (sister combat ADR, Accepted); `design/gdd/damage-resolution.md` (7 TRs); `design/gdd/tank-movement.md` (knockback cross-system contract); `design/gdd/test-infrastructure.md` (CR-6a _test_reset()) |
| **Post-Cutoff APIs Used** | None |
| **Verification Required** | None — all patterns are well-established in Godot 4.x; no engine spike needed. Ram-dedup TTL implementation (Dict-based timestamp tracking vs SceneTreeTimer) has two valid implementations; both are covered in Alternatives Considered. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0001 (Accepted, Config Catalog architecture); ADR-0004 (Accepted, CombatEventBus — DamageableComponent2D publishes to bus using its established event shape and ID allocation) |
| **Enables** | Damage Resolution (#12) implementation; Explosions (#5) spatial query integration; Armor Counter (#4) invulnerability integration; Tank Movement (#1) knockback cross-system contract; Resources (#13) event consumption |
| **Blocks** | All combat implementation stories that deal damage, apply invulnerability, or consume damage events |
| **Ordering Note** | This ADR locks the component architecture *before* implementation begins. ADR-0004 must be Accepted before publishing events to the bus; local signals work immediately. TR-dam-002 and TR-dam-005 are already addressed by ADR-0004; this ADR documents their integration with the component. |

## Context

### Problem Statement

The Damage Resolution GDD (`damage-resolution.md`, system #12) provides a complete mechanical design but explicitly defers seven architectural decisions to the architecture layer (TR-dam-001 through TR-dam-009, excluding TR-dam-002/005 which are covered by ADR-0004). Without this ADR Accepted:

- **Component shape is undefined**: Is it an Autoload registry or a mounted Node per-entity?
- **Group membership has race conditions**: `_enter_tree()` group join without `call_deferred` causes same-frame lookup races.
- **Invulnerability lifecycle leaks**: `SceneTreeTimer` references survive component removal, causing callbacks on zombie nodes; no multi-instance guard breaks assumptions.
- **Ram dedup ownership is ambiguous**: Movement and Damage both need per-contact tracking; without a single correctness owner, duplicate damage or missed dedup occurs.
- **Hit-stop merge semantics are unspecified**: Window duration, MAX vs SUM rule, and local vs global distinction affect every combat feedback consumer.
- **Knockback units cross system boundary**: Without a force-unit contract, Damage and Movement each apply their own mass division, resulting in double-division or no-division bugs.
- **Explosion query ownership creates duplication**: If Damage re-runs `intersect_shape()`, explosion occlusion and ring detection diverge; the same contact is processed twice with different results.

### Current State

The GDD defines:
- A complete 4-tier Feedback Tier System (CR-2.5)
- `DamageEvent` RefCounted payload shape (CR-6)
- Local signal emission order (CR-7)
- `take_damage()` parameter list (CR-6)
- Per-source invulnerability rules (CR-4)
- Ram dedup key structure (Edge Cases)
- Hit-stop 50ms window (CR-3 step 9)
- Knockback force formula (CR-3 step 8)
- Explosion falloff pure function (CR-3 step 4)

The GDD *does not* define:
- Whether the system is Autoload-based or component-based
- Group membership lifecycle and race-avoidance patterns
- Timer vs manual-tracking implementation choices for TTLs
- Hit-stop merge rule precise semantics (MAX vs SUM, window extension)
- The exact cross-system boundary for knockback mass division
- The one-way contract for explosion spatial query pass-through

### Constraints

- **Godot 4.6 only**: No C#, no GDExtension; pure GDScript Node component
- **Testable architecture**: Must support `_test_reset()` per Test Infrastructure CR-6a
- **CombatEventBus integration**: Must reuse ADR-0004's event shape and ID allocation
- **Cross-system contracts**: Must not impose SceneTree traversal on consumers; parent implements `apply_external_force()` via duck typing (`has_method()`)
- **No hard dependencies**: Component must work without Explosions system (for unit tests and vertical-slice subsets)
- **Performance**: O(1) per damage event; O(N) per source for invulnerability (N ≤ 4 in practice: dash/hit/duang/friendly); 64-entry hard cap on ram dedup

### Requirements

This ADR must lock:
1. Component node shape, group membership lifecycle, and multi-instance guard
2. Per-source invulnerability tracking with child Timer nodes and CONNECT_ONE_SHOT
3. Ram dedup sole-ownership in Damage with Dict-based TTL tracking
4. Hit-stop 50ms merge window with MAX rule and local/global distinction
5. Knockback force-unit cross-system contract (raw acceleration from Damage)
6. Explosion spatial query ownership separation (one-way pass-through)
7. `_test_reset()` seam for test isolation per Test Infrastructure CR-6a

## Decision

### Architecture

```
CharacterBody2D (Parent Node, e.g. Tank / Enemy)
  ├── DamageableComponent2D (mounted Node, this ADR)
  │     ├── max_health: int          (exported config)
  │     ├── current_health: int
  │     ├── health_percent: float
  │     ├── _invulnerable_timers: Dictionary[StringName, Timer]
  │     │     ├── Timer (child node, source "dash")   → CONNECT_ONE_SHOT
  │     │     ├── Timer (child node, source "hit")    → CONNECT_ONE_SHOT
  │     │     ├── Timer (child node, source "duang")  → CONNECT_ONE_SHOT
  │     │     └── Timer (child node, source "friendly") → CONNECT_ONE_SHOT
  │     ├── _recent_ram_sources: Dictionary[(int, int), float]
  │     ├── _hitstop_window_start: float
  │     ├── _current_max_hitstop: int
  │     ├── _has_damageable_group: bool
  │     │
  │     ├── _enter_tree() → call_deferred(add_to_group "damageable")
  │     │               → add_to_group "has_damageable" (guard)
  │     ├── _exit_tree() → remove_from_group "damageable"
  │     │                → cancel all child Timers
  │     │                → remove_from_group "has_damageable"
  │     │
  │     ├── take_damage(amount, instigator, source, damage_type, ...)
  │     ├── add_invulnerability(duration_ms, source)
  │     ├── remove_invulnerability(source)
  │     ├── is_invulnerable() -> bool
  │     ├── apply_knockback(direction, force, duration_ms, triggers_knockback)
  │     │     → parent.has_method("apply_external_force") ? call parent : skip
  │     ├── _test_reset()
  │     │     → health = max_health
  │     │     → cancel all invulnerability timers
  │     │     → clear _recent_ram_sources
  │     │     → reset hitstop window state
  │     │
  │     ├── (Local Signals)
  │     ├───→ health_changed(entity_id, old, new, max)
  │     ├───→ damage_taken(entity_id, event: DamageEvent)
  │     ├───→ knockback_applied(entity_id, force, direction, duration_ms, source, triggers_knockback)
  │     ├───→ hitstop_started(entity_id, duration_ms, is_global)
  │     ├───→ entity_died(entity_id, killer_id, damage_type, death_position)
  │     ├───→ invincibility_started(entity_id, duration_ms, source)
  │     └───→ invincibility_ended(entity_id, source)
  │
  ├── CollisionShape2D
  ├── Node2D chassis_pivot
  └── Node2D turret_pivot

                                  ↓ publishes to
                          CombatEventBus (Autoload #2)
                                  ↓ subscribers consume
                          Resources (#13), VFX (#24), Audio (#23), HUD (#18)

Group Membership:
  "damageable"     → all entities that can take damage (queried by Explosions)
  "has_damageable" → guard group: prevents double DamageableComponent2D on same node
```

### Key Interfaces

```gdscript
# DamageableComponent2D.gd — mounted Node component for damage-sensitive entities
class_name DamageableComponent2D extends Node

# Feedback Tier System (single source of truth for all damage feedback)
enum FeedbackTier {
    TIER_A,  # Clean hit: final_damage > 0
    TIER_B,  # Grazing contact: final_damage = 0 but physical contact occurred
    TIER_C,  # Blocked/invulnerable/friendly: invulnerable factor active
    TIER_D   # No contact: take_damage() not called
}

enum DamageType { DIRECT, EXPLOSION, RAM, ENVIRONMENT }
enum BlockType { DASH_INVULN, HIT_INVULN, DUANG_COUNTER, FRIENDLY_FIRE }

# --- Config (exported for per-entity tuning, loaded from DamageConfig via ConfigCatalog) ---
@export var max_health: int = 100
@export var hitstop_merge_window_ms: int = 50  # 50ms = TR-dam-007 locked value
@export var ram_dedup_ttl_ms: int = 500        # 500ms = TR-dam-006 locked value
@export var max_ram_entries: int = 64           # 64-entry cap = TR-dam-006 locked value

# --- Runtime State ---
var current_health: int = max_health
var _invulnerable_timers: Dictionary[StringName, Timer] = {}  # source → Timer
var _recent_ram_sources: Dictionary = {}  # (dash_id, target_id) → timestamp_ms
var _hitstop_window_start: float = -1.0   # timestamp of current merge window
var _current_max_hitstop: int = 0         # max hitstop within current window
var _entity_id: int = -1                  # cached get_instance_id() of parent

# --- Signals (local, per-entity) ---
signal health_changed(entity_id: int, old_health: int, new_health: int, max_health: int)
signal damage_taken(entity_id: int, event: DamageEvent)  # ALL contact events
signal knockback_applied(entity_id: int, force: float, direction: Vector2,
                         duration_ms: int, source: StringName, triggers_knockback: bool)
signal hitstop_started(entity_id: int, duration_ms: int, is_global: bool)
signal entity_died(entity_id: int, killer_id: int, damage_type: int, death_position: Vector2)
signal invincibility_started(entity_id: int, duration_ms: int, source: StringName)
signal invincibility_ended(entity_id: int, source: StringName)

# --- Lifecycle ---

func _enter_tree() -> void:
    # Guard: prevent multiple DamageableComponent2D on same node
    if get_parent().is_in_group("has_damageable"):
        push_error("DamageableComponent2D already mounted on parent node")
        queue_free()
        return
    
    # Join guard group synchronously (prevents race on this component itself)
    get_parent().add_to_group("has_damageable")
    
    # Deferred join to damageable group avoids same-frame lookup races
    # (Explosions querying the group in same physics tick)
    call_deferred("_join_damageable_group")
    
    _entity_id = get_parent().get_instance_id()
    current_health = max_health

func _join_damageable_group() -> void:
    if is_instance_valid(self):
        add_to_group("damageable")

func _exit_tree() -> void:
    remove_from_group("damageable")
    if is_instance_valid(get_parent()):
        get_parent().remove_from_group("has_damageable")
    
    # Clean up all child timers to prevent zombie callbacks
    for source: StringName in _invulnerable_timers:
        var timer: Timer = _invulnerable_timers[source]
        if is_instance_valid(timer):
            timer.stop()
            timer.queue_free()
    _invulnerable_timers.clear()

# --- Public API ---

## Main damage entry point — called by all damage sources
## explosion_distance_factor: passed by Explosions (#5), Damage never queries physics
func take_damage(
        amount: float,
        instigator: Node = null,
        source: Node = null,
        damage_type: DamageType,
        hit_position: Vector2,
        is_weakpoint: bool = false,
        knockback_override: float = -1.0,
        hit_normal: Vector2 = Vector2.ZERO,
        weapon_type: int = 0,
        dash_id: int = -1,
        action_id: int = -1,
        batch_id: int = -1,
        feedback_profile: int = 0,
        explosion_distance_factor: float = 1.0  # Pass-through from Explosions (#5)
) -> void:
    if current_health <= 0:
        # Dying/Dead entity: contact only, no damage
        _emit_tier_b_contact(instigator, source, damage_type, hit_position)
        return
    
    # --- Ram dedup (sole ownership in Damage, TR-dam-006) ---
    if damage_type == DamageType.RAM and dash_id != -1:
        var ram_key = [dash_id, _entity_id]
        if _is_ram_key_active(ram_key):
            # Already hit by this dash in TTL window: Tier B only
            _emit_tier_b_contact(instigator, source, damage_type, hit_position)
            return
        _record_ram_contact(ram_key)
    
    # --- Invulnerability check (TR-dam-004) ---
    var invulnerable_source: StringName = _get_active_invulnerability_source()
    if invulnerable_source != "":
        _emit_tier_c_blocked(instigator, source, damage_type, hit_position,
                             invulnerable_source, hit_normal)
        return
    
    # --- Friendly fire check ---
    var instigator_player_id: int = -1
    if is_instance_valid(instigator) and instigator.has_method("get_player_index"):
        instigator_player_id = instigator.get_player_index()
    
    var target_player_id: int = -1
    if get_parent().has_method("get_player_index"):
        target_player_id = get_parent().get_player_index()
    
    if instigator_player_id != -1 and target_player_id != -1 and instigator_player_id == target_player_id:
        # Self damage disabled (CR-1 rule)
        _emit_tier_c_blocked(instigator, source, damage_type, hit_position,
                             "friendly", hit_normal)
        return
    
    # --- Final damage calculation (GDD CR-3 formulas) ---
    var calculated_damage: float = max(amount, 0.0)
    if is_weakpoint:
        calculated_damage *= 2.0  # WEAKPOINT_MULTIPLIER from Config
    calculated_damage *= explosion_distance_factor
    
    # Min damage rules (TR-dam-003 Feedback Tier determines this)
    var min_damage: int = 0
    if damage_type == DamageType.DIRECT or damage_type == DamageType.RAM:
        min_damage = 1
    elif damage_type == DamageType.EXPLOSION and explosion_distance_factor > 0.0:
        min_damage = 1  # Explosion inner-circle guarantee
    
    var final_damage: int = int(floor(calculated_damage))
    final_damage = clamp(final_damage, min_damage, 999)  # MAX_DAMAGE_PER_HIT
    
    # Determine feedback tier (TR-dam-003, single source of truth)
    var feedback_tier: FeedbackTier
    if final_damage > 0:
        feedback_tier = FeedbackTier.TIER_A
    else:
        feedback_tier = FeedbackTier.TIER_B  # Contact but no damage
    
    # --- State update ---
    var old_health: int = current_health
    current_health = max(current_health - final_damage, 0)
    
    # --- Signal emission ORDER LOCKED per CR-7 and TR-dam-005 ---
    # State update → health_changed → damage_taken → CombatEventBus →
    # knockback → hitstop → (if dead) entity_died → bus combat_entity_died
    
    # 1. Local health change
    health_changed.emit(_entity_id, old_health, current_health, max_health)
    
    # 2. Build immutable DamageEvent (reused for local + bus)
    var event: DamageEvent = DamageEvent.new()
    event.final_damage = final_damage
    event.damage_type = damage_type
    event.is_weakpoint = is_weakpoint
    event.hit_position = hit_position
    event.hit_normal = hit_normal
    event.target_id = _entity_id
    event.instigator_id = instigator.get_instance_id() if is_instance_valid(instigator) else -1
    event.instigator_player_id = instigator_player_id
    event.instigator_position = instigator.global_position if is_instance_valid(instigator) else Vector2.ZERO
    event.source_id = source.get_instance_id() if is_instance_valid(source) else -1
    event.action_id = action_id
    event.batch_id = batch_id
    event.weapon_type = weapon_type
    event.dash_id = dash_id
    event.feedback_profile = feedback_profile
    event.is_player_target = (target_player_id != -1)
    event.player_index = target_player_id
    event.feedback_tier = feedback_tier
    event.block_type = -1  # Not blocked
    
    # 3. Local damage_taken signal (ALL consumers subscribe here for per-entity events)
    damage_taken.emit(_entity_id, event)
    
    # 4. Publish to CombatEventBus (TR-dam-005 contract)
    if CombatEventBus and feedback_tier == FeedbackTier.TIER_A:
        CombatEventBus.combat_damage_resolved.emit(event)
    
    # 5. Knockback application (TR-dam-008 force-unit contract)
    if feedback_tier == FeedbackTier.TIER_A:
        _apply_knockback_from_damage(event, knockback_override, hit_normal, instigator)
    
    # 6. Hit-stop (TR-dam-007 merge rule)
    if feedback_tier == FeedbackTier.TIER_A:
        _apply_hitstop(event, is_weakpoint)
    
    # 7. Death handling
    if current_health <= 0 and old_health > 0:
        event.is_killing_blow = true
        entity_died.emit(_entity_id, event.instigator_id, damage_type, hit_position)
        if CombatEventBus:
            CombatEventBus.combat_entity_died.emit(event)
        get_parent().call_deferred("on_death")  # Optional parent death handler

## Add invulnerability from a specific source (dash/hit/duang/friendly)
## TR-dam-004: same-source repeat calls DO NOT extend/refresh existing window
func add_invulnerability(duration_ms: int, source: StringName) -> void:
    if _invulnerable_timers.has(source):
        var existing_timer: Timer = _invulnerable_timers[source]
        if is_instance_valid(existing_timer) and existing_timer.is_active():
            return  # Same-source already active: DO NOT refresh (TR-dam-004 rule)
    
    # Create child Timer node (NOT SceneTreeTimer — auto-cleanup on _exit_tree)
    var timer: Timer = Timer.new()
    timer.autostart = true
    timer.wait_time = duration_ms / 1000.0
    timer.one_shot = true
    add_child(timer, true)  # Internal node
    
    # CONNECT_ONE_SHOT: auto-disconnects on timeout OR node removal
    timer.timeout.connect(_on_invulnerability_timeout.bind(source), CONNECT_ONE_SHOT)
    
    _invulnerable_timers[source] = timer
    invincibility_started.emit(_entity_id, duration_ms, source)

## Manually remove invulnerability (optional early cancel)
func remove_invulnerability(source: StringName) -> void:
    if _invulnerable_timers.has(source):
        var timer: Timer = _invulnerable_timers[source]
        if is_instance_valid(timer):
            timer.stop()
            timer.queue_free()
        _invulnerable_timers.erase(source)
        invincibility_ended.emit(_entity_id, source)

## Returns true if ANY invulnerability source is active (TR-dam-004: max remaining)
func is_invulnerable() -> bool:
    return _invulnerable_timers.size() > 0

## Test seam: CR-6a global state reset
func _test_reset() -> void:
    # Reset health
    current_health = max_health
    
    # Cancel all invulnerability timers
    for source: StringName in _invulnerable_timers:
        var timer: Timer = _invulnerable_timers[source]
        if is_instance_valid(timer):
            timer.stop()
            timer.queue_free()
    _invulnerable_timers.clear()
    
    # Clear ram dedup history
    _recent_ram_sources.clear()
    
    # Reset hitstop merge state
    _hitstop_window_start = -1.0
    _current_max_hitstop = 0

# --- Internal Helpers ---

func _get_active_invulnerability_source() -> StringName:
    # Return first active source (all are equally blocking; caller only cares if any)
    for source: StringName in _invulnerable_timers:
        var timer: Timer = _invulnerable_timers[source]
        if is_instance_valid(timer) and timer.is_active():
            return source
    return ""

func _on_invulnerability_timeout(source: StringName) -> void:
    if _invulnerable_timers.has(source):
        _invulnerable_timers.erase(source)
        invincibility_ended.emit(_entity_id, source)

# --- Ram dedup (Dict-based timestamp tracking, TR-dam-006) ---
func _is_ram_key_active(ram_key: Array) -> bool:
    if not _recent_ram_sources.has(ram_key):
        return false
    var entry_time: float = _recent_ram_sources[ram_key]
    var now: float = Time.get_ticks_msec()
    if now - entry_time > ram_dedup_ttl_ms:
        _recent_ram_sources.erase(ram_key)  # Lazy cleanup
        return false
    return true

func _record_ram_contact(ram_key: Array) -> void:
    # Enforce 64-entry cap (TR-dam-006): evict oldest if full
    if _recent_ram_sources.size() >= max_ram_entries:
        var oldest_key = null
        var oldest_time: float = INF
        for key in _recent_ram_sources:
            if _recent_ram_sources[key] < oldest_time:
                oldest_time = _recent_ram_sources[key]
                oldest_key = key
        if oldest_key != null:
            _recent_ram_sources.erase(oldest_key)
    
    _recent_ram_sources[ram_key] = Time.get_ticks_msec()

# --- Knockback cross-system contract (TR-dam-008) ---
func _apply_knockback_from_damage(event: DamageEvent, knockback_override: float,
                                   hit_normal: Vector2, instigator: Node) -> void:
    # Damage outputs RAW ACCELERATION (px/s²), NO MASS DIVISION HERE
    # Mass division and 32px displacement cap owned by Movement.apply_external_force()
    var force: float
    if knockback_override >= 0.0:
        force = knockback_override
    else:
        force = event.final_damage * 20.0  # KNOCKBACK_PER_DAMAGE from Config
    
    # Player vs enemy flags (TR-dam-008)
    var triggers_knockback: bool = true
    if event.is_player_target:
        force *= 0.5  # PLAYER_KNOCKBACK_MULT
        triggers_knockback = false  # Player retains control (no Knockback state)
    
    # Direction: prefer hit_normal, fallback to source→target, fallback to UP
    var direction: Vector2
    if hit_normal.length_squared() > 0.001:
        direction = hit_normal.normalized()
    elif is_instance_valid(instigator):
        direction = (get_parent().global_position - instigator.global_position).normalized()
    else:
        direction = Vector2.UP
    
    # Duck typing: call parent if it implements the method, otherwise skip
    if get_parent().has_method("apply_external_force"):
        get_parent().apply_external_force(direction, force, 100, "damage", triggers_knockback)
    
    knockback_applied.emit(_entity_id, force, direction, 100, "damage", triggers_knockback)

# --- Hit-stop merge rule (TR-dam-007) ---
func _apply_hitstop(event: DamageEvent, is_weakpoint: bool) -> void:
    # Calculate base hitstop duration (from Config, scaled by damage)
    var base_duration: int
    if event.is_player_target:
        base_duration = int(clamp(lerp(20, 50, float(event.final_damage) / 30.0), 20, 50))
    else:
        base_duration = int(clamp(lerp(30, 80, float(event.final_damage) / 30.0), 30, 80))
    
    if is_weakpoint:
        base_duration = int(float(base_duration) * 1.5)
    
    # Global vs local distinction (TR-dam-007)
    var is_global: bool = is_weakpoint or event.is_killing_blow or event.damage_type == DamageType.EXPLOSION
    
    var now: float = Time.get_ticks_msec()
    
    # Merge window logic: 50ms window, take MAX, no window extension
    if _hitstop_window_start < 0 or now - _hitstop_window_start > hitstop_merge_window_ms:
        # New window
        _hitstop_window_start = now
        _current_max_hitstop = base_duration
        hitstop_started.emit(_entity_id, base_duration, is_global)
        
        # Apply global time scale if needed (player input remains responsive)
        if is_global and Engine.is_editor_hint() == false:
            get_tree().paused = false  # Never full pause
            # Note: actual global time_scale management owned by VFX system
            # This component only emits the signal with is_global flag
    else:
        # Within merge window: update max if larger, but do NOT emit new signal
        if base_duration > _current_max_hitstop:
            _current_max_hitstop = base_duration
            # Note: existing hitstop in progress; consumer can track max internally
            # We do NOT extend the window; original emission governs duration

# --- Tier B/C emission helpers ---
func _emit_tier_b_contact(instigator: Node, source: Node, damage_type: int,
                          hit_position: Vector2) -> void:
    var event: DamageEvent = DamageEvent.new()
    event.final_damage = 0
    event.damage_type = damage_type
    event.hit_position = hit_position
    event.target_id = _entity_id
    event.instigator_id = instigator.get_instance_id() if is_instance_valid(instigator) else -1
    event.source_id = source.get_instance_id() if is_instance_valid(source) else -1
    event.feedback_tier = FeedbackTier.TIER_B
    event.is_killing_blow = false
    event.block_type = -1
    damage_taken.emit(_entity_id, event)
    # Tier B does NOT publish to CombatEventBus (Resources only cares about real damage)

func _emit_tier_c_blocked(instigator: Node, source: Node, damage_type: int,
                          hit_position: Vector2, source_name: StringName,
                          hit_normal: Vector2) -> void:
    var event: DamageEvent = DamageEvent.new()
    event.final_damage = 0
    event.damage_type = damage_type
    event.hit_position = hit_position
    event.target_id = _entity_id
    event.instigator_id = instigator.get_instance_id() if is_instance_valid(instigator) else -1
    event.source_id = source.get_instance_id() if is_instance_valid(source) else -1
    event.feedback_tier = FeedbackTier.TIER_C
    event.is_killing_blow = false
    
    # Map source name to BlockType enum
    if source_name == "dash":
        event.block_type = BlockType.DASH_INVULN
    elif source_name == "hit":
        event.block_type = BlockType.HIT_INVULN
    elif source_name == "duang":
        event.block_type = BlockType.DUANG_COUNTER
    elif source_name == "friendly":
        event.block_type = BlockType.FRIENDLY_FIRE
    else:
        event.block_type = BlockType.DASH_INVULN
    
    damage_taken.emit(_entity_id, event)
    
    # Apply invulnerable push force (fixed magnitude, direction away from damage)
    var direction: Vector2
    if hit_normal.length_squared() > 0.001:
        direction = hit_normal.normalized()
    elif is_instance_valid(instigator):
        direction = (get_parent().global_position - instigator.global_position).normalized()
    else:
        direction = Vector2.UP
    
    if get_parent().has_method("apply_external_force"):
        get_parent().apply_external_force(direction, 100.0, 100, "invulnerable", false)
    
    knockback_applied.emit(_entity_id, 100.0, direction, 100, "invulnerable", false)
```

### Implementation Guidelines

1. **Group membership is always deferred**: `_enter_tree()` uses `call_deferred("_join_damageable_group")` to prevent same-frame lookup races where Explosions queries the group during the same physics tick that entities are spawning. The guard group `"has_damageable"` is joined synchronously on the parent to prevent double-component mounting.

2. **Invulnerability uses child Timer nodes, NOT SceneTreeTimer**: This guarantees automatic cleanup when the component is removed from the scene tree. `CONNECT_ONE_SHOT` auto-disconnects the callback on timeout OR node removal, eliminating zombie callback crashes. Same-source calls do NOT refresh the window — if a timer exists and is active, the call is ignored.

3. **Ram dedup uses Dict-based timestamp tracking, NOT child Timers**: There is no per-ram-source lifecycle to manage — we just need a TTL window. A Dictionary with lazy timestamp cleanup is O(1) per check and avoids the overhead of Timer creation for every dash contact. The 64-entry cap with oldest-entry eviction prevents memory leaks.

4. **Hit-stop uses a simple timestamp + MAX rule**: The 50ms merge window starts with the first hit. Subsequent hits within the window only update the saved maximum value but do NOT emit a new signal or extend the window. This prevents stun-locking from rapid multi-hit weapons. The `is_global` flag distinguishes enemy-only local hit-stop (which only pauses that enemy's animation logic) from global hit-stop (which scales time to 0.8x for everyone, but preserves player input responsiveness).

5. **Knockback uses duck typing, not hard dependency**: The component checks `parent.has_method("apply_external_force")` before calling. If the method doesn't exist, knockback is silently skipped. This allows the component to work on static environment objects (crates, barriers) that don't need movement. The parent owns mass division and the 32px displacement cap — Damage only outputs raw acceleration.

6. **Explosion spatial queries are strictly one-way**: The `explosion_distance_factor` parameter is passed through from the Explosions system. Damage Resolution NEVER calls `PhysicsDirectSpaceState2D.intersect_shape()`, `get_overlapping_bodies()`, or any spatial query. This enforces single-ownership of occlusion and ring detection logic.

7. **`_test_reset()` is comprehensive per CR-6a**: Resets health to max, cancels all invulnerability timers, clears ram dedup history, and resets hitstop merge window state. All mutable state is reset to construction-time values.

## Alternatives Considered

### Alternative 1: Autoload Damage Registry (Centralized Service Locator)

- **Description**: A global `DamageRegistry` Autoload singleton maintains a Dictionary mapping entity instance IDs to health/invulnerability state. Entities call `DamageRegistry.register(self)` in `_ready()`; damage sources call `DamageRegistry.take_damage(target_id, ...)`.
- **Pros**: No per-entity node overhead; centralized damage-logging/debug hook; easy to apply global damage multipliers (cheats, difficulty scaling).
- **Cons**: Service-locator anti-pattern makes unit testing harder (mocks require replacing the Autoload); entity unregister race conditions on `_exit_tree()`; no per-entity signal granularity — all consumers subscribe to global events, adding per-listener filtering overhead; group queries still needed for explosions; violates composition-over-inheritance principle.
- **Estimated Effort**: 1.2x chosen approach (centralized lookup + cleanup logic + group query for explosions)
- **Rejection Reason**: The per-entity component pattern provides better encapsulation, simpler test seams (call `_test_reset()` on just the component under test), and typed per-entity signals that VFX/Audio/HUD can subscribe to directly without filtering. The Autoload pattern works for the event bus (ADR-0004) which aggregates events; it does not work well for per-entity mutable state.

### Alternative 2: SceneTree Group Polling (No Component, No Registry)

- **Description**: Every damageable entity implements `take_damage()` directly on its root node. A "damageable" group membership convention allows Explosions to find and iterate targets. No shared component code — copy/paste per entity type.
- **Pros**: Zero architecture overhead; fastest possible implementation for MVP with 2-3 entity types.
- **Cons**: Code duplication across player/enemy/boss types; inconsistent signal naming and parameter ordering; no centralized place to fix invulnerability timer leaks or ram dedup bugs; `_test_reset()` must be implemented N times; impossible to enforce the Feedback Tier System as single source of truth; tier classification drifts per entity type.
- **Estimated Effort**: 0.3x for initial 2 entities, 3x+ once 5+ entity types exist (bug fixing and drift correction)
- **Rejection Reason**: The project has at minimum Player, BasicEnemy, TankEnemy, Boss, and DestructibleCrate — five entity types that all need damage handling. Code duplication debt would be significant. The Feedback Tier System (TR-dam-003) requires single-source-of-truth enforcement, which is impossible with distributed implementations.

### Alternative 3: Ram Dedup Using Child Timer Nodes (Matching Invulnerability Pattern)

- **Description**: Same as chosen approach, but ram dedup uses child Timer nodes (one per `(dash_id, target_id)` key) with `CONNECT_ONE_SHOT`, identical to the invulnerability pattern. Timers are named with the dash_id and target_id encoded in the node name.
- **Pros**: Consistent implementation pattern with invulnerability; Godot manages TTL automatically; no manual timestamp comparison code.
- **Cons**: Creates up to 64 short-lived Timer nodes per entity; node creation/destruction overhead for every dash contact; name-based lookup is slower and more error-prone (string formatting); Timer nodes show up in the remote scene tree debugger, cluttering the view; no automatic oldest-entry eviction when hitting the 64-entry cap (must manually find and free the oldest timer node, which requires additional timestamp tracking anyway).
- **Estimated Effort**: 1.1x chosen approach (more boilerplate, no net simplification)
- **Rejection Reason**: The Dict-based timestamp approach is simpler, faster, and already requires eviction tracking anyway. There is no benefit to matching the invulnerability pattern here — invulnerability uses Timers because they need per-source lifecycle management and signal emission; ram dedup only needs TTL-based key expiration, which is simpler with timestamps.

## Consequences

### Positive

- **7 GDD-deferred technical requirements locked**: TR-dam-001 (component shape), TR-dam-003 (Feedback Tier System), TR-dam-004 (per-source invulnerability), TR-dam-006 (ram dedup), TR-dam-007 (hit-stop merge), TR-dam-008 (knockback force contract), and TR-dam-009 (explosion query ownership) are all architecturally locked.
- **Composition-over-inheritance pattern**: Component can be mounted on ANY Node2D-derived entity (player, enemy, boss, crate, barrel) without base class changes. Duck typing on `apply_external_force()` means no hard dependency on TankMovement.
- **No race conditions**: `call_deferred` group join eliminates same-frame explosion lookup races during spawn waves.
- **No zombie callbacks**: Child Timer nodes with `CONNECT_ONE_SHOT` guarantee cleanup on component removal — no `_exit_tree()` callback ordering bugs.
- **Testable by design**: `_test_reset()` resets all mutable state; no global state leaks between test cases. Component can be instantiated in isolation without parent movement code (knockback is silently skipped if parent doesn't implement the method).
- **Single ownership eliminates cross-system bugs**: Ram dedup correctness lives solely in Damage; explosion spatial queries solely in Explosions; knockback mass division solely in Movement. No double-application or missed-application bugs from ambiguous ownership.
- **Feedback Tier System is enforceable**: Every `take_damage()` call routes through the same classification logic, guaranteeing VFX/Audio/HUD never receive inconsistent tier assignments for the same contact event.

### Negative

- **Parent method name contract**: `apply_external_force()` must be implemented exactly with that signature. Misspelling or parameter mismatch causes silent knockback failure. Mitigation: Unit test verifies parent method exists and is called with correct parameter types; runtime `push_warning()` on first failed call.
- **Duck typing has no compile-time check**: GDScript doesn't enforce interface compliance. A damageable entity without `apply_external_force()` silently receives no knockback, which may pass tests but be wrong in production. Mitigation: `_ready()` warns if parent lacks the method; CI grep checks all damageable entity scenes have the component AND a movement component with the method.
- **64-entry ram dedup cap is arbitrary**: In extreme co-op scenarios with 4 players all dashing through 20 enemies each, the cap could evict still-valid entries, causing double damage on late contacts. Mitigation: Configurable cap; warn log when eviction occurs; adjust upward based on playtest data; TTL is short (500ms) so stale entries are rare.
- **Hit-stop window does not extend**: A rapid sequence of weak hits (e.g., machine gun) within 50ms produces only one short hit-stop, not a sustained stutter. This is intentional per design, but may feel wrong for certain weapon types. Mitigation: `hitstop_merge_window_ms` is an exported Config parameter that can be tuned per weapon type if needed.

### Neutral

- **Ram dedup uses Dict timestamps, not Timers**: Different implementation pattern from invulnerability. This is the right tradeoff for TTL-only tracking, but it adds minor pattern inconsistency within the component.
- **Global hit-stop time scale management delegated**: This component only emits the `is_global` flag; the actual `Engine.time_scale` or `get_tree().paused` management is owned by the VFX/Feedback system. This is correct separation of concerns, but means two systems must coordinate on hit-stop duration.
- **Tier B/C events do not publish to CombatEventBus**: Resources only cares about real damage (Tier A). If future systems need blocked/grazing contact events, the bus contract would need amendment to include those tiers.

## Risks

| Risk | Probability | Impact | Mitigation |
|------|------------|--------|-----------|
| **Parent `apply_external_force()` misspelled or signature mismatch** causes silent knockback failure | Medium | Medium (gameplay feels wrong) | Unit test verifies method exists on all damageable entity types; runtime `push_warning()` on first failed call; CI grep verifies method signature match across all movement components |
| **Same-frame group lookup race** despite `call_deferred` if explosion query runs before deferred handler | Low | High (enemies spawned in same frame as explosion take no damage) | Unit test creates component and runs group query in same frame; verify `is_in_group("damageable")` returns true after `process()` tick; add explicit frame sync in explosion system if needed |
| **Invulnerability Timer child nodes accumulate** if `_exit_tree()` isn't called on scene change | Very Low | Medium (memory leak + zombie callbacks) | Godot guarantees `_exit_tree()` is called when nodes are removed from the tree; explicit queue-free in `_exit_tree()` is defensive; unit test verifies timer count before/after component removal; scene-change integration test verifies no orphan nodes |
| **Ram dedup 64-entry cap evicts still-valid entries** during high-density dash scenarios | Medium | Low (minor balance bug, not crash) | Configurable cap; warn log on eviction; playtest to measure peak concurrent dash contacts; increase cap to 128 if needed |
| **Hit-stop MAX rule causes counter-intuitive feedback** when a grazing 1-damage hit follows a heavy 50-damage hit within the window | Low | Low (feels fine in practice per FPS/action game convention) | This is standard behavior in most action games; if playtest reveals issues, switch to "new hit if >110% of current max" rule instead of strict MAX |
| **Explosion system forgets to pass `explosion_distance_factor`** and all explosions do full damage regardless of distance | Medium | High (balance break) | Type-safe parameter order enforced via unit tests; default value of 1.0 is correct for non-explosion damage types; integration test verifies distance-0 and distance-max produce expected damage |

## Performance Implications

| Metric | Baseline | Expected After | Budget |
|--------|----------|---------------|--------|
| **CPU per `take_damage()` call** | N/A (new system) | < 0.01 ms (pure arithmetic + Dict lookups) | 0.1 ms per combat event total |
| **Memory per component** | N/A (new system) | ~2 KB (4 Timers × ~200 bytes + Dict state + exported vars) | 10 KB per entity total |
| **Ram dedup Dict overhead** | N/A (new system) | 64 entries × ~32 bytes = ~2 KB per component | Acceptable |
| **Hit-stop merge window** | N/A (new system) | 2 float comparisons + Dict lookup = O(1) | Negligible |
| **Load Time** | No change | No change (component is instantiated with entity scenes) | Within ADR-0001 boot budget |

All operations are O(1) or O(N) where N ≤ 4 (invulnerability sources) or N ≤ 64 (ram dedup, capped). No per-frame `_process()` or `_physics_process()` overhead — the component is purely event-driven. Godot's Timer system handles invulnerability countdowns in the engine's centralized timer manager, not per-component per-frame code.

## Migration Plan

This is a **greenfield architecture** — no existing damage system implementation to migrate from. Implementation order once Accepted:

1. **Core component** (`src/combat/damageable_component_2d.gd`): Implement the full interface above, including group membership, invulnerability timers, ram dedup, hit-stop merge, and knockback duck typing.
2. **`DamageEvent` RefCounted** (`src/combat/damage_event.gd`): Already defined by TR-dam-002 / ADR-0004. Verify all fields match the component's event construction code.
3. **CombatEventBus integration**: Hook up bus publication in `take_damage()` for Tier A events and entity death.
4. **Unit tests** (`tests/unit/combat/damageable_component_test.gd`): Cover all 9 TRs + all edge cases from the GDD. Verify group membership timing, invulnerability same-source no-refresh rule, ram dedup TTL and cap enforcement, hit-stop MAX merge, knockback force units are raw acceleration, no physics space queries are performed.
5. **Mount on player/enemy**: Add DamageableComponent2D as child node to Player and BasicEnemy scenes. Verify `apply_external_force()` exists on parent movement components.
6. **Integration with other systems**:
   - Armor Counter (#4): Calls `add_invulnerability(300, "duang")` on successful parry
   - Primary Weapon (#2): Calls `take_damage()` on projectile collision
   - Explosions (#5): Queries "damageable" group, passes `explosion_distance_factor`, `action_id`, `batch_id`
   - Tank Movement (#1): Implements `apply_external_force()` with mass division and 32px cap
   - VFX (#24) / Audio (#23) / HUD (#18): Subscribe to local `damage_taken` signal
7. **Full suite acceptance**: Run all 36 damage-resolution ACs; run the cross-system integration tests for explosions + knockback.

**Rollback plan**: If this architecture proves unsuitable during implementation (e.g., component per-entity overhead is too high for 100+ enemy waves), fall back to Alternative 1 (Autoload Damage Registry) with minimal rework — the `take_damage()` signature and `DamageEvent` shape are identical in both approaches; only the ownership pattern changes.

## Validation Criteria

This ADR is validated when all of the following hold:

| Criterion | Verifier |
|---|---|
| Component is a mounted Node, NOT an Autoload | Code review + unit test instantiates component as child node |
| `_enter_tree()` uses `call_deferred` to join "damageable" group | CI grep + unit test verifies group membership after one frame tick |
| Same-source `add_invulnerability()` call does NOT extend/refresh existing window | Unit test: call twice with same source, verify timeout at original time |
| Invulnerability child Timers are cleaned up on `_exit_tree()` with no zombie callbacks | Unit test: add invulnerability, remove component, verify no crash, no orphan nodes |
| Ram dedup uses `(dash_id, target_id)` key with 500ms TTL and 64-entry cap | Unit test: same dash+target second contact returns Tier B; cap evicts oldest |
| Ram dedup correctness is SOLELY owned by DamageableComponent2D; Movement maintains only VFX/hitstop feedback set | Code review verifies Movement never skips `take_damage()` call |
| Hit-stop uses 50ms merge window with MAX rule, no window extension | Unit test: two hits within 50ms, only one emission, duration = max of both |
| Hit-stop distinguishes local (enemy) vs global (0.8x time scale for explosion/weakpoint/kill) | Unit test verifies `is_global` flag set correctly for each trigger type |
| Damage outputs RAW ACCELERATION (px/s²) for knockback; NO mass division in Damage code; Movement owns mass division and 32px displacement cap | CI grep verifies no `/ mass` in damage component code; Movement unit test verifies division applied |
| Player-targeted knockback uses ×0.5 multiplier and `triggers_knockback=false`; enemy-targeted uses raw force and `triggers_knockback=true` | Unit test verifies both cases produce correct flag and force values |
| `explosion_distance_factor` is a pass-through parameter; Damage component NEVER calls `PhysicsDirectSpaceState2D` or any spatial query API | CI grep rejects any reference to `intersect_shape`, `get_overlapping_bodies`, `move_and_collide`, `test_move` in damage component code |
| `_test_reset()` resets health, cancels all invulnerability timers, clears ram dedup history, and resets hitstop merge state | Unit test: set damaged state, call reset, verify back to construction state |
| 4-tier Feedback Tier System is the single source of truth for ALL contact classification; every `take_damage()` call returns exactly one tier; no separate "blocked" or "grazing" flags outside the event | Code review + unit test verifies all code paths set `event.feedback_tier` and no secondary classification exists |

All acceptance criteria from `damage-resolution.md` AC-Dam-01 through AC-Dam-36 must pass as the ultimate integration validation.

## GDD Requirements Addressed

| TR ID | Requirement | How This ADR Satisfies It |
|-------|-------------|--------------------------|
| **TR-dam-001** | DamageableComponent2D is mounted Node (NOT Autoload); `_enter_tree()` auto-joins 'damageable' group via `call_deferred`; multi-instance per-node guard; child Timer nodes (NOT SceneTreeTimer) for invulnerability lifecycle with `CONNECT_ONE_SHOT` auto-cleanup on `_exit_tree` | Architecture diagram + Key Interfaces code explicitly locks all four requirements; group guard prevents double mounting; child Timers with auto-cleanup pattern enforced |
| **TR-dam-002** | `DamageEvent` extends `RefCounted` (NOT Resource; NOT Dictionary) as runtime-only immutable event carrier with full cross-system context | Already addressed by ADR-0004; this ADR integrates the event shape with component emission |
| **TR-dam-003** | 4-tier Feedback Tier System (TIER_A/B/C/D) as single source of truth for damage feedback classification; every `take_damage()` call represents physical contact; no contact = Tier D | Key Interfaces enum definition; `take_damage()` sets `event.feedback_tier` in ALL code paths; no secondary classification outside the event |
| **TR-dam-004** | Per-source invulnerability frame tracking via StringName-keyed dict (dash/hit/duang/friendly); same-source repeat `add_invulnerability` does NOT extend/refresh; cross-source stacks by max remaining time; child Timer per source with `CONNECT_ONE_SHOT` auto-cleanup | Key Interfaces `_invulnerable_timers` Dict; `add_invulnerability()` checks for active existing timer before creating new one; child Timers auto-cleaned in `_exit_tree()` |
| **TR-dam-005** | CombatEventBus publish contract: fixed signal order, same immutable `DamageEvent` reused for local + bus emission | Already addressed by ADR-0004; this ADR documents the exact emission order in `take_damage()` implementation |
| **TR-dam-006** | Ram-damage dedup correctness sole-ownership in Damage: `recent_ram_sources` dict keyed by `(dash_id, target_id)` with 500ms TTL and 64-entry cap; Movement calls `take_damage()` every contact and owns only VFX/hitstop feedback递减 | Key Interfaces `_recent_ram_sources` Dict with lazy TTL cleanup and oldest-entry eviction at cap; explicit sole-ownership documentation in Implementation Guidelines |
| **TR-dam-007** | Hit-stop merge rule: per-DamageableComponent 50ms merge window; multiple within window take MAX (no summation, no window extension); distinguishes local entity hit-stop vs global hit-stop (explosion/weakpoint/kill at 0.8x time scale) | Key Interfaces `_hitstop_window_start` + `_current_max_hitstop` state; merge window logic explicitly implements MAX rule with no extension; `is_global` flag emitted with `hitstop_started` signal |
| **TR-dam-008** | Knockback force-unit cross-system contract: Damage outputs raw acceleration (px/s²) and duration_ms; mass division and 32px displacement cap owned by Movement's `apply_external_force()`; player-targeted knockback uses `PLAYER_KNOCKBACK_MULT=0.5`, `triggers_knockback=false`; enemy-targeted `triggers_knockback=true` | Key Interfaces `_apply_knockback_from_damage()` explicitly does NO mass division; duck-typing call to parent; player/enemy flag logic implemented in component |
| **TR-dam-009** | Explosion spatial query ownership separation: Explosions (#5) is SOLE owner of `PhysicsDirectSpaceState.intersect_shape()` spatial queries, occlusion checks, outer-ring contact detection; Damage Resolution owns only falloff pure function and final damage calculation; Explosions passes `explosion_distance_factor`, `action_id`, `batch_id` into `take_damage()`; Damage MUST NOT re-query physics space | Key Interfaces `explosion_distance_factor` as pass-through parameter; CI grep guard rejects any physics space query in damage component code |

## Related Decisions

- **ADR-0001**: Config Catalog architecture (damage values loaded from Config)
- **ADR-0004**: CombatEventBus (DamageableComponent2D publishes to bus)
- **ADR-0002**: Input architecture (player index lookup for friendly fire)
- **Damage Resolution GDD**: `design/gdd/damage-resolution.md` (all mechanical rules)
- **Tank Movement GDD**: `design/gdd/tank-movement.md` (cross-system knockback contract, TR-move-006)
- **Test Infrastructure GDD**: `design/gdd/test-infrastructure.md` (CR-6a `_test_reset()` pattern)
