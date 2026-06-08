## Stationary ranged hero pinned at the arena center. Auto-fires on a timer; the
## arena reads update_fire_timer() and spawns the projectile at the chosen target.
class_name Hero
extends Node2D

const DRAW_COLOR: Color = Color(0.37, 0.69, 1.0)

var alive: bool = true
var max_hp: int = 1
var current_hp: int = 1
var damage: int = 0
var fire_interval: float = 0.6
var projectile_speed: float = 320.0
var radius: float = 18.0
var _fire_accum: float = 0.0


func configure(cfg: BalanceConfig) -> void:
	max_hp = maxi(1, cfg.m1_hero_max_hp)
	current_hp = max_hp
	damage = maxi(0, cfg.m1_hero_damage)
	fire_interval = maxf(0.05, cfg.m1_hero_fire_interval)
	projectile_speed = cfg.m1_projectile_speed
	radius = cfg.m1_hero_radius
	alive = true
	_fire_accum = 0.0


## Advance the fire timer; returns true when a shot is ready (consumes one
## interval). A dead hero never fires.
func update_fire_timer(delta: float) -> bool:
	if not alive:
		return false
	_fire_accum += delta
	if _fire_accum >= fire_interval:
		_fire_accum -= fire_interval
		return true
	return false


func take_damage(amount: int) -> void:
	if not alive:
		return
	current_hp = CombatMath.apply_damage(current_hp, amount)
	EventBus.player_health_changed.emit(current_hp, max_hp)
	if current_hp <= 0:
		alive = false


func _draw() -> void:
	draw_circle(Vector2.ZERO, radius, DRAW_COLOR)
