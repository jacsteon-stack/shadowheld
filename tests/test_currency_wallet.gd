## CurrencyWallet — clamps to cap, refuses bad spends, no auto-credit on kills.
extends TestCase


var _wallet: Node
var _save: Node
var _bus: Node
var _balance: Node
var _test_root: String

# For capturing currency_changed events
var _changes: Array = []


func before_each() -> void:
	_wallet = Engine.get_main_loop().root.get_node("CurrencyWallet")
	_save = Engine.get_main_loop().root.get_node("SaveSystem")
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_balance = Engine.get_main_loop().root.get_node("Balance")

	_test_root = "user://test_wallet_%d/" % Time.get_ticks_usec()
	_save.set_save_root_for_tests(_test_root)
	_save.load_game()

	# Swap in a predictable config for the tests.
	var cfg := BalanceConfig.new()
	cfg.stub_gold_per_kill = 10
	cfg.gold_cap = 1_000_000
	cfg.scrap_cap = 1_000_000
	cfg.essence_cap = 1_000_000
	cfg.essence_shards_cap = 1_000_000
	cfg.ascension_shards_cap = 1_000_000
	cfg.gems_cap = 1_000_000
	_balance.set_config_for_tests(cfg)

	_changes = []
	_bus.currency_changed.connect(_record_change)


func after_each() -> void:
	if _bus.currency_changed.is_connected(_record_change):
		_bus.currency_changed.disconnect(_record_change)
	_save.clear_save_root_for_tests()


func test_starts_at_zero_for_all_currencies() -> void:
	for type: int in Enums.ALL_CURRENCY_TYPES:
		assert_eq(0, _wallet.get_balance(type), "%s should start at 0" % Enums.CURRENCY_TYPE_KEYS[type])


func test_enemy_killed_no_longer_auto_credits_gold() -> void:
	# M2: the wallet ignores enemy_killed entirely; gold accrues to the run pool.
	var enemy := EnemyData.new()
	enemy.id = "test_enemy"
	enemy.gold_reward = 42

	_bus.enemy_killed.emit(enemy, 1)

	assert_eq(0, _wallet.get_balance(Enums.CurrencyType.GOLD))
	assert_true(_changes.is_empty(), "enemy_killed must not raise currency_changed in M2")


func test_add_credits_gold_directly() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 42)
	assert_eq(42, _wallet.get_balance(Enums.CurrencyType.GOLD))


func test_currency_changed_event_fires_on_add_with_old_and_new_values() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 25)
	_wallet.add(Enums.CurrencyType.GOLD, 75)

	assert_eq(2, _changes.size())
	assert_eq([Enums.CurrencyType.GOLD, 0, 25], _changes[0])
	assert_eq([Enums.CurrencyType.GOLD, 25, 100], _changes[1])


func test_add_zero_is_noop_no_event() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 0)
	assert_eq(0, _wallet.get_balance(Enums.CurrencyType.GOLD))
	assert_true(_changes.is_empty())


func test_add_negative_is_ignored_and_logs_error() -> void:
	# push_error surfaces in the log; we just verify no state change.
	_wallet.add(Enums.CurrencyType.GOLD, -1)
	assert_eq(0, _wallet.get_balance(Enums.CurrencyType.GOLD))


func test_try_spend_rejects_insufficient_balance() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 10)
	var ok: bool = _wallet.try_spend(Enums.CurrencyType.GOLD, 50)

	assert_false(ok)
	assert_eq(10, _wallet.get_balance(Enums.CurrencyType.GOLD))


func test_try_spend_rejects_negative_and_zero() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 100)
	assert_false(_wallet.try_spend(Enums.CurrencyType.GOLD, -5))
	assert_false(_wallet.try_spend(Enums.CurrencyType.GOLD, 0))
	assert_eq(100, _wallet.get_balance(Enums.CurrencyType.GOLD))


func test_try_spend_debits_on_success_and_raises_event() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 100)
	_changes = []

	var ok: bool = _wallet.try_spend(Enums.CurrencyType.GOLD, 30)

	assert_true(ok)
	assert_eq(70, _wallet.get_balance(Enums.CurrencyType.GOLD))
	assert_eq(1, _changes.size())
	assert_eq([Enums.CurrencyType.GOLD, 100, 70], _changes[0])


func test_add_clamps_to_configured_cap() -> void:
	var cap: int = _balance.config.gold_cap
	_wallet.add(Enums.CurrencyType.GOLD, cap - 5)
	_wallet.add(Enums.CurrencyType.GOLD, 1_000)

	assert_eq(cap, _wallet.get_balance(Enums.CurrencyType.GOLD))


func _record_change(type: int, old_value: int, new_value: int) -> void:
	_changes.append([type, old_value, new_value])
