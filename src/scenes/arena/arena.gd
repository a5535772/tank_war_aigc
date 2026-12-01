class_name Arena
extends Node2D

## Minimal playable level — one arena, one wave of red turrets.
##
## This absorbs the throwaway combat_spike and grows it into a real scene:
##   Tank (movement #1 + DamageableComponent2D #12 + MainWeapon #2 + Duang #4
##         + Charged Laser #3) vs a spread of RedTurrets (#11) + barrel chain
##         explosives (#5 / ADR-0013), all on the production event spine.
##
## Spawn positions are authored as Marker2D children of "SpawnPoints" in the
## .tscn (no hardcoded spawn arrays). Win = every turret destroyed; lose = tank
## HP reaches 0. R restarts, Esc returns to the menu (both via GameDirector).
##
## All the screen-shake / flash / debris / explosion-VFX / SFX wiring from the
## validated vertical slice lives here until a dedicated VFX (#24) / Audio (#23)
## system lands — the components stay UI/sfx-agnostic, this scene glues feel.
##
## Controls: WASD move, mouse aim, LMB fire, RMB laser, SPACE duang, R restart,
## Esc menu.

const TANK_SCENE := preload("res://src/gameplay/tank/tank.tscn")
const TURRET_SCENE := preload("res://src/gameplay/enemies/red_turret.tscn")
const ENEMY_TANK_SCENE := preload("res://src/gameplay/enemies/enemy_tank.tscn")
const BOMBER_SCENE := preload("res://src/gameplay/enemies/bomber.tscn")
const HUD_SCENE := preload("res://src/scenes/ui/hud.tscn")
const PICKUP_SCENE := preload("res://src/gameplay/powerups/pickup.tscn")
const ExplosiveComponent = preload("res://src/gameplay/explosions/explosive_component.gd")
const ExplosionEvent = preload("res://src/gameplay/explosions/explosion_event.gd")
# Purchased licensed SFX (aigei.com) — proprietary, private-repo only. Reused
# AudioStreamPlayer so play() restarts/cuts any lingering tail on rapid parries.
const DUANG_SFX := preload("res://assets/audio/duang_parry.mp3")
# Purchased licensed SFX (aigei.com) — proprietary, private-repo only.
const LASER_SFX := preload("res://assets/audio/laser_biu.mp3")
# Purchased licensed SFX (aigei.com) - proprietary, private-repo only.
const FIRE_SFX := preload("res://assets/audio/fire.mp3")
# BGM is owned by the MusicManager autoload (cross-fade on GameDirector state
# changes); scenes must not create their own music players.

# --- Feedback tuning (carried verbatim from the validated vertical slice) ---
# Camera shake / hit-stop / transient particles are owned by Feel -> Juicee
# (ADR-0021). Only the arena's own screen tint and parry ring stay native.
# Tank-blue parry flash (matches tankBody_blue / bulletBlue1), so the clang
# reads as the player's own color reflecting fire instead of gold-on-sand.
const C_PARRY := Color("#5BB8FF")
const C_ENEMY := Color("#FF5A3C")
const C_FAIL := Color(1.0, 0.3, 0.3)
const C_EXPL_CORE := Color("#FFE680")
const C_EXPL_MID := Color("#FF8A1A")
const C_EXPL_EDGE := Color("#C82E0E")
const KNOCKBACK_FORCE_HIT := 2200.0
const KNOCKBACK_DURATION_MS := 100
# Delay between the winning/killing blow and the result overlay, so the final
# explosion / death VFX and hit-stop can play out.
const END_DELAY_SEC := 1.3

var _tank: Node2D
var _damageable: DamageableComponent2D
var _damage_config: DamageConfig
var _weapon: MainWeapon
var _duang: DuangParryComponent
var _laser: LaserWeaponComponent
var _enemy_parent: Node2D
var _wave_manager: WaveManager
var _vfx: BattleVfx
var _hud: HUD
## Combat Loop v2 (LOOP-01): per-player energy/level driver + its graybox HUD.
var _combat_loop: CombatLoop
var _combat_hud: CombatLoopHUD
var _sfx: AudioStreamPlayer
var _laser_sfx: AudioStreamPlayer
var _gun_sfx: AudioStreamPlayer
var _enemy_gun_sfx: AudioStreamPlayer
var _engine_sfx: AudioStreamPlayer
var _boom_stream: AudioStreamWAV
var _hit_sfx: AudioStreamPlayer
var _hit_stream: AudioStreamWAV
var _ding_sfx: AudioStreamPlayer
var _feel_config: FeelConfig

# 疾影 (LOOP-02) performance state. `_blink_debug` mirrors CombatLoop's
# geometry so the F4 overlay can draw it even while no skill is cast.
var _blink_debug_panel: BlinkDebugPanel = null
var _blink_debug: Dictionary = {}
## One settle beat per performance: four same-frame hits must not stack shakes.
var _blink_settle_played: bool = false
var _blink_settle_hits: int = 0
var _blink_settle_damage: float = 0.0

var _player_slot: int = 0
var _kill_count: int = 0
var _enemies_remaining: int = 0
var _duang_state: int = 0
var _laser_ready: bool = false
var _wave_spawn_points: Array[Vector2] = []

# Pickup placement (#14): the Director decides kind/timing via signals; the
# Arena owns the nodes and the physics-space placement (rule 18-19, ADR-0016).
var _pickup_planner := PickupSpawnPlanner.new()
var _pickup_rng := RandomNumberGenerator.new()

# The level this arena instance is playing, injected by GameDirector.
var _level: LevelDefinition

# Run outcome state.
var _ending: bool = false
var _end_timer: float = 0.0
var _run_over: bool = false
var _won: bool = false
# When a non-final level is cleared, _end_timer counts down the "AREA CLEARED"
# beat, then GameDirector.advance_to_next_level() reloads into the next level.
var _advancing: bool = false

# Impact feedback. Camera offset (shake) is owned by Juicee; the arena only
# follows the tank and owns the screen tint / parry ring.
var _camera: Camera2D
var _flash_rect: ColorRect
var _flash_color: Color = Color(1, 1, 1, 0)
# Crosshair (world-space reticle). Pulse decays in _process.
var _crosshair_pulse: float = 0.0
var _mouse_screen: Vector2 = Vector2.ZERO
var _debris: Array = []
var _explosions: Array = []
var _parry_rings: Array = []


# Playable rectangle half-extents — must match ArenaFloor.bounds_half.
const FLOOR_HALF := Vector2(1216, 832)
const CAM_ZOOM := 1.1

## F1 live tuning panel (FEEL-04). Debug builds with a window only.
const FEEL_TUNER_SCENE := preload("res://src/tools/feel_tuner.tscn")
## F2 audio bus panel (Music / SFX volume + mute). Same debug-only gating.
const AUDIO_TUNER_SCENE := preload("res://src/tools/audio_tuner.tscn")
const DUMMY_SCENE := preload("res://src/gameplay/enemies/dummy_target.tscn")
## F3 bench panel (BENCH-01). Same debug-only gating; bench mode only.
const BENCH_PANEL_SCENE := preload("res://src/tools/bench_panel.tscn")
const BENCH_RESPAWN_SEC := 0.6

var _floor: ArenaFloor
var _bench_dummy: DummyTarget = null

