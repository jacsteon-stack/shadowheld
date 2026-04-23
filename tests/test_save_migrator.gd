## SaveMigrator — schema migration correctness.
extends TestCase


func test_v0_to_v1_adds_gems_default_zero_and_preserves_other_currencies() -> void:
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

	assert_eq(1, migrated["schema_version"])
	assert_eq(1234, migrated["currencies"]["gold"])
	assert_eq(50, migrated["currencies"]["scrap"])
	assert_eq(0, migrated["currencies"]["gems"], "v0→v1 must add gems with default 0")


func test_missing_schema_version_treated_as_zero() -> void:
	var legacy: Dictionary = {"currencies": {"gold": 5}}
	var migrated: Dictionary = SaveMigrator.migrate(legacy)
	assert_eq(1, migrated["schema_version"])


func test_current_version_unchanged() -> void:
	var current: Dictionary = {
		"schema_version": SaveData.CURRENT_SCHEMA_VERSION,
		"currencies": {"gold": 1, "gems": 2},
	}
	var result: Dictionary = SaveMigrator.migrate(current)
	assert_eq(SaveData.CURRENT_SCHEMA_VERSION, result["schema_version"])
	assert_eq(2, result["currencies"]["gems"])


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
