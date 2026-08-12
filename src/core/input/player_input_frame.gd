class_name PlayerInputFrame
extends Resource

## Immutable-by-contract per-tick input snapshot (ADR-0002).
##
## InputReader populates one of these per player slot at the START of each fixed
## physics tick (process_physics_priority = -100). Gameplay consumers read it
## via InputReader.get_frame(slot) in their own _physics_process (priority 0).
## Consumers MUST NOT hold references past their _physics_process return.

var frame_version: int = 0
var player_slot: int = 0

## Movement vector, magnitude 0.0-1.0 (normalized for diagonals).
var move: Vector2 = Vector2.ZERO

## Aim direction as a world unit vector (mouse aim = tank-to-cursor). Valid when
## [has_aim] is true; otherwise equals the previous aim (RIGHT until first aim).
var aim_direction: Vector2 = Vector2.RIGHT
var has_aim: bool = false

## Action StringName -> ButtonState for this tick.
var buttons: Dictionary = {}

## Active InputSource per action (StringName -> InputSource). Phase 1: empty.
var active_source_by_action: Dictionary = {}

## Current InputContext enum value (see InputReader.InputContext).
var context: int = 0
