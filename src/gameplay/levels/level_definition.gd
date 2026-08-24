class_name LevelDefinition
extends Resource

## Pure data for one playable level in a campaign (M1 level skeleton).
##
## A level is an ordered list of [WaveDefinition]s fought on the shared arena
## battlefield, plus display copy for the level-intro banner. Levels are
## authored as .tres resources under res://config/levels/ — the Arena never
## hardcodes wave composition (data-driven, #26 / #17).
##
## M1 scope: all levels share the same arena scene and Marker2D spawn points;
## the only per-level differences are wave composition, intro copy, and whether
## the wave-3 barrel-cluster climax is enabled. Distinct TileMap terrain and
## authored layouts land later with the full Level Data (#17) pass.

## Stable identifier, e.g. "ch1_l1".
@export var level_id: String = ""
## Player-facing name shown in the intro banner ("1-1  前哨接触").
@export var display_name: String = ""
## One-line hint shown under the name ("击毁所有敌方单位").
@export var subtitle: String = ""
## Ordered waves fought in this level, in spawn order.
@export var waves: Array[WaveDefinition] = []
## If true, spawns the scattered barrel cluster on the final wave (the
## vertical-slice climax beat). Off for the gentle level-1 baseline.
@export var barrel_cluster_on_final_wave: bool = false


## Total enemies across all waves (bookkeeping / validation helper).
func total_enemies() -> int:
	var n := 0
	for wave in waves:
		if wave != null:
			n += wave.total_enemies()
	return n
