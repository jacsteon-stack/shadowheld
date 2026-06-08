## Pooled straight-line projectile. No homing in M1 — it flies toward the target
## position captured at fire time. The CombatArena resolves hits each tick.
class_name Projectile
extends Node2D

const MAX_LIFE: float = 3.0
const DRAW_COLOR: Color = Color(1.0, 0.89, 0.6)

var alive: bool = false
var damage: int = 0
var radius: float = 6.0
var _velocity: Vector2 = Vector2.ZERO
var _life: float = 0.0


func spawn(at: Vector2, direction: Vector2, speed: float, dmg: int, r: float) -> void:
	position = at
	_velocity = direction.normalized() * speed
	damage = dmg
	radius = r
	_life = 0.0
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


## Called by the arena when this projectile hits an enemy.
func consume() -> void:
	_kill()


func _kill() -> void:
	alive = false
	visible = false


func _draw() -> void:
	if not alive:
		return
	draw_circle(Vector2.ZERO, radius, DRAW_COLOR)
