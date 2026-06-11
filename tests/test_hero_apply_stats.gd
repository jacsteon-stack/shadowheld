## Hero M2 re-seed path: apply_stats() pushes a HeroStatBlock.effective() dict into
## the hero (max_hp/damage/fire_interval) WITHOUT raising current_hp (and clamping
## current down if max shrank); heal() raises current capped at max and emits
## player_health_changed on the bus.
extends TestCase

var _bus: Node
var _health_log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_health_log = []


func _make(max_hp: int = 30) -> Hero:
	var h := Hero.new()
	var cfg := BalanceConfig.new()
	cfg.m1_hero_max_hp = max_hp
	cfg.m1_hero_damage = 12
	cfg.m1_hero_fire_interval = 0.6
	cfg.m1_projectile_speed = 320.0
	cfg.m1_hero_radius = 18.0
	h.configure(cfg)
	return h


func test_apply_stats_sets_combat_fields_without_raising_current() -> void:
	var h := _make(30)            # current_hp == 30
	h.apply_stats({
		"max_hp": 55,
		"damage": 20,
		"fire_interval": 0.4,
		"nova_damage": 52,
		"nova_cooldown": 5.1,
		"lifesteal_per_kill": 0,
		"projectile_count": 1,
		"pierce_count": 0,
	})
	assert_eq(55, h.max_hp, "max_hp re-seeded")
	assert_eq(20, h.damage, "damage re-seeded")
	assert_eq(0.4, h.fire_interval, "fire_interval re-seeded")
	assert_eq(30, h.current_hp, "raising max must NOT raise current")
	h.free()


func test_apply_stats_clamps_current_when_max_shrinks() -> void:
	var h := _make(30)            # current_hp == 30
	h.apply_stats({
		"max_hp": 18,
		"damage": 12,
		"fire_interval": 0.6,
		"nova_damage": 40,
		"nova_cooldown": 6.0,
		"lifesteal_per_kill": 0,
		"projectile_count": 1,
		"pierce_count": 0,
	})
	assert_eq(18, h.max_hp)
	assert_eq(18, h.current_hp, "current clamps down to the new max")
	h.free()


func test_heal_raises_current_capped_at_max_and_emits() -> void:
	var h := _make(30)
	h.take_damage(20)            # current 30 -> 10 (also emits, but we log only the heal)
	_health_log = []
	var cb := func(cur: int, mx: int) -> void: _health_log.append([cur, mx])
	_bus.player_health_changed.connect(cb)
	h.heal(5)
	_bus.player_health_changed.disconnect(cb)
	assert_eq(15, h.current_hp, "10 + 5 = 15")
	assert_eq([[15, 30]], _health_log, "heal emits player_health_changed")
	h.free()


func test_heal_caps_at_max() -> void:
	var h := _make(30)
	h.take_damage(5)             # current -> 25
	h.heal(999)
	assert_eq(30, h.current_hp, "heal never exceeds max")
	h.free()


func test_heal_ignores_negative_amount() -> void:
	var h := _make(30)
	h.take_damage(10)            # current -> 20
	h.heal(-100)
	assert_eq(20, h.current_hp, "negative heal is treated as 0")
	h.free()
