extends "res://tests/mocks/isolated_gut_test.gd"

## Regression test for the headless music leak.
##
## MusicManager used to call play_menu() from _ready() even under --headless.
## A live AudioStreamPlaybackMP3 at process exit has no mixer frames left to
## release it, so every headless run ended with
## "ObjectDB instances leaked at exit" + "1 resources still in use".


func test_music_manager_headless_does_not_start_playback() -> void:
	# Arrange
	if DisplayServer.get_name() != "headless":
		pending("audio output is available; headless-only behaviour")
		return
	var music: Node = get_node_or_null("/root/MusicManager")
	assert_not_null(music, "MusicManager autoload must exist")

	# Act: both entry points that used to start an MP3
	music.play_menu()
	music.play_battle()

	# Assert
	assert_false(music.is_playing(), "headless runs must not start an MP3 playback")
