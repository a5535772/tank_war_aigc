class_name CampaignDefinition
extends Resource

## Pure data for an ordered sequence of levels that make up one run (M1).
##
## The [RunProgression] walks [levels] in order; the Arena plays whichever level
## the progression currently points at. Authored as a .tres under
## res://config/levels/.

## Stable identifier, e.g. "mvp_ch1".
@export var campaign_id: String = ""
## Player-facing chapter name.
@export var display_name: String = ""
## Levels in play order. Must be non-empty for a run to start.
@export var levels: Array[LevelDefinition] = []


## Number of levels in the campaign.
func level_count() -> int:
	return levels.size()


## Level at a 0-based index, or null out of range.
func get_level(index: int) -> LevelDefinition:
	if index < 0 or index >= levels.size():
		return null
	return levels[index]
