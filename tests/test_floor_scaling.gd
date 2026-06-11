## FloorScaling — per-floor enemy HP / damage / count scaling layered on top of
## the M1 per-wave growth. Floor 1 must reproduce the M1 wave numbers exactly.
extends TestCase


# M1 baselines reused throughout so floor-1 parity is checkable against WaveTable.
const BASE_HP: int = 20
const BASE_DAMAGE: int = 3
const WAVE_GROWTH: float = 1.35
const FLOOR_HP_GROWTH: float = 1.15
const FLOOR_DAMAGE_GROWTH: float = 1.10
const BASE_COUNT: int = 6
const COUNT_STEP: int = 3


func test_floor_one_hp_equals_m1_wave_value() -> void:
	# floor_n = 1 -> floor multiplier is pow(growth, 0) == 1.0, so identical to WaveTable.
	for wave: int in range(1, 6):
		var floor_hp: int = FloorScaling.enemy_hp(BASE_HP, wave, 1, WAVE_GROWTH, FLOOR_HP_GROWTH)
		var m1_hp: int = WaveTable.enemy_hp(wave, BASE_HP, WAVE_GROWTH)
		assert_eq(m1_hp, floor_hp, "floor-1 hp must match M1 at wave %d" % wave)


func test_floor_one_damage_equals_base() -> void:
	# floor_n = 1 -> damage multiplier is 1.0; M1 contact damage is flat == base.
	assert_eq(BASE_DAMAGE, FloorScaling.enemy_damage(BASE_DAMAGE, 1, FLOOR_DAMAGE_GROWTH))


func test_floor_one_count_equals_m1_wave_value() -> void:
	# floor_count_add and modifier_count_add both 0 -> identical to WaveTable.enemy_count.
	for wave: int in range(1, 6):
		var floor_count: int = FloorScaling.enemy_count(BASE_COUNT, COUNT_STEP, wave, 1, 0, 0)
		var m1_count: int = WaveTable.enemy_count(wave, BASE_COUNT, COUNT_STEP)
		assert_eq(m1_count, floor_count, "floor-1 count must match M1 at wave %d" % wave)


func test_hp_is_monotonic_across_floors_at_fixed_wave() -> void:
	var prev: int = 0
	for floor_n: int in range(1, 6):
		var hp: int = FloorScaling.enemy_hp(BASE_HP, 1, floor_n, WAVE_GROWTH, FLOOR_HP_GROWTH)
		assert_true(hp > prev, "hp should strictly rise at floor %d" % floor_n)
		prev = hp


func test_hp_is_monotonic_across_waves_at_fixed_floor() -> void:
	var prev: int = 0
	for wave: int in range(1, 6):
		var hp: int = FloorScaling.enemy_hp(BASE_HP, wave, 3, WAVE_GROWTH, FLOOR_HP_GROWTH)
		assert_true(hp > prev, "hp should strictly rise at wave %d (floor 3)" % wave)
		prev = hp


func test_damage_is_monotonic_across_floors() -> void:
	var prev: int = 0
	for floor_n: int in range(1, 6):
		var dmg: int = FloorScaling.enemy_damage(BASE_DAMAGE, floor_n, FLOOR_DAMAGE_GROWTH)
		assert_true(dmg >= prev, "damage should not fall at floor %d" % floor_n)
		prev = dmg


func test_count_formula_adds_floor_and_modifier_terms() -> void:
	# wave 2, floor 3: base 6 + (2-1)*3 + (3-1)*2 + 4 = 6 + 3 + 4 + 4 = 17
	assert_eq(17, FloorScaling.enemy_count(6, 3, 2, 3, 2, 4))


func test_count_never_negative() -> void:
	# Pathological negative modifier addend must clamp at 0.
	assert_eq(0, FloorScaling.enemy_count(1, 0, 1, 1, 0, -50))
