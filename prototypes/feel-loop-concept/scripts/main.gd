# PROTOTYPE - NOT FOR PRODUCTION
# Question: Does the Duang-parry -> explosion -> resource -> charged-shot loop feel good?
# Date: 2026-08-04
#
# Throwaway feel prototype. Everything is hardcoded, no architecture, no error
# handling. Purpose is to answer ONE question: is the core loop fun to touch?
# Controls: WASD = throttle/turn, mouse = aim turret, LMB = main cannon,
#           RMB = charged shot (when full), SPACE = Duang parry, R = reset.

extends Node2D

# ---------- Tunables (the knobs we're here to tune) ----------
const ARENA := Rect2(-1100, -750, 2200, 1500)

# Player movement: direct 4/8-direction ("heavy sports car" with weight)
const MAX_SPEED := 460.0
const ACCEL := 1500.0          # how fast velocity moves toward target (snappy but weighted)
const BRAKE := 1200.0          # how fast it stops with no input (inertia/weight)
const BODY_TURN_RATE := 10.0   # rad/s body eases toward travel direction

const PLAYER_R := 22.0
const MAX_HEALTH := 100.0
const AMMO_MAX := 6
const AMMO_REGEN := 1.4        # ammo per second
const FIRE_COOLDOWN := 0.16
const BULLET_SPEED := 950.0
const BULLET_DMG := 18.0

# Duang parry
const PARRY_WINDOW := 0.22     # seconds the parry is active
const PARRY_COOLDOWN := 0.45
const PARRY_RADIUS := 78.0
const PARRY_KNOCKBACK := 420.0
# Economy (SoR3-style special): a free parry stock recharges every 5s;
# pressing without a free stock costs energy; success grants +energy + full ammo.
const PARRY_FREE_RECHARGE := 5.0   # seconds to gain one free stock
const PARRY_ENERGY_COST := 30.0    # energy paid when parrying without a free stock
const PARRY_SUCCESS_ENERGY := 70.0 # energy granted on a successful parry (not full charge)

# Charged weapon
const CHARGE_MAX := 100.0
const CHARGE_PER_KILL := 25.0
const CHARGED_RADIUS := 170.0
const CHARGED_DMG := 90.0
const LASER_RANGE := 1500.0
const LASER_WIDTH := 26.0
const LASER_DUR := 0.22          # seconds the beam lingers (impact is instant)

# Explosions / barrels
const BARREL_R := 20.0
const BARREL_HP := 20.0
const EXPL_RADIUS := 155.0
const EXPL_DMG := 60.0
const EXPL_CHAIN_DELAY := 0.06

# Enemies
const ENEMY_R := 24.0
const ENEMY_HP := 40.0
const ENEMY_FIRE_INTERVAL := 1.9
const ENEMY_BULLET_SPEED := 340.0
const ENEMY_BULLET_DMG := 14.0
const ENEMY_AIM_RATE := 1.6

# Heavy enemies (UNPARRIABLE threat)
const HEAVY_COUNT := 2
const HEAVY_R := 32.0
const HEAVY_HP := 90.0
const HEAVY_FIRE_INTERVAL := 3.2
const HEAVY_BULLET_SPEED := 260.0
const HEAVY_BULLET_DMG := 26.0
const HEAVY_BULLET_R := 11.0
const C_HEAVY := Color("#B061FF")
const C_HEAVY_DARK := Color("#6A2BB0")
const C_HEAVY_BULLET := Color("#D9A8FF")

# Feel
const HITSTOP_PARRY := 0.085
const HITSTOP_EXPL := 0.05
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
const C_DEBRIS := Color("#9AA4B2")
const C_ARENA := Color("#1B2030")
const C_ARENA_WALL := Color("#39425A")

# ---------- Runtime state ----------
var player: Dictionary
var enemies: Array = []
var barrels: Array = []
var bullets: Array = []     # owner: "player" | "enemy" | "reflected"
var explosions: Array = []
var debris: Array = []
var pending_chains: Array = []
var lasers: Array = []          # active charged-weapon laser beams

var sim_scale := 1.0
var hitstop_t := 0.0
var shake_trauma := 0.0
var flash_c := Color(1, 1, 1, 0)

var prev_mouse_left := false
var prev_mouse_right := false
var prev_space := false
var prev_r := false

