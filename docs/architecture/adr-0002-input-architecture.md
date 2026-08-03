# ADR-0002: Input System Runtime Architecture

## Status
**Accepted** (2026-07-08 — amendment to resolve autoload-order conflict with ADR-0001; godot-specialist engine validation: PASS-WITH-NOTES, 3 notes incorporated, 0 blocking)

**Amendment 2026-07-31**: Added `_test_reset()` to InputReader public interface per Test Infrastructure GDD #27 CR-6a / TR-test-004. Narrow additive-only change; no existing signature changes.

**Amendment 2026-07-31 (CRITICAL CORRECTION)**: Removed the hallucinated `CONNECT_PRIORITY_BEFORE_DEFAULT` signal-connection priority. Godot 4.6 has no such API — `Signal.connect()` takes only (callable, flags). The correct ordering mechanism is the Node property `process_physics_priority` (lower = earlier), set on the InputReader node itself. All references to `physics_frame.connect(handler, CONNECT_PRIORITY_BEFORE_DEFAULT)` are replaced with setting `process_physics_priority = -100` in `_ready()` and publishing the PlayerInputFrame from InputReader's own `_physics_process(delta)`. See §Scheduling (corrected).

## Date
2026-07-08

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.6 |
| **Domain** | Input |
| **Knowledge Risk** | HIGH — Godot 4.5/4.6 post-LLM-cutoff changes (SDL3 gamepad backend, dual-focus system, physics_frame signal) verified via engine specialist review |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`, godot-specialist technical review |
| **Post-Cutoff APIs Used** | `Node.process_physics_priority` property (Godot 4.x standard; lower values run earlier), `Input.get_joy_guid()` SDL3-backed GUID (4.5+ SDL3 gamepad backend), `Resource.duplicate_deep()` (4.5+ — replaces `duplicate(true)` for nested resources per deprecated-apis.md) |
| **Verification Required** | Event accumulation does not miss button edges between physics ticks; `process_physics_priority = -100` guarantees consumer code reads already-published frames; emergency reset works correctly in Rebinding capture context |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0001 (Config Catalog Architecture) — must be Accepted before implementation stories begin |
| **Enables** | All gameplay system implementation stories (Tank Movement #1, Primary Weapon #2, etc.), UI input routing, local co-op |
| **Blocks** | All Input implementation stories; any story reading player input; Test Infrastructure #27 mock input seam implementation |
| **Ordering Note** | This ADR must be Accepted before any story under `src/core/input/` is started; game code outside `src/core/input/` may not directly reference Godot Input/InputMap APIs per GDD contract |

## Context

### Problem Statement
The Input/Remapping GDD (#25) defines a custom per-player InputReader/PlayerInputFrame architecture that bypasses Godot's global InputMap for gameplay input. This architecture is required to support: per-slot device ownership for local co-op, mixed input sources (gamepad move + mouse aim), context gating (menu suppresses gameplay actions), and deterministic injected tests.

The GDD intentionally leaves 8 implementation details open, marked as ADR-blocked:
1. Godot event entry points (`_input` vs `_unhandled_input` vs `_physics_process`) and their responsibilities
2. Scheduling strategy that guarantees Input publishes frames before gameplay consumers read them
3. Event accumulation so button edges (press/release) are not lost between fixed physics ticks
4. Maximum physical-input-to-gameplay-frame latency target and measurement method
5. `PlayerInputFrame` immutability strategy in GDScript
6. Exact allowlist for Godot Input/InputMap/raw event API usage outside `src/core/input/`
7. UI router boundary — which layer consumes safe-escape events, how multi-player focus works with Godot 4.6 dual-focus
8. Semantic event signal shape for UI/Audio subscribers
9. `ControlsConfig` lifecycle and Config/UserPreferences handoff for `&"controls"`

### Constraints
- **GDScript only (MVP):** No GDExtension for input hot path; budget must be realistic for GDScript performance
- **Godot 4.6 on Windows (primary platform):** D3D12 default, Jolt physics, SDL3 gamepad backend
- **Local co-op (2 players):** Must support keyboard+mouse for P1 and gamepad for P2 simultaneously; mixed input in single-player
- **60 FPS fixed physics tick:** All gameplay logic runs in `_physics_process` at 60 Hz; render frame rate is uncapped
- **Testability:** All input logic must be drivable via injected seams without real hardware; unit tests cannot depend on global Godot Input singleton state
- **Performance budget:** ≤ 0.50 ms average, ≤ 0.75 ms p95, < 1.0 ms worst case per tick for two active players (GDD AC-Perf-01 revised)

### Requirements
- `just_pressed`/`just_released` must be true for exactly one physics tick regardless of render frame rate
- A button press and release that happen between two physics ticks must NOT be lost
- Consumers reading in `_physics_process` at default priority must always see the current tick's published frame (no one-tick-lag)
- Window focus loss must cancel all held gameplay actions
- Hot-plugged gamepads must be reliably detected with debouncing
- Emergency reset gesture (Esc/Start hold 3s) must work in ALL contexts including active Rebinding capture
- `PlayerInputFrame` objects must be pooled to avoid per-tick GC allocations
- Schema versioning for `InputBindingProfile` must support forward/backward compatibility across game updates

## Decision

### Architecture Overview

The `InputReader` is an Autoload singleton that collects raw Godot input events in `_input()`, accumulates them between physics ticks, processes them into per-player `PlayerInputFrame` snapshots at the START of each fixed physics tick (before any gameplay `_physics_process` runs), and publishes immutable frames that consumers read via dependency injection.

```
┌─────────────────────────────────────────────────────────────────┐
│ Godot Engine                                                    │
│  (OS input events arrive here between render frames)            │
└─────────┬───────────────────────────────────────────────────────┘
          │ _input(event) — called for every raw event,            │
          │              ALWAYS first (Autoload order)             │
          ▼
