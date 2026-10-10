extends Node

## Resources autoload (Resources #13 / ADR-0010, Accepted) — the energy economy.
##
## Registered as an autoload AFTER CombatEventBus, runs at
## process_physics_priority = +1000 (after all default-priority emitters). It
## caches CombatEventBus events during the tick and settles them deterministically
## at frame end: sorted by (action_id, batch_id, target_id), deduplicated by
## (action_id, target_id, event_kind), with the highest-priority base reward per
## CR-1 winning (rewards never stack). Two independent fractional accumulators
## (TR-res-004) give frame-rate-independent OOC / overflow decay.
##
## Config is a typed ResourcesConfig served by ConfigCatalog (matching the
## phase-0/1 config spine) instead of the ADR snippet's get_int() ConfigReader;
## test_inject_config / test_set_config provide the same injection seam.
##
## HARD RULE (Charged Weapon #3 CR-7 / Resources CR-1): damage/kills with
## feedback_profile == LASER_BEAM grant 0 energy, 0 combo, 0 assist — even when
## a laser ignites a barrel chain (instigator is still the laser player).

enum EnergySource {
	DUANG_PARRY, RAM_KILL, CHAIN_EXPLOSION_KILL, CLOSE_RANGE_KILL,
	WEAKPOINT_KILL, NORMAL_KILL, WEAKPOINT_HIT, NORMAL_DAMAGE
}
enum CombatEnergyState { IN_COMBAT, OUT_OF_COMBAT }
enum EnergyBand { NORMAL, OVERFLOW }
enum LifecycleState { JOINED, LEFT, DIED, RESPAWNED }

signal energy_gained(player_id: int, amount: int, new_energy: int, source: int, action_id: int)
signal energy_spent(player_id: int, amount: int, new_energy: int, reason: StringName)
signal combo_updated(player_id: int, combo_count: int, combo_mult: float)
signal energy_state_changed(player_id: int, in_combat: bool, is_overflowing: bool)

const LASER_BEAM_FEEDBACK_PROFILE := 4
## Airstrike (#6 rule 15) energy tier: flat normal-kill base per executed enemy,
## no combo growth, no chain/close/weakpoint/ram bonuses, no assist. The star
## ENERGY_GAIN multiplier still applies inside _gain_energy (ADR-0018).
const AIRSTRIKE_FEEDBACK_PROFILE := 5
const _KIND_DAMAGE := "damage"
const _KIND_DEATH := "death"
const _KIND_DUANG := "duang_parry"

var _config: ResourcesConfig = null
var _config_reader: ConfigReader = null
var _player_state: Dictionary = {}
var _frame_events: Array = []
var _is_eligible_for_assist: Callable

# Batched kill counts per batch_id for the chain-explosion bonus (>=2 kills).
var _batch_kill_counts: Dictionary = {}

# Monotonic combat clock in ms. Advances by real physics delta in production
# and by _test_advance_time substeps in tests — reward cooldowns and combo
# windows measure against THIS, not wall clock, so tests are deterministic.
var _now_ms: float = 0.0


func _ready() -> void:
	if not ConfigCatalog.is_ready():
		await ConfigCatalog.ready_completed
	var cfg: BaseConfig = ConfigCatalog.get_typed(&"resources", ResourcesConfig)
	if cfg != null and cfg is ResourcesConfig:
		_config = cfg as ResourcesConfig
	else:
		push_warning("Resources: 'resources' config not found; using defaults")
		_config = ResourcesConfig.new()
	_config_reader = ConfigCatalog
	process_physics_priority = 1000
	_is_eligible_for_assist = func(_killer: int, _assistant: int, _pos: Vector2) -> bool:
		return false  # MVP single-player; camera/local-co-op injects the real predicate.

	CombatEventBus.combat_damage_resolved.connect(_on_combat_damage_resolved)
	CombatEventBus.combat_entity_died.connect(_on_combat_entity_died)
	CombatEventBus.armor_counter_succeeded.connect(_on_armor_counter_succeeded)
	CombatEventBus.player_lifecycle_changed.connect(_on_player_lifecycle_changed)


func _physics_process(delta: float) -> void:
	_now_ms += delta * 1000.0
	_settle_frame_events()
	for player_id in _player_state.keys():
		var state: Dictionary = _player_state[player_id]
		_apply_overflow_decay(state, delta)
		_apply_ooc_decay(state, delta)