# Stats / debug
var parry_count := 0
var parry_attempts := 0
var parry_window_sum := 0.0   # how late in window each successful parry landed (0..1)
var loop_count := 0            # parries -> clears
var kills := 0

var camera: Camera2D
var hud: CanvasLayer
var hud_label: RichTextLabel
var flash: ColorRect

func _ready() -> void:
	randomize()
	# Build runtime UI/camera nodes in code so the scene stays self-contained.
	camera = Camera2D.new()
	camera.enabled = true
	add_child(camera)

	hud = CanvasLayer.new()
	add_child(hud)
	hud_label = RichTextLabel.new()
	hud_label.position = Vector2(16, 12)
	hud_label.size = Vector2(700, 220)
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

	_build_scene()
	_reset_player()
	camera.make_current()

func _build_scene() -> void:
	# A few enemy turrets
	var enemy_spots := [
		Vector2(-500, -300), Vector2(520, -260), Vector2(-620, 320),
		Vector2(600, 360), Vector2(60, -520), Vector2(-40, 540),
		Vector2(820, 40), Vector2(-860, 20),
	]
	for pos in enemy_spots:
		enemies.append(_make_enemy(pos))
	# Heavy turrets: fire UNPARRIABLE shells — the threat that forces dodging.
	var heavy_spots := [Vector2(-980, -560), Vector2(1000, 560)]
	for pos in heavy_spots:
		enemies.append(_make_heavy(pos))
	# Explosive barrels arranged to encourage chaining
	var barrel_spots := [
		Vector2(-120, -120), Vector2(120, -80), Vector2(0, 120),
		Vector2(-360, 180), Vector2(380, -200), Vector2(300, 240),
		Vector2(-300, -380), Vector2(720, 220), Vector2(-720, -180),
	]
	for pos in barrel_spots:
		barrels.append(_make_barrel(pos))

func _full_reset() -> void:
	enemies.clear()
	barrels.clear()
	bullets.clear()
	explosions.clear()
	lasers.clear()
	debris.clear()
	pending_chains.clear()
	hitstop_t = 0.0
	shake_trauma = 0.0
	parry_count = 0
	parry_attempts = 0
	parry_window_sum = 0.0
	kills = 0
	_build_scene()
	_reset_player()

func _reset_player() -> void:
	player = {
		"pos": Vector2.ZERO,
		"heading": 0.0,        # body angle
		"turret": 0.0,
		"vel": Vector2.ZERO,
		"hp": MAX_HEALTH,
		"ammo": AMMO_MAX,
		"ammo_t": 0.0,
		"fire_t": 0.0,
		"charge": 0.0,
		"parry_t": -1.0,       # >0 means window active; counts DOWN
		"parry_cd": 0.0,
		"parry_result": "",    # "OK" / "MISS" feedback string
		"parry_result_t": 0.0,
		"iframes": 0.0,
		# SoR3-style free stock: starts with 1, recharges one every 5s (cap 1).
		"free_stock": 1,
		"free_t": 0.0,         # counts up toward PARRY_FREE_RECHARGE when stock==0
		"no_energy_t": 0.0,    # "NO ENERGY" feedback timer
		"parry_paid_with": "", # "FREE" | "PAID" for the current/last parry
		"reward_granted": false,
	}

func _make_enemy(pos: Vector2) -> Dictionary:
	return {
		"kind": "turret",
		"pos": pos,
		"aim": pos.angle_to_point(Vector2.ZERO),
		"fire_t": randf_range(0.6, ENEMY_FIRE_INTERVAL),
		"hp": ENEMY_HP,
		"hitflash": 0.0,
	}

func _make_heavy(pos: Vector2) -> Dictionary:
	return {
		"kind": "heavy",
		"pos": pos,
		"aim": pos.angle_to_point(Vector2.ZERO),
		"fire_t": randf_range(1.5, HEAVY_FIRE_INTERVAL),
		"hp": HEAVY_HP,
		"hitflash": 0.0,
	}

func _make_barrel(pos: Vector2) -> Dictionary:
	return {"pos": pos, "hp": BARREL_HP, "hitflash": 0.0}

# ---------- Simulation ----------

