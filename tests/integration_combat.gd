## Headless combat integration. Verifies the win path (clear 5 waves) and the
## lose path (hero dies), each with an injected config so the result is
## deterministic. Exits non-zero on any failure.
##
## Run with:  godot --headless --path . --script tests/integration_combat.gd
extends SceneTree

enum Phase { SETUP_WIN, RUN_WIN, SETUP_LOSE, RUN_LOSE, DONE }

const TICK: float = 0.1
const MAX_TICKS: int = 6000

## Loaded at runtime (not as a `CombatArena` global / preload) on purpose: the
## arena script references the EventBus autoload as a global identifier, which is
## not yet registered when a `--script` SceneTree file is first compiled at
## startup. Deferring the load to _start_arena() (well into the running tree)
## lets it compile with the autoloads present. (See Task 16 / Task 11 review.)
const COMBAT_ARENA_PATH: String = "res://scripts/gameplay/combat_arena.gd"

var _phase: int = -1
var _arena = null
var _ticks: int = 0
var _ended: Array = []          # collected run_ended(died) values
var _gold_start: int = 0
var _failures: Array[String] = []


func _process(_delta: float) -> bool:
	var bus: Node = root.get_node_or_null("EventBus")
	if bus == null:
		return false   # autoloads not attached yet

	if _phase == -1:
		bus.run_ended.connect(func(died: bool) -> void: _ended.append(died))
		_phase = Phase.SETUP_WIN

	match _phase:
		Phase.SETUP_WIN:
			_start_arena(_win_config())
			_gold_start = _gold()
			_phase = Phase.RUN_WIN
		Phase.RUN_WIN:
			if _drive():
				_assert(_ended.size() == 1, "win: exactly one run_ended, got %s" % str(_ended))
				_assert(_ended.size() == 1 and _ended[0] == false, "win: run_ended(false) expected, got %s" % str(_ended))
				_assert(_gold() > _gold_start, "win: gold should rise (%d -> %d)" % [_gold_start, _gold()])
				_teardown()
				_phase = Phase.SETUP_LOSE
		Phase.SETUP_LOSE:
			_ended = []
			_start_arena(_lose_config())
			_phase = Phase.RUN_LOSE
		Phase.RUN_LOSE:
			if _drive():
				_assert(_ended.size() == 1, "lose: exactly one run_ended, got %s" % str(_ended))
				_assert(_ended.size() == 1 and _ended[0] == true, "lose: run_ended(true) expected, got %s" % str(_ended))
				_teardown()
				_phase = Phase.DONE
		Phase.DONE:
			_finish()
			return true
	return false


## Tick the arena until it finishes or we hit the cap. Returns true when settled.
func _drive() -> bool:
	for i: int in range(40):   # 40 ticks/frame = 4s sim per frame
		if _arena.has_method("tick"):
			_arena.tick(TICK)
		_ticks += 1
		if _arena_done() or _ticks >= MAX_TICKS:
			return true
	return false


func _arena_done() -> bool:
	return not _ended.is_empty()


func _start_arena(cfg: BalanceConfig) -> void:
	var balance: Node = root.get_node("Balance")
	balance.set_config_for_tests(cfg)
	var save: Node = root.get_node("SaveSystem")
	save.set_save_root_for_tests("user://test_combat_%d/" % Time.get_ticks_usec())
	save.load_game()

	var enemy: EnemyData = EnemyData.new()
	enemy.id = "it_enemy"
	enemy.base_hp = 20
	enemy.base_damage = 5
	enemy.move_speed = 2.0
	enemy.gold_reward = 1

	var arena_script: GDScript = load(COMBAT_ARENA_PATH)
	_arena = arena_script.new()
	root.add_child(_arena)
	_arena.configure(cfg, enemy, Rect2(Vector2.ZERO, Vector2(1080, 1600)))
	_ticks = 0
	_arena.start()


func _teardown() -> void:
	if _arena != null:
		_arena.queue_free()
		_arena = null
	var save: Node = root.get_node("SaveSystem")
	save.clear_save_root_for_tests()


func _gold() -> int:
	return root.get_node("CurrencyWallet").get_balance(Enums.CurrencyType.GOLD)


func _win_config() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.gold_cap = 1_000_000_000
	c.m1_hero_max_hp = 100000
	c.m1_hero_damage = 100000          # one-shots every enemy
	c.m1_hero_fire_interval = 0.1
	# NOTE: the arena resolves projectile hits by point-sampling circle overlap
	# once per tick (no swept collision — that is the spec's manual-collision
	# design). At TICK=0.1 the projectile advances speed*0.1 px per sample, so the
	# speed must keep that step BELOW the ~40px (proj_radius+enemy_radius)*2 hit
	# window or the shot tunnels past the enemy and never lands (the plan's
	# original 100000.0 "instant" value does exactly that, failing the win path).
	# 320 px/s -> 32 px/tick < 40 px window -> a sample is guaranteed inside the
	# enemy on the approach. (Task 11 review finding.)
	c.m1_projectile_speed = 320.0
	c.m1_enemy_speed_px_per_unit = 1.0 # crawl: never reach the hero
	c.m1_wave_count = 5
	c.m1_base_enemy_count = 3
	c.m1_enemy_count_step = 1
	c.m1_spawn_interval = 0.1
	c.m1_inter_wave_delay = 0.2
	c.m1_validate()
	return c


func _lose_config() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.m1_hero_max_hp = 1               # one contact kills
	c.m1_hero_damage = 0               # enemies never die
	c.m1_hero_fire_interval = 0.5
	c.m1_enemy_speed_px_per_unit = 100000.0  # reach the hero immediately
	c.m1_enemy_contact_interval = 0.1
	c.m1_wave_count = 5
	c.m1_base_enemy_count = 3
	c.m1_enemy_count_step = 1
	c.m1_spawn_interval = 0.1
	c.m1_inter_wave_delay = 0.2
	c.m1_validate()
	return c


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("FAIL  %s" % msg)
	else:
		print("ok    %s" % msg)


func _finish() -> void:
	if _failures.is_empty():
		print("\nCombat integration OK.")
		quit(0)
	else:
		print("\n%d failure(s)." % _failures.size())
		quit(1)
