## Single non-pooled boss enemy (one per floor, wave 10). Reuses the Enemy
## move-to-center + contact-timer model and adds the Summon mechanic via an
## internal BossSummonTimer. Emits boss_spawned on spawn and boss_health_changed on
## every hit so the HUD's boss HP bar can drive itself. The arena owns the actual
## add-spawning; this entity only reports when a summon should fire.
class_name Boss
extends Node2D

const DRAW_COLOR: Color = Color(0.78, 0.22, 0.55)
const TELEGRAPH_COLOR: Color = Color(1.0, 0.85, 0.3)

var alive: bool = false
var hp: int = 0
var max_hp: int = 0
var contact_damage: int = 0
var radius: float = 40.0
var source_data: EnemyData = null
var _speed_px: float = 0.0
var _contact_interval: float = 1.0
var _contact_accum: float = 0.0
var _summon: BossSummonTimer = null


func spawn(at: Vector2, data: EnemyData, hp_value: int, contact_dmg: int,
		speed_px: float, r: float, contact_interval: float,
		summon_interval: float, summon_telegraph: float) -> void:
	position = at
	source_data = data
	hp = maxi(0, hp_value)
	max_hp = hp
	contact_damage = contact_dmg
	_speed_px = speed_px
	radius = r
	_contact_interval = maxf(0.05, contact_interval)
	_contact_accum = 0.0
	_summon = BossSummonTimer.new(summon_interval, summon_telegraph)
	alive = true
	visible = true
	queue_redraw()
	EventBus.boss_spawned.emit(max_hp)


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


## Apply `amount` damage. Emits boss_health_changed. Returns true if this killed it.
func take_damage(amount: int) -> bool:
	if not alive:
		return false
	hp = CombatMath.apply_damage(hp, amount)
	EventBus.boss_health_changed.emit(hp, max_hp)
	if hp <= 0:
		alive = false
		visible = false
		return true
	return false


## Advance the contact timer; returns true when a contact hit is due. Caller only
## calls this while the boss overlaps the hero. Same per-interval model as Enemy.
func update_contact_timer(delta: float) -> bool:
	_contact_accum += delta
	if _contact_accum >= _contact_interval:
		_contact_accum -= _contact_interval
		return true
	return false


## Advance the summon cycle; returns true on the tick the arena should spawn adds.
func update_summon(delta: float) -> bool:
	if not alive or _summon == null:
		return false
	return _summon.update(delta)


## True while the boss is in its pre-summon telegraph window.
func telegraphing() -> bool:
	return _summon != null and _summon.phase == BossSummonTimer.Phase.TELEGRAPH


func _draw() -> void:
	if not alive:
		return
	var col: Color = TELEGRAPH_COLOR if telegraphing() else DRAW_COLOR
	draw_circle(Vector2.ZERO, radius, col)
