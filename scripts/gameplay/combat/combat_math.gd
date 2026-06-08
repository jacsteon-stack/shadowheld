## Pure combat math. No engine state — every method is static and testable
## headlessly. Collision is circle-vs-circle distance (no physics Area2D), which
## keeps the whole fight deterministically fast-forwardable in tests.
class_name CombatMath
extends RefCounted


## Subtract `damage` from `current_hp`, clamped to [0, current_hp]. Negative
## damage is ignored (treated as 0).
static func apply_damage(current_hp: int, damage: int) -> int:
	return maxi(0, current_hp - maxi(0, damage))


## True if `damage` would reduce `current_hp` to 0 or below. Callers should only
## query lethality for live targets (current_hp > 0).
static func is_lethal(current_hp: int, damage: int) -> bool:
	return damage >= current_hp


## True if two circles overlap or touch. Uses squared distance to avoid a sqrt.
static func circles_overlap(a: Vector2, radius_a: float, b: Vector2, radius_b: float) -> bool:
	var sum: float = radius_a + radius_b
	return a.distance_squared_to(b) <= sum * sum