func _ready() -> void:
	randomize()
	# Show the system cursor alongside the in-world reticle. The cursor is no
	# longer captured; the InputReader clears held keys on focus loss so the
	# tank can't get stuck walking if the cursor drifts out of the window.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# Out-of-bounds ground. Stretch aspect is "expand", so a maximized window wider
	# than 16:9 shows more world; when the camera clamps at a floor edge that extra
	# view would otherwise read as a black bar. Fill it with the sand tile color
	# (sampled #E6D3A8) and oversize it well past the camera's worst-case reach.
	var bg := ColorRect.new()
	bg.color = Color(0.902, 0.827, 0.659)
	bg.size = Vector2(8192, 8192)
	bg.position = Vector2(-4096, -4096)
	bg.z_index = -200
	add_child(bg)

	_floor = ArenaFloor.new()
	add_child(_floor)

	_vfx = BattleVfx.new()
	add_child(_vfx)

	_enemy_parent = Node2D.new()
	_enemy_parent.name = "Enemies"
	add_child(_enemy_parent)

	# Tank's @onready children need a frame to resolve.
	await _spawn_tank()
	_spawn_from_markers()

	# Camera follows the tank via manual lerp (NOT engine position_smoothing,
	# which smooths the shake offset too and made hits mushy). Lerp (follow) and
	# offset (shake) stay independent channels.
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.global_position = _tank.global_position
	_camera.zoom = Vector2(CAM_ZOOM, CAM_ZOOM)
	# Clamp the camera center to the floor bounds so the void never shows.
	_camera.limit_left = int(-FLOOR_HALF.x)
	_camera.limit_right = int(FLOOR_HALF.x)
	_camera.limit_top = int(-FLOOR_HALF.y)
	_camera.limit_bottom = int(FLOOR_HALF.y)
	_camera.limit_smoothed = true
	_camera.make_current()

	_build_feedback()
	_setup_combat_loop()
	_damage_config = ConfigCatalog.get_typed(&"damage", DamageConfig) as DamageConfig
	if _damage_config == null:
		push_warning("[arena] 'damage' config missing; laser hit feedback not exempted")

	_spawn_feel_tuner()
	_spawn_audio_tuner()
	_spawn_blink_debug_panel()

	# Fresh-run economy (Resources is an autoload and survives scene reloads).
	Resources.register_player(_player_slot)
	Resources.reset_player(_player_slot)

	_wire_signals()

	if GameDirector.is_bench_mode():
		# Practice benches reuse the whole arena (camera, HUD, F1/F2, feel layer)
		# but skip campaign waves and win/lose progression.
		_start_bench(GameDirector.get_current_bench())
	else:
		_level = GameDirector.get_current_level()
		if _level == null:
			push_error("[arena] GameDirector has no current level; falling back to menu")
			GameDirector.return_to_menu()
			return
		_sync_hud()
		_start_waves()

	InputReader.register_aim_source(_tank)
	print("[arena] ready — WASD move, mouse aim, LMB fire, RMB laser, SPACE duang, Q charge, W+Q level up, R restart, Esc menu")


func _process(delta: float) -> void:
	_update_vfx(delta)
	_update_run_state(delta)
	if _blink_debug_panel != null and _blink_debug_panel.is_enabled():
		_update_blink_debug_panel()
	if _tank != null and is_instance_valid(_tank):
		_refresh_hud()
		var vel: Vector2 = (_tank as CharacterBody2D).velocity
		var speed: float = vel.length()
		if _vfx != null:
			var heading: float = vel.angle() if vel.length_squared() > 4.0 else _tank.global_rotation
			_vfx.update_tracks(_tank.global_position, heading, speed, delta)
		_update_engine_sound(speed, delta)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_R:
				GameDirector.restart_arena()
			KEY_ESCAPE:
				GameDirector.return_to_menu()


# ---------------------------------------------------------------------------
# Spawn

func _spawn_tank() -> void:
	_tank = TANK_SCENE.instantiate() as Node2D
	(_tank as Tank).player_slot = _player_slot
	var spawn := get_node_or_null("SpawnPoints/TankSpawn")
	if spawn != null:
		_tank.global_position = (spawn as Node2D).global_position
	add_child(_tank)
	await get_tree().process_frame
	_damageable = _tank.get_node_or_null("DamageableComponent2D") as DamageableComponent2D
	_weapon = _tank.get_node_or_null("MainWeapon") as MainWeapon
	_duang = _tank.get_node_or_null("DuangParryComponent") as DuangParryComponent
	_laser = _tank.get_node_or_null("LaserWeaponComponent") as LaserWeaponComponent


func _spawn_from_markers() -> void:
	var points := get_node_or_null("SpawnPoints")
	if points == null:
		push_warning("[arena] SpawnPoints node missing; nothing spawned")
		return
	for child in points.get_children():
		var node := child as Node2D
		if node == null:
			continue
		match child.name:
			"TankSpawn":
				pass  # handled in _spawn_tank
			_:
				if child.name.begins_with("WaveSpawn"):
					_wave_spawn_points.append(node.global_position)
				elif child.name.begins_with("BarrelSpawn"):
					# Benches keep the field clear: only the dummy is a target.
					if not GameDirector.is_bench_mode():
						_spawn_barrel(node.global_position)


func _spawn_turret(pos: Vector2) -> void:
	var turret: RedTurret = TURRET_SCENE.instantiate() as RedTurret
	_enemy_parent.add_child(turret)
	turret.global_position = pos
	turret.died.connect(_on_turret_died)
	turret.fired.connect(_on_turret_fired)
	var dmg := turret.get_node_or_null("DamageableComponent2D") as DamageableComponent2D
	if dmg != null:
		dmg.damage_taken.connect(_on_enemy_damage_taken.bind(turret))
	_enemies_remaining += 1


func _spawn_enemy_tank(pos: Vector2) -> void:
	var tank: EnemyTank = ENEMY_TANK_SCENE.instantiate() as EnemyTank
	_enemy_parent.add_child(tank)
	tank.global_position = pos
	tank.died.connect(_on_enemy_tank_died)
	tank.fired.connect(_on_turret_fired)
	var dmg := tank.get_node_or_null("DamageableComponent2D") as DamageableComponent2D
	if dmg != null:
		dmg.damage_taken.connect(_on_enemy_damage_taken.bind(tank))
	_enemies_remaining += 1


func _spawn_barrel(pos: Vector2) -> void:
	var barrel: ExplosiveComponent = ExplosiveComponent.new()
	barrel.name = "Barrel"
	add_child(barrel)
	barrel.global_position = pos


func _spawn_bomber(pos: Vector2) -> void:
	var bomber: Bomber = BOMBER_SCENE.instantiate() as Bomber
	_enemy_parent.add_child(bomber)
	bomber.global_position = pos
	bomber.died.connect(_on_bomber_died)
	var dmg := bomber.get_node_or_null("DamageableComponent2D") as DamageableComponent2D
	if dmg != null:
		dmg.damage_taken.connect(_on_enemy_damage_taken.bind(bomber))
	_enemies_remaining += 1


## Spawn the wave-3 climax: 18 barrels scattered randomly across the floor (2x
## the old 9-barrel center cluster). Rejection-sampled to stay inside a floor
## margin, clear of the player spawn ring, and not overlapping the existing static
## barrels — so each run reads fresh, and chains still form wherever two barrels
## happen to land within chain_radius.
func _spawn_wave3_barrel_cluster() -> void:
	var count := 18
	var min_spacing := 56.0
	var min_player_dist := 260.0
	# Occupied: static barrels (spawned from markers at arena start) plus each new
	# one as it lands, so nothing overlaps.
	var occupied: Array[Vector2] = []
	for b in get_tree().get_nodes_in_group("explosives"):
		if is_instance_valid(b) and b is ExplosiveComponent:
			occupied.append((b as Node2D).global_position)
	var placed := 0
	var attempts := 0
	var max_attempts := count * 60
	while placed < count and attempts < max_attempts:
		attempts += 1
		var pos := Vector2(randf_range(-1100.0, 1100.0), randf_range(-720.0, 720.0))
		if pos.length() < min_player_dist:
			continue
		var too_close := false
		for p in occupied:
			if pos.distance_to(p) < min_spacing:
				too_close = true
				break
		if too_close:
			continue
		occupied.append(pos)
		placed += 1
		_spawn_barrel(pos)


# ---------------------------------------------------------------------------
# Wave system

## Wave composition comes from the injected [LevelDefinition] (.tres under
## res://config/levels/), never hardcoded here. The level's final wave may also
## enable the scattered barrel-cluster climax (see LevelDefinition).
func _start_waves() -> void:
	if _level == null:
		push_error("[arena] no LevelDefinition injected; cannot start waves")
		return
	_wave_manager = WaveManager.new()
	_wave_manager.name = "WaveManager"
	add_child(_wave_manager)
	_wave_manager.wave_started.connect(_on_wave_started)
	_wave_manager.wave_completed.connect(_on_wave_completed)
	_wave_manager.spawn_requested.connect(_on_spawn_requested)
	_wave_manager.setup(_level.waves, _wave_spawn_points)
	_wave_manager.start()


## Show the level title + subtitle for the first wave's pre-wave beat.
func _show_level_intro(first_wave: WaveDefinition) -> void:
	var duration: float = first_wave.pre_wave_delay + 0.6 if first_wave != null else 2.5
	var title: String = _level.display_name if _level.display_name != "" else "LEVEL"
	_hud.show_wave_banner(
		title,
		_level.subtitle,
		duration,
		false,
	)


