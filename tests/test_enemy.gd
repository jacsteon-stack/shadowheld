## Enemy — marches toward a point, takes damage, contact-ticks on a timer.
extends TestCase


func _make() -> Enemy:
	var e := Enemy.new()
	# spawn(at, data, hp, contact_damage, speed_px, radius, contact_interval)
	e.spawn(Vector2(100, 0), null, 20, 3, 50.0, 14.0, 1.0)
	return e


func test_spawn_makes_it_alive_with_hp() -> void:
	var e := _make()
	assert_true(e.alive)
	assert_eq(20, e.hp)
	e.free()


func test_moves_toward_target_point() -> void:
	var e := _make()
	e.move_toward_point(Vector2.ZERO, 1.0)   # 50px/s for 1s = 50px closer
	assert_true(e.position.x < 100.0 and e.position.x >= 49.0)
	e.free()


func test_does_not_overshoot_target() -> void:
	var e := _make()
	e.move_toward_point(Vector2.ZERO, 100.0)   # would be 5000px; clamp to target
	assert_eq(Vector2.ZERO, e.position)
	e.free()


func test_take_damage_kills_when_lethal() -> void:
	var e := _make()
	var killed: bool = e.take_damage(25)
	assert_true(killed)
	assert_false(e.alive)
	e.free()


func test_take_damage_survives_when_not_lethal() -> void:
	var e := _make()
	assert_false(e.take_damage(5))
	assert_eq(15, e.hp)
	e.free()


func test_contact_timer_fires_once_per_interval() -> void:
	var e := _make()
	assert_false(e.update_contact_timer(0.5))
	assert_true(e.update_contact_timer(0.6))   # 1.1s total >= 1.0 interval
	e.free()
