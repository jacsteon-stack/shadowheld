## Projectile — travels along its velocity and expires after max life.
extends TestCase


func test_spawn_sets_velocity_toward_direction() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0)
	p.tick(1.0)
	assert_true(p.position.x > 99.0, "should travel ~100px in +x")
	p.free()


func test_carries_damage_and_radius() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(0, 1), 50.0, 7, 5.0)
	assert_eq(7, p.damage)
	assert_eq(5.0, p.radius)
	p.free()


func test_expires_after_max_life() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 10.0, 1, 6.0)
	p.tick(100.0)
	assert_false(p.alive)
	p.free()


## Pool-reuse: the arena reuses dead projectiles via spawn(). A recycled instance
## must reset its life accumulator and velocity, or a reused projectile would die
## instantly (stale _life) or fly the old direction.
func test_respawn_clears_stale_life_and_velocity() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0)
	p.tick(100.0)                              # exceed MAX_LIFE -> dead, _life stale-high
	assert_false(p.alive)
	# Reuse with a new origin, direction, damage, radius.
	p.spawn(Vector2(50, 50), Vector2(0, 1), 10.0, 3, 4.0)
	assert_true(p.alive)
	assert_eq(3, p.damage)
	assert_eq(4.0, p.radius)
	assert_eq(Vector2(50, 50), p.position)
	# Stale _life would kill it on this small tick; reset keeps it alive.
	p.tick(0.1)
	assert_true(p.alive, "life accumulator must reset on respawn")
	# Velocity reset to (0,1)*10: it moves in +y only, not the old +x.
	assert_true(p.position.y > 50.0 and is_equal_approx(p.position.x, 50.0))
	p.free()
