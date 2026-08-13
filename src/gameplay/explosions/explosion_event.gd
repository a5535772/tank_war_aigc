class_name ExplosionEvent
extends RefCounted

## Immutable per-barrel explosion payload (ADR-0013).
##
## Published on CombatEventBus.explosion_detonated AFTER apply_collected_hits
## and BEFORE the next barrel detonates. Subscribers (VFX #24, Audio #23,
## HUD #18) treat this as read-only.

## World position of the detonating barrel.
var position: Vector2 = Vector2.ZERO
## This barrel's explosion_radius (pixels).
var explosion_radius: float = 0.0
## This barrel's chain_radius (pixels).
var chain_radius: float = 0.0
## Base damage value (before F-7 falloff, owned by #12).
var base_damage: float = 0.0
## Phase-1 shortest-hop depth (source = 0).
var depth: int = 0
## Phase-2 0-based detonation index. VFX/audio use this (NOT depth) for pitch
## and color progression.
var detonation_order: int = 0
## Unique batch ID for this barrel (allocated via CombatEventBus).
var batch_id: int = -1
## Action ID shared by the entire chain (from the triggering weapon).
var action_id: int = -1
## Feedback profile: EXPLOSION (2) or LASER_BEAM (4).
var feedback_profile: int = 0
## Instance ID of the original instigator (the tank that fired the triggering shot).
var instigator_id: int = -1
## Player slot of the instigator (-1 for enemies).
var instigator_player_id: int = -1
## Total damageable targets hit by this barrel (VFX/audio WEIGHT ONLY, not hit-stop).
var hit_count: int = 0
## Count of targets with d ≤ explosion_radius * 0.8 (VFX/shake weight only).
var inner_ring_hits: int = 0
## True if this is the first barrel in the chain (source of the chain reaction).
var is_chain_source: bool = false