# ---------------------------------------------------------------------------
# Public API (CR-8)
# ---------------------------------------------------------------------------

## Spend energy; returns false for unknown player, non-positive amount, or
## insufficient energy.
func try_consume_energy(player_id: int, amount: int) -> bool:
	if amount <= 0 or not _player_state.has(player_id):
		return false
	var state: Dictionary = _player_state[player_id]
	if state.energy < amount:
		return false
	state.energy -= amount
	energy_spent.emit(player_id, amount, state.energy, &"ability_use")
	_update_energy_state(player_id, state)
	return true


func get_current_energy(player_id: int) -> int:
	if not _player_state.has(player_id):
		return 0
	return int(_player_state[player_id].energy)


func get_energy_percentage(player_id: int) -> float:
	if not _player_state.has(player_id):
		return 0.0
	return float(_player_state[player_id].energy) / float(_config.base_energy_cap)


## Configured normal energy cap (HUD bar color threshold).
func get_base_energy_cap() -> int:
	return _config.base_energy_cap if _config != null else 100


## Configured absolute energy ceiling (overflow cap; HUD bar max).
func get_max_energy_overflow() -> int:
	return _config.max_energy_overflow if _config != null else 150


func register_player(player_id: int) -> bool:
	if _player_state.has(player_id):
		return false
	_player_state[player_id] = _fresh_state(_config.starting_energy)
	_update_energy_state(player_id, _player_state[player_id])
	return true


func unregister_player(player_id: int) -> bool:
	if not _player_state.has(player_id):
		return false
	_player_state.erase(player_id)
	return true


## Reset a player's economy to a fresh-run state (production run restart /
## new attempt). Unlike register_player(), this works on an already-joined
## player and does NOT change membership — energy returns to the configured
## starting value, combo/cooldowns/decay accumulators are cleared, and update
## signals fire so HUDs re-sync. Returns false for an unknown player.
func reset_player(player_id: int) -> bool:
	if not _player_state.has(player_id):
		return false
	_player_state[player_id] = _fresh_state(_config.starting_energy)
	combo_updated.emit(player_id, 0, 1.0)
	_update_energy_state(player_id, _player_state[player_id])
	return true


func get_combo_count(player_id: int) -> int:
	if not _player_state.has(player_id):
		return 0
	return int(_player_state[player_id].combo_count)


# ---------------------------------------------------------------------------
# Test seams (CR-6a / TR-res-001)
# ---------------------------------------------------------------------------

func test_inject_config(reader: ConfigReader) -> void:
	_config_reader = reader
	var cfg: BaseConfig = reader.get_typed(&"resources", ResourcesConfig)
	if cfg != null and cfg is ResourcesConfig:
		_config = cfg as ResourcesConfig


## Inject a typed config directly (matches the Tank test-set pattern).
func test_set_config(config: ResourcesConfig) -> void:
	_config = config


func test_inject_assist_provider(provider: Callable) -> void:
	_is_eligible_for_assist = provider


## Advance time in fixed 1/120s substeps for deterministic decay tests.
func _test_advance_time(delta_seconds: float) -> void:
	if delta_seconds < 0.0:
		return
	const SUBSTEP := 1.0 / 120.0
	var remaining := delta_seconds
	while remaining > 0.0:
		var step: float = min(remaining, SUBSTEP)
		remaining -= step
		_now_ms += step * 1000.0
		for player_id in _player_state.keys():
			var state: Dictionary = _player_state[player_id]
			_apply_overflow_decay(state, step)
			_apply_ooc_decay(state, step)


func _test_reset() -> void:
	_player_state.clear()
	_frame_events.clear()
	_batch_kill_counts.clear()
	_now_ms = 0.0
	var cfg: BaseConfig = ConfigCatalog.get_typed(&"resources", ResourcesConfig)
	if cfg != null and cfg is ResourcesConfig:
		_config = cfg as ResourcesConfig
	else:
		_config = ResourcesConfig.new()
	_config_reader = ConfigCatalog
	_is_eligible_for_assist = func(_k: int, _a: int, _p: Vector2) -> bool:
		return false


# ---------------------------------------------------------------------------
# Bus event caching
# ---------------------------------------------------------------------------

func _on_combat_damage_resolved(event: DamageEvent) -> void:
	_frame_events.append({
		"kind": _KIND_DAMAGE, "event": event,
		"action_id": event.action_id, "batch_id": event.batch_id,
		"target_id": event.target_id,
	})


