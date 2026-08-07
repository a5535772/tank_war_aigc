# PROTOTYPE - NOT FOR PRODUCTION
# Question: Does the full Duang-parry -> explosion -> resource -> charged-shot
# loop hold together as a scripted 30-second combat encounter that reads as
# "the game we want to make"?
# Date: 2026-08-07
#
# Throwaway vertical-slice prototype. Tuning values are carried over from the
# feel-loop-concept prototype (PROCEED 2026-08-04). This one adds:
#   1. A director timeline: waves of enemies, a climax, win/lose + timer.
#   2. REAL Engine.time_scale hit-stop (Duang full-freeze 85ms, big-blast 0.8x
#      60ms) reset on WALL CLOCK in _process — validates ADR-0014's blocking
#      4.6.3 spike by running it, not by writing about it.
#   3. A code-synthesized Duang beep so we can HEAR whether audio keeps playing
#      while time_scale == 0.
# Controls: WASD move, mouse aim, LMB main gun, SPACE Duang parry,
#           RMB charged laser (when full), R reset.
extends Node2D

# ---------- Tunables (carried from feel-loop-concept, PROCEED-tested) ----------
const ARENA := Rect2(-1100, -750, 2200, 1500)
const TARGET_TIME := 30.0

# Player movement: "heavy sports car"
const MAX_SPEED := 460.0
const ACCEL := 1500.0
const BRAKE := 1200.0
const BODY_TURN_RATE := 10.0

const PLAYER_R := 22.0
const MAX_HEALTH := 100.0
const AMMO_MAX := 6
const AMMO_REGEN := 1.4
const FIRE_COOLDOWN := 0.16
const BULLET_SPEED := 950.0
const BULLET_DMG := 18.0

# Duang parry
const PARRY_WINDOW := 0.22
const PARRY_COOLDOWN := 0.45
const PARRY_RADIUS := 78.0
const PARRY_KNOCKBACK := 420.0
const PARRY_FREE_RECHARGE := 5.0
const PARRY_ENERGY_COST := 30.0
const PARRY_SUCCESS_ENERGY := 70.0

# Charged weapon
const CHARGE_MAX := 100.0
const CHARGE_PER_KILL := 25.0
const CHARGED_RADIUS := 170.0
const CHARGED_DMG := 90.0
const LASER_RANGE := 1500.0
const LASER_WIDTH := 26.0
const LASER_DUR := 0.22

# Explosions / barrels — Gangplank-style: player touches one off, a visible
# fuse hops barrel-to-barrel and a line of blasts walks into the enemy.
const BARREL_R := 20.0
const BARREL_HP := 14.0
const EXPL_RADIUS := 155.0
const EXPL_DMG := 60.0
const CHAIN_LINK_RADIUS := 200.0   # how far a fuse hops to the next barrel
const FUSE_HOP_DELAY := 0.13       # seconds per barrel in the ripple (readable)
const FUSE_WARN := 0.22            # how long a caught barrel visibly fuses before blowing

# Enemies
const ENEMY_R := 24.0
const ENEMY_HP := 40.0
const ENEMY_FIRE_INTERVAL := 1.9
const ENEMY_BULLET_SPEED := 340.0
const ENEMY_BULLET_DMG := 14.0
const ENEMY_AIM_RATE := 1.6
const HEAVY_R := 32.0
const HEAVY_HP := 90.0
const HEAVY_FIRE_INTERVAL := 3.2
const HEAVY_BULLET_SPEED := 260.0
const HEAVY_BULLET_DMG := 26.0
const HEAVY_BULLET_R := 11.0
const ELITE_HP := 160.0

# Hit-stop (real Engine.time_scale — the thing we're validating)
const HS_FREEZE_SCALE := 0.0
const HS_FREEZE_MS := 85        # Duang
const HS_SLOW_SCALE := 0.8
const HS_SLOW_MS := 60          # big explosion

# Feel
const SHAKE_PARRY := 16.0
const SHAKE_EXPL := 22.0
const SHAKE_HIT := 8.0

# Colors (art-bible semantic palette, approximate)
const C_PLAYER := Color("#1E5AFF")
const C_PLAYER_TURRET := Color("#8AB0FF")
const C_ENEMY := Color("#FF5A3C")
const C_ENEMY_DARK := Color("#B23020")
const C_BARREL := Color("#FFB800")
const C_PLAYER_BULLET := Color("#E8F1FF")
const C_ENEMY_BULLET := Color("#FF7A4D")
const C_PARRY := Color("#FFD700")
const C_EXPL_CORE := Color("#FFE680")
const C_EXPL_MID := Color("#FF8A1A")
const C_EXPL_EDGE := Color("#C82E0E")
const C_HEAVY := Color("#B061FF")
const C_HEAVY_DARK := Color("#6A2BB0")
const C_HEAVY_BULLET := Color("#D9A8FF")
const C_ARENA := Color("#1B2030")
const C_ARENA_WALL := Color("#39425A")
const C_ELITE := Color("#FF3C8A")

# ---------- Runtime state ----------
var player: Dictionary
var enemies: Array = []
var barrels: Array = []
var bullets: Array = []
var explosions: Array = []
var debris: Array = []
var lasers: Array = []

# Director
var game_time := 0.0
var phase := "INTRO"
var spawned_heavies := false
var spawned_climax := false
var total_enemies := 0
var outcome := ""            # "" | "CLEARED" | "DEAD"
var banner := ""
var banner_t := 0.0

# Hit-stop via real Engine.time_scale
var hs_active := false
var hs_scale := 1.0
var hs_end_msec := 0

# Feel
var shake_trauma := 0.0
var flash_c := Color(1, 1, 1, 0)

