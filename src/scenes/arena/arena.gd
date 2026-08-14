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
const HUD_SCENE := preload("res://src/scenes/ui/hud.tscn")
const ExplosiveComponent = preload("res://src/gameplay/explosions/explosive_component.gd")
const ExplosionEvent = preload("res://src/gameplay/explosions/explosion_event.gd")
# Purchased licensed SFX (aigei.com) — proprietary, private-repo only. Reused
# AudioStreamPlayer so play() restarts/cuts any lingering tail on rapid parries.
const DUANG_SFX := preload("res://assets/audio/duang_parry.mp3")
# Purchased licensed SFX (aigei.com) — proprietary, private-repo only.
const LASER_SFX := preload("res://assets/audio/laser_biu.mp3")
# Purchased licensed SFX (aigei.com) - proprietary, private-repo only.
const FIRE_SFX := preload("res://assets/audio/fire.mp3")

# --- Feedback tuning (carried verbatim from the validated vertical slice) ---
const SHAKE_PARRY := 16.0
const SHAKE_HIT := 8.0
const SHAKE_EXPL := 22.0
const C_PARRY := Color("#FFD700")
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
var _weapon: MainWeapon
var _duang: DuangParryComponent
var _laser: LaserWeaponComponent
var _turret_parent: Node2D
var _hud: HUD
var _sfx: AudioStreamPlayer
var _laser_sfx: AudioStreamPlayer
var _gun_sfx: AudioStreamPlayer
var _boom_stream: AudioStreamWAV

var _player_slot: int = 0
var _kill_count: int = 0
var _enemies_remaining: int = 0
var _duang_state: int = 0
var _laser_ready: bool = false

# Run outcome state.
var _ending: bool = false
var _end_timer: float = 0.0
var _run_over: bool = false
var _won: bool = false

# Impact feedback.
var _camera: Camera2D
var _shake_trauma: float = 0.0
var _flash_rect: ColorRect
var _flash_color: Color = Color(1, 1, 1, 0)
var _debris: Array = []
var _explosions: Array = []
var _parry_rings: Array = []


func _ready() -> void:
	randomize()

	# Dark backdrop (viewport space around the origin).
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.07, 0.10)
	bg.size = Vector2(1920, 1080)
	bg.position = Vector2(-960, -540)
	bg.z_index = -100
	add_child(bg)

	_turret_parent = Node2D.new()
	_turret_parent.name = "Turrets"
	add_child(_turret_parent)

	# Tank's @onready children need a frame to resolve.
	await _spawn_tank()
	_spawn_from_markers()

	# Camera follows the tank via manual lerp (NOT engine position_smoothing,
	# which smooths the shake offset too and made hits mushy). Lerp (follow) and
	# offset (shake) stay independent channels.
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.global_position = _tank.global_position
	_camera.make_current()

	_build_feedback()

	# Fresh-run economy (Resources is an autoload and survives scene reloads).
	Resources.register_player(_player_slot)
	Resources.reset_player(_player_slot)

	_wire_signals()
	_sync_hud()

	InputReader.register_aim_source(_tank)
	print("[arena] ready — WASD move, mouse aim, LMB fire, RMB laser, SPACE duang, R restart, Esc menu")


func _process(delta: float) -> void:
	_update_vfx(delta)
	_update_run_state(delta)
	if _tank != null and is_instance_valid(_tank):
		_refresh_hud()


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
				if child.name.begins_with("TurretSpawn"):
					_spawn_turret(node.global_position)
				elif child.name.begins_with("BarrelSpawn"):
					_spawn_barrel(node.global_position)


func _spawn_turret(pos: Vector2) -> void:
	var turret: RedTurret = TURRET_SCENE.instantiate() as RedTurret
	_turret_parent.add_child(turret)
	turret.global_position = pos
	turret.died.connect(_on_turret_died)
	_enemies_remaining += 1


func _spawn_barrel(pos: Vector2) -> void:
	var barrel: ExplosiveComponent = ExplosiveComponent.new()
	barrel.name = "Barrel"
	add_child(barrel)
	barrel.global_position = pos


# ---------------------------------------------------------------------------
# Build / wire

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
	_sfx.bus = "Master"
	_sfx.volume_db = linear_to_db(0.6)
	add_child(_sfx)

	_laser_sfx = AudioStreamPlayer.new()
	_laser_sfx.stream = LASER_SFX
	_laser_sfx.bus = "Master"
	add_child(_laser_sfx)

	_gun_sfx = AudioStreamPlayer.new()
	_gun_sfx.stream = FIRE_SFX
	_gun_sfx.bus = "Master"
	add_child(_gun_sfx)

	_boom_stream = _make_boom()


