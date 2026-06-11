## FloorModifiers — resolves a set of active ids into neutral-default
## multipliers/addends. Pure RefCounted; no scene tree.
extends TestCase


func _cfg() -> BalanceConfig:
	var cfg := BalanceConfig.new()
	cfg.m2_mod_frenzy_speed_mult = 1.25
	cfg.m2_mod_toughened_hp_mult = 1.30
	cfg.m2_mod_horde_count_add = 1
	cfg.m2_mod_savage_contact_mult = 1.30
	cfg.m2_mod_bounty_gold_mult = 1.50
	return cfg


func test_catalog_has_five_ids() -> void:
	assert_eq(5, FloorModifiers.all_ids().size())


func test_all_expected_ids_present() -> void:
	var ids: PackedStringArray = FloorModifiers.all_ids()
	for want: String in ["frenzy", "toughened", "horde", "savage", "bounty"]:
		assert_true(ids.has(want), "missing id %s" % want)


func test_display_names() -> void:
	assert_eq("Frenzy", FloorModifiers.display_name("frenzy"))
	assert_eq("Toughened", FloorModifiers.display_name("toughened"))
	assert_eq("Horde", FloorModifiers.display_name("horde"))
	assert_eq("Savage", FloorModifiers.display_name("savage"))
	assert_eq("Bounty", FloorModifiers.display_name("bounty"))


func test_empty_set_is_neutral() -> void:
	var fm := FloorModifiers.new(PackedStringArray(), _cfg())
	assert_eq(1.0, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)
	assert_eq(1.0, fm.gold_mult)


func test_frenzy_sets_only_speed() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["frenzy"]), cfg)
	assert_eq(1.25, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)
	assert_eq(1.0, fm.gold_mult)


func test_toughened_sets_only_hp() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["toughened"]), cfg)
	assert_eq(1.30, fm.enemy_hp_mult)
	assert_eq(1.0, fm.enemy_speed_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)
	assert_eq(1.0, fm.gold_mult)


func test_horde_sets_only_count_add() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["horde"]), cfg)
	assert_eq(1, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(1.0, fm.enemy_contact_mult)
	assert_eq(1.0, fm.gold_mult)


func test_savage_sets_only_contact() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["savage"]), cfg)
	assert_eq(1.30, fm.enemy_contact_mult)
	assert_eq(1.0, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.gold_mult)


func test_bounty_sets_only_gold() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["bounty"]), cfg)
	assert_eq(1.50, fm.gold_mult)
	assert_eq(1.0, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)


func test_two_ids_compose() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["frenzy", "bounty"]), cfg)
	assert_eq(1.25, fm.enemy_speed_mult)
	assert_eq(1.50, fm.gold_mult)
	# Untouched fields stay neutral.
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)


func test_horde_adds_when_listed_twice() -> void:
	var cfg := _cfg()
	# horde adds, so two horde entries add twice (defensive: ids are normally distinct).
	var fm := FloorModifiers.new(PackedStringArray(["horde", "horde"]), cfg)
	assert_eq(2, fm.enemy_count_add)


func test_unknown_ids_ignored() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["frenzy", "nope"]), cfg)
	assert_eq(1.25, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)
	assert_eq(1.0, fm.gold_mult)
