class_name ConfigReader
extends Node

## Abstract configuration read contract (ADR-0001 D.5).
##
## ConfigCatalog (production) and MockConfigProvider (tests/mocks/) both extend
## this. Consumers depend only on this surface, never on catalog internals.

## Catalog loading state.
enum State { LOADING, READY, FAILED }

## Returns the typed config for [key], or null if absent. [_expected] is the
## concrete Script used for type validation (added when list/config validation
## lands in phase 1).
func get_typed(_key: StringName, _expected: Script) -> BaseConfig:
	return null

## Returns the rows for a list-keyed config, or empty if absent.
func get_list(_key: StringName, _row_expected: Script) -> Array[BaseConfig]:
	return []

## Returns true if [key] is registered.
func has(_key: StringName) -> bool:
	return false

## Returns every registered top-level key.
func list_all() -> Array[StringName]:
	return []

## Returns the current State value.
func state() -> int:
	return State.LOADING
