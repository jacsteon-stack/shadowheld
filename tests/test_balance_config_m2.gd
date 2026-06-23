## BalanceConfig — M2 roguelite fields exist with sane defaults and clamp.
extends TestCase


func test_m2_defaults_present() -> void:
	var cfg := BalanceConfig.new()
	assert_eq(10, cfg.m2_waves_per_floor)
	assert_eq(1.15, cfg.m2_floor_hp_growth)
	assert_eq(1.12, cfg.m2_floor_damage_growth)  # M3 balance pass: 1.10 -> 1.12
	assert_eq(0, cfg.m2_floor_count_add)
	assert_eq(1, cfg.m2_mods_per_floor_min)
	assert_eq(2, cfg.m2_mods_per_floor_max)
	assert_eq(1.25, cfg.m2_mod_frenzy_speed_mult)
	assert_eq(1.30, cfg.m2_mod_toughened_hp_mult)
	assert_eq(1, cfg.m2_mod_horde_count_add)
	assert_eq(1.30, cfg.m2_mod_savage_contact_mult)
	assert_eq(1.50, cfg.m2_mod_bounty_gold_mult)
	assert_eq(400, cfg.m2_boss_base_hp)          # M3 balance pass: 800 -> 400
	assert_eq(14, cfg.m2_boss_contact_damage)    # M3 balance pass: 15 -> 14
	assert_eq(0.6, cfg.m2_boss_move_speed_units)
	assert_eq(40.0, cfg.m2_boss_radius)
	assert_eq(6.0, cfg.m2_boss_summon_interval)
	assert_eq(1.0, cfg.m2_boss_summon_telegraph)
	assert_eq(3, cfg.m2_boss_summon_count)       # M3 balance pass: 4 -> 3
	assert_eq("runner", cfg.m2_boss_summon_archetype)
	assert_eq(3, cfg.m2_card_draw_count)
	assert_eq(0.20, cfg.m2_card_damage_mult_step)
	assert_eq(0.15, cfg.m2_card_fire_rate_step)
	assert_eq(25, cfg.m2_card_max_hp_step)
	assert_eq(0.30, cfg.m2_card_nova_damage_step)
	assert_eq(0.85, cfg.m2_card_nova_cd_mult)
	assert_eq(2, cfg.m2_card_siphon_heal)
	assert_eq(3, cfg.m2_card_split_cap)
	assert_eq(3, cfg.m2_card_pierce_cap)
	assert_eq(12.0, cfg.m2_multishot_spread_deg)
	assert_eq(0.5, cfg.m2_death_bank_fraction)


func test_m2_validate_clamps_growths_to_one() -> void:
	var cfg := BalanceConfig.new()
	cfg.m2_floor_hp_growth = 0.5
	cfg.m2_floor_damage_growth = 0.0
	cfg.m2_mod_frenzy_speed_mult = 0.1
	cfg.m2_mod_toughened_hp_mult = 0.9
	cfg.m2_mod_savage_contact_mult = -1.0
	cfg.m2_mod_bounty_gold_mult = 0.2
	cfg.m2_validate()
	assert_true(cfg.m2_floor_hp_growth >= 1.0)
	assert_true(cfg.m2_floor_damage_growth >= 1.0)
	assert_true(cfg.m2_mod_frenzy_speed_mult >= 1.0)
	assert_true(cfg.m2_mod_toughened_hp_mult >= 1.0)
	assert_true(cfg.m2_mod_savage_contact_mult >= 1.0)
	assert_true(cfg.m2_mod_bounty_gold_mult >= 1.0)


func test_m2_validate_clamps_nova_cd_mult_into_unit_interval() -> void:
	var cfg := BalanceConfig.new()
	cfg.m2_card_nova_cd_mult = 0.0
	cfg.m2_validate()
	assert_true(cfg.m2_card_nova_cd_mult > 0.0 and cfg.m2_card_nova_cd_mult <= 1.0)
	cfg.m2_card_nova_cd_mult = 5.0
	cfg.m2_validate()
	assert_true(cfg.m2_card_nova_cd_mult <= 1.0)


func test_m2_validate_clamps_bank_fraction() -> void:
	var cfg := BalanceConfig.new()
	cfg.m2_death_bank_fraction = 2.0
	cfg.m2_validate()
	assert_eq(1.0, cfg.m2_death_bank_fraction)
	cfg.m2_death_bank_fraction = -1.0
	cfg.m2_validate()
	assert_eq(0.0, cfg.m2_death_bank_fraction)


func test_m2_validate_clamps_counts_and_mods_range() -> void:
	var cfg := BalanceConfig.new()
	cfg.m2_waves_per_floor = 1
	cfg.m2_mods_per_floor_min = -3
	cfg.m2_mods_per_floor_max = -10
	cfg.m2_card_draw_count = 0
	cfg.m2_card_split_cap = 0
	cfg.m2_card_pierce_cap = -2
	cfg.m2_boss_base_hp = 0
	cfg.m2_boss_summon_count = -5
	cfg.m2_validate()
	assert_true(cfg.m2_waves_per_floor >= 2)
	assert_true(cfg.m2_mods_per_floor_min >= 0)
	assert_true(cfg.m2_mods_per_floor_max >= cfg.m2_mods_per_floor_min)
	assert_true(cfg.m2_card_draw_count >= 1)
	assert_true(cfg.m2_card_split_cap >= 1)
	assert_true(cfg.m2_card_pierce_cap >= 0)
	assert_true(cfg.m2_boss_base_hp >= 1)
	assert_true(cfg.m2_boss_summon_count >= 0)
