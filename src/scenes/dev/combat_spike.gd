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
# Screen-shake amounts (vertical-slice main.gd:87-89).
const SHAKE_PARRY := 16.0
const SHAKE_HIT := 8.0
# Feedback colors (vertical-slice main.gd:94, 99).
const C_PARRY := Color("#FFD700")
const C_ENEMY := Color("#FF5A3C")
const C_FAIL := Color(1.0, 0.3, 0.3)  # parry miss ring (vertical-slice main.gd:1024)
# Hit knockback (vertical-slice main.gd:633: vel += dir*220). force is px/s^2
# (mass=1), 100ms duration => +220 px/s velocity, matching the prototype shove.
const KNOCKBACK_FORCE_HIT := 2200.0
const KNOCKBACK_DURATION_MS := 100
# Screen-shake amount for explosions (vertical-slice main.gd:88).
const SHAKE_EXPL := 22.0
# Explosion colors (vertical-slice main.gd:100-102).
const C_EXPL_CORE := Color("#FFE680")
const C_EXPL_MID := Color("#FF8A1A")
const C_EXPL_EDGE := Color("#C82E0E")
# Barrel / chain constants (vertical-slice main.gd:57-63, 96).
const BARREL_R := 20.0
const C_BARREL := Color("#FFB800")
const CHAIN_LINK_RADIUS := 200.0
const FUSE_HOP_DELAY := 0.13
const FUSE_WARN := 0.22
const EXPL_RADIUS := 155.0
const EXPL_DMG := 60.0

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
var _boom_stream: AudioStreamWAV
var _kill_count: int = 0
var _player_slot: int = 0
var _duang_state: int = 0
var _laser_ready: bool = false
# Impact feedback (vertical-slice main.gd:116, 135-136).
var _camera: Camera2D
var _shake_trauma: float = 0.0
var _flash_rect: ColorRect
var _flash_color: Color = Color(1, 1, 1, 0)
var _debris: Array = []
var _explosions: Array = []
var _barrels: Array = []
var _parry_rings: Array = []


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
	_spawn_barrels()

	# Camera follows the tank via manual lerp (vertical-slice main.gd:776), NOT
	# engine position_smoothing -- smoothing smooths the shake offset too, so
	# hits felt mushy while moving. Lerp (follow) and offset (shake) stay
	# independent channels, matching the prototype.
	_camera = Camera2D.new()
	add_child(_camera)
	_camera.global_position = _tank.global_position
	_camera.make_current()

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

	# Full-screen flash overlay (vertical-slice main.gd:179-183).
	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash_rect.color = Color(0, 0, 0, 0)
	hud_layer.add_child(_flash_rect)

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

	# Synthesized boom for explosions (vertical-slice main.gd:850-872).
	_boom_stream = _make_boom()

	# Wire economy/feedback signals for the HUD and kill counter.
	Resources.register_player(_player_slot)
	Resources.energy_gained.connect(_on_energy_gained)
	CombatEventBus.combat_entity_died.connect(_on_entity_died)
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

	InputReader.register_aim_source(_tank)
	print("[combat_spike] ready — WASD move, mouse aim, LMB fire, RMB laser, SPACE duang, R reset")


func _process(delta: float) -> void:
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
	_update_vfx(delta)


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


func _on_damage_taken(_entity: int, event: DamageEvent) -> void:
	# Flash + shake on every hit, including i-frame blocks (health_changed only
	# fires on actual HP loss, so i-frame hits had no feedback before).
	_add_trauma(SHAKE_HIT)
	_flash(Color(1.0, 0.3, 0.25), 0.28)
	# Prototype shoves the tank on every hit (main.gd:633: vel += dir*220).
	# Production knockback is ~20x weaker (force=100, 100ms, mass=1 => ~10px/s)
	# and never enters KNOCKBACK for the player (triggers=false), so the shove
	# was drowned out by movement -- only the ~3px camera shake remained, which
	# motion masks. Re-apply prototype-grade recoil (+220px/s, KNOCKBACK state)
	# for real and hit-i-frame hits; skip active-skill i-frames (duang/dash).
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
	_flash_banner("%s (now %d)" % [label, new_energy])