# Input edges (gameplay edges live in _physics_process; R lives in _process)
var prev_mouse_left := false
var prev_mouse_right := false
var prev_space := false
var prev_r := false

# Stats
var kills := 0

var camera: Camera2D
var hud: CanvasLayer
var hud_label: RichTextLabel
var flash: ColorRect

# SFX: duang + laser are imported MP3s; boom is code-synthesized.
var snd_duang: AudioStream
var snd_laser: AudioStream
var snd_boom: AudioStreamWAV
var duang_player: AudioStreamPlayer
var laser_player: AudioStreamPlayer

func _ready() -> void:
	randomize()
	Engine.time_scale = 1.0

	camera = Camera2D.new()
	camera.enabled = true
	add_child(camera)

	hud = CanvasLayer.new()
	add_child(hud)
	hud_label = RichTextLabel.new()
	hud_label.position = Vector2(16, 12)
	hud_label.size = Vector2(720, 240)
	hud_label.bbcode_enabled = true
	hud_label.scroll_active = false
	hud_label.selection_enabled = false
	hud_label.add_theme_font_size_override("normal_font_size", 18)
	hud_label.add_theme_color_override("default_color", Color(0.85, 0.92, 1.0))
	hud.add_child(hud_label)

	flash = ColorRect.new()
	flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.color = Color(0, 0, 0, 0)
	hud.add_child(flash)

	snd_duang = load("res://assets/audio/duang_parry.mp3")
	snd_laser = load("res://assets/audio/laser_biu.mp3")
	snd_boom = _make_boom()
	# Dedicated, reused players for one-shot action SFX: calling play() again
	# restarts from the top, so rapid parries/shots never stack on themselves
	# (the silent tail of the ULTRAKILL clip gets cut by the next play).
	duang_player = AudioStreamPlayer.new()
	duang_player.stream = snd_duang
	add_child(duang_player)
	laser_player = AudioStreamPlayer.new()
	laser_player.stream = snd_laser
	add_child(laser_player)

	_build_scene()
	camera.make_current()

# Runs on WALL CLOCK even while Engine.time_scale == 0. This is the whole
# point of the spike: clear the freeze by real time so the game never sticks.
func _process(_delta: float) -> void:
	if hs_active and Time.get_ticks_msec() >= hs_end_msec:
		Engine.time_scale = 1.0
		hs_active = false
		hs_scale = 1.0

	# Reset must work even when frozen.
	var rkey := Input.is_physical_key_pressed(KEY_R)
	if rkey and not prev_r:
		_full_reset()
	prev_r = rkey

# ---------- Scene / director ----------

func _build_scene() -> void:
	# 6 red turrets around the ring
	for pos in [Vector2(-500, -300), Vector2(520, -260), Vector2(-620, 320),
			Vector2(600, 360), Vector2(60, -520), Vector2(-40, 540)]:
		enemies.append(_make_enemy(pos))
	# Barrels laid out to invite chaining from the first second
	for pos in [Vector2(-120, -120), Vector2(120, -80), Vector2(0, 120),
			Vector2(-360, 180), Vector2(380, -200), Vector2(300, 240),
			Vector2(-300, -380), Vector2(720, 220), Vector2(-720, -180)]:
		barrels.append(_make_barrel(pos))
	total_enemies = enemies.size()
	_reset_player()
	_set_banner("VERTICAL SLICE — clear under 30s", 2.5)

func _full_reset() -> void:
	# Always undo time_scale first, no matter what state we're in.
	Engine.time_scale = 1.0
	hs_active = false
	hs_scale = 1.0
	enemies.clear()
	barrels.clear()
	bullets.clear()
	explosions.clear()
	lasers.clear()
	debris.clear()
	shake_trauma = 0.0
	kills = 0
	game_time = 0.0
	phase = "INTRO"
	spawned_heavies = false
	spawned_climax = false
	outcome = ""
	banner = ""
	banner_t = 0.0
	_build_scene()

func _set_banner(text: String, dur: float) -> void:
	banner = text
	banner_t = dur

func _reset_player() -> void:
	player = {
		"pos": Vector2.ZERO, "heading": 0.0, "turret": 0.0, "vel": Vector2.ZERO,
		"hp": MAX_HEALTH, "ammo": AMMO_MAX, "ammo_t": 0.0, "fire_t": 0.0,
		"charge": 0.0, "parry_t": -1.0, "parry_cd": 0.0, "parry_result": "",
		"parry_result_t": 0.0, "iframes": 0.0, "free_stock": 1, "free_t": 0.0,
		"no_energy_t": 0.0, "reward_granted": false,
	}

func _make_enemy(pos: Vector2) -> Dictionary:
	return {"kind": "turret", "pos": pos, "aim": pos.angle_to_point(Vector2.ZERO),
		"fire_t": randf_range(0.6, ENEMY_FIRE_INTERVAL), "hp": ENEMY_HP, "hitflash": 0.0}

func _make_heavy(pos: Vector2) -> Dictionary:
	return {"kind": "heavy", "pos": pos, "aim": pos.angle_to_point(Vector2.ZERO),
		"fire_t": randf_range(1.5, HEAVY_FIRE_INTERVAL), "hp": HEAVY_HP, "hitflash": 0.0}

func _make_elite(pos: Vector2) -> Dictionary:
	return {"kind": "elite", "pos": pos, "aim": pos.angle_to_point(Vector2.ZERO),
		"fire_t": 1.2, "hp": ELITE_HP, "hitflash": 0.0}

func _make_barrel(pos: Vector2) -> Dictionary:
	# fuse < 0 = idle; fuse >= 0 = ignited, counting down to detonation.
	# fuse_max remembers the starting fuse so the ring can show progress.
	return {"pos": pos, "hp": BARREL_HP, "hitflash": 0.0,
		"fuse": -1.0, "fuse_max": 1.0}

