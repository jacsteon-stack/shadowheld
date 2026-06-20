## Full-run headless integration — the M2 exit-criteria proxy. Three sub-runs,
## each a fresh RunController:
##   A) Continue path: clear floor 1 (10 waves, mixed archetypes, card picks after
##      waves 5 & 10, boss spawns + summons), boss dies -> floor_cleared; Continue
##      -> floor 2 enemies have higher HP than floor 1 (scaling assert). Card picks
##      change the hero's effective() stats.
##   B) Retreat path: clear floor 1, Retreat -> banks 100% (run_banked amount ==
##      pool, wallet GOLD delta == pool).
##   C) Death path: hero dies mid-floor -> banks 50% (floor of pool * 0.5).
## Exits non-zero on any failure.
##
## Run with:  godot --headless --path . --script tests/integration_run_loop.gd
extends SceneTree

enum Phase { A_SETUP, A_RUN, A_VERIFY, B_SETUP, B_RUN, B_VERIFY, C_SETUP, C_RUN, C_VERIFY, DONE }

const TICK: float = 0.05
const MAX_TICKS: int = 200000
const SEED_VALUE: int = 1337

## Loaded at RUNTIME (see integration_combat.gd / M1 Task 16): RunController and
## the M2 classes reference autoload globals as bare identifiers, unresolved when a
## `--script` SceneTree file is first compiled at startup.
const RUN_CONTROLLER_PATH: String = "res://scripts/gameplay/run_controller.gd"
const FLOOR_GENERATOR_PATH: String = "res://scripts/gameplay/floor_generator.gd"
const FLOOR_SCALING_PATH: String = "res://scripts/gameplay/combat/floor_scaling.gd"
const ENEMY_REGISTRY_PATH: String = "res://scripts/gameplay/enemy_registry.gd"

var _phase: int = -1
var _controller: Node = null
var _ticks: int = 0

# Event captures (reset per sub-run via _reset_logs()).
var _floor_started_log: Array = []      # [floor_number, modifiers]
var _floor_cleared_log: Array[int] = []
var _wave_started_log: Array = []       # [wave, total]
var _card_chosen_log: Array[String] = []
var _boss_spawned_log: Array[int] = []
var _run_gold_log: Array[int] = []
var _banked_log: Array = []             # [amount, died]
var _killed_archetypes: Dictionary = {} # archetype id -> true (mixed-archetype proof)

# Card-effect proof (sub-run A). Capture the WHOLE effective() dict around the
# first pick, not just damage: only 1 of the 8 cards moves `damage`, but every
# card moves SOME effective() field, so a full-dict compare is seed-independent.
var _hero_eff_before_card: Dictionary = {}
var _hero_eff_after_card: Dictionary = {}
var _card_pick_count: int = 0
# Live-cadence proof: the HUD owns the nova cooldown gate; quick_nova must shorten it.
var _hud_nova_cd_before: float = -1.0
var _hud_nova_cd_after: float = -1.0

# Cross-run captures.
var _floor1_sample_hp: int = -1
var _floor2_sample_hp: int = -1
var _wallet_before: int = 0
var _failures: Array[String] = []


