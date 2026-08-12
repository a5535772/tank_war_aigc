extends Node2D

## Phase-2 playable combat spike — main gun vs a red turret.
##
## A throwaway dev scene that wires the production spine together end to end so
## the validated vertical-slice feel can be played through src/ code:
##   Tank (movement #1 + DamageableComponent2D #12 + MainWeapon #2)
##   Resources economy (#13, +1000 frame-end settlement)
##   RedTurret enemy firing parriable rounds back
##   CombatEventBus damage_resolved -> entity_died -> energy gain, all real.
##
## Controls (same as InputReader): WASD move, mouse aim, LMB fire, SPACE duang,
## R reset. Watch HP / ammo / energy / stock in the top-left; killing a turret
## grants energy, parrying its round grants +70 and an 85ms full freeze, taking
## damage reduces HP, dying retains min(energy, 20) per CR-7.

const TANK_SCENE := preload("res://src/gameplay/tank/tank.tscn")
const TURRET_SCENE := preload("res://src/gameplay/enemies/red_turret.tscn")
# Purchased licensed SFX (aigei.com) — proprietary, private-repo only. Reused
# AudioStreamPlayer so play() restarts/cuts any lingering tail on rapid parries.
const DUANG_SFX := preload("res://assets/audio/duang_parry.mp3")
# Purchased licensed SFX (aigei.com) — proprietary, private-repo only.
const LASER_SFX := preload("res://assets/audio/laser_biu.mp3")
# Purchased licensed SFX (aigei.com) - proprietary, private-repo only.
const FIRE_SFX := preload("res://assets/audio/fire.mp3")

var _tank: Node2D
var _damageable: DamageableComponent2D
var _weapon: MainWeapon
var _duang: DuangParryComponent
var _laser: LaserWeaponComponent
var _turret_parent: Node2D
var _hud: Label
var _banner: Label
var _sfx: AudioStreamPlayer
var _laser_sfx: AudioStreamPlayer
var _gun_sfx: AudioStreamPlayer
var _kill_count: int = 0
var _player_slot: int = 0
var _duang_state: int = 0
var _laser_ready: bool = false


func _ready() -> void:
	# Dark backdrop (viewport space around the origin).
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.07, 0.10)
	bg.size = Vector2(1920, 1080)
	bg.position = Vector2(-960, -540)
	bg.z_index = -100
	add_child(bg)

	# Faint concentric distance rings (the 150px close-range threshold etc.).
	_draw_arena_cues()

	_turret_parent = Node2D.new()
	_turret_parent.name = "Turrets"
	add_child(_turret_parent)

	# Tank's @onready children (DamageableComponent2D, MainWeapon) need a frame
	# to resolve, so await the spawn before wiring references/signal handlers.
	await _spawn_tank()
	_spawn_turrets()

	# Camera follows the tank.
	var cam := Camera2D.new()
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 8.0
	_tank.add_child(cam)
	cam.make_current()

	# HUD (screen-space via a CanvasLayer so it doesn't move with the world).
	var hud_layer := CanvasLayer.new()
	add_child(hud_layer)
	_hud = Label.new()
	_hud.position = Vector2(24, 20)
	_hud.add_theme_font_size_override("font_size", 22)
	_hud.add_theme_color_override("font_color", Color.WHITE)
	hud_layer.add_child(_hud)

	_banner = Label.new()
	_banner.position = Vector2(24, 64)
	_banner.add_theme_font_size_override("font_size", 16)
	_banner.add_theme_color_override("font_color", Color(1, 0.8, 0.4))
	hud_layer.add_child(_banner)

	# Reused SFX player (play() restarts the clang and cuts any silent tail).
	_sfx = AudioStreamPlayer.new()
	_sfx.stream = DUANG_SFX
	_sfx.bus = "Master"
	_sfx.volume_db = linear_to_db(0.6)  # -40% per playtest feedback
	add_child(_sfx)

	# Laser SFX player (separate so it doesn't cut duang clang).
	_laser_sfx = AudioStreamPlayer.new()
	_laser_sfx.stream = LASER_SFX
	_laser_sfx.bus = "Master"
	add_child(_laser_sfx)

	# Main-gun SFX (purchased licensed asset).
	_gun_sfx = AudioStreamPlayer.new()
	_gun_sfx.stream = FIRE_SFX
	_gun_sfx.bus = "Master"
	add_child(_gun_sfx)

	# Wire economy/feedback signals for the HUD and kill counter.
	Resources.register_player(_player_slot)
	Resources.energy_gained.connect(_on_energy_gained)
	CombatEventBus.combat_entity_died.connect(_on_entity_died)
	_damageable.health_changed.connect(_on_health_changed)
	_damageable.entity_died.connect(_on_tank_died)
	if _weapon != null:
		_weapon.fired.connect(_on_gun_fired)
	if _duang != null:
		_duang.debug_draw = true
		_duang.parry_succeeded.connect(_on_parry_succeeded)
		_duang.parry_missed.connect(_on_parry_missed)
		_duang.parry_no_energy.connect(_on_parry_no_energy)
		_duang.state_changed.connect(_on_duang_state_changed)
	if _laser != null:
		_laser.laser_fired.connect(_on_laser_fired)
		_laser.insufficient_energy.connect(_on_laser_insufficient)
		_laser.laser_ready_changed.connect(_on_laser_ready_changed)

	InputReader.register_aim_source(_tank)
	print("[combat_spike] ready — WASD move, mouse aim, LMB fire, RMB laser, SPACE duang, R reset")


