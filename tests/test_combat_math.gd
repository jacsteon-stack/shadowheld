## CombatMath — pure damage + collision math.
extends TestCase


func test_apply_damage_reduces_hp() -> void:
	assert_eq(8, CombatMath.apply_damage(10, 2))


func test_apply_damage_clamps_at_zero() -> void:
	assert_eq(0, CombatMath.apply_damage(3, 10))


func test_apply_damage_ignores_negative_damage() -> void:
	assert_eq(10, CombatMath.apply_damage(10, -5))


func test_is_lethal_true_when_damage_meets_hp() -> void:
	assert_true(CombatMath.is_lethal(5, 5))
	assert_true(CombatMath.is_lethal(5, 9))


func test_is_lethal_false_when_damage_below_hp() -> void:
	assert_false(CombatMath.is_lethal(5, 4))


func test_circles_overlap_true_when_within_sum_of_radii() -> void:
	assert_true(CombatMath.circles_overlap(Vector2(0, 0), 10.0, Vector2(15, 0), 10.0))


func test_circles_overlap_false_when_apart() -> void:
	assert_false(CombatMath.circles_overlap(Vector2(0, 0), 5.0, Vector2(100, 0), 5.0))


func test_circles_overlap_true_when_touching_at_boundary() -> void:
	# distance == 10 == sum of radii (5+5); <= means touch counts as overlap
	assert_true(CombatMath.circles_overlap(Vector2(0, 0), 5.0, Vector2(10, 0), 5.0))


func test_apply_damage_zero_is_identity() -> void:
	assert_eq(10, CombatMath.apply_damage(10, 0))