func _process(_delta: float) -> bool:
	var bus: Node = root.get_node_or_null("EventBus")
	if bus == null:
		return false

	if _phase == -1:
		bus.floor_started.connect(func(f: int, m: PackedStringArray) -> void: _floor_started_log.append([f, m]))
		bus.floor_cleared.connect(func(f: int) -> void: _floor_cleared_log.append(f))
		bus.wave_started.connect(func(w: int, t: int) -> void: _wave_started_log.append([w, t]))
		bus.card_chosen.connect(func(id: String) -> void: _card_chosen_log.append(id))
		bus.boss_spawned.connect(func(mx: int) -> void: _boss_spawned_log.append(mx))
		bus.run_gold_changed.connect(func(p: int) -> void: _run_gold_log.append(p))
		bus.run_banked.connect(func(a: int, d: bool) -> void: _banked_log.append([a, d]))
		bus.enemy_killed.connect(_on_enemy_killed)
		_phase = Phase.A_SETUP

	match _phase:
		Phase.A_SETUP:
			_reset_logs()
			_start_controller(_run_config(), SEED_VALUE)
			_phase = Phase.A_RUN
		Phase.A_RUN:
			if _drive_continue_then_stop_on_floor2():
				_phase = Phase.A_VERIFY
		Phase.A_VERIFY:
			_verify_a()
			_teardown()
			_phase = Phase.B_SETUP
		Phase.B_SETUP:
			_reset_logs()
			# Capture the wallet baseline AFTER _start_controller: it calls
			# load_game() on a fresh save root, and the wallet is a pure view over
			# SaveSystem.current, so the baseline is only valid post-load.
			_start_controller(_run_config(), SEED_VALUE)
			_wallet_before = _gold()
			_phase = Phase.B_RUN
		Phase.B_RUN:
			if _drive_until_banked(true):   # true => retreat at floor end
				_phase = Phase.B_VERIFY
		Phase.B_VERIFY:
			_verify_b()
			_teardown()
			_phase = Phase.C_SETUP
		Phase.C_SETUP:
			_reset_logs()
			# Wallet baseline AFTER _start_controller (see B_SETUP): without this the
			# baseline would carry sub-run B's banked gold while load_game() resets the
			# view to 0, producing a spurious negative delta.
			_start_controller(_death_config(), SEED_VALUE)
			_wallet_before = _gold()
			_phase = Phase.C_RUN
		Phase.C_RUN:
			if _drive_until_banked(false):  # false => never retreat; hero will die
				_phase = Phase.C_VERIFY
		Phase.C_VERIFY:
			_verify_c()
			_teardown()
			_phase = Phase.DONE
		Phase.DONE:
			_finish()
			return true
	return false


# -------- drivers --------

## Drive sub-run A: auto-pick the first card whenever a choice overlay opens,
## capturing the hero's effective damage immediately before and after the FIRST
## pick (proves the card changed the hero). Press Continue at the first floor end,
## then run far enough into floor 2 to sample a floor-2 enemy's HP. Returns true
## when floor 2 has started and a floor-2 enemy HP has been sampled.
func _drive_continue_then_stop_on_floor2() -> bool:
	for i: int in range(40):
		_controller._physics_process(TICK)
		_auto_pick_card_capturing()
		_auto_continue_once()
		_sample_floor_hp()
		_ticks += 1
		if _floor2_sample_hp >= 0 or _ticks >= MAX_TICKS:
			return true
	return false


## Drive sub-runs B/C: auto-pick cards. If `retreat_at_floor_end`, press Retreat
## when the floor-end overlay appears; otherwise never retreat (sub-run C's death
## config kills the hero first). Returns true once run_banked has fired.
func _drive_until_banked(retreat_at_floor_end: bool) -> bool:
	for i: int in range(40):
		_controller._physics_process(TICK)
		_auto_pick_card_capturing()
		if retreat_at_floor_end:
			_auto_retreat_once()
		_ticks += 1
		if not _banked_log.is_empty() or _ticks >= MAX_TICKS:
			return true
	return false


func _overlay(name: String) -> Object:
	var o: Object = _controller.get(name)
	return o


func _auto_pick_card_capturing() -> void:
	var overlay: Object = _overlay("choice_card_overlay")
	if overlay == null:
		return
	if overlay.has_method("is_showing") and overlay.is_showing() and overlay.has_method("first_card_id"):
		var id: String = overlay.first_card_id()
		if id == "":
			return
		# FIRST pick: force quick_nova so we prove END TO END that the upgrade
		# shortens the LIVE nova cooldown (card -> RunController -> HUD gate), not
		# just the stat-block fold. Also capture the hero's full effective() dict
		# around the pick (it must change — quick_nova moves nova_cooldown).
		if _card_pick_count == 0:
			id = "quick_nova"
			_hero_eff_before_card = _hero_effective()
			_hud_nova_cd_before = _hud_nova_cooldown()
		overlay.card_picked.emit(id)
		_card_pick_count += 1
		if _card_pick_count == 1:
			_hero_eff_after_card = _hero_effective()
			_hud_nova_cd_after = _hud_nova_cooldown()


func _auto_continue_once() -> void:
	var overlay: Object = _overlay("floor_end_overlay")
	if overlay == null:
		return
	if overlay.has_method("is_showing_continue_retreat") and overlay.is_showing_continue_retreat():
		overlay.continue_pressed.emit()


func _auto_retreat_once() -> void:
	var overlay: Object = _overlay("floor_end_overlay")
	if overlay == null:
		return
	if overlay.has_method("is_showing_continue_retreat") and overlay.is_showing_continue_retreat():
		overlay.retreat_pressed.emit()