func _on_combat_entity_died(event: DamageEvent) -> void:
	_frame_events.append({
		"kind": _KIND_DEATH, "event": event,
		"action_id": event.action_id, "batch_id": event.batch_id,
		"target_id": event.target_id,
	})
	if event.batch_id != -1:
		_batch_kill_counts[event.batch_id] = int(_batch_kill_counts.get(event.batch_id, 0)) + 1


func _on_armor_counter_succeeded(action_id: int, player_id: int, reflected_projectile_ids: Array) -> void:
	_frame_events.append({
		"kind": _KIND_DUANG, "player_id": player_id, "action_id": action_id,
		"batch_id": -1, "target_id": -1,
		"reflected_count": reflected_projectile_ids.size(),
	})


func _on_player_lifecycle_changed(player_id: int, state: int) -> void:
	match state:
		LifecycleState.JOINED:
			register_player(player_id)
		LifecycleState.LEFT:
			unregister_player(player_id)
		LifecycleState.DIED:
			_handle_player_died(player_id)
		LifecycleState.RESPAWNED:
			# Respawn re-initializes with the retained energy set by DIED.
			pass


# ---------------------------------------------------------------------------
# Frame-end settlement (TR-res-002)
# ---------------------------------------------------------------------------

func _settle_frame_events() -> void:
	if _frame_events.is_empty():
		return
	var sorted_events: Array = _frame_events.duplicate()
	sorted_events.sort_custom(_compare_events)

	# Dedup by (action_id, target_id, event_kind); highest-priority base wins.
	var seen: Dictionary = {}
	var deduped: Array = []
	for entry in sorted_events:
		var key: Array = [entry.action_id, entry.batch_id, entry.target_id, entry.kind]
		if not seen.has(key):
			seen[key] = true
			deduped.append(entry)

	# Process deaths first (so combo state is current for damage events in the
	# same frame), then duang parries, then damage.
	var deaths: Array = []
	var parries: Array = []
	var damages: Array = []
	# action_ids that produced a Duang parry this frame. Per CR-1, when a parry
	# and a resulting kill share an action_id, the Duang base reward (70) wins
	# and the kill base is suppressed (Duang -> reflected bullet -> kill).
	var duang_actions: Dictionary = {}
	for entry in deduped:
		match entry.kind:
			_KIND_DEATH: deaths.append(entry)
			_KIND_DUANG:
				parries.append(entry)
				duang_actions[int(entry.action_id)] = true
			_KIND_DAMAGE: damages.append(entry)

	for entry in parries:
		_grant_duang(entry)
	for entry in deaths:
		_grant_kill(entry, duang_actions)
	for entry in damages:
		_grant_damage(entry)

	_frame_events.clear()
	_batch_kill_counts.clear()


func _compare_events(a: Dictionary, b: Dictionary) -> bool:
	if a.action_id != b.action_id:
		return int(a.action_id) < int(b.action_id)
	if a.batch_id != b.batch_id:
		return int(a.batch_id) < int(b.batch_id)
	return int(a.target_id) < int(b.target_id)


func _grant_duang(entry: Dictionary) -> void:
	var player_id: int = int(entry.player_id)
	if not _player_state.has(player_id):
		return
	# A single press emits once with every reflected bullet in the payload.
	# Reward = min(cap, 70 + 10*(count-1)) (GDD D.3 / CR-1). The action_id then
	# suppresses any normal kill base for kills caused by the reflected bullets.
	var count: int = max(1, int(entry.get("reflected_count", 1)))
	var reward: int = _config.energy_duang_parry_reward \
		+ (count - 1) * _config.energy_duang_extra_reflect_bonus
	reward = mini(reward, _config.energy_duang_max_reward_per_action)
	var gained: int = _gain_energy(player_id, reward,
		EnergySource.DUANG_PARRY, int(entry.action_id))
	# A successful parry is a combat event — refresh in-combat status so OOC
	# decay does not begin immediately after the reward.
	if gained > 0:
		var state: Dictionary = _player_state[player_id]
		state.last_gain_ms = _now_ms


