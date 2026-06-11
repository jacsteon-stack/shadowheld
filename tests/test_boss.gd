## Boss — single non-pooled enemy. spawn sets alive+hp and emits boss_spawned;
## take_damage emits boss_health_changed and kills at 0; update_summon fires on the
## BossSummonTimer cadence; telegraphing() reflects the timer phase; it moves toward
## a point and contact-ticks on a timer like a normal enemy.
extends TestCase

var _bus: Node
var _spawn_log: Array = []
var _health_log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_spawn_log = []
	_health_log = []


## spawn(at, data, hp, contact_dmg, speed_px, r, contact_interval, summon_interval, summon_telegraph)
func _make() -> Boss:
	var b := Boss.new()
	b.spawn(Vector2(0, 0), null, 800, 15, 30.0, 40.0, 1.0, 6.0, 1.0)
	return b


func test_spawn_sets_alive_hp_and_emits_boss_spawned() -> void:
	var cb := func(mx: int) -> void: _spawn_log.append(mx)
	_bus.boss_spawned.connect(cb)
	var b := Boss.new()
	b.spawn(Vector2(50, 60), null, 800, 15, 30.0, 40.0, 1.0, 6.0, 1.0)
	_bus.boss_spawned.disconnect(cb)
	assert_true(b.alive)
	assert_eq(800, b.hp)
	assert_eq(800, b.max_hp)
	assert_eq(40.0, b.radius)
	assert_eq(Vector2(50, 60), b.position)
	assert_eq([800], _spawn_log, "boss_spawned emits max_hp once")
	b.free()


func test_take_damage_emits_health_changed_and_survives() -> void:
	var b := _make()
	var cb := func(cur: int, mx: int) -> void: _health_log.append([cur, mx])
	_bus.boss_health_changed.connect(cb)
	var killed: bool = b.take_damage(300)
	_bus.boss_health_changed.disconnect(cb)
	assert_false(killed, "300 < 800 -> still alive")
	assert_true(b.alive)
	assert_eq(500, b.hp)
	assert_eq([[500, 800]], _health_log)
	b.free()


func test_take_damage_kills_at_zero() -> void:
	var b := _make()
	var killed: bool = b.take_damage(999)
	assert_true(killed, "lethal damage returns true")
	assert_false(b.alive)
	assert_eq(0, b.hp)
	b.free()


func test_update_summon_fires_on_cadence() -> void:
	var b := _make()             # summon_interval 6.0, telegraph 1.0
	var fires: int = 0
	for i: int in range(12):     # 12 * 0.5 = 6.0s = one cycle
		if b.update_summon(0.5):
			fires += 1
	assert_eq(1, fires, "exactly one summon per 6.0s cycle")
	b.free()


func test_telegraphing_reflects_phase() -> void:
	var b := _make()
	b.update_summon(5.0)         # t=5.0 >= (6-1) -> telegraph
	assert_true(b.telegraphing(), "boss telegraphs in the last second")
	b.free()


func test_moves_toward_point_and_contact_ticks() -> void:
	var b := Boss.new()
	b.spawn(Vector2(100, 0), null, 800, 15, 50.0, 40.0, 1.0, 6.0, 1.0)
	b.move_toward_point(Vector2.ZERO, 1.0)      # 50px/s for 1s
	assert_true(b.position.x < 100.0 and b.position.x >= 49.0)
	assert_false(b.update_contact_timer(0.5))
	assert_true(b.update_contact_timer(0.6), "1.1s >= 1.0 interval -> contact due")
	b.free()