func _physics_process(delta: float) -> void:
	# Hit-stop: freeze simulation briefly while letting the node keep ticking.
	if hitstop_t > 0.0:
		hitstop_t -= delta
		sim_scale = 0.0
	else:
		sim_scale = move_toward(sim_scale, 1.0, delta * 12.0)
	var d: float = delta * sim_scale

	_update_player(d)
	_update_bullets(d)
	_update_enemies(d)
	_update_explosions(delta)  # explosions advance in real time (they sell the hit-stop)
	_update_lasers(delta)
	_update_debris(d)
	_update_chains(d)

	# edge-detected inputs
	var space := Input.is_physical_key_pressed(KEY_SPACE)
	var rkey := Input.is_physical_key_pressed(KEY_R)
	var ml := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var mr := Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)

	if space and not prev_space:
		_try_parry()
	if ml and not prev_mouse_left:
		_try_fire()
	if mr and not prev_mouse_right:
		_try_charged()
	if rkey and not prev_r:
		_full_reset()
	prev_space = space
	prev_mouse_left = ml
	prev_mouse_right = mr
	prev_r = rkey

	_shake_decay(delta)
	_update_hud()
	queue_redraw()

func _update_player(d: float) -> void:
	# Direct 4/8-direction movement (W=up, S=down, A=left, D=right).
	# Body auto-faces movement direction; turret still aims at the mouse.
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
		# Accelerate toward the desired velocity (gives weight while staying direct).
		player.vel = player.vel.move_toward(target_vel, ACCEL * d)
	else:
		# No input -> brake to a stop with some inertia.
		player.vel = player.vel.move_toward(Vector2.ZERO, BRAKE * d)

	# Body heading eases toward the direction of travel (keeps last heading when still).
	if player.vel.length() > 40.0:
		var target_heading = player.vel.angle()
		player.heading = _lerp_angle(player.heading, target_heading, BODY_TURN_RATE * d)

	player.pos += player.vel * d
	_clamp_to_arena(player.pos, PLAYER_R)

	# Turret aims at mouse
	var mouse := get_global_mouse_position()
	player.turret = player.pos.angle_to_point(mouse)

	# Timers (all sim-scaled)
	player.fire_t = max(0.0, player.fire_t - d)
	player.parry_cd = max(0.0, player.parry_cd - d)
	player.iframes = max(0.0, player.iframes - d)
	player.parry_result_t = max(0.0, player.parry_result_t - d)
	player.no_energy_t = max(0.0, player.no_energy_t - d)
	if player.parry_t >= 0.0:
		player.parry_t -= d
		if player.parry_t < 0.0 and player.parry_result == "":
			# window expired without a parry
			player.parry_result = "MISS"
			player.parry_result_t = 0.6
			player.parry_cd = PARRY_COOLDOWN

	# Free-parry stock recharges over time.
	if player.free_stock < 1:
		player.free_t += d
		if player.free_t >= PARRY_FREE_RECHARGE:
			player.free_t = 0.0
			player.free_stock = 1

	# Ammo regen
	player.ammo_t += d
	if player.ammo_t >= 1.0 / AMMO_REGEN and player.ammo < AMMO_MAX:
		player.ammo_t = 0.0
		player.ammo = min(AMMO_MAX, player.ammo + 1)

	# Resolve bullet parries. Only PARRIABLE enemy shells (regular turrets) can
	# be reflected; heavy shells pass straight through and must be dodged.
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
		"owner": "player",
		"r": 4.0, "dmg": BULLET_DMG, "life": 1.6,
	})

func _try_charged() -> void:
	if player.charge < CHARGE_MAX:
		return
	player.charge = 0.0
	var origin = player.pos + Vector2.RIGHT.rotated(player.turret) * (PLAYER_R + 6)
	var dir = Vector2.RIGHT.rotated(player.turret)
	_fire_laser(origin, dir)
	shake_trauma = min(1.0, shake_trauma + SHAKE_EXPL / 24.0)