## Once floor 2 has started, compute a representative floor-2 enemy HP via the
## pure FloorScaling helper using the same generated plan, and compare it to the
## floor-1 sample. We read the controller's RunState seed to reproduce the plan.
func _sample_floor_hp() -> void:
	var started_floors: Array[int] = []
	for entry: Array in _floor_started_log:
		started_floors.append(entry[0])
	if _floor1_sample_hp < 0 and started_floors.has(1):
		_floor1_sample_hp = _sample_hp_for_floor(1)
	if _floor2_sample_hp < 0 and started_floors.has(2):
		_floor2_sample_hp = _sample_hp_for_floor(2)


## Reproduce floor `floor_n`'s plan deterministically and return the scaled HP of
## the first archetype in its wave 1, so floor-1 vs floor-2 is an apples-to-apples
## comparison of the SAME archetype path. Uses the injected seed.
func _sample_hp_for_floor(floor_n: int) -> int:
	var cfg: BalanceConfig = root.get_node("Balance").config
	var gen: GDScript = load(FLOOR_GENERATOR_PATH)
	var scaling: GDScript = load(FLOOR_SCALING_PATH)
	var registry: GDScript = load(ENEMY_REGISTRY_PATH)
	var rng: RandomNumberGenerator = gen.make_rng(SEED_VALUE, floor_n)
	var plan: Dictionary = gen.generate(floor_n, rng, cfg)
	var wave1: Array = plan["waves"][0]
	if wave1.is_empty():
		return -1
	var comp: Dictionary = wave1[0]
	var arch_id: String = comp["archetype_id"]
	var base_hp: int = registry.get_data(arch_id).base_hp
	return scaling.enemy_hp(base_hp, 1, floor_n, cfg.m1_enemy_hp_growth, cfg.m2_floor_hp_growth)


# -------- captures --------

func _on_enemy_killed(data: EnemyData, _wave_n: int) -> void:
	if data != null and data.id != "":
		_killed_archetypes[data.id] = true


## The live nova cooldown the HUD gate enforces (RunController syncs this from the
## hero's effective() after every card pick). -1.0 if the HUD seam is missing.
func _hud_nova_cooldown() -> float:
	var hud: Object = _controller.get("_hud")
	if hud == null or not hud.has_method("nova_cooldown_seconds"):
		return -1.0
	return hud.nova_cooldown_seconds()


func _hero_effective() -> Dictionary:
	# RunController exposes the live RunState; recompute effective() so the assert
	# reads the same path the arena re-seeds the hero from.
	var rs: Object = _controller.get("run_state")
	if rs == null:
		return {}
	var cfg: BalanceConfig = root.get_node("Balance").config
	return rs.stat_block.effective(cfg)


## True when any effective() field differs (engine-agnostic value compare, not
## reliant on Dictionary == semantics). Both dicts share the same fixed key set.
func _effective_changed(before: Dictionary, after: Dictionary) -> bool:
	if before.size() != after.size():
		return true
	for k: Variant in before.keys():
		if not after.has(k) or after[k] != before[k]:
			return true
	return false


# -------- lifecycle --------

func _reset_logs() -> void:
	_floor_started_log = []
	_floor_cleared_log = []
	_wave_started_log = []
	_card_chosen_log = []
	_boss_spawned_log = []
	_run_gold_log = []
	_banked_log = []
	_killed_archetypes = {}
	_card_pick_count = 0
	_hero_eff_before_card = {}
	_hero_eff_after_card = {}
	_hud_nova_cd_before = -1.0
	_hud_nova_cd_after = -1.0
	_floor1_sample_hp = -1
	_floor2_sample_hp = -1
	_ticks = 0


func _start_controller(cfg: BalanceConfig, seed_value: int) -> void:
	var balance: Node = root.get_node("Balance")
	balance.set_config_for_tests(cfg)
	var save: Node = root.get_node("SaveSystem")
	save.set_save_root_for_tests("user://test_runloop_%d/" % Time.get_ticks_usec())
	save.load_game()

	var controller_script: GDScript = load(RUN_CONTROLLER_PATH)
	_controller = controller_script.new()
	# Inject a deterministic seed BEFORE _ready builds the run. RunController reads
	# an exported/overridable seed if present, else its RunState default; we set the
	# field the contract exposes for tests.
	_controller.set("injected_seed", seed_value)
	root.add_child(_controller)


