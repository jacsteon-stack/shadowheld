## SaveData — M3a meta-upgrade levels persistence: round-trip, hydrate backfill,
## schema version bump. Pure RefCounted logic, no SceneTree needed.
extends TestCase


func test_schema_version_is_two() -> void:
	assert_eq(2, SaveData.CURRENT_SCHEMA_VERSION, "M3a bumps schema to v2")


func test_new_game_hydrates_all_tracks_to_zero() -> void:
	var data: SaveData = SaveData.new_game()
	for track_id: String in MetaUpgrades.TRACK_IDS:
		assert_true(
			data.meta_upgrade_levels.has(track_id),
			"new_game must backfill track '%s'" % track_id
		)
		assert_eq(0, int(data.meta_upgrade_levels[track_id]), "default level is 0")


func test_round_trip_preserves_levels() -> void:
	var data: SaveData = SaveData.new_game()
	data.meta_upgrade_levels["vitality"] = 5
	data.meta_upgrade_levels["power"] = 3
	data.meta_upgrade_levels["attunement"] = 10

	var doc: Dictionary = data.to_dict()
	assert_true(doc.has("meta_upgrade_levels"), "to_dict must carry meta_upgrade_levels")

	var restored: SaveData = SaveData.from_dict(doc)
	assert_eq(5, int(restored.meta_upgrade_levels["vitality"]))
	assert_eq(3, int(restored.meta_upgrade_levels["power"]))
	assert_eq(10, int(restored.meta_upgrade_levels["attunement"]))


func test_to_dict_does_not_alias_internal_dict() -> void:
	# Mutating the dict returned by to_dict must not corrupt the live SaveData.
	var data: SaveData = SaveData.new_game()
	data.meta_upgrade_levels["haste"] = 2
	var doc: Dictionary = data.to_dict()
	(doc["meta_upgrade_levels"] as Dictionary)["haste"] = 999
	assert_eq(2, int(data.meta_upgrade_levels["haste"]), "to_dict must deep-copy the dict")


func test_from_dict_backfills_missing_tracks() -> void:
	# A partial dict (only one track present) must come back fully hydrated.
	var doc: Dictionary = {
		"schema_version": 2,
		"currencies": {},
		"meta_upgrade_levels": {"power": 4},
	}
	var data: SaveData = SaveData.from_dict(doc)
	assert_eq(4, int(data.meta_upgrade_levels["power"]))
	for track_id: String in MetaUpgrades.TRACK_IDS:
		assert_true(data.meta_upgrade_levels.has(track_id), "hydrate backfills '%s'" % track_id)
	assert_eq(0, int(data.meta_upgrade_levels["vitality"]), "absent track backfilled to 0")


func test_from_dict_without_meta_key_yields_all_zero() -> void:
	# A v1-shaped (already migrated) doc with no meta key still hydrates cleanly.
	var doc: Dictionary = {"schema_version": 2, "currencies": {}}
	var data: SaveData = SaveData.from_dict(doc)
	for track_id: String in MetaUpgrades.TRACK_IDS:
		assert_eq(0, int(data.meta_upgrade_levels.get(track_id, -1)), "missing key → 0")


func test_hydrate_is_idempotent_and_preserves_nonzero() -> void:
	var data: SaveData = SaveData.new()
	data.meta_upgrade_levels = {"overcharge": 7}
	data.hydrate()
	data.hydrate()
	assert_eq(7, int(data.meta_upgrade_levels["overcharge"]), "hydrate must not reset existing levels")
	assert_eq(0, int(data.meta_upgrade_levels["vitality"]))