func _on_wave_started(idx: int, total: int) -> void:
	_hud.set_wave(idx + 1, total)
	var def: WaveDefinition = _wave_manager.get_wave_definition(idx)
	# The first wave leads with the level-intro banner (name + subtitle) instead
	# of a generic wave warning, so each level reads as a distinct campaign beat.
	if idx == 0:
		_show_level_intro(def)
		return
	# Banner outlives the pre-wave pause slightly so it fades as enemies walk in.
	var duration: float = def.pre_wave_delay + 0.6 if def != null else 2.5
	_hud.show_wave_banner(
		"WAVE  %d / %d" % [idx + 1, total],
		def.preview_hint if def != null else "",
		duration,
		idx == total - 1,
	)
	# Final-wave climax: a barrel cluster for bombers to be kited into, if the
	# level enables it.
	if idx == total - 1 and _level != null and _level.barrel_cluster_on_final_wave:
		_spawn_wave3_barrel_cluster()


func _on_spawn_requested(enemy_type: StringName, pos: Vector2) -> void:
	match enemy_type:
		&"turret":
			_spawn_turret(pos)
		&"tank":
			_spawn_enemy_tank(pos)
		&"bomber":
			_spawn_bomber(pos)


# ---------------------------------------------------------------------------
# Build / wire

## FEEL-04: spawn the F1 tuning panel in debug builds with a real window.
## Headless (GUT) runs and exported release builds skip it entirely.
func _spawn_feel_tuner() -> void:
	if not OS.is_debug_build():
		return
	if DisplayServer.get_name() == "headless":
		return
	add_child(FEEL_TUNER_SCENE.instantiate())


## F2 panel: same debug/headless gate as the F1 panel.
func _spawn_audio_tuner() -> void:
	if not OS.is_debug_build():
		return
	if DisplayServer.get_name() == "headless":
		return
	add_child(AUDIO_TUNER_SCENE.instantiate())


## F4 疾影 debug overlay: same debug/headless gate as the other panels.
func _spawn_blink_debug_panel() -> void:
	if not OS.is_debug_build():
		return
	if DisplayServer.get_name() == "headless":
		return
	_blink_debug_panel = BlinkDebugPanel.new()
	_blink_debug_panel.name = "BlinkDebugPanel"
	add_child(_blink_debug_panel)


func _build_feedback() -> void:
	# HUD (its own CanvasLayer).
	_hud = HUD_SCENE.instantiate() as HUD
	add_child(_hud)

	# Full-screen flash overlay on its own layer.
	var flash_layer := CanvasLayer.new()
	add_child(flash_layer)
	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.color = Color(0, 0, 0, 0)
	flash_layer.add_child(_flash_rect)

	_sfx = AudioStreamPlayer.new()
	_sfx.stream = DUANG_SFX
	_sfx.bus = String(AudioRack.SFX_BUS)
	_sfx.volume_db = linear_to_db(0.6)
	add_child(_sfx)

	_laser_sfx = AudioStreamPlayer.new()
	_laser_sfx.stream = LASER_SFX
	_laser_sfx.bus = String(AudioRack.SFX_BUS)
	add_child(_laser_sfx)

	_gun_sfx = AudioStreamPlayer.new()
	_gun_sfx.stream = FIRE_SFX
	_gun_sfx.bus = String(AudioRack.SFX_BUS)
	add_child(_gun_sfx)

	# Enemy turret fire: same sample, pitched down so it sounds lower/heavier
	# than the player's gun and is easy to distinguish by ear.
	_enemy_gun_sfx = AudioStreamPlayer.new()
	_enemy_gun_sfx.stream = FIRE_SFX
	_enemy_gun_sfx.bus = String(AudioRack.SFX_BUS)
	_enemy_gun_sfx.pitch_scale = 0.7
	_enemy_gun_sfx.volume_db = linear_to_db(0.85)
	add_child(_enemy_gun_sfx)

	_boom_stream = _make_boom()

	# Short "clang" on any solid hit (Battle-City-style). Reused player so rapid
	# multi-hits don't allocate an AudioStreamPlayer per impact.
	_hit_stream = _make_hit()
	_hit_sfx = AudioStreamPlayer.new()
	_hit_sfx.stream = _hit_stream
	_hit_sfx.bus = String(AudioRack.SFX_BUS)
	_hit_sfx.volume_db = linear_to_db(0.85)
	add_child(_hit_sfx)

	_feel_config = ConfigCatalog.get_typed(&"feel", FeelConfig) as FeelConfig
	_ding_sfx = AudioStreamPlayer.new()
	_ding_sfx.stream = _make_ding()
	_ding_sfx.bus = String(AudioRack.SFX_BUS)
	add_child(_ding_sfx)

	# Looping tank engine; pitch/volume track speed in _process. Starts at idle.
	_engine_sfx = AudioStreamPlayer.new()
	_engine_sfx.stream = _make_engine()
	_engine_sfx.bus = String(AudioRack.SFX_BUS)
	_engine_sfx.volume_db = linear_to_db(0.0)  # silence until moving
	add_child(_engine_sfx)
	_engine_sfx.play()


func _wire_signals() -> void:
	CombatEventBus.explosion_detonated.connect(_on_explosion_detonated)
	CombatEventBus.projectile_impacted.connect(_on_projectile_impacted)
	if _damageable != null:
		_damageable.health_changed.connect(_on_health_changed)
		_damageable.damage_taken.connect(_on_damage_taken)
		_damageable.entity_died.connect(_on_tank_died)
	if _weapon != null:
		_weapon.fired.connect(_on_gun_fired)
	if _duang != null:
		_duang.parry_succeeded.connect(_on_parry_succeeded)
		_duang.parry_missed.connect(_on_parry_missed)
		_duang.parry_no_energy.connect(_on_parry_no_energy)
		_duang.state_changed.connect(_on_duang_state_changed)
	if _laser != null:
		_laser.laser_fired.connect(_on_laser_fired)
		_laser.insufficient_energy.connect(_on_laser_insufficient)
		_laser.laser_ready_changed.connect(_on_laser_ready_changed)
	Resources.energy_gained.connect(_on_energy_gained)
	Resources.combo_updated.connect(_on_combo_updated)
	PowerupDirector.pickup_spawn_requested.connect(_on_pickup_spawn_requested)
	PowerupDirector.shield_granted.connect(_on_shield_granted)
	PowerupDirector.shields_cleared.connect(_on_shields_cleared)
	PowerupDirector.airstrike_requested.connect(_on_airstrike_requested)
	PowerupDirector.star_pickup_collected.connect(_on_star_pickup_collected)


## Combat Loop v2 (LOOP-01): one CombatLoop per player (P1 only this sprint).
## The level starts fresh at LV0 with an empty bar every level (GDD §3.1), so
## the persistent PowerupDirector.star_level is reset here rather than carried
## across level loads.
func _setup_combat_loop() -> void:
	_combat_loop = CombatLoop.new()
	_combat_loop.name = "CombatLoop"
	add_child(_combat_loop)
	var cfg := ConfigCatalog.get_typed(&"combat_loop", CombatLoopConfig) as CombatLoopConfig
	if cfg != null:
		_combat_loop.set_config(cfg)
	_combat_loop.bind_player(_tank, _player_slot)
	if _tank is Tank:
		(_tank as Tank).combat_loop = _combat_loop

	_combat_hud = CombatLoopHUD.new()
	_combat_hud.name = "CombatLoopHUD"
	add_child(_combat_hud)
	_combat_hud.set_max_level(_combat_loop.get_config().max_level)

	_combat_loop.energy_changed.connect(_on_combat_energy_changed)
	_combat_loop.level_up_started.connect(_on_level_up_started)
	_combat_loop.skill_cast_started.connect(_on_skill_cast_started)
	_combat_loop.skill_invuln_started.connect(_on_skill_invuln_started)
	_combat_loop.skill_anim_step.connect(_on_skill_anim_step)
	PowerupDirector.reset_star_level()
	_combat_loop.reset_for_level()


func _sync_hud() -> void:
	if _hud == null:
		return
	if _damageable != null:
		_hud.set_health(_damageable.current_health, _damageable.max_health)
	_hud.set_energy(Resources.get_current_energy(_player_slot),
		Resources.get_base_energy_cap(), Resources.get_max_energy_overflow())
	if _weapon != null:
		_hud.set_ammo(_weapon.get_ammo(), _weapon.get_ammo_max())
	_hud.set_enemies_remaining(_enemies_remaining)
	_hud.set_kills(_kill_count)
	_hud.set_combo(0, 1.0)
	_hud.set_duang_state(_state_label())
	_hud.set_laser_ready(_laser_ready)
	if _level != null:
		_hud.set_level(_level.display_name)


func _refresh_hud() -> void:
	if _hud == null:
		return
	if _damageable != null:
		_hud.set_health(_damageable.current_health, _damageable.max_health)
	_hud.set_energy(Resources.get_current_energy(_player_slot),
		Resources.get_base_energy_cap(), Resources.get_max_energy_overflow())
	if _weapon != null:
		_hud.set_ammo(_weapon.get_ammo(), _weapon.get_ammo_max())
	_hud.set_duang_state(_state_label())


