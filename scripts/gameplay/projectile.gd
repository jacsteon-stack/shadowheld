## Pooled straight-line projectile. No homing in M1 — it flies toward the target
## position captured at fire time. The CombatArena resolves hits each tick.
##
## M2: gains a `pierce` budget and an already-hit guard (instance ids) so one
## projectile damages each enemy at most once and only consume()s after `pierce`
## pass-throughs. pierce=0 reproduces the M1 "consume on first hit" behaviour.
class_name Projectile
extends Node2D

const MAX_LIFE: float = 3.0
const DRAW_COLOR: Color = Color(1.0, 0.89, 0.6)

var alive: bool = false
var damage: int = 0
var radius: float = 6.0
var _velocity: Vector2 = Vector2.ZERO
var _life: float = 0.0
var _pierce_remaining: int = 0
var _hit_ids: PackedInt64Array = PackedInt64Array()


func spawn(at: Vector2, direction: Vector2, speed: float, dmg: int, r: float, pierce: int = 0) -> void:
	position = at
	_velocity = direction.normalized() * speed
	damage = dmg
	radius = r
	_life = 0.0
	_pierce_remaining = maxi(0, pierce)
	_hit_ids = PackedInt64Array()
	alive = true
	visible = true
	queue_redraw()


func tick(delta: float) -> void:
	if not alive:
		return
	position += _velocity * delta
	_life += delta
	if _life >= MAX_LIFE:
		_kill()


## True if `enemy_id` has already been damaged by this projectile.
func has_hit(enemy_id: int) -> bool:
	return _hit_ids.has(enemy_id)


## Record a fresh hit on `enemy_id`. If pierce budget remains, spend one and keep
## flying (return false). Otherwise the caller must consume() this projectile
## (return true). Callers should has_hit()-gate before calling this.
func record_hit(enemy_id: int) -> bool:
	_hit_ids.append(enemy_id)
	if _pierce_remaining > 0:
		_pierce_remaining -= 1
		return false
	return true


## Called by the arena when this projectile is spent.
func consume() -> void:
	_kill()


func _kill() -> void:
	alive = false
	visible = false


func _draw() -> void:
	if not alive:
		return
	draw_circle(Vector2.ZERO, radius, DRAW_COLOR)
