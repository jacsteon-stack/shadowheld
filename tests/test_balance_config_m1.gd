## BalanceConfig — M1 combat fields exist with sane defaults and clamp.
extends TestCase


func test_m1_defaults_present() -> void:
	var cfg := BalanceConfig.new()
	assert_eq(100, cfg.m1_hero_max_hp)
	assert_eq(12, cfg.m1_hero_damage)
	assert_eq(1.20, cfg.m1_enemy_hp_growth)  # M3 balance pass: 1.35 -> 1.20 (per-wave HP)
	assert_eq(5, cfg.m1_wave_count)
	assert_eq(6, cfg.m1_base_enemy_count)
	assert_eq(3, cfg.m1_enemy_count_step)


func test_validate_clamps_nonpositive_intervals() -> void:
	var cfg := BalanceConfig.new()
	cfg.m1_hero_fire_interval = 0.0
	cfg.m1_spawn_interval = -1.0
	cfg.m1_validate()
	assert_true(cfg.m1_hero_fire_interval > 0.0)
	assert_true(cfg.m1_spawn_interval > 0.0)


func test_validate_clamps_nova_damage_and_spawn_radius() -> void:
	var cfg := BalanceConfig.new()
	cfg.m1_nova_damage = -10
	cfg.m1_spawn_radius_factor = 5.0
	cfg.m1_validate()
	assert_eq(0, cfg.m1_nova_damage)
	assert_true(cfg.m1_spawn_radius_factor <= 1.0 and cfg.m1_spawn_radius_factor >= 0.1)
