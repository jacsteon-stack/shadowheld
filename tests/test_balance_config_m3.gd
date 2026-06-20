## BalanceConfig — M3 meta-loop fields exist with the frozen defaults and clamp.
extends TestCase


func test_m3_defaults_present() -> void:
	var cfg := BalanceConfig.new()
	assert_eq(5, cfg.m3_essence_base)
	assert_eq(10, cfg.m3_essence_per_floor)
	assert_eq(1, cfg.m3_essence_per_wave)
	assert_eq(15, cfg.m3_essence_per_boss)
	assert_eq(10, cfg.m3_meta_hp_step)
	assert_eq(0.05, cfg.m3_meta_damage_step)
	assert_eq(0.03, cfg.m3_meta_fire_rate_step)
	assert_eq(0.06, cfg.m3_meta_nova_damage_step)
	assert_eq(0.05, cfg.m3_meta_essence_find_step)
	assert_eq(10, cfg.m3_meta_max_level)
	assert_eq(20, cfg.m3_meta_cost_base)
	assert_eq(1.6, cfg.m3_meta_cost_growth)


func test_m3_validate_clamps_negative_ints_to_zero() -> void:
	var cfg := BalanceConfig.new()
	cfg.m3_essence_base = -5
	cfg.m3_essence_per_floor = -1
	cfg.m3_essence_per_wave = -3
	cfg.m3_essence_per_boss = -7
	cfg.m3_meta_hp_step = -10
	cfg.m3_meta_cost_base = -20
	cfg.m3_validate()
	assert_true(cfg.m3_essence_base >= 0)
	assert_true(cfg.m3_essence_per_floor >= 0)
	assert_true(cfg.m3_essence_per_wave >= 0)
	assert_true(cfg.m3_essence_per_boss >= 0)
	assert_true(cfg.m3_meta_hp_step >= 0)
	assert_true(cfg.m3_meta_cost_base >= 0)


func test_m3_validate_clamps_steps_non_negative() -> void:
	var cfg := BalanceConfig.new()
	cfg.m3_meta_damage_step = -0.5
	cfg.m3_meta_fire_rate_step = -1.0
	cfg.m3_meta_nova_damage_step = -0.2
	cfg.m3_meta_essence_find_step = -0.3
	cfg.m3_validate()
	assert_true(cfg.m3_meta_damage_step >= 0.0)
	assert_true(cfg.m3_meta_fire_rate_step >= 0.0)
	assert_true(cfg.m3_meta_nova_damage_step >= 0.0)
	assert_true(cfg.m3_meta_essence_find_step >= 0.0)


func test_m3_validate_clamps_max_level_to_at_least_one() -> void:
	var cfg := BalanceConfig.new()
	cfg.m3_meta_max_level = 0
	cfg.m3_validate()
	assert_true(cfg.m3_meta_max_level >= 1)
	cfg.m3_meta_max_level = -4
	cfg.m3_validate()
	assert_true(cfg.m3_meta_max_level >= 1)


func test_m3_validate_clamps_cost_growth_to_at_least_one() -> void:
	var cfg := BalanceConfig.new()
	cfg.m3_meta_cost_growth = 0.5
	cfg.m3_validate()
	assert_true(cfg.m3_meta_cost_growth >= 1.0)
	cfg.m3_meta_cost_growth = 0.0
	cfg.m3_validate()
	assert_true(cfg.m3_meta_cost_growth >= 1.0)


func test_m3_validate_leaves_valid_defaults_untouched() -> void:
	var cfg := BalanceConfig.new()
	cfg.m3_validate()
	assert_eq(5, cfg.m3_essence_base)
	assert_eq(10, cfg.m3_essence_per_floor)
	assert_eq(15, cfg.m3_essence_per_boss)
	assert_eq(10, cfg.m3_meta_max_level)
	assert_eq(1.6, cfg.m3_meta_cost_growth)
	assert_eq(0.05, cfg.m3_meta_damage_step)