func _on_entity_died(event: DamageEvent) -> void:
	# Bus-level death (any entity). Player-attributed kills already counted via
	# _on_turret_died below; this is kept for future encounter scoring.
	pass


func _on_turret_died(turret: RedTurret) -> void:
	_kill_count += 1
	_spawn_debris(turret.global_position, 14, C_ENEMY)
	_explode_barrel_at(turret.global_position)


func _on_tank_died(_entity: int, _killer: int, _dtype: int, _pos: Vector2) -> void:
	_flash_banner("YOU DIED — retained %d energy — press R" % Resources.get_current_energy(_player_slot))


func _on_parry_succeeded(ids: Array, _pos: Vector2, _action: int) -> void:
	# The 85ms full freeze is requested by the component; restart the purchased
	# clang so it cuts any prior tail and plays through the freeze (AudioServer
	# keeps ticking at time_scale=0).
	if _sfx != null:
		_sfx.play()
	_add_trauma(SHAKE_PARRY)
	_flash(C_PARRY, 0.2)
	_spawn_debris(_tank.global_position if _tank != null else _pos, 10, C_PARRY)
	_spawn_explosion(_tank.global_position if _tank != null else _pos, 110.0, C_PARRY, C_PARRY, C_PARRY, true)
	_flash_banner("DUANG! reflected %d (+70)" % ids.size())


func _on_parry_missed(_pos: Vector2) -> void:
	_spawn_parry_ring(_tank.global_position if _tank != null else _pos, C_FAIL)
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


func _draw() -> void:
	# Barrels: chain network lines (vertical-slice main.gd:919-931).
	var bn := _barrels.size()
	for i in bn:
		var a: Dictionary = _barrels[i]
		for j in range(i + 1, bn):
			var b: Dictionary = _barrels[j]
			if a.pos.distance_to(b.pos) <= CHAIN_LINK_RADIUS:
				var lit: bool = a.fuse >= 0.0 or b.fuse >= 0.0
				draw_line(a.pos, b.pos, Color(C_BARREL.r, C_BARREL.g, C_BARREL.b, 0.85 if lit else 0.22), 3.0 if lit else 1.5)
	# Barrels: body + fuse ring (vertical-slice main.gd:932-949).
	for br in _barrels:
		var fusing: bool = br.fuse >= 0.0
		var base_c: Color = C_BARREL
		if fusing:
			var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.04)
			base_c = Color(1.0, 0.35 + 0.3 * pulse, 0.1)
		elif br.hitflash > 0.0:
			base_c = Color.WHITE
		draw_circle(br.pos, BARREL_R, Color(0.2, 0.15, 0.05))
		draw_circle(br.pos, BARREL_R - 3.0, base_c)
		draw_rect(Rect2(br.pos - Vector2(4, 4), Vector2(8, 8)), Color(0.3, 0.2, 0.0), true)
		if fusing and br.fuse_max > 0.0:
			var p: float = 1.0 - clamp(br.fuse / br.fuse_max, 0.0, 1.0)
			var r: float = lerp(BARREL_R + 14.0, BARREL_R + 2.0, p)
			draw_arc(br.pos, r, -PI / 2.0, -PI / 2.0 + TAU * p, 24,
				Color(1.0, 0.4, 0.1, 0.9), 3.0)
	# Parry miss rings: red arc fragments that drift and fade (wind-drift feel).
	for pr in _parry_rings:
		var p: float = clamp(pr.t / pr.dur, 0.0, 1.0)
		var a: float = 1.0 - p
		var r: float = pr.radius * (1.0 + 0.2 * p)
		var sa: float = pr.angle_center - pr.angle_span * 0.5
		var ea: float = pr.angle_center + pr.angle_span * 0.5
		var col: Color = pr.color
		draw_arc(pr.pos, r, sa, ea, 10, Color(col.r, col.g, col.b, a * 0.5), 2.5)
	# Explosions: 3-layer filled circles or ring-only (vertical-slice main.gd:1026-1035).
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
	# Debris (vertical-slice main.gd:1037-1040).
	for de in _debris:
		var a: float = clamp(de.t * 2.0, 0.0, 1.0)
		var s: float = de.size
		draw_rect(Rect2(de.pos - Vector2(s, s) * 0.5, Vector2(s, s)),
			Color(de.color.r, de.color.g, de.color.b, a), true)


