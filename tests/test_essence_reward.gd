## EssenceReward — the pure run→essence formula. Base/partial/death/zero/find_mult.
extends TestCase


func _cfg() -> BalanceConfig:
	var cfg := BalanceConfig.new()
	cfg.m3_essence_base = 5
	cfg.m3_essence_per_floor = 10
	cfg.m3_essence_per_wave = 1
	cfg.m3_essence_per_boss = 15
	return cfg


func test_base_only_when_no_progress() -> void:
	# raw = 5 + 0 + 0 + 0 = 5 ; find_mult 1.0 -> 5
	assert_eq(5, EssenceReward.essence_for_run(0, 0, 0, 1.0, _cfg()))


func test_full_floor_clear() -> void:
	# 1 fully-cleared floor of 10 waves: the boss wave is NOT counted in waves_cleared
	# (spec §4 / correction #6 — a cleared floor credits waves += m2_waves_per_floor-1 = 9,
	# floors += 1, bosses += 1). raw = 5 + 10*1 + 1*9 + 15*1 = 39
	assert_eq(39, EssenceReward.essence_for_run(1, 9, 1, 1.0, _cfg()))


func test_partial_progress_on_death_pays() -> void:
	# Died on floor 1 after clearing 6 waves, no boss, no floor:
	# raw = 5 + 0 + 6 + 0 = 11 (> 0 -> dying still upgrades you)
	var essence := EssenceReward.essence_for_run(0, 6, 0, 1.0, _cfg())
	assert_eq(11, essence)
	assert_true(essence > 0, "death must still grant essence")


func test_multi_floor_progress() -> void:
	# 2 fully-cleared 10-wave floors: 2 * (10-1) = 18 non-boss waves + 2 bosses:
	# raw = 5 + 10*2 + 1*18 + 15*2 = 5 + 20 + 18 + 30 = 73
	assert_eq(73, EssenceReward.essence_for_run(2, 18, 2, 1.0, _cfg()))


func test_find_mult_scales_and_floors() -> void:
	# raw = 39 (1 full 10-wave floor: 9 non-boss waves), find_mult 1.5 -> 58.5 -> 58
	assert_eq(58, EssenceReward.essence_for_run(1, 9, 1, 1.5, _cfg()))
	# raw = 11, find_mult 1.05 -> 11.55 -> floor -> 11
	assert_eq(11, EssenceReward.essence_for_run(0, 6, 0, 1.05, _cfg()))


func test_find_mult_below_one_reduces() -> void:
	# raw = 39 (1 full 10-wave floor: 9 non-boss waves), find_mult 0.5 -> 19.5 -> 19
	assert_eq(19, EssenceReward.essence_for_run(1, 9, 1, 0.5, _cfg()))


func test_negative_find_mult_clamped_to_zero() -> void:
	# maxf(0.0, -2.0) -> 0.0 -> 0 essence (never negative)
	assert_eq(0, EssenceReward.essence_for_run(5, 50, 5, -2.0, _cfg()))


func test_zero_everything_with_zero_base() -> void:
	var cfg := _cfg()
	cfg.m3_essence_base = 0
	assert_eq(0, EssenceReward.essence_for_run(0, 0, 0, 1.0, cfg))


func test_respects_config_knobs() -> void:
	var cfg := _cfg()
	cfg.m3_essence_base = 2
	cfg.m3_essence_per_floor = 100
	cfg.m3_essence_per_wave = 3
	cfg.m3_essence_per_boss = 50
	# raw = 2 + 100*1 + 3*4 + 50*1 = 2 + 100 + 12 + 50 = 164
	assert_eq(164, EssenceReward.essence_for_run(1, 4, 1, 1.0, cfg))