# ---------------------------------------------------------------------------
# Win / lose

func _begin_end(won: bool) -> void:
	if _ending:
		return
	_ending = true
	_won = won
	# A win on a non-final level advances to the next level after the clear beat
	# instead of showing the result overlay. The final level ends the chapter.
	_advancing = won and not GameDirector.is_current_level_final()
	var banner := "AREA CLEARED" if won else "YOU DIED"
	_end_timer = END_DELAY_SEC
	_hud.show_banner(banner, END_DELAY_SEC)
	# Slow push-in on the kill/clear for weight.
	if _camera != null:
		var tw := create_tween()
		tw.tween_property(_camera, "zoom",
			Vector2(CAM_ZOOM * 1.25, CAM_ZOOM * 1.25), END_DELAY_SEC).set_trans(Tween.TRANS_SINE)
	# Fade the engine out as the run ends.
	if _engine_sfx != null:
		var etw := create_tween()
		etw.tween_property(_engine_sfx, "volume_db", linear_to_db(0.0), END_DELAY_SEC)
		etw.tween_callback(_engine_sfx.stop)


func _update_run_state(delta: float) -> void:
	# Benches have no win/lose progression; R / Esc are the only exits.
	if GameDirector.is_bench_mode():
		return
	if not _ending:
		return
	_end_timer -= delta
	if _end_timer <= 0.0 and not _run_over:
		_run_over = true
		if _advancing:
			# Hand off to the next level; GameDirector reloads the arena with the
			# next LevelDefinition injected.
			GameDirector.advance_to_next_level()
			return
		_hud.show_result(_won,
			"CHAPTER  COMPLETE" if GameDirector.is_current_level_final() else "AREA  CLEARED")
		if not _won and _tank != null and is_instance_valid(_tank):
			# Freeze the wreck in place (stops movement/weapons); VFX keep going.
			_tank.process_mode = Node.PROCESS_MODE_DISABLED


# ---------------------------------------------------------------------------
# Signal handlers

func _on_health_changed(_entity: int, old: int, new: int, _max: int) -> void:
	if new < old:
		_hud.show_banner("-%d HP" % (old - new), 1.0)


## Enemy (turret/tank) took a hit. Solid hits only (Tier A) — grazing/blocked
## contacts (final_damage 0) skip both the clang and the flash.
func _on_enemy_damage_taken(_entity: int, event: DamageEvent, target: Node2D) -> void:
	if event.final_damage <= 0:
		return
	_play_hit_sfx()
	if _is_blink_settle():
		_on_blink_settle(target, event)
		return
	if not is_instance_valid(target):
		return
	var normal: Vector2 = event.hit_normal
	if normal.length_squared() <= 0.001:
		normal = target.global_position - event.instigator_position
	var is_laser: bool = _damage_config != null \
		and event.feedback_profile == _damage_config.feedback_profile_laser_beam
	Feel.hit(target, normal, event.is_weakpoint, is_laser)


func _on_damage_taken(_entity: int, event: DamageEvent) -> void:
	_flash(Color(1.0, 0.3, 0.25), 0.28)
	Feel.player_hurt(_tank)
	if event.final_damage > 0:
		_play_hit_sfx()
	if _tank != null and event.block_type != DamageEvent.BlockType.DUANG_COUNTER \
			and event.block_type != DamageEvent.BlockType.DASH_INVULN:
		var dir: Vector2 = event.hit_normal
		if dir.length_squared() <= 0.001 and event.hit_position.length_squared() > 0.001:
			dir = _tank.global_position - event.hit_position
		if dir.length_squared() > 0.001:
			_tank.apply_external_force(dir, KNOCKBACK_FORCE_HIT,
				KNOCKBACK_DURATION_MS, &"damage", true)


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
	_hud.show_banner("%s   (now %d)" % [label, new_energy])


func _on_combo_updated(_player: int, count: int, mult: float) -> void:
	_hud.set_combo(count, mult)


# --- Combat Loop v2 (LOOP-01) -------------------------------------------------

func _on_combat_energy_changed(percent: float, level: int, phase: int) -> void:
	if _combat_hud != null:
		_combat_hud.set_state(percent, level, phase)


## Level-up beat: 0.6s invulnerable action lock (GDD §3.1). Damage immunity uses
## the existing source-based DamageableComponent2D API, so it coexists with
## powerup shields and duang i-frames instead of overwriting them (ADR-0017).
func _on_level_up_started(duration_sec: float) -> void:
	if _damageable != null:
		_damageable.add_invulnerability(
			int(round(duration_sec * 1000.0)), CombatLoop.SOURCE_LEVEL_UP_INVULN)
	_hud.show_banner("LEVEL UP!  LV%d" % PowerupDirector.get_star_level())


## ⭐ pickup (LOOP-01): fills the collecting player's energy bar; it no longer
## raises the level directly (the manual W+Q level-up owns that).
## Skill fired (LOOP-02): graybox banner + placeholder gun SFX.
func _on_skill_cast_started(kind: int) -> void:
	if kind == CombatLoop.SkillKind.SKILL_BLINK_STRIKE:
		_blink_settle_played = false
		_blink_settle_hits = 0
		_blink_settle_damage = 0.0
		_blink_debug = _combat_loop.get_active_debug_info() if _combat_loop != null else {}
	var label := ""
	match kind:
		CombatLoop.SkillKind.SKILL_FAN_FIRE:
			label = "扇火  FAN FIRE"
		CombatLoop.SkillKind.SKILL_RING_BARRAGE:
			label = "八方  RING BARRAGE"
		CombatLoop.SkillKind.SKILL_BLINK_STRIKE:
			label = "疾影  BLINK STRIKE"
		CombatLoop.SkillKind.SKILL_OVERLOAD:
			label = "破军  OVERLOAD"
		CombatLoop.SkillKind.SKILL_COOP_CANNON:
			label = "超武神究极混元炮"
	if label.is_empty():
		return
	if _hud != null:
		_hud.show_banner(label, 0.6)
	if _gun_sfx != null:
		_gun_sfx.play()


## Skill invulnerability window (GDD §3.3). Source-based so it stacks with
## shields / Duang / level-up i-frames instead of overwriting them.
func _on_skill_invuln_started(_kind: int, duration_sec: float) -> void:
	if _damageable != null:
		_damageable.add_invulnerability(
			int(round(duration_sec * 1000.0)), CombatLoop.SOURCE_BLINK_INVULN)


## Performance beat router. 疾影 (LOOP-02) goes through the Feel layer; every
## other skill keeps the graybox line until its own visual pass lands.
func _on_skill_anim_step(kind: int, step: int, from_pos: Vector2,
		to_pos: Vector2) -> void:
	if kind == CombatLoop.SkillKind.SKILL_BLINK_STRIKE:
		_on_blink_anim_step(step, from_pos, to_pos)
		return
	var line := Line2D.new()
	line.width = 12.0 if step >= 4 else 4.0
	line.default_color = Color(1.0, 0.86, 0.45, 0.95) if step >= 4 \
		else Color(0.92, 0.96, 1.0, 0.9)
	line.points = PackedVector2Array([from_pos, to_pos])
	add_child(line)
	var fade := 0.65 if step >= 4 else 0.3
	var tween := create_tween()
	tween.tween_property(line, "modulate:a", 0.0, fade)
	tween.tween_callback(line.queue_free)


## 疾影 beats (LOOP-02). Step 0 = dash trail; 1-3 = flash shots that fly to
## the locked target; 4 = return + charge, then the finisher blast lands.
func _on_blink_anim_step(step: int, from_pos: Vector2, to_pos: Vector2) -> void:
	var target := _blink_target()
	match step:
		0:
			Feel.blink_dash(_tank, from_pos, to_pos)
		1, 2, 3:
			Feel.blink_shot(_tank, target, from_pos, to_pos)
		_:
			if target != null and is_instance_valid(_tank):
				var delay := Feel.blink_charge(_tank, target)
				_schedule_blink_finisher(target, delay)
	_blink_debug = _combat_loop.get_active_debug_info() if _combat_loop != null else {}
	_update_blink_debug_panel()


## Locked target node, or null when the performance whiffed.
func _blink_target() -> Node2D:
	if _combat_loop == null:
		return null
	var target_id: int = _combat_loop.get_active_target_id()
	if target_id == 0:
		return null
	var target := instance_from_id(target_id) as Node2D
	if target == null or not is_instance_valid(target):
		return null
	return target


