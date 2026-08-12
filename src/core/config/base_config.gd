class_name BaseConfig
extends Resource

## Base class for all data-driven gameplay configs (ADR-0001 D.5).
##
## Concrete configs are Resources with @export fields and a schema [version]
## starting at 1. They live as .tres files under res://config/ and are served
## by ConfigCatalog. Production code never hardcodes gameplay numbers — it
## reads them through the catalog. Schema changes are append-only until the
## Save GDD (#22); see src/core/config/SCHEMA_VERSIONS.md.

## Schema version. Starts at 1; bump on append-only changes.
@export var version: int = 1

## Validate this config's fields. Returns an Array of human-readable error
## strings; an empty Array means valid. Override and call super.validate().
func validate() -> Array[String]:
	return []

## Return a last-known-good copy with engine-safe defaults for fields that
## could fail to load on a fresh engine import. Override per config.
func engine_safe_default() -> BaseConfig:
	return self
