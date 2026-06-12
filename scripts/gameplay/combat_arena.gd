## Owns the live fight: the hero, pooled enemies/projectiles/damage-numbers, a
## single boss, and the per-wave spawn drip. The whole simulation advances through
## tick(delta) so it is deterministic and headlessly fast-forwardable.
##
## M2: the arena is CONTROLLER-DRIVEN. It does NOT advance waves, detect win/lose,
## or own an arena_finished signal — RunController polls current_wave_cleared() /
## hero_alive() and calls begin_floor()/start_wave(). Spawn scaling layers M1's
## per-wave growth with a per-floor multiplier and the rolled FloorModifiers.
class_name CombatArena
extends Node2D

const DMG_PROJECTILE: Color = Color(1.0, 0.83, 0.42)   # yellow
const DMG_CONTACT: Color = Color(1.0, 0.42, 0.4)       # red
const DMG_NOVA: Color = Color(0.73, 0.62, 1.0)         # purple

var _cfg: BalanceConfig
var _play_rect: Rect2
var _center: Vector2
var _spawn_radius: float

var _plan: Dictionary = {}
var _floor: int = 1
var _modifiers: FloorModifiers

var _hero: Hero
var _boss: Boss
var _spawner: WaveSpawner
var _enemy_layer: Node2D
var _proj_layer: Node2D
var _fx_layer: Node2D

var _enemies: Array[Enemy] = []
var _projectiles: Array[Projectile] = []
var _fx: Array[DamageNumber] = []

## Queued archetype specs for the current wave, drip-released by the spawner.
## Each entry: {"data": EnemyData, "hp": int, "contact": int, "speed": float}
var _spawn_queue: Array[Dictionary] = []
var _queue_head: int = 0

var _wave_index: int = 0
var _boss_wave: bool = false

# Hero stat layer (set by apply_stat_block).
var _projectile_count: int = 1
var _pierce_count: int = 0
var _lifesteal: int = 0
var _nova_damage: int = 0

var _rng := RandomNumberGenerator.new()


func configure(cfg: BalanceConfig, play_rect: Rect2) -> void:
	_cfg = cfg
	_play_rect = play_rect
	_center = play_rect.get_center()
	_spawn_radius = minf(play_rect.size.x, play_rect.size.y) * 0.5 * cfg.m1_spawn_radius_factor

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

	_boss = Boss.new()
	_boss.position = _center
	add_child(_boss)

	_spawner = WaveSpawner.new()


## Begin a floor: store its plan + modifiers, re-seed the hero stat layer, clear
## every pooled entity and the boss, reset to wave 0 and refill hero HP.
func begin_floor(plan: Dictionary, modifiers: FloorModifiers, stat_block: HeroStatBlock) -> void:
	_plan = plan
	_floor = int(plan.get("floor", 1))
	_modifiers = modifiers
	apply_stat_block(stat_block)

	for e: Enemy in _enemies:
		e.alive = false
		e.visible = false
	for p: Projectile in _projectiles:
		p.alive = false
		p.visible = false
	for d: DamageNumber in _fx:
		d.alive = false
		d.visible = false
	_boss.alive = false
	_boss.visible = false

	_spawn_queue.clear()
	_queue_head = 0
	_wave_index = 0
	_boss_wave = false

	_hero.current_hp = _hero.max_hp
	_hero.alive = true


## Re-seed the hero from a stat block and cache the arena-side stat fields.
func apply_stat_block(stat_block: HeroStatBlock) -> void:
	var stats: Dictionary = stat_block.effective(_cfg)
	_hero.apply_stats(stats)
	_projectile_count = int(stats["projectile_count"])
	_pierce_count = int(stats["pierce_count"])
	_lifesteal = int(stats["lifesteal_per_kill"])
	_nova_damage = int(stats["nova_damage"])


## Heal the hero (used by the controller when the vitality card is picked).
func hero_heal(n: int) -> void:
	_hero.heal(n)


## Start wave `wave_index` (1-based). NORMAL waves queue an archetype composition
## into the drip; the boss wave is handled in Task 16.
func start_wave(wave_index: int) -> void:
	_wave_index = wave_index
	_boss_wave = false
	_spawn_queue.clear()
	_queue_head = 0

	if wave_index < _cfg.m2_waves_per_floor:
		_queue_normal_wave(wave_index)
	else:
		_spawn_boss()

	EventBus.wave_started.emit(wave_index, _cfg.m2_waves_per_floor)


## Advance the whole fight by `delta`.
func tick(delta: float) -> void:
	_drip_spawn(delta)
	_update_hero_fire(delta)
	_update_projectiles(delta)
	_update_enemies(delta)
	_update_boss(delta)
	_update_fx(delta)


