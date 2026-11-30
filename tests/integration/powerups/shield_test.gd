extends "res://tests/mocks/isolated_gut_test.gd"

## Integration tests for power-up shields (#6, M2 story 5 — AC-1/5/8/9).
##
## Wires PowerupDirector.shield_granted / shields_cleared to a REAL
## DamageableComponent2D exactly as Arena does (add_invulnerability with
## refresh=true; teardown on shields_cleared), then drives REAL scene-tree
## Timers forward. Covers: SHIELD pickup invulnerability + damage immunity
## (DIRECT/EXPLOSION/RAM) while knockback STILL applies (rule 14), window
## expiry, refresh resetting the window to full (no stacking), independent
## coexistence of powerup_shield / duang sources, ⭐ no longer granting a shield
## (Combat Loop v2), and reset_all clearing the player's shields (AC-5).

const PickupConfigScript := preload("res://src/gameplay/powerups/pickup_config.gd")

var _root: Node2D
var _body
var _comp: DamageableComponent2D


class _PlayerBody extends Node2D:
	var knockback_calls: int = 0
	var last_force: float = -1.0

	func get_player_index() -> int:
		return 0

	func apply_external_force(_direction: Vector2, force: float, _duration_ms: int,
			_source: StringName, _triggers: bool = false) -> void:
		last_force = force
		knockback_calls += 1


func before_each() -> void:
	super()
	_root = Node2D.new()
	add_child(_root)
	_body = _PlayerBody.new()
	_root.add_child(_body)
	_comp = DamageableComponent2D.new()
	_comp.max_health = 100
	_body.add_child(_comp)
	await get_tree().process_frame  # _ready + group join
	# Arena-equivalent wiring: Director decides, the component grants windows.
	PowerupDirector.shield_granted.connect(_on_shield_granted)
	PowerupDirector.shields_cleared.connect(_on_shields_cleared)


func after_each() -> void:
	if PowerupDirector.shield_granted.is_connected(_on_shield_granted):
		PowerupDirector.shield_granted.disconnect(_on_shield_granted)
	if PowerupDirector.shields_cleared.is_connected(_on_shields_cleared):
		PowerupDirector.shields_cleared.disconnect(_on_shields_cleared)
	if is_instance_valid(_root):
		_root.free()
	await get_tree().process_frame
	super()


func _on_shield_granted(source: StringName, duration_ms: float) -> void:
	_comp.add_invulnerability(int(round(duration_ms)), source, true)


func _on_shields_cleared() -> void:
	_comp.remove_invulnerability(PowerupDirector.SOURCE_POWERUP_SHIELD)
	_comp.remove_invulnerability(PowerupDirector.SOURCE_STAR_CAP)


func _cfg_shield_sec(sec: float) -> void:
	var cfg := PickupConfigScript.new()
	cfg.shield_duration_sec = sec
	cfg.star_cap_shield_sec = sec
	PowerupDirector.test_set_config(cfg)


# --- AC-8: SHIELD grants immunity, knockback still applies -------------------

func test_shield_pickup_grants_invulnerability_source_window() -> void:
	# Act
	PowerupDirector.apply_pickup(PickupConfigScript.PickupKind.SHIELD)
	# Assert
	assert_true(_comp.is_invulnerable())
	assert_true(_comp.has_invulnerability_source(&"powerup_shield"))


func test_shield_blocks_all_damage_types_but_knockback_still_applies() -> void:
	# Arrange
	PowerupDirector.apply_pickup(PickupConfigScript.PickupKind.SHIELD)
	# Act: DIRECT, EXPLOSION and RAM hits land while shielded.
	_comp.take_damage(30.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO,
		false, -1.0, Vector2.RIGHT)
	_comp.take_damage(40.0, null, null, DamageEvent.DamageType.EXPLOSION, Vector2.ZERO,
		false, -1.0, Vector2.RIGHT, 0, -1, -1, -1, 0, 50.0, 100.0)
	_comp.take_damage(35.0, null, null, DamageEvent.DamageType.RAM, Vector2.ZERO,
		false, -1.0, Vector2.RIGHT)
	# Assert
	assert_eq(_comp.current_health, 100, "shielded player takes no damage from any damage type")
	assert_eq(_body.knockback_calls, 3, "knockback/shove STILL applies while invulnerable (rule 14)")
	assert_gt(_body.last_force, 0.0, "shove force was delivered")