## Fire the shotOrange finisher after the charge window. The timer is real
## seconds (not physics), and both nodes are re-validated on arrival.
func _schedule_blink_finisher(target: Node2D, delay: float) -> void:
	var timer := get_tree().create_timer(maxf(0.05, delay))
	timer.timeout.connect(func() -> void:
		if is_instance_valid(target) and is_instance_valid(_tank):
			Feel.blink_finisher(_tank, target))


## True while 疾影's four damage segments settle. CombatLoop clears the active
## skill only *after* applying the damage, so this still reads BLINK for every
## event of the settlement frame.
func _is_blink_settle() -> bool:
	return _combat_loop != null and _combat_loop.is_skill_active() \
		and _combat_loop.get_active_kind() == CombatLoop.SkillKind.SKILL_BLINK_STRIKE


## Collapse four same-frame hits into ONE strong beat (flash + spark + shake +
## hitstop). Without this, the generic Feel.hit path stacked four shakes and
## four flashes on the same target in a single frame.
func _on_blink_settle(target: Node2D, event: DamageEvent) -> void:
	_blink_settle_hits += 1
	_blink_settle_damage += float(event.final_damage)
	if not _blink_settle_played and is_instance_valid(target):
		_blink_settle_played = true
		var dir: Vector2 = target.global_position - event.instigator_position
		if dir.length_squared() < 0.001:
			dir = event.hit_normal
		Feel.blink_settle(target, dir)
	_blink_debug = _combat_loop.get_active_debug_info() if _combat_loop != null else {}
	_update_blink_debug_panel()


## Push the current 疾影 geometry + settlement readout into the F4 panel.
func _update_blink_debug_panel() -> void:
	if _blink_debug_panel == null:
		return
	var info: Dictionary = _blink_debug
	if info.is_empty() and _combat_loop != null:
		info = _combat_loop.get_active_debug_info()
	if info.is_empty():
		_blink_debug_panel.push_state({})
		return
	var target_id: int = int(info.get("target_id", 0))
	# Resolve through the recorded id: CombatLoop clears get_active_target_id()
	# when the performance ends, but the panel must still name the target that
	# was hit (DummyTarget used to read as "已失效/已被击毁" at settlement).
	var target: Node2D = null
	if target_id != 0:
		target = instance_from_id(target_id) as Node2D
	if target != null and not is_instance_valid(target):
		target = null
	var active: bool = _combat_loop != null and _combat_loop.is_skill_active()
	var state := {
		"active": active,
		"has_target": target_id != 0,
		"target_name": target.name if target != null else "",
		"target_distance": float(info.get("target_distance", 0.0)),
		"dash_distance": float(info.get("dash_distance", 0.0)),
		"dash_gap": (info.get("dash_end", Vector2.ZERO) as Vector2).distance_to(
			info.get("target_pos", Vector2.ZERO)),
		"capped": bool(info.get("capped", false)),
		"wall": bool(info.get("wall", false)),
		"target_pos": info.get("target_pos", Vector2.ZERO),
		"flash_points": info.get("flash_points", []),
		"settle_hits": _blink_settle_hits,
		"settle_damage": _blink_settle_damage,
		"finished": not active,
	}
	_blink_debug_panel.push_state(state)


func _on_star_pickup_collected(player_id: int) -> void:
	if player_id != _player_slot or _combat_loop == null:
		return
	_combat_loop.notify_star_pickup()
	_hud.show_banner("STAR  -  energy full")


func _on_turret_died(turret: RedTurret) -> void:
	_register_enemy_killed(turret.global_position, 155.0)


func _on_enemy_tank_died(tank: EnemyTank) -> void:
	_register_enemy_killed(tank.global_position, 170.0)


func _on_bomber_died(bomber: Bomber) -> void:
	# The barrel blast VFX/SFX is driven by ExplosionSystem.explosion_detonated;
	# here we only register the kill for wave/bookkeeping.
	_register_enemy_killed(bomber.global_position, 170.0)


# ---------------------------------------------------------------------------
# Test bench (BENCH-01)

func _start_bench(bench: TestBenchDefinition) -> void:
	if bench == null:
		push_error("[arena] bench mode with no bench definition; returning to menu")
		GameDirector.return_to_menu()
		return
	_spawn_bench_dummy(bench)
	_hud.show_wave_banner(bench.display_name, bench.subtitle, 2.5)
	_hud.set_enemies_remaining(0)
	_spawn_bench_panel()
	InputReader.register_aim_source(_tank)
	print("[arena] bench '%s' ready — shoot the dummy, F3 panel, Esc menu" % bench.bench_id)


func _spawn_bench_dummy(bench: TestBenchDefinition) -> void:
	var dummy: DummyTarget = DUMMY_SCENE.instantiate() as DummyTarget
	_enemy_parent.add_child(dummy)
	dummy.global_position = bench.dummy_position
	dummy.configure(bench)
	var dmg := dummy.get_damageable()
	if dmg != null:
		dmg.damage_taken.connect(_on_enemy_damage_taken.bind(dummy))
	dummy.died.connect(_on_bench_dummy_died)
	_bench_dummy = dummy


func _on_bench_dummy_died(dummy: DummyTarget) -> void:
	# Reuse the T2 kill feedback but never the campaign bookkeeping or drop rolls.
	Feel.kill(dummy.global_position, 155.0)
	_play_sfx(_boom_stream, 1.0)
	_bench_dummy = null
	dummy.queue_free()
	# entity_died fires inside a physics query flush, so the new body must be
	# mounted after the physics step finishes.
	get_tree().create_timer(BENCH_RESPAWN_SEC).timeout.connect(_respawn_bench_dummy)


func _respawn_bench_dummy() -> void:
	if not GameDirector.is_bench_mode():
		return
	var bench := GameDirector.get_current_bench()
	if bench != null:
		_spawn_bench_dummy(bench)


func _spawn_bench_panel() -> void:
	if not OS.is_debug_build():
		return
	if DisplayServer.get_name() == "headless":
		return
	add_child(BENCH_PANEL_SCENE.instantiate())


## Shared enemy-death bookkeeping for turrets and tanks. Advances the wave
## manager and, only when the last wave is fully spawned AND the field is
## empty, triggers the win. VFX-only burst (not the production ExplosionSystem).
func _register_enemy_killed(pos: Vector2, vfx_radius: float) -> void:
	_kill_count += 1
	_enemies_remaining = max(0, _enemies_remaining - 1)
	_hud.set_kills(_kill_count)
	_hud.set_enemies_remaining(_enemies_remaining)
	if _wave_manager != null:
		_wave_manager.notify_enemy_killed()
	Feel.kill(pos, vfx_radius)
	_play_sfx(_boom_stream, 1.0)
	_duck_music_kill()
	if _enemies_remaining == 0 and _wave_manager != null \
			and _wave_manager.is_all_waves_spawned():
		_begin_end(true)


func _on_tank_died(_entity: int, _killer: int, _dtype: int, pos: Vector2) -> void:
	# Combat Loop v2 (GDD §3.1): death → LV0 + energy 0 immediately.
	if _combat_loop != null:
		_combat_loop.on_death()
	# Big death explosion on the tank. Same VFX as a turret kill but larger,
	# plus heavy shake + boom.
	var at: Vector2 = pos if pos.length_squared() > 0.001 else _tank.global_position
	Feel.kill(at, 200.0)
	_flash(C_FAIL, 0.45)
	_play_sfx(_boom_stream, 0.85)
	_duck_music_kill()
	_begin_end(false)


## Duck the Music bus on any kill (enemy or player) so the boom lands on a short
## dip. Reads depth/duration from FeelConfig; a 0 dB duck is a no-op.
func _duck_music_kill() -> void:
	if _feel_config != null:
		AudioRack.duck_music(_feel_config.kill_duck_db, _feel_config.kill_duck_duration)


func _on_parry_succeeded(ids: Array, pos: Vector2, _action: int) -> void:
	# Successful parry feeds the Combat Loop bar (+25%, GDD §3.1).
	if _combat_loop != null:
		_combat_loop.notify_duang_success()
	if _sfx != null:
		_sfx.play()
	_flash(C_PARRY, 0.2)
	var at: Vector2 = _tank.global_position if _tank != null else pos
	Feel.parry(at)
	# Duang keeps the original gold ring flash (the particle explosion is
	# reserved for real explosions, so the parry reads as a distinct "clang").
	_spawn_explosion(at, 110.0, C_PARRY, C_PARRY, C_PARRY, true)
	_hud.show_banner("DUANG!  reflected %d  (+70)" % ids.size())


