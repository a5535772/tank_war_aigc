extends "res://tests/mocks/isolated_gut_test.gd"

## AudioRack tests (F2 audio panel / future settings menu backend).
##
## The rack is an autoload that owns the runtime Music and SFX buses. These
## tests drive its public 0..1 volume / mute API and assert the resulting
## AudioServer state headlessly; the base class's _test_reset() restores
## defaults between tests so bus state never leaks across files.

const MUSIC := "Music"
const SFX := "SFX"


func test_audio_rack_buses_exist_and_send_to_master():
	assert_ne(AudioServer.get_bus_index(MUSIC), -1, "Music bus is created at startup")
	assert_ne(AudioServer.get_bus_index(SFX), -1, "SFX bus is created at startup")
	assert_eq(AudioServer.get_bus_send(AudioServer.get_bus_index(MUSIC)), "Master")
	assert_eq(AudioServer.get_bus_send(AudioServer.get_bus_index(SFX)), "Master")


func test_bgm_defaults_to_half_volume_and_sfx_to_full():
	assert_eq(AudioRack.get_bgm_volume(), AudioRack.DEFAULT_BGM_VOLUME)
	assert_eq(AudioRack.get_bgm_volume(), 0.5, "BGM opens at 50 % (2026-11-30)")
	assert_eq(AudioRack.get_sfx_volume(), AudioRack.DEFAULT_SFX_VOLUME)
	assert_eq(AudioRack.get_sfx_volume(), 1.0)
	assert_false(AudioRack.is_bgm_muted())
	assert_false(AudioRack.is_sfx_muted())
	assert_false(AudioServer.is_bus_mute(AudioServer.get_bus_index(SFX)))
	# Music keeps its -6 dB headroom under Master and the 50 % slider on top.
	assert_almost_eq(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(MUSIC)),
		-6.0 + linear_to_db(0.5), 0.001)


func test_sfx_volume_writes_bus_db():
	AudioRack.set_sfx_volume(0.5)
	assert_eq(AudioRack.get_sfx_volume(), 0.5)
	assert_almost_eq(
		AudioServer.get_bus_volume_db(AudioServer.get_bus_index(SFX)),
		linear_to_db(0.5), 0.001)


func test_bgm_volume_is_gain_on_top_of_the_baseline():
	AudioRack.set_bgm_volume(0.5)
	assert_almost_eq(
		AudioServer.get_bus_volume_db(AudioServer.get_bus_index(MUSIC)),
		-6.0 + linear_to_db(0.5), 0.001,
		"the slider must not eat the -6 dB Music bus headroom")


func test_volume_clamps_to_zero_one():
	AudioRack.set_sfx_volume(2.0)
	assert_eq(AudioRack.get_sfx_volume(), 1.0)
	AudioRack.set_bgm_volume(-1.0)
	assert_eq(AudioRack.get_bgm_volume(), 0.0)


func test_mute_sets_bus_mute_without_losing_volume():
	AudioRack.set_sfx_volume(0.4)
	AudioRack.set_sfx_muted(true)
	assert_true(AudioRack.is_sfx_muted())
	assert_true(AudioServer.is_bus_mute(AudioServer.get_bus_index(SFX)))
	assert_eq(AudioRack.get_sfx_volume(), 0.4, "mute keeps the level so unmute restores it")
	AudioRack.set_sfx_muted(false)
	assert_false(AudioServer.is_bus_mute(AudioServer.get_bus_index(SFX)))


func test_bgm_mute_sets_music_bus_mute():
	AudioRack.set_bgm_muted(true)
	assert_true(AudioRack.is_bgm_muted())
	assert_true(AudioServer.is_bus_mute(AudioServer.get_bus_index(MUSIC)))


func test_test_reset_restores_defaults():
	AudioRack.set_bgm_volume(0.2)
	AudioRack.set_sfx_volume(0.3)
	AudioRack.set_bgm_muted(true)
	AudioRack.set_sfx_muted(true)
	AudioRack._test_reset()
	assert_eq(AudioRack.get_bgm_volume(), AudioRack.DEFAULT_BGM_VOLUME)
	assert_eq(AudioRack.get_sfx_volume(), AudioRack.DEFAULT_SFX_VOLUME)
	assert_false(AudioRack.is_bgm_muted())
	assert_false(AudioRack.is_sfx_muted())
	assert_false(AudioServer.is_bus_mute(AudioServer.get_bus_index(MUSIC)))
	assert_false(AudioServer.is_bus_mute(AudioServer.get_bus_index(SFX)))


func test_duck_music_lowers_then_restores_music_bus():
	var idx: int = AudioServer.get_bus_index(MUSIC)
	var base_db: float = AudioServer.get_bus_volume_db(idx)
	AudioRack.duck_music(-6.0, 0.5)
	assert_almost_eq(AudioServer.get_bus_volume_db(idx), base_db - 6.0, 0.01,
		"duck lowers the Music bus by cut_db")
	await get_tree().create_timer(0.6).timeout
	assert_almost_eq(AudioServer.get_bus_volume_db(idx), base_db, 0.01,
		"duck restores the Music bus after its duration")


func test_duck_music_is_orthogonal_to_user_bgm_volume():
	AudioRack.set_bgm_volume(0.5)
	AudioRack.duck_music(-6.0, 0.5)
	assert_eq(AudioRack.get_bgm_volume(), 0.5, "duck must not overwrite the user level")
	await get_tree().create_timer(0.6).timeout
	assert_eq(AudioRack.get_bgm_volume(), 0.5, "restore must not touch the user level")


func test_latest_duck_wins_on_overlap():
	var idx: int = AudioServer.get_bus_index(MUSIC)
	var base_db: float = AudioServer.get_bus_volume_db(idx)
	# Two overlapping ducks: the second extends the duck window (generation guard).
	AudioRack.duck_music(-6.0, 0.4)
	await get_tree().create_timer(0.2).timeout
	AudioRack.duck_music(-3.0, 0.4)  # newer, shallower
	# At 0.5s the first duck's window would have lapsed but the second holds it.
	await get_tree().create_timer(0.3).timeout  # t=0.5 total
	assert_lt(AudioServer.get_bus_volume_db(idx), base_db,
		"an overlap keeps the bus ducked past the first duck's window")
