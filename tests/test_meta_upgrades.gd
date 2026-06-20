## MetaUpgrades — the 5 permanent tracks: catalog, geometric cost curve (monotonic,
## maxed=0), the two folds (combat stats onto HeroStatBlock + composes with a card;
## essence-find multiplier), buy() purity + clamp, and can_buy/is_maxed/level_of.
extends TestCase


func _cfg() -> BalanceConfig:
	var cfg := BalanceConfig.new()
	cfg.m3_meta_hp_step = 10
	cfg.m3_meta_damage_step = 0.05
	cfg.m3_meta_fire_rate_step = 0.03
	cfg.m3_meta_nova_damage_step = 0.06
	cfg.m3_meta_essence_find_step = 0.05
	cfg.m3_meta_max_level = 10
	cfg.m3_meta_cost_base = 20
	cfg.m3_meta_cost_growth = 1.6
	return cfg


# ---- catalog ----

func test_track_ids_are_the_five_frozen_ids() -> void:
	assert_eq(5, MetaUpgrades.TRACK_IDS.size())
	assert_eq(["vitality", "power", "haste", "overcharge", "attunement"], Array(MetaUpgrades.TRACK_IDS))


func test_display_names() -> void:
	assert_eq("Vitality", MetaUpgrades.display_name("vitality"))
	assert_eq("Power", MetaUpgrades.display_name("power"))
	assert_eq("Haste", MetaUpgrades.display_name("haste"))
	assert_eq("Overcharge", MetaUpgrades.display_name("overcharge"))
	assert_eq("Attunement", MetaUpgrades.display_name("attunement"))
	assert_eq("", MetaUpgrades.display_name("nope"))


func test_descriptions_nonempty_for_each_track() -> void:
	var cfg := _cfg()
	for id: String in MetaUpgrades.TRACK_IDS:
		assert_true(MetaUpgrades.description(id, cfg).length() > 0, "empty description for %s" % id)
	assert_eq("", MetaUpgrades.description("nope", cfg))


func test_max_level_reads_config() -> void:
	assert_eq(10, MetaUpgrades.max_level(_cfg()))


# ---- level_of ----

func test_level_of_defaults_missing_to_zero() -> void:
	assert_eq(0, MetaUpgrades.level_of({}, "vitality"))
	assert_eq(3, MetaUpgrades.level_of({"vitality": 3}, "vitality"))
	assert_eq(0, MetaUpgrades.level_of({"power": 2}, "vitality"))


# ---- cost curve ----

func test_cost_at_level_zero_is_base() -> void:
	# round(20 * 1.6^0) = round(20) = 20
	assert_eq(20, MetaUpgrades.cost("vitality", 0, _cfg()))


func test_cost_curve_values() -> void:
	var cfg := _cfg()
	# round(20 * 1.6^1)=32 ; round(20*1.6^2)=round(51.2)=51 ; round(20*1.6^3)=round(81.92)=82
	assert_eq(32, MetaUpgrades.cost("vitality", 1, cfg))
	assert_eq(51, MetaUpgrades.cost("vitality", 2, cfg))
	assert_eq(82, MetaUpgrades.cost("vitality", 3, cfg))


func test_cost_is_strictly_monotonic_increasing() -> void:
	var cfg := _cfg()
	var prev: int = -1
	for lvl: int in range(0, cfg.m3_meta_max_level):
		var c: int = MetaUpgrades.cost("power", lvl, cfg)
		assert_true(c > prev, "cost not increasing at level %d: %d <= %d" % [lvl, c, prev])
		prev = c


func test_cost_is_zero_when_maxed() -> void:
	var cfg := _cfg()
	# current_level == max_level -> maxed -> cost 0
	assert_eq(0, MetaUpgrades.cost("vitality", cfg.m3_meta_max_level, cfg))
	assert_eq(0, MetaUpgrades.cost("vitality", cfg.m3_meta_max_level + 3, cfg))


# ---- is_maxed ----

func test_is_maxed() -> void:
	var cfg := _cfg()
	assert_false(MetaUpgrades.is_maxed({"vitality": 9}, "vitality", cfg))
	assert_true(MetaUpgrades.is_maxed({"vitality": 10}, "vitality", cfg))
	assert_true(MetaUpgrades.is_maxed({"vitality": 11}, "vitality", cfg))
	assert_false(MetaUpgrades.is_maxed({}, "vitality", cfg))