func _fire_laser(origin: Vector2, dir: Vector2) -> void:
	# Instant-hit piercing beam along dir. Damage all enemies in a capsule,
	# detonate barrels it touches, and leave a big explosion at the endpoint/wall.
	var hit_point := origin + dir * LASER_RANGE
	# Track first wall hit to shorten the beam (simple ray vs arena rect)
	var endp: Vector2 = _ray_arena(origin, dir, LASER_RANGE)
	if (endp - origin).length() < (hit_point - origin).length():
		hit_point = endp

	# Damage enemies inside a capsule around the beam
	for e in enemies:
		var closest = origin + dir * clamp((e.pos - origin).dot(dir), 0.0, LASER_RANGE)
		if closest.distance_to(e.pos) <= _enemy_radius(e) + LASER_WIDTH * 0.5:
			_damage_enemy(e, CHARGED_DMG, dir)
	# Explode barrels in the beam (instant chain source)
	var hit_barrels: Array = []
	for br in barrels:
		var closest = origin + dir * clamp((br.pos - origin).dot(dir), 0.0, LASER_RANGE)
		if closest.distance_to(br.pos) <= BARREL_R + LASER_WIDTH * 0.5:
			hit_barrels.append(br)
	for br in hit_barrels:
		barrels.erase(br)
		_spawn_debris(br.pos, 6, C_BARREL)
		_explode(br.pos, EXPL_RADIUS, EXPL_DMG)
	# Endpoint blast
	_explode(hit_point, CHARGED_RADIUS, CHARGED_DMG * 0.6)
	lasers.append({"origin": origin, "dir": dir, "length": (hit_point - origin).length(),
		"t": 0.0, "dur": LASER_DUR})

func _ray_arena(origin: Vector2, dir: Vector2, max_range: float) -> Vector2:
	# Slab ray intersection against ARENA; returns point on first wall hit.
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
	# Pay on PRESS (including air-swings), SoR3-style.
	var paid_with := ""
	if player.free_stock > 0:
		player.free_stock -= 1
		paid_with = "FREE"
	elif player.charge >= PARRY_ENERGY_COST:
		player.charge -= PARRY_ENERGY_COST
		paid_with = "PAID"
	else:
		# Not enough energy and no free stock — parry does NOT fire.
		player.parry_result = "NO ENERGY"
		player.parry_result_t = 0.5
		player.no_energy_t = 0.3
		shake_trauma = min(1.0, shake_trauma + 0.15)
		return
	player.parry_t = PARRY_WINDOW
	player.parry_result = ""
	player.parry_paid_with = paid_with
	player.reward_granted = false
	parry_attempts += 1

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
	# Reflect the bullet back toward the NEAREST enemy (not radially — the old
	# billiard-ball scatter meant parries rarely punished the shooter).
	b.owner = "reflected"
	var target = _nearest_enemy(b.pos)
	var dir: Vector2
	if not target.is_empty():
		dir = (target.pos - b.pos).normalized()
	else:
		dir = b.vel.normalized()  # no enemies: send it back along incoming path
	b.vel = dir * BULLET_SPEED * 1.9
	b.dmg = BULLET_DMG * 2.5
	b.r = 6.0
	b.life = 2.5

	# Big payoff only fires ONCE per parry press, even if several shells are caught.
	if player.get("reward_granted", false):
		return
	player.reward_granted = true

	# Resource payoff: +70 energy + full ammo. No longer full charge — a free
	# parry does not hand over a free laser; energy/laser must still be earned.
	player.ammo = AMMO_MAX
	player.ammo_t = 0.0
	player.charge = min(CHARGE_MAX, player.charge + PARRY_SUCCESS_ENERGY)

	# Feedback
	var timing: float = 1.0 - clamp(player.parry_t / PARRY_WINDOW, 0.0, 1.0)
	parry_window_sum += timing
	parry_count += 1
	player.parry_result = "DUANG!"
	player.parry_result_t = 0.7
	player.parry_t = -1.0
	player.parry_cd = PARRY_COOLDOWN
	player.iframes = 0.18

	hitstop_t = HITSTOP_PARRY
	shake_trauma = min(1.0, shake_trauma + SHAKE_PARRY / 24.0)
	flash_c = Color(C_PARRY.r, C_PARRY.g, C_PARRY.b, 0.35)

	# Ring + knockback near the parry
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
		# hit enemies
		for e in enemies:
			if b.pos.distance_to(e.pos) <= _enemy_radius(e) + b.r:
				_damage_enemy(e, b.dmg, b.vel.normalized())
				if b.get("charged", false):
					_explode(b.pos, CHARGED_RADIUS, CHARGED_DMG)
				return true
		# hit barrels
		for br in barrels:
			if b.pos.distance_to(br.pos) <= BARREL_R + b.r:
				_damage_barrel(br, b.dmg)
				if b.get("charged", false):
					_explode(b.pos, CHARGED_RADIUS, CHARGED_DMG)
				return true
	else:
		# enemy bullet hits player
		if player.iframes <= 0.0 and b.pos.distance_to(player.pos) <= PLAYER_R + b.r:
			_damage_player(b.dmg, b.vel.normalized())
			return true
	return false

