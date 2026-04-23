## SaveSystem — round-trip, dual-slot rotation, corruption fallback.
## Uses a per-test temp directory under user:// so the runs don't clobber each other.
extends TestCase


var _save: Node
var _test_root: String


func _get_save_system() -> Node:
	return Engine.get_main_loop().root.get_node("SaveSystem")


func before_each() -> void:
	_save = _get_save_system()
	# Unique root per test to isolate sequence state.
	_test_root = "user://test_saves_%d/" % Time.get_ticks_usec()
	_save.set_save_root_for_tests(_test_root)


func after_each() -> void:
	_save.clear_save_root_for_tests()


func test_round_trip_preserves_currencies_and_metadata() -> void:
	var loaded: SaveData = _save.load_game()
	loaded.set_currency(Enums.CurrencyType.GOLD, 1234)
	loaded.set_currency(Enums.CurrencyType.ESSENCE, 77)
	loaded.ascension_level = 3
	loaded.total_play_seconds = 9999

	_save.save()

	# Simulate relaunch: reset the autoload to a fresh state at the same root.
	_save.set_save_root_for_tests(_test_root)
	var reloaded: SaveData = _save.load_game()

	assert_eq(1234, reloaded.get_currency(Enums.CurrencyType.GOLD))
	assert_eq(77, reloaded.get_currency(Enums.CurrencyType.ESSENCE))
	assert_eq(3, reloaded.ascension_level)
	assert_eq(9999, reloaded.total_play_seconds)


func test_save_alternates_between_two_slots() -> void:
	_save.load_game()
	_save.current.set_currency(Enums.CurrencyType.GOLD, 1)

	_save.save()
	assert_true(FileAccess.file_exists(_test_root + "slot_a.sav"), "first save goes to slot_a")
	assert_false(FileAccess.file_exists(_test_root + "slot_b.sav"))

	_save.current.set_currency(Enums.CurrencyType.GOLD, 2)
	_save.save()
	assert_true(FileAccess.file_exists(_test_root + "slot_a.sav"))
	assert_true(FileAccess.file_exists(_test_root + "slot_b.sav"), "second save populates slot_b")


func test_load_prefers_slot_with_higher_sequence() -> void:
	_save.load_game()
	_save.current.set_currency(Enums.CurrencyType.GOLD, 10)
	_save.save()   # slot_a, seq 1

	_save.current.set_currency(Enums.CurrencyType.GOLD, 20)
	_save.save()   # slot_b, seq 2

	_save.current.set_currency(Enums.CurrencyType.GOLD, 30)
	_save.save()   # slot_a, seq 3

	_save.set_save_root_for_tests(_test_root)
	var reloaded: SaveData = _save.load_game()
	assert_eq(30, reloaded.get_currency(Enums.CurrencyType.GOLD), "must pick the freshest sequence")


func test_corrupt_primary_slot_falls_back_to_sibling() -> void:
	_save.load_game()
	_save.current.set_currency(Enums.CurrencyType.GOLD, 100)
	_save.save()   # slot_a, seq 1
	_save.current.set_currency(Enums.CurrencyType.GOLD, 200)
	_save.save()   # slot_b, seq 2
	_save.current.set_currency(Enums.CurrencyType.GOLD, 300)
	_save.save()   # slot_a, seq 3 (freshest)

	# Corrupt the freshest.
	_save.corrupt_slot_for_tests("slot_a.sav", PackedByteArray([0, 1, 2, 3, 4]))

	_save.set_save_root_for_tests(_test_root)
	# set_save_root_for_tests resets counters, so re-corrupt after.
	_save.corrupt_slot_for_tests("slot_a.sav", PackedByteArray([0, 1, 2, 3, 4]))
	var reloaded: SaveData = _save.load_game()

	assert_eq(200, reloaded.get_currency(Enums.CurrencyType.GOLD), "fallback must use slot_b seq 2")


func test_empty_store_yields_fresh_save_data() -> void:
	var data: SaveData = _save.load_game()

	assert_not_null(data)
	assert_eq(SaveData.CURRENT_SCHEMA_VERSION, data.schema_version)
	assert_eq(0, data.get_currency(Enums.CurrencyType.GOLD))


func test_new_save_data_is_hydrated_for_every_currency() -> void:
	var data: SaveData = SaveData.new_game()
	for type: int in Enums.ALL_CURRENCY_TYPES:
		assert_eq(0, data.get_currency(type), "new save should start at 0 for %s" % Enums.CURRENCY_TYPE_KEYS[type])
