# Input / Remapping System

> **Status**: Needs Revision — 2026-07-20 cross-GDD review identified Rule 6 vs AC-Context-03 pause-suppression contradiction; one targeted fix applied in-session.
> **Author**: User + Claude (`/design-system`, `/design-review` revision)
> **Last Updated**: 2026-07-08
> **Implements Pillar**: Pillar 1 (高速重装), Pillar 3 (主动进攻胜过被动生存), Pillar 5 (易上手，可精通)
> **Blocking Items Addressed (2026-07-08)**: DeviceLost any-device recovery, capture-context emergency reset, ui_nav/ui_accept locked fallbacks, emergency reset (Esc/Start 3s) with visual feedback, consistent brief-release tolerance, realistic GDScript performance budget (0.50ms avg / 0.75ms p95), best-effort static contract scanning, 8 new negative-test ACs, pause-immediate-suppression, toggle-charge UX clarity, global device-takeover prompt glyphs

> **Quick reference** — Layer: `Foundation` · Priority: `MVP` · Key deps: Config / Data-Driven (#26)

## Overview

The Input / Remapping System is the foundation layer that turns raw keyboard,
mouse, and gamepad events into deterministic **per-player input frames** consumed
by gameplay, UI, and tests. It owns four contracts: the **runtime reader contract**
(`PlayerInputFrame` / `InputReader`, not direct gameplay reads from Godot's global
`Input` singleton), the **action schema contract** (button, vector, axis, mouse,
edge, hold, and release payloads), the **device-ownership contract** (which device
or device pair drives each local player slot, including explicit co-op join and
hot-plug recovery), and the **remapping & preferences contract** (how bindings,
locked fallbacks, deadzones, sensitivity, accessibility alternatives, and
per-player preferences are validated and serialized). Gameplay systems never read
hardware or Godot global actions directly; they receive player-scoped input
snapshots, so movement, weapons, Duang, UI, and local co-op behave consistently
across keyboard/mouse, gamepad, mixed single-player setups, and automated tests.

## Player Fantasy

**The moment-to-moment fantasy — "the tank obeys instantly."** The player thinks
"cut left, fire, Duang" and the tank does exactly that with no mushy delay or
fighting the controls. Heavy-tank weight comes from animation, inertia, audio, and
feedback — never from ambiguous input. A key press, stick deflection, trigger pull,
or remapped adaptive-control button produces the same named intent every fixed
input frame.

**The configuration fantasy — "these are my controls."** A newcomer can accept the
default layout and fight within seconds. A veteran can remap actions, use gamepad
movement with mouse aim, tune separate move/aim deadzones, choose toggle charge,
adjust input buffers, and recover from mistakes through reset, undo, and locked
escape paths. The player is warned before destructive changes and is never left
unable to navigate menus or control the tank.

**The co-op fantasy — "we just grab controllers and go."** Two local players can
join with explicit, readable intent instead of accidental stick noise. Each slot
owns exactly one gameplay source, prompts show the right device per player/action,
and a lost controller opens a clear recovery flow that either reconnects,
reassigns, or drops to single-player without losing the run.

## Detailed Rules

### 1. Runtime input architecture

1. **Gameplay consumers read only `InputReader` / `PlayerInputFrame`.** Production
   gameplay scripts outside `src/core/input/**` and approved remap-capture UI do
   not call Godot `Input`, `InputMap`, `InputEvent*`, keycode, joypad button, axis,
   or device-id APIs directly. They receive input through an injected reader.
2. **Godot `InputMap` is not the gameplay contract.** It may provide designer
   default templates and UI navigation defaults, but runtime player ownership,
   per-player remaps, injected tests, and mixed input are resolved by the custom
   Input layer.
3. **Input is sampled into immutable per-player frames.** Each fixed input tick,
   Input produces one `PlayerInputFrame` per active player slot. All consumers in
   that tick read the same snapshot, preventing double-consumption or order-based
   edge bugs.
4. **The public reader shape is:**

   | Field / Method | Type | Notes |
   |---|---|---|
   | `get_frame(player_slot)` | `PlayerInputFrame` | Returns the immutable frame for the current fixed tick. |
   | `PlayerInputFrame.move` | `Vector2` | Magnitude 0.0–1.0 after F-1/F-2. |
   | `PlayerInputFrame.aim_direction` | `Vector2` | Unit vector when `has_aim=true`; last/default direction when mouse is degenerate. |
   | `PlayerInputFrame.has_aim` | `bool` | False when a stick aim source is centered and no hold-last rule applies. |
   | `PlayerInputFrame.buttons[action]` | `ButtonState` | Button state snapshot for each button action. |
   | `PlayerInputFrame.active_source_by_action[action]` | `InputSource` | Used for prompt glyphs and debugging. |
   | `PlayerInputFrame.context` | `InputContext` | `Gameplay`, `Menu`, `Rebinding`, `DeviceLost`, or `AwaitingJoin`. |

5. **`ButtonState` includes edge timestamps and release semantics.**

   | Field | Type | Meaning |
   |---|---|---|
   | `is_pressed` | bool | True while physically/effectively held. |
   | `just_pressed` | bool | True for one fixed input tick after press. |
   | `just_released` | bool | True for one fixed input tick after a normal release. Mutually exclusive with `released_canceled`. |
   | `released_canceled` | bool | True for one tick when Input clears a hold without gameplay intent (focus loss, DeviceLost, context cancel). Mutually exclusive with `just_released`. |
   | `held_seconds` | float | Current monotonic hold duration while held, else 0. |
   | `released_held_seconds` | float | Final duration latched on normal release only; 0 for canceled release. |
   | `pressed_at_seconds` | float | Monotonic timestamp of press edge; stable for the full hold duration and for buffered-edge queries. |
   | `released_at_seconds` | float | Monotonic timestamp of release edge; valid for the release/cancel tick and diagnostics. |
   | `buffer_valid_until_seconds` | float | Timing Assist expiration timestamp for this edge. Zero if Timing Assist is disabled, expired, or not applicable to this action type. |

   **Buffer consumption tracking (revised after review):** `ButtonState` does NOT
   include a `buffer_consumed_by` field. Consumption state is tracked LOCALLY by
   each CONSUMER system (`ArmorCounter`, `DashRam`) which maintains its own
   small list of consumed timestamps. This eliminates TOCTOU race conditions
   when multiple systems check the same buffered edge in the same tick. Each
   consumer independently determines whether it has already processed a given
   timestamp.

6. **Context gating lives inside the reader with tick-latched consistency.**
   Context is latched at the START of each fixed input tick. All input processing
   in that tick uses the latched context value. **Pause/DeviceLost boundary:** When
   a `pause_requested` or DeviceLost event arrives during a tick, gameplay actions
   already sampled earlier in that tick remain in the current `PlayerInputFrame`;
   the request immediately prevents later raw events in the same tick from adding
   new gameplay actions and queues the context change for the START of the next
   tick. The reader never retroactively removes an action that preceded the pause
   request (for example, `fire_primary` sampled before Pause), matching
   AC-Context-03. All other context change requests are likewise queued and applied
   at the START of the next tick. When the latched context is `Menu`, `Rebinding`,
   `DeviceLost`, or another modal state, gameplay actions are suppressed in the
   emitted frame even if raw hardware is active. Consumers do not each implement
   their own pause/input gate.
7. **Testing seams are required.** Input accepts injectable event source, device
   provider, monotonic clock, focus provider, config/effective-preferences provider,
   aim context provider, UI focus router probe, logger/diagnostics sink, allocation
   probe, and profiling sink so GUT can test without real hardware, wall-clock time,
   engine console capture, file I/O, or external profiler hooks.
8. **Fixed input tick order is canonical, but its Godot scheduling is ADR-blocked.**
   Each logical input tick resolves in this order: raw Godot/injected events are
   collected → queued device lifecycle/focus events are applied → context transitions
   and safe-escape consumption are resolved → logical actions are sampled and
   buffered → immutable `PlayerInputFrame`s are published → semantic UI/audio events
   are emitted. Gameplay consumers read only the published frame for that tick. A
   pause/menu/device-loss transition suppresses gameplay actions in the same tick
   unless an AC explicitly states otherwise. Before implementation stories begin,
   the **Input Architecture ADR** must lock the Godot scheduling mechanism
   (Autoload/process priority or equivalent), the relationship to `_input`,
   `_process`, and `_physics_process`, and the max physical-input-to-gameplay
   latency target. MVP target is ≤ one fixed input tick; any larger worst-case path
   requires ADR justification and playtest evidence.
9. **The gameplay contract is custom; Godot `InputMap` is a template/helper only.**
   Runtime gameplay reads the custom `InputReader` contract. Godot `InputMap` may be
   used for designer default templates, editor visibility, and low-level event
   metadata where the ADR approves it, but it never owns player-slot ownership,
   context gating, mixed-source arbitration, or test-injected gameplay frames.
10. **PlayerInputFrame immutability strategy is ADR-blocked.** GDScript does not
    enforce immutable public fields by default. The ADR must choose copy-on-read,
    getter-only snapshots, pooled versioned frames, or an equivalent strategy, and
    define the performance budget and mutation-detection test for that choice.

#### Implementation readiness gates

Before Input implementation stories begin, an accepted **Input Architecture ADR**
MUST exist and be referenced by those stories. This is a readiness gate, not an
optional documentation task. The ADR must lock:

- the Godot event entry points and responsibilities for `_input`,
  `_unhandled_input`, `_process`, and `_physics_process`;
- the Autoload/process-priority strategy that guarantees Input publishes a fixed
  `PlayerInputFrame` before gameplay consumers read it;
- the max physical-input-to-gameplay-frame latency target and measurement method;
- the `PlayerInputFrame` immutability strategy in GDScript;
- the exact allowlist for production use of Godot `Input`, `InputMap`, raw
  `InputEvent`, joypad, keycode, mouse, and device-id APIs outside
  `src/core/input/**`;
- the UI router boundary, including which layer consumes safe-escape events;
- the semantic event signal shape or event-bus shape used by UI/Audio subscribers;
- the `ControlsConfig` lifecycle and Config/UserPreferences handoff for
  `&"controls"`.

Implementation stories that touch Input must cite the ADR section that resolves
these items. If the ADR intentionally defers any item, the story is blocked until
that item is resolved or explicitly scoped out of the story.

### 2. Action schema

8. **Actions are logical names; bindings are implementation tokens.** A logical
   action like `move` may be built from multiple component bindings. Gameplay sees
   only the logical action payload.
9. **MVP logical actions are:**

   | Logical Action | Payload | Required | Notes |
   |---|---|---|---|
   | `move` | Vector2 | Yes | Aggregated from component directions or analog stick. |
   | `aim` | Vector2 + `has_aim` | Yes | Mouse positional aim, right stick aim, or keyboard-only digital aim components (`aim_left/right/up/down`). |
   | `fire_primary` | ButtonState | Yes | Main cannon. |
   | `charge_weapon` | ButtonState | Yes | Hold/release or toggle-mode charge; Input emits duration only. |
   | `armor_counter` | ButtonState + timestamp | Yes | Duang input; timing window owned by #4, but Input provides edge timestamp/buffer hook. |
   | `dash_ram` | ButtonState | Yes | Drift/ram burst; final naming confirmed by Tank Movement #1. |
   | `pause` | ButtonState | Locked fallback required | Opens pause/system menu. |
   | `ui_accept` | ButtonState | Yes | Menu confirm. |
   | `ui_cancel` | ButtonState | Locked fallback required | Menu back/cancel. |
   | `ui_nav` | Vector2 | Yes | UI navigation, implemented via directional components. |
   | `join_player` | ButtonState | Yes in co-op/setup contexts | Explicit co-op join / slot claim action. |

10. **Vector actions use component schema.** `move`, `ui_nav`, and accessibility
    `aim` define `*_left`, `*_right`, `*_up`, `*_down` component bindings and/or an
    analog-vector binding. The reader aggregates components, resolves opposing
    directions, normalizes diagonal digital input, resolves same-action source
    arbitration, and then applies formulas.
11. **Digital opposing directions neutralize.** For digital vector components,
    `x = int(right_pressed) - int(left_pressed)` and
    `y = int(down_pressed) - int(up_pressed)`. Therefore left+right = 0,
    up+down = 0, and diagonals are normalized to magnitude 1.0 before F-1/F-5.
12. **Analog vector bindings are paired X/Y sources.** A 2D stick binding stores
    `binding_kind=analog_vector`, `x_axis_code`, `y_axis_code`, optional axis
    inversion, source device, deadzone owner, and `merge_policy`.

    **Source arbitration is immediate for gameplay and uses global device takeover
    for prompts.** MVP merge policy is `last_meaningful_source_wins`: within one
    logical action, the most recent source whose magnitude exceeds its meaningful
    threshold owns the vector for gameplay in that same tick. Prompt glyphs use
    **global device takeover** rather than per-action switching: when a meaningful
    input arrives from a new device class (keyboard/mouse → gamepad or gamepad →
    keyboard/mouse), ALL action prompts switch to that device class after
    `prompt_source_dwell_ms`, preventing HUD visual "tiling" with mixed keyboard/
    mouse/gamepad glyphs. When the player uses mixed input (e.g., gamepad move +
    mouse aim in single-player), a small mixed-input indicator appears rather than
    showing half keyboard/half gamepad glyphs. Equal-tick source ties resolve by
    explicit priority per action for gameplay: keyboard digital aim > mouse
    positional aim with delta above `aim_epsilon` > gamepad analog aim; analog
    stick movement > keyboard movement for `move`; same-action duplicate button
    edges collapse only after conflict policy and accessibility duplicate mode are
    applied. Runtime device id is used only as a same-class, same-tick tie-breaker.
    Opposite digital directions still neutralize before source arbitration.
11. **Binding tokens are serializable.** Each binding token records:

    | Field | Example | Notes |
    |---|---|---|
    | `device_class` | `keyboard_mouse`, `gamepad` | MVP treats keyboard+mouse as one device class. |
    | `token_type` | `key`, `mouse_button`, `gamepad_button`, `gamepad_axis`, `mouse_position` | Mouse motion is not capturable as a button binding. |
    | `code` | `Key.D`, `MouseButton.LEFT`, `JoyButton.A`, `JoyAxis.RIGHT_X` | Stored as stable symbolic token, not localized display text. |
    | `axis_direction` | `positive`, `negative`, `both` | Required for axis tokens. |
    | `press_threshold` | `0.55` | Required when an analog trigger/axis is used as a button. |
    | `release_threshold` | `0.45` | Hysteresis for analog button release. |
    | `locked` | `true/false` | True for non-removable fallback entries. |

12. **Analog triggers may bind to button actions.** They require press/release
    thresholds and hysteresis. Analog sticks may bind to vector components; binding
    a stick direction to a button action is rejected unless it is explicitly
    represented as a thresholded accessibility/adaptive token.
13. **Charge remains a weapon-owned mechanic.** Input emits `held_seconds` and
    `released_held_seconds` only. It does not emit charge tiers, damage scalars,
    readiness states, or thresholds.
14. **Toggle charge follows a deterministic state machine.** When `toggle_charge=true`
    (accessibility option, default **false**), the first press of `charge_weapon`
    starts the virtual hold. Physical release does not fire; it only leaves the
    virtual hold active. A second press on a later fixed input tick fires (normal
    release); `ui_cancel` or context loss cancels without firing. Same-tick
    press+release enters `VirtualHeld` and cannot also fire that tick.

    **UX requirement for toggle mode:** When virtual hold is active, the HUD MUST
    display a persistent visible charge indicator (on the turret/charge bar) making
    it unambiguous that charging is still active even with the finger off the button.
    The settings menu for this option includes the explanation: "When enabled, press
    once to start charging, press again to fire. The charge remains active after you
    release the button." The states are:

    | State | Input | Outcome |
    |---|---|---|
    | `Idle` | `charge_weapon just_pressed` | Enter `VirtualHeld`; start monotonic clock; emit `input_charge_virtual_hold_started`. |
    | `VirtualHeld` | physical release | Stay `VirtualHeld`; hold continues; emit `input_charge_virtual_hold_armed` once. |
    | `VirtualHeld` | `charge_weapon just_pressed` again on a later tick | Fire: latches `released_held_seconds`, sets `just_released=true`, emits `input_charge_virtual_hold_fired`, returns to `Idle`. |
    | `VirtualHeld` | `ui_cancel` or context loss (focus/DeviceLost/Menu) | Cancel: sets `released_canceled=true`, `released_held_seconds=0`, emits `input_charge_virtual_hold_cancelled`, returns to `Idle`. |
    | `VirtualHeld` | DeviceLost or pause | Cancel silently for gameplay intent but still emit semantic cancellation for UI/audio. |

    In hold-to-charge mode (`toggle_charge=false`), physical release fires normally.
15. **Duang timing remains #4-owned, and optional Timing Assist is narrowly
    scoped.** Input provides edge timestamps for timing-critical actions. Optional
    Timing Assist may extend eligibility ONLY for `armor_counter` and `dash_ram`,
    and only when `timing_assist_enabled=true`. `fire_primary` and
    `charge_weapon` release are never Timing Assist buffered; they remain strict
    instant-response actions. Input does not change the frame in which an edge is
    seen; it only provides original timestamps and, for eligible actions, buffer
    expiry so downstream systems can implement window-checked forgiveness.
    Timing Assist buffers are cleared on context change, DeviceLost, or focus
    loss. Buffer consumption is action/window-scoped and stored by each consuming
    system as a local consumed-timestamp list. UI navigation buffers, if added by a
    UI spec, are separate from gameplay Timing Assist and are not implied by this
    rule.

### 3. Device ownership and co-op join

15. **Each active co-op player slot owns exactly one gameplay input source:** a
    specific gamepad instance, or the keyboard+mouse pair. No two slots share the
    same source during co-op gameplay.
16. **Single-player supports per-action source blending.** In single-player, the
    player may use gamepad movement and mouse aim simultaneously. Active prompt
    glyphs are tracked per action/source rather than by one global last-device
    value.
17. **Co-op joining is explicit and context-sensitive.** A device claims an open slot
    only through `join_player` in `AwaitingJoin` or co-op setup. In visible setup UI,
    a normal press/confirm on a focused Join button is sufficient. During live
    gameplay, noisy recovery contexts, or any non-focused join prompt, the same
    action uses hold-to-join. Ordinary UI navigation, mouse movement, stick/trigger
    noise, and unrelated gameplay actions do not claim slots.
18. **Default join gesture balances friction and safety.** MVP setup default is a
    visible Join button (`Start`/`South/A`/`Enter` press depending on device class).
    MVP live-context default is a hold-to-join gesture (`Start` or `South/A` held for
    the configured duration on gamepad; `Enter` held for keyboard). Exact defaults,
    hold duration, and accessibility alternatives are Config Resources.
19. **Same-frame join tie-break is deterministic but ephemeral.** If two unowned
    devices perform valid `join_player` in the same injected frame for one slot,
    lower runtime device id wins only as a same-frame, current-session tie-break.
    The loser is offered the next open slot or shown that slots are full.
20. **Runtime device id is never stable identity.** Reconnect matching uses a
    fingerprint ladder: exact platform GUID/fingerprint when available →
    vendor/product pair → controller name and prior slot profile → explicit user
    confirmation if ambiguity remains. Runtime id is only an ephemeral handle for the
    current session and is never persisted or used to prove the same physical
    controller returned.
21. **Keyboard/mouse hot-plug is limited.** MVP supports joypad hot-plug recovery.
    Keyboard/mouse physical unplug detection is not promised beyond focus-loss and
    OS-level input absence; keyboard+mouse remains one logical source.
22. **Third devices are acknowledged, not silently ignored.** During a 2-player
    run, a third device cannot claim a slot, but setup/UI may show a lightweight
    “2/2 slots full” or “available for reassignment” status.

### 4. UI ownership, focus, and safe escape

23. **Every modal UI state has an owner.** Pause/Menu defaults to P1/system owner;
    Remapping is owned by the player/profile being edited; DeviceLost is owned by
    the missing slot. For DeviceLost recovery specifically, **ANY device (including
    unowned/unassigned devices) may navigate the recovery overlay** — emergency
    recovery does not enforce ownership rules, because enforcing ownership can
    leave the player completely stuck if all trusted sources are also lost. In all
    other modal states, input is restricted to the trusted sources in the authority
    table below. Co-op setup accepts input from unowned devices only for explicit
    `join_player` and from owned devices for navigation.

    | Situation | Trusted navigator | May reassign | May drop player | May exit menu |
    |---|---|---|---|---|
    | P2 gamepad lost | P1 source, **any unassigned device**, replacement device after explicit accept | Yes, after confirmation | P1/system owner only | P1/system owner or any device |
    | P1 gamepad lost in co-op | P2 source, keyboard/mouse if available, **any unassigned device**, replacement device after explicit accept | Yes, after confirmation | No; must recover P1 or exit | P2/system fallback or any device |
    | Single-player gamepad lost | Keyboard/mouse if available, **any connected device**, replacement gamepad after accept | Yes | n/a | Any connected device |
    | Device lost during Remapping | Any device (emergency override) | No until transaction cancels | n/a | Yes; transaction rolls back; emergency reset always works |
    | Device lost during Co-op Setup | Existing system owner, keyboard/mouse fallback, or any unassigned device | Yes in setup | Yes before run start | Yes |

    Input owns detection and semantic events. Pause/Menu/Level Flow owns opening and
    focusing the DeviceLost overlay; Input must not directly instantiate UI scenes.
    The DeviceLost overlay MUST clearly indicate that gameplay is fully paused
    (enemies do not move, player takes no damage, a prominent pause icon is shown)
    to eliminate player anxiety about dying while disconnected.
24. **Safe escape priority is fixed:** `Rebinding cancel` → `Conflict dialog cancel`
    → `DeviceLost recovery/back` → `Modal dialog back` → `Pause/Menu back` →
    `Gameplay pause`. Higher-priority handlers consume the fallback event so it
    does not also trigger lower-priority gameplay actions.
25. **Godot Control focus is routed through an owner-aware UI input router.** UI
    screens do not rely on undifferentiated global `ui_accept` from all devices.
    The router maps player/device events to the current screen owner and restores
    focus to the originating row/button after capture, conflict, reset confirm, or
    DeviceLost recovery.
26. **Mouse and gamepad focus paths must both work, with modal-stack restoration.** Mouse hover/click must not
    erase the visible gamepad/keyboard focus ring; closing a popup restores focus;
    disabled controls are skipped; slider adjustment has defined keyboard/gamepad
    step sizes. The UI router owns safe-escape consumption and stops lower-priority
    propagation after the highest-priority modal consumes an event. Nested modal
    stacks restore focus one layer at a time: capture → conflict → reset confirm →
    originating row/button, unless a documented safe target replaces a destroyed
    control.
27. **DeviceLost recovery freezes danger through Pause/Menu ownership.** Input detects
    loss, emits `pause_requested`, suppresses gameplay frames, and reports semantic
    events. Pause / Menu / Level Flow owns the authoritative simulation pause/freeze,
    overlay scene, and resume handshake. DeviceLost overlays are associated with the
    missing slot but accept navigation from trusted sources in the authority table;
    the router treats those trusted sources as temporary UI owners for that overlay.
28. **Prompt glyphs are player/action scoped and localization-safe.** HUD and menus
    query prompt labels from the Input/UI prompt service using player slot + action.
    Unknown glyphs fall back to localized text (`Button 0`, `Key D`, `Left Trigger`)
    rather than blank icons. The prompt service returns `{glyph_id?, localization_key,
    args, fallback_localization_key}`; UI code must not hardcode visible prompt,
    reason, device, or action strings.

### 5. Remapping, fallbacks, and conflict policy

28. **Remapping is transactional.** No live binding changes are committed until the
    validation result is accepted. Cancel/timeout restores the prior binding state.
29. **Capture flow is:** select action/slot → enter arming state → wait for the
    activating button/key to be released → capture first valid new input → validate
    type/reserved/conflict/slot limit/required-action rules → show conflict or
    commit preview → commit or rollback.
30. **Capture filters invalid noise.** Capture ignores key echo/repeat, release
    events, mouse motion, axis values below capture threshold, transient axis values
    shorter than the configured dwell duration, and events from disconnected or
    non-target devices.
31. **Capture can timeout.** Timeout preserves the prior binding and returns focus
    to the source row with a readable message.
32. **Each action holds up to two user binding slots per device class** unless a
    later accessibility profile explicitly permits a different cap. Locked fallback
    entries do not consume user slots.
33. **Locked fallbacks are effective bindings, not removable user slots.**
    Critical navigation actions have non-removable Config-defined fallback entries
    to prevent players from accidentally locking themselves out of menus.
    **Mandatory locked fallbacks for MVP:** `pause`, `ui_cancel`, `ui_accept`, and
    `ui_nav` (all four directions). These are visible in UI as locked, cannot be
    cleared/swapped, and consume the event in contexts where their safe-escape
    priority applies. Users may add additional bindings for these actions, but
    the engine-safe fallback binding is always present underneath.
34. **Fallback conflicts are policy-driven.** By default, users cannot bind a
    locked fallback token to another action in the same context group. Accessibility
    override may allow duplicates only after explicit warning and only when context
    priority prevents double-fire.
35. **Required actions cannot lose their last effective binding.** Required status
    is defined in the action table. Unlock-gated actions may be hidden or optional
    until unlocked, but once active they must have a valid binding or fallback.
36. **Conflict resolution options have fixed semantics.**

    | Option | Enabled when | Result |
    |---|---|---|
    | Replace | Target binding may use the token and conflicting binding is removable | Target action takes the token; conflicting action loses only that exact binding slot. |
    | Swap | Both target and conflicting binding slots are user-editable | The two exact binding slots exchange tokens. Locked fallbacks cannot swap. |
    | Clear | Conflicting action remains effectively bound after clearing that exact slot | Conflicting slot clears; target action takes the token. Disabled if required action would lose its last effective binding. |
    | Cancel | Always | No binding changes; focus returns to originating row. |

    accessibility mode may allow confirmed duplicates where context priority or
    action grouping prevents player traps.
37. **Reset scopes are explicit.** Row reset restores one action/device class;
    device reset restores all actions for one device class; global reset restores
    all input bindings and input preferences to Config defaults after confirmation.

38. **Remapping provides reversible experimentation.** Every committed remap transaction
    records one undo step for the current session. The remap screen exposes an undo
    action, a row reset, device reset, and global reset as distinct operations.
    Conflict dialogs show a full before/after preview for the target action, the
    conflicting action, primary/alternate slots, locked fallback entries, and the
    resulting effective bindings.
39. **Remapping screens include a non-gameplay test area.** After a binding or
    preference change, the screen can show live logical-action feedback for the
    edited action/device class without entering gameplay. The test area is UI-owned,
    does not emit gameplay actions, and uses the same InputReader transform path so
    players can verify deadzones, curves, toggle charge, and button capture safely.

### 6. Preferences, accessibility baseline, and persistence shape

40. **Effective defaults come from Config key `controls`.** Designer defaults and
    safe ranges live in a Config Resource tentatively named `ControlsConfig` under
    catalog key `&"controls"`. Input owns the `ControlsConfig` schema in this GDD;
    Config / Data-Driven (#26) owns the catalog, loading lifecycle, validation
    modes, modifier engine, and `layer_changed` signal. `ControlsConfig` must be a
    concrete `BaseConfig` / Godot `Resource` subclass with `validate()` and
    `static engine_safe_default()` per Config #26. It owns default binding sets,
    locked fallbacks, default input preferences, preference hard ranges, capture
    policy, join policy, prompt-label token policy, and emergency engine-safe
    fallback values. User overrides are applied through the Config/UserPreferences
    modifier path defined by Config / Data-Driven (#26). Input reads the effective
    result; it does not own an independent preference pipeline.
41. **Per-player session profiles are the MVP ownership model.** Each active player
    slot receives its own mutable session `InputBindingProfile`. Joining creates or
    copies a session profile for that slot; editing a slot modifies only that slot's
    session profile. Persistent profile selection and cross-session storage are
    owned by Save #22 and future UX specs. Two active slots never share one mutable
    profile instance during gameplay.
42. **Engine-safe fallbacks are emergency-only.** If Config is unavailable during
    early boot or test harness setup, Input may use minimal engine-safe defaults to
    keep menus reachable, but production gameplay values must come from Config.
43. **MVP accessibility baseline includes:**
    - keyboard-only / mouse-less control path through digital aim or lock/last-facing
      aim fallback;
    - gamepad-only control path through stick aim and UI navigation;
    - toggle charge mode (`press to start`, `press/release action to fire/cancel`)
      in addition to hold-to-charge;
    - input buffering hook/timestamp for Duang and dash, with final timing window
      owned by consuming systems;
    - separate `move_deadzone` and `aim_deadzone`, plus response curves;
    - non-color-only and non-audio-only feedback for conflicts, rejects, DeviceLost,
      capture state, and connect/disconnect;
    - visible focus ring and text labels beside glyphs;
    - locked fallback bindings visible and labelled in remapping UI;
    - no mandatory rapid repeated presses or simultaneous multi-button inputs for
      required/core actions;
    - an emergency reset/escape gesture that restores engine-safe defaults and menu
      reachability even after broken remaps.
44. **The emergency reset/escape gesture is raw, non-remappable, and always
    available.** It sits above normal remapping, context gates, and safe-escape
    priority because it exists to recover from broken bindings or lost menu
    reachability.

    **Revised after accessibility review — WCAG 2.5.1 compliant:** The gesture uses
    single-button hold rather than simultaneous multi-button hold, avoiding motor
    control barriers. Emergency reset has the highest priority ONLY after its
    threshold is reached. Until then, the button is tracked as a potential hold;
    if released before the emergency threshold, it falls through to the current
    context's normal meaning (`pause`/`cancel` in gameplay/menu, `join_player` in
    join contexts). **Brief releases (< 500 ms) do NOT reset progress** — this
    accommodates players with tremors or motor impairments who may briefly relax
    their hold; progress only resets if the button is released for longer than 500
    ms. MVP defaults are:
    - keyboard/mouse source: hold `Esc` for `emergency_reset_hold_ms_kb`
      (default 3000 ms; player-adjustable 1000–5000 ms);
    - gamepad source: hold `Menu/Start` for `emergency_reset_hold_ms_gamepad`
      (default 3000 ms; player-adjustable 1000–10000 ms).

    **Gesture priority:** emergency reset threshold completion → DeviceLost
    recovery/back → Rebinding cancel → Conflict dialog cancel → join hold completion
    in join contexts → pause/menu press on release. A single physical `Esc` or
    `Menu/Start` press cannot fire both emergency reset and pause/join; the highest
    completed gesture consumes the event.

    **Discovery and feedback (UX requirement):**
    - Emergency reset works in **ALL contexts** including `Gameplay`, `Menu`,
      `Rebinding` (capture mode), `DeviceLost`, and `AwaitingJoin` — it is never
      intercepted by capture logic or context gating.
    - A visible progress bar MUST appear after 500 ms of holding, showing how much
      longer until reset triggers.
    - Progress updates (events) are emitted every 200ms during the hold for
      UI/audio feedback.
    - Even if UI rendering is broken, audio feedback (rising tone or tick) remains
      available.
    - The gesture is documented in: Controls settings screen (footer hint), Pause
      menu (bottom), and first-launch onboarding. It is never exposed as a
      remappable binding and never consumes a user binding slot.

    On completion, Input restores **session-only engine-safe controls** for the
    affected player/profile and guarantees menu reachability for `ui_nav`,
    `ui_accept`, `ui_cancel`, and `pause`. Persistent profile repair or disk writes
    remain Save #22 / UI-owned; Input only restores the current session state.

    The gesture works in `Gameplay`, `Menu`, `Rebinding`, `DeviceLost`, and
    `AwaitingJoin`. It is never exposed as a remappable binding and never consumes
    a user binding slot. On completion, Input restores **session-only engine-safe
    controls** for the affected player/profile and guarantees menu reachability for
    `ui_nav`, `ui_accept`, `ui_cancel`, and `pause`. Persistent profile repair or
    disk writes remain Save #22 / UI-owned; Input only restores the current
    session state.
44b. **MVP visual accessibility baseline (added after review).** Input/Config
    provides the following player preferences, applied through the standard
    UserPreferences modifier layer:

    | Preference | Default | Range | Target Config Key |
    |---|---|---|---|
    | `ui_text_scale` | 1.0 | 0.8 – 1.5 | `&"ui"` |
    | `color_blind_mode` | `normal` | `normal` / `protanopia` / `deuteranopia` / `tritanopia` | `&"ui"` |
    | `high_contrast_mode` | `false` | bool | `&"ui"` |
    | `haptic_feedback_enabled` | `true` | bool | `&"audio"` |

    These are NOT Input-runtime affecting preferences (they do not change button
    behavior), but they are stored and signaled through the same Config /
    UserPreferences pipeline that Input owns the binding-profile for. Input guarantees
    the settings menu itself is operable at all text scales and color modes.

45. **MVP advanced accessibility mode is supported.** When enabled, it may allow
    confirmed duplicate bindings where context priority prevents double-fire, set
    `rebind_capture_timeout_ms=0` for no timeout, widen hold-duration ranges such as
    `join_hold_ms`, and relax binding-slot caps for adaptive controllers. The UI may
    place these controls in an Advanced Accessibility subsection, but the runtime
    profile and validation path must exist for MVP.
45. **Keyboard-only and gamepad-only paths are blocking MVP gates.** Manual walkthrough
    evidence may supplement these gates, but unit/integration tests must prove the
    logical action path for keyboard-only/mouse-less and gamepad-only fixtures.
46. **Per-player session profiles are an explicit MVP UX limitation.** Cross-session
    persistence, cloud sync, and named persistent profile selection wait for Save /
    Persistence (#22). MVP playtests must use default/preset setup or session-only
    rebinding and must not promise that remaps survive relaunch.
47. **Serializable profile shape is owned here; file I/O is owned by Save #22.**
    `InputBindingProfile`, `BindingSet`, `ActionBinding`, and `InputPreferences`
    are serializable Godot `Resource` contracts so they can be validated,
    duplicated, tested, and later saved by Save #22 without inventing a parallel
    JSON-only schema. MVP schema version is `1`. Old or unknown versions are
    sanitized deterministically: supported additive fields receive defaults,
    unknown future versions fall back to session defaults with one structured
    warning, and unknown fields are dropped rather than preserved silently.

    User preference overrides target `ControlsConfig` fields through the
    Config/UserPreferences modifier layer. MVP mapping is:

    | Preference | Config field path | Modifier kind | Scope |
    |---|---|---|---|
    | `move_deadzone` | `controls.move_deadzone` | `Set` | per-controller |
    | `aim_deadzone` | `controls.aim_deadzone` | `Set` | per-controller |
    | `move_response_curve` | `controls.move_response_curve` | `Set` | per-controller |
    | `move_sensitivity` | `controls.move_sensitivity` | `Set` | per-controller |
    | `aim_mouse_sensitivity` | `controls.aim_mouse_sensitivity` | `Set` | per-controller |
    | `menu_cursor_sensitivity` | `controls.menu_cursor_sensitivity` | `Set` | per-controller |
    | movement / aim invert flags | matching `controls.*invert*` fields | `Set` | per-controller |
    | `toggle_charge` | `controls.toggle_charge` | `Set` | per-controller |
    | `timing_assist_enabled` | `controls.timing_assist_enabled` | `Set` | per-controller |
| `input_buffer_ms` | `controls.input_buffer_ms` | `Set` | per-controller |
    | `ui_repeat_delay_ms` | `controls.ui_repeat_delay_ms` | `Set` | per-controller |

    When any of these preferences changes, the owning UserPreferences layer emits
    `layer_changed(&"user_preference", [&"controls"])`; Input refreshes its cached
    effective controls only on the next input tick boundary.

    | Object | Key fields |
    |---|---|
    | `InputBindingProfile` | `version`, `profile_id`, `player_slot_hint`, `binding_sets`, `preference_overrides`, `created_with_schema_version` |
    | `BindingSet` | `device_class`, `action_bindings`, `locked_fallbacks_version` |
    | `ActionBinding` | `logical_action`, `component` (optional), `primary`, `alternate`, `accessibility_duplicates_allowed` |
    | `InputPreferences` | `move_deadzone`, `aim_deadzone`, `move_response_curve`, `move_sensitivity`, `aim_mouse_sensitivity`, `move_invert_x`, `move_invert_y`, `aim_stick_invert_x`, `aim_stick_invert_y`, `toggle_charge`, `timing_assist_enabled`, `input_buffer_ms`, `ui_repeat_delay_ms` |

44. **Corrupt or old profiles are sanitized deterministically.** Unknown actions are
    ignored, missing required actions are filled from Config defaults, invalid
    tokens are dropped with a diagnostic, duplicate conflicts follow the current
    conflict policy, and fully malformed payloads fall back to defaults. Each case
    emits one structured warning through the injected logger.
45. **Save/Persistence #22 owns disk path, encryption, cloud sync, and cross-session
    read/write.** Until #22 exists, Input commits to an injected in-memory/session
    preferences provider and exposes the same schema for future integration.

### 7. DeviceLost and recovery

47. **Owned gamepad disconnect during Gameplay enters `DeviceLost`.** Input emits a
    typed `input_device_lost_opened` semantic event and `pause_requested`, suppresses
    gameplay actions, and latches canceled releases for held buttons. Input does not
    mutate run-state data and does not instantiate UI scenes; Pause/Menu/Level Flow
    owns opening and focusing the recovery overlay.
48. **DeviceLost recovery options are explicit:** reconnect matched device,
    confirm reassignment to a replacement device, drop missing P2 to single-player
    when allowed, or exit to menu through safe fallback. A still-connected player
    may operate recovery controls. Recovery acceptance is a testable seam: UI calls
    Input-owned recovery methods such as `device_recovery_accept(player_slot,
    device_id)` for matched reconnects and
    `device_recovery_confirm_reassignment(player_slot, new_device_id)` for explicit
    replacements. Tests inject these calls directly instead of driving real UI.
    Ownership changes and gameplay-frame resumption occur only after the relevant
    recovery method completes.
49. **Focus and audio/visual feedback are part of recovery.** The overlay names the
    affected player slot, prior device label if known, available actions, and who
    can operate them. It emits semantic audio/UI events but Audio #23 owns assets.
50. **Focus loss cancels held gameplay actions.** Window focus loss produces
    `released_canceled=true`, clears held state, and emits no normal release edge.
    Focus regain starts from neutral until fresh input arrives.

### 8. Audio and visual event boundary

50. **Input/UI emits semantic events; Audio #23 maps them to sound assets and mix.**
    MVP event names:
    `input_device_connected`, `input_device_disconnected`,
    `input_device_hotplug_scan_completed`,
    `input_device_claimed`, `input_device_reassigned`,
    `input_device_recovery_candidate_found`,
    `input_device_lost_opened`, `input_device_recovered`,
    `input_device_recovery_cancelled`,
    `input_charge_virtual_hold_started`, `input_charge_virtual_hold_armed`,
    `input_charge_virtual_hold_fired`, `input_charge_virtual_hold_cancelled`,
    `input_emergency_reset_progress`, `input_emergency_reset_completed`,
    `input_rebind_capture_started`, `input_rebind_confirmed`,
    `input_rebind_rejected`, `input_rebind_conflict_opened`,
    `input_rebind_timeout`, `input_rebind_reset_confirmed`,
    `input_rebind_cancelled`, `ui_nav_moved`, `ui_nav_blocked`,
    `ui_confirmed`, `ui_cancelled`.
51. **Event payload includes** `player_slot`, `device_class`, `device_label` when
    safe, `context`, `action`, optional `reason_code`, optional `severity`, and
    optional `is_reconnect`. Reason codes are enums, not free strings; each event
    family defines its accepted codes in the Input Architecture ADR or Audio/UI
    integration spec before implementation. `device_label` is OS/device metadata for
    diagnostics or safe display only; it is never a localization key, and prompt
    glyphs use token policy + localization keys instead. Frequent UI events such as
    `ui_nav_moved` and `ui_nav_blocked` are rate-limited by `ui_repeat_delay_ms` so
    held navigation cannot audio-spam.
52. **Events are semantic, not direct audio or haptics calls.** UI code does not
    play ad-hoc sounds; it emits or forwards events. Audio #23 decides cue,
    priority, ducking, haptics/rumble, and accessibility mix. Input never calls
    audio playback or joypad vibration APIs directly.
53. **Visual feedback is redundant.** Conflicts, rejections, DeviceLost, capture
    state, and connection state use text + icon/shape/state, not color or audio
    alone.

## Formulas

Input owns structural transforms from raw source values to clean primitives. It
does not own movement speed, charge tiers, damage, Duang timing windows, aim assist
strength, or turret rotation.

### F-1 — Radial Deadzone + Rescale

`effective_deadzone = clamp(move_deadzone, 0.0, 0.50)`

This clamp is the FIRST step of F-1 and must execute before any division or scale
calculation. Implementations must not inline the unclamped `move_deadzone` into the
denominator.

`raw_mag = length(raw_move_vector)`

If `raw_mag <= 0.0001`, return `(0,0)` before normalization (epsilon guard against
floating-point precision issues with near-zero vectors).

`raw_dir = raw_move_vector / raw_mag`

`radial_deadzone_rescale = raw_dir * clamp((raw_mag - effective_deadzone) / max(1 - effective_deadzone, 0.0001), 0, 1)`

Digital diagonal input is normalized before this formula so `(right + up)` has
magnitude 1.0, not 1.4142.

| Variable | Type | Range | Description |
|---|---|---|---|
| `raw_move_vector` | Vector2 | magnitude 0.0–1.0 after digital normalization | Raw source vector before deadzone. |
| `raw_mag` | float | 0.0–1.0 | Magnitude before deadzone. |
| `move_deadzone` | float | default 0.18; safe 0.10–0.30; hard 0.0–0.50 after clamp | Player move deadzone. |
| `radial_deadzone_rescale` | Vector2 | magnitude 0.0–1.0 | Output move vector before curve. |

**Example:** `raw=(0.40,0.30)`, `deadzone=0.18` → `raw_mag=0.50`,
`raw_dir=(0.80,0.60)`, scale `0.3902` → output `(0.3122,0.2341)`.

### F-2 — Sensitivity Curve + Saturated Output

`effective_curve = clamp(move_response_curve, 0.50, 3.00)`

`effective_sensitivity = clamp(move_sensitivity, 0.50, 1.50)`

**NaN and finite-value guards (revised after review):**

```
safe_rescaled_mag = max(0.0, abs(rescaled_mag))
if safe_rescaled_mag <= 0.0001:
    curved_mag = 0.0
else:
    curved_mag = pow(safe_rescaled_mag, effective_curve)

if not curved_mag.is_finite():
    curved_mag = 0.0
    logger.warn("F-2 produced non-finite value, clamped to 0")
```

`sensitivity_curve_move_vector = rescaled_dir * clamp(curved_mag * effective_sensitivity, 0, 1)`

where `rescaled_dir = rescaled_move_vector / rescaled_mag` (or `(0,0)` if zero,
with epsilon guard consistent with F-1).

| Variable | Type | Range | Description |
|---|---|---|---|
| `rescaled_move_vector` | Vector2 | magnitude 0.0–1.0 | Output of F-1. |
| `move_response_curve` | float | default 1.20; safe 1.00–1.60; hard 0.50–3.00 | Input response curve. |
| `move_sensitivity` | float | default 1.00; safe 0.75–1.25; hard 0.50–1.50 | Reaches saturated intent sooner/later; never outputs >1.0. |
| `sensitivity_curve_move_vector` | Vector2 | magnitude 0.0–1.0 | Final movement intent. |

**Example:** `rescaled=(0.3122,0.2341)`, `curve=1.20`, `sens=1.10` →
`curved_mag≈0.3233`, output magnitude `0.3556` → output `(0.2845,0.2134)`.

### F-3 — Mouse Aim Direction

```
delta = mouse_world_pos - player_world_pos
aim_distance = length(delta)

if aim_distance <= aim_epsilon or not delta.is_finite():
    mouse_aim_direction = last_valid_or_default_aim_dir
else:
    mouse_aim_direction = normalize(delta)  # length > epsilon — safe to normalize
```

| Variable | Type | Range | Description |
|---|---|---|---|
| `mouse_world_pos` | Vector2 | finite world coords | Cursor projected into 2D world by injected aim context provider. |
| `player_world_pos` | Vector2 | finite world coords | Player tank origin supplied by consumer/aim context provider. |
| `aim_distance` | float | 0.0…bounded by finite world coords | Distance from player to cursor. |
| `aim_epsilon` | float | default 0.001; safe 0.0001–0.01 | Degenerate distance threshold. |
| `last_valid_or_default_aim_dir` | Vector2 | unit | Per-player last valid aim, or Config default `(1,0)` on first frame. |

**Finite-value protection (revised after review):** If aim context provider
returns NaN or infinite values (e.g. during camera initialization), F-3
gracefully falls back to last valid direction rather than propagating NaN.

**Example:** `mouse=(140,90)`, `player=(100,70)` → `(0.8944,0.4472)`. If the
cursor is on the tank on the first frame, output is configured default aim dir,
not NaN or unset state.

### F-4 — Charge Hold Duration and Release Latch

While held:

`held_seconds = min(max(0, current_time_seconds - hold_start_time_seconds), max_reported_hold_seconds)`

On normal release:

`released_held_seconds = held_seconds_from_previous_held_state`

On canceled release or not held:

`held_seconds = 0` and `released_held_seconds = 0`.

| Variable | Type | Range | Description |
|---|---|---|---|
| `current_time_seconds` | float | monotonic, finite | Injected monotonic input clock. |
| `hold_start_time_seconds` | float | monotonic, finite | Time the hold began. |
| `held_seconds` | float | 0.0…`max_reported_hold_seconds` | Current hold duration. |
| `released_held_seconds` | float | 0.0…`max_reported_hold_seconds` | Final duration on normal release only. |
| `max_reported_hold_seconds` | float | default 30.0; hard 300.0 | Defensive reporting cap; weapon thresholds remain #3-owned. |

**Example:** hold start `12.40`, current `14.15` → `held_seconds=1.75`; normal
release emits `just_released=true`, `released_held_seconds=1.75`; focus-loss emits
`released_canceled=true`, `released_held_seconds=0`.

### F-5 — Aim Stick Deadzone + Direction

`effective_aim_deadzone = clamp(aim_deadzone, 0.0, 0.70)`

`inverted_aim_vector = Vector2(raw_aim_vector.x * (-1 if aim_stick_invert_x else 1), raw_aim_vector.y * (-1 if aim_stick_invert_y else 1))`

`raw_aim_mag = length(inverted_aim_vector)`

If `raw_aim_mag <= effective_aim_deadzone`, then:

`has_aim = false`

`aim_direction = last_valid_or_default_aim_dir`

If `raw_aim_mag > effective_aim_deadzone`, then:

`has_aim = true`

`aim_direction = normalize(inverted_aim_vector)`

MVP intentionally does **not** expose `aim_response_curve`, because the public aim
payload is direction-only. Any future analog aim strength, cursor-speed curve, or
aim-assist strength belongs to a later weapon/UX/accessibility contract.

| Variable | Type | Range | Description |
|---|---|---|---|
| `raw_aim_vector` | Vector2 | magnitude 0.0–1.0 | Right stick or keyboard digital aim vector after source arbitration, before inversion. |
| `inverted_aim_vector` | Vector2 | magnitude 0.0–1.0 | Raw aim after stick/digital inversion flags; mouse positional aim is unaffected. |
| `raw_aim_mag` | float | 0.0–1.0 | Magnitude before aim deadzone. |
| `aim_deadzone` | float | default 0.20; safe 0.10–0.35; hard 0.0–0.70 | Independent aim deadzone. |
| `effective_aim_deadzone` | float | 0.0–0.70 | Clamped aim deadzone. |
| `has_aim` | bool | — | Whether this frame has active aim input. |
| `aim_direction` | Vector2 | unit | Direction used by consumers; fallback when inactive. |

**Example:** `raw_aim=(0.60,0.80)`, `aim_deadzone=0.20` → `raw_aim_mag=1.0`,
`has_aim=true`, `aim_direction=(0.60,0.80)`. If `raw_aim=(0.10,0.0)`,
`raw_aim_mag=0.10 ≤ 0.20`, so `has_aim=false` and direction remains last/default.

### F-6 — Timing Assist Buffer (Accessibility Feature)

**Revised after design review:** Renamed from "Input Buffer" to "Timing Assist" to
clarify its purpose as an optional accessibility feature, not default behavior.
This explicitly addresses the fantasy conflict: Timing Assist is opt-in, clearly
labeled, and disabled by default to preserve "tank obeys instantly" feel for
players who don't need it.

`buffer_valid = timing_assist_enabled and (current_time_seconds - pressed_at_seconds) <= (input_buffer_ms / 1000.0)`

where `pressed_at_seconds` is the monotonic timestamp latched on a timing-critical
press edge.

**Scope restriction (revised after review):** Timing Assist applies ONLY to
`armor_counter` (Duang) and `dash_ram` actions. It does NOT apply to
`fire_primary` or `charge_weapon`. Basic shooting remains strictly
instant-response with zero forgiveness — preserving the core "tank obeys
instantly" fantasy.

| Variable | Type | Range | Description |
|---|---|---|---|
| `timing_assist_enabled` | bool | default false | Player-controlled accessibility toggle. Disabled by default. |
| `current_time_seconds` | float | monotonic, finite | Injected monotonic input clock at consumer query time. |
| `pressed_at_seconds` | float | monotonic, finite | Timestamp of the original press edge. |
| `input_buffer_ms` | int | default 80; safe 0–150; hard 0–250 | Player/accessibility preference for timing forgiveness. |
| `buffer_valid_until_seconds` | float | `pressed_at_seconds`…`pressed_at_seconds + 0.25` | Expiry timestamp carried in `ButtonState`. |
| `buffer_valid` | bool | — | Whether the edge remains eligible for consumer timing windows. Only true if Timing Assist is enabled. |

**Consumer-side consumption tracking (revised after review):** Buffer consumption
state is tracked by each CONSUMER system, not in `ButtonState`. This eliminates
race conditions when multiple systems check the same buffer in the same tick.
`ArmorCounter` and `DashRam` each maintain their own small list of consumed
timestamps.

**Example:** `pressed_at=20.125`, `input_buffer_ms=80` → valid until `20.205`.
A Duang window opening at `20.175` may consume the buffered edge; at `20.216`
it may not. If Timing Assist is disabled, both cases return `buffer_valid=false`
and only exact-tick presses trigger Duang.

## Edge Cases

**Device & ownership**

- **No gamepad at launch**: keyboard/mouse can own P1; co-op setup displays that a
  second gamepad is needed for standard two-player play. Keyboard-split two-player
  is not an MVP feature.
- **Unowned device noise**: stick drift, trigger rest values, mouse movement, key
  repeat, and UI navigation never claim a slot. Only valid `join_player` claims.
- **Two join gestures same frame**: lower runtime device id wins the tie for that
  frame only; reconnect identity never relies on that id alone.
- **Third device in full co-op**: no slot is stolen; UI may show slots full or allow
  reassignment in setup.
- **Owned gamepad disconnects**: enter `DeviceLost`; held actions become canceled
  releases; gameplay frames for affected context are suppressed.
- **Ambiguous reconnect**: if metadata cannot prove the same device, the overlay
  asks for confirmation before reassigning.

**Single-player mixed input**

- **Gamepad move + mouse aim same frame**: both are valid. `move` source is gamepad;
  `aim` source is mouse; prompts may show per-action glyphs.
- **Same-action source arbitration**: if two valid sources drive the same logical
  action in one tick, Input applies `last_meaningful_source_wins` with noise
  filtering. For `aim`, keyboard digital aim wins over mouse when active, mouse
  positional aim wins over right stick when the mouse moved/clicked meaningfully in
  the prompt dwell window, and right stick wins when above `aim_deadzone` and mouse
  has no meaningful update. Duplicate button edges from two devices collapse to one
  logical edge per action per tick.
- **Prompt source hysteresis**: prompt glyph source does not change from drift,
  below-threshold axes, passive mouse movement below aim epsilon, or repeated held
  input. A new meaningful source must remain the active source for
  `prompt_source_dwell_ms` before display switches, unless the current source is
  disconnected.
- **Mouse aim degenerate**: if cursor is on the tank, use last valid/default aim.
- **Gamepad aim centered**: `has_aim=false`; consumers may keep prior turret aim or
  use their own idle behavior, but Input reports no active stick aim.

**Remapping**

- **Starting capture with the confirm key still held**: capture waits until that
  input is released before listening.
- **Axis noise during capture**: ignored unless it exceeds capture threshold for
  the dwell duration.
- **Reserved cancel during capture**: cancels capture, consumes the event, restores
  prior binding, and returns focus.
- **Duplicate binding**: standard mode shows conflict; accessibility override may
  allow duplicates only when context priority prevents double-fire.
- **Clear would unbind required action**: Clear is disabled or rejected with reason
  `REQUIRED_ACTION_UNBOUND`; prior bindings remain.
- **Primary and alternate become identical**: duplicate collapses to one effective
  binding; alternate is cleared unless accessibility duplicate mode explicitly
  keeps both for device compatibility.
- **Invalid token**: rejected with reason code and prior binding remains.

**Preferences & schema**

- **Bad `move_deadzone ≥ 1.0`**: clamped to 0.50 and logs `INPUT_PREF_CLAMPED` once
  through the diagnostics sink.
- **Bad response curve or sensitivity**: clamped to hard range before formulas run;
  no NaN/inf output reaches consumers.
- **Malformed profile payload**: fall back to Config defaults and log one structured
  warning; no file I/O occurs in unit tests.
- **Unknown action in old profile**: ignore that entry; keep valid known entries;
  fill missing required actions from defaults.
- **Save unavailable**: session provider is used; UI labels settings as session-only
  if cross-session persistence is not available.

**Timing & focus**

- **Focus loss mid-charge**: emits canceled release, not normal release; no charge
  shot fires because of alt-tab or OS focus changes.
- **Same-frame actions**: button edges are independent; `armor_counter` does not
  suppress `fire_primary` unless a consumer decides so.
- **Menu opens on the same frame as gameplay input**: context is tick-latched; if the
  tick began in Gameplay, gameplay input in that tick is emitted, and the context
  switch applies at the start of the next tick.
- **Emergency reset hold vs pause/join**: `Menu/Start` is tracked as a potential
  emergency hold; if the threshold completes, emergency reset consumes the event. If
  released before threshold, it falls through to the current context's pause/join
  meaning according to the gesture priority table.

**Feedback**

- **Audio muted**: visual/text feedback still communicates errors and recovery.
- **Glyph missing**: display text fallback, never blank.
- **Conflict color not visible**: conflict also uses icon/shape/text and focusable
  explanation.

## Dependencies

Input / Remapping is a **Foundation** system. Its only hard upstream dependency for
production-quality behavior is Config / Data-Driven (#26); it also defines forward
contracts for systems not yet authored.

| System | Relation | Hard/Soft | Interface |
|---|---|---|---|
| **Config / Data-Driven (#26)** | upstream | **Hard for production** | Provides default bindings, locked fallbacks, preference defaults/ranges, and effective UserPreferences modifier output. |
| **Save / Persistence (#22)** | upstream integration | Soft until Alpha | Owns disk/cloud read-write for `InputBindingProfile`; Input owns schema and can use injected session provider before Save exists. |
| **Tank Movement (#1)** | downstream | Hard for #1 | Consumes `move` and `dash_ram` from `PlayerInputFrame`; movement owns speed/acceleration. |
| **Primary Weapon (#2)** | downstream | Hard for #2 | Consumes `fire_primary`, `aim_direction`, `has_aim`. |
| **Charged Weapon (#3)** | downstream | Hard for #3 | Consumes `charge_weapon` `held_seconds` / `released_held_seconds`; owns thresholds/tiers. |
| **Armor Counter / Duang (#4)** | downstream | Hard for #4 | Consumes `armor_counter` edge timestamp/buffer; owns timing window and success. |
| **Local Co-op (#7)** | bidirectional | Hard for #7 | Co-op uses device ownership/join/recovery service; Input owns device-slot assignment mechanics. |
| **HUD (#18)** | downstream | Soft for #18 | Reads prompt labels/glyphs per player/action/source. |
| **Pause / Menu / Level Flow (#20)** | downstream/integration | Hard for #20 | Uses owner-aware UI input router, pause actions, safe escape priority, remap screens. |
| **Audio Feedback (#23)** | downstream | Soft for #23 | Subscribes to semantic input/UI events and maps to assets/mix. |
| **UX specs** | downstream design | Required before UI implementation | Controls/Remapping, Co-op setup, DeviceLost, Input settings detailed flows. |

**Bidirectional consistency note:** Future consumer GDDs must list Input as an
upstream dependency and name the logical actions they consume. Camera does not
depend directly on Input; mouse aim receives viewport/world transforms through an
injected aim context provider owned by gameplay/camera integration.

## Tuning Knobs

All knobs are Config-defined, may be overridden through UserPreferences where
marked player preference, and are read by Input as effective values.

| Knob | Owner | Default | Safe Range | Hard Range | Affects |
|---|---|---|---|---|---|
| `move_deadzone` | Player pref | 0.18 | 0.10–0.30 | 0.0–0.50 | F-1 move drift/filtering |
| `aim_deadzone` | Player pref | 0.20 | 0.10–0.35 | 0.0–0.70 | F-5 right-stick aim drift/filtering |
| `move_response_curve` | Player pref | 1.20 | 1.00–1.60 | 0.50–3.00 | F-2 low-end move response |
| `move_sensitivity` | Player pref | 1.00 | 0.75–1.25 | 0.50–1.50 | F-2 intent saturation; output remains ≤1.0 |
| `aim_mouse_sensitivity` | Player pref | 1.00 | 0.50–2.00 | 0.25–4.00 | Cursor/menu pointer speed; not positional aim direction |
| `menu_cursor_sensitivity` | Player pref/accessibility | 1.00 | 0.50–2.00 | 0.25–4.00 | Menu cursor / virtual pointer speed; separate from gameplay aim. |
| `accessibility_profile` | Player pref/accessibility | `standard` | `standard`/`motor`/`visual` | enum | Enables widened timing/binding policies for supported accessibility profiles. |
| `move_invert_x` | Player pref | false | bool | bool | Movement X sign inversion. |
| `move_invert_y` | Player pref | false | bool | bool | Movement Y sign inversion. |
| `aim_stick_invert_x` | Player pref | false | bool | bool | Stick/digital aim X sign inversion; mouse positional aim unaffected. |
| `aim_stick_invert_y` | Player pref | false | bool | bool | Stick/digital aim Y sign inversion; mouse positional aim unaffected. |
| `toggle_charge` | Player pref/accessibility | false | bool | bool | Alternative charge control mode |
| `timing_assist_enabled` | Player pref/accessibility | false | bool | bool | Enables F-6 Timing Assist for `armor_counter` and `dash_ram` only; disabled by default to preserve instant response. |
| `input_buffer_ms` | Player pref/accessibility | 80 ms | 0–150 ms | 0–250 ms | Timing Assist forgiveness window when `timing_assist_enabled=true`; no effect when disabled. |
| `ui_repeat_delay_ms` | Player pref/accessibility | 350 ms | 250–500 ms | 150–800 ms | Held UI nav repeat comfort |
| `axis_capture_threshold` | Designer | 0.60 | 0.50–0.75 | 0.30–0.90 | Remap capture analog threshold |
| `axis_capture_dwell_ms` | Designer | 120 ms | 80–180 ms | 0–300 ms | Noise filtering during capture |
| `join_hold_ms` | Designer/accessibility | 350 ms | 250–600 ms; 0 = press-only in setup/accessibility mode | 0–3000 ms | Explicit join gesture duration where hold-to-join is required. |
| `max_reported_hold_seconds` | Designer | 30.0 | 10–60 | 1–300 | Defensive cap for hold-duration reporting |
| `binding_slots_per_device` | Designer | 2 | 1–2 | 1–4 | User binding slot count |
| `prompt_source_dwell_ms` | Designer | 350 ms | 250–750 ms | 0–1500 ms | Minimum display dwell before prompt glyph source changes. |
| `rebind_capture_timeout_ms` | Designer/accessibility | 10000 ms | 5000–15000 ms; 0 = no timeout in accessibility mode | 0–30000 ms | Rebind capture timeout; 0 disables timeout for accessibility profile. |

**Interacting knobs:** `move_deadzone`, `move_response_curve`, and
`move_sensitivity` interact; the settings UI must preview their combined output.
`move_sensitivity` never raises movement intent above magnitude 1.0, so Tank
Movement remains the only owner of movement speed. `aim_deadzone` is independent
from `move_deadzone` because worn sticks can drift differently.


**Runtime performance budgets (revised after review):** Input is a hot-path
foundation system. MVP targets **≤ 0.50 ms average, ≤ 0.75 ms p95** per fixed
input tick for two active players on the CI reference fixture (revised from
0.35ms to align with realistic GDScript performance characteristics in release
builds; worst-case spikes during hot-plug or config changes must not exceed
1.0 ms). Storage strategy:

- **Pooled frame objects:** `PlayerInputFrame` and `ButtonState` objects are
  reused from an object pool rather than allocated per tick. This bounds
  allocations to warm-up only.
- **No "immutable" enforcement in GDScript (revised after review):** True
  language-enforced immutability is not practical in GDScript. Instead, the
  contract is: **Input publishes a frame and does not modify it after
  publication; consumers treat frames as READ-ONLY.** A `frame_version`
  counter on each frame allows consumers to detect accidental reuse or
  modification.
- **Allocation measurement (revised after review):** "Zero steady-state
  allocations" is a design goal, not a blocking automated-test requirement.
  Measurement uses Godot's built-in Profiler in manual smoke tests rather than
  automated CI checks — automated allocation tracking is unreliable in GDScript.
  The blocking requirement is **< 0.5 KB allocated per tick after warm-up, with
  no per-tick GC peaks.**
- **Bounded raw-event queues:** Default 16 events per player/source per tick
  before coalescing/drop-with-warning. Overflow is coalesced where possible and
  emits at most one structured warning per player/source per frame.
- **Config cache invalidation:** Input caches effective `&"controls"` config and
  refreshes only on relevant `layer_changed` events; HUD/prompt UI updates on
  prompt-source-change signals rather than polling every frame.

## Acceptance Criteria

> Tolerances: float formula ACs use ±0.0001 unless stated. Automated tests use
> injected event/device/clock/config/logger seams. Real hardware hot-plug and UI
> feel are covered by separate smoke/walkthrough evidence.

**Runtime contract and static gates**

- **AC-Contract-01** — GIVEN a best-effort CI static input-contract check exists with positive/negative fixtures, WHEN CI scans production GDScript files matching `src/**/*.gd`, excluding `src/core/input/**`, approved remap-capture UI, and allowlisted paths, THEN it catches obvious direct calls to banned Godot input singleton reads (`Input.is_*`, `Input.get_*`, `InputMap.*` outside allowlisted wrappers). This static check is **advisory, not a blocking gate** — GDScript static analysis cannot reliably detect indirect calls or aliased access, so it supplements rather than replaces runtime testing. Lines may include suppression marker `# input-contract-allow: [reason]` for approved exceptions. The primary contract enforcement comes from integration tests with injected `MockInputProxy` (see AC-Contract-01c). Godot `Input.parse_input_event()` may be used to drive integration tests in isolated scenes where the ADR approves it; unit tests MUST use `MockInputProxy` exclusively to avoid polluting global Input state.
- **AC-Contract-01c** — GIVEN a headless test scene with full `InputReader` integration and an injected `MockInputProxy` in place of direct production Input reads, WHEN 10 seconds of simulated gameplay runs (player movement, shooting, Duang, charging, pausing), THEN no non-allowlisted gameplay code reads the Godot `Input` singleton directly; all gameplay input reaches consumers exclusively through `InputReader`. The Input Architecture ADR defines whether integration fixtures drive events through `MockInputProxy`, `Input.parse_input_event()`, or both; unit tests MUST use `MockInputProxy` exclusively.
- **AC-Contract-01b** — GIVEN a positive-control fixture outside allowlisted paths calls `Input.is_action_pressed`, WHEN the static input-contract check runs, THEN it fails with the fixture path and symbol; and GIVEN a negative-control fixture using injected `InputReader`, THEN it passes.
- **AC-Contract-05** — GIVEN Input published a frame at tick N with `frame_version=V`, WHEN consumers read the frame and no code explicitly mutates it through approved test seams, THEN frame content remains identical for the entire duration between tick N publication and tick N+1 publication (no accidental post-publication mutation by Input internals).
- **AC-ButtonState-01** — GIVEN any button release frame (normal or canceled), WHEN `ButtonState` is read, THEN exactly one of `just_released` or `released_canceled` is `true` (they are mutually exclusive and never both false on a release edge).
- **AC-Contract-02** — GIVEN the public `InputReader` interface and
  `PlayerInputFrame` data type, WHEN a unit test constructs a fake reader that
  returns scripted frames for `move`, `aim`, `fire_primary`, `charge_weapon`,
  `armor_counter`, and `dash_ram`, THEN a minimal fake gameplay consumer reads
  those actions without calling Godot `Input`, real hardware, or `InputMap`, and a
  fixture scan over that consumer returns zero banned symbols.
- **AC-Contract-03** — GIVEN `charge_weapon` in the public reader API, WHEN API
  conformance tests inspect Input outputs, THEN Input exposes hold/release duration
  only and no charge tier, damage scalar, threshold state, or charged-shot readiness.
- **AC-Contract-04** — GIVEN `armor_counter` is pressed at injected monotonic time
  `t=20.125`, WHEN the frame containing `just_pressed=true` is read, THEN the
  frame exposes `pressed_at_seconds=20.125` and `buffer_valid_until_seconds` based
  on `input_buffer_ms` through the public reader contract.

**Formulas**

- **AC-F1-01** — GIVEN `deadzone=0.18`, `raw=(0.40,0.30)`, WHEN F-1 runs, THEN
  output ≈ `(0.3122,0.2341)`.
- **AC-F1-02** — GIVEN `raw_mag ≤ deadzone`, WHEN F-1 runs, THEN output is exactly
  `(0,0)`.
- **AC-F1-03** — GIVEN digital `right+up`, WHEN digital vector composition runs,
  THEN raw vector magnitude entering F-1 is 1.0, not 1.4142.
- **AC-F1-03b** — GIVEN digital `left+right`, WHEN digital vector composition runs,
  THEN x=0; and GIVEN `up+down`, THEN y=0.
- **AC-F1-04** — GIVEN bad config `move_deadzone=1.0`, WHEN F-1 runs, THEN
  effective deadzone is 0.50, no divide-by-zero/NaN occurs, and logger receives one
  `INPUT_PREF_CLAMPED` warning.
- **AC-F1-05** — GIVEN any `move_deadzone` outside the hard range, WHEN F-1 executes,
  THEN `effective_deadzone = clamp(move_deadzone, 0.0, 0.50)` is computed before the
  denominator `(1 - effective_deadzone)` is evaluated; test instrumentation proves
  the denominator is never computed from the unclamped raw value.
- **AC-F2-01** — GIVEN `rescaled=(0.3122,0.2341)`, `curve=1.20`, `sens=1.10`, WHEN
  F-2 runs, THEN output ≈ `(0.2845,0.2134)`.
- **AC-F2-02** — GIVEN `curve=1.0`, `sens=1.0`, WHEN F-2 runs on any rescaled
  vector, THEN output equals the input.
- **AC-F2-03** — GIVEN `rescaled_mag=1.0`, `curve=0.50`, `sens=1.50`, WHEN F-2
  runs, THEN output magnitude is exactly 1.0, not 1.5.
- **AC-F2-04** — GIVEN input values that would produce NaN or infinite results
  (negative values passed to fractional exponent, very small underflow values,
  or injected NaN aim context), WHEN F-1/F-2/F-3 run, THEN output is clamped to
  finite safe values (0 vector or last valid direction) and the degraded state
  is logged; no NaN propagates to gameplay code.
- **AC-F3-01** — GIVEN `mouse=(140,90)`, `player=(100,70)`, WHEN F-3 runs, THEN
  aim ≈ `(0.8944,0.4472)` and magnitude ≈ 1.0.
- **AC-F3-02** — GIVEN no previous valid aim and `aim_distance≤aim_epsilon`, WHEN
  F-3 runs, THEN output equals Config `default_aim_dir` and contains no NaN.
- **AC-F4-01** — GIVEN charge held from monotonic `t=12.40` to `t=14.15`, WHEN
  frame is read while held, THEN `held_seconds≈1.75`.
- **AC-F4-02** — GIVEN that hold then releases normally, WHEN release frame is
  read, THEN `just_released=true`, `released_held_seconds≈1.75`, and
  `released_canceled=false`.
- **AC-F4-03** — GIVEN that hold then focus is lost, WHEN focus-loss notification
  is injected, THEN `released_canceled=true`, `just_released=false`,
  `released_held_seconds=0`, and no normal release is emitted.
- **AC-F5-01** — GIVEN gamepad aim stick centered and prior valid aim direction
  `(1,0)`, WHEN F-5 runs, THEN `has_aim=false`, `aim_direction=(1,0)`, and no mouse
  aim source leaks into gamepad aim.
- **AC-F5-02** — GIVEN keyboard-only digital aim `aim_right`, WHEN F-5 runs, THEN
  `has_aim=true`, `aim_direction=(1,0)`, and no mouse input is required.
- **AC-F5-03** — GIVEN keyboard-only digital aim `aim_left+aim_right`, WHEN vector
  composition runs, THEN aim x=0; and GIVEN `aim_up+aim_down`, THEN aim y=0.
- **AC-F6-01** — GIVEN `timing_assist_enabled=true`, `input_buffer_ms=80`, and `armor_counter` pressed at
  `t=20.125`, WHEN a consumer query occurs at `t=20.175`, THEN F-6 reports the
  buffered edge valid; WHEN queried at `t=20.216`, THEN it is invalid.
- **AC-F6-01b** — GIVEN `timing_assist_enabled=false` (default state) and `armor_counter` pressed at `t=20.125`, WHEN a consumer query occurs at any time including within the potential buffer window `t=20.175`, THEN F-6 reports `buffer_valid=false`; only exact-tick presses can be consumed.
- **AC-F6-01c** — GIVEN `timing_assist_enabled=true`, WHEN `fire_primary` or `charge_weapon` release occurs slightly outside a consumer timing window, THEN no Timing Assist buffer is applied; those actions remain strict instant-response actions.
- **AC-F6-02** — GIVEN a buffered gameplay edge exists, WHEN context changes to
  `Menu` or `DeviceLost`, THEN the buffer is cleared and cannot be consumed.


**Performance and architecture gates**

- **AC-Perf-01** — GIVEN the MVP input fixture with two active player slots, 12 logical actions, and no binding/profile changes after warm-up, WHEN 600 fixed input ticks run in headless test mode (release build), THEN average Input processing time is ≤0.50 ms/tick, p95 is ≤0.75 ms/tick, worst-case tick time does not exceed 1.0 ms, and the report records max tick time.
- **AC-Perf-02** — GIVEN the same warmed fixture, WHEN 600 fixed input ticks run with unchanged bindings/preferences in an isolated headless test, THEN an ADR-approved allocation evidence mechanism reports < 0.5 KB allocated per tick after warm-up with no per-tick GC peaks. The default evidence path is an injected allocation probe owned by Test Infrastructure #27; if the ADR replaces it with Godot performance counters or a native profiler capture, the ADR must define fixture isolation rules, measurement fields, tolerance, warm-up duration, and failure report format. Zero steady-state allocation remains an engineering goal, not a blocking automated-test requirement.
- **AC-Perf-03** — GIVEN `ConfigCatalog.layer_changed` emits affected keys not containing `&"controls"`, WHEN Input receives the signal, THEN effective controls cache is not recomputed; WHEN affected keys include `&"controls"`, THEN Input refreshes once on the next tick boundary.
- **AC-Own-01** — GIVEN two unowned gamepads and an open co-op setup, WHEN each
  performs valid `join_player`, THEN they claim distinct slots and neither drives
  both.
- **AC-Own-02** — GIVEN an unowned gamepad with axis noise below join threshold,
  WHEN injected frames advance for at least `join_hold_ms + one fixed input tick`,
  THEN no slot is claimed and no `input_device_claimed` event is emitted.
- **AC-Own-03** — GIVEN two valid join gestures in the same injected frame, WHEN
  the slot is resolved, THEN lower runtime device id wins that frame and the other
  receives next-slot/full feedback.
- **AC-Own-04** — GIVEN P1 owns keyboard_mouse and P2 owns gamepad B, WHEN keyboard
  or mouse events occur, THEN only P1 receives them; P2 receives only gamepad B.
- **AC-Own-05** — GIVEN single-player with gamepad and mouse, WHEN gamepad move and
  mouse aim occur in the same frame, THEN P1 frame contains gamepad-sourced `move`
  and mouse-sourced `aim`.
- **AC-Own-06** — GIVEN the Input-owned device ownership API (`claim_slot`, `release_slot`, `swap_slots`, `reassign_slot`) assigns P1=gamepad A and P2=gamepad B, WHEN setup calls `swap_slots(P1, P2)`, THEN A drives P2 and B drives P1.

**Context, focus, and hot-plug**

- **AC-Context-01** — GIVEN context=`Menu`, WHEN gameplay physical inputs are
  injected, THEN emitted `PlayerInputFrame` suppresses gameplay actions while UI
  actions remain available to the UI router.
- **AC-Context-02** — GIVEN accessibility duplicate mode explicitly allows one physical button to map to both `ui_accept` and `fire_primary`, WHEN context=`Menu`, THEN only `ui_accept` emits; WHEN context=`Gameplay`, THEN only gameplay action emits.
- **AC-Context-03** — GIVEN context=`Gameplay` at tick start and `fire_primary` is pressed within that tick, WHEN a pause request arrives and is queued in the same tick, THEN the emitted frame for that tick includes `fire_primary` input (not suppressed); context changes to `Menu` only at the start of the NEXT tick, respecting the player's intent at the time of pressing.
- **AC-HP-01** — GIVEN co-op `Gameplay`, WHEN P2's owned gamepad disconnects, THEN
  Input enters `DeviceLost`, emits `pause_requested`, suppresses gameplay actions,
  sends canceled releases for held actions, and does not write to binding or
  preference stores.
- **AC-HP-02** — GIVEN `DeviceLost` for P2, WHEN a matching device reconnects and the test injects `device_recovery_accept(player_slot=2, device_id=matched_id)` through the Input recovery seam, THEN P2 ownership is restored and gameplay actions emit only after the recovery method completes and the resume handshake is accepted.
- **AC-HP-03** — GIVEN `DeviceLost` for P2, WHEN replacement device C connects and the test injects `device_recovery_confirm_reassignment(player_slot=2, new_device_id=C)`, THEN C is assigned to P2 only after explicit confirmation through that seam.
- **AC-HP-04** — GIVEN single-player gameplay, WHEN a new gamepad connects, THEN no
  P2 owner is assigned until explicit `join_player` in an appropriate context.
- **AC-HP-05** — GIVEN P2's gamepad was owned then disconnected (DeviceLost entered),
  WHEN late events from that device id arrive after disconnect (queued driver events,
  ghost input), THEN those events are silently dropped and no gameplay action emits
  for that slot until recovery is complete.
- **AC-Perf-04** — GIVEN a pooled `ButtonState` or `PlayerInputFrame` was used for one
  action/player at tick N (e.g., `fire_primary` with `just_pressed=true`), WHEN the
  same object is reused for a different action/player at a later tick after being
  returned to the pool, THEN no residual state from the prior use (pressed timestamps,
  held duration, edge flags) leaks into the new allocation.
- **AC-Perf-05** — GIVEN 100 rapid button presses injected in a single tick (exceeding
  the default 16-event per player/source bound), WHEN Input processes the tick, THEN
  excess events are coalesced where safe, exactly one `INPUT_QUEUE_OVERFLOW` structured
  warning is emitted, and no crash, infinite loop, or silent data corruption occurs.
- **AC-Pref-05** — GIVEN Config catalog returns an error or is unavailable during Input
  initialization, WHEN engine-safe fallbacks activate, THEN `ui_nav`, `ui_accept`,
  `ui_cancel`, and `pause` still function with hardcoded emergency bindings; no crash
  or unresponsive menu state occurs.
- **AC-Own-07** — GIVEN P1 and P2 both press `fire_primary` on their respective
  devices in the same injected frame, WHEN frames are published, THEN P1's frame
  contains the `fire_primary` edge and P2's frame also contains the `fire_primary`
  edge; neither player's input suppresses, corrupts, or duplicates the other's.
- **AC-F6-03** — GIVEN two consumer systems both check the same buffered
  `armor_counter` edge timestamp in the same tick, WHEN both perform their local
  consumption check, THEN each system independently determines validity based on
  its own consumed-timestamp list; neither system's check affects the other's result
  (no global consumption race).

**Remapping**

- **AC-RB-01a** — GIVEN keyboard default fixture, WHEN `fire_primary` primary is
  rebound to unused `Key.F`, THEN the transaction commits to the injected binding
  store and `Key.F` emits `fire_primary` in the same session.
- **AC-RB-01b** — GIVEN gamepad default fixture, WHEN `fire_primary` primary is
  rebound to unused `JoyButton.RIGHT_SHOULDER`, THEN it commits and emits.
- **AC-RB-02** — GIVEN required action `fire_primary` has one effective binding,
  WHEN clearing its last user binding would leave no effective binding, THEN commit
  fails with reason `REQUIRED_ACTION_UNBOUND` and prior binding remains.
- **AC-RB-03a** — GIVEN `fire_primary=Key.J` and `charge_weapon=Key.K`, WHEN
  rebinding `fire_primary` to `Key.K` creates conflict and player chooses Swap,
  THEN `fire_primary=Key.K` and `charge_weapon=Key.J`.
- **AC-RB-03b** — GIVEN `fire_primary=Key.J` and `charge_weapon` has
  primary=`Key.K` and alternate=`Key.L`, WHEN rebinding `fire_primary` to `Key.K`
  creates a conflict, THEN the conflict dialog presents Replace/Swap/Clear/Cancel
  options with Clear enabled because `charge_weapon` remains effectively bound
  after clearing its primary slot; and WHEN the player chooses Clear for the
  conflicting `charge_weapon` primary slot, THEN `fire_primary=Key.K`,
  `charge_weapon` primary is cleared, `charge_weapon` still has effective binding
  `Key.L`, and no required-action violation occurs.
- **AC-RB-03c** — GIVEN the same conflict, WHEN player chooses Cancel, THEN both
  bindings remain unchanged.
- **AC-RB-04a** — GIVEN a row reset, WHEN triggered, THEN only that action/device
  class returns to Config default.
- **AC-RB-04b** — GIVEN a device reset, WHEN triggered, THEN all actions for that
  device class return to Config defaults and other device classes remain unchanged.
- **AC-RB-04c** — GIVEN global reset confirmation, WHEN accepted, THEN all input
  bindings and input preferences return to Config defaults.
- **AC-RB-05** — GIVEN capture is armed by pressing `ui_accept`, WHEN `ui_accept` is
  still held, THEN it is not captured; capture starts only after release.
- **AC-RB-06** — GIVEN capture in progress, WHEN reserved cancel fallback is
  pressed, THEN capture aborts, the event is consumed, and no binding changes.
- **AC-RB-07** — GIVEN `pause` locked fallback, WHEN user attempts to clear/swap it,
  THEN effective binding query still includes the fallback with `locked=true`.
- **AC-RB-08** — GIVEN `fire_primary` primary=`Key.J`, WHEN alternate is rebound to
  `Key.J`, THEN duplicate collapses to one effective binding unless accessibility
  duplicate mode is explicitly enabled.
- **AC-RB-09** — GIVEN a button-type action capture, WHEN stick axis motion below
  threshold or dwell is injected, THEN it is ignored and prior binding remains.
- **AC-RB-10** — GIVEN a third user binding for an action/device class, WHEN commit
  is attempted with cap=2, THEN commit fails with `BINDING_SLOT_LIMIT` and the
  third token does not emit the action.

**Preferences and schema**

- **AC-Pref-01** — GIVEN Config fixture returns sentinel defaults
  `move_deadzone=0.23` and `fire_primary=Key.F9`, WHEN Input initializes without
  user overrides, THEN effective bindings/preferences equal the sentinel values and
  Config provider was queried.
- **AC-Pref-02a** — GIVEN malformed serialized profile from injected provider, WHEN
  Input initializes, THEN defaults load and logger receives one structured warning.
- **AC-Pref-02b** — GIVEN unknown action name in a profile, WHEN Input initializes,
  THEN that entry is ignored, valid entries remain, and missing required actions
  are filled from defaults.
- **AC-Pref-02c** — GIVEN duplicate binding in loaded overrides, WHEN Input
  initializes, THEN current conflict policy sanitizes deterministically and logs
  one warning.
- **AC-Pref-02d** — GIVEN invalid device token, WHEN Input initializes, THEN invalid
  token is dropped, defaults fill required gaps, and a warning is logged.
- **AC-Pref-03a** — GIVEN gamepad left-stick raw `(0,-1)` and `move_invert_y=true`,
  WHEN move transform runs, THEN y sign is opposite of `move_invert_y=false`.
- **AC-Pref-03b** — GIVEN gamepad right-stick raw `(0,-1)` and `aim_stick_invert_y=true`,
  WHEN aim transform runs, THEN y sign is opposite of `aim_stick_invert_y=false`.
- **AC-Pref-03c** — GIVEN mouse positional aim, WHEN stick invert flags change,
  THEN mouse aim direction is unchanged.
- **AC-Pref-04a** — GIVEN `toggle_charge=true` and injected clock `t=10.00`, WHEN
  `charge_weapon` receives a press edge, THEN Input enters virtual held state,
  emits `is_pressed=true`, `just_pressed=true` for one tick, and subsequent frames
  report `held_seconds = current_time - 10.00` even after the physical button is
  released.
- **AC-Pref-04b** — GIVEN toggle charge virtual held state started at `t=10.00`,
  WHEN `charge_weapon` receives the next press edge at `t=11.25`, THEN the release
  frame emits `just_released=true`, `released_held_seconds≈1.25`,
  `released_canceled=false`, and the next frame reports `is_pressed=false` and
  `held_seconds=0`.
- **AC-Pref-04c** — GIVEN toggle charge virtual held state is active, WHEN reserved
  cancel fallback is accepted or context changes, THEN Input emits
  `released_canceled=true`, `just_released=false`, `released_held_seconds=0`, and
  clears the virtual held state.

**Accessibility and UI evidence**

- **AC-A11y-01a** — GIVEN keyboard-only input fixture with no mouse events, WHEN
  the reader receives configured digital aim, move, fire, charge, pause,
  `ui_accept`, `ui_cancel`, and `ui_nav` events, THEN emitted frames and UI-router
  events expose all required logical actions without requiring any mouse token.
- **AC-A11y-01b** — For UI/integration stories, a blocking manual walkthrough script proves keyboard-only operation through menus, remapping, movement, digital aim, firing, charging, and pause. Pass requires no mouse/gamepad input at any step, no keyboard trap, visible focus at every step, and evidence stored under `production/qa/evidence/`. This evidence blocks UI/integration stories that implement those screens; it does not block foundation Input logic stories that already satisfy AC-A11y-01a.
- **AC-A11y-02a** — GIVEN gamepad-only input fixture with no keyboard or mouse
  events, WHEN the reader receives stick aim, move, fire, charge, pause,
  `ui_accept`, `ui_cancel`, and `ui_nav`, THEN all required logical actions emit
  from gamepad tokens only.
- **AC-A11y-02b** — For UI/integration stories, a blocking manual walkthrough script proves gamepad-only operation after launch/setup. Pass requires no keyboard/mouse input at any step, no controller trap, visible focus at every step, and evidence stored under `production/qa/evidence/`. This evidence blocks UI/integration stories that implement those screens; it does not block foundation Input logic stories that already satisfy AC-A11y-02a.
- **AC-A11y-03** — GIVEN conflicts/rejections/DeviceLost/capture states, WHEN UI is
  reviewed, THEN each state is communicated by text plus non-color-only visual
  state and optional audio, never by color or sound alone.
- **AC-A11y-04** — GIVEN advanced accessibility mode with `rebind_capture_timeout_ms=0`, WHEN capture waits for longer than 30 seconds with no input, THEN capture remains active until explicit cancel and does not auto-timeout.
- **AC-A11y-05** — GIVEN locked fallback bindings for `pause` and `ui_cancel`, WHEN remapping UI lists those actions, THEN locked fallback entries are visible, labelled as locked, and cannot be cleared/swapped.
- **AC-A11y-07** — GIVEN broken user bindings remove normal menu reachability, WHEN the WCAG 2.5.1 compliant emergency reset gesture (`Esc` held for player-configurable duration on keyboard/mouse, or `Menu/Start` held for player-configurable duration on gamepad) is injected in any Input context (including active Rebinding capture), THEN Input emits progress events every 200ms during the hold, gesture progress is cumulative across brief releases (< 500ms release does not reset progress), a visible progress bar appears after 500ms, on completion Input restores session-only engine-safe controls, and the next emitted frame exposes working `ui_nav`, `ui_accept`, `ui_cancel`, and `pause` paths.
- **AC-A11y-08** — GIVEN any combination of `ui_text_scale` (0.8–1.5), `color_blind_mode`, and `high_contrast_mode` settings, WHEN the settings/controls screen is rendered, THEN all interactive elements remain reachable and operable via keyboard/gamepad navigation at all scale values; no text is clipped or unreadable.
- **AC-A11y-09** — GIVEN `haptic_feedback_enabled = false`, WHEN Input emits events that would normally trigger controller rumble, THEN no haptic output is produced; the preference is respected across all contexts.
- **AC-A11y-10** — GIVEN a player with motor impairments using keyboard-only control, WHEN they attempt to navigate menus and operate core gameplay, THEN no action requires simultaneous multi-button presses; all required actions (navigate, accept, cancel, pause, fire, charge, Duang, dash) are accessible via single-button or single-stick inputs.
- **AC-UI-01** — Manual walkthrough proves Controls/Remapping, Co-op Setup,
  DeviceLost, and Input Settings screens are reachable and operable using
  gamepad-only, keyboard-only, and mouse paths; evidence stored under
  `production/qa/evidence/`.
- **AC-UI-02** — GIVEN focus enters capture/conflict/reset/DeviceLost popup, WHEN it
  exits, THEN focus returns to the originating row/button or documented safe target.
- **AC-UI-03** — GIVEN prompt glyph for unknown controller token, WHEN displayed,
  THEN text fallback is visible and no blank prompt appears.

**Audio / semantic events**

- **AC-Audio-01** — GIVEN device connect/disconnect/claim/reassign events, WHEN
  Input emits semantic events, THEN payload includes player slot, device class,
  context, and reason where applicable; no direct audio asset is played by Input.
- **AC-Audio-02** — GIVEN UI nav repeat is held, WHEN focus does not move, THEN no
  `ui_nav_moved` event is emitted; WHEN focus moves, exactly one event is emitted
  per focus move.
- **AC-Audio-03** — GIVEN rebind reject reasons
  `INPUT_TYPE_INCOMPATIBLE`, `REQUIRED_ACTION_UNBOUND`, `BINDING_SLOT_LIMIT`, and
  `RESERVED_FALLBACK_LOCKED`, WHEN each occurs, THEN the semantic event includes
  the correct reason code for Audio/UI feedback.

**Testing notes**

- Device lifecycle, focus loss, same-frame join, and hot-plug use injected events
  in GUT. A manual hardware smoke pass covers real controllers and driver timing.
- Mouse aim ACs fix camera transform, viewport scale, and world coordinates through
  an injected aim context provider.
- UI ACs are advisory evidence unless attached to a story marked UI/integration;
  logic ACs are blocking for implementation stories.

## Open Questions

| # | Question | Owner | Target Resolution |
|---|---|---|---|
| Q-1 | Final `dash_ram` action naming and exact movement primitive consumed by Tank Movement (#1). | game-designer + Tank Movement GDD | When #1 is designed |
| Q-2 | Disk path/cloud format for persisted `InputBindingProfile`. Input owns schema; Save #22 owns storage. | systems-designer + Save GDD | When #22 is designed |
| Q-3 | Prompt-glyph asset families (Xbox / PlayStation / generic / keyboard layout variants). | art-director + UX | Pre-Production art bible / UX |
| Q-4 | Exact aim-assist behavior for gamepad. Input provides hooks/preferences; combat/weapon systems own target selection. | game-designer + accessibility | Vertical Slice playtest |
| Q-5 | Input Architecture ADR: lock fixed input tick order, `PlayerInputFrame` immutability strategy, UI router boundary, event bus/signal shape, and Config/ControlsConfig interface. **Blocking before implementation stories.** | technical-director + godot-specialist | Before implementation stories |
| Q-6 | Whether a third device can be used for handoff in co-op setup beyond “slots full” feedback. | game-designer + Local Co-op GDD | Co-op (#7) design |