func _wire_signals() -> void:
	CombatEventBus.explosion_detonated.connect(_on_explosion_detonated)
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
	_end_timer = END_DELAY_SEC
	_hud.show_banner("AREA CLEARED" if won else "YOU DIED", END_DELAY_SEC)


func _update_run_state(delta: float) -> void:
	if not _ending:
		return
	_end_timer -= delta
	if _end_timer <= 0.0 and not _run_over:
		_run_over = true
		_hud.show_result(_won)
		if not _won and _tank != null and is_instance_valid(_tank):
			# Freeze the wreck in place (stops movement/weapons); VFX keep going.
			_tank.process_mode = Node.PROCESS_MODE_DISABLED


# ---------------------------------------------------------------------------
# Signal handlers

func _on_health_changed(_entity: int, old: int, new: int, _max: int) -> void:
	if new < old:
		_hud.show_banner("-%d HP" % (old - new), 1.0)


func _on_damage_taken(_entity: int, event: DamageEvent) -> void:
	_add_trauma(SHAKE_HIT)
	_flash(Color(1.0, 0.3, 0.25), 0.28)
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


func _on_turret_died(turret: RedTurret) -> void:
	_kill_count += 1
	_enemies_remaining = max(0, _enemies_remaining - 1)
	_hud.set_kills(_kill_count)
	_hud.set_enemies_remaining(_enemies_remaining)
	_spawn_debris(turret.global_position, 14, C_ENEMY)
	# VFX-only turret death burst (ring + debris + boom). Does NOT trigger the
	# production ExplosionSystem — this is just visual feedback.
	_spawn_explosion_vfx(turret.global_position, 155.0, C_EXPL_CORE, C_EXPL_MID, C_EXPL_EDGE)
	if _enemies_remaining == 0:
		_begin_end(true)


func _on_tank_died(_entity: int, _killer: int, _dtype: int, _pos: Vector2) -> void:
	_begin_end(false)


func _on_parry_succeeded(ids: Array, pos: Vector2, _action: int) -> void:
	if _sfx != null:
		_sfx.play()
	_add_trauma(SHAKE_PARRY)
	_flash(C_PARRY, 0.2)
	var at: Vector2 = _tank.global_position if _tank != null else pos
	_spawn_debris(at, 10, C_PARRY)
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


func _on_gun_fired(_aim: Vector2, _muzzle: Vector2) -> void:
	if _gun_sfx != null:
		_gun_sfx.play()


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


# --- Impact feedback -------------------------------------------------------

func _update_vfx(delta: float) -> void:
	_shake_trauma = max(0.0, _shake_trauma - delta * 1.5)
	var amt: float = _shake_trauma * _shake_trauma * 26.0
	if _camera != null and _tank != null:
		_camera.global_position = _camera.global_position.lerp(_tank.global_position, 0.12)
		_camera.offset = Vector2(randf_range(-amt, amt), randf_range(-amt, amt))
	_flash_color.a = move_toward(_flash_color.a, 0.0, delta * 4.0)
	if _flash_rect != null:
		_flash_rect.color = _flash_color
	_update_debris(delta)
	_update_explosions(delta)
	_update_barrel_bullet_collision()
	_update_parry_rings(delta)
	queue_redraw()


func _add_trauma(amount: float) -> void:
	_shake_trauma = min(1.0, _shake_trauma + amount / 24.0)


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


# --- Synthesized boom ------------------------------------------------------

func _play_sfx(stream: AudioStream, pitch: float = 1.0) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.pitch_scale = pitch
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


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


# --- Explosions / barrels --------------------------------------------------

func _spawn_explosion(pos: Vector2, radius: float, core: Color, mid: Color,
		edge: Color, ring: bool = false) -> void:
	_explosions.append({"pos": pos, "t": 0.0, "dur": 0.4, "r_max": radius,
		"core": core, "mid": mid, "edge": edge, "ring": ring})
	_add_trauma(SHAKE_EXPL)
	queue_redraw()


func _spawn_explosion_vfx(pos: Vector2, radius: float, core: Color, mid: Color,
		edge: Color) -> void:
	_spawn_explosion(pos, radius, core, mid, edge, false)
	_spawn_debris(pos, 16, mid)
	_play_sfx(_boom_stream, 1.0)


func _on_explosion_detonated(event: ExplosionEvent) -> void:
	_spawn_explosion_vfx(event.position, event.explosion_radius,
		C_EXPL_CORE, C_EXPL_MID, C_EXPL_EDGE)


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