func _enemy_radius(e: Dictionary) -> float:
	return HEAVY_R if e.kind == "heavy" else ENEMY_R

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
		# Aim + fire (heavies track slower)
		var target_aim = e.pos.angle_to_point(player.pos)
		var aim_rate: float = 0.7 if e.kind == "heavy" else ENEMY_AIM_RATE
		e.aim = _lerp_angle(e.aim, target_aim, aim_rate * d)
		e.fire_t -= d
		if e.fire_t <= 0.0:
			if e.kind == "heavy":
				e.fire_t = HEAVY_FIRE_INTERVAL
				var muzzle = e.pos + Vector2.RIGHT.rotated(e.aim) * (HEAVY_R + 8)
				bullets.append({
					"pos": muzzle,
					"vel": Vector2.RIGHT.rotated(e.aim) * HEAVY_BULLET_SPEED,
					"owner": "enemy", "r": HEAVY_BULLET_R, "dmg": HEAVY_BULLET_DMG,
					"life": 4.0, "parriable": false, "heavy": true,
				})
			else:
				e.fire_t = ENEMY_FIRE_INTERVAL
				var muzzle = e.pos + Vector2.RIGHT.rotated(e.aim) * (ENEMY_R + 6)
				bullets.append({
					"pos": muzzle,
					"vel": Vector2.RIGHT.rotated(e.aim) * ENEMY_BULLET_SPEED,
					"owner": "enemy", "r": 4.0, "dmg": ENEMY_BULLET_DMG, "life": 3.0,
					"parriable": true,
				})
		if e.hp <= 0.0:
			enemies.remove_at(i)
			kills += 1
			var col: Color = C_HEAVY if e.kind == "heavy" else C_ENEMY
			_spawn_debris(e.pos, 18 if e.kind == "heavy" else 14, col)
			player.charge = min(CHARGE_MAX, player.charge + CHARGE_PER_KILL)
			_spawn_debris(e.pos, 14, C_ENEMY)
		i -= 1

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
		player.parry_result = "YOU DIED - R to reset"
		player.parry_result_t = 99.0

func _damage_barrel(br: Dictionary, dmg: float) -> void:
	br.hp -= dmg
	br.hitflash = 0.08
	if br.hp <= 0.0:
		_explode(br.pos, EXPL_RADIUS, EXPL_DMG)
		barrels.erase(br)

func _explode(pos: Vector2, radius: float, dmg: float) -> void:
	explosions.append({"pos": pos, "t": 0.0, "dur": 0.4, "r_max": radius,
		"core": C_EXPL_CORE, "mid": C_EXPL_MID, "edge": C_EXPL_EDGE, "ring": false})
	hitstop_t = max(hitstop_t, HITSTOP_EXPL)
	shake_trauma = min(1.0, shake_trauma + SHAKE_EXPL / 24.0)
	_spawn_debris(pos, 16, C_EXPL_MID)

	# Damage enemies in radius
	for e in enemies:
		var dist = e.pos.distance_to(pos)
		if dist <= radius + ENEMY_R:
			var falloff = 1.0 - dist / (radius + ENEMY_R)
			_damage_enemy(e, dmg * falloff, (e.pos - pos).normalized() if dist > 1.0 else Vector2.RIGHT)
	# Chain to barrels (with slight delay so ripples read).
	# Remove each caught barrel immediately so it can't be re-chained by a
	# neighbor — otherwise two close barrels schedule each other forever.
	var hit_barrels: Array = []
	for br in barrels:
		if br.pos.distance_to(pos) <= radius + BARREL_R:
			hit_barrels.append(br)
	for br in hit_barrels:
		barrels.erase(br)
		_spawn_debris(br.pos, 6, C_BARREL)
		pending_chains.append({"pos": br.pos, "radius": EXPL_RADIUS, "dmg": EXPL_DMG, "t": EXPL_CHAIN_DELAY})
	# Damage player too (chain risk!)
	var pd = player.pos.distance_to(pos)
	if pd <= radius + PLAYER_R and player.iframes <= 0.0:
		var falloff = 1.0 - pd / (radius + PLAYER_R)
		_damage_player(dmg * 0.5 * falloff, (player.pos - pos).normalized() if pd > 1.0 else Vector2.RIGHT)
	# Also consume enemy bullets caught in the blast
	for b in bullets:
		if b.owner == "enemy" and b.pos.distance_to(pos) <= radius:
			b.life = 0.0