func _on_parry_missed(pos: Vector2) -> void:
	var at: Vector2 = _tank.global_position if _tank != null else pos
	_spawn_parry_ring(at, C_FAIL)
	_hud.show_banner("parry whiff", 1.0)


func _on_parry_no_energy(_pid: int, vol: float) -> void:
	_hud.show_banner("NO ENERGY  (vol %d%%)" % int(vol * 100.0), 1.0)


func _on_duang_state_changed(_old: int, new: int) -> void:
	_duang_state = new


func _on_laser_fired(origin: Vector2, beam_end: Vector2, _action: int) -> void:
	if _laser_sfx != null:
		_laser_sfx.play()
	_hud.show_banner("LASER!  %.0fpx" % origin.distance_to(beam_end), 1.0)


func _on_laser_insufficient(_pid: int, current: int, required: int) -> void:
	_hud.show_banner("LASER: need %d energy (have %d)" % [required, current], 1.2)


func _on_laser_ready_changed(_pid: int, is_ready: bool) -> void:
	_laser_ready = is_ready
	_hud.set_laser_ready(is_ready)
	if is_ready:
		_hud.show_banner("LASER READY — RMB to fire!")


func _on_gun_fired(aim: Vector2, muzzle: Vector2) -> void:
	if _gun_sfx != null:
		_gun_sfx.play()
	_crosshair_pulse = 1.0
	# FEEL-01 (ADR-0022 fire channel): turret recoil + muzzle burst + small
	# shake + light rumble. Values live in config/feel.tres — tune with F1.
	Feel.fire(_tank, aim, muzzle, PowerupDirector.get_star_level())


func _on_turret_fired(_muzzle: Vector2) -> void:
	if _enemy_gun_sfx != null:
		_enemy_gun_sfx.play()


func _state_label() -> String:
	if _duang == null:
		return "ready"
	match _duang_state:
		DuangParryComponent.DuangState.ACTIVE: return "ACTIVE"
		DuangParryComponent.DuangState.SUCCESS: return "SUCCESS"
		DuangParryComponent.DuangState.MISS: return "MISS"
		DuangParryComponent.DuangState.COOLDOWN: return "cooldown"
		DuangParryComponent.DuangState.NO_ENERGY: return "no-energy"
		_: return "ready"


# ---------------------------------------------------------------------------
# Draw (VFX + arena cues)

func _draw() -> void:
	# Faint concentric distance rings around spawn (close-range reference).
	draw_arc(Vector2.ZERO, 150.0, 0.0, TAU, 48, Color(1, 1, 1, 0.10), 1.0)
	draw_arc(Vector2.ZERO, 400.0, 0.0, TAU, 64, Color(1, 1, 1, 0.05), 1.0)

	# Barrel chain network lines.
	var barrels: Array = get_tree().get_nodes_in_group("explosives")
	var bn := barrels.size()
	for i in bn:
		var a: Node2D = barrels[i] as Node2D
		if not is_instance_valid(a):
			continue
		for j in range(i + 1, bn):
			var b: Node2D = barrels[j] as Node2D
			if not is_instance_valid(b):
				continue
			var chain_r: float = 200.0
			var ac: ExplosiveComponent = a as ExplosiveComponent
			if ac != null and ac.config != null:
				chain_r = ac.config.chain_radius
			if a.global_position.distance_to(b.global_position) <= chain_r:
				var lit: bool = (ac.state if ac != null else 0) != ExplosiveComponent.State.IDLE
				draw_line(a.global_position, b.global_position,
					Color(1.0, 0.72, 0.0, 0.85 if lit else 0.22), 3.0 if lit else 1.5)

	# Parry miss rings.
	for pr in _parry_rings:
		var p: float = clamp(pr.t / pr.dur, 0.0, 1.0)
		var a: float = 1.0 - p
		var r: float = pr.radius * (1.0 + 0.2 * p)
		var sa: float = pr.angle_center - pr.angle_span * 0.5
		var ea: float = pr.angle_center + pr.angle_span * 0.5
		var col: Color = pr.color
		draw_arc(pr.pos, r, sa, ea, 10, Color(col.r, col.g, col.b, a * 0.5), 2.5)

	# Explosions: 3-layer filled circles or ring-only.
	for ex in _explosions:
		var p: float = clamp(ex.t / ex.dur, 0.0, 1.0)
		var r: float = ex.r_max * (0.3 + 0.7 * p)
		var a: float = 1.0 - p
		if ex.ring:
			draw_arc(ex.pos, r, 0.0, TAU, 56, Color(ex.core.r, ex.core.g, ex.core.b, a), 5.0)
		else:
			draw_circle(ex.pos, r, Color(ex.edge.r, ex.edge.g, ex.edge.b, a * 0.5))
			draw_circle(ex.pos, r * 0.6, Color(ex.mid.r, ex.mid.g, ex.mid.b, a * 0.75))
			draw_circle(ex.pos, r * 0.3, Color(ex.core.r, ex.core.g, ex.core.b, a))

	# Debris.
	for de in _debris:
		var a: float = clamp(de.t * 2.0, 0.0, 1.0)
		var s: float = de.size
		draw_rect(Rect2(de.pos - Vector2(s, s) * 0.5, Vector2(s, s)),
			Color(de.color.r, de.color.g, de.color.b, a), true)

	# The OS cursor is visible (set in _ready); we only draw the aim line from
	# the tank toward the mouse. It covers 75% of the gap (short enough to read
	# at a glance, long enough to align the shot) and is gapped ahead of the
	# tank so it doesn't cross the body. Dashed and pale blue to read against
	# the yellow sand.
	var aim_world: Vector2 = get_global_mouse_position()
	if _tank != null and is_instance_valid(_tank):
		var origin: Vector2 = _tank.global_position
		var to_aim: Vector2 = aim_world - origin
		var dist: float = to_aim.length()
		if dist > 1.0:
			var dirn: Vector2 = to_aim / dist
			var near: float = 56.0            # gap ahead of the tank body
			var span: float = dist - near     # usable length from tank to cursor
			var line_len: float = span * 0.75
			if line_len > 20.0:
				var a: Vector2 = origin + dirn * near
				var b: Vector2 = origin + dirn * (near + line_len)
				var line_col := Color(0.55, 0.82, 1.0, 0.7)
				draw_dashed_line(a, b, line_col, 4.0, 12.0, true)

	_draw_blink_debug()