┌─────────────────────────────────────────────────────────────────┐
│ InputReader (Autoload)                                          │
│  ┌───────────────────────────────────────────────────────────┐  │
│  │ Event Accumulator: per-player ring buffer (size 16)       │  │
│  │  • button events — duplicated, appended (full sequence)   │  │
│  │  • axis/mouse move — merged to latest value               │  │
│  │  • monotonic timestamp attached on insert                 │  │
│  └──────────────┬────────────────────────────────────────────┘  │
│                 │                                               │
│                 │ _physics_process (process_physics_priority=-100) │
│                 ▼                                               │
│  ┌───────────────────────────────────────────────────────────┐  │
│  │ Tick Handler: runs BEFORE ANY default-priority _physics_process │  │
│  │  1. Drain event buffer                                   │  │
│  │  2. Apply device ownership filters                       │  │
│  │  3. Detect emergency reset hold progress                 │  │
│  │  4. Resolve queued context transitions (latch at tick     │  │
│  │     start; pause_requested suppresses remaining-tick      │  │
│  │     gameplay immediately)                                │  │
│  │  5. Compute button edges (just_pressed/just_released)    │  │
│  │  6. Run formulas F-1 through F-6 per player              │  │
│  │  7. Apply source arbitration for hybrid input            │  │
│  │  8. Publish PlayerInputFrames to pool                    │  │
│  │  9. Emit semantic signals for UI/Audio                   │  │
│  └──────────────┬────────────────────────────────────────────┘  │
│                 │                                               │
│                 │ PlayerInputFrame (immutable-by-contract)     │
│                 ▼                                               │
│  Gameplay consumers (movement, weapons, Duang...) —             │
│  inject InputReader, call get_frame(player_slot)                │
└─────────────────────────────────────────────────────────────────┘
```

### Key Interfaces

#### InputReader Public API

```gdscript
class_name InputReader
extends Node

## Returns the immutable PlayerInputFrame for the current fixed tick.
## Gameplay consumers call this in _physics_process.
func get_frame(player_slot: int) -> PlayerInputFrame

## Test seam: inject a raw input event (bypasses Godot Input singleton).
## Unit tests use this exclusively.
func inject_event(event: InputEvent, player_slot_override: int = -1) -> void

## Test seam: inject a monotonic time value (seconds).
func set_mock_clock(time_seconds: float) -> void

## Device recovery API — called by UI after user confirmation.
func device_recovery_accept(player_slot: int, device_id: int) -> void
func device_recovery_confirm_reassignment(player_slot: int, new_device_id: int) -> void

## Context change requests are queued, applied at next tick start.
func request_context_change(new_context: InputContext) -> void

