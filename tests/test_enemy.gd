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


## Pool-reuse: the arena reuses dead enemies via spawn(). A reused instance must
## carry NO stale state — position, hp, flags, and especially the contact-timer
## accumulator must all reset, or a recycled enemy would deal a phantom hit.
func test_respawn_clears_stale_state() -> void:
	var e := _make()
	# Dirty it: move, bank a partial contact timer, then kill it.
	e.move_toward_point(Vector2.ZERO, 0.5)
	e.update_contact_timer(0.5)                # _contact_accum now 0.5 of the old 1.0
	e.take_damage(999)
	assert_false(e.alive)
	# Reuse the same instance with fresh values and a longer interval.
	e.spawn(Vector2(200, 0), null, 30, 7, 60.0, 16.0, 2.0)
	assert_true(e.alive)
	assert_true(e.visible)
	assert_eq(30, e.hp)
	assert_eq(7, e.contact_damage)
	assert_eq(16.0, e.radius)
	assert_eq(Vector2(200, 0), e.position)
	# If the 0.5 accumulator had carried over, 0.5 + 1.9 = 2.4 >= 2.0 would fire.
	# Reset means only 1.9 < 2.0 has accrued, so no contact hit is due yet.
	assert_false(e.update_contact_timer(1.9), "contact accumulator must reset on respawn")
	e.free()