## Player tapped Nova: damage every live enemy AND the boss at once. Purple
## numbers; each kill tallies and lifesteals through _register_kill.
func nova() -> void:
	for e: Enemy in _enemies:
		if not e.alive:
			continue
		_spawn_damage_number(e.position, _nova_damage, DMG_NOVA)
		if e.take_damage(_nova_damage):
			_register_kill(e.source_data)
	if _boss.alive:
		_spawn_damage_number(_boss.position, _nova_damage, DMG_NOVA)
		if _boss.take_damage(_nova_damage):
			_register_kill(_boss.source_data)


func hero_alive() -> bool:
	return _hero.alive


func hero_health() -> Array:
	return [_hero.current_hp, _hero.max_hp]


func alive_enemy_count() -> int:
	var c: int = 0
	for e: Enemy in _enemies:
		if e.alive:
			c += 1
	if _boss.alive:
		c += 1
	return c


## The current wave is cleared once the drip is exhausted, nothing is alive, and
## (on the boss wave) the boss is dead.
func current_wave_cleared() -> bool:
	if _queue_head < _spawn_queue.size():
		return false
	if not _spawner.quota_met():
		return false
	if _boss_wave and _boss.alive:
		return false
	return alive_enemy_count() == 0


# -------- internals --------

## Build the drip queue for a NORMAL wave from plan.waves[wave_index-1].
func _queue_normal_wave(wave_index: int) -> void:
	var composition: Array = _plan["waves"][wave_index - 1]
	var total: int = 0
	for entry: Dictionary in composition:
		var id: String = String(entry["archetype_id"])
		var count: int = int(entry["count"])
		if count <= 0:
			continue
		var data: EnemyData = EnemyRegistry.get_data(id)
		var spec: Dictionary = _scaled_spec(data, wave_index)
		for i: int in range(count):
			_spawn_queue.append(spec)
			total += 1
	_spawner.begin_wave(total, _cfg.m1_spawn_interval)


## Spawn the floor boss at the ring edge with floor-scaled hp.
func _spawn_boss() -> void:
	_boss_wave = true
	var data: EnemyData = EnemyRegistry.get_data(_plan["boss_id"])
	var hp: int = FloorScaling.enemy_hp(
		_cfg.m2_boss_base_hp, 1, _floor, 1.0, _cfg.m2_floor_hp_growth)
	var contact: int = int(round(_cfg.m2_boss_contact_damage * _modifiers.enemy_contact_mult))
	var speed: float = _cfg.m2_boss_move_speed_units * _cfg.m1_enemy_speed_px_per_unit * _modifiers.enemy_speed_mult
	_boss.spawn(_ring_point(), data, hp, contact, speed, _cfg.m2_boss_radius,
		_cfg.m1_enemy_contact_interval, _cfg.m2_boss_summon_interval, _cfg.m2_boss_summon_telegraph)


## Floor- and modifier-scaled spawn spec for one archetype on `wave_index`.
func _scaled_spec(data: EnemyData, wave_index: int) -> Dictionary:
	var hp_base: int = FloorScaling.enemy_hp(
		data.base_hp, wave_index, _floor, _cfg.m1_enemy_hp_growth, _cfg.m2_floor_hp_growth)
	var hp: int = int(round(hp_base * _modifiers.enemy_hp_mult))
	var dmg_base: int = FloorScaling.enemy_damage(
		data.base_damage, _floor, _cfg.m2_floor_damage_growth)
	var contact: int = int(round(dmg_base * _modifiers.enemy_contact_mult))
	var speed: float = data.move_speed * _cfg.m1_enemy_speed_px_per_unit * _modifiers.enemy_speed_mult
	return {"data": data, "hp": hp, "contact": contact, "speed": speed}


## Release queued enemies according to the spawn drip.
func _drip_spawn(delta: float) -> void:
	var n: int = _spawner.update(delta)
	for i: int in range(n):
		if _queue_head >= _spawn_queue.size():
			return
		var spec: Dictionary = _spawn_queue[_queue_head]
		_queue_head += 1
		_spawn_enemy(spec, _ring_point())


## Spawn one pooled enemy from a scaled spec at `at`.
func _spawn_enemy(spec: Dictionary, at: Vector2) -> void:
	var e: Enemy = _get_enemy()
	e.spawn(at, spec["data"], int(spec["hp"]), int(spec["contact"]),
		float(spec["speed"]), _cfg.m1_enemy_radius, _cfg.m1_enemy_contact_interval)


func _ring_point() -> Vector2:
	var angle: float = _rng.randf_range(0.0, TAU)
	return _center + Vector2(cos(angle), sin(angle)) * _spawn_radius


func _update_hero_fire(delta: float) -> void:
	if not _hero.update_fire_timer(delta):
		return
	var target: Object = Targeting.nearest(_hero.position, _live_targets())
	if target == null:
		return
	var dir: Vector2 = (target.position - _hero.position)
	if dir.length() <= 0.001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	_fire_fan(dir)


## Every live target the hero may auto-fire at: pooled enemies PLUS the boss when
## it is alive. Targeting.nearest duck-types on {position, alive}; Enemy and Boss
## both qualify. Without the boss here the hero never shoots a boss-only wave and
## the floor can't clear (projectile->boss collision is already handled in
## _update_projectiles).
func _live_targets() -> Array:
	var out: Array = []
	for e: Enemy in _enemies:
		if e.alive:
			out.append(e)
	if _boss.alive:
		out.append(_boss)
	return out


