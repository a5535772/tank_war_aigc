class_name MainWeapon
extends Node

## Main-gun controller mounted on the player Tank (Primary Weapon #2).
##
## Reads InputReader's fire_primary edge at default priority (0, AFTER InputReader
## at -100 publishes the frame), manages the regenerating magazine and fire
## cooldown, and spawns Bullets from the turret tip. All values come from
## MainGunConfig. The weapon allocates one action_id per shot via the
## CombatEventBus so Resources can attribute the hit and any resulting kill.
##
## Phase-2 scope: hold-to-fire with the cooldown gating rate; charge/charge-weapon
## input is reserved for phase 4.

## Emitted when a round is actually fired (cooldown/ammo passed, bullet spawned).
## aim_dir is the normalized shot direction; muzzle is the world-space spawn point.
signal fired(aim_dir: Vector2, muzzle: Vector2)

const BULLET_SCENE := preload("res://src/gameplay/weapons/bullet.tscn")

@export var player_slot: int = 0

var _config: MainGunConfig = null
var _ammo: int = 6
var _cooldown: float = 0.0
var _regen_accum: float = 0.0
var _tank: Node2D = null


func _ready() -> void:
	_tank = get_parent()
	var cfg: BaseConfig = ConfigCatalog.get_typed(&"main_gun", MainGunConfig)
	if cfg != null and cfg is MainGunConfig:
		_config = cfg as MainGunConfig
	else:
		push_warning("MainWeapon: 'main_gun' config not found; using defaults")
		_config = MainGunConfig.new()
	_ammo = _config.ammo_max


func _physics_process(delta: float) -> void:
	if _config == null:
		return
	_cooldown = max(0.0, _cooldown - delta)

	# Regen one round per 1/effective_regen_per_sec seconds. The star
	# multiplier is re-queried every frame (edge case 16: a mid-regen level-up
	# speeds up the next round immediately without resetting banked progress).
	if _ammo < _config.ammo_max:
		_regen_accum += delta
		var interval: float = 1.0 / get_effective_ammo_regen_per_sec()
		if _regen_accum >= interval:
			_regen_accum = 0.0
			_ammo = mini(_ammo + 1, _config.ammo_max)

	var frame: PlayerInputFrame = InputReader.get_frame(player_slot)
	if frame == null:
		return
	var fire_btn: ButtonState = frame.buttons.get(InputReader.ACT_FIRE, null)
	if fire_btn != null and fire_btn.pressed and not _input_suppressed() \
			and not _fire_claimed_by_skill():
		_try_fire(frame.aim_direction if frame.has_aim else _tank_forward())


## Combat Loop v2 (GDD §3.1): charging and the level-up action lock forbid
## firing. The loop lives on the Tank; unit tests without a Tank never suppress.
func _input_suppressed() -> bool:
	if _tank is Tank:
		var loop: CombatLoop = (_tank as Tank).combat_loop
		return loop != null and loop.is_input_suppressed()
	return false


## A skill fired on this attack press; the normal shot must not also fire.
func _fire_claimed_by_skill() -> bool:
	if _tank is Tank:
		var loop: CombatLoop = (_tank as Tank).combat_loop
		return loop != null and loop.is_fire_claimed_for_skill()
	return false


## Current ammo (HUD/debug).
func get_ammo() -> int:
	return _ammo


func get_ammo_max() -> int:
	return _config.ammo_max if _config != null else 6


## Test seam: inject config directly.
func test_set_config(config: MainGunConfig) -> void:
	_config = config
	_ammo = config.ammo_max


# --- Star-multiplier effective values (#6 F-1) ------------------------------
# Read live from PowerupDirector at use time; the shared MainGunConfig
# resource is never mutated (GDD rule 12 / AC-6).

## Effective per-bullet damage = base × star bullet_damage multiplier.
func get_effective_bullet_damage() -> float:
	return _config.bullet_damage * _star_mult(PickupConfig.Axis.BULLET_DAMAGE)


