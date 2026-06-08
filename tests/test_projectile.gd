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