func _update_chains(d: float) -> void:
	var i := pending_chains.size() - 1
	while i >= 0:
		var c: Dictionary = pending_chains[i]
		c.t -= d
		if c.t <= 0.0:
			_explode(c.pos, c.radius, c.dmg)
			pending_chains.remove_at(i)
		i -= 1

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
	camera.zoom = Vector2.ONE  # fixed zoom for feel clarity

func _lerp_angle(a: float, b: float, t: float) -> float:
	return a + wrapf(b - a, -PI, PI) * t

func _update_hud() -> void:
	# Camera follows the player.
	camera.global_position = camera.global_position.lerp(player.pos, 0.12)
	flash.color = flash_c
	var charge_pct := int(player.charge)
	var parry_fb = player.parry_result if player.parry_result_t > 0.0 else ""
	if player.no_energy_t > 0.0:
		parry_fb = "NO ENERGY — wait for free parry or build charge"
	var avg_timing = (parry_window_sum / parry_count * 100.0) if parry_count > 0 else 0.0
	var charge_status = "CHARGED - RMB" if player.charge >= CHARGE_MAX else "charging..."
	# Free stock indicator
	var free_text := ""
	if player.free_stock > 0:
		free_text = "[color=#FFD700]● FREE PARRY READY[/color]"
	else:
		var pct := int(player.free_t / PARRY_FREE_RECHARGE * 100.0)
		free_text = "free parry recharging... %d%% (or pay %.0f energy)" % [pct, PARRY_ENERGY_COST]
	hud_label.text = """[b]FEEL-LOOP PROTOTYPE[/b] — throwaway, NOT production
WASD move · mouse aim · LMB fire · SPACE Duang parry · RMB LASER (charged) · R reset

HP %d/%d   Ammo %d/%d (regen)   Charge %d%%   %s
Enemies %d   Kills %d   Parries %d/%d (avg timing %.0f%% late)
%s

[color=yellow]%s[/color]
[color=#D9A8FF]PURPLE heavy shells CANNOT be parried — dodge them.[/color]  Reflects home to nearest enemy.
Pressing parry costs the free stock (air-swing included); no stock costs %.0f energy. Success = +%.0f energy + full ammo.""" % [
		int(player.hp), int(MAX_HEALTH), int(player.ammo), AMMO_MAX, charge_pct, charge_status,
		enemies.size(), kills, parry_count, parry_attempts, avg_timing,
		free_text, parry_fb, PARRY_ENERGY_COST, PARRY_SUCCESS_ENERGY,
	]
	hud_label.add_theme_color_override("font_color", Color(0.85, 0.92, 1.0))

# ---------- Rendering ----------