# ---- can_buy ----

func test_can_buy_requires_affordable_and_not_maxed() -> void:
	var cfg := _cfg()
	# cost at level 0 is 20
	assert_true(MetaUpgrades.can_buy({}, "vitality", 20, cfg), "exactly affordable")
	assert_true(MetaUpgrades.can_buy({}, "vitality", 999, cfg), "plenty")
	assert_false(MetaUpgrades.can_buy({}, "vitality", 19, cfg), "one short")


func test_can_buy_false_when_maxed() -> void:
	var cfg := _cfg()
	assert_false(MetaUpgrades.can_buy({"vitality": 10}, "vitality", 999_999, cfg),
		"maxed track is never buyable regardless of balance")


# ---- buy() purity + clamp ----

func test_buy_returns_new_dict_and_does_not_mutate_input() -> void:
	var cfg := _cfg()
	var levels := {"vitality": 2, "power": 1}
	var result := MetaUpgrades.buy(levels, "vitality", cfg)
	assert_eq(3, result["vitality"], "bought level incremented")
	assert_eq(1, result["power"], "other tracks preserved")
	assert_eq(2, levels["vitality"], "input dict untouched (pure)")
	assert_false(result == levels, "a NEW dict is returned")


func test_buy_clamps_at_max_level() -> void:
	var cfg := _cfg()
	var levels := {"vitality": 10}
	var result := MetaUpgrades.buy(levels, "vitality", cfg)
	assert_eq(10, result["vitality"], "buy at max stays at max (clamped)")


func test_buy_from_missing_key_starts_at_one() -> void:
	var cfg := _cfg()
	var result := MetaUpgrades.buy({}, "haste", cfg)
	assert_eq(1, result["haste"])


# ---- apply_to_stat_block ----

func test_apply_to_stat_block_folds_each_combat_track() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	var levels := {"vitality": 3, "power": 2, "haste": 4, "overcharge": 1, "attunement": 5}
	MetaUpgrades.apply_to_stat_block(levels, sb, cfg)
	# vitality: 0 + 3*10 = 30
	assert_eq(30, sb.max_hp_add)
	# power: 1.0 + 2*0.05 = 1.10
	assert_eq(1.10, sb.damage_mult)
	# haste: 1.0 + 4*0.03 = 1.12
	assert_eq(1.12, sb.fire_rate_mult)
	# overcharge: 1.0 + 1*0.06 = 1.06
	assert_eq(1.06, sb.nova_damage_mult)


func test_apply_ignores_attunement_as_combat_stat() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	MetaUpgrades.apply_to_stat_block({"attunement": 8}, sb, cfg)
	# attunement is meta-only: combat fields stay at their HeroStatBlock defaults
	assert_eq(0, sb.max_hp_add)
	assert_eq(1.0, sb.damage_mult)
	assert_eq(1.0, sb.fire_rate_mult)
	assert_eq(1.0, sb.nova_damage_mult)


func test_apply_empty_levels_leaves_defaults() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	MetaUpgrades.apply_to_stat_block({}, sb, cfg)
	assert_eq(0, sb.max_hp_add)
	assert_eq(1.0, sb.damage_mult)
	assert_eq(1.0, sb.fire_rate_mult)
	assert_eq(1.0, sb.nova_damage_mult)


func test_apply_composes_additively_with_a_card_on_same_stat() -> void:
	var cfg := _cfg()
	cfg.m2_card_damage_mult_step = 0.20
	var sb := HeroStatBlock.new()
	# Permanent Power level 2 (+0.10), then a Honed Edge card (+0.20) stack additively.
	MetaUpgrades.apply_to_stat_block({"power": 2}, sb, cfg)
	CardPool.apply("honed_edge", sb, cfg)
	# 1.0 + 0.10 (meta) + 0.20 (card) = 1.30
	assert_eq(1.30, sb.damage_mult)


# ---- essence_find_mult ----

func test_essence_find_mult_base_is_one_with_no_attunement() -> void:
	assert_eq(1.0, MetaUpgrades.essence_find_mult({}, _cfg()))
	assert_eq(1.0, MetaUpgrades.essence_find_mult({"vitality": 9}, _cfg()))


func test_essence_find_mult_scales_with_attunement_level() -> void:
	# 1.0 + 4 * 0.05 = 1.20
	assert_eq(1.20, MetaUpgrades.essence_find_mult({"attunement": 4}, _cfg()))