# --- Impact feedback (vertical-slice main.gd:729, 747-766, 772-775) ---------

func _update_vfx(delta: float) -> void:
	# Screen shake: trauma decays and squares into a pixel offset.
	_shake_trauma = max(0.0, _shake_trauma - delta * 1.5)
	var amt: float = _shake_trauma * _shake_trauma * 26.0
	if _camera != null and _tank != null:
		# Manual follow (vertical-slice main.gd:776): lerp toward the tank,
		# then layer the shake offset on top -- two independent channels.
		_camera.global_position = _camera.global_position.lerp(_tank.global_position, 0.12)
		_camera.offset = Vector2(randf_range(-amt, amt), randf_range(-amt, amt))
	# Screen flash: alpha fades back to zero.
	_flash_color.a = move_toward(_flash_color.a, 0.0, delta * 4.0)
	if _flash_rect != null:
		_flash_rect.color = _flash_color
	# Debris: integrate and redraw while any are alive.
	_update_debris(delta)
	_update_explosions(delta)
	_update_barrels(delta)
	_check_barrel_bullet_collision()
	_update_parry_rings(delta)
	if not _debris.is_empty() or not _explosions.is_empty() or not _barrels.is_empty() or not _parry_rings.is_empty():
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


func _flash_banner(text: String) -> void:
	if _banner != null:
		_banner.text = text


# --- Parry ring fragments: soft arcs that drift and fade (wind-drift feel) ---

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


# --- Synthesized boom sound (vertical-slice main.gd:850-872) ---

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


# --- Explosions / barrels (vertical-slice main.gd:278-282, 642-710, 728-735) ---

func _make_barrel(pos: Vector2) -> Dictionary:
	return {"pos": pos, "hp": 14.0, "hitflash": 0.0, "fuse": -1.0, "fuse_max": 1.0}


func _spawn_barrels() -> void:
	# Seven barrels in a tight horizontal line ~140px apart (within
	# CHAIN_LINK_RADIUS=200) so the chain reaction is easy to trigger
	# and highly visible. Two isolated barrels for single-target testing.
	var spots: Array[Vector2] = [
		Vector2(-280, -40), Vector2(-140, -40), Vector2(0, -40),
		Vector2(140, -40), Vector2(280, -40), Vector2(420, -40),
		Vector2(560, -20),
		Vector2(-350, 180), Vector2(300, 220),
	]
	for spot in spots:
		_barrels.append(_make_barrel(spot))


func _spawn_explosion(pos: Vector2, radius: float, core: Color, mid: Color,
		edge: Color, ring: bool = false) -> void:
	_explosions.append({"pos": pos, "t": 0.0, "dur": 0.4, "r_max": radius,
		"core": core, "mid": mid, "edge": edge, "ring": ring})
	_add_trauma(SHAKE_EXPL)
	queue_redraw()