func _process(_delta: float) -> void:
	if _tank == null or not is_instance_valid(_tank):
		return
	var hp: int = _damageable.current_health if _damageable != null else 0
	var ammo: int = _weapon.get_ammo() if _weapon != null else 0
	var ammo_max: int = _weapon.get_ammo_max() if _weapon != null else 0
	var energy: int = Resources.get_current_energy(_player_slot)
	var combo: int = Resources.get_combo_count(_player_slot)
	var stock_str := "READY"
	if _duang != null:
		stock_str = "stock:1" if _duang.get_free_stock() > 0 else \
			"recharge %d%%" % int(_duang.get_stock_recharge_progress() * 100.0)
	var laser_str := "LASER READY" if _laser_ready else "charging"
	_hud.text = "HP %d/100   Ammo %d/%d   Energy %d/100 (cap 150)   Combo x%d   Kills %d   Duang[%s] %s   %s" % [
		hp, ammo, ammo_max, energy, combo, _kill_count, _state_label(), stock_str, laser_str]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		get_tree().reload_current_scene()


# ---------------------------------------------------------------------------

func _spawn_tank() -> void:
	_tank = TANK_SCENE.instantiate() as Node2D
	(_tank as Tank).player_slot = _player_slot
	add_child(_tank)
	# Wait one frame so the tank's @onready children are set.
	await get_tree().process_frame
	_damageable = _tank.get_node_or_null("DamageableComponent2D") as DamageableComponent2D
	_weapon = _tank.get_node_or_null("MainWeapon") as MainWeapon
	_duang = _tank.get_node_or_null("DuangParryComponent") as DuangParryComponent
	_laser = _tank.get_node_or_null("LaserWeaponComponent") as LaserWeaponComponent


func _spawn_turrets() -> void:
	# A loose spread of turrets so the player has something to shoot at and to
	# shoot back. Spread is intentionally wide to read close vs far kill rewards.
	var spots: Array[Vector2] = [
		Vector2(420, 0),
		Vector2(-380, 220),
		Vector2(260, -300),
		Vector2(-120, -360),
		Vector2(560, 280),
	]
	for spot in spots:
		var turret: RedTurret = TURRET_SCENE.instantiate() as RedTurret
		_turret_parent.add_child(turret)
		turret.global_position = spot
		turret.died.connect(_on_turret_died)