## F4 疾影 overlay (world layer): lock line, dash reach + endpoint, stop radius
## and the three stance points. Uses the same data as the panel.
func _draw_blink_debug() -> void:
	if _blink_debug_panel == null or not _blink_debug_panel.is_enabled():
		return
	var info: Dictionary = _blink_debug
	if info.is_empty() and _combat_loop != null:
		info = _combat_loop.get_active_debug_info()
	if info.is_empty():
		return
	var start: Vector2 = info.get("start", Vector2.ZERO)
	var target_pos: Vector2 = info.get("target_pos", Vector2.ZERO)
	var dash_end: Vector2 = info.get("dash_end", start)
	var has_target: bool = int(info.get("target_id", 0)) != 0
	var cfg := _combat_loop.get_config() if _combat_loop != null else null
	var stop_px: float = cfg.blink_strike_stop_px if cfg != null else 30.0
	var limit_px: float = cfg.blink_strike_distance_px if cfg != null else 200.0
	var c_main := Color(0.35, 0.9, 1.0, 0.85)
	var c_dim := Color(0.35, 0.9, 1.0, 0.30)

	# Dash reach limit around the start, so "capped vs wall vs reachable" reads.
	draw_arc(start, limit_px, 0.0, TAU, 64, Color(1.0, 1.0, 1.0, 0.18), 2.0)
	# Dash endpoint cross.
	draw_line(dash_end + Vector2(-9, 0), dash_end + Vector2(9, 0),
		Color(1.0, 1.0, 1.0, 0.9), 2.0)
	draw_line(dash_end + Vector2(0, -9), dash_end + Vector2(0, 9),
		Color(1.0, 1.0, 1.0, 0.9), 2.0)
	if not has_target:
		draw_string(ThemeDB.fallback_font, start + Vector2(14, -14),
			"疾影空挥（无目标）", HORIZONTAL_ALIGNMENT_LEFT, -1, 14,
			Color(1.0, 0.55, 0.4, 1.0))
		return
	# Lock line + distance label.
	draw_dashed_line(start, target_pos, c_main, 2.0, 10.0)
	draw_arc(target_pos, stop_px, 0.0, TAU, 48, Color(1.0, 0.55, 0.2, 0.9), 2.0)
	var mid: Vector2 = start.lerp(target_pos, 0.5)
	draw_string(ThemeDB.fallback_font, mid + Vector2(8, -8),
		"%.0f px" % start.distance_to(target_pos),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, c_main)
	# Stance points (P1/P2/P3) and their links back to the target.
	var flash_points: Array = info.get("flash_points", [])
	for i in flash_points.size():
		var p: Vector2 = flash_points[i]
		draw_arc(p, 10.0, 0.0, TAU, 16, c_dim, 1.5)
		draw_line(p, target_pos, c_dim, 1.0)
		if i < 3:
			draw_string(ThemeDB.fallback_font, p + Vector2(10, -6),
				"P%d" % (i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, c_dim)


# --- Impact feedback -------------------------------------------------------

func _update_vfx(delta: float) -> void:
	_crosshair_pulse = max(0.0, _crosshair_pulse - delta * 4.0)
	# Camera shake (offset) is Juicee's; the arena only follows the tank.
	if _camera != null and _tank != null:
		_camera.global_position = _camera.global_position.lerp(_tank.global_position, 0.12)
	_flash_color.a = move_toward(_flash_color.a, 0.0, delta * 4.0)
	if _flash_rect != null:
		_flash_rect.color = _flash_color
	_update_debris(delta)
	_update_explosions(delta)
	_update_barrel_bullet_collision()
	_update_parry_rings(delta)
	queue_redraw()


func _flash(color: Color, alpha: float) -> void:
	_flash_color = Color(color.r, color.g, color.b, alpha)


func _spawn_debris(pos: Vector2, n: int, color: Color) -> void:
	for k in n:
		var a := randf() * TAU
		var sp := randf_range(120.0, 420.0)
		_debris.append({
			"pos": pos,
			"vel": Vector2.RIGHT.rotated(a) * sp,
			"t": randf_range(0.3, 0.6),
			"color": color,
			"size": randf_range(2.0, 5.0),
		})
	queue_redraw()


func _update_debris(d: float) -> void:
	var i := _debris.size() - 1
	while i >= 0:
		var de: Dictionary = _debris[i]
		de.pos += de.vel * d
		de.vel = de.vel.move_toward(Vector2.ZERO, 500.0 * d)
		de.t -= d
		if de.t <= 0.0:
			_debris.remove_at(i)
		i -= 1


# --- Parry ring fragments ---------------------------------------------------

func _spawn_parry_ring(pos: Vector2, color: Color) -> void:
	for i in 6:
		var angle := float(i) * TAU / 6.0 + randf_range(-0.2, 0.2)
		_parry_rings.append({
			"pos": pos,
			"vel": Vector2.RIGHT.rotated(angle) * randf_range(30.0, 80.0),
			"t": 0.0,
			"dur": randf_range(0.4, 0.7),
			"radius": randf_range(60.0, 100.0),
			"angle_center": angle,
			"angle_span": randf_range(0.4, 0.9),
			"color": color,
		})
	queue_redraw()


func _update_parry_rings(d: float) -> void:
	var i := _parry_rings.size() - 1
	while i >= 0:
		var pr: Dictionary = _parry_rings[i]
		pr.t += d
		pr.pos += pr.vel * d
		if pr.t >= pr.dur:
			_parry_rings.remove_at(i)
		i -= 1


# --- Engine sound ----------------------------------------------------------

const IDLE_PITCH := 0.55
const MAX_PITCH := 1.15
const IDLE_VOL := 0.0     # audible low idle rumble
const MOVE_VOL := 0.32    # max engine volume at top speed
var _cur_pitch: float = IDLE_PITCH
var _cur_vol: float = IDLE_VOL


# Drive the looping engine sample from tank speed: idle is a low, quiet rumble;
# moving raises pitch and volume toward MAX_PITCH/MOVE_VOL. Smoothed so gear
# changes don't zipper.
func _update_engine_sound(speed: float, delta: float) -> void:
	if _engine_sfx == null:
		return
	var max_speed: float = 1.0
	if _tank != null:
		var ms: float = (_tank as Tank).get_max_speed()
		if ms > 0.0:
			max_speed = ms
	var t: float = clamp(speed / max_speed, 0.0, 1.0)
	var target_pitch: float = lerp(IDLE_PITCH, MAX_PITCH, t)
	var target_vol: float = lerp(IDLE_VOL, MOVE_VOL, t)
	_cur_pitch = move_toward(_cur_pitch, target_pitch, delta * 1.2)
	_cur_vol = move_toward(_cur_vol, target_vol, delta * 0.6)
	_engine_sfx.pitch_scale = _cur_pitch
	_engine_sfx.volume_db = linear_to_db(max(0.0001, _cur_vol))


# --- Synthesized boom ------------------------------------------------------

func _play_sfx(stream: AudioStream, pitch: float = 1.0) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.pitch_scale = pitch
	p.bus = String(AudioRack.SFX_BUS)
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## Play the short hit "clang" on a solid impact. Reuses one player so the
## sample restarts cleanly on rapid multi-hits (no per-hit allocation).
## Pitch comes from `Feel.hit_pitch()`: the random model (±`sfx_pitch_min/max`,
## ADR-0022 §4) or the boiling heat model (FEEL-SPIKE-01). This is the only
## place allowed to call it — every call counts as one heating hit.
func _play_hit_sfx() -> void:
	if _hit_sfx == null:
		return
	# Heat before this hit: the first hit from cold is the plain thud, and the
	# ding fades in only as the pool builds. Random mode never dings.
	var heat_before := Feel.get_hit_heat() if Feel.is_boiling_enabled() else 0.0
	var pitch := Feel.hit_pitch()
	_hit_sfx.pitch_scale = pitch
	_hit_sfx.play()
	# Volume is read per hit so the F1 knob is live.
	var max_ding := _feel_config.sfx_ding_volume if _feel_config != null else 0.0
	var ding_volume := max_ding * heat_before
	if _ding_sfx != null and ding_volume > 0.0:
		_ding_sfx.pitch_scale = pitch
		_ding_sfx.volume_db = linear_to_db(ding_volume)
		_ding_sfx.play()


## Steady-pitch metallic ping: 1300 Hz main tone + 3240 Hz inharmonic partial
## that outlives it, plus a 3 ms noise transient. Recipe measured from a real
## bullet-on-metal sample. A pitch_scale change reads as a clear note change.
func _make_ding() -> AudioStreamWAV:
	var rate := 44100
	var dur_ms := 200
	var count := int(rate * dur_ms / 1000.0)
	var f0 := 1300.0
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in count:
		var t := float(i) / rate
		# 基音：快衰减；金属泛音：慢衰减，撑住余韵。
		var tone: float = sin(t * TAU * f0) * 0.7 * exp(-t * 22.0) \
			+ sin(t * TAU * f0 * 2.49) * 0.4 * exp(-t * 6.0)
		# 前 3 ms 的宽带噪声瞬态，模拟撞击的那一下「啪」。
		if t < 0.003:
			tone += randf_range(-1.0, 1.0) * exp(-t * 400.0) * 0.5
		var attack: float = minf(t / 0.002, 1.0)
		var release: float = minf(float(count - i) / (rate * 0.01), 1.0)
		var s: float = tone * attack * release * 0.8
		var v := int(clamp(s, -1.0, 1.0) * 32767.0)
		if v < 0:
			v += 65536
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.data = bytes
	return stream
func _make_hit() -> AudioStreamWAV:
	var rate := 44100
	var dur_ms := 110
	var count := int(rate * dur_ms / 1000.0)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in count:
		var t := float(i) / rate
		# Short, bright "clang": higher-pitched than the boom, very fast decay.
		var f0 := 160.0 * exp(-t * 18.0) + 70.0
		var tone: float = sin(t * TAU * f0) * 0.6 + sin(t * TAU * f0 * 2.0) * 0.25
		var n: float = randf_range(-1.0, 1.0) * exp(-t * 40.0) * 0.5
		var s: float = (tone + n) * exp(-t * 22.0) * 0.9
		var v := int(clamp(s, -1.0, 1.0) * 32767.0)
		if v < 0:
			v += 65536
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.data = bytes
	return stream


func _make_boom() -> AudioStreamWAV:
	var rate := 44100
	var dur_ms := 360
	var count := int(rate * dur_ms / 1000.0)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in count:
		var t := float(i) / rate
		var f0 := 95.0 * exp(-t * 6.0) + 55.0
		var tone: float = sin(t * TAU * f0) * 0.7 + sin(t * TAU * f0 * 1.5) * 0.2
		var n: float = randf_range(-1.0, 1.0) * exp(-t * 14.0) * 0.45
		var s: float = (tone + n) * exp(-t * 5.0) * 0.8
		var v := int(clamp(s, -1.0, 1.0) * 32767.0)
		if v < 0:
			v += 65536
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.data = bytes
	return stream


# Build a seamless 1s looping tank engine/drivetrain rumble. Low-frequency
# engine harmonics (48/96/144 Hz) plus brown-noise "tracks" rumble and a slow
# 2 Hz lope; the buffer is exactly one loop period so WAV looping has no click.
# Pitch/volume are driven live by tank speed in _process().
func _make_engine() -> AudioStreamWAV:
	var rate := 22050
	var count := rate  # 1 second loop
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var brown := 0.0
	for i in count:
		var t := float(i) / rate
		# Engine harmonics (mild detune-ish stack).
		var eng: float = sin(t * TAU * 48.0) * 0.55
		eng += sin(t * TAU * 96.0) * 0.22
		eng += sin(t * TAU * 144.0) * 0.12
		# Brown-noise rumble (tracks / chassis).
		var white: float = randf_range(-1.0, 1.0)
		brown = clamp(brown + 0.02 * white, -1.5, 1.5) * 0.98
		var rumble: float = brown * 0.35
		# Slow exhaust lope.
		var lope: float = 0.75 + 0.25 * sin(t * TAU * 2.0)
		var s: float = (eng * 0.7 + rumble) * lope * 0.5
		var v := int(clamp(s, -1.0, 1.0) * 32767.0)
		if v < 0:
			v += 65536
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = rate
	stream.stereo = false
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = count
	stream.data = bytes
	return stream


# --- Explosions / barrels --------------------------------------------------

func _spawn_explosion(pos: Vector2, radius: float, core: Color, mid: Color,
		edge: Color, ring: bool = false) -> void:
	_explosions.append({"pos": pos, "t": 0.0, "dur": 0.4, "r_max": radius,
		"core": core, "mid": mid, "edge": edge, "ring": ring})
	queue_redraw()


func _spawn_explosion_vfx(pos: Vector2, radius: float, _core: Color, _mid: Color,
		_edge: Color) -> void:
	Feel.kill(pos, radius)
	_play_sfx(_boom_stream, 1.0)
	# Barrels / chain blasts are T2 events too: same music duck as a direct kill.
	_duck_music_kill()


func _on_explosion_detonated(event: ExplosionEvent) -> void:
	_spawn_explosion_vfx(event.position, event.explosion_radius,
		C_EXPL_CORE, C_EXPL_MID, C_EXPL_EDGE)


# --- Power-up drops (#14; ADR-0016) ------------------------------------------
# The PowerupDirector (autoload, no arena geometry) DECIDES that/what drops and
# emits pickup_spawn_requested; the Arena owns instantiation and placement.

## WaveManager hook: every cleared wave guarantees exactly one drop (rule 17).
## GDD override keys are 1-based; the Director converts from these 0-based
## campaign indices.
func _on_wave_completed(wave_index: int) -> void:
	PowerupDirector.on_wave_cleared(
		GameDirector.get_current_level_index(), wave_index)


## Director hook: instantiate the Pickup. Kill/barrel drops land at the event
## position (already walkable); wave-clear drops are rejection-sampled into the
## center disk — away from the player and clear of wall geometry (rule 18).
func _on_pickup_spawn_requested(kind: int, pos: Vector2, is_wave_clear: bool) -> void:
	var cfg: PickupConfig = PowerupDirector.get_pickup_config()
	var spawn_pos := pos
	if is_wave_clear:
		var player_pos := _tank.global_position if is_instance_valid(_tank) else Vector2.ZERO
		spawn_pos = _pickup_planner.sample_wave_position(
			Vector2.ZERO, cfg.wave_spawn_center_radius_px, cfg.pickup_spawn_clear_px,
			player_pos, get_world_2d().direct_space_state, _pickup_rng)
	# Rule 19: overlapping pickups nudge apart instead of merging. Checked
	# BEFORE adding the new node so it never collides with itself.
	spawn_pos = _pickup_planner.nudge_off_pickups(
		spawn_pos, get_tree().get_nodes_in_group("pickups"), _pickup_rng)
	# Drops are triggered by a kill, so this handler runs inside a physics
	# query flush (bullet body_entered -> damage -> death -> wave cleared).
	# Adding an Area2D now registers its collision shape mid-flush and Godot
	# rejects it: "Can't change this state while flushing queries" (2026-11-16).
	# Defer the mount until the physics step is over.
	_mount_pickup_deferred.call_deferred(kind, spawn_pos)


## Deferred half of [_on_pickup_spawn_requested]: runs after the physics query
## flush so the pickup's Area2D shape can legally enter the space.
func _mount_pickup_deferred(kind: int, spawn_pos: Vector2) -> void:
	var pickup: Area2D = PICKUP_SCENE.instantiate()
	add_child(pickup)
	pickup.global_position = spawn_pos
	pickup.configure(kind)


## Director hook: apply a requested invulnerability window to the player
## (SHIELD pickup + max-level ⭐→🛡 conversion). refresh=true so a re-pickup
## mid-window resets to the full duration (ADR-0017). Damage is immune while
## knockback still shoves (DamageableComponent2D tier-C path).
func _on_shield_granted(source: StringName, duration_ms: float) -> void:
	if _damageable != null:
		_damageable.add_invulnerability(int(round(duration_ms)), source, true)


## Director hook: return-to-menu / campaign restart strips both powerup shield
## sources from the player (AC-5; scene teardown frees the timers otherwise).
func _on_shields_cleared() -> void:
	if _damageable != null:
		_damageable.remove_invulnerability(PowerupDirector.SOURCE_POWERUP_SHIELD)
		_damageable.remove_invulnerability(PowerupDirector.SOURCE_STAR_CAP)


## Director hook (rule 15 / ADR-0018): execute the AIRSTRIKE. The Director only
## decides; the Arena owns the player node (instigator) and the scene tree, so
## it allocates one shared action_id and runs the stateless executor. Normal
## enemies take DamageConfig.max_damage_per_hit (lethal, clamped by the
## component anyway); elites take the flat pickup-config heavy hit (M3 seam:
## no elite predicate in the MVP, so every enemy is executed). Wave counting,
## energy (flat #13 third tier), the profile-5 drop filter and the merged
## EXPLOSION hit-stop all engage through the normal damage pipeline.
func _on_airstrike_requested() -> void:
	if not is_instance_valid(_tank):
		return
	var pickup_cfg: PickupConfig = PowerupDirector.get_pickup_config()
	var damage_cfg = ConfigCatalog.get_typed(&"damage", DamageConfig) as DamageConfig
	var lethal_amount: float = damage_cfg.max_damage_per_hit if damage_cfg != null else 999.0
	var action_id := CombatEventBus.allocate_action_id()
	AirstrikeExecutor.execute(self, _tank, action_id,
		lethal_amount, pickup_cfg.airstrike_heavy_damage)


func _on_projectile_impacted(pos: Vector2, normal: Vector2, _from_player: bool) -> void:
	Feel.impact(pos, normal)
	if _vfx != null:
		_vfx.spawn_bullet_hole(pos)


func _update_explosions(d: float) -> void:
	var i := _explosions.size() - 1
	while i >= 0:
		var ex: Dictionary = _explosions[i]
		ex.t += d
		if ex.t >= ex.dur:
			_explosions.remove_at(i)
		i -= 1


## Check player bullets against "explosives" group barrels. On hit: call
## trigger_explosion() (frozen ADR-0013 signature) and destroy the bullet.
## Chain reaction is handled by ExplosionSystem.
func _update_barrel_bullet_collision() -> void:
	var bullets: Array = get_tree().get_nodes_in_group("projectiles")
	if bullets.is_empty():
		return
	var barrels: Array = get_tree().get_nodes_in_group("explosives")
	if barrels.is_empty():
		return
	for node in bullets:
		if not node is Bullet:
			continue
		var bullet: Bullet = node as Bullet
		if not is_instance_valid(bullet):
			continue
		if bullet.instigator_player_id < 0:
			continue
		for b in barrels:
			if not is_instance_valid(b) or not b.has_method("trigger_explosion"):
				continue
			var barrel_pos: Vector2 = (b as Node2D).global_position
			var hit_r: float = 20.0 + bullet.visual_radius + 1.0
			if bullet.global_position.distance_to(barrel_pos) <= hit_r:
				b.trigger_explosion(
					bullet.instigator,
					b.global_position,
					null,
					bullet.action_id,
					-1,
					-1,
					bullet.instigator.global_position if bullet.instigator != null else barrel_pos,
				)
				bullet.destroy()
				break