func _explode_barrel_at(pos: Vector2) -> void:
	_spawn_explosion(pos, EXPL_RADIUS, C_EXPL_CORE, C_EXPL_MID, C_EXPL_EDGE, false)
	_spawn_debris(pos, 16, C_EXPL_MID)
	_play_sfx(_boom_stream, 1.0)
	# Damage nearby turrets (prototype falloff: 1 - dist / range, main.gd:688-692).
	if _turret_parent != null:
		for child in _turret_parent.get_children():
			if not is_instance_valid(child) or not child is RedTurret:
				continue
			var dist := pos.distance_to(child.global_position)
			if dist <= EXPL_RADIUS + 24.0:
				var falloff := 1.0 - dist / (EXPL_RADIUS + 24.0)
				var comp := child.get_node_or_null("DamageableComponent2D") as DamageableComponent2D
				if comp != null and is_instance_valid(comp):
					comp.take_damage(EXPL_DMG * falloff, _tank, child,
						DamageEvent.DamageType.DIRECT, pos, false, -1.0,
						(child.global_position - pos).normalized() if dist > 1.0 else Vector2.RIGHT,
						-1, -1, -1, -1, 0, 1.0)
	# Damage player if in range (prototype: dmg*0.5, main.gd:703-706).
	if _tank != null and is_instance_valid(_tank) and _damageable != null:
		var pd := pos.distance_to(_tank.global_position)
		if pd <= EXPL_RADIUS + 22.0:
			var falloff := 1.0 - pd / (EXPL_RADIUS + 22.0)
			_damageable.take_damage(EXPL_DMG * 0.5 * falloff, _tank, _tank,
				DamageEvent.DamageType.DIRECT, pos, false, -1.0,
				(_tank.global_position - pos).normalized() if pd > 1.0 else Vector2.RIGHT,
				-1, -1, -1, -1, 0, 1.0)
	# Destroy nearby enemy bullets (prototype main.gd:707-709).
	for node in get_tree().get_nodes_in_group("projectiles"):
		if not node is Bullet:
			continue
		var bullet: Bullet = node as Bullet
		if not is_instance_valid(bullet):
			continue
		if bullet.instigator_player_id < 0:
			if pos.distance_to(bullet.global_position) <= EXPL_RADIUS:
				bullet.destroy()
	# Chain-ignite nearby idle barrels (vertical-slice main.gd:693-702).
	for br in _barrels:
		if br.fuse >= 0.0:
			continue
		var dd: float = (br.pos as Vector2).distance_to(pos)
		if dd <= CHAIN_LINK_RADIUS:
			var hop: float = FUSE_HOP_DELAY * clamp(dd / CHAIN_LINK_RADIUS, 0.3, 1.0)
			_ignite_barrel(br, hop)


func _ignite_barrel(br: Dictionary, fuse_time: float) -> void:
	if br.fuse >= 0.0:
		return
	br.fuse = fuse_time
	br.fuse_max = fuse_time
	br.hp = 0.0


func _damage_barrel(br: Dictionary, dmg: float) -> void:
	if br.fuse >= 0.0:
		return
	br.hp -= dmg
	br.hitflash = 0.08
	if br.hp <= 0.0:
		_ignite_barrel(br, FUSE_WARN)


func _update_explosions(d: float) -> void:
	var i := _explosions.size() - 1
	while i >= 0:
		var ex: Dictionary = _explosions[i]
		ex.t += d
		if ex.t >= ex.dur:
			_explosions.remove_at(i)
		i -= 1


func _update_barrels(d: float) -> void:
	var i := _barrels.size() - 1
	while i >= 0:
		var br: Dictionary = _barrels[i]
		br.hitflash = max(0.0, br.hitflash - d)
		if br.fuse >= 0.0:
			br.fuse -= d
			if br.fuse <= 0.0:
				var barrel_pos: Vector2 = br.pos
				_barrels.remove_at(i)
				_explode_barrel_at(barrel_pos)
		i -= 1


func _check_barrel_bullet_collision() -> void:
	var nodes: Array = get_tree().get_nodes_in_group("projectiles")
	for node in nodes:
		if not node is Bullet:
			continue
		var bullet: Bullet = node as Bullet
		if not is_instance_valid(bullet):
			continue
		if bullet.instigator_player_id < 0:
			continue
		for br in _barrels:
			if bullet.global_position.distance_to(br.pos) <= BARREL_R + bullet.visual_radius + 1.0:
				_damage_barrel(br, bullet.damage)
				bullet.destroy()
				break
