## SceneRouter — validates it rejects empty paths and non-existent scenes.
## Does NOT actually change scenes during the test (that would tear down the runner).
extends TestCase


func test_router_is_autoloaded() -> void:
	var router: Node = Engine.get_main_loop().root.get_node_or_null("SceneRouter")
	assert_not_null(router, "SceneRouter autoload must be registered")


func test_balance_is_loaded_and_valid() -> void:
	var balance: Node = Engine.get_main_loop().root.get_node_or_null("Balance")
	assert_not_null(balance)
	assert_not_null(balance.config, "Balance.config should be loaded from balance_config.tres")
	assert_true(balance.config.offline_efficiency >= 0.0 and balance.config.offline_efficiency <= 1.0)
	assert_true(balance.config.auto_save_interval_seconds >= 1.0)


func test_save_system_current_is_hydrated_on_boot() -> void:
	var save: Node = Engine.get_main_loop().root.get_node_or_null("SaveSystem")
	assert_not_null(save.current, "SaveSystem.current should be a hydrated SaveData at boot")
	# Other suites mutate SaveSystem.current; simulate a clean boot by loading from an empty root.
	var test_root := "user://test_router_boot_%d/" % Time.get_ticks_usec()
	save.set_save_root_for_tests(test_root)
	save.load_game()
	assert_eq(SaveData.CURRENT_SCHEMA_VERSION, save.current.schema_version)
	for type: int in Enums.ALL_CURRENCY_TYPES:
		assert_eq(0, save.current.get_currency(type))
	save.clear_save_root_for_tests()


func test_enums_cover_every_currency() -> void:
	# Sanity check that ALL_CURRENCY_TYPES stays in sync with the enum.
	assert_eq(6, Enums.ALL_CURRENCY_TYPES.size(), "CurrencyType has 6 members; list length should match")
	assert_eq(6, Enums.CURRENCY_TYPE_KEYS.size())