func test_shield_window_expires_after_duration() -> void:
	# Arrange: short injected window so real timers can expire inside the test.
	_cfg_shield_sec(0.2)
	PowerupDirector.apply_pickup(PickupConfigScript.PickupKind.SHIELD)
	assert_true(_comp.is_invulnerable())
	# Act
	await get_tree().create_timer(0.35).timeout
	# Assert
	assert_false(_comp.is_invulnerable(), "shield expires after shield_duration_sec")
	assert_false(_comp.has_invulnerability_source(&"powerup_shield"))
	_comp.take_damage(10.0, null, null, DamageEvent.DamageType.DIRECT, Vector2.ZERO)
	assert_eq(_comp.current_health, 90, "damage lands again after expiry")


# --- AC-9: refresh resets; sources coexist independently ----------------------

func test_second_shield_refreshes_window_to_full_duration() -> void:
	# Arrange: 1s shield, wait most of it down, then another SHIELD.
	_cfg_shield_sec(1.0)
	PowerupDirector.apply_pickup(PickupConfigScript.PickupKind.SHIELD)
	await get_tree().create_timer(0.75).timeout
	var before: int = _comp.get_invulnerability_remaining_ms(&"powerup_shield")
	assert_lt(before, 400, "window nearly expired before the refresh")
	# Act
	PowerupDirector.apply_pickup(PickupConfigScript.PickupKind.SHIELD)
	# Assert
	var after: int = _comp.get_invulnerability_remaining_ms(&"powerup_shield")
	assert_almost_eq(float(after), 1000.0, 150.0, "refresh resets to the FULL duration, not stacking/extending")
	# The original 1s window would have lapsed ~0.25s later; a refreshed window
	# is still active well past that point.
	await get_tree().create_timer(0.5).timeout
	assert_true(_comp.is_invulnerable(), "refreshed window outlasts the original end time")


func test_shield_and_duang_coexist_shield_expiry_keeps_duang() -> void:
	# Arrange: SHIELD (short) + a 3s duang window (DuangParryComponent source).
	_cfg_shield_sec(0.2)
	PowerupDirector.apply_pickup(PickupConfigScript.PickupKind.SHIELD)
	_comp.add_invulnerability(3000, &"duang")
	# Act
	await get_tree().create_timer(0.35).timeout
	# Assert
	assert_false(_comp.has_invulnerability_source(&"powerup_shield"), "shield window lapsed")
	assert_true(_comp.has_invulnerability_source(&"duang"), "duang i-frames untouched by shield expiry")
	assert_true(_comp.is_invulnerable(), "any active source still grants invulnerability")


func test_star_pickup_no_longer_grants_cap_shield() -> void:
	# Combat Loop v2 (edge case 1): LV3 ⭐ refreshes the energy hold instead of
	# converting to a shield; it must not touch a running powerup_shield either.
	_cfg_shield_sec(6.0)
	PowerupDirector.apply_pickup(PickupConfigScript.PickupKind.SHIELD)
	var shield_remaining: int = _comp.get_invulnerability_remaining_ms(&"powerup_shield")
	# Act: pick up STAR at max level.
	PowerupDirector.test_set_star_level(3)
	watch_signals(PowerupDirector)
	PowerupDirector.apply_pickup(PickupConfigScript.PickupKind.STAR)
	# Assert
	assert_true(_comp.has_invulnerability_source(&"powerup_shield"))
	assert_false(_comp.has_invulnerability_source(&"powerup_star_cap"),
		"⭐ fills energy now — no powerup_star_cap window")
	assert_signal_emitted(PowerupDirector, "star_pickup_collected",
		"Arena forwards this to the CombatLoop energy fill")
	assert_almost_eq(
		float(_comp.get_invulnerability_remaining_ms(&"powerup_shield")), float(shield_remaining), 200.0,
		"the running 6s shield is NOT reset/shortened by the star pickup")


# --- AC-5: reset clears the player's shield sources ---------------------------

func test_reset_all_clears_player_shield_sources() -> void:
	# Arrange: SHIELD gives one live source; the legacy cap source has no
	# producer in v2, so inject it directly to keep the teardown contract covered.
	PowerupDirector.apply_pickup(PickupConfigScript.PickupKind.SHIELD)
	_comp.add_invulnerability(3000, PowerupDirector.SOURCE_STAR_CAP)
	assert_true(_comp.is_invulnerable())
	# Act
	PowerupDirector.reset_all()
	# Assert
	assert_false(_comp.has_invulnerability_source(&"powerup_shield"),
		"AC-5: powerup_shield stripped on reset/return-to-menu")
	assert_false(_comp.has_invulnerability_source(&"powerup_star_cap"),
		"AC-5: legacy powerup_star_cap stripped on reset/return-to-menu")
	assert_false(_comp.is_invulnerable())
