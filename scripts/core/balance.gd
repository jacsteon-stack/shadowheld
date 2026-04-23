## Autoload — exposes the loaded BalanceConfig resource as `Balance.config`.
##
## Kept as a thin wrapper around a Resource so callers can do `Balance.config.gold_cap`
## everywhere without repeatedly calling `load()`. Future Firebase Remote Config
## integration applies overrides to `config` in-place at boot, before subsystems
## read from it.
extends Node

const BALANCE_CONFIG_PATH: String = "res://assets/config/balance_config.tres"

var config: BalanceConfig


func _ready() -> void:
	config = load(BALANCE_CONFIG_PATH) as BalanceConfig
	if config == null:
		push_warning(
			"Balance: could not load %s, falling back to in-memory defaults. "
			% BALANCE_CONFIG_PATH +
			"Create the resource in the editor: right-click assets/config → New Resource → BalanceConfig."
		)
		config = BalanceConfig.new()
	config._validate()


## Test seam — lets unit tests substitute a stub config without touching disk.
func set_config_for_tests(test_config: BalanceConfig) -> void:
	assert(test_config != null, "Balance.set_config_for_tests requires a non-null config")
	config = test_config
	config._validate()
