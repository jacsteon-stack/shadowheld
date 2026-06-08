## Owns the fight: hero, pooled enemies/projectiles/damage-numbers, the wave
## spawner, and the win/lose state machine. The whole simulation advances through
## tick(delta) so it is deterministic and headlessly fast-forwardable.
##
## Emits the existing EventBus.enemy_killed (gold auto-credits via CurrencyWallet)
## plus wave_started / wave_cleared. Reports terminal state via arena_finished and
## EventBus.run_ended(died).
class_name CombatArena
extends Node2D

## Fired once when the fight ends. `player_won` == not died.
signal arena_finished(player_won: bool)

enum State { IDLE, SPAWNING, INTER_WAVE, DONE }

var _cfg: BalanceConfig
var _enemy_data: EnemyData
var _center: Vector2
var _spawn_radius: float

var _hero: Hero
var _spawner: WaveSpawner
var _enemy_layer: Node2D
var _proj_layer: Node2D
var _fx_layer: Node2D

var _enemies: Array[Enemy] = []
var _projectiles: Array[Projectile] = []
var _fx: Array[DamageNumber] = []

var _state: int = State.IDLE
var _current_wave: int = 0
var _total_waves: int = 0
var _inter_accum: float = 0.0
var _rng := RandomNumberGenerator.new()


func configure(cfg: BalanceConfig, enemy_data: EnemyData, play_rect: Rect2) -> void:
	_cfg = cfg
	_enemy_data = enemy_data
	_center = play_rect.get_center()
	_spawn_radius = minf(play_rect.size.x, play_rect.size.y) * 0.5 * cfg.m1_spawn_radius_factor
	_total_waves = cfg.m1_wave_count

	_enemy_layer = Node2D.new()
	_proj_layer = Node2D.new()
	_fx_layer = Node2D.new()
	add_child(_enemy_layer)
	add_child(_proj_layer)
	add_child(_fx_layer)

	_hero = Hero.new()
	_hero.configure(cfg)
	_hero.position = _center
	add_child(_hero)

	_spawner = WaveSpawner.new()


## Begin wave 1.
func start() -> void:
	EventBus.run_started.emit()
	_begin_wave(1)


## Advance the whole fight by `delta`. No-op once finished.
func tick(delta: float) -> void:
	if _state == State.DONE or _state == State.IDLE:
		return

	if _state == State.SPAWNING:
		var n: int = _spawner.update(delta)
		for i: int in range(n):
			_spawn_one_enemy()
	elif _state == State.INTER_WAVE:
		_inter_accum += delta
		if _inter_accum >= _cfg.m1_inter_wave_delay:
			_begin_wave(_current_wave + 1)

	_update_hero_fire(delta)
	_update_projectiles(delta)
	_update_enemies(delta)
	_update_fx(delta)
	_check_transitions()


## Player tapped Nova: damage every live enemy at once.
func nova() -> void:
	if _state == State.DONE:
		return
	for e: Enemy in _enemies:
		if not e.alive:
			continue
		_spawn_damage_number(e.position, _cfg.m1_nova_damage, Color(0.73, 0.62, 1.0))
		if e.take_damage(_cfg.m1_nova_damage):
			_on_enemy_killed(e)


func hero_health() -> Array:
	return [_hero.current_hp, _hero.max_hp]


func alive_enemy_count() -> int:
	var c: int = 0
	for e: Enemy in _enemies:
		if e.alive:
			c += 1
	return c


# -------- internals --------

func _begin_wave(wave: int) -> void:
	_current_wave = wave
	_state = State.SPAWNING
	_inter_accum = 0.0
	var count: int = WaveTable.enemy_count(wave, _cfg.m1_base_enemy_count, _cfg.m1_enemy_count_step)
	_spawner.begin_wave(count, _cfg.m1_spawn_interval)
	EventBus.wave_started.emit(wave, _total_waves)