func _teardown() -> void:
	if _controller != null:
		_controller.queue_free()
		_controller = null
	var save: Node = root.get_node("SaveSystem")
	save.clear_save_root_for_tests()


func _gold() -> int:
	return root.get_node("CurrencyWallet").get_balance(Enums.CurrencyType.GOLD)


# -------- configs --------

## Base run config: floor 1 is winnable fast (overpowered hero, crawling enemies),
## 10 waves so the wave-5 and wave-10 card beats both fire, a tiny boss that still
## spawns + summons so those signals are observable.
func _run_config() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.gold_cap = 1_000_000_000
	c.m1_hero_max_hp = 100000
	c.m1_hero_damage = 100000
	c.m1_hero_fire_interval = 0.05
	c.m1_projectile_speed = 320.0
	c.m1_enemy_speed_px_per_unit = 1.0   # crawl: hero never takes lethal damage
	c.m1_base_enemy_count = 2
	c.m1_enemy_count_step = 0
	c.m1_spawn_interval = 0.05
	c.m1_validate()
	c.m2_waves_per_floor = 10
	c.m2_floor_count_add = 0
	c.m2_mods_per_floor_min = 1
	c.m2_mods_per_floor_max = 2
	c.m2_boss_base_hp = 1                 # boss dies in one shot
	c.m2_boss_summon_interval = 0.1       # summon fires almost immediately so adds appear
	c.m2_boss_summon_telegraph = 0.05
	c.m2_boss_summon_count = 2
	c.m2_card_draw_count = 3
	c.m2_validate()
	return c


## Death config: the hero one-shots the crawling floor enemies and banks waves 1-9
## of gold, then reaches the wave-10 boss — which has an unkillable HP pool and a
## one-shot contact hit — and dies there. So the run ends via DEATH (50% bank) with
## a NON-ZERO pool, exercising the halving for real. (The earlier draft killed the
## hero before any kill, so pool==0 and floor(0*0.5)==0 held for ANY fraction —
## a vacuous assertion; whole-branch review caught it.)
func _death_config() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.gold_cap = 1_000_000_000
	c.m1_hero_max_hp = 1000               # survives the crawling floor enemies...
	c.m1_hero_damage = 100000            # ...and one-shots them (banks their gold)
	c.m1_hero_fire_interval = 0.05
	c.m1_projectile_speed = 320.0
	c.m1_enemy_speed_px_per_unit = 1.0   # crawl: floor waves 1-9 clear cleanly
	c.m1_enemy_contact_interval = 0.05
	c.m1_base_enemy_count = 2
	c.m1_enemy_count_step = 0
	c.m1_spawn_interval = 0.05
	c.m1_validate()
	c.m2_waves_per_floor = 10
	c.m2_mods_per_floor_min = 0          # no modifiers: clean gold tally (x1.0)
	c.m2_mods_per_floor_max = 0
	c.m2_boss_base_hp = 1_000_000_000    # the hero cannot kill the boss...
	c.m2_boss_contact_damage = 100000   # ...and the boss one-shots the hero
	c.m2_boss_move_speed_units = 1000.0  # boss rushes the center and reaches the hero
	c.m2_boss_summon_count = 0           # no adds to muddy the kill tally
	c.m2_card_draw_count = 3
	c.m2_death_bank_fraction = 0.5
	c.m2_validate()
	return c


# -------- verifiers --------

