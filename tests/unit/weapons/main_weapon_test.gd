extends "res://tests/mocks/isolated_gut_test.gd"

## Unit tests for MainWeapon star-multiplier wiring (#6 power-ups, M2 story 2).
##
## AC-2 / AC-6 / AC-28 (weapon axes): effective damage / cooldown / regen /
## bullet-speed are read LIVE from PowerupDirector.get_star_multiplier at use
## time — the shared MainGunConfig resource is never mutated (AC-6), and the
## regen rate is re-queried every physics frame so a mid-regen level-up speeds
## up the next round immediately without resetting banked progress (edge
## case 16).

const MainWeaponScript := preload("res://src/gameplay/weapons/main_weapon.gd")
const MainGunConfigScript := preload("res://src/gameplay/weapons/main_gun_config.gd")

var _root: Node2D
var _w = null


func before_each() -> void:
	super()
	_root = Node2D.new()
	add_child(_root)
	_w = MainWeaponScript.new()
	_root.add_child(_w)
	_w.test_set_config(MainGunConfigScript.new())
	PowerupDirector.test_set_star_level(0)


func after_each() -> void:
	PowerupDirector.test_set_star_level(0)
	if is_instance_valid(_root):
		_root.free()
	super()


# --- AC-2: Lv0 identity (M1 zero regression) ---------------------------------

func test_effective_values_at_star_zero_equal_config_base() -> void:
	# Arrange / Act / Assert: every axis at Lv0 multiplies by 1.0.
	assert_almost_eq(_w.get_effective_bullet_damage(), 18.0, 0.001)
	assert_almost_eq(_w.get_effective_bullet_speed(), 950.0, 0.001)
	assert_almost_eq(_w.get_effective_fire_cooldown(), 0.16, 0.0001)
	assert_almost_eq(_w.get_effective_ammo_regen_per_sec(), 1.4, 0.001)


# --- AC-6: shared config instance never mutated ------------------------------

func test_shared_config_instance_not_mutated_by_star_level() -> void:
	# Arrange
	var cfg := MainGunConfigScript.new()
	_w.test_set_config(cfg)
	# Act: max star level, touch every effective getter.
	PowerupDirector.test_set_star_level(3)
	_w.get_effective_bullet_damage()
	_w.get_effective_bullet_speed()
	_w.get_effective_fire_cooldown()
	_w.get_effective_ammo_regen_per_sec()
	# Assert: the ConfigCatalog-shared resource keeps its base values.
	assert_eq(cfg.bullet_damage, 18.0)
	assert_eq(cfg.bullet_speed, 950.0)
	assert_almost_eq(cfg.fire_cooldown, 0.16, 0.0001)
	assert_almost_eq(cfg.ammo_regen_per_sec, 1.4, 0.001)


# --- F-1 table wiring across levels ------------------------------------------

func test_effective_values_match_f1_at_each_star_level() -> void:
	# Arrange: [level, damage, cooldown, regen, speed] per F-1.
	var cases := [
		# 2026-11-30 table: damage 20/24/30, cooldown 0.9/0.8/0.7×,
		# regen flat, speed 1000/1050/1100.
		[1, 20.0, 0.16 * 0.90, 1.4, 1000.0],
		[2, 24.0, 0.16 * 0.80, 1.4, 1050.0],
		[3, 30.0, 0.16 * 0.70, 1.4, 1100.0],
	]
	# Act / Assert
	for c in cases:
		PowerupDirector.test_set_star_level(c[0])
		assert_almost_eq(_w.get_effective_bullet_damage(), c[1], 0.01, "Lv%d damage" % c[0])
		assert_almost_eq(_w.get_effective_fire_cooldown(), c[2], 0.0001, "Lv%d cooldown" % c[0])
		assert_almost_eq(_w.get_effective_ammo_regen_per_sec(), c[3], 0.01, "Lv%d regen" % c[0])
		assert_almost_eq(_w.get_effective_bullet_speed(), c[4], 0.1, "Lv%d speed" % c[0])


# --- AC-28 / edge case 16: live per-frame regen query ------------------------

func test_ammo_regen_rate_is_flat_across_star_levels() -> void:
	# Arrange: one round missing; flat regen interval = 1/1.4 ≈ 0.714 s.
	_w._ammo = _w.get_ammo_max() - 1
	_w._physics_process(0.6)
	assert_eq(_w.get_ammo(), _w.get_ammo_max() - 1, "no regen yet at flat rate")
	# Act: level to 3 — the 2026-11-30 table keeps the regen multiplier at 1.00×,
	# so banking the remaining 0.12 s must complete the round.
	PowerupDirector.test_set_star_level(3)
	_w._physics_process(0.12)
	# Assert
	assert_eq(_w.get_ammo(), _w.get_ammo_max(),
		"regen uses the base rate at every star level; banked progress kept")


func test_fire_cooldown_at_star_zero_uses_base_interval() -> void:
	# AC-2 cooldown half: effective cooldown is what _try_fire stamps.
	PowerupDirector.test_set_star_level(0)
	assert_almost_eq(_w.get_effective_fire_cooldown(), 0.16, 0.0001)