func _update_director() -> void:
	if outcome != "":
		return
	# First 3s: warm-up, no spawns.
	if game_time < 3.0:
		phase = "INTRO"
	elif not spawned_heavies and game_time >= 6.0:
		# The unparriable threat arrives.
		for pos in [Vector2(-980, -560), Vector2(1000, 560)]:
			enemies.append(_make_heavy(pos))
			total_enemies += 1
		spawned_heavies = true
		phase = "WAVE2"
		_set_banner("PURPLE shells cannot be parried — DODGE", 2.5)
	elif not spawned_climax and game_time >= 14.0:
		# Climax: two more reds, an elite, and a barrel LINE that walks straight
		# into the elite — ignite the near end and the chain travels to it.
		for pos in [Vector2(-820, -200), Vector2(840, 220)]:
			enemies.append(_make_enemy(pos))
			total_enemies += 1
		enemies.append(_make_elite(Vector2(0, -640)))
		total_enemies += 1
		# A diagonal trail from (0,-260) up to the elite, each within hop range.
		for k in 5:
			barrels.append(_make_barrel(Vector2(0, -260 - k * 88)))
		spawned_climax = true
		phase = "CLIMAX"
		_set_banner("IGNITE THE BARREL LINE", 2.5)
	elif spawned_heavies and not spawned_climax:
		phase = "WAVE1"

	# Win condition: everything that was supposed to spawn has spawned and died.
	if spawned_climax and enemies.is_empty():
		outcome = "CLEARED"
		phase = "CLEARED"
		_set_banner("CLEARED in %.1fs — R to retry" % game_time, 999.0)

# ---------- Simulation ----------

func _physics_process(delta: float) -> void:
	# delta is ALREADY scaled by Engine.time_scale here. At time_scale==0 the
	# game simply stops advancing — that is the full-freeze hit-stop.
	game_time += delta
	_update_director()

	_update_player(delta)
	_update_bullets(delta)
	_update_enemies(delta)
	_update_barrels(delta)
	_update_explosions(delta)
	_update_lasers(delta)
	_update_debris(delta)

	if outcome == "":
		var space := Input.is_physical_key_pressed(KEY_SPACE)
		var ml := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		var mr := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
		if space and not prev_space:
			_try_parry()
		if ml and not prev_mouse_left:
			_try_fire()
		if mr and not prev_mouse_right:
			_try_charged()
		prev_space = space
		prev_mouse_left = ml
		prev_mouse_right = mr

	if banner_t > 0.0:
		banner_t = max(0.0, banner_t - delta)
	_shake_decay(delta)
	_update_hud()
	queue_redraw()

func _update_player(d: float) -> void:
	var ix := 0.0
	var iy := 0.0
	if Input.is_physical_key_pressed(KEY_D): ix += 1.0
	if Input.is_physical_key_pressed(KEY_A): ix -= 1.0
	if Input.is_physical_key_pressed(KEY_S): iy += 1.0
	if Input.is_physical_key_pressed(KEY_W): iy -= 1.0
	var input_dir := Vector2(ix, iy)
	if input_dir.length() > 1.0:
		input_dir = input_dir.normalized()

	var target_vel := input_dir * MAX_SPEED
	if input_dir.length() > 0.05:
		player.vel = player.vel.move_toward(target_vel, ACCEL * d)
	else:
		player.vel = player.vel.move_toward(Vector2.ZERO, BRAKE * d)

	if player.vel.length() > 40.0:
		var target_heading = player.vel.angle()
		player.heading = _lerp_angle(player.heading, target_heading, BODY_TURN_RATE * d)

	player.pos += player.vel * d
	_clamp_to_arena(player.pos, PLAYER_R)

	var mouse := get_global_mouse_position()
	player.turret = player.pos.angle_to_point(mouse)

	player.fire_t = max(0.0, player.fire_t - d)
	player.parry_cd = max(0.0, player.parry_cd - d)
	player.iframes = max(0.0, player.iframes - d)
	player.parry_result_t = max(0.0, player.parry_result_t - d)
	player.no_energy_t = max(0.0, player.no_energy_t - d)
	if player.parry_t >= 0.0:
		player.parry_t -= d
		if player.parry_t < 0.0 and player.parry_result == "":
			player.parry_result = "MISS"
			player.parry_result_t = 0.6
			player.parry_cd = PARRY_COOLDOWN

	if player.free_stock < 1:
		player.free_t += d
		if player.free_t >= PARRY_FREE_RECHARGE:
			player.free_t = 0.0
			player.free_stock = 1

	player.ammo_t += d
	if player.ammo_t >= 1.0 / AMMO_REGEN and player.ammo < AMMO_MAX:
		player.ammo_t = 0.0
		player.ammo = min(AMMO_MAX, player.ammo + 1)

	if player.parry_t > 0.0:
		for b in bullets:
			if b.owner != "enemy": continue
			if not b.get("parriable", true): continue
			if b.pos.distance_to(player.pos) <= PARRY_RADIUS + b.r:
				_parry_success(b)

func _try_fire() -> void:
	if player.fire_t > 0.0 or player.ammo <= 0:
		return
	player.fire_t = FIRE_COOLDOWN
	player.ammo -= 1
	var muzzle = player.pos + Vector2.RIGHT.rotated(player.turret) * (PLAYER_R + 8)
	bullets.append({
		"pos": muzzle,
		"vel": Vector2.RIGHT.rotated(player.turret) * BULLET_SPEED + player.vel * 0.3,
		"owner": "player", "r": 4.0, "dmg": BULLET_DMG, "life": 1.6,
	})

