class_name CatalogEntry
extends Resource

## One row of res://config/catalog_manifest.tres (ADR-0001).
##
## Maps a catalog [key] to the config Resource at [path]. The catalog loads
## each entry on startup and serves it under [key].

## Catalog key the config is served under (e.g. &"tank_movement").
@export var key: StringName = &""

## Res:// path to the config .tres file.
@export var path: String = ""