## Spawn _projectile_count projectiles fanned symmetrically around `dir` by
## cfg.m2_multishot_spread_deg between adjacent shots. Each carries _pierce_count.
func _fire_fan(dir: Vector2) -> void:
	var count: int = maxi(1, _projectile_count)
	var spread: float = deg_to_rad(_cfg.m2_multishot_spread_deg)
	var base_angle: float = dir.angle()
	var start: float = base_angle - spread * float(count - 1) * 0.5
	for i: int in range(count):
		var angle: float = start + spread * float(i)
		var shot_dir: Vector2 = Vector2(cos(angle), sin(angle))
		var p: Projectile = _get_projectile()
		p.spawn(_hero.position, shot_dir, _hero.projectile_speed, _hero.damage,
			_cfg.m1_projectile_radius, _pierce_count)


func _update_projectiles(delta: float) -> void:
	for p: Projectile in _projectiles:
		if not p.alive:
			continue
		p.tick(delta)
		if not p.alive:
			continue
		var spent: bool = false
		for e: Enemy in _enemies:
			if not e.alive:
				continue
			var eid: int = e.get_instance_id()
			if p.has_hit(eid):
				continue
			if CombatMath.circles_overlap(p.position, p.radius, e.position, e.radius):
				_spawn_damage_number(e.position, p.damage, DMG_PROJECTILE)
				var killed: bool = e.take_damage(p.damage)
				if killed:
					_on_enemy_killed(e)
				if p.record_hit(eid):
					p.consume()
					spent = true
					break
		if spent or not p.alive:
			continue
		if _boss.alive:
			var bid: int = _boss.get_instance_id()
			if not p.has_hit(bid):
				if CombatMath.circles_overlap(p.position, p.radius, _boss.position, _boss.radius):
					_spawn_damage_number(_boss.position, p.damage, DMG_PROJECTILE)
					var boss_killed: bool = _boss.take_damage(p.damage)
					if boss_killed:
						_on_boss_killed()
					if p.record_hit(bid):
						p.consume()


## Move the boss toward center, apply contact damage, and fire summons on cue.
func _update_boss(delta: float) -> void:
	if not _boss.alive:
		return
	_boss.move_toward_point(_center, delta)
	if CombatMath.circles_overlap(_boss.position, _boss.radius, _hero.position, _hero.radius):
		if _boss.update_contact_timer(delta):
			_spawn_damage_number(_hero.position, _boss.contact_damage, DMG_CONTACT)
			_hero.take_damage(_boss.contact_damage)
	if _boss.update_summon(delta):
		_spawn_boss_summons()


## Spawn m2_boss_summon_count adds on a ring around the boss, scaled through the
## same floor/modifier path as a normal-wave enemy.
func _spawn_boss_summons() -> void:
	var count: int = maxi(0, _cfg.m2_boss_summon_count)
	if count <= 0:
		return
	var id: String = _cfg.m2_boss_summon_archetype
	if not EnemyRegistry.has(id):
		return
	var data: EnemyData = EnemyRegistry.get_data(id)
	var spec: Dictionary = _scaled_spec(data, _wave_index)
	var summon_radius: float = _boss.radius + _cfg.m1_enemy_radius * 4.0
	for i: int in range(count):
		var angle: float = TAU * float(i) / float(count)
		var at: Vector2 = _boss.position + Vector2(cos(angle), sin(angle)) * summon_radius
		_spawn_enemy(spec, at)


## Boss died: tally it as a kill and lifesteal off it like any enemy.
func _on_boss_killed() -> void:
	_register_kill(_boss.source_data)


func _update_enemies(delta: float) -> void:
	for e: Enemy in _enemies:
		if not e.alive:
			continue
		e.move_toward_point(_center, delta)
		if CombatMath.circles_overlap(e.position, e.radius, _hero.position, _hero.radius):
			if e.update_contact_timer(delta):
				_spawn_damage_number(_hero.position, e.contact_damage, DMG_CONTACT)
				_hero.take_damage(e.contact_damage)


func _update_fx(delta: float) -> void:
	for d: DamageNumber in _fx:
		if d.alive:
			d.tick(delta)


func _on_enemy_killed(e: Enemy) -> void:
	# e.alive is already false. Route through the shared kill path so lifesteal
	# applies identically to projectile and Nova kills.
	_register_kill(e.source_data)


## Single kill path: emit enemy_killed (the controller tallies run gold off this)
## and apply lifesteal when the hero has it. Used by EVERY kill (enemy/boss,
## projectile/Nova).
func _register_kill(source_data: EnemyData) -> void:
	EventBus.enemy_killed.emit(source_data, _wave_index)
	if _lifesteal > 0:
		_hero.heal(_lifesteal)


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
