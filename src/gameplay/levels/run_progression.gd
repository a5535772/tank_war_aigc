class_name RunProgression
extends RefCounted

## Pure, scene-free level-index progression for one run (M1 #8).
##
## Holds the current level index over a [CampaignDefinition]. Kept free of
## Node/SceneTree dependencies so the advance/final/restart rules are unit
## testable without loading the arena. [GameDirector] owns one of these and
## turns advance() into a scene reload that hands the new [LevelDefinition] to
## the freshly loaded Arena.
##
## Lifecycle:
##   start(campaign)        -> index 0
##   advance()              -> next level (no-op on the final level)
##   can_advance()          -> false on the final level
##   restart_run()          -> back to index 0 (failed level / new run)

var _campaign: CampaignDefinition = null
var _index: int = -1


## Begin a run at the first level. Returns false (and stays unstarted) if the
## campaign has no levels.
func start(campaign: CampaignDefinition) -> bool:
	if campaign == null or campaign.level_count() == 0:
		_campaign = null
		_index = -1
		return false
	_campaign = campaign
	_index = 0
	return true


## Move to the next level. Returns the new index, or the unchanged final index
## if already on the final level.
func advance() -> int:
	if _campaign == null:
		return -1
	if can_advance():
		_index += 1
	return _index


## True when a level follows the current one.
func can_advance() -> bool:
	return _campaign != null and _index >= 0 and _index < _campaign.level_count() - 1


## True when the current level is the last in the campaign.
func is_final_level() -> bool:
	return _campaign != null and _index >= 0 and _index == _campaign.level_count() - 1


## Reset to the first level (new attempt after a loss, or a brand-new run).
func restart_run() -> void:
	if _campaign != null:
		_index = 0


## Current 0-based level index (-1 before start / after a failed start).
func get_current_index() -> int:
	return _index


## The level currently being played, or null if not started.
func get_current_level() -> LevelDefinition:
	if _campaign == null or _index < 0:
		return null
	return _campaign.get_level(_index)


## Total levels in the active campaign (0 if none started).
func get_total_levels() -> int:
	return _campaign.level_count() if _campaign != null else 0
