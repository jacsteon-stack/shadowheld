## Pooled swarm enemy. Walks straight at the arena center; deals contact damage
## on a per-enemy timer while overlapping the hero (overlap is checked by the
## arena). Reused via spawn() after death.
class_name Enemy
extends Node2D

const DRAW_COLOR: Color = Color(0.88, 0.35, 0.31)

var alive: bool = false
var hp: int = 0
var contact_damage: int = 0
var radius: float = 14.0
var source_data: EnemyData = null
var _speed_px: float = 0.0
var _contact_interval: float = 1.0
var _contact_accum: float = 0.0


func spawn(at: Vector2, data: EnemyData, hp_value: int, contact_dmg: int,
		speed_px: float, r: float, contact_interval: float) -> void:
	position = at
	source_data = data
	hp = hp_value
	contact_damage = contact_dmg
	_speed_px = speed_px
	radius = r
	_contact_interval = maxf(0.05, contact_interval)
	_contact_accum = 0.0
	alive = true
	visible = true
	queue_redraw()


## Move up to `_speed_px * delta` toward `target`, without overshooting it.
func move_toward_point(target: Vector2, delta: float) -> void:
	if not alive:
		return
	var to_target: Vector2 = target - position
	var dist: float = to_target.length()
	if dist <= 0.001:
		return
	var step: float = _speed_px * delta
	if step >= dist:
		position = target
	else:
		position += to_target / dist * step


## Apply `amount` damage. Returns true if this killed the enemy.
func take_damage(amount: int) -> bool:
	if not alive:
		return false
	hp = CombatMath.apply_damage(hp, amount)
	if hp <= 0:
		alive = false
		visible = false
		return true
	return false


## Advance the contact timer; returns true when a contact hit is due. Caller
## only calls this while the enemy overlaps the hero.
func update_contact_timer(delta: float) -> bool:
	_contact_accum += delta
	if _contact_accum >= _contact_interval:
		_contact_accum -= _contact_interval
		return true
	return false


func _draw() -> void:
	if not alive:
		return
	draw_circle(Vector2.ZERO, radius, DRAW_COLOR)
