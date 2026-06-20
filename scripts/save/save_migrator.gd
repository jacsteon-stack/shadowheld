## Migrates serialised save dictionaries from older schema versions to the current one.
## Unknown versions fail loud — refusing to boot is safer than running on guessed state.
class_name SaveMigrator
extends RefCounted


## Apply migrations in sequence until the document reports SaveData.CURRENT_SCHEMA_VERSION.
## Returns the migrated dictionary (always a new object).
## Pushes an error and returns null on failure — caller falls back to fresh SaveData.
static func migrate(document: Dictionary) -> Dictionary:
	if document == null:
		push_error("SaveMigrator.migrate: null document")
		return {}

	var doc: Dictionary = document.duplicate(true)
	var version: int = int(doc.get("schema_version", 0))

	if version > SaveData.CURRENT_SCHEMA_VERSION:
		push_error(
			"Save file schema v%d is newer than current v%d. "
			% [version, SaveData.CURRENT_SCHEMA_VERSION] +
			"Refusing to downgrade — this save was produced by a newer build."
		)
		return {}

	while version < SaveData.CURRENT_SCHEMA_VERSION:
		match version:
			0:
				doc = _migrate_v0_to_v1(doc)
			1:
				doc = _migrate_v1_to_v2(doc)
			_:
				push_error(
					"No migration registered for schema v%d → v%d. Add one in save_migrator.gd."
					% [version, version + 1]
				)
				return {}

		var next_version: int = int(doc.get("schema_version", -1))
		if next_version <= version:
			push_error(
				"Migration from v%d did not advance schema_version (got v%d)."
				% [version, next_version]
			)
			return {}
		version = next_version

	return doc


## v0 → v1 migration. v0 had no `gems` currency; v1 introduces it with a default of 0.
## Mirrors how real migrations are authored: additive, defaults for new fields,
## don't touch unrelated data.
static func _migrate_v0_to_v1(doc: Dictionary) -> Dictionary:
	var out: Dictionary = doc.duplicate(true)
	var currencies: Dictionary = out.get("currencies", {})
	if not currencies.has("gems"):
		currencies["gems"] = 0
	out["currencies"] = currencies
	out["schema_version"] = 1
	return out


## v1 → v2 migration (M3a). v1 had no permanent meta-progression; v2 introduces
## `meta_upgrade_levels`. Additive: seed an empty dict (SaveData.hydrate backfills
## every MetaUpgrades.TRACK_IDS to 0 on load). Never touches currencies or other fields.
static func _migrate_v1_to_v2(doc: Dictionary) -> Dictionary:
	var out: Dictionary = doc.duplicate(true)
	if not out.has("meta_upgrade_levels"):
		out["meta_upgrade_levels"] = {}
	out["schema_version"] = 2
	return out
