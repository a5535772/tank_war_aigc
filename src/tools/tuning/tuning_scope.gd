class_name TuningScope
extends RefCounted

## A named set of knobs over one config, plus the policy for whether and where
## they persist (FEEL-04). This is the unit the dev panels are built from: a
## panel is a list of scopes, and a "tab" is the scope's knobs split by group.
##
## Ownership is explicit so nothing has to keep a cross-panel denylist in sync
## (the old FeelTunerModel.PANEL_F3_ONLY): a scope either names the fields it
## owns ([member only]) or takes the config's whole surface minus the ones a
## session-only scope owns ([member session_only_foreign]).
##
## [member save_path] empty means session-only: the scope can be edited and
## snapshotted but [method save] refuses, so its values never reach disk.

var id: StringName
var title: String
var config: BaseConfig
## "" = session-only; otherwise the .tres this scope writes.
var save_path: String

## Empty = every editable field. When non-empty, only these names are owned.
var only: Array[String] = []
## Fields owned by a *session-only* sibling scope over the same config. They are
## not shown here and [method save] never writes them, so they stay at their code
## default in this scope's file and a scratch-panel edit cannot leak into it.
var session_only_foreign: Array[String] = []

## Values as last written to / loaded from disk. Drives the "改动 N 项" count.
var _baseline: Dictionary = {}


func _init(p_id: StringName, p_title: String, p_config: BaseConfig,
		p_save_path: String = "") -> void:
	id = p_id
	title = p_title
	config = p_config
	save_path = p_save_path
	_baseline = snapshot()


## True when this scope writes nothing to disk.
func is_session_only() -> bool:
	return save_path.is_empty()


## Every knob this scope owns, in config declaration order.
func knobs() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for knob in TuningKnob.build_all(config):
		var name := String(knob.name)
		if session_only_foreign.has(name):
			continue
		if not only.is_empty() and not only.has(name):
			continue
		out.append(knob)
	return out


## Knobs of [param group] only (one panel tab section).
func knobs_in_group(group: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for knob in knobs():
		if StringName(String(knob.group)) == group:
			out.append(knob)
	return out


func has(field_name: String) -> bool:
	for knob in knobs():
		if String(knob.name) == field_name:
			return true
	return false


## Set [param field_name] clamped to its declared range. False when the name is
## not one of this scope's knobs.
func apply(field_name: String, value: Variant) -> bool:
	if not has(field_name):
		return false
	return TuningKnob.apply(config, field_name, value)


## Reset one knob to the value its script declares (the per-row undo).
func reset_one(field_name: String) -> void:
	if not has(field_name):
		return
	config.set(field_name, TuningKnob.default_value(config, field_name))


## Current values of every owned knob, for the panel's open snapshot.
func snapshot() -> Dictionary:
	var out: Dictionary = {}
	for knob in knobs():
		out[String(knob.name)] = config.get(String(knob.name))
	return out


## Restore a [method snapshot] without clamping (values came from the config).
func restore(values: Dictionary) -> void:
	for key: String in values.keys():
		if has(key):
			config.set(key, values[key])


## Owned knobs whose current value differs from the last saved baseline.
func changed() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for knob in knobs():
		var name := String(knob.name)
		if not _baseline.has(name) or config.get(name) != _baseline[name]:
			out.append(knob)
	return out


## True when [param field_name] differs from the last saved baseline.
func is_dirty(field_name: String) -> bool:
	if not _baseline.has(field_name):
		return true
	return config.get(field_name) != _baseline[field_name]


## The last-saved value of [param field_name] (what a save would replace), or
## null when the scope has never seen it.
func baseline_value(field_name: String) -> Variant:
	return _baseline.get(field_name, null)


## Validation messages for the panel footer; empty means valid.
func errors() -> Array[String]:
	if config == null:
		return []
	return config.validate()


## False when the config fails [method validate]. Cross-field rules (e.g. a
## multiplier that must stay >= 1) are not expressible as a per-knob range, so
## the panel gates saving on this rather than trusting the clamps.
func is_valid() -> bool:
	return errors().is_empty()


## Write this scope to [member save_path].
##
## Saves a fresh resource carrying only the values this scope owns. Every other
## field — another scope's knobs, and [member session_only_foreign] scratch
## values — stays at its script default and is therefore omitted by the
## serializer. That is what keeps a drag in F3 out of config/feel.tres and a
## balance tweak made elsewhere out of config/main_gun.tres.
##
## Returns [constant ERR_UNAVAILABLE] for a session-only scope.
func save() -> Error:
	if is_session_only():
		return ERR_UNAVAILABLE
	if config == null or not config.has_method("validate"):
		return ERR_INVALID_PARAMETER
	var script: Script = config.get_script() as Script
	if script == null:
		return ERR_INVALID_PARAMETER
	var out: BaseConfig = script.new() as BaseConfig
	if out == null:
		return ERR_INVALID_PARAMETER
	for knob in knobs():
		out.set(String(knob.name), config.get(String(knob.name)))

	var err := ResourceSaver.save(out, save_path, ResourceSaver.FLAG_CHANGE_PATH)
	if err == OK:
		mark_saved()
	return err


## Treat the current values as the on-disk baseline (after a successful save).
func mark_saved() -> void:
	_baseline = snapshot()