## Emitted when a semantic input/UI event occurs.
signal semantic_event(event_name: StringName, payload: Dictionary)

## Emitted when InputReader encounters a recoverable fault.
signal input_system_fault(error_code: int, message: String)

## Test seam per CR-6a / TR-test-004 (additive amendment 2026-07-31).
## Called by IsolatedGutTest.before_each between unit tests. Resets InputReader
## to construction state: clears per-player event buffers, held-button sets,
## monotonic clock, frame object pool, injected MockInputProxy, and semantic
## event emission counters. Does NOT reset ControlsConfig cache (that is
## Config-owned; call test_inject_config separately if needed).
## Production code MUST NOT call this.
func _test_reset() -> void
```

#### PlayerInputFrame Contract

```gdscript
class_name PlayerInputFrame
extends Resource

## Monotonic version counter — increments on every new publish.
## Consumers can detect accidental reuse/modification by checking this.
var frame_version: int

var player_slot: int
var move: Vector2                   # magnitude 0.0–1.0 (F-1/F-2 output)
var aim_direction: Vector2          # unit vector when has_aim=true
var has_aim: bool
var buttons: Dictionary[StringName, ButtonState]
var active_source_by_action: Dictionary[StringName, InputSource]
var context: InputContext

## Consumers MUST treat frames as READ-ONLY after publication.
## Input does not modify the frame after publish.
## frame_version changes if a new frame is published — detecting
## stale frames is the consumer's responsibility.
```

#### Scheduling: How We Guarantee Ordering

1. InputReader is registered in Project Settings **after ConfigCatalog** (which must be autoload[0] per ADR-0001 / AC-API-03). Autoload list position does not determine tick-execution order; that guarantee comes from the `process_physics_priority` node property in point 2.
2. In `_ready()`, after awaiting `ConfigCatalog.ready_completed` (per ADR-0001 Rule 25 and §ControlsConfig Lifecycle below), set the node's physics process priority:
   ```gdscript
   func _ready() -> void:
       # After awaiting ConfigCatalog.ready_completed per Rule 25:
       process_physics_priority = -100  # run BEFORE all default-priority (0) gameplay nodes
   ```
   `Node.process_physics_priority` is a Godot built-in property where **lower values run earlier**. -100 ensures InputReader's `_physics_process(delta)` runs before any node's default-priority (0) `_physics_process`.
3. In InputReader's own `_physics_process(delta)`, publish the PlayerInputFrames **before** gameplay consumers' `_physics_process` runs (because -100 < 0).
4. Consumers do NOT need to set special priority; they simply read `get_frame()` in their `_physics_process` at default priority (0), which runs after our -100 handler.

**Latency guarantee:** `process_physics_priority = -100` guarantees InputReader's `_physics_process(delta)` fires before any default-priority gameplay node's `_physics_process(delta)`, satisfying the "tank obeys instantly" player fantasy. Gameplay consumers at priority 0 always see this tick's published frame when their own `_physics_process` runs. Maximum physical-input-to-gameplay-frame latency ≤ 1 physics tick (16.6 ms at 60 FPS). An event arriving the instant after one tick starts is processed at the next tick start, 16.6 ms later. Engine-specialist verification (2026-07-31, correction) confirmed `process_physics_priority` guarantees ordering regardless of autoload list position; the "first autoload" claim from the initial Proposed draft was unnecessary and is removed.

#### Event Accumulation (No Lost Edges)

Godot guarantees that all input events arriving between two physics ticks are delivered via `_input()` callbacks before the next `physics_frame` signal fires. However, multiple events of the same type can arrive in one interval (e.g., high-DPI mouse, fast typing). Rules:

1. **In `_input(event)`:**
   - **Call `event.duplicate_deep()`** before storing. Godot pools and reuses InputEvent objects; storing a raw reference results in data corruption. `duplicate_deep()` is used uniformly across the project per deprecated-apis guidance (InputEvent is flat, so semantics match `duplicate(true)`).
   - Append button press/release events to per-player ring buffer.
   - **Merge** axis events and mouse motion — only the latest value per axis per player is kept (not all intermediate positions).
   - Attach injected/monotonic timestamp.
   - Always run emergency reset detection (does not consume the event).
   - If `context == GAMEPLAY` and the event is a UI navigation key (Esc/Enter/arrows), call `accept_event()` to prevent Control nodes from acting on it during gameplay.
   - If `context != GAMEPLAY`, do NOT `accept_event()`; let events flow to `_unhandled_input` for UI Control processing.

2. **In `_physics_process(delta)`:**
   - Drain buffer and process all events sequentially.
   - For press events: set `just_pressed = true` for this tick, record `pressed_at_seconds`, add to held set.
   - For release events: set `just_released` or `released_canceled`, record `released_at_seconds`, remove from held set.
   - For axis events: update raw axis/mouse vectors.
   - After processing all events, compute vector actions (F-1/F-2/F-3/F-5), source arbitration, and formulas.
   - Publish frames from the object pool.
   - After emission: clear `just_pressed`/`just_released`/`released_canceled` flags for next tick.
   - Clear event buffer.

#### UI Router Boundary and Multi-Player Focus

1. InputReader does NOT directly instantiate UI scenes. It owns input detection and semantic event emission.
2. **Godot 4.6 dual-focus awareness:** `Control.grab_focus()` sets only keyboard/gamepad focus; mouse focus is tracked separately via hover state.
3. **Multi-player focus:** The UI Router (owned by Pause/Menu/Level Flow #20) maintains a `focused_control: Control` reference PER PLAYER SLOT. When a player's `ui_nav`/`ui_accept`/`ui_cancel` arrives, the router navigates or activates only that player's focused control.
4. **Mouse input** uses Godot's default mouse hover/click path (single-cursor OS mouse). In co-op, only P1 owns mouse input.
5. **Safe-escape priority** (as defined in GDD) is enforced by the UI Router: `Rebinding cancel` → `Conflict dialog cancel` → `DeviceLost recovery/back` → `Modal dialog back` → `Pause/Menu back` → `Gameplay pause`. Higher-priority handlers call `accept_event()` / stop propagation so lower-priority handlers don't fire.
6. When a popup closes, the router restores focus to the originating player's previously focused control.
7. **Mouse clicks do NOT erase gamepad/keyboard focus ring** (GDD rule); Control nodes set `focus_mode = FOCUS_ALL` to be reachable by all input methods.

#### PlayerInputFrame Immutability in GDScript

GDScript cannot enforce language-level immutability. The strategy is:

1. **Contract:** After `publish()` returns, InputReader does not modify the frame object for the remainder of the tick.
2. **Object pooling:** Frames are acquired from a pool on publish and returned to the pool after the tick ends. Consumers must not hold references to frames after their `_physics_process` returns.
3. **Frame versioning:** Each published frame gets an incrementing `frame_version` integer. A consumer can detect accidental stale reads by checking that `frame_version` matches the expected version for the current tick.
4. **No setters:** `PlayerInputFrame` fields are plain `var`s (not properties with setters) for performance, but code review enforces that only InputReader writes to them.
5. **Test coverage:** A dedicated test (AC-Contract-05) verifies that frames are not mutated after publication by re-reading frame content at the end of the tick.

#### Godot Input API Allowlist Outside `src/core/input/**`

The static contract scanner (advisory, not blocking) flags these patterns outside allowlisted paths:

| Banned Pattern | Exception |
|---------------|-----------|
| `Input.is_action_pressed`, `Input.is_action_just_pressed`, `Input.is_action_just_released` | None — use `InputReader.get_frame()` |
| `Input.get_vector`, `Input.get_axis`, `Input.get_action_strength` | None — use frame values |
| `InputMap.action_get_events`, `InputMap.*` binding queries | Approved remap-capture UI (listed explicitly) |
| `Input.get_joy_axis`, `Input.get_joy_name`, `Input.get_connected_joypads` | Approved device setup/remap UI only |
| `Input.start_joy_vibration` | Audio system via InputReader-provided `rumble(player_slot, ...)` API |
| `InputEvent` type checks in production gameplay code | None — handle via ButtonState/semantic events |
| `Input.parse_input_event()` | Isolated integration test scenes only; **forbidden in unit tests** (use MockInputProxy) |
| `Input.warp_mouse()` | Camera system only, via a dedicated `set_mouse_warp_in_progress(in_progress: bool)` seam on InputReader (prevents warp from being treated as meaningful aim delta) |
| `Input.set_mouse_mode()` | Approved UI/pause code only |

**Always allowed anywhere:** `Input.get_key_string()` for UI display, `Input.is_key_pressed` for debug/editor tools (not gameplay).

Allowlisted paths:
- `src/core/input/**` — InputReader implementation
- Approved remap-capture UI (defined in UI spec)
- Test fixtures under `tests/` using `# input-contract-allow: test-fixture`
- Debug/editor tools with `# input-contract-allow: debug-tool`

#### Semantic Event Signal Shape

All semantic events are emitted through a single signal to avoid per-event signal overhead:

```gdscript
signal semantic_event(event_name: StringName, payload: Dictionary)
```

**Payload common fields:**
- `player_slot: int` — -1 for system/global events
- `device_class: StringName` — `&"keyboard_mouse"`, `&"gamepad"`, `&""` (system)
- `context: InputContext`
- `action: StringName` (when applicable)
- `reason_code: int` (enum, defined per event family)
- `severity: int` — 0=info, 1=warning, 2=error
- `device_label: String` (when safe for display — NOT a localization key)
- `is_reconnect: bool` (device events only)
- Timestamp from injected monotonic clock

Event families and their reason codes are documented in GDD Section 8. New events must be added to this ADR's GDD Requirements Addressed table when introduced.

`ui_nav_moved` and `ui_nav_blocked` are rate-limited by `ui_repeat_delay_ms` before emission to prevent audio spam during held navigation.

#### ControlsConfig Lifecycle and Config Integration

1. `ControlsConfig` is a concrete `BaseConfig` subclass (per ADR-0001) registered under catalog key `&"controls"`.
2. InputReader **awaits `ConfigCatalog.ready_completed` signal** (per ADR-0001 Rule 25) in its `_ready()` before processing gameplay input. Before ready completion, only engine-safe emergency defaults are active (menu reachability guaranteed).
3. InputReader caches the effective `ControlsConfig` instance (after UserPreferences modifiers applied via Config pipeline).
4. On `layer_changed(layer_id, affected_keys)` signal from Config/modifier layers, Input checks if `&"controls"` is in `affected_keys`. If yes, it invalidates its cache on the NEXT tick boundary (not mid-tick) and refreshes from Config. If affected keys don't include `&"controls"`, no refresh.
5. Engine-safe fallback defaults (hardcoded last-resort bindings):
   - **Keyboard/Mouse:** WASD move, mouse aim, LeftClick fire_primary, Space charge_weapon, LeftShift dash_ram, Esc pause/emergency-hold, Enter ui_accept, Arrow keys ui_nav
   - **Gamepad:** LeftStick move, RightStick aim, A (South) fire_primary/ui_accept, X (West) charge_weapon, LeftBumper dash_ram, Start pause/emergency-hold, B (East) ui_cancel, DPad ui_nav
   - These are used ONLY when Config fails to load or emergency reset activates. They are NOT user-configurable.

#### Hot-Plug and Device Lifecycle

1. On `Input.joy_connection_changed(device, connected)` signal:
   - If `connected == true`: **debounce 100 ms** before reading device metadata. Metadata (name, VID/PID, SDL GUID via `Input.get_joy_guid(device)`) may not be available immediately in SDL3.
   - If `connected == false`: start a **100 ms instant-glitch grace timer**. If the same GUID reconnects within 100 ms, treat as transparent (no DeviceLost, held buttons remain held). If >100 ms elapse, cancel all held actions for that device and enter DeviceLost flow per GDD.
2. **Device fingerprint ladder for reconnect matching (revised priority):**
   1. SDL stable GUID (`Input.get_joy_guid()`, Godot 4.5+)
   2. Vendor ID + Product ID
   3. Controller name + previous player slot profile
   4. Explicit user confirmation (if above are ambiguous)
3. **Keyboard/mouse:** No reliable disconnect event. Window focus loss (`application_focus_out`) releases all held actions. Soft heartbeat warning after 10 seconds of no keyboard/mouse input while focused (does not enter DeviceLost — this is a soft indicator, not a hard state change).
4. When `application_focus_out` fires: cancel all held gameplay actions with `released_canceled = true` on the next tick (players cannot hold charge/Duang through alt-tab).

#### Schema Migration for InputBindingProfile

1. **Storage format:** Bindings store keys/buttons as **human-readable string representations** (via `OS.get_keycode_string()` / keycode string names for Godot enums), NOT raw enum integers. This survives Godot enum renumbering between versions.
2. **Version handling:**
   - `schema_version < 1`: Discard profile, fall back to defaults (pre-MVP data not preserved).
   - `schema_version == 1`: Load normally; missing fields get defaults; unknown fields are preserved in an `_extras` Dictionary (using `Resource._get()`/`_set()`/`_get_property_list()`) and written back on save, enabling safe forward compatibility with newer versions.
   - `schema_version > 1`: Known fields load; unknown fields preserved in `_extras`; no crash on downgrade.
3. **Partial corruption recovery:** If bindings section fails validation but preferences section is valid, reset bindings to defaults and preserve preferences (not all-or-nothing).
4. **Enum migration table:** A version-keyed mapping table (`const MIGRATIONS: Dictionary`) converts legacy strings/names to current canonical names during load. If a token is not found after migration, it is dropped with one structured warning and replaced by default.

#### Fault Recovery

GDScript has no try-catch. Defensive strategy:

1. Explicit null/validity checks at all input-to-internal boundaries (event processing, player slot lookups, Config access).
2. If an unrecoverable state is detected during tick processing (NaN vector, invalid device reference, pool exhaustion):
   - Log one structured error via injected logger.
   - Clear event buffer, reset per-player held state to all-released for the affected tick.
   - Emit `input_system_fault(error_code, message)` signal.
   - Publish "safe frames" for all players: zero vectors, all buttons released, current context preserved (does NOT force Menu context on first fault — that would interrupt gameplay).
   - If **3 consecutive ticks** fault, force context to Menu and trigger a soft reset prompt.
3. Release builds must NOT use `assert()` for these checks (asserts are compiled out in release). Use explicit `if not is_instance_valid(...):` guards.

#### Event/Object Pooling

1. `PlayerInputFrame` and `ButtonState` objects are pre-allocated at initialization (pool sizes: 4 frames × 2 players = 8 frames; 12 actions × 2 players = 24 button states).
2. On publish: acquire from pool, populate, hand out.
3. At tick end: all frames are returned to the pool, all fields reset to neutral (zero vectors, false flags, zero timestamps) for next tick.
4. Hot paths use pre-cached `StringName` constants for all action names (no string construction per tick).

## Alternatives Considered

### Alternative 1: Use Godot InputMap Exclusively for Everything
- **Description**: Rely entirely on Godot's built-in `InputMap`, `Input.is_action_pressed()`, `Input.get_vector()`, built-in deadzones. Implement per-player routing by swapping InputMap action contexts.
- **Pros**: Minimal custom code; Godot handles deadzones, events, serialization.
- **Cons**: Cannot support per-player device ownership (Godot InputMap is global, not slot-scoped); mixed input sources (gamepad move + mouse aim) per player require hacks; UI/gameplay context separation is fragile; tests cannot inject per-player frames deterministically; Godot 4.6 dual-focus makes action routing more complex.
- **Rejection Reason**: Godot InputMap is designed for single-player input. Per-slot ownership and mixed-source arbitration are MVP-critical features that require a custom layer; wrapping Godot InputMap would add indirection without solving these fundamental limitations.

### Alternative 2: Process Events in `_input` Directly (No Accumulator)
- **Description**: Compute button state immediately in `_input()` as events arrive, publish actions immediately rather than waiting for physics tick.
- **Pros**: Lowest possible latency; no event buffer.
- **Cons**: Consumers running in `_physics_process` would see inconsistent state depending on whether events arrived before or after their `_physics_process` ran in a given frame; double-consumption bugs if an event arrives mid-consumer logic; impossible to guarantee all consumers see the same snapshot in a tick.
- **Rejection Reason**: Deterministic per-tick snapshots are a hard requirement for testability and eliminating order-dependent gameplay bugs.

### Alternative 3: GDExtension for Hot Path (C++ InputReader)
- **Description**: Move the event processing and formula execution to a C++ GDExtension for maximum performance.
- **Pros**: Can hit 0.20 ms budget easily; more control over memory.
- **Cons**: Adds native build complexity to MVP; slower iteration; requires cross-platform C++ toolchain; GDScript can hit the revised 0.50 ms budget with pooling and pre-cached StringNames.
- **Rejection Reason**: Premature optimization for MVP. Profile first; move to GDExtension after profiling proves it necessary if >0.75 ms p95 cannot be achieved in GDScript.

## Consequences

### Positive
- Deterministic per-tick input snapshots eliminate order-dependent bugs and double-consumption.
- All gameplay code uses a single input interface, making testing straightforward (MockInputProxy).
- 16.6 ms maximum latency satisfies the "instant obedience" player fantasy.
- Emergency reset works in all contexts, eliminating menu-lock player traps.
- Schema migration with `_extras` preserves forward compatibility without crashes.
- Explicit API allowlist prevents accidental direct Godot Input reads from gameplay code.
- Multi-player focus tracking works correctly with Godot 4.6 dual-focus system.

### Negative
- Significant custom code (~1000-1500 LOC estimated) instead of using Godot InputMap out of the box.
- Pooling and explicit state management adds complexity compared to naive "just read Input.is_action_pressed()".
- Must maintain the allowlist scanner; drift is possible as new code is added.
- Per-player focus tracking duplicates some of Godot Control's focus logic (necessary for multi-player).
- String-based key storage for migration safety is slightly less performant than raw enum integers (negligible at load time only).

### Risks

| Risk | Mitigation |
|------|-----------|
| `process_physics_priority` doesn't guarantee ordering in all edge cases | Add an integration test that verifies consumer code at priority 0 sees the published frame; add explicit test for InputReader running before a consumer node at default priority |
| Event buffer overflow (spam attacks, buggy hardware) | 16-event ring buffer drops oldest events with one structured warning when full; mouse motion events are merged so high-DPI mice can't overflow the buffer |
| SDL3 GUID instability across driver updates | Vendor/Product/name fallback ladder handles ambiguous reconnection; explicit user confirmation resolves remaining ambiguity |
| Pool exhaustion from bug holding references | Debug-mode detection of frames not returned to pool after tick; release mode gracefully allocates new frames with warning |
| GDScript performance exceeds budget | Pre-cache StringNames, merge mouse/axis events, avoid per-tick Dictionary allocations where possible; profile early; GDExtension migration path exists if needed |
| Future Godot version changes InputEvent pooling behavior | Engine reference docs are version-pinned; engine upgrade ADR will explicitly re-verify `event.duplicate(true)` requirement |

## GDD Requirements Addressed

| GDD System | Requirement | How This ADR Addresses It |
|------------|-------------|--------------------------|
| input-remapping.md | Runtime input architecture rules 1-10 (GDD §1) | Defines Autoload shape, _input vs _physics_process split, event accumulator, snapshot publication |
| input-remapping.md | Implementation readiness gates (GDD §1.1) | All 8 ADR-blocked items from GDD are resolved by this ADR |
| input-remapping.md | Fixed input tick order (GDD §1.8) | Explicit ordering via Node.process_physics_priority = -100; tick step sequence defined |
| input-remapping.md | PlayerInputFrame immutability (GDD §1.10) | Contract + versioning + pool + test coverage defined |
| input-remapping.md | Godot InputMap allowlist (GDD gates) | Explicit banned/allowed patterns table |
| input-remapping.md | UI router boundary (GDD §4, rules 23-27) | Per-player focus, dual-focus awareness, safe-escape consumption, input event accept_event() rules defined |
| input-remapping.md | Semantic event shape (GDD §8, rules 50-53) | Single semantic_event signal with documented payload fields |
| input-remapping.md | ControlsConfig lifecycle (GDD §6, rule 40) | ADR-0001 await_ready, cache invalidation on layer_changed, engine-safe fallbacks defined |
| input-remapping.md | DeviceLost recovery (GDD §7, rules 47-49) | Hot-plug debounce, 100ms glitch grace, fingerprint ladder priority updated to SDL GUID, DeviceLost any-device input rule enforced |
| input-remapping.md | Serializable profile schema (GDD §6, rule 47) | Schema versioning, string-based key storage, partial corruption recovery, _extras forward compat defined |
| input-remapping.md | Performance budget (GDD Tuning Knobs) | 0.50 ms avg / 0.75 ms p95 budget; pooling, event merging, StringName pre-caching as optimizations |
| input-remapping.md | Test seams (GDD §1.7) | inject_event, set_mock_clock, recovery API methods defined; MockInputProxy vs parse_input_event() rules |
| input-remapping.md | AC-Perf-02 (allocation budget) | Pooling strategy bounds allocations to warm-up; < 0.5 KB/tick target achieved via object reuse |
| input-remapping.md | AC-Contract-01c (integration test seam) | Both MockInputProxy (unit) and Input.parse_input_event (integration in isolated scenes) paths defined |
| config-data-driven.md | ConfigCatalog.await_ready() requirement (ADR-0001 Rule 25) | InputReader awaits ready_completed in _ready before gameplay |
| config-data-driven.md | layer_changed invalidation (ADR-0001) | Input checks affected_keys for &"controls" and refreshes on next tick boundary |
| test-infrastructure.md | CR-6a / Q-4 every autoload with mutable state implements `_test_reset()` called by `IsolatedGutTest.before_each` | Additive amendment 2026-07-31 adds `_test_reset()` to InputReader public interface (Key Interfaces above); clears event buffers, held sets, mock clock, object pool, injected mock proxy; additive-only per ADR-0001 Decision 4 policy |

## Performance Implications

- **CPU:** ~0.40–0.55 ms average per tick for two players (estimated); p95 < 0.75 ms; worst-case (hot-plug + config change) < 1.0 ms. Largest costs: vector normalization (3× per player per tick), button state dictionary updates, and signal emission overhead.
- **Memory:** Pre-pooled ~8 PlayerInputFrame + ~24 ButtonState objects ≈ 2–3 KB steady state. Event buffer is 16 events per player (< 4 KB). No per-tick GC allocations after warm-up.
- **Load Time:** Config load + controls default initialization < 5 ms (part of ConfigCatalog boot budget per ADR-0001).
- **Network:** Not applicable (local co-op only; no netcode in MVP).

## Migration Plan

No existing code to migrate — greenfield foundation system. After this ADR is Accepted:

1. Implementation stories for `src/core/input/` can be created under `/create-stories`.
2. Test Infrastructure (#27) implements MockInputProxy test seam against the interfaces defined here.
3. GDD AC-Contract-01 static scanner allowlist is created at `tools/qa/input_contract_allowlist.txt` referencing this ADR.
4. All downstream consumer GDDs (Movement, Weapons, etc.) reference this ADR for input access patterns.
5. **`_test_reset()` seam (additive amendment 2026-07-31, Decision per TR-test-004 / Q-4):**
   Implement `InputReader._test_reset()` per the Key Interfaces contract added above (clears event buffers, held sets, mock clock, object pool, mock proxy; does not reset ControlsConfig cache). Additive-only; no existing API changes.

## Validation Criteria

This decision is validated as correct when:

1. **Latency test:** High-speed camera test or injected event test verifies that a button press is visible in `get_frame()` on the next physics tick (≤16.6 ms after physical press).
2. **No lost edges test:** Rapid press+release sequences injected between two physics ticks are all captured (just_pressed and just_released both fire in consecutive ticks).
3. **Ordering test:** A consumer node at default `process_physics_priority = 0` always sees the InputReader-published frame with the correct version for that tick.
4. **Performance test:** 600-tick headless benchmark meets 0.50 ms avg / 0.75 ms p95 (GDD AC-Perf-01).
5. **Allocation test:** Warmed steady state allocates < 0.5 KB per tick with no per-tick GC peaks (GDD AC-Perf-02).
6. **Fault injection test:** Injecting NaN vectors and invalid device IDs triggers `input_system_fault` signal without crashing; frames remain valid.
7. **Co-op test:** P1 keyboard/mouse and P2 gamepad input are correctly routed to separate slots; cross-slot input leakage is zero.
8. **Context gating test:** Menu context suppresses gameplay actions; pause_requested immediately suppresses the remainder of the current tick's gameplay actions.
9. **Emergency reset test:** Holding Esc/Start for 3s triggers reset even during active Rebinding capture; menu navigation is restored.
10. **Schema migration test:** Version-0, version-1, and future-version profiles load without crash; unknown fields are preserved round-trip.

## Related Decisions

- ADR-0001: Config Catalog Architecture (dependency)
- GDD: design/gdd/input-remapping.md (implements)
- GDD: design/gdd/config-data-driven.md (integrates with)
- Future ADRs: Test Infrastructure, UI Input Router, Local Co-op device assignment
