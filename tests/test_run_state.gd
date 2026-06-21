## RunState — per-run mutable state: floor, run gold pool, seed, stat block.
extends TestCase


func test_defaults() -> void:
	var rs := RunState.new()
	assert_eq(1, rs.floor)
	assert_eq(0, rs.run_gold)
	assert_eq(0, rs.seed)


func test_seed_value_is_stored() -> void:
	var rs := RunState.new(12345)
	assert_eq(12345, rs.seed)


func test_stat_block_is_initialised() -> void:
	var rs := RunState.new()
	assert_not_null(rs.stat_block)
	assert_true(rs.stat_block is HeroStatBlock)


func test_add_gold_accumulates() -> void:
	var rs := RunState.new()
	rs.add_gold(10)
	rs.add_gold(5)
	assert_eq(15, rs.run_gold)


func test_add_gold_ignores_negatives() -> void:
	var rs := RunState.new()
	rs.add_gold(20)
	rs.add_gold(-50)
	assert_eq(20, rs.run_gold)


func test_add_gold_zero_is_noop() -> void:
	var rs := RunState.new()
	rs.add_gold(0)
	assert_eq(0, rs.run_gold)


func test_floors_cleared_defaults_zero() -> void:
	var rs := RunState.new()
	assert_eq(0, rs.floors_cleared)


func test_waves_cleared_defaults_zero() -> void:
	var rs := RunState.new()
	assert_eq(0, rs.waves_cleared)


func test_bosses_killed_defaults_zero() -> void:
	var rs := RunState.new()
	assert_eq(0, rs.bosses_killed)


func test_tallies_default_zero_with_seed() -> void:
	var rs := RunState.new(99)
	assert_eq(0, rs.floors_cleared)
	assert_eq(0, rs.waves_cleared)
	assert_eq(0, rs.bosses_killed)