func _verify_a() -> void:
	# 10 waves of floor 1 all started.
	var floor1_waves: Array[int] = []
	for entry: Array in _wave_started_log:
		if entry[1] == 10:
			floor1_waves.append(entry[0])
	for w: int in range(1, 11):
		_assert(floor1_waves.has(w), "floor 1 wave %d started" % w)

	# Mixed archetypes appeared (at least 2 distinct non-boss ids killed).
	var distinct: int = 0
	for id: String in _killed_archetypes.keys():
		if id != "boss":
			distinct += 1
	_assert(distinct >= 2, "mixed archetypes present (distinct killed=%d, ids=%s)" % [distinct, str(_killed_archetypes.keys())])

	# Card pick offered after wave 5 and after wave 10 (>= 2 picks recorded).
	_assert(_card_chosen_log.size() >= 2, "card chosen after wave 5 AND wave 10 (picks=%d)" % _card_chosen_log.size())

	# The chosen card changed the hero's effective() (first pick moved SOME field).
	_assert(not _hero_eff_before_card.is_empty() and not _hero_eff_after_card.is_empty(), "captured hero effective() around first card pick")
	_assert(_effective_changed(_hero_eff_before_card, _hero_eff_after_card),
		"card pick changed hero effective() (before=%s after=%s)" % [str(_hero_eff_before_card), str(_hero_eff_after_card)])

	# The forced quick_nova pick shortened the LIVE nova cooldown the HUD gate
	# enforces — proves card -> RunController._sync_hud_nova_cooldown -> HUD, not
	# just the stat-block fold (which no runtime consumer read before this fix).
	_assert(_hud_nova_cd_before > 0.0 and _hud_nova_cd_after > 0.0, "captured live HUD nova cooldown around first pick")
	_assert(_hud_nova_cd_after < _hud_nova_cd_before,
		"quick_nova shortened the live nova cooldown (%.2f -> %.2f)" % [_hud_nova_cd_before, _hud_nova_cd_after])

	# Boss spawned and the floor cleared.
	_assert(_boss_spawned_log.size() >= 1, "boss_spawned fired (count=%d)" % _boss_spawned_log.size())
	_assert(_floor_cleared_log.has(1), "floor_cleared(1) fired")

	# Continue advanced to floor 2 and its enemies scale higher.
	var started_floors: Array[int] = []
	for entry: Array in _floor_started_log:
		started_floors.append(entry[0])
	_assert(started_floors.has(2), "Continue advanced to floor 2 (started floors=%s)" % str(started_floors))
	_assert(_floor1_sample_hp > 0 and _floor2_sample_hp > 0, "sampled floor-1 and floor-2 enemy HP")
	_assert(_floor2_sample_hp > _floor1_sample_hp,
		"floor 2 enemies have higher HP (floor1=%d, floor2=%d)" % [_floor1_sample_hp, _floor2_sample_hp])


func _verify_b() -> void:
	var pool_peak: int = 0
	for v: int in _run_gold_log:
		pool_peak = maxi(pool_peak, v)
	_assert(pool_peak > 0, "retreat run accrued gold to the pool (peak=%d)" % pool_peak)
	_assert(_banked_log.size() == 1, "exactly one run_banked on retreat, got %s" % str(_banked_log))
	if _banked_log.size() == 1:
		var amount: int = _banked_log[0][0]
		var died: bool = _banked_log[0][1]
		_assert(died == false, "retreat: died==false, got %s" % str(died))
		_assert(amount == pool_peak, "retreat banks 100%% of pool (banked=%d, pool=%d)" % [amount, pool_peak])
		_assert(_gold() == _wallet_before + amount,
			"wallet GOLD delta == pool on retreat (delta=%d, pool=%d)" % [_gold() - _wallet_before, pool_peak])


func _verify_c() -> void:
	var pool_peak: int = 0
	for v: int in _run_gold_log:
		pool_peak = maxi(pool_peak, v)
	# Non-vacuous: the hero must have banked a real pool BEFORE dying, so the 50%
	# halving produces a non-zero result that actually differs from 0% and 100%.
	_assert(pool_peak >= 2, "death run accrued a non-trivial pool before dying (peak=%d)" % pool_peak)
	_assert(_banked_log.size() == 1, "exactly one run_banked on death, got %s" % str(_banked_log))
	if _banked_log.size() == 1:
		var amount: int = _banked_log[0][0]
		var died: bool = _banked_log[0][1]
		_assert(died == true, "death: died==true, got %s" % str(died))
		var expected: int = int(floor(float(pool_peak) * 0.5))
		_assert(expected > 0 and expected < pool_peak,
			"death-bank is a real halving, distinct from 0%% and 100%% (expected=%d, pool=%d)" % [expected, pool_peak])
		_assert(amount == expected, "death banks 50%% of pool (banked=%d, expected=%d, pool=%d)" % [amount, expected, pool_peak])
		_assert(_gold() == _wallet_before + amount,
			"wallet GOLD delta == 50%% bank on death (delta=%d, expected=%d)" % [_gold() - _wallet_before, expected])


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("FAIL  %s" % msg)
	else:
		print("ok    %s" % msg)


func _finish() -> void:
	if _failures.is_empty():
		print("\nRun-loop integration OK.")
		quit(0)
	else:
		print("\n%d failure(s)." % _failures.size())
		quit(1)
