## Projectile pierce — a projectile records each enemy it hits at most once and
## only asks the caller to consume() after `pierce` pass-throughs. With pierce=0
## it consumes on the first hit (M1 behaviour). The arena calls has_hit() to skip
## already-hit enemies, then record_hit() to advance pierce / decide consumption.
extends TestCase


func test_pierce_zero_consumes_on_first_hit() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0, 0)
	assert_false(p.has_hit(101), "fresh projectile has hit nobody")
	# First (and only) hit: pierce=0 -> record_hit returns true (caller consumes).
	assert_true(p.record_hit(101), "pierce=0 must consume on first hit")
	p.free()


func test_pierce_two_survives_two_distinct_hits_then_consumes() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0, 2)
	# Hit #1: _pierce_remaining 2 -> 1, keep flying.
	assert_false(p.record_hit(201), "1st of 2 pierces: keep flying")
	# Hit #2: _pierce_remaining 1 -> 0, keep flying.
	assert_false(p.record_hit(202), "2nd of 2 pierces: keep flying")
	# Hit #3: _pierce_remaining 0 -> consume.
	assert_true(p.record_hit(203), "after 2 pierces the 3rd hit consumes")
	p.free()


func test_has_hit_dedups_same_enemy_id() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0, 3)
	assert_false(p.has_hit(301), "not yet recorded")
	p.record_hit(301)
	assert_true(p.has_hit(301), "recorded id is now seen")
	assert_false(p.has_hit(302), "a different id is not seen")
	p.free()


## Pool-reuse: a recycled projectile must clear its hit log and pierce budget, or a
## reused projectile would refuse to hit a freshly-spawned enemy that reuses an id.
func test_respawn_clears_hit_log_and_pierce() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0, 1)
	p.record_hit(401)
	assert_true(p.has_hit(401))
	# Recycle with a fresh pierce budget.
	p.spawn(Vector2(10, 10), Vector2(0, 1), 50.0, 7, 5.0, 2)
	assert_false(p.has_hit(401), "hit log must reset on respawn")
	# Fresh budget=2: two pierces keep flying, third consumes.
	assert_false(p.record_hit(401))
	assert_false(p.record_hit(402))
	assert_true(p.record_hit(403))
	p.free()


## The M1 spawn signature still works (pierce defaults to 0) and old behaviour holds.
func test_default_pierce_keeps_m1_spawn_and_tick() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 9, 6.0)   # no pierce arg
	assert_eq(9, p.damage)
	assert_true(p.record_hit(501), "default pierce=0 consumes on first hit")
	p.free()
