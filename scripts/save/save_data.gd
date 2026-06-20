## The canonical persisted state of the game.
##
## JSON-serialised by `SaveSystem` as plain dicts/arrays (not via Resource serialisation —
## that path ties us to Godot internals and is brittle across engine upgrades).
##
## When this shape changes, bump `CURRENT_SCHEMA_VERSION` and add a migration in
## `SaveMigrator`. Fields must be additive; renames break legacy saves.
class_name SaveData
extends RefCounted

## Current schema version authored in code. Bump on every shape change.
## v2 (M3a): adds `meta_upgrade_levels` for the permanent meta-progression layer.
const CURRENT_SCHEMA_VERSION: int = 2

var schema_version: int = CURRENT_SCHEMA_VERSION

## Currency balances keyed by stable string (see Enums.CURRENCY_TYPE_KEYS).
## String keys — not enum values — because JSON keys must be strings and we want
## schema stability across Godot enum-name refactors.
var currencies: Dictionary = {}

var total_play_seconds: int = 0
var last_saved_unix_ms: int = 0
var ascension_level: int = 0
var essence_lifetime: int = 0

## M3a meta-progression: permanent upgrade levels keyed by MetaUpgrades.TRACK_IDS.
## track_id:String -> level:int. hydrate() backfills every track to 0.
var meta_upgrade_levels: Dictionary = {}


## Factory for a brand-new save. Already hydrated.
static func new_game() -> SaveData:
	var data := SaveData.new()
	data.last_saved_unix_ms = Time.get_unix_time_from_system() * 1000
	data.hydrate()
	return data


## Populate any missing structural defaults. Safe to call multiple times.
## Called by SaveSystem after each successful load.
func hydrate() -> void:
	for type: int in Enums.ALL_CURRENCY_TYPES:
		var key: String = Enums.CURRENCY_TYPE_KEYS[type]
		if not currencies.has(key):
			currencies[key] = 0
	for track_id: String in MetaUpgrades.TRACK_IDS:
		if not meta_upgrade_levels.has(track_id):
			meta_upgrade_levels[track_id] = 0


## Convert to a plain Dictionary suitable for JSON.stringify.
func to_dict() -> Dictionary:
	return {
		"schema_version": schema_version,
		"currencies": currencies.duplicate(),
		"total_play_seconds": total_play_seconds,
		"last_saved_unix_ms": last_saved_unix_ms,
		"ascension_level": ascension_level,
		"essence_lifetime": essence_lifetime,
		"meta_upgrade_levels": meta_upgrade_levels.duplicate(),
	}


## Inverse of `to_dict`. Expects an already-migrated dictionary.
static func from_dict(d: Dictionary) -> SaveData:
	var data := SaveData.new()
	data.schema_version = int(d.get("schema_version", CURRENT_SCHEMA_VERSION))
	data.currencies = (d.get("currencies", {}) as Dictionary).duplicate()
	data.total_play_seconds = int(d.get("total_play_seconds", 0))
	data.last_saved_unix_ms = int(d.get("last_saved_unix_ms", 0))
	data.ascension_level = int(d.get("ascension_level", 0))
	data.essence_lifetime = int(d.get("essence_lifetime", 0))
	data.meta_upgrade_levels = (d.get("meta_upgrade_levels", {}) as Dictionary).duplicate()
	data.hydrate()
	return data


## Helper for wallet/etc. to read a currency balance.
func get_currency(type: int) -> int:
	hydrate()
	return int(currencies[Enums.CURRENCY_TYPE_KEYS[type]])


## Helper — setter that goes through the string-key map.
func set_currency(type: int, value: int) -> void:
	hydrate()
	currencies[Enums.CURRENCY_TYPE_KEYS[type]] = value
