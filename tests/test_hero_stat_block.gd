## HeroStatBlock — accumulates card stacks and computes effective hero stats off
## the M1 base knobs. Pure RefCounted; no scene tree.
extends TestCase


func _cfg() -> BalanceConfig:
	# Predictable base: M1 defaults are the design baseline.
	var cfg := BalanceConfig.new()
	cfg.m1_hero_max_hp = 100
	cfg.m1_hero_damage = 12
	cfg.m1_hero_fire_interval = 0.6
	cfg.m1_nova_damage = 40
	cfg.m1_nova_cooldown = 6.0
	return cfg


func test_neutral_block_equals_base_stats() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	var eff: Dictionary = sb.effective(cfg)
	assert_eq(100, eff["max_hp"])
	assert_eq(12, eff["damage"])
	assert_eq(0.6, eff["fire_interval"])
	assert_eq(40, eff["nova_damage"])
	assert_eq(6.0, eff["nova_cooldown"])
	assert_eq(0, eff["lifesteal_per_kill"])
	assert_eq(1, eff["projectile_count"])
	assert_eq(0, eff["pierce_count"])


func test_damage_mult_raises_damage() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.damage_mult = 1.2
	# round(12 * 1.2) = round(14.4) = 14
	assert_eq(14, sb.effective(cfg)["damage"])


func test_fire_rate_mult_lowers_interval() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.fire_rate_mult = 1.5
	# 0.6 / 1.5 = 0.4
	assert_eq(0.4, sb.effective(cfg)["fire_interval"])


func test_max_hp_add_raises_max() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.max_hp_add = 25
	assert_eq(125, sb.effective(cfg)["max_hp"])


func test_nova_damage_mult_raises_nova_damage() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.nova_damage_mult = 1.3
	# round(40 * 1.3) = 52
	assert_eq(52, sb.effective(cfg)["nova_damage"])


func test_nova_cooldown_mult_lowers_cooldown() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.nova_cooldown_mult = 0.85
	# 6.0 * 0.85 = 5.1
	assert_true(absf(sb.effective(cfg)["nova_cooldown"] - 5.1) < 0.0001)


func test_lifesteal_projectile_and_pierce_pass_through() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.lifesteal_per_kill = 4
	sb.projectile_count = 3
	sb.pierce_count = 2
	var eff: Dictionary = sb.effective(cfg)
	assert_eq(4, eff["lifesteal_per_kill"])
	assert_eq(3, eff["projectile_count"])
	assert_eq(2, eff["pierce_count"])


func test_honed_edge_stacks_three_times() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	# Three honed_edge picks: +0.20 each -> 1.60.
	sb.damage_mult += 0.20
	sb.damage_mult += 0.20
	sb.damage_mult += 0.20
	# round(12 * 1.6) = round(19.2) = 19
	assert_eq(19, sb.effective(cfg)["damage"])


func test_fire_interval_clamps_at_floor() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.fire_rate_mult = 100.0   # 0.6 / 100 = 0.006, below the 0.05 floor
	assert_eq(0.05, sb.effective(cfg)["fire_interval"])


func test_nova_cooldown_clamps_at_floor() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.nova_cooldown_mult = 0.01   # 6.0 * 0.01 = 0.06, below the 0.5 floor
	assert_eq(0.5, sb.effective(cfg)["nova_cooldown"])