func _draw_arena_cues() -> void:
	# A couple of faint concentric rings around spawn (distance reference for the
	# 150px close-range kill threshold). Drawn on a drawn Node2D.
	var cues := Node2D.new()
	cues.draw.connect(func() -> void:
		cues.draw_arc(Vector2.ZERO, 150.0, 0.0, TAU, 48, Color(1, 1, 1, 0.10), 1.0)
		cues.draw_arc(Vector2.ZERO, 400.0, 0.0, TAU, 64, Color(1, 1, 1, 0.05), 1.0)
	)
	add_child(cues)


# ---------------------------------------------------------------------------
# Signal handlers

func _on_health_changed(_entity: int, old: int, new: int, _max: int) -> void:
	if new < old:
		_flash_banner("-%d HP" % (old - new))


func _on_energy_gained(_player: int, amount: int, new_energy: int, source: int, _action: int) -> void:
	var label := "energy"
	match source:
		Resources.EnergySource.NORMAL_KILL: label = "KILL +10"
		Resources.EnergySource.CLOSE_RANGE_KILL: label = "CLOSE KILL +20"
		Resources.EnergySource.RAM_KILL: label = "RAM KILL +30"
		Resources.EnergySource.WEAKPOINT_KILL: label = "WEAK KILL +20"
		Resources.EnergySource.NORMAL_DAMAGE: label = "+1"
		Resources.EnergySource.WEAKPOINT_HIT: label = "WEAK HIT +5"
		Resources.EnergySource.DUANG_PARRY: label = "DUANG +70"
	_flash_banner("%s (now %d)" % [label, new_energy])


func _on_entity_died(event: DamageEvent) -> void:
	# Bus-level death (any entity). Player-attributed kills already counted via
	# _on_turret_died below; this is kept for future encounter scoring.
	pass


func _on_turret_died(_turret: RedTurret) -> void:
	_kill_count += 1


func _on_tank_died(_entity: int, _killer: int, _dtype: int, _pos: Vector2) -> void:
	_flash_banner("YOU DIED — retained %d energy — press R" % Resources.get_current_energy(_player_slot))


func _on_parry_succeeded(ids: Array, _pos: Vector2, _action: int) -> void:
	# The 85ms full freeze is requested by the component; restart the purchased
	# clang so it cuts any prior tail and plays through the freeze (AudioServer
	# keeps ticking at time_scale=0).
	if _sfx != null:
		_sfx.play()
	_flash_banner("DUANG! reflected %d (+70)" % ids.size())


func _on_parry_missed(_pos: Vector2) -> void:
	_flash_banner("parry whiff")


func _on_parry_no_energy(_pid: int, vol: float) -> void:
	_flash_banner("NO ENERGY  (vol %d%%)" % int(vol * 100.0))


func _on_duang_state_changed(_old: int, new: int) -> void:
	_duang_state = new


func _on_laser_fired(origin: Vector2, beam_end: Vector2, _action: int) -> void:
	if _laser_sfx != null:
		_laser_sfx.play()
	_flash_banner("LASER!  %.0fpx" % origin.distance_to(beam_end))


func _on_laser_insufficient(_pid: int, current: int, required: int) -> void:
	_flash_banner("LASER: need %d energy (have %d)" % [required, current])


func _on_laser_ready_changed(_pid: int, is_ready: bool) -> void:
	_laser_ready = is_ready
	if is_ready:
		_flash_banner("LASER READY — RMB to fire!")


func _on_gun_fired(_aim: Vector2, _muzzle: Vector2) -> void:
	if _gun_sfx != null:
		_gun_sfx.play()


func _state_label() -> String:
	match _duang_state:
		DuangParryComponent.DuangState.ACTIVE: return "ACTIVE"
		DuangParryComponent.DuangState.SUCCESS: return "SUCCESS"
		DuangParryComponent.DuangState.MISS: return "MISS"
		DuangParryComponent.DuangState.COOLDOWN: return "cooldown"
		DuangParryComponent.DuangState.NO_ENERGY: return "no-energy"
		_: return "ready"


func _flash_banner(text: String) -> void:
	if _banner != null:
		_banner.text = text