func _grant_kill(entry: Dictionary, duang_actions: Dictionary = {}) -> void:
	var event: DamageEvent = entry.event
	if event.feedback_profile == LASER_BEAM_FEEDBACK_PROFILE:
		# CR-1 hard rule: laser kills grant 0 energy / 0 combo / 0 assist.
		return
	var player_id: int = event.instigator_player_id
	if player_id == -1 or not _player_state.has(player_id):
		return
	if event.feedback_profile == AIRSTRIKE_FEEDBACK_PROFILE:
		# #6 rule 15 airstrike tier: a FLAT normal-kill base per executed enemy.
		# No combo growth, no chain/close/weakpoint/ram bonuses, no assist
		# shares. The star ENERGY_GAIN multiplier still applies inside
		# _gain_energy (ADR-0018).
		var airstrike_state: Dictionary = _player_state[player_id]
		airstrike_state.last_gain_ms = _now_ms
		_gain_energy(player_id, _config.energy_normal_kill_reward,
			EnergySource.NORMAL_KILL, int(entry.action_id))
		return
	var state: Dictionary = _player_state[player_id]

	# CR-1: a Duang parry that results in this kill owns the reward for the
	# action; suppress the kill BASE but still apply the chain bonus (a chained
	# explosion is a separate spatial payoff, not part of the parry reward).
	var duang_owns_action: bool = duang_actions.has(int(entry.action_id))

	# --- Combo (within window, measured on the absolute combat clock) ---
	if _now_ms - float(state.combo_last_kill_ms) <= _config.combo_window_ms:
		state.combo_count += 1
	else:
		state.combo_count = 1
	state.combo_last_kill_ms = _now_ms
	state.last_gain_ms = _now_ms  # any gain refreshes in-combat status
	var combo_mult: float = _config.combo_multiplier_for(int(state.combo_count))
	combo_updated.emit(player_id, int(state.combo_count), combo_mult)

	# --- Base reward: highest-priority single source (CR-1, never additive) ---
	var base: int = 0
	var source: int = EnergySource.NORMAL_KILL
	if not duang_owns_action:
		var dist: float = event.instigator_position.distance_to(event.hit_position)
		if event.damage_type == DamageEvent.DamageType.RAM:
			base = _config.energy_ram_kill_reward
			source = EnergySource.RAM_KILL
		elif dist < _config.close_range_threshold_px:
			base = _config.energy_close_range_kill_reward
			source = EnergySource.CLOSE_RANGE_KILL
		elif event.is_weakpoint:
			base = _config.energy_weakpoint_kill_reward
			source = EnergySource.WEAKPOINT_KILL
		else:
			base = _config.energy_normal_kill_reward
			source = EnergySource.NORMAL_KILL

	# Chain-explosion bonus: +5 per kill when the same batch kills >= 2.
	var chain_bonus: int = 0
	if event.batch_id != -1 and int(_batch_kill_counts.get(event.batch_id, 0)) >= 2:
		chain_bonus = _config.energy_chain_explosion_bonus

	if base == 0 and chain_bonus == 0:
		return  # Duang owns this action and no chain bonus — parry reward already paid.

	var final_amount: int = int(floor(
		(float(base) + float(chain_bonus)) * combo_mult * _config.upgrade_energy_bonus_mult))
	var gained: int = _gain_energy(player_id, final_amount, source, int(entry.action_id))

	# Assist: 30% of the killer's actual gain (floor 1) to eligible teammates.
	if gained > 0:
		for assistant_id in _player_state.keys():
			if int(assistant_id) == player_id:
				continue
			if _is_eligible_for_assist.call(player_id, int(assistant_id), event.hit_position):
				var assist_amount: int = max(1, int(floor(float(gained) * _config.assist_energy_ratio)))
				_gain_energy(int(assistant_id), assist_amount, EnergySource.NORMAL_KILL, -1)


func _grant_damage(entry: Dictionary) -> void:
	var event: DamageEvent = entry.event
	if event.feedback_profile == LASER_BEAM_FEEDBACK_PROFILE:
		return
	if event.feedback_profile == AIRSTRIKE_FEEDBACK_PROFILE:
		# Airstrikes pay the flat per-KILL base only; elites that survive the
		# heavy hit (rule 15, M3 seam) grant no non-kill damage energy.
		return
	# Damage events that are killing blows are handled as kills; skip the
	# non-kill damage reward for those (CR-1 highest-priority applies).
	if event.is_killing_blow:
		return
	var player_id: int = event.instigator_player_id
	if player_id == -1 or not _player_state.has(player_id):
		return

	var amount: int = 0
	var source: int = EnergySource.NORMAL_DAMAGE
	var state: Dictionary = _player_state[player_id]
	if event.is_weakpoint:
		# Weakpoint-hit reward has a per-target 2s cooldown (absolute clock).
		var last_hit: float = float(state.weakpoint_cooldowns.get(event.target_id, -999999.0))
		if _now_ms - last_hit >= _config.weakpoint_reward_cooldown_ms:
			state.weakpoint_cooldowns[event.target_id] = _now_ms
			amount = _config.energy_weakpoint_hit_reward
			source = EnergySource.WEAKPOINT_HIT
		else:
			return
	else:
		amount = _config.energy_normal_damage_reward
		source = EnergySource.NORMAL_DAMAGE

	state.last_gain_ms = _now_ms
	_gain_energy(player_id, amount, source, int(entry.action_id))