## Effective bullet speed in px/s = base × star bullet_speed multiplier.
func get_effective_bullet_speed() -> float:
	return _config.bullet_speed * _star_mult(PickupConfig.Axis.BULLET_SPEED)


## Effective fire interval in seconds = base × star fire_cooldown multiplier
## (<1 = faster; stamped as the per-shot cooldown).
func get_effective_fire_cooldown() -> float:
	return _config.fire_cooldown * _star_mult(PickupConfig.Axis.FIRE_COOLDOWN)


## Effective ammo regen rate in rounds/sec = base × star ammo_regen multiplier.
func get_effective_ammo_regen_per_sec() -> float:
	return _config.ammo_regen_per_sec * _star_mult(PickupConfig.Axis.AMMO_REGEN_PER_SEC)


func _star_mult(axis: int) -> float:
	return PowerupDirector.get_star_multiplier(axis)


func _try_fire(aim_dir: Vector2) -> void:
	if _cooldown > 0.0 or _ammo <= 0 or _tank == null:
		return
	_cooldown = get_effective_fire_cooldown()
	_ammo -= 1
	_regen_accum = 0.0

	var dir: Vector2 = aim_dir if aim_dir.length_squared() > 0.001 else Vector2.RIGHT
	var muzzle: Vector2 = _tank.global_position + dir * _config.muzzle_offset
	var inherited: Vector2 = Vector2.ZERO
	if _tank is CharacterBody2D:
		inherited = (_tank as CharacterBody2D).velocity * _config.inherit_velocity_ratio

	var bullet: Bullet = BULLET_SCENE.instantiate() as Bullet
	get_tree().current_scene.add_child(bullet)
	bullet.global_position = muzzle
	# Player slot is a stable index; the tank exposes get_player_index().
	var firer_player_id: int = player_slot
	if _tank.has_method("get_player_index"):
		firer_player_id = int(_tank.get_player_index())
	bullet.configure(
		dir,
		get_effective_bullet_speed(),
		get_effective_bullet_damage(),
		_tank,
		firer_player_id,
		CombatEventBus.allocate_action_id(),
		_config.weapon_type,
		_config.feedback_profile,
		false,
		_config.bullet_lifetime
	)
	# Apply inherited shooter velocity (tangential; matches prototype feel).
	bullet.set_meta("inherit_velocity", inherited)
	bullet._velocity += inherited
	# FEEL-07 (ADR-0022 fire channel): speed reads through a short ghost trail.
	Feel.bullet_trail(bullet, PowerupDirector.get_star_level())
	fired.emit(dir, muzzle)


## Combat Loop v2 skill projectile (GDD §3.3): spawns through the normal Bullet
## pipeline but consumes NO ammo and bypasses the main-gun cooldown. Lifetime is
## caller-driven (八方 uses range/speed; 扇火 uses the main gun's lifetime).
func fire_skill_shot(direction: Vector2, speed: float, lifetime: float,
		damage: float) -> Bullet:
	if _tank == null or not is_instance_valid(_tank) or _config == null:
		return null
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return null
	var dir: Vector2 = direction.normalized() if direction.length_squared() > 0.001 \
		else Vector2.RIGHT
	var muzzle: Vector2 = _tank.global_position + dir * _config.muzzle_offset
	var firer_player_id: int = player_slot
	if _tank.has_method("get_player_index"):
		firer_player_id = int(_tank.get_player_index())
	var bullet: Bullet = BULLET_SCENE.instantiate() as Bullet
	tree.current_scene.add_child(bullet)
	bullet.global_position = muzzle
	bullet.configure(dir, speed, damage, _tank, firer_player_id,
		CombatEventBus.allocate_action_id(), _config.weapon_type,
		_config.feedback_profile, false, lifetime)
	Feel.bullet_trail(bullet, PowerupDirector.get_star_level())
	return bullet


## Main-gun bullet lifetime (扇火 reuses it; GDD §3.3).
func get_bullet_lifetime() -> float:
	return _config.bullet_lifetime if _config != null else 1.6


func _tank_forward() -> Vector2:
	if _tank is Tank:
		return (_tank as Tank).turret_dir
	return Vector2.RIGHT
