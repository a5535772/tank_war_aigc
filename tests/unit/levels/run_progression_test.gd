extends "res://tests/mocks/isolated_gut_test.gd"

## RunProgression unit tests (M1 level-skeleton).
##
## Pure index progression over a campaign's level list — no scenes, no timers.
## Covers: fresh-run start at level 0, advance moves to the next level, the
## final level is detected, advancing past the final level is a no-op, an empty
## campaign is invalid, and restarting a run returns to level 0.

var _progression: RunProgression = null


func before_each() -> void:
	super()
	_progression = RunProgression.new()


func _make_campaign(level_count: int) -> CampaignDefinition:
	var campaign := CampaignDefinition.new()
	campaign.campaign_id = "test_ch1"
	campaign.display_name = "Test Chapter"
	for i in level_count:
		var level := LevelDefinition.new()
		level.level_id = "L%d" % (i + 1)
		level.display_name = "Level %d" % (i + 1)
		campaign.levels.append(level)
	return campaign


func test_start_sets_index_to_first_level() -> void:
	_progression.start(_make_campaign(3))
	assert_eq(_progression.get_current_index(), 0)
	assert_eq(_progression.get_current_level().level_id, "L1")
	assert_eq(_progression.get_total_levels(), 3)


func test_advance_moves_to_next_level() -> void:
	_progression.start(_make_campaign(3))
	var idx := _progression.advance()
	assert_eq(idx, 1)
	assert_eq(_progression.get_current_index(), 1)
	assert_eq(_progression.get_current_level().level_id, "L2")
	assert_false(_progression.is_final_level(),
		"level 2 of 3 is not the final level")


func test_final_level_detected() -> void:
	_progression.start(_make_campaign(3))
	_progression.advance()
	_progression.advance()
	assert_eq(_progression.get_current_index(), 2)
	assert_true(_progression.is_final_level(),
		"level 3 of 3 is the final level")
	assert_false(_progression.can_advance(),
		"no level follows the final one")


func test_advance_on_final_level_is_noop() -> void:
	_progression.start(_make_campaign(2))
	_progression.advance()  # -> final
	assert_true(_progression.is_final_level())
	var idx := _progression.advance()
	assert_eq(idx, 1, "advance on the final level must not move the index")
	assert_eq(_progression.get_current_index(), 1)


func test_restart_run_returns_to_first_level() -> void:
	_progression.start(_make_campaign(3))
	_progression.advance()
	_progression.restart_run()
	assert_eq(_progression.get_current_index(), 0,
		"a new attempt/restart must begin at level 1")
	assert_eq(_progression.get_current_level().level_id, "L1")


func test_empty_campaign_is_invalid() -> void:
	var empty := CampaignDefinition.new()
	empty.campaign_id = "empty"
	assert_false(_progression.start(empty),
		"starting a campaign with no levels must fail and return false")
	assert_null(_progression.get_current_level(),
		"no current level after a failed start")


func test_single_level_campaign_is_immediately_final() -> void:
	_progression.start(_make_campaign(1))
	assert_true(_progression.is_final_level())
	assert_false(_progression.can_advance())
