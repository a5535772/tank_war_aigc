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
		[1, 18.0 * 1.12, 0.16 * 0.92, 1.4 * 1.12, 950.0 * 1.05],
		[2, 18.0 * 1.25, 0.16 * 0.85, 1.4 * 1.25, 950.0 * 1.10],
		[3, 18.0 * 1.40, 0.16 * 0.78, 1.4 * 1.40, 950.0 * 1.15],
	]
	# Act / Assert
	for c in cases:
		PowerupDirector.test_set_star_level(c[0])
		assert_almost_eq(_w.get_effective_bullet_damage(), c[1], 0.01, "Lv%d damage" % c[0])
		assert_almost_eq(_w.get_effective_fire_cooldown(), c[2], 0.0001, "Lv%d cooldown" % c[0])
		assert_almost_eq(_w.get_effective_ammo_regen_per_sec(), c[3], 0.01, "Lv%d regen" % c[0])
		assert_almost_eq(_w.get_effective_bullet_speed(), c[4], 0.1, "Lv%d speed" % c[0])


# --- AC-28 / edge case 16: live per-frame regen query ------------------------

func test_ammo_regen_queries_star_level_live_every_frame() -> void:
	# Arrange: one round missing.
	_w._ammo = _w.get_ammo_max() - 1
	# Lv0 regen interval = 1/1.4 ≈ 0.714s — 0.6s banked is not enough.
	_w._physics_process(0.6)
	assert_eq(_w.get_ammo(), _w.get_ammo_max() - 1, "no regen yet at Lv0 rate")
	# Act: level to 3 mid-regen → interval = 1/(1.4×1.40) ≈ 0.510s. The 0.6s
	# already banked now exceeds it; a single tiny tick must regen immediately,
	# proving the rate is re-queried live and banked progress is not reset.
	PowerupDirector.test_set_star_level(3)
	_w._physics_process(0.01)
	# Assert
	assert_eq(_w.get_ammo(), _w.get_ammo_max(),
		"regen uses the new star rate live; banked progress kept")


func test_fire_cooldown_at_star_zero_uses_base_interval() -> void:
	# AC-2 cooldown half: effective cooldown is what _try_fire stamps.
	PowerupDirector.test_set_star_level(0)
	assert_almost_eq(_w.get_effective_fire_cooldown(), 0.16, 0.0001)
