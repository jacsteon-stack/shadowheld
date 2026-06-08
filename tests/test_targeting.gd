## Targeting — nearest live enemy selection.
extends TestCase


## Minimal stand-in for an enemy: just the fields Targeting reads.
class StubTarget:
	var position: Vector2
	var alive: bool = true
	func _init(p: Vector2, a: bool = true) -> void:
		position = p
		alive = a


func test_nearest_returns_closest_live_target() -> void:
	var near := StubTarget.new(Vector2(10, 0))
	var far := StubTarget.new(Vector2(500, 0))
	var picked: Object = Targeting.nearest(Vector2.ZERO, [far, near])
	assert_eq(near, picked)


func test_nearest_skips_dead_targets() -> void:
	var dead_near := StubTarget.new(Vector2(5, 0), false)
	var live_far := StubTarget.new(Vector2(50, 0), true)
	var picked: Object = Targeting.nearest(Vector2.ZERO, [dead_near, live_far])
	assert_eq(live_far, picked)


func test_nearest_returns_null_for_empty_list() -> void:
	assert_null(Targeting.nearest(Vector2.ZERO, []))


func test_nearest_returns_null_when_all_dead() -> void:
	var dead := StubTarget.new(Vector2(1, 1), false)
	assert_null(Targeting.nearest(Vector2.ZERO, [dead]))
