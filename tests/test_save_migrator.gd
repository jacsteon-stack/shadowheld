## SaveMigrator — schema migration correctness (v0 → v1 → v2).
extends TestCase


func test_v0_to_v1_adds_gems_default_zero_and_preserves_other_currencies() -> void:
	# Single-hop: calls the v0→v1 step directly so schema_version lands on 1, not 2.
	var v0: Dictionary = {
		"schema_version": 0,
		"currencies": {
			"gold": 500,
			"scrap": 20,
			"essence": 5,
		},
	}

	var migrated: Dictionary = SaveMigrator._migrate_v0_to_v1(v0)

	assert_eq(1, migrated["schema_version"], "single v0→v1 hop must land on v1")
	assert_eq(500, migrated["currencies"]["gold"], "gold must be preserved")
	assert_eq(20, migrated["currencies"]["scrap"], "scrap must be preserved")
	assert_eq(5, migrated["currencies"]["essence"], "essence must be preserved")
	assert_eq(0, migrated["currencies"]["gems"], "gems must be added with default 0")


func test_v0_to_v2_chains_and_preserves_currencies() -> void:
	# v0 has no gems and no meta layer; the full chain must add both, bump to v2,
	# and leave the real currency values untouched.
	var v0: Dictionary = {
		"schema_version": 0,
		"currencies": {
			"gold": 1234,
			"scrap": 50,
			"essence": 10,
			"essence_shards": 0,
			"ascension_shards": 0,
		},
		"total_play_seconds": 0,
	}

	var migrated: Dictionary = SaveMigrator.migrate(v0)

	assert_eq(2, migrated["schema_version"], "v0 must chain all the way to v2")
	assert_eq(1234, migrated["currencies"]["gold"])
	assert_eq(50, migrated["currencies"]["scrap"])
	assert_eq(0, migrated["currencies"]["gems"], "v0→v1 must add gems with default 0")
	assert_true(migrated.has("meta_upgrade_levels"), "v1→v2 must add meta_upgrade_levels")
	assert_true(
		(migrated["meta_upgrade_levels"] as Dictionary).is_empty(),
		"v1→v2 seeds an empty dict (SaveData.hydrate backfills tracks later)"
	)


func test_v1_to_v2_adds_empty_meta_dict_and_bumps_version() -> void:
	var v1: Dictionary = {
		"schema_version": 1,
		"currencies": {"gold": 7, "gems": 3},
		"essence_lifetime": 42,
	}

	var migrated: Dictionary = SaveMigrator.migrate(v1)

	assert_eq(2, migrated["schema_version"])
	assert_eq(7, migrated["currencies"]["gold"], "v1→v2 must not touch currencies")
	assert_eq(3, migrated["currencies"]["gems"])
	assert_eq(42, migrated["essence_lifetime"], "v1→v2 must not touch unrelated fields")
	assert_true(migrated.has("meta_upgrade_levels"))
	assert_true((migrated["meta_upgrade_levels"] as Dictionary).is_empty())


func test_v1_to_v2_preserves_existing_meta_levels() -> void:
	# If a v1 doc somehow already carries meta levels, the migration is a no-op
	# on that field (additive only — never clobbers).
	var v1: Dictionary = {
		"schema_version": 1,
		"currencies": {"gold": 1},
		"meta_upgrade_levels": {"vitality": 4, "power": 2},
	}

	var migrated: Dictionary = SaveMigrator.migrate(v1)

	assert_eq(2, migrated["schema_version"])
	assert_eq(4, int(migrated["meta_upgrade_levels"]["vitality"]))
	assert_eq(2, int(migrated["meta_upgrade_levels"]["power"]))


func test_missing_schema_version_treated_as_zero_chains_to_v2() -> void:
	var legacy: Dictionary = {"currencies": {"gold": 5}}
	var migrated: Dictionary = SaveMigrator.migrate(legacy)
	assert_eq(2, migrated["schema_version"], "absent version starts at v0, chains to v2")
	assert_eq(0, migrated["currencies"]["gems"])
	assert_true(migrated.has("meta_upgrade_levels"))


func test_current_version_unchanged() -> void:
	var current: Dictionary = {
		"schema_version": SaveData.CURRENT_SCHEMA_VERSION,
		"currencies": {"gold": 1, "gems": 2},
		"meta_upgrade_levels": {"haste": 9},
	}
	var result: Dictionary = SaveMigrator.migrate(current)
	assert_eq(SaveData.CURRENT_SCHEMA_VERSION, result["schema_version"])
	assert_eq(2, result["currencies"]["gems"])
	assert_eq(9, int(result["meta_upgrade_levels"]["haste"]), "already-current doc is untouched")


func test_future_version_returns_empty_dict_and_logs_error() -> void:
	# We can't easily intercept push_error in pure GDScript, but we can verify
	# the contract: returns empty dict to signal failure.
	var future: Dictionary = {"schema_version": SaveData.CURRENT_SCHEMA_VERSION + 1}
	var result: Dictionary = SaveMigrator.migrate(future)
	assert_true(result.is_empty(), "future schema_version must fail loud (empty dict)")


func test_migrate_does_not_mutate_input() -> void:
	var original: Dictionary = {
		"schema_version": 0,
		"currencies": {"gold": 100},
	}
	var snapshot: Dictionary = original.duplicate(true)

	SaveMigrator.migrate(original)

	assert_eq(snapshot["schema_version"], original["schema_version"], "input must not be mutated")
	assert_eq(snapshot["currencies"]["gold"], original["currencies"]["gold"])
	assert_false(original["currencies"].has("gems"), "input must not be mutated (no new fields)")
	assert_false(original.has("meta_upgrade_levels"), "input must not gain meta_upgrade_levels")