func _try_charged() -> void:
	if player.charge < CHARGE_MAX:
		return
	player.charge = 0.0
	var origin = player.pos + Vector2.RIGHT.rotated(player.turret) * (PLAYER_R + 6)
	var dir = Vector2.RIGHT.rotated(player.turret)
	_fire_laser(origin, dir)
	laser_player.play()
	shake_trauma = min(1.0, shake_trauma + SHAKE_EXPL / 24.0)

func _fire_laser(origin: Vector2, dir: Vector2) -> void:
	var hit_point := origin + dir * LASER_RANGE
	var endp: Vector2 = _ray_arena(origin, dir, LASER_RANGE)
	if (endp - origin).length() < (hit_point - origin).length():
		hit_point = endp

	for e in enemies:
		var closest = origin + dir * clamp((e.pos - origin).dot(dir), 0.0, LASER_RANGE)
		if closest.distance_to(e.pos) <= _enemy_radius(e) + LASER_WIDTH * 0.5:
			_damage_enemy(e, CHARGED_DMG, dir)
	var hit_barrels: Array = []
	for br in barrels:
		var closest = origin + dir * clamp((br.pos - origin).dot(dir), 0.0, LASER_RANGE)
		if closest.distance_to(br.pos) <= BARREL_R + LASER_WIDTH * 0.5:
			hit_barrels.append(br)
	for br in hit_barrels:
		barrels.erase(br)
		_spawn_debris(br.pos, 6, C_BARREL)
		_explode(br.pos, EXPL_RADIUS, EXPL_DMG)
	_explode(hit_point, CHARGED_RADIUS, CHARGED_DMG * 0.6)
	lasers.append({"origin": origin, "dir": dir, "length": (hit_point - origin).length(),
		"t": 0.0, "dur": LASER_DUR})

func _ray_arena(origin: Vector2, dir: Vector2, max_range: float) -> Vector2:
	var tmin := max_range
	var p := ARENA.position
	var s := ARENA.size
	if abs(dir.x) > 0.0001:
		var tx1 := (p.x - origin.x) / dir.x
		var tx2 := (p.x + s.x - origin.x) / dir.x
		tmin = min(tmin, max(tx1, tx2))
	if abs(dir.y) > 0.0001:
		var ty1 := (p.y - origin.y) / dir.y
		var ty2 := (p.y + s.y - origin.y) / dir.y
		tmin = min(tmin, max(ty1, ty2))
	return origin + dir * max(0.0, tmin)

func _try_parry() -> void:
	if player.parry_cd > 0.0 or player.parry_t > 0.0:
		return
	if player.free_stock > 0:
		player.free_stock -= 1
	elif player.charge >= PARRY_ENERGY_COST:
		player.charge -= PARRY_ENERGY_COST
	else:
		player.parry_result = "NO ENERGY"
		player.parry_result_t = 0.5
		player.no_energy_t = 0.3
		shake_trauma = min(1.0, shake_trauma + 0.15)
		return
	player.parry_t = PARRY_WINDOW
	player.parry_result = ""
	player.reward_granted = false

