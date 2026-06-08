## WaveTable — per-wave enemy count / hp / damage scaling.
extends TestCase


func test_enemy_count_grows_linearly() -> void:
	# base 6, step 3 -> 6, 9, 12, 15, 18
	assert_eq(6, WaveTable.enemy_count(1, 6, 3))
	assert_eq(9, WaveTable.enemy_count(2, 6, 3))
	assert_eq(18, WaveTable.enemy_count(5, 6, 3))


func test_enemy_hp_grows_geometrically_and_is_monotonic() -> void:
	var prev: int = 0
	for wave: int in range(1, 6):
		var hp: int = WaveTable.enemy_hp(wave, 20, 1.35)
		assert_true(hp > prev, "hp should strictly increase at wave %d" % wave)
		prev = hp


func test_enemy_hp_wave_one_equals_base() -> void:
	assert_eq(20, WaveTable.enemy_hp(1, 20, 1.35))


func test_enemy_damage_is_flat_in_m1() -> void:
	assert_eq(3, WaveTable.enemy_damage(1, 3))
	assert_eq(3, WaveTable.enemy_damage(5, 3))
