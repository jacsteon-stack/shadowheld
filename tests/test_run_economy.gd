## RunEconomy — pure run-pool banking math (Retreat 100% / Death 50%).
extends TestCase


func test_full_fraction_banks_everything() -> void:
	assert_eq(120, RunEconomy.bank_amount(120, 1.0))


func test_half_fraction_floors() -> void:
	# 121 * 0.5 = 60.5 -> floor 60
	assert_eq(60, RunEconomy.bank_amount(121, 0.5))


func test_half_of_even_pool() -> void:
	assert_eq(50, RunEconomy.bank_amount(100, 0.5))


func test_zero_pool_banks_zero() -> void:
	assert_eq(0, RunEconomy.bank_amount(0, 1.0))
	assert_eq(0, RunEconomy.bank_amount(0, 0.5))


func test_negative_pool_guarded_to_zero() -> void:
	assert_eq(0, RunEconomy.bank_amount(-500, 1.0))


func test_fraction_above_one_clamps_to_one() -> void:
	assert_eq(100, RunEconomy.bank_amount(100, 2.0))


func test_negative_fraction_clamps_to_zero() -> void:
	assert_eq(0, RunEconomy.bank_amount(100, -1.0))