func _nearest_enemy(from: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d := INF
	for e in enemies:
		var d = from.distance_squared_to(e.pos)
		if d < best_d:
			best_d = d
			best = e
	return best

func _parry_success(b: Dictionary) -> void:
	b.owner = "reflected"
	var target = _nearest_enemy(b.pos)
	var dir: Vector2
	if not target.is_empty():
		dir = (target.pos - b.pos).normalized()
	else:
		dir = b.vel.normalized()
	b.vel = dir * BULLET_SPEED * 1.9
	b.dmg = BULLET_DMG * 2.5
	b.r = 6.0
	b.life = 2.5

	if player.get("reward_granted", false):
		return
	player.reward_granted = true

	player.ammo = AMMO_MAX
	player.ammo_t = 0.0
	player.charge = min(CHARGE_MAX, player.charge + PARRY_SUCCESS_ENERGY)

	player.parry_result = "DUANG!"
	player.parry_result_t = 0.7
	player.parry_t = -1.0
	player.parry_cd = PARRY_COOLDOWN
	player.iframes = 0.18

	# Real full-freeze hit-stop + the parry SFX (restarts on rapid parries,
	# so it never stacks and the clip's silent tail is cut).
	_request_hitstop(HS_FREEZE_SCALE, HS_FREEZE_MS)
	duang_player.play()
	shake_trauma = min(1.0, shake_trauma + SHAKE_PARRY / 24.0)
	flash_c = Color(C_PARRY.r, C_PARRY.g, C_PARRY.b, 0.35)

	explosions.append({"pos": player.pos, "t": 0.0, "dur": 0.32, "r_max": PARRY_RADIUS * 1.8,
		"core": C_PARRY, "mid": C_PARRY, "edge": Color(1,1,1,0.5), "ring": true})
	for e in enemies:
		var d = e.pos - player.pos
		if d.length() <= PARRY_RADIUS * 1.6:
			e.vel = (d.normalized() * PARRY_KNOCKBACK) if d.length() > 1.0 else Vector2.RIGHT * PARRY_KNOCKBACK
	_spawn_debris(player.pos, 10, C_PARRY)

func _update_bullets(d: float) -> void:
	var i := bullets.size() - 1
	while i >= 0:
		var b: Dictionary = bullets[i]
		b.pos += b.vel * d
		b.life -= d
		var dead = b.life <= 0.0 or not ARENA.has_point(b.pos)
		if not dead:
			dead = _check_bullet_hits(b)
		if dead:
			bullets.remove_at(i)
		i -= 1

func _check_bullet_hits(b: Dictionary) -> bool:
	var friendly: bool = b.owner == "player" or b.owner == "reflected"
	if friendly:
		for e in enemies:
			if b.pos.distance_to(e.pos) <= _enemy_radius(e) + b.r:
				_damage_enemy(e, b.dmg, b.vel.normalized())
				return true
		for br in barrels:
			if b.pos.distance_to(br.pos) <= BARREL_R + b.r:
				_damage_barrel(br, b.dmg)
				return true
	else:
		if player.iframes <= 0.0 and b.pos.distance_to(player.pos) <= PLAYER_R + b.r:
			_damage_player(b.dmg, b.vel.normalized())
			return true
	return false

func _enemy_radius(e: Dictionary) -> float:
	match e.kind:
		"heavy", "elite": return HEAVY_R
		_: return ENEMY_R

func _update_enemies(d: float) -> void:
	var i := enemies.size() - 1
	while i >= 0:
		var e: Dictionary = enemies[i]
		var er: float = _enemy_radius(e)
		if e.has("vel"):
			e.pos += e.vel * d
			e.vel = e.vel.move_toward(Vector2.ZERO, 600.0 * d)
			_clamp_to_arena(e.pos, er)
		e.hitflash = max(0.0, e.hitflash - d)
		var target_aim = e.pos.angle_to_point(player.pos)
		var aim_rate: float = 0.7 if (e.kind == "heavy" or e.kind == "elite") else ENEMY_AIM_RATE
		e.aim = _lerp_angle(e.aim, target_aim, aim_rate * d)
		e.fire_t -= d
		if e.fire_t <= 0.0 and outcome == "":
			if e.kind == "heavy":
				e.fire_t = HEAVY_FIRE_INTERVAL
				_spawn_enemy_bullet(e, HEAVY_BULLET_SPEED, HEAVY_BULLET_DMG, HEAVY_BULLET_R, false, 4.0, true)
			elif e.kind == "elite":
				# Elite fires a tight 3-round spread, all parriable (tells apart from purple).
				e.fire_t = 1.7
				for k in [-1, 0, 1]:
					_spawn_enemy_bullet(e, HEAVY_BULLET_SPEED, 22.0, 8.0, true, 3.2, false, e.aim + k * 0.16)
			else:
				e.fire_t = ENEMY_FIRE_INTERVAL
				_spawn_enemy_bullet(e, ENEMY_BULLET_SPEED, ENEMY_BULLET_DMG, 4.0, true, 3.0, false)
		if e.hp <= 0.0:
			enemies.remove_at(i)
			kills += 1
			var col: Color = C_ELITE if e.kind == "elite" else (C_HEAVY if e.kind == "heavy" else C_ENEMY)
			_spawn_debris(e.pos, 22 if e.kind == "elite" else (18 if e.kind == "heavy" else 14), col)
			player.charge = min(CHARGE_MAX, player.charge + CHARGE_PER_KILL)
		i -= 1

func _spawn_enemy_bullet(e: Dictionary, speed: float, dmg: float, r: float,
		parriable: bool, life: float, heavy: bool, aim_override := 999.0) -> void:
	var aim: float = aim_override if aim_override != 999.0 else e.aim
	var er: float = _enemy_radius(e)
	var muzzle = e.pos + Vector2.RIGHT.rotated(aim) * (er + 8)
	bullets.append({
		"pos": muzzle, "vel": Vector2.RIGHT.rotated(aim) * speed,
		"owner": "enemy", "r": r, "dmg": dmg, "life": life,
		"parriable": parriable, "heavy": heavy,
	})

func _damage_enemy(e: Dictionary, dmg: float, dir: Vector2) -> void:
	e.hp -= dmg
	e.hitflash = 0.08
	if e.has("vel"):
		e.vel += dir * 180.0
	else:
		e.vel = dir * 180.0

func _damage_player(dmg: float, dir: Vector2) -> void:
	player.hp -= dmg
	player.iframes = 0.3
	player.vel += dir * 220.0
	shake_trauma = min(1.0, shake_trauma + SHAKE_HIT / 24.0)
	flash_c = Color(1.0, 0.3, 0.25, 0.28)
	if player.hp <= 0.0:
		player.hp = 0.0
		outcome = "DEAD"
		phase = "DEAD"
		_set_banner("YOU DIED in %.1fs — R to retry" % game_time, 999.0)

func _damage_barrel(br: Dictionary, dmg: float) -> void:
	# Once a barrel is fusing it's committed — ignore further hits.
	if br.fuse >= 0.0:
		return
	br.hp -= dmg
	br.hitflash = 0.08
	if br.hp <= 0.0:
		# Player ignited it: a readable wind-up before the boom so the chain
		# can be set up and read.
		_ignite_barrel(br, FUSE_WARN)

# Idle barrel -> fusing. fuse_time is how long until it blows; fuse_max is kept
# only for the progress ring.
func _ignite_barrel(br: Dictionary, fuse_time: float) -> void:
	if br.fuse >= 0.0:
		return
	br.fuse = fuse_time
	br.fuse_max = fuse_time
	br.hp = 0.0

func _update_barrels(d: float) -> void:
	var i := barrels.size() - 1
	while i >= 0:
		var br: Dictionary = barrels[i]
		br.hitflash = max(0.0, br.hitflash - d)
		if br.fuse >= 0.0:
			br.fuse -= d
			if br.fuse <= 0.0:
				# Detonate. The barrel leaves the world first so the explosion
				# can't re-ignite it. The first/root barrel (longest fuse) is
				# the "big" one that gets slow-mo; chain ripples don't, so the
				# fuse line walks briskly instead of stuttering.
				var is_root: bool = br.fuse_max >= FUSE_WARN * 0.9
				barrels.remove_at(i)
				_explode(br.pos, EXPL_RADIUS, EXPL_DMG, is_root)
		i -= 1

func _explode(pos: Vector2, radius: float, dmg: float, big := false) -> void:
	explosions.append({"pos": pos, "t": 0.0, "dur": 0.4, "r_max": radius,
		"core": C_EXPL_CORE, "mid": C_EXPL_MID, "edge": C_EXPL_EDGE, "ring": false})
	if big or radius >= CHARGED_RADIUS * 0.9:
		_request_hitstop(HS_SLOW_SCALE, HS_SLOW_MS)
	_sfx(snd_boom, 1.0)
	shake_trauma = min(1.0, shake_trauma + SHAKE_EXPL / 24.0)
	_spawn_debris(pos, 16, C_EXPL_MID)

	for e in enemies:
		var dist = e.pos.distance_to(pos)
		if dist <= radius + _enemy_radius(e):
			var falloff = 1.0 - dist / (radius + _enemy_radius(e))
			_damage_enemy(e, dmg * falloff, (e.pos - pos).normalized() if dist > 1.0 else Vector2.RIGHT)
	# Gangplank chain: ignite idle barrels within hop range. Closer barrels get
	# a shorter fuse so the blast visibly WALKS along a line of barrels instead
	# of the whole cluster blowing on one frame.
	for br in barrels:
		if br.fuse >= 0.0:
			continue
		var dd: float = br.pos.distance_to(pos)
		if dd <= CHAIN_LINK_RADIUS:
			var hop: float = FUSE_HOP_DELAY * clamp(dd / CHAIN_LINK_RADIUS, 0.3, 1.0)
			_ignite_barrel(br, hop)
	var pd = player.pos.distance_to(pos)
	if pd <= radius + PLAYER_R and player.iframes <= 0.0:
		var falloff = 1.0 - pd / (radius + PLAYER_R)
		_damage_player(dmg * 0.5 * falloff, (player.pos - pos).normalized() if pd > 1.0 else Vector2.RIGHT)
	for b in bullets:
		if b.owner == "enemy" and b.pos.distance_to(pos) <= radius:
			b.life = 0.0

# Strongest (lowest scale) wins; later end time extends. No stacking, no
# auto-restore of a weaker hit-stop once the stronger clears — MVP behavior,
# exactly as ADR-0014 proposes.
func _request_hitstop(scale: float, duration_ms: int) -> void:
	var end := Time.get_ticks_msec() + duration_ms
	if not hs_active:
		hs_active = true
		hs_scale = scale
		hs_end_msec = end
		Engine.time_scale = scale
		return
	if scale < hs_scale:
		hs_scale = scale
		Engine.time_scale = scale
	if end > hs_end_msec:
		hs_end_msec = end

func _update_explosions(delta: float) -> void:
	flash_c.a = move_toward(flash_c.a, 0.0, delta * 4.0)
	var i := explosions.size() - 1
	while i >= 0:
		var ex: Dictionary = explosions[i]
		ex.t += delta
		if ex.t >= ex.dur:
			explosions.remove_at(i)
		i -= 1

func _update_lasers(delta: float) -> void:
	var i := lasers.size() - 1
	while i >= 0:
		var lz: Dictionary = lasers[i]
		lz.t += delta
		if lz.t >= lz.dur:
			lasers.remove_at(i)
		i -= 1

func _spawn_debris(pos: Vector2, n: int, color: Color) -> void:
	for k in n:
		var a := randf() * TAU
		var sp := randf_range(120.0, 420.0)
		debris.append({
			"pos": pos, "vel": Vector2.RIGHT.rotated(a) * sp,
			"t": randf_range(0.3, 0.6), "color": color,
			"size": randf_range(2.0, 5.0),
		})

func _update_debris(d: float) -> void:
	var i := debris.size() - 1
	while i >= 0:
		var de: Dictionary = debris[i]
		de.pos += de.vel * d
		de.vel = de.vel.move_toward(Vector2.ZERO, 500.0 * d)
		de.t -= d
		if de.t <= 0.0:
			debris.remove_at(i)
		i -= 1

func _clamp_to_arena(pos: Vector2, r: float) -> void:
	pos.x = clamp(pos.x, ARENA.position.x + r, ARENA.position.x + ARENA.size.x - r)
	pos.y = clamp(pos.y, ARENA.position.y + r, ARENA.position.y + ARENA.size.y - r)

func _shake_decay(delta: float) -> void:
	shake_trauma = max(0.0, shake_trauma - delta * 1.5)
	var amt := shake_trauma * shake_trauma * 26.0
	camera.offset = Vector2(randf_range(-amt, amt), randf_range(-amt, amt))
	camera.global_position = camera.global_position.lerp(player.pos, 0.12)
	camera.zoom = Vector2.ONE

func _lerp_angle(a: float, b: float, t: float) -> float:
	return a + wrapf(b - a, -PI, PI) * t

# ---------- Audio (synthesized, no asset files) ----------

func _make_beep(freq: float, dur_ms: int, gain: float, decay_rate: float) -> AudioStreamWAV:
	var rate := 44100
	var count := int(rate * dur_ms / 1000.0)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in count:
		var t := float(i) / rate
		var env := exp(-t * decay_rate * 8.0)
		var s := sin(t * TAU * freq) * env * gain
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

# Doom-style heavy "Duang" impact: a chest-thumping sub-low body whose pitch
# drops, a mid-low thud, a saturated distorted attack transient, then soft
# clipping so it stays thick without blowing up. No high bell partials.
func _make_clang() -> AudioStreamWAV:
	var rate := 44100
	var dur_ms := 420
	var count := int(rate * dur_ms / 1000.0)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	var drive := 2.4
	var norm := tanh(drive)  # normalize soft-clip so max output stays ~1.0
	for i in count:
		var t := float(i) / rate
		# Pitch drops from ~130Hz to ~55Hz — the heavy "DOOM" downward slam.
		var f0 := 55.0 + 75.0 * exp(-t * 16.0)
		# Sub-low chest thump (sits under f0).
		var sub := sin(t * TAU * 48.0) * 0.55 * exp(-t * 9.0)
		# Main body + a couple of low harmonics for the "thud".
		var body := sin(t * TAU * f0) * 0.9
		body += sin(t * TAU * f0 * 2.0) * 0.25 * exp(-t * 18.0)
		body *= exp(-t * 6.0)
		# Saturated noise/grit transient on the attack (8ms).
		var grit: float = 0.0
		if t < 0.008:
			grit = randf_range(-1.0, 1.0) * exp(-t * 420.0) * 0.5
		# A little low square-ish bite at the very start for "impact".
		var bite: float = 0.0
		if t < 0.020:
			bite = sign(sin(t * TAU * f0 * 1.5)) * exp(-t * 180.0) * 0.25
		var raw: float = sub + body + grit + bite
		# Soft saturation gives it weight and glue.
		var s: float = tanh(raw * drive) / norm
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

# Deeper, noisier boom for explosions (vs the old pure 110Hz sine).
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

func _sfx(stream: AudioStream, pitch: float = 1.0) -> void:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.pitch_scale = pitch
	add_child(p)
	p.finished.connect(p.queue_free)
	p.play()

# ---------- HUD ----------

func _update_hud() -> void:
	flash.color = flash_c
	var charge_pct := int(player.charge)
	var parry_fb = player.parry_result if player.parry_result_t > 0.0 else ""
	if player.no_energy_t > 0.0:
		parry_fb = "NO ENERGY"
	var charge_status = "[color=#FFD700]CHARGED — RMB[/color]" if player.charge >= CHARGE_MAX else "charging %d%%" % charge_pct
	var free_text := ""
	if player.free_stock > 0:
		free_text = "[color=#FFD700]● FREE PARRY[/color]"
	else:
		var pct := int(player.free_t / PARRY_FREE_RECHARGE * 100.0)
		free_text = "free parry %d%% (or pay %.0f energy)" % [pct, PARRY_ENERGY_COST]
	var remaining = enemies.size()
	hud_label.text = """[b]VERTICAL SLICE[/b] — throwaway, NOT production
WASD move · mouse aim · LMB fire · SPACE Duang · RMB laser (charged) · R reset

time [b]%.1fs[/b] / %.0f   enemies left [b]%d[/b]   kills %d
HP %d/%d   Ammo %d/%d   Charge %s
%s
[color=yellow]%s[/color]
[color=#D9A8FF]PURPLE = unparriable. PINK elite fires parriable 3-shot spreads.[/color] Reflects home to nearest enemy.
time_scale=%.2f  %s""" % [
		game_time, TARGET_TIME, remaining, kills,
		int(player.hp), int(MAX_HEALTH), int(player.ammo), AMMO_MAX, charge_status,
		free_text, parry_fb,
		Engine.time_scale, phase,
	]

# ---------- Rendering ----------

func _draw() -> void:
	draw_rect(ARENA, C_ARENA, true)
	draw_rect(ARENA, C_ARENA_WALL, false, 6.0)

	# Pre-chain network: faint gold lines between barrels within hop range so
	# the player can plan a line before igniting anything. Ignited barrels pulse
	# their connections to show the fuse spreading.
	var bn := barrels.size()
	for i in bn:
		var a: Dictionary = barrels[i]
		for j in range(i + 1, bn):
			var b: Dictionary = barrels[j]
			if a.pos.distance_to(b.pos) <= CHAIN_LINK_RADIUS:
				var lit: bool = a.fuse >= 0.0 or b.fuse >= 0.0
				var col: Color = Color(C_BARREL.r, C_BARREL.g, C_BARREL.b, 0.85 if lit else 0.22)
				draw_line(a.pos, b.pos, col, 3.0 if lit else 1.5)

	for br in barrels:
		var fusing: bool = br.fuse >= 0.0
		var base_c: Color = C_BARREL
		if fusing:
			# Flicker toward white-red as it cooks.
			var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.04)
			base_c = Color(1.0, 0.35 + 0.3 * pulse, 0.1)
		elif br.hitflash > 0.0:
			base_c = Color.WHITE
		draw_circle(br.pos, BARREL_R, Color(0.2,0.15,0.05))
		draw_circle(br.pos, BARREL_R - 3, base_c)
		draw_rect(Rect2(br.pos - Vector2(4,4), Vector2(8,8)), Color(0.3,0.2,0.0), true)
		# Fuse progress ring shrinking inward = about to blow.
		if fusing and br.fuse_max > 0.0:
			var p: float = 1.0 - clamp(br.fuse / br.fuse_max, 0.0, 1.0)
			var r: float = lerp(BARREL_R + 14, BARREL_R + 2, p)
			draw_arc(br.pos, r, -PI/2.0, -PI/2.0 + TAU * p, 24,
				Color(1.0, 0.4, 0.1, 0.9), 3.0)

	for lz in lasers:
		var p: float = clamp(lz.t / lz.dur, 0.0, 1.0)
		var a: float = 1.0 - p
		var endp = lz.origin + lz.dir * lz.length
		draw_line(lz.origin, endp, Color(0.4, 0.7, 1.0, a * 0.4), LASER_WIDTH * 2.2)
		draw_line(lz.origin, endp, Color(0.7, 0.88, 1.0, a * 0.85), LASER_WIDTH)
		draw_line(lz.origin, endp, Color(1.0, 1.0, 1.0, a), LASER_WIDTH * 0.35)

	for e in enemies:
		var er: float = _enemy_radius(e)
		var body_c: Color
		var dark: Color
		match e.kind:
			"elite":
				body_c = C_ELITE if e.hitflash <= 0.0 else Color.WHITE
				dark = Color(0.9, 0.1, 0.45)
			"heavy":
				body_c = C_HEAVY if e.hitflash <= 0.0 else Color.WHITE
				dark = C_HEAVY_DARK
			_:
				body_c = C_ENEMY if e.hitflash <= 0.0 else Color.WHITE
				dark = C_ENEMY_DARK
		draw_circle(e.pos, er + 3, dark)
		draw_circle(e.pos, er, body_c)
		if e.kind == "heavy":
			draw_arc(e.pos, er - 5, 0, TAU, 24, C_HEAVY_BULLET, 2.0)
		elif e.kind == "elite":
			# Elite HP pip so its bulk reads.
			var hpf: float = clamp(float(e.hp) / ELITE_HP, 0.0, 1.0)
			draw_rect(Rect2(e.pos - Vector2(er, er + 10), Vector2(er * 2, 4)), Color(0,0,0,0.6), true)
			draw_rect(Rect2(e.pos - Vector2(er, er + 10), Vector2(er * 2 * hpf, 4)), C_ELITE, true)
		var btip = e.pos + Vector2.RIGHT.rotated(e.aim) * (er + (16 if e.kind != "turret" else 12))
		draw_line(e.pos, btip, dark, 10.0 if e.kind != "turret" else 8.0)
		draw_circle(btip, 5.0 if e.kind != "turret" else 4.0, dark)

	for b in bullets:
		var col: Color = C_ENEMY_BULLET
		if b.owner == "player": col = C_PLAYER_BULLET
		elif b.owner == "reflected": col = C_PARRY
		elif b.get("heavy", false): col = C_HEAVY_BULLET
		draw_circle(b.pos, b.r + 3.0, Color(col.r, col.g, col.b, 0.35))
		draw_circle(b.pos, b.r, col)

	var pc := C_PLAYER if player.iframes <= 0.0 or fmod(player.iframes, 0.08) > 0.04 else Color.WHITE
	draw_set_transform_matrix(Transform2D(player.heading, player.pos))
	draw_circle(Vector2.ZERO, PLAYER_R + 3, Color(0.05,0.1,0.3))
	draw_circle(Vector2.ZERO, PLAYER_R, pc)
	draw_rect(Rect2(PLAYER_R - 6, -3, 12, 6), C_PLAYER_TURRET)
	draw_circle(Vector2.ZERO, 9, C_PLAYER_TURRET)
	draw_set_transform_matrix(Transform2D())
	var turret_base = player.pos
	var tip = player.pos + Vector2.RIGHT.rotated(player.turret) * (PLAYER_R + 14)
	draw_line(turret_base, tip, C_PLAYER_TURRET, 7.0)
	draw_circle(tip, 3.5, Color.WHITE)
	var m := get_global_mouse_position()
	draw_arc(m, 9, 0, TAU, 24, Color(1,1,1,0.6), 1.5)
	draw_line(m - Vector2(13,0), m + Vector2(13,0), Color(1,1,1,0.5), 1.0)
	draw_line(m - Vector2(0,13), m + Vector2(0,13), Color(1,1,1,0.5), 1.0)

	if player.free_stock > 0:
		var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
		draw_arc(player.pos, PLAYER_R + 7, 0, TAU, 40,
			Color(C_PARRY.r, C_PARRY.g, C_PARRY.b, 0.55 + 0.35 * pulse), 2.5)
	elif player.parry_t <= 0.0:
		var p: float = clamp(player.free_t / PARRY_FREE_RECHARGE, 0.0, 1.0)
		draw_arc(player.pos, PLAYER_R + 7, -PI/2.0, -PI/2.0 + TAU * p, 28,
			Color(0.6, 0.65, 0.8, 0.7), 2.0)

	if player.parry_t > 0.0:
		var p: float = 1.0 - player.parry_t / PARRY_WINDOW
		var r: float = lerp(PARRY_RADIUS * 0.5, PARRY_RADIUS, p)
		draw_arc(player.pos, r, 0, TAU, 48, Color(C_PARRY.r, C_PARRY.g, C_PARRY.b, 1.0 - p * 0.6), 4.0)
	elif player.parry_cd > 0.0 and player.parry_result == "MISS":
		draw_arc(player.pos, PARRY_RADIUS * 0.6, 0, TAU, 32, Color(1,0.3,0.3,0.4), 2.0)

	for ex in explosions:
		var p: float = clamp(ex.t / ex.dur, 0.0, 1.0)
		var r: float = ex.r_max * (0.3 + 0.7 * p)
		var a: float = 1.0 - p
		if ex.ring:
			draw_arc(ex.pos, r, 0, TAU, 56, Color(ex.core.r, ex.core.g, ex.core.b, a), 5.0)
		else:
			draw_circle(ex.pos, r, Color(ex.edge.r, ex.edge.g, ex.edge.b, a * 0.5))
			draw_circle(ex.pos, r * 0.6, Color(ex.mid.r, ex.mid.g, ex.mid.b, a * 0.75))
			draw_circle(ex.pos, r * 0.3, Color(ex.core.r, ex.core.g, ex.core.b, a))

	for de in debris:
		var a: float = clamp(de.t * 2.0, 0.0, 1.0)
		draw_rect(Rect2(de.pos - Vector2(de.size, de.size) / 2.0, Vector2(de.size, de.size)),
			Color(de.color.r, de.color.g, de.color.b, a), true)

	# Big banner (phase / outcome)
	if banner_t > 0.0 and banner != "":
		var font: Font = ThemeDB.fallback_font
		var w := font.get_string_size(banner, HORIZONTAL_ALIGNMENT_CENTER, -1, 36).x
		draw_string(font, Vector2(640 - w * 0.5, 220), banner,
			HORIZONTAL_ALIGNMENT_CENTER, -1, 36, Color(1,1,1, clamp(banner_t,0,1)))
