## EnemyRegistry — loads the authored archetype .tres by stable id. Each id must
## resolve to an EnemyData whose `id` matches and whose first-pass base_hp is as
## authored (§6 / §9 of the M2 spec).
extends TestCase


func test_all_four_ids_are_known() -> void:
	assert_true(EnemyRegistry.has("swarmer"))
	assert_true(EnemyRegistry.has("runner"))
	assert_true(EnemyRegistry.has("brute"))
	assert_true(EnemyRegistry.has("boss"))


func test_unknown_id_is_not_known() -> void:
	assert_false(EnemyRegistry.has("dragon"))


func test_swarmer_loads_with_expected_stats() -> void:
	var d: EnemyData = EnemyRegistry.get_data("swarmer")
	assert_not_null(d)
	assert_eq("swarmer", d.id)
	assert_eq(10, d.base_hp)
	assert_eq(4, d.base_damage)
	assert_eq(1, d.gold_reward)


func test_runner_loads_with_expected_stats() -> void:
	var d: EnemyData = EnemyRegistry.get_data("runner")
	assert_not_null(d)
	assert_eq("runner", d.id)
	assert_eq(6, d.base_hp)
	assert_eq(5, d.base_damage)
	assert_eq(1, d.gold_reward)


func test_brute_loads_with_expected_stats() -> void:
	var d: EnemyData = EnemyRegistry.get_data("brute")
	assert_not_null(d)
	assert_eq("brute", d.id)
	assert_eq(40, d.base_hp)
	assert_eq(12, d.base_damage)
	assert_eq(3, d.gold_reward)


func test_boss_loads_with_expected_identity() -> void:
	var d: EnemyData = EnemyRegistry.get_data("boss")
	assert_not_null(d)
	assert_eq("boss", d.id)
	assert_eq("Floorlord", d.display_name)
	assert_eq(800, d.base_hp)
	assert_eq(25, d.gold_reward)
