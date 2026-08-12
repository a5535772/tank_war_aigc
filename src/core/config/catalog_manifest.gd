class_name CatalogManifest
extends Resource

## The catalog manifest Resource (ADR-0001).
##
## res://config/catalog_manifest.tres is one of these. The catalog iterates
## [entries] at startup and loads each entry's path into the keyed table.

@export var entries: Array[CatalogEntry] = []
