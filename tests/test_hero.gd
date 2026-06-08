## Hero — stationary turret: fire timer, HP, death. take_damage emits on the bus.
extends TestCase

var _bus: Node
var _health_log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_health_log = []


func _make() -> Hero:
	var h := Hero.new()
	var cfg := BalanceConfig.new()
	cfg.m1_hero_max_hp = 30
	cfg.m1_hero_damage = 12
	cfg.m1_hero_fire_interval = 0.6
	cfg.m1_projectile_speed = 320.0
	cfg.m1_hero_radius = 18.0
	h.configure(cfg)
	return h


func test_configure_sets_full_hp() -> void:
	var h := _make()
	assert_eq(30, h.max_hp)
	assert_eq(30, h.current_hp)
	assert_true(h.alive)
	h.free()


func test_fire_timer_ready_after_interval() -> void:
	var h := _make()
	assert_false(h.update_fire_timer(0.5))
	assert_true(h.update_fire_timer(0.2))   # 0.7 >= 0.6
	h.free()


func test_take_damage_emits_health_changed() -> void:
	var h := _make()
	var cb := func(cur: int, mx: int) -> void: _health_log.append([cur, mx])
	_bus.player_health_changed.connect(cb)
	h.take_damage(10)
	_bus.player_health_changed.disconnect(cb)
	assert_eq([[20, 30]], _health_log)
	h.free()


func test_lethal_damage_kills_and_stops_firing() -> void:
	var h := _make()
	h.take_damage(999)
	assert_false(h.alive)
	assert_false(h.update_fire_timer(100.0), "dead hero never fires")
	h.free()