func _spawn_one_enemy() -> void:
	var angle: float = _rng.randf_range(0.0, TAU)
	var at: Vector2 = _center + Vector2(cos(angle), sin(angle)) * _spawn_radius
	var hp: int = WaveTable.enemy_hp(_current_wave, _enemy_data.base_hp, _cfg.m1_enemy_hp_growth)
	var dmg: int = WaveTable.enemy_damage(_current_wave, _enemy_data.base_damage)
	var speed_px: float = _enemy_data.move_speed * _cfg.m1_enemy_speed_px_per_unit
	var e: Enemy = _get_enemy()
	e.spawn(at, _enemy_data, hp, dmg, speed_px, _cfg.m1_enemy_radius, _cfg.m1_enemy_contact_interval)


func _update_hero_fire(delta: float) -> void:
	if not _hero.update_fire_timer(delta):
		return
	var target: Object = Targeting.nearest(_hero.position, _enemies)
	if target == null:
		return
	var dir: Vector2 = (target.position - _hero.position)
	if dir.length() <= 0.001:
		dir = Vector2.RIGHT
	var p: Projectile = _get_projectile()
	p.spawn(_hero.position, dir, _hero.projectile_speed, _hero.damage, _cfg.m1_projectile_radius)


func _update_projectiles(delta: float) -> void:
	for p: Projectile in _projectiles:
		if not p.alive:
			continue
		p.tick(delta)
		if not p.alive:
			continue
		for e: Enemy in _enemies:
			if not e.alive:
				continue
			if CombatMath.circles_overlap(p.position, p.radius, e.position, e.radius):
				_spawn_damage_number(e.position, p.damage, Color(1.0, 0.83, 0.42))
				var killed: bool = e.take_damage(p.damage)
				p.consume()
				if killed:
					_on_enemy_killed(e)
				break


func _update_enemies(delta: float) -> void:
	for e: Enemy in _enemies:
		if not e.alive:
			continue
		e.move_toward_point(_center, delta)
		if CombatMath.circles_overlap(e.position, e.radius, _hero.position, _hero.radius):
			if e.update_contact_timer(delta):
				_spawn_damage_number(_hero.position, e.contact_damage, Color(1.0, 0.42, 0.4))
				_hero.take_damage(e.contact_damage)


func _update_fx(delta: float) -> void:
	for d: DamageNumber in _fx:
		if d.alive:
			d.tick(delta)


func _check_transitions() -> void:
	if _state == State.DONE:
		return
	if not _hero.alive:
		_finish(false)
		return
	if _state == State.SPAWNING and _spawner.quota_met() and alive_enemy_count() == 0:
		EventBus.wave_cleared.emit(_current_wave)
		if _current_wave >= _total_waves:
			_finish(true)
		else:
			_state = State.INTER_WAVE
			_inter_accum = 0.0


func _finish(player_won: bool) -> void:
	_state = State.DONE
	EventBus.run_ended.emit(not player_won)
	arena_finished.emit(player_won)


func _on_enemy_killed(e: Enemy) -> void:
	# e.alive is already false. Gold auto-credits via CurrencyWallet's listener.
	EventBus.enemy_killed.emit(e.source_data, _current_wave)


func _get_enemy() -> Enemy:
	for e: Enemy in _enemies:
		if not e.alive:
			return e
	var fresh := Enemy.new()
	_enemies.append(fresh)
	_enemy_layer.add_child(fresh)
	return fresh


func _get_projectile() -> Projectile:
	for p: Projectile in _projectiles:
		if not p.alive:
			return p
	var fresh := Projectile.new()
	_projectiles.append(fresh)
	_proj_layer.add_child(fresh)
	return fresh


func _spawn_damage_number(at: Vector2, value: int, color: Color) -> void:
	for d: DamageNumber in _fx:
		if not d.alive:
			d.spawn(at, value, color)
			return
	var fresh := DamageNumber.new()
	_fx.append(fresh)
	_fx_layer.add_child(fresh)
	fresh.spawn(at, value, color)
