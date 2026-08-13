class_name DamageEvent
extends RefCounted

## Immutable cross-system damage payload (ADR-0008 TR-dam-002).
##
## Reused for both per-entity local signals and CombatEventBus publication.
## Populate fields at settlement time, then treat as read-only. Subscribers
## must not mutate it.

# --- Contact classification ---

## How contact resolved (TR-dam-003): clean hit / grazing / blocked / none.
enum FeedbackTier { TIER_A, TIER_B, TIER_C, TIER_D }
## What caused the damage.
enum DamageType { DIRECT, EXPLOSION, RAM, ENVIRONMENT }
## Why a hit was blocked (TIER_C); -1 means not blocked.
enum BlockType { DASH_INVULN, HIT_INVULN, DUANG_COUNTER, FRIENDLY_FIRE }

# --- Payload fields (ADR-0008 §Key Interfaces) ---

var final_damage: int = 0
var damage_type: int = DamageType.DIRECT
var is_weakpoint: bool = false
var hit_position: Vector2 = Vector2.ZERO
var hit_normal: Vector2 = Vector2.ZERO
var target_id: int = -1
var instigator_id: int = -1
var instigator_player_id: int = -1
var instigator_position: Vector2 = Vector2.ZERO
var source_id: int = -1
var action_id: int = -1
var batch_id: int = -1
var weapon_type: int = 0
var dash_id: int = -1
## Weapon/effect profile as an int. ADR-0011 LASER_BEAM = 4, ADR-0013 EXPLOSION = 2.
var feedback_profile: int = 0
var is_player_target: bool = false
var player_index: int = -1
var feedback_tier: int = FeedbackTier.TIER_D
var block_type: int = -1
var is_killing_blow: bool = false
## Raw pixel distance from explosion center (≥0). Only meaningful for EXPLOSION type;
## 0.0 for DIRECT/RAM/ENVIRONMENT. Set by DamageableComponent2D from take_damage param.
var explosion_distance: float = 0.0
## Radius of the detonating barrel. Only meaningful for EXPLOSION type;
## 0.0 for DIRECT/RAM/ENVIRONMENT. Set by DamageableComponent2D from take_damage param.
var explosion_radius: float = 0.0
