# Cross-GDD Review Report

**Date:** 2026-07-20
**GDDs Reviewed:** 6
**Systems Covered:** Config / Data-Driven (#26), Input / Remapping (#25), Test Infrastructure (#27), Tank Movement (#1), Damage Resolution (#12), Resources (#13)

---

## Consistency Issues

### Blocking (must resolve before architecture begins)

🔴 **CombatEventBus ADR not propagated to Damage Resolution**
- Resources GDD `resources.md:134` explicitly requires CombatEventBus ADR + contract propagation to all publisher GDDs before implementation
- Damage Resolution GDD has no reference to CombatEventBus, no event publishing requirement, and no list of required event payloads
- Both `damage-resolution.md:191-199` and `resources.md:138-146` define overlapping but non-identical event shapes
- → Accept CombatEventBus ADR; propagate event contracts and payload definitions to Damage Resolution (#12), Armor Counter (#4), and Explosions (#5) GDDs before Resources implementation begins

🔴 **`DamageEvent` payload missing fields required by `CombatEventBus`**
- `resources.md:136-140` specifies combat event payloads including `action_id`, `batch_id`, `entity_id`, `instigator_player_id`
- `damage-resolution.md:139-157` defines `DamageEvent` with fields: `final_damage`, `damage_type`, `is_weakpoint`, `hit_position`, `instigator_id`, `source_id`, `weapon_type`, `dash_id`, `feedback_profile`, `is_player_target`, `player_index`, `feedback_tier`, `hitstop_duration_ms`, `hitstop_is_global`, `is_killing_blow`, `block_type`
- **Missing from DamageEvent**: `action_id` (critical for Duang-kill chain deduplication), `batch_id` (critical for explosion multi-kill combo ordering), `entity_id` (event target)
- `instigator_id` (instance ID) ≠ `instigator_player_id` (player slot index) — Resources needs player slot index for per-player energy tracking
- → Resolve via CombatEventBus ADR: define canonical event payloads, reconcile field names, and propagate to all publisher GDDs

🔴 **Ram collision deduplication claimed by both Movement and Damage Resolution**
- `tank-movement.md:233` maintains `dash_hit_set` for per-dash duplicate enemy detection
- `damage-resolution.md:189-190` maintains `recent_ram_sources` dictionary with 500ms TTL for the same purpose
- → Both systems independently track ram deduplication — this is redundant and can diverge.
- **Resolution**: Damage system is the authoritative owner (it processes `take_damage()` and verifies invulnerability). Tank Movement can remove its own `dash_hit_set` and rely on Damage's `recent_ram_sources` with `dash_id` parameter passed through `take_damage()`.

🔴 **Input GDD Rule 6 contradicts AC-Context-03**
- `input-remapping.md:99-105` Rule 6: "Exception for pause: When a `pause_requested` or DeviceLost event is received and queued during a tick, gameplay action emission for that tick is **immediately suppressed** for the remainder of the tick"
- `input-remapping.md:1138` AC-Context-03: "WHEN a pause request arrives and is queued in the same tick, THEN the emitted frame for that tick includes `fire_primary` input (not suppressed); context changes to `Menu` only at the start of the NEXT tick"
- → The rule says "immediately suppress" gameplay actions in the same tick; the AC says the same tick's actions are still emitted. Direct contradiction. **Resolution**: The AC reflects the intended design (respect player's input already in the same tick). Rule 6 must be amended to match AC-Context-03.

### Warnings (should resolve, but won't block)

⚠️ **Hit-stop 50ms coalescing window cross-system boundary undefined**
- `damage-resolution.md:90`: "每个DamageableComponent独立维护50ms合并窗口，窗口内多次hit-stop取最大值不叠加，不延长窗口时长"
- `tank-movement.md:239`: Dash wall hit-stop = 0.04s (40ms), overlapping with stun start
- A dash event immediately followed by damage could fall within 50ms coalescing. The cross-system interaction is not specified
- → Add note in Tank Movement that dash hit-stop and damage hit-stop use independent merge windows (one per DamageableComponent, one per Movement physics update)

⚠️ **Test Infrastructure hasn't verified GUT + Godot 4.6 + InputEvent compat**
- Q-1 spike (GUT headless flags, exit codes, input event injection) is still pending
- Input GDD's `MockInputProxy` injects events via custom seam, but GUT's relationship with Godot 4.6's `InputEvent` system hasn't been verified
- → Prioritize Q-1 spike before Resources implementation begins

---

## Game Design Issues

### Verified Non-Issues (correctly defined in live files)

- ✅ **Damage i-frame stacking** (`damage-resolution.md:98-106`): different sources overlap using longest remaining; same source no refresh. Correctly defined.
- ✅ **Resources OVERFLOW+OUT_OF_COMBAT decay ordering** (`resources.md:80-82`): "先应用固定溢出衰减，再以衰减后的能量计算8%脱战衰减". Correctly defined.
- ✅ **Weakpoint reward cooldown ownership** (`resources.md:43,295`): Resources exclusively owns the economy throttle. Damage applies full damage regardless. No contradiction.
- ✅ **Pillar 3 alignment**: All 5 core systems consistently reward aggressive play with no passive rewards.
- ✅ **Energy economy**: Source/sink mathematically sound per AC-Res-22 (10 consecutive Duangs net -100).
- ✅ **No competing core loops**: Movement → Combat → Resource loops reinforce each other.

### Warnings

⚠️ **DashRam has 0 energy cost but 30 energy reward**
- `tank-movement.md:861`: Dash cooldown 1.2s, **no energy cost**
- `resources.md:38`: Ram kill reward = 30 energy
- Duang costs 30, rewards 20 (net -10). A Ram+kill combo nets +30 for zero cost.
- With upgrade multiplier up to 3.0x, a single Ram kill at max combo could yield 90 energy — enough for a full charged weapon
- → Config knobs (`energy_ram_kill_reward` safe range 15-50, `dash_cooldown` 0.6-2.0) provide tuning headroom. Monitor in playtesting.

⚠️ **VFX/Audio feedback requirements scattered across 3 GDDs**
- `damage-resolution.md:CR-5`: screen shake, hit-stop, flash, sound effects
- `resources.md:351-361`: energy collection particles, combo effects, overload visuals
- `tank-movement.md:239`: drift effects, dash VFX, wall impact
- → VFX GDD (#24) will need a unified feedback priority system. Not a blocker — these are content requirements for the VFX GDD.

---

## Cross-System Scenario Issues

### Scenarios walked: 3
1. Dash collision → Damage calculation → Resource gain
2. Knockback during Dash invulnerability
3. Multi-player friendly fire + assist energy

### Warnings
⚠️ **Dash collision → Damage → Resource chain**
- Risk: Event ordering relies on CombatEventBus ADR which is not yet accepted
- → Accept ADR before implementation

ℹ️ **Knockback during Dash invulnerability**
- Damage outputs 0 damage + fixed `INVULNERABLE_PUSH_FORCE` = 100 px/s²
- Movement applies knockback even during invulnerability
- → Consistent with design intent

ℹ️ **Co-op friendly fire + assist energy**
- Damage: zero damage, friendly push = 80 px/s², Tier C feedback
- Resources: 30% assist with floor of 1
- → Consistent. No issues.

---

## GDDs Flagged for Revision

| GDD | Reason | Type | Priority |
|-----|--------|------|----------|
| Input / Remapping (#25) | Rule 6 contradicts AC-Context-03 on pause suppression | Consistency | High |
| Damage Resolution (#12) | Missing CombatEventBus event payloads; Ram dedup double-ownership | Consistency | High |
| Tank Movement (#1) | `dash_hit_set` dedup conflicts with Damage's `recent_ram_sources` | Consistency | Medium |
| Armor Counter (#4) | Not yet authored | Coverage gap | Low (design order) |
| Explosions (#5) | No CombatEventBus contract defined | Coverage gap | Low (design order) |

---

## Verdict: CONCERNS

Existing GDDs are high quality with exceptional Pillar 3 alignment, verified across live files. Five blocking issues exist but are **integration contracts, not design rewrites**:

1. Accept CombatEventBus ADR + propagate to Damage/Explosions GDDs
2. Reconcile DamageEvent payload with CombatEventBus requirements
3. Remove redundant `dash_hit_set` from Tank Movement
4. Fix Input Rule 6 to match AC-Context-03
5. Complete Q-1 spike (GUT + Godot 4.6 input event compatibility)

No GDD requires a fundamental redesign. The blocking issues are contract-level precision gaps that can be resolved through targeted amendments.

### Required actions before re-running:
1. Accept CombatEventBus ADR
2. Update Damage Resolution GDD: add CombatEventBus event payloads, remove ram dedup double-ownership reference
3. Update Tank Movement GDD: remove `dash_hit_set` (rely on Damage's `recent_ram_sources`)
4. Update Input GDD: amend Rule 6 to match AC-Context-03
5. Complete Q-1 engine spike