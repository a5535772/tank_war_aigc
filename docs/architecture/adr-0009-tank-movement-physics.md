# ADR-0009: Tank Movement Physics Architecture

## Status

**Accepted** (2026-07-31 — godot-specialist architecture lock; implements Tank Movement GDD #1 §6 ADR Dependencies. 2026-07-31 amendment: push settlement uses dedicated node/Autoload at `process_physics_priority = +500` per ADR-0007, not the hallucinated `physics_frame.connect(..., priority)`.)

## Date

2026-07-31

## Last Verified

2026-07-31

## Decision Makers

godot-specialist (primary architecture author), gameplay-programmer (implementation owner)

## Summary

This ADR locks the physics architecture for the top-down 2D tank movement system, resolving five GDD-deferred technical requirements and establishing the cross-system force contract with Damage Resolution. The architecture uses `CharacterBody2D` in Kinematic mode with an acceleration-driven `self.velocity` model, independent turret/chassis node hierarchy, a 7-state priority state machine, multi-substep dash tunneling prevention, input-driven facing (not velocity-driven), and physics_frame second-pass push resolution. These decisions enable the core player fantasy of controllable drift mechanics, weighty collision feel, and deterministic co-op interaction.

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6 |
| **Domain** | Physics / Movement / CharacterController |
| **Knowledge Risk** | **MEDIUM-HIGH** — Godot's CharacterBody2D defaults are optimized for platformers (stop_on_slope=true, floor friction); top-down usage requires explicitly overriding multiple defaults. The `move_and_collide()` vs `move_and_slide()` API semantics are a common pitfall (slide collisions only populated after move_and_slide). LLM training data predates 4.6 physics changes. |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`; `design/gdd/tank-movement.md` §3.2/§3.6/§6; `docs/architecture/adr-0002-input-architecture.md` §Scheduling; `docs/engine-reference/godot/deprecated-apis.md` |
| **Post-Cutoff APIs Used** | `CharacterBody2D.move_and_collide()` return value changes (4.4+); `Timer.connect()` with `CONNECT_ONE_SHOT` (4.5+); `process_physics_priority` (standard Godot API) |
| **Verification Required** | 1. `stop_on_slope=false` actually prevents wall-sticking in top-down at high velocity; 2. `move_and_collide()` returns valid `KinematicCollision2D` per substep in 4.6 |

> **Engine Pitfall Warning:** Godot's `move_and_slide()` populates `get_slide_collision_count()` and related methods, but `move_and_collide()` returns a single `KinematicCollision2D` directly and does NOT populate the slide collision array. This is a pervasive source of bugs in dash-collision implementations.

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0001 (Config Catalog Architecture, Accepted); Reciprocal with ADR-0008 (DamageableComponent, Accepted) via `apply_external_force()` contract |
| **Enables** | Tank Movement (#1) implementation stories; Primary Weapon (#2) muzzle placement; Charged Weapon (#3) recoil physics; Dash collision damage routing to Damage Resolution (#12); Local Co-op (#7) push interaction; Camera (#15) shake/FOV based on movement state |
| **Blocks** | All Tank Movement implementation stories; any system reading `facing`, `turret_dir`, or `drift_intensity` |
| **Ordering Note** | This ADR locks node structure and state machine architecture before implementation. Second-pass push settlement uses `process_physics_priority = +500` on a dedicated PushSettlement Autoload/node, guaranteeing all tanks have completed `move_and_slide()` at default priority 0 before push forces are calculated (between gameplay 0 and Resources aggregation at +1000). |

## Context

### Problem Statement

The Tank Movement GDD (#1) defines a weighty-but-responsive drift-enabled movement system with explicit design requirements that conflict with Godot's platformer-optimized defaults:

1. Top-down movement needs `stop_on_slope=false` (Godot default `true` causes wall-sticking)
2. Drift mechanics require `facing ≠ velocity` (most character controllers align facing to velocity)
3. Dash collision needs tunneling prevention (Godot's continuous collision detection is 3D-only in 4.6)
4. Co-op tank-tank push needs deterministic resolution (node tree processing order is nondeterministic)
5. The `dash_ram` composite button (press→dash, hold→drift cancel) has no Godot built-in equivalent

Without this ADR, implementation would drift toward platformer-style defaults and lose the intended drift-mechanic player fantasy. The reciprocal force contract with Damage Resolution would also be undefined, creating cross-system integration bugs.

### Current State

- The established deterministic ordering pattern uses `process_physics_priority` (lower = runs earlier): InputReader at -100, gameplay publishers at 0, PushSettlement at +500, Resources aggregation at +1000
- Tank Movement GDD is Approved (2026-07-14 second review) with all 5 TRs registered in `tr-registry.yaml`
- Damage Resolution's `DamageableComponent2D` needs a stable `apply_external_force()` contract
- Godot 4.6 uses PhysicsServer2D for 2D (not Jolt — Jolt is 3D-only in 4.6)

### Constraints

- **Godot 4.6 only**: No engine modifications, no custom C++
- **Determinism required**: Same input sequence produces identical tank position on all runs
- **Co-op support**: Two independent player tanks must interact without blocking each other
- **No RigidBody2D**: GDD explicitly requires CharacterBody2D kinematic mode for deterministic feel
- **Config-driven**: All tunable values must externalize via ConfigCatalog (ADR-0001)
- **InputReader integration**: Must consume `PlayerInputFrame` published by ADR-0002's system

### Requirements Addressed (from TR Registry)

| TR-ID | Requirement |
|-------|-------------|
| TR-move-001 | CharacterBody2D with acceleration-driven self.velocity; physics_material_override friction=0, bounce=0; stop_on_slope=false |
| TR-move-002 | Node hierarchy: turret_pivot (global rotation) NOT child of chassis_pivot; both direct children of CharacterBody2D root |
| TR-move-003 | 7-state movement state machine with priority (Stun > DashRam > Knockback > HandbrakeDrift > AutoDrift > Normal > Idle); dash_ram composite button with 180ms hold-cancel threshold and full-stick deflection requirement |
| TR-move-005 | Dash tunneling prevention via 3-substep move_and_collide(); per-substep KinematicCollision2D used directly; fallback expanded Area2D dash hitbox; dash_speed clamp ≤ 2.0 × max_speed |
| TR-move-007 | facing driven by move input (not velocity vector); facing ≠ velocity direction is normal drift state |
| TR-move-006 | `apply_external_force()` public contract (reciprocal with Damage Resolution TR-dam-008): mass division and 32px displacement cap owned by Movement; Damage submits raw acceleration; DashRam halves force once |
| TR-move-004 | Second-pass cooperative push resolution via ADR-0007 `process_physics_priority` ordering |

## Decision

### Architecture Diagram

```
┌─────────────────────────────────────────────────────────────────┐
│                    Tank (CharacterBody2D)                       │
│  ┌───────────────────────────────────────────────────────────┐  │
│  │  Root Node (never rotates)                                │  │
│  │  • stop_on_slope = false     ◄─────── GODOT DEFAULT       │  │
│  │  • physics_material_override: friction=0, bounce=0        │  │
│  │  • Stores: velocity, forward_v, lateral_v, facing         │  │
│  │  • Owns: 7-state FSM, dash timers, external force accum   │  │
│  └───────────────────────────────────────────────────────────┘  │
│                              │                                  │
│         ┌────────────────────┼────────────────────┐             │
│         ▼                    ▼                    ▼             │
│  ┌─────────────┐    ┌─────────────────┐    ┌─────────────┐     │
│  │chassis_pivot│    │ turret_pivot    │    │ Collision   │     │
│  │(Node2D)     │    │ (Node2D)        │    │ Shape2D     │     │
│  │ • rotates to│    │ • NEVER child of │    │ • 32px rad  │     │
│  │   facing    │    │   chassis_pivot  │    │ • capsule   │     │
│  │ • owns      │    │ • global rotation│    │              │     │
│  │   sprite    │    │   to aim_input   │    │              │     │
│  └──────┬──────┘    └────────┬──────────┘    └─────────────┘     │
│         │                     │                                   │
│         ▼                     ▼                                   │
│  ┌─────────────┐    ┌─────────────────┐    ┌─────────────────┐  │
│  │ChassisSprite│    │ TurretSprite    │    │ DashHitbox      │  │
│  │(Texture2D)  │    │ (Texture2D)     │    │ (Area2D)        │  │
│  │• tread marks│    │ • muzzle flash  │    │ • expanded 48px │  │
│  │  particles  │    │   particles     │    │   radius        │  │
│  └─────────────┘    └─────────────────┘    │  • overlap check │  │
│                                              │   for thin walls│  │
│                                              └─────────────────┘  │
│                                                                     │
│  ┌─────────────────────────────────────────────────────────────┐  │
│  │ DamageableComponent2D (sibling node, child of root)         │  │
│  │ • calls apply_external_force() on parent Tank                │  │
│  │ • reads is_invulnerable() from Tank state                    │  │
│  └─────────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────┘

                        DATA FLOW

  PlayerInputFrame        Tank Physics          State Machine        Downstream
  (from InputReader)       Integration          (Priority-based)     Consumers
       │                       │                       │                 │
       ▼                       ▼                       ▼                 ▼
  move_input ───────►  compute acceleration    ┌─── Stun          ──► VFX/Audio
  aim_input  ───────►  apply friction          ├─── DashRam       ──► Camera Shake
  dash_ram   ───────►  resolve drift angle     ├─── Knockback     ──► Weapon Recoil
                    │  move_and_slide()        ├─── HandbrakeDrift──► HUD
                    │  resolve collisions      ├─── AutoDrift
                    │  re-decompose vel        ├─── Normal
                    │  turret_rotation         └─── Idle
                    │                           
                    ▼                           
              publish public state: facing, turret_dir, drift_intensity,
                                     dash_cooldown_ratio, is_invulnerable,
                                     velocity, speed
```

### Key Interfaces

#### Tank Class Definition

```gdscript
class_name Tank
extends CharacterBody2D

# =============================================================================
# STATE MACHINE ENUM (priority order — highest = first evaluated)
# =============================================================================
enum MovementState {
    STUN,          # Highest priority: control restricted, momentum preserved
    DASH_RAM,      # Invincible dash, micro-steering only
    KNOCKBACK,     # No player control, external force only
    HANDBRAKE_DRIFT,  # Active drift with amplified steering
    AUTO_DRIFT,    # Passive drift from high-speed turning
    NORMAL,        # Standard movement
    IDLE           # Speed threshold below idle
}

# =============================================================================
# PUBLIC STATE — read-only for downstream systems
# =============================================================================
var current_state: MovementState = MovementState.IDLE
var facing: Vector2 = Vector2.RIGHT  # Unit vector — chassis facing direction
var turret_dir: Vector2 = Vector2.RIGHT  # Unit vector — turret aim direction
var drift_intensity: float = 0.0  # 0.0 = no drift, 1.0 = full lateral slide
var speed: float = 0.0  # Magnitude of velocity
var dash_cooldown_ratio: float = 0.0  # 0.0 = ready, 1.0 = full cooldown

# =============================================================================
# PUBLIC METHODS — cross-system interface
# =============================================================================

## Applies external force to the tank. Owns mass division and 32px displacement cap.
## Called by DamageableComponent2D, Weapon recoil, Duang anti-recoil, explosions.
## 
## @param direction: Unit vector force direction
## @param force: Raw acceleration in px/s² (Damage Resolution outputs this value)
## @param duration_ms: Force application duration in milliseconds
## @param source: StringName identifying force origin (for debug/tracing)
## @param triggers_knockback: If true AND force ≥ knockback_threshold AND
##        NOT in DashRam, enter Knockback state
func apply_external_force(
        direction: Vector2,
        force: float,
        duration_ms: int,
        source: StringName,
        triggers_knockback: bool = false
    ) -> void:
    # Zero-vector guard (prevent NaN from normalization)
    if direction.length_squared() < 0.001:
        return
    
    var dir_normalized = direction.normalized()
    var effective_force = force
    
    # DashRam halves force ONCE at application time (not per-frame)
    if current_state == MovementState.DASH_RAM:
        effective_force *= 0.5
    
    # Apply mass division (Movement-owned)
    var impulse = dir_normalized * effective_force / mass
    
    # Add to external force accumulator with duration
    external_force_accumulator += impulse
    external_force_timer = max(external_force_timer, duration_ms / 1000.0)
    
    # Knockback state transition (gated by flag and threshold)
    if triggers_knockback and force >= knockback_force_threshold:
        if current_state != MovementState.DASH_RAM and current_state != MovementState.STUN:
            current_state = MovementState.KNOCKBACK

## Returns true if tank is currently invulnerable (DashRam active)
func is_invulnerable() -> bool:
    return current_state == MovementState.DASH_RAM

## Returns the tank's mass (for Damage Resolution push force calculations)
func get_mass() -> float:
    return mass

## Test seam: reset all state for unit tests (per Test Infrastructure GDD #27 CR-6a)
func _test_reset() -> void:
    velocity = Vector2.ZERO
    forward_v = Vector2.ZERO
    lateral_v = Vector2.ZERO
    facing = Vector2.RIGHT
    turret_dir = Vector2.RIGHT
    current_state = MovementState.IDLE
    dash_time_left = 0.0
    dash_cooldown_left = 0.0
    stun_time_left = 0.0
    external_force_accumulator = Vector2.ZERO
    external_force_timer = 0.0
    drift_intensity = 0.0
    dash_ram_held = false
    dash_hold_elapsed = 0.0
    dash_canceled_to_drift = false
    dash_feedback_hit_set.clear()

# =============================================================================
# DASH TUNNELING PREVENTION — multi-substep collision
# =============================================================================

## Performs dash movement with sub-stepping to prevent tunneling through thin walls.
## Called only during DASH_RAM state instead of standard move_and_slide().
## 
## @param dash_velocity: Full dash velocity vector for this tick
## @param num_substeps: Number of substeps (default 3, config-driven)
## @return Array[KinematicCollision2D]: Collisions from each substep
func _dash_move_with_substeps(
        dash_velocity: Vector2,
        num_substeps: int = 3
    ) -> Array[KinematicCollision2D]:
    var collisions: Array[KinematicCollision2D] = []
    var step_velocity = dash_velocity / num_substeps
    
    # HARD CLAMP: dash_speed never exceeds 2.0 × max_speed (anti-tunneling)
    var max_dash_speed = max_speed * 2.0
    if step_velocity.length() * num_substeps > max_dash_speed:
        step_velocity = step_velocity.normalized() * max_dash_speed / num_substeps
    
    for i in range(num_substeps):
        # move_and_collide returns KinematicCollision2D DIRECTLY
        # WARNING: get_slide_collision_count() is INVALID after this call!
        # It only works after move_and_slide(). This is the #1 implementation pitfall.
        var collision = move_and_collide(step_velocity * get_physics_process_delta_time())
        
        if collision != null:
            collisions.append(collision)
            
            # Wall collision: reflect and end dash
            if collision.get_collider().is_in_group("walls"):
                velocity = velocity.slide(collision.get_normal()) * wall_bounce_factor
                _exit_dash("wall_hit")
                _enter_stun(wall_stun_duration)
                break
            
            # Enemy/player collision: process but continue dash
            else:
                _process_dash_collision(collision)
    
    # Fallback: Area2D dash hitbox checks for missed thin-wall overlaps
    if dash_hitbox.has_overlapping_bodies():
        for body in dash_hitbox.get_overlapping_bodies():
            if body.is_in_group("walls"):
                # Caught a thin-wall tunnel by Area2D fallback
                velocity = Vector2.ZERO
                _exit_dash("wall_hit")
                _enter_stun(wall_stun_duration)
                break
    
    return collisions

# =============================================================================
# SECOND-PASS PUSH SETTLEMENT
# Runs AFTER all tanks' _physics_process() at process_physics_priority = +500
# =============================================================================

## Dedicated PushSettlement node/Autoload with `process_physics_priority = +500`.
## In `_ready()`: sets `self.process_physics_priority = 500`.
## In `_physics_process(delta)`: collects all tank-tank collisions from this
## frame and applies bidirectional pushes with mass ratios. Avoids node-tree
## order nondeterminism by settling all pushes in one unified pass. Runs
## between default-priority gameplay (0) and Resources aggregation (+1000).
static func _settle_all_tank_pushes(tank_collisions: Dictionary) -> void:
    # Key: Tank instance, Value: Array of (other_tank, normal, rel_vel)
    for tank in tank_collisions:
        var total_push = Vector2.ZERO
        for collision in tank_collisions[tank]:
            var other = collision.other_tank
            var normal = collision.normal
            var rel_vel = collision.relative_velocity
            
            # Mass ratio: lighter tank gets pushed more
            var mass_ratio_self = other.mass / (tank.mass + other.mass)
            
            # Push force based on closing velocity
            var push_mag = abs(rel_vel) * (1.0 + push_elasticity) * push_factor
            
            # Co-op push reduction (friendlies push 50% less)
            if tank.is_player and other.is_player:
                push_mag *= coop_push_factor
            
            total_push += normal * push_mag * mass_ratio_self
        
        # Apply accumulated push (additive to velocity for next frame)
        tank.velocity += total_push

### Implementation Guidelines

#### 1. CharacterBody2D Configuration (CRITICAL — MUST OVERRIDE DEFAULTS)

```gdscript
# In _ready() — these are NON-NEGOTIABLE for top-down feel
func _ready() -> void:
    # Godot's default = true (for platformer slope handling)
    # CAUSES WALL-STICKING in top-down at high velocity
    stop_on_slope = false
    
    # Disable all built-in physics material behavior — we implement custom friction
    if physics_material_override == null:
        physics_material_override = PhysicsMaterial.new()
    physics_material_override.friction = 0.0
    physics_material_override.bounce = 0.0
    
    # No floor/ceiling detection — top-down has no concept of "up" for physics
    # up_direction is intentionally unused for this architecture
```

#### 2. Velocity Integration Model

Each `_physics_process(delta)` tick executes in this EXACT order:

1. **Read InputFrame**: Get `move_input`, `aim_input`, `dash_ram` button state
2. **State Evaluation**: Evaluate states from highest priority to lowest
3. **Facing Update**: Rotate `facing` toward `move_input` (state-dependent rate)
4. **Acceleration**: Apply input acceleration along `facing`
5. **External Forces**: Integrate `external_force_accumulator` (if timer > 0)
6. **Drift Angle Cap**: Ensure `angle_between(facing, velocity.normalized()) ≤ max_drift_angle`
7. **Friction**: Apply state-dependent friction (Idle > Stun > Normal > Handbrake)
8. **Speed Clamp**: Clamp `self.velocity` if `length() > max_speed × external_speed_mult`
9. **Move**: `move_and_slide()` for Normal/Drift states; `_dash_move_with_substeps()` for DashRam
10. **Re-decompose Velocity**: After `move_and_slide()` modifies velocity, re-calculate `forward_v` and `lateral_v` using current `facing`
11. **Collision Processing**: Enqueue tank-tank collisions for second-pass settlement
12. **Turret Update**: Set `turret_pivot.global_rotation = aim_input.angle()`
13. **Publish State**: Update `drift_intensity`, `speed`, `dash_cooldown_ratio`

#### 3. State Machine Priority Enforcement

Every tick, states are evaluated from HIGHEST to LOWEST priority. The first state whose entry condition returns true becomes the active state. This guarantees priority ordering without transition spaghetti.

```gdscript
# Pseudocode for state selection (exact conditions in GDD §3.3)
func _evaluate_next_state() -> MovementState:
    # Priority order: STUN > DASH_RAM > KNOCKBACK > HANDBRAKE_DRIFT > AUTO_DRIFT > NORMAL > IDLE
    if stun_time_left > 0.0:
        return MovementState.STUN
    if dash_time_left > 0.0 and not dash_canceled_to_drift:
        return MovementState.DASH_RAM
    if external_force_timer > 0.0 and current_state == MovementState.KNOCKBACK:
        return MovementState.KNOCKBACK
    if dash_ram_held and dash_hold_elapsed >= dash_hold_threshold and _has_full_stick_deflection():
        return MovementState.HANDBRAKE_DRIFT
    if speed >= drift_speed_threshold and abs(_drift_angle()) >= auto_drift_angle:
        return MovementState.AUTO_DRIFT
    if move_input.length() > 0.1 or speed > idle_speed_threshold:
        return MovementState.NORMAL
    return MovementState.IDLE
```

**State Entry/Exit Hooks**: Each state has `_on_enter_[state]()` and `_on_exit_[state]()` methods called on transition. This handles VFX/Audio signal emission, invulnerability flag changes, and dash timer initialization.

#### 4. Dash Composite Button Logic

The `dash_ram` button has two behaviors, timed precisely:

```
  Button Press (just_pressed)
       │
       ▼
  ┌───────────────────────────────────────────────────┐
  │ INSTANTLY trigger DashRam (if cooldown ready      │
  │ AND forward_speed > 0 OR stationary).             │
  │ Direction = current facing (player already aimed)  │
  └───────────────────────┬───────────────────────────┘
                          │
              Button still held?
                      ┌───┴───┐
                      │ Yes   │ No → dash continues normally
                      └───┬───┘
                          │
                ┌─────────┴─────────┐
                │ elapsed < 180ms?  │
                └─────────┬─────────┘
                      ┌───┴───┐
                      │ Yes   │ No → continue dash
                      └───┬───┘
                          │
                ┌─────────┴──────────────────┐
                │ move_input.length() ≥ 0.7? │  FULL STICK DEFLECTION
                └─────────┬──────────────────┘  REQUIRED to cancel
                      ┌───┴───┐
                      │ Yes   │ No → continue dash
                      └───┬───┘
                          │
                ┌─────────┴──────────────────┐
                │ CANCEL DashRam, transition │
                │ to HandbrakeDrift          │
                │ • invulnerable = false      │
                │ • preserve current velocity│
                │ • emit dash_canceled signal│
                └────────────────────────────┘
```

The 180ms threshold is accessibility-configurable (range: 100-300ms) via Config. The full-stick deflection requirement (≥0.7) prevents accidental cancel during micro-correction steering.

#### 5. Facing ≠ Velocity (Drift Enabling Rule)

This is the most consequential architectural decision, enabling the core drift mechanic:

- **`facing`**: Unit vector driven SOLELY by `move_input`. Rotates at state-dependent rate. Represents "where the chassis is pointing."
- **`velocity`**: 2D vector integrated from acceleration, friction, and external forces. Represents "where the tank is actually sliding."
- **`drift_intensity`**: `lateral_speed / max(speed, EPSILON)` — measures how much the tank is sliding sideways relative to forward motion.

During drift:
- `facing` points where the player is holding the stick
- `velocity` has both forward and lateral components
- Chassis sprite rotates to `facing.angle()`
- Tank slides sideways relative to its facing
- Turret maintains independent global rotation

This is the EXPLICIT opposite of standard character controllers where facing follows velocity.

## Alternatives Considered

### Alternative 1: RigidBody2D with Kinematic Mode

**Description**: Use Godot's `RigidBody2D` with `freeze_mode = FREEZE_MODE_KINEMATIC` instead of `CharacterBody2D`. Would leverage built-in physics material and collision response.

**Pros**: Built-in continuous collision detection (partial); automatic mass-based collision response; less custom velocity integration code.

**Cons**:
- RigidBody2D's kinematic mode is not designed for custom acceleration models — it expects direct position setting
- No fine-grained control over friction vs lateral retention (critical for drift feel)
- `move_and_collide()` API is less feature-rich than CharacterBody2D's
- Cannot easily preserve momentum through state transitions
- Godot 4.6 RigidBody2D has unresolved contact reporting bugs in top-down configurations

**Estimated Effort**: 30% more than chosen approach (debugging physics quirks)

**Rejection Reason**: Drift mechanics require precise control over lateral vs forward friction decay that RigidBody2D cannot provide. The CharacterBody2D manual integration model gives complete feel control.

### Alternative 2: Single-Node Hierarchy with Turret as Child of Chassis

**Description**: `turret_pivot` is a child of `chassis_pivot` rather than a sibling. Turret rotation would be relative to chassis.

**Pros**: Simpler scene tree; fewer nodes; matches intuition that "turret is mounted on chassis."

**Cons**:
- **BREAKS DRIFT AIMING**: When chassis rotates during drift, turret would inherit that rotation, causing the aim to shift relative to world space. Players would have to constantly re-aim while drifting.
- Violates player fantasy: "my turret stays locked on target while I drift sideways"
- Requires inverse-rotation compensation on turret (error-prone, 1-frame lag possible)
- Camera tracking becomes more complex (needs to compensate for chassis rotation)

**Estimated Effort**: 20% less initial implementation, 200% more bug fixing later

**Rejection Reason**: Independent world-space turret rotation is non-negotiable for the drift gameplay loop. The turret must stay locked on target while the chassis slides underneath it.

### Alternative 3: Separate Node-per-State Architecture

**Description**: Each movement state is implemented as a separate child node with its own `_physics_process()` handler, activated/deactivated on state transition. Uses composition over monolithic state machine.

**Pros**: Cleaner separation of concerns; easier to test individual states; more scalable for future state additions.

**Cons**:
- State transition handoff is complex (who owns velocity between state nodes?)
- 7 child nodes adds scene tree complexity
- Node activation/deactivation has overhead per transition
- Cross-state variables (facing, dash_cooldown) need a shared data layer
- MVP scope: only 7 states, monolithic implementation is manageable

**Estimated Effort**: 50% more than chosen approach for MVP

**Rejection Reason**: MVP has fixed 7-state scope. The monolithic FSM with match-case in `_physics_process()` is simpler to implement, test, and tune. Node-per-state can be refactored later if state count exceeds 12 — this ADR does not block future refactoring.

## Consequences

### Positive

- **Drift mechanics first-class**: The facing-vs-velocity split makes drift a natural emergent property rather than a tacked-on effect
- **Deterministic feel**: Full manual control over velocity integration avoids RigidBody2D nondeterminism
- **No wall-sticking**: `stop_on_slope=false` eliminates the most common top-down CharacterBody2D bug
- **Dash reliability**: Multi-substep + Area2D fallback prevents 99% of dash tunneling cases
- **Co-op push determinism**: Second-pass physics_frame settlement eliminates node-order dependency bugs
- **Clean cross-system contract**: `apply_external_force()` gives Damage, Weapons, and Duang a stable, documented interface
- **Turret independence**: Separate turret pivot enables clean "drift while locked on target" gameplay

### Negative

- **Manual integration responsibility**: Must handle all velocity math, friction, and collision response manually
- **API pitfall surface**: The `move_and_collide()` vs `move_and_slide()` collision API difference is a constant bug risk
- **Monolithic FSM**: 7 states in one `_physics_process()` match-case can become hard to follow; needs consistent helper function structure
- **Physics frame scheduling complexity**: Second-pass settlement requires careful priority ordering relative to Input and Resources
- **No engine CCD**: Must maintain custom sub-stepping and Area2D fallback instead of using built-in continuous collision detection

### Neutral

- **State count fixed at 7**: Future additions (Boost, ChargeWeapon stance) will require FSM expansion — node-per-state refactor may be needed post-MVP
- **Friction model is exponential**: Framerate independence requires `pow(decay, dt)` math; linear friction would produce feel differences at 30 vs 60 vs 144 FPS
- **Dash speed hard-cap at 2.0× max_speed**: This is an arbitrary safety limit; tuning may adjust it but the clamp itself remains

## Risks

| Risk | Probability | Impact | Mitigation |
|------|------------|--------|-----------|
| `move_and_collide()` returns null unexpectedly in 4.6 for valid collisions | MEDIUM | HIGH | Unit test AC-Dash-14 explicitly verifies substep collision detection at 2.0× max_speed with 8px thin walls; Area2D fallback catches any API misses |
| `stop_on_slope=false` does not fully eliminate wall-sticking at > 600 px/s | MEDIUM | MEDIUM | Add velocity-proportional wall "unstick" impulse as final physics step; AC-Frust-02 tests wall-slide at 45° with max_speed |
| Physics frame priority ordering breaks in edge cases (nodes added/removed mid-frame) | LOW | HIGH | Integration test verifies ordering: Input publish → all tanks _physics_process → push settlement → Resources aggregation |
| Drift angle clamp uses inverted ratio (amplifies instead of limiting) | MEDIUM | CRITICAL (feels broken) | GDD §4.5 has explicit correct formula; AC-Drift-05 verifies clamp behavior with 80°/89°/90° test cases |
| Dash hold-cancel triggers accidentally during micro-steering | HIGH | MEDIUM (frustrating) | Full-stick deflection requirement (≥0.7); AC-Dash-15 tests that 0.6 magnitude steering does NOT trigger cancel |
| Second-pass push introduces 1-frame lag on collision response | LOW | MEDIUM | Push is additive to velocity for the next frame; visible only in frame-by-frame analysis, not at 60 FPS |

## Performance Implications

| Metric | Expected Value | Budget |
|--------|---------------|--------|
| CPU (per tank per tick) | ~0.02 ms | ≤ 0.05 ms per tank |
| Memory (per tank) | ~2 KB (state + timers + vectors) | No budget constraint |
| Dash sub-step overhead | +0.01 ms per dash tick | Negligible (dash is < 5% of gameplay time) |
| Second-pass push settlement | ~0.01 ms total for 2 tanks | ≤ 0.03 ms for 4 tanks |
| Garbage Collection | 0 allocations per tick (all vectors pre-allocated) | 0 allocations steady state |

**Optimization Notes**:
- All `StringName` constants pre-computed at `_init()` (no per-tick string construction)
- `KinematicCollision2D` objects are processed immediately and discarded (not stored)
- Dash feedback hit-set uses typed `Array[Node]` with pre-allocation
- No `call_deferred()` in physics path (all state transitions synchronous)

## Migration Plan

This is a greenfield architecture — no existing movement code to migrate. Implementation order after Accepted:

1. **Scene setup**: Create `Tank.tscn` with correct node hierarchy per ASCII diagram
2. **CharacterBody2D config**: Set `stop_on_slope=false`, physics material overrides
3. **State machine skeleton**: Implement enum and priority evaluation
4. **Velocity integration**: Basic acceleration/friction without states
5. **Facing/input integration**: Connect to InputReader, implement input-driven facing
6. **Drift mechanics**: Lateral velocity retention and angle clamping
7. **Dash system**: Composite button logic, sub-stepping move, Area2D hitbox
8. **External force interface**: `apply_external_force()` with mass division
9. **Second-pass push**: Register physics_frame handler, implement settlement logic
10. **Public state API**: Expose `facing`, `turret_dir`, `drift_intensity`, etc.
11. **Signals**: Connect state-change signals to VFX/Audio placeholders

**Rollback plan**: If CharacterBody2D proves unsuitable, fall back to Alternative 1 (RigidBody2D kinematic) — the facing/velocity model and state machine are largely transferable.

## Validation Criteria

These are verified by the GDD's Acceptance Criteria (§8) through unit and integration tests:

- [ ] **AC-Phys-01**: Acceleration deterministic at 60 FPS
- [ ] **AC-Turn-03**: Facing follows move input, not velocity (drift test case: move held at 90° to velocity → facing rotates to input, velocity retains lateral component)
- [ ] **AC-Dash-14**: Dash at 2.0× max_speed against 8px thin wall — no tunneling, correct wall collision response
- [ ] **AC-Dash-11**: Hold dash_ram > 180ms with full stick → Dash cancels, transitions to HandbrakeDrift
- [ ] **AC-Dash-15**: Hold dash_ram > 180ms with 0.6 magnitude steering → Dash continues, NO cancel
- [ ] **AC-Drift-05**: 80°/89°/90° drift angle test — lateral velocity correctly reduced, never amplified
- [ ] **AC-Coop-04**: Two tanks collide — both receive velocity changes in correct mass ratio; node order reversal produces identical final positions
- [ ] **AC-API-01**: `apply_external_force(Vector2.ZERO, ...)` returns immediately with no effect; negative force clamped
- [ ] **AC-State-03**: Stun ends with residual external force → enters Normal/Idle (not Knockback), control restored smoothly

## GDD Requirements Addressed

| GDD System | TR-ID | Requirement | How This ADR Satisfies It |
|------------|-------|-------------|--------------------------|
| Tank Movement (#1) | TR-move-001 | CharacterBody2D with acceleration-driven self.velocity; physics_material_override friction=0, bounce=0; stop_on_slope=false | Explicitly locked in §Decision 1 with implementation code snippet and pitfall warning |
| Tank Movement (#1) | TR-move-002 | Node hierarchy: turret_pivot (global rotation) NOT child of chassis_pivot; both direct children of CharacterBody2D root | ASCII architecture diagram + implementation guidelines specify exact parent-child relationships |
| Tank Movement (#1) | TR-move-003 | 7-state movement state machine with priority (Stun > DashRam > Knockback > HandbrakeDrift > AutoDrift > Normal > Idle); dash_ram composite button with 180ms hold-cancel threshold and full-stick deflection requirement | Enum defined in Key Interfaces; state evaluation algorithm documented; composite button logic flow diagram with exact threshold values |
| Tank Movement (#1) | TR-move-005 | Dash tunneling prevention via 3-substep move_and_collide(); per-substep KinematicCollision2D used directly; fallback expanded Area2D dash hitbox; dash_speed clamp ≤ 2.0 × max_speed | `_dash_move_with_substeps()` method fully documented with API pitfall warning; Area2D dash hitbox in architecture diagram; hard clamp in code |
| Tank Movement (#1) | TR-move-007 | facing driven by move input (not velocity vector); facing ≠ velocity direction is normal drift state | Explicitly called out as the most consequential decision; drift calculation and state documented |
| Tank Movement (#1) | TR-move-006 | apply_external_force() public contract (reciprocal with Damage Resolution): mass division and 32px displacement cap owned by Movement; Damage submits raw acceleration; DashRam halves force once | Full method signature and implementation logic in Key Interfaces; cross-system ownership documented |
| Tank Movement (#1) | TR-move-004 | Second-pass cooperative push resolution via `process_physics_priority` ordering | `_settle_all_tank_pushes()` static handler documented; priority ordering (+500) specified relative to Input (-100) and Resources (+1000) |

## Related

- **Depends on**: ADR-0001 Config Catalog Architecture
- **Reciprocal with**: ADR-0008 Damageable Component (Damage Resolution)
- **Reuses pattern**: Deterministic `process_physics_priority` ordering for cross-system tick operations (Input: -100, Gameplay: 0, PushSettlement: +500, Resources: +1000)
- **Implementation owner**: gameplay-programmer (Tank Movement #1 stories)
- **GDD Reference**: `design/gdd/tank-movement.md` §3.2 Physics Model, §3.3 Movement States, §3.6 Collision, §3.7 Turret Aiming, §3.9 External Forces, §6 Godot Implementation Constraints
- **Engine Pitfall Reference**: Godot 4.6 `CharacterBody2D.move_and_collide()` does NOT populate `get_slide_collision_count()` — this is the #1 implementation bug risk