func _gain_energy(player_id: int, amount: int, source: int, action_id: int) -> int:
	if amount <= 0 or not _player_state.has(player_id):
		return 0
	# Star energy-gain multiplier (#6 F-1 ENERGY_GAIN axis): single entry point
	# for ALL energy sources, so laser charge, Duang charge and airstrike base
	# energy all scale. Read live; ResourcesConfig is never mutated.
	var scaled_amount: int = int(round(float(amount)
		* PowerupDirector.get_star_multiplier(PickupConfig.Axis.ENERGY_GAIN)))
	var state: Dictionary = _player_state[player_id]
	var before: int = int(state.energy)
	state.energy = mini(before + scaled_amount, _config.max_energy_overflow)
	var gained: int = int(state.energy) - before
	if gained > 0:
		energy_gained.emit(player_id, gained, int(state.energy), source, action_id)
		_update_energy_state(player_id, state)
	return gained


# --- Death / respawn (CR-7) ---

func _handle_player_died(player_id: int) -> void:
	if not _player_state.has(player_id):
		return
	var state: Dictionary = _player_state[player_id]
	var retained: int = min(int(state.energy), 20)  # never increases on death
	state.energy = retained
	state.combo_count = 0
	state.combo_last_kill_ms = -1.0
	state.last_gain_ms = _now_ms
	state.ooc_decay_accum = 0.0
	state.overflow_decay_accum = 0.0
	state.weakpoint_cooldowns.clear()
	combo_updated.emit(player_id, 0, 1.0)
	_update_energy_state(player_id, state)


# --- Decay (TR-res-004 fractional accumulators) ---

func _apply_ooc_decay(state: Dictionary, delta: float) -> void:
	# OOC decay begins [out_of_combat_timeout_ms] after the last energy gain,
	# measured on the absolute combat clock (so it behaves identically in
	# production and _test_advance_time).
	if _now_ms - float(state.last_gain_ms) < _config.out_of_combat_timeout_ms:
		state.ooc_decay_accum = 0.0
		return
	state.ooc_decay_accum += float(state.energy) * _config.energy_decay_rate_per_sec * delta
	var decay_amount: int = int(floor(state.ooc_decay_accum))
	if decay_amount > 0:
		state.ooc_decay_accum -= float(decay_amount)
		state.energy = max(int(state.energy) - decay_amount, _config.minimum_energy_after_decay)


func _apply_overflow_decay(state: Dictionary, delta: float) -> void:
	if int(state.energy) <= _config.base_energy_cap:
		state.overflow_decay_accum = 0.0
		return
	state.overflow_decay_accum += float(_config.overflow_decay_per_sec) * delta
	var decay_amount: int = int(floor(state.overflow_decay_accum))
	if decay_amount > 0:
		state.overflow_decay_accum -= float(decay_amount)
		state.energy = max(int(state.energy) - decay_amount, _config.base_energy_cap)


# ---------------------------------------------------------------------------

func _fresh_state(starting_energy: int) -> Dictionary:
	return {
		"energy": starting_energy,
		"combo_count": 0,
		"combo_last_kill_ms": -1.0,
		"last_gain_ms": 0.0,
		"weakpoint_cooldowns": {},
		"ooc_decay_accum": 0.0,
		"overflow_decay_accum": 0.0,
	}


func _update_energy_state(player_id: int, state: Dictionary) -> void:
	if player_id == -1:
		return
	var in_combat: bool = _now_ms - float(state.last_gain_ms) < _config.out_of_combat_timeout_ms
	var is_overflowing: bool = int(state.energy) > _config.base_energy_cap
	energy_state_changed.emit(player_id, in_combat, is_overflowing)
