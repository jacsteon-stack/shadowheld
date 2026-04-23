## Autoload — tracks currency balances and reacts to gameplay events.
##
## Balances live on `SaveSystem.current`; this wallet is the thin view/policy
## layer over that store. Hydration (ensuring every currency key is present)
## is delegated to SaveData.hydrate().
##
## Addition policy: Add silently clamps to the configured cap in BalanceConfig.
## A dropped kill reward is worse UX than a silently capped one.
## Negative or zero `add()` is rejected (negative pushes an error).
##
## Spend policy: `try_spend()` rejects negative / zero / insufficient-balance
## requests and returns false without mutating state.
extends Node


func _ready() -> void:
	# Connect to the EventBus. Disconnection is automatic when this autoload is freed,
	# i.e. at app shutdown — no manual teardown needed.
	EventBus.enemy_killed.connect(_on_enemy_killed)


func get_balance(type: int) -> int:
	return SaveSystem.current.get_currency(type)


## Credit `amount` to `type`. Clamped to the configured cap.
## Negative amounts push an error and are ignored.
func add(type: int, amount: int) -> void:
	if amount < 0:
		push_error("CurrencyWallet.add: negative amount %d — use try_spend()" % amount)
		return
	if amount == 0:
		return

	var old_value: int = get_balance(type)
	var cap: int = _cap_for(type)
	var new_value: int = old_value + amount
	if new_value > cap:
		new_value = cap
	if new_value == old_value:
		return

	SaveSystem.current.set_currency(type, new_value)
	EventBus.currency_changed.emit(type, old_value, new_value)


## Attempt to spend `amount` of `type`. Returns false without mutating state
## if the balance is insufficient, the amount is negative, or the amount is zero.
func try_spend(type: int, amount: int) -> bool:
	if amount <= 0:
		return false

	var old_value: int = get_balance(type)
	if old_value < amount:
		return false

	var new_value: int = old_value - amount
	SaveSystem.current.set_currency(type, new_value)
	EventBus.currency_changed.emit(type, old_value, new_value)
	return true


func _on_enemy_killed(enemy: EnemyData, _wave_number: int) -> void:
	if enemy == null:
		return

	var reward: int = enemy.gold_reward if enemy.gold_reward > 0 else Balance.config.stub_gold_per_kill
	if reward > 0:
		add(Enums.CurrencyType.GOLD, reward)


func _cap_for(type: int) -> int:
	var cfg: BalanceConfig = Balance.config
	match type:
		Enums.CurrencyType.GOLD: return cfg.gold_cap
		Enums.CurrencyType.SCRAP: return cfg.scrap_cap
		Enums.CurrencyType.ESSENCE: return cfg.essence_cap
		Enums.CurrencyType.ESSENCE_SHARDS: return cfg.essence_shards_cap
		Enums.CurrencyType.ASCENSION_SHARDS: return cfg.ascension_shards_cap
		Enums.CurrencyType.GEMS: return cfg.gems_cap
		_:
			push_warning("CurrencyWallet._cap_for: unknown CurrencyType %d" % type)
			return 0x7FFFFFFFFFFFFFFF  # effectively no cap
