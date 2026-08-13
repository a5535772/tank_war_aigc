class_name ExplosiveComponent
extends Node2D

const ExplosionConfig = preload("res://src/gameplay/explosions/explosion_config.gd")

## Per-barrel explosive node (Explosions #5 / ADR-0013).
##
## Mount as a child of any explosive entity (barrel, mine, etc.). Owns the
## IDLE → EXPLODING → DETONATED state machine and the frozen trigger_explosion()
## entry point. Adds itself to the "explosives" group so weapons and the
## ExplosionSystem can discover it via group queries.
##
## Barrels have NO DamageableComponent — they detonate on weapon/laser/RAM
## contact directly via trigger_explosion(). See ADR-0013 §Constraints.

# --- State machine (ADR-0013 §Decision) ---
enum State {
	IDLE,        ## Ready to be triggered.
	EXPLODING,   ## Point of no return — already claimed by a chain.
	DETONATED,   ## Damage applied, event published, awaiting queue_free.
}

## Current state. Set to EXPLODING at trigger_explosion entry BEFORE any
## spatial query to close the same-frame reentrancy window (AC-Exp-38/48).
var state: int = State.IDLE

# --- Fuse-walk (vertical-slice main.gd:653-677) ---
## Seconds until this fusing barrel blows. -1 = idle/not fusing.
## Owned/advanced by ExplosionSystem; read here only for the fuse-ring draw.
var fuse: float = -1.0
## Starting fuse time (drives the shrinking-ring progress).
var fuse_max: float = 1.0

# --- Chain context, stamped when ignited and read back when it blows ---
var chain_instigator: Node = null
var chain_instigator_position: Vector2 = Vector2.ZERO
var chain_instigator_pid: int = -1
var chain_action_id: int = -1
var chain_feedback_profile: int = 2   # 2 = EXPLOSION, 4 = LASER_BEAM
var chain_depth: int = 0
var chain_depth_limit: int = 4
var chain_is_source: bool = false
var chain_override_batch_id: int = -1

# --- Config ---
## Per-barrel explosion config. Falls back to ConfigCatalog &"explosions".
@export var config: ExplosionConfig = null

# Visual constants (match combat_spike.gd barrel draw).
const BARREL_R: float = 20.0
const C_BARREL: Color = Color("#FFB800")

var _loaded_config: bool = false


func _ready() -> void:
	add_to_group("explosives")
	if config == null:
		_load_config()


func _process(_delta: float) -> void:
	# Animate the shrinking fuse ring while fusing (vertical-slice main.gd:944-949).
	if state == State.EXPLODING and fuse >= 0.0:
		queue_redraw()


func _draw() -> void:
	match state:
		State.IDLE:
			_draw_barrel()
		State.EXPLODING:
			_draw_fusing()
		State.DETONATED:
			pass  # Already destroyed; may show scorch later.


func _draw_barrel() -> void:
	# Dark outline + body (combat_spike.gd barrel draw).
	draw_circle(Vector2.ZERO, BARREL_R + 2.0, Color(0.1, 0.05, 0.0))
	draw_circle(Vector2.ZERO, BARREL_R, C_BARREL)
	# Cross marks.
	var cross_r: float = BARREL_R * 0.35
	draw_line(Vector2(-cross_r, -cross_r), Vector2(cross_r, cross_r), Color.BLACK, 2.0)
	draw_line(Vector2(-cross_r, cross_r), Vector2(cross_r, -cross_r), Color.BLACK, 2.0)


func _draw_fusing() -> void:
	# Cooking barrel body + shrinking fuse ring (vertical-slice main.gd:935-949).
	var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.04)
	var body: Color = Color(1.0, 0.35 + 0.3 * pulse, 0.1)
	draw_circle(Vector2.ZERO, BARREL_R + 2.0, Color(0.2, 0.05, 0.0))
	draw_circle(Vector2.ZERO, BARREL_R, body)
	if fuse_max > 0.0:
		var p: float = 1.0 - clamp(fuse / fuse_max, 0.0, 1.0)
		var r: float = lerp(BARREL_R + 14.0, BARREL_R + 2.0, p)
		draw_arc(Vector2.ZERO, r, -PI / 2.0, -PI / 2.0 + TAU * p, 24,
			Color(1.0, 0.4, 0.1, 0.9), 3.0)


# ---------------------------------------------------------------------------
# Frozen entry point (ADR-0013 AC-Exp-30)
# ---------------------------------------------------------------------------

## Trigger this explosive. Signature FROZEN per ADR-0013 — no variants.
##
## [instigator]: The Node that caused the explosion (tank, bullet, laser).
## [position]: World position of the trigger event.
## [config]: ExplosionConfig for this barrel (falls back to self.config).
## [action_id]: -1 => CombatEventBus.allocate_action_id().
## [override_batch_id]: -1 => allocate new; non-negative => reuse (laser endpoint).
## [feedback_profile_override]: -1 => default EXPLOSION(2); 4 => LASER_BEAM entire chain.
## [instigator_position]: World position of the instigator at trigger time.
func trigger_explosion(
		instigator: Node,
		position: Vector2,
		_config_override: ExplosionConfig = null,
		action_id: int = -1,
		override_batch_id: int = -1,
		feedback_profile_override: int = -1,
		instigator_position: Vector2 = Vector2.ZERO,
	) -> void:

	# Layer 1: component state guard (same-barrel authority).
	if state != State.IDLE:
		return  # Already claimed or detonated.

	# Determine effective config.
	var cfg: ExplosionConfig = _config_override if _config_override != null else config
	if cfg == null:
		var loaded: BaseConfig = ConfigCatalog.get_typed(&"explosions", ExplosionConfig)
		if loaded != null and loaded is ExplosionConfig:
			cfg = loaded as ExplosionConfig
		else:
			cfg = ExplosionConfig.new()

	# Point of no return — set BEFORE any spatial query (AC-Exp-48).
	state = State.EXPLODING
	queue_redraw()

	# Delegate to ExplosionSystem for fuse-walk chain propagation.
	ExplosionSystem.ignite(
		self,
		instigator,
		position if position != Vector2.ZERO else global_position,
		cfg,
		action_id,
		override_batch_id,
		feedback_profile_override,
		instigator_position,
	)


# ---------------------------------------------------------------------------
# Config + test seams
# ---------------------------------------------------------------------------

func _load_config() -> void:
	if _loaded_config:
		return
	_loaded_config = true
	var cfg: BaseConfig = ConfigCatalog.get_typed(&"explosions", ExplosionConfig)
	if cfg != null and cfg is ExplosionConfig:
		config = cfg as ExplosionConfig
	else:
		push_warning("ExplosiveComponent: 'explosions' config not found; using defaults")
		config = ExplosionConfig.new()


## Inject a config directly (tests).
func test_set_config(cfg: ExplosionConfig) -> void:
	config = cfg
	_loaded_config = true


## Reset state to IDLE (tests).
func _test_reset() -> void:
	state = State.IDLE
	fuse = -1.0
	fuse_max = 1.0
	chain_instigator = null
	chain_instigator_position = Vector2.ZERO
	chain_instigator_pid = -1
	chain_action_id = -1
	chain_feedback_profile = 2
	chain_depth = 0
	chain_depth_limit = 4
	chain_is_source = false
	queue_redraw()
