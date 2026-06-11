## CardPool — 8-card catalog: ids/names/descriptions, distinct rng draws
## (respecting caps), and apply mutating the right stat-block field.
extends TestCase


func _cfg() -> BalanceConfig:
	var cfg := BalanceConfig.new()
	cfg.m2_card_draw_count = 3
	cfg.m2_card_damage_mult_step = 0.20
	cfg.m2_card_fire_rate_step = 0.15
	cfg.m2_card_max_hp_step = 25
	cfg.m2_card_nova_damage_step = 0.30
	cfg.m2_card_nova_cd_mult = 0.85
	cfg.m2_card_siphon_heal = 2
	cfg.m2_card_split_cap = 3
	cfg.m2_card_pierce_cap = 3
	return cfg


func _rng(seed_value: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r


func test_catalog_has_eight_ids() -> void:
	assert_eq(8, CardPool.all_ids().size())


func test_all_expected_ids_present() -> void:
	var ids: PackedStringArray = CardPool.all_ids()
	for want: String in ["honed_edge", "rapid_fire", "vitality", "overcharge",
			"quick_nova", "siphon", "split_shot", "piercing_shot"]:
		assert_true(ids.has(want), "missing id %s" % want)


func test_display_names() -> void:
	assert_eq("Honed Edge", CardPool.display_name("honed_edge"))
	assert_eq("Rapid Fire", CardPool.display_name("rapid_fire"))
	assert_eq("Vitality", CardPool.display_name("vitality"))
	assert_eq("Overcharge", CardPool.display_name("overcharge"))
	assert_eq("Quick Nova", CardPool.display_name("quick_nova"))
	assert_eq("Siphon", CardPool.display_name("siphon"))
	assert_eq("Split Shot", CardPool.display_name("split_shot"))
	assert_eq("Piercing Shot", CardPool.display_name("piercing_shot"))


func test_description_nonempty_for_every_id() -> void:
	for id: String in CardPool.all_ids():
		assert_true(CardPool.description(id).length() > 0, "empty desc for %s" % id)


func test_draw_returns_n_distinct() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	var drawn: PackedStringArray = CardPool.draw(_rng(1234), 3, sb, cfg)
	assert_eq(3, drawn.size())
	# distinct
	var seen: Dictionary = {}
	for id: String in drawn:
		assert_false(seen.has(id), "duplicate id in draw: %s" % id)
		seen[id] = true


func test_draw_excludes_split_when_at_cap() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.projectile_count = cfg.m2_card_split_cap   # 3 == cap
	# Draw the whole pool (n large): split_shot must be absent.
	var drawn: PackedStringArray = CardPool.draw(_rng(7), 8, sb, cfg)
	assert_false(drawn.has("split_shot"))


func test_draw_excludes_pierce_when_at_cap() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.pierce_count = cfg.m2_card_pierce_cap   # 3 == cap
	var drawn: PackedStringArray = CardPool.draw(_rng(7), 8, sb, cfg)
	assert_false(drawn.has("piercing_shot"))


func test_draw_returns_all_eligible_when_n_exceeds_pool() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.projectile_count = cfg.m2_card_split_cap
	sb.pierce_count = cfg.m2_card_pierce_cap
	# Both mechanic cards capped -> 6 eligible; ask for 100.
	var drawn: PackedStringArray = CardPool.draw(_rng(99), 100, sb, cfg)
	assert_eq(6, drawn.size())


func test_draw_is_deterministic_for_same_seed() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	var a: PackedStringArray = CardPool.draw(_rng(555), 3, sb, cfg)
	var b: PackedStringArray = CardPool.draw(_rng(555), 3, sb, cfg)
	assert_eq(a, b)


func test_apply_honed_edge_raises_damage_mult() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("honed_edge", sb, cfg)
	assert_true(absf(sb.damage_mult - 1.20) < 0.0001)


func test_apply_rapid_fire_raises_fire_rate_mult() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("rapid_fire", sb, cfg)
	assert_true(absf(sb.fire_rate_mult - 1.15) < 0.0001)


func test_apply_vitality_raises_max_hp_add_only() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("vitality", sb, cfg)
	assert_eq(25, sb.max_hp_add)


func test_apply_overcharge_raises_nova_damage_mult() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("overcharge", sb, cfg)
	assert_true(absf(sb.nova_damage_mult - 1.30) < 0.0001)


func test_apply_quick_nova_multiplies_cooldown_mult() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("quick_nova", sb, cfg)
	assert_true(absf(sb.nova_cooldown_mult - 0.85) < 0.0001)


func test_apply_siphon_raises_lifesteal() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("siphon", sb, cfg)
	assert_eq(2, sb.lifesteal_per_kill)


func test_apply_split_shot_increments_and_caps() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("split_shot", sb, cfg)
	assert_eq(2, sb.projectile_count)
	CardPool.apply("split_shot", sb, cfg)
	assert_eq(3, sb.projectile_count)
	CardPool.apply("split_shot", sb, cfg)   # already at cap 3
	assert_eq(3, sb.projectile_count)


func test_apply_piercing_shot_increments_and_caps() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("piercing_shot", sb, cfg)
	assert_eq(1, sb.pierce_count)
	CardPool.apply("piercing_shot", sb, cfg)
	CardPool.apply("piercing_shot", sb, cfg)
	assert_eq(3, sb.pierce_count)
	CardPool.apply("piercing_shot", sb, cfg)   # already at cap 3
	assert_eq(3, sb.pierce_count)
