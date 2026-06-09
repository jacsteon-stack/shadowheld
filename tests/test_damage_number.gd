## DamageNumber — floats up and dies after its TTL.
extends TestCase


func test_spawn_makes_it_alive_and_sets_text() -> void:
	var d := DamageNumber.new()
	d.spawn(Vector2(100, 100), 42, Color.YELLOW)
	assert_true(d.alive)
	assert_eq("42", d.text)
	d.free()


func test_floats_upward_over_time() -> void:
	var d := DamageNumber.new()
	d.spawn(Vector2(0, 100), 1, Color.YELLOW)
	d.tick(0.1)
	assert_true(d.position.y < 100.0, "should move up (-y)")
	d.free()


func test_dies_after_ttl() -> void:
	var d := DamageNumber.new()
	d.spawn(Vector2.ZERO, 1, Color.YELLOW)
	d.tick(10.0)
	assert_false(d.alive)
	d.free()


## Pool-reuse: the arena reuses dead damage numbers via spawn(). A recycled
## instance must reset its life accumulator and text, or a reused popup would
## vanish instantly (stale _life past TTL) or show the previous value.
func test_respawn_clears_stale_life_and_text() -> void:
	var d := DamageNumber.new()
	d.spawn(Vector2.ZERO, 1, Color.YELLOW)
	d.tick(10.0)                               # exceed TTL -> dead, _life stale-high
	assert_false(d.alive)
	d.spawn(Vector2(0, 100), 99, Color.RED)
	assert_true(d.alive)
	assert_eq("99", d.text)
	assert_eq(Vector2(0, 100), d.position)
	# Stale _life would kill it on this small tick; reset keeps it alive.
	d.tick(0.1)
	assert_true(d.alive, "life accumulator must reset on respawn")
	d.free()