func _draw() -> void:
	# Arena
	draw_rect(ARENA, C_ARENA, true)
	draw_rect(ARENA, C_ARENA_WALL, false, 6.0)

	# Barrels
	for br in barrels:
		var c := C_BARREL if br.hitflash <= 0.0 else Color.WHITE
		draw_circle(br.pos, BARREL_R, Color(0.2,0.15,0.05))
		draw_circle(br.pos, BARREL_R - 3, c)
		draw_rect(Rect2(br.pos - Vector2(4,4), Vector2(8,8)), Color(0.3,0.2,0.0), true)

	# Charged laser beams (drawn under tanks so the action reads on top)
	for lz in lasers:
		var p: float = clamp(lz.t / lz.dur, 0.0, 1.0)
		var a: float = 1.0 - p
		var endp = lz.origin + lz.dir * lz.length
		# outer glow, core, hot white center
		draw_line(lz.origin, endp, Color(0.4, 0.7, 1.0, a * 0.4), LASER_WIDTH * 2.2)
		draw_line(lz.origin, endp, Color(0.7, 0.88, 1.0, a * 0.85), LASER_WIDTH)
		draw_line(lz.origin, endp, Color(1.0, 1.0, 1.0, a), LASER_WIDTH * 0.35)

	# Enemies
	for e in enemies:
		var is_heavy: bool = (e.kind == "heavy")
		var er: float = _enemy_radius(e)
		var body_c: Color = (C_HEAVY if is_heavy else C_ENEMY) if e.hitflash <= 0.0 else Color.WHITE
		var dark: Color = C_HEAVY_DARK if is_heavy else C_ENEMY_DARK
		draw_circle(e.pos, er + 3, dark)
		draw_circle(e.pos, er, body_c)
		# heavy turrets get a warning inner ring (unparriable)
		if is_heavy:
			draw_arc(e.pos, er - 5, 0, TAU, 24, C_HEAVY_BULLET, 2.0)
		# barrel
		var btip = e.pos + Vector2.RIGHT.rotated(e.aim) * (er + (16 if is_heavy else 12))
		draw_line(e.pos, btip, dark, 10.0 if is_heavy else 8.0)
		draw_circle(btip, 5.0 if is_heavy else 4.0, dark)

	# Bullets
	for b in bullets:
		var col: Color = C_ENEMY_BULLET
		if b.owner == "player": col = C_PLAYER_BULLET
		elif b.owner == "reflected": col = C_PARRY
		elif b.get("heavy", false): col = C_HEAVY_BULLET
		draw_circle(b.pos, b.r + 3.0, Color(col.r, col.g, col.b, 0.35))
		draw_circle(b.pos, b.r, col)

	# Player tank — body rotates to heading, drawn via a temporary draw transform.
	var pc := C_PLAYER if player.iframes <= 0.0 or fmod(player.iframes, 0.08) > 0.04 else Color.WHITE
	draw_set_transform_matrix(Transform2D(player.heading, player.pos))
	draw_circle(Vector2.ZERO, PLAYER_R + 3, Color(0.05,0.1,0.3))
	draw_circle(Vector2.ZERO, PLAYER_R, pc)
	# hull direction notch (front of the body)
	draw_rect(Rect2(PLAYER_R - 6, -3, 12, 6), C_PLAYER_TURRET)
	# turret base (rotates with body)
	draw_circle(Vector2.ZERO, 9, C_PLAYER_TURRET)
	draw_set_transform_matrix(Transform2D())
	# turret barrel points at the mouse, drawn in world space
	var turret_base = player.pos
	var tip = player.pos + Vector2.RIGHT.rotated(player.turret) * (PLAYER_R + 14)
	draw_line(turret_base, tip, C_PLAYER_TURRET, 7.0)
	draw_circle(tip, 3.5, Color.WHITE)
	# crosshair at mouse
	var m := get_global_mouse_position()
	draw_arc(m, 9, 0, TAU, 24, Color(1,1,1,0.6), 1.5)
	draw_line(m - Vector2(13,0), m + Vector2(13,0), Color(1,1,1,0.5), 1.0)
	draw_line(m - Vector2(0,13), m + Vector2(0,13), Color(1,1,1,0.5), 1.0)

	# Free-parry readiness indicator (gold ring = free stock ready; arc = recharge).
	# Drawn just inside the hull so it reads as player state, not the parry burst.
	if player.free_stock > 0:
		var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
		draw_arc(player.pos, PLAYER_R + 7, 0, TAU, 40,
			Color(C_PARRY.r, C_PARRY.g, C_PARRY.b, 0.55 + 0.35 * pulse), 2.5)
	elif player.parry_t <= 0.0:
		var p: float = clamp(player.free_t / PARRY_FREE_RECHARGE, 0.0, 1.0)
		draw_arc(player.pos, PLAYER_R + 7, -PI/2.0, -PI/2.0 + TAU * p, 28,
			Color(0.6, 0.65, 0.8, 0.7), 2.0)

	# Parry ring while active
	if player.parry_t > 0.0:
		var p: float = 1.0 - player.parry_t / PARRY_WINDOW
		var r: float = lerp(PARRY_RADIUS * 0.5, PARRY_RADIUS, p)
		draw_arc(player.pos, r, 0, TAU, 48, Color(C_PARRY.r, C_PARRY.g, C_PARRY.b, 1.0 - p * 0.6), 4.0)
	elif player.parry_cd > 0.0 and player.parry_result == "MISS":
		draw_arc(player.pos, PARRY_RADIUS * 0.6, 0, TAU, 32, Color(1,0.3,0.3,0.4), 2.0)

	# Explosions (drawn after entities so they read on top)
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

	# Debris
	for de in debris:
		var a: float = clamp(de.t * 2.0, 0.0, 1.0)
		draw_rect(Rect2(de.pos - Vector2(de.size, de.size) / 2.0, Vector2(de.size, de.size)),
			Color(de.color.r, de.color.g, de.color.b, a), true)
