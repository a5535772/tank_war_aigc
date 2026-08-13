class_name ChainInterruptedEvent
extends RefCounted

## Published on CombatEventBus.chain_interrupted when a chain reaction is
## truncated (AC-Exp-20, AC-Exp-47). Never silent — always emits an explicit
## event at the truncation position so VFX can render a neutral-grey fizzle.

## Why the chain was cut short.
enum Reason {
	BFS_QUOTA,   ## intersect_shape budget exhausted mid-expansion (Phase 1).
	TOTAL_CAP,   ## max_total_explosions_per_chain reached (Phase 2).
}

## Which limit was hit.
var reason: int = Reason.TOTAL_CAP
## World position of the truncation (the first barrel that was cut).
var truncation_position: Vector2 = Vector2.ZERO
## World position of the chain source (for fizzle direction).
var source_position: Vector2 = Vector2.ZERO
## Batch ID of the last barrel that successfully detonated.
var batch_id: int = -1
