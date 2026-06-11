## FloorGenerator — pure, seeded floor plan generation. A (seed, floor) pair must
## reproduce an identical FloorPlan. The plan shape is FROZEN: floor int, a
## distinct modifier id list, boss_id "boss", and a waves Array of length
## m2_waves_per_floor whose last entry is the {boss:true} sentinel.
extends TestCase


func _cfg() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.m1_validate()
	c.m2_validate()
	return c


func _non_boss_archetypes(plan: Dictionary) -> PackedStringArray:
	# Collect every archetype_id appearing in the non-boss waves.
	var ids: PackedStringArray = []
	var waves: Array = plan["waves"]
	for i: int in range(waves.size() - 1):
		var comp: Array = waves[i]
		for entry: Dictionary in comp:
			var aid: String = entry["archetype_id"]
			if not ids.has(aid):
				ids.append(aid)
	return ids


func _wave_total(comp: Array) -> int:
	var total: int = 0
	for entry: Dictionary in comp:
		total += int(entry["count"])
	return total


func test_same_seed_and_floor_reproduce_identical_plan() -> void:
	var cfg := _cfg()
	var a: Dictionary = FloorGenerator.generate(2, FloorGenerator.make_rng(12345, 2), cfg)
	var b: Dictionary = FloorGenerator.generate(2, FloorGenerator.make_rng(12345, 2), cfg)
	assert_eq(a["floor"], b["floor"])
	assert_eq(a["boss_id"], b["boss_id"])
	assert_eq(str(a["modifiers"]), str(b["modifiers"]), "modifiers must be reproducible")
	assert_eq(str(a["waves"]), str(b["waves"]), "waves must be reproducible")


func test_different_seed_can_differ() -> void:
	var cfg := _cfg()
	var a: Dictionary = FloorGenerator.generate(1, FloorGenerator.make_rng(1, 1), cfg)
	var b: Dictionary = FloorGenerator.generate(1, FloorGenerator.make_rng(999, 1), cfg)
	# Not a hard guarantee for every pair, but these two seeds must produce a
	# different composition or modifier roll; assert at least one field differs.
	var differs: bool = str(a["waves"]) != str(b["waves"]) or str(a["modifiers"]) != str(b["modifiers"])
	assert_true(differs, "distinct seeds should yield a distinct plan")


func test_make_rng_is_seed_plus_floor() -> void:
	var r1: RandomNumberGenerator = FloorGenerator.make_rng(100, 5)
	var r2: RandomNumberGenerator = FloorGenerator.make_rng(105, 0)
	# seed 100 + floor 5 == seed 105 + floor 0 -> identical streams.
	assert_eq(r1.randi(), r2.randi())


func test_plan_floor_field_matches_argument() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(4, FloorGenerator.make_rng(7, 4), cfg)
	assert_eq(4, plan["floor"])
	assert_eq("boss", plan["boss_id"])


func test_waves_length_equals_waves_per_floor() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(1, FloorGenerator.make_rng(42, 1), cfg)
	assert_eq(cfg.m2_waves_per_floor, (plan["waves"] as Array).size())


func test_last_wave_is_boss_sentinel() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(1, FloorGenerator.make_rng(42, 1), cfg)
	var waves: Array = plan["waves"]
	var last: Dictionary = waves[waves.size() - 1]
	assert_eq(true, last["boss"])


func test_modifier_count_within_configured_range() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(3, FloorGenerator.make_rng(77, 3), cfg)
	var mods: PackedStringArray = plan["modifiers"]
	assert_true(mods.size() >= cfg.m2_mods_per_floor_min, "at least min modifiers")
	assert_true(mods.size() <= cfg.m2_mods_per_floor_max, "at most max modifiers")


func test_modifiers_are_distinct_and_from_catalog() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(3, FloorGenerator.make_rng(77, 3), cfg)
	var mods: PackedStringArray = plan["modifiers"]
	var catalog: PackedStringArray = FloorModifiers.all_ids()
	var seen: PackedStringArray = []
	for m: String in mods:
		assert_true(catalog.has(m), "modifier '%s' must be in the catalog" % m)
		assert_false(seen.has(m), "modifier '%s' must be distinct" % m)
		seen.append(m)


func test_non_boss_waves_use_only_known_archetypes() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(2, FloorGenerator.make_rng(555, 2), cfg)
	var allowed: PackedStringArray = ["swarmer", "runner", "brute"]
	for aid: String in _non_boss_archetypes(plan):
		assert_true(allowed.has(aid), "archetype '%s' must be swarmer/runner/brute" % aid)


func test_non_boss_wave_totals_match_floor_scaling() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(2, FloorGenerator.make_rng(2024, 2), cfg)
	var mods := FloorModifiers.new(plan["modifiers"], cfg)
	var waves: Array = plan["waves"]
	for i: int in range(waves.size() - 1):
		var wave: int = i + 1
		var expected: int = FloorScaling.enemy_count(
			cfg.m1_base_enemy_count, cfg.m1_enemy_count_step, wave, 2,
			cfg.m2_floor_count_add, mods.enemy_count_add)
		assert_eq(expected, _wave_total(waves[i]), "wave %d total must match FloorScaling" % wave)


func test_later_floors_bias_toward_runner_and_brute() -> void:
	# Compare floor 1 wave 1 (mostly swarmer) against floor 6 wave 1 (more
	# runner/brute) under the SAME modifier-free roll path. The fast/heavy share
	# must not fall as the floor climbs.
	var cfg := _cfg()
	var early: Dictionary = FloorGenerator.generate(1, FloorGenerator.make_rng(8, 1), cfg)
	var late: Dictionary = FloorGenerator.generate(6, FloorGenerator.make_rng(8, 6), cfg)
	var early_swarm_share: float = _swarmer_share((early["waves"] as Array)[0])
	var late_swarm_share: float = _swarmer_share((late["waves"] as Array)[0])
	assert_true(late_swarm_share <= early_swarm_share + 0.0001,
		"swarmer share should not rise on a later floor (%f -> %f)" % [early_swarm_share, late_swarm_share])


func test_later_waves_bias_toward_runner_and_brute() -> void:
	# Within one floor, the swarmer share at wave 1 must not be below wave 9's.
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(3, FloorGenerator.make_rng(31, 3), cfg)
	var waves: Array = plan["waves"]
	var early_swarm_share: float = _swarmer_share(waves[0])
	var late_swarm_share: float = _swarmer_share(waves[waves.size() - 2])
	assert_true(late_swarm_share <= early_swarm_share + 0.0001,
		"swarmer share should not rise on a later wave (%f -> %f)" % [early_swarm_share, late_swarm_share])


func _swarmer_share(comp: Array) -> float:
	var total: int = 0
	var swarm: int = 0
	for entry: Dictionary in comp:
		var c: int = int(entry["count"])
		total += c
		if String(entry["archetype_id"]) == "swarmer":
			swarm += c
	if total <= 0:
		return 0.0
	return float(swarm) / float(total)
