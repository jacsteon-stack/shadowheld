## Headless economy integration for the M2 run-pool model. Drives a real
## RunController through a deterministic single-floor config and verifies:
##   - kills accrue gold to the RUN POOL (run_gold_changed fires, value rises),
##   - the persistent wallet does NOT move during the fight,
##   - on run end the wallet moves exactly once, by the banked amount.
## Exits non-zero on any failure.
##
## Run with:  godot --headless --path . --script tests/integration_combat.gd
extends SceneTree

enum Phase { SETUP, RUN, VERIFY, DONE }

const TICK: float = 0.05
const MAX_TICKS: int = 40000

## Loaded at RUNTIME (not preload / not a class global) on purpose: RunController
## and the classes it pulls in reference autoload globals (EventBus, Balance,
## CurrencyWallet) as bare identifiers, which are NOT registered when a `--script`
## SceneTree file is first compiled at startup. Deferring the load until we are
## well into the running tree lets them resolve. (M1 Task 16 lesson, carried.)
const RUN_CONTROLLER_PATH: String = "res://scripts/gameplay/run_controller.gd"

var _phase: int = -1
var _controller: Node = null
var _ticks: int = 0

var _run_gold_log: Array[int] = []        # every run_gold_changed value
var _banked_log: Array = []               # [amount, died] from run_banked
var _ended_log: Array = []                # died from run_ended
var _wallet_during_run: int = 0           # wallet snapshot taken mid-run
var _wallet_captured: bool = false        # has the mid-run wallet snapshot been taken?
var _wallet_at_run_start: int = 0
var _failures: Array[String] = []


func _process(_delta: float) -> bool:
	var bus: Node = root.get_node_or_null("EventBus")
	if bus == null:
		return false   # autoloads not attached yet

	if _phase == -1:
		bus.run_gold_changed.connect(func(pool: int) -> void: _run_gold_log.append(pool))
		bus.run_banked.connect(func(amount: int, died: bool) -> void: _banked_log.append([amount, died]))
		bus.run_ended.connect(func(died: bool) -> void: _ended_log.append(died))
		_phase = Phase.SETUP

	match _phase:
		Phase.SETUP:
			_start_controller(_one_floor_config())
			_wallet_at_run_start = _gold()
			_phase = Phase.RUN
		Phase.RUN:
			if _drive():
				_phase = Phase.VERIFY
		Phase.VERIFY:
			_verify()
			_phase = Phase.DONE
		Phase.DONE:
			_finish()
			return true
	return false


## Tick the controller (via its _physics_process) until the run banks or we hit
## the cap. We snapshot the wallet the first time gold has accrued to the pool so
## we can prove the wallet did NOT move during the fight. Returns true when the
## run has ended (run_banked fired). The retreat is auto-driven once the floor-end
## overlay appears (see _maybe_retreat).
func _drive() -> bool:
	for i: int in range(40):
		_controller._physics_process(TICK)
		_maybe_pick_card()
		# Snapshot the wallet the first time gold has accrued to the pool, BEFORE
		# any retreat/bank, to prove the wallet stays put during the fight. The
		# wallet is legitimately 0 mid-run, so a dedicated flag (not a 0 sentinel)
		# captures exactly once and never re-reads the post-bank value.
		if not _wallet_captured and not _run_gold_log.is_empty() and _run_gold_log[-1] > 0:
			_wallet_during_run = _gold()
			_wallet_captured = true
		_maybe_retreat()
		_ticks += 1
		if not _banked_log.is_empty() or _ticks >= MAX_TICKS:
			return true
	return false


## Auto-pick the first offered card so the run can progress past the card beats.
## The floor-end Continue/Retreat overlay only appears AFTER the post-boss card
## pick (wave 10 / final wave) resolves, so without this the run stalls in
## CARD_PICK and never banks.
func _maybe_pick_card() -> void:
	if not _banked_log.is_empty():
		return
	var overlay: Object = _controller.get("choice_card_overlay")
	if overlay == null:
		return
	if overlay.has_method("is_showing") and overlay.is_showing() and overlay.has_method("first_card_id"):
		var id: String = overlay.first_card_id()
		if id != "":
			overlay.card_picked.emit(id)


## When the floor-end overlay is showing Continue/Retreat, press Retreat so the
## run banks 100% and ends. Tolerates the overlay not existing yet.
func _maybe_retreat() -> void:
	if not _banked_log.is_empty():
		return
	var overlay: Object = _controller.get("floor_end_overlay") if _controller.has_method("get") else null
	if overlay == null:
		return
	if overlay.has_method("is_showing_continue_retreat") and overlay.is_showing_continue_retreat():
		overlay.retreat_pressed.emit()


func _start_controller(cfg: BalanceConfig) -> void:
	var balance: Node = root.get_node("Balance")
	balance.set_config_for_tests(cfg)
	var save: Node = root.get_node("SaveSystem")
	save.set_save_root_for_tests("user://test_combat_%d/" % Time.get_ticks_usec())
	save.load_game()

	var controller_script: GDScript = load(RUN_CONTROLLER_PATH)
	_controller = controller_script.new()
	root.add_child(_controller)
	_ticks = 0


func _teardown() -> void:
	if _controller != null:
		_controller.queue_free()
		_controller = null
	var save: Node = root.get_node("SaveSystem")
	save.clear_save_root_for_tests()


func _gold() -> int:
	return root.get_node("CurrencyWallet").get_balance(Enums.CurrencyType.GOLD)


## A config that makes ONE floor trivially winnable and fast: an overpowered hero
## one-shots everything, enemies crawl, few waves' worth of enemies, tiny boss.
func _one_floor_config() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.gold_cap = 1_000_000_000
	c.m1_hero_max_hp = 100000
	c.m1_hero_damage = 100000
	c.m1_hero_fire_interval = 0.05
	c.m1_projectile_speed = 320.0       # 16px/tick < hit window; never tunnels (M1 lesson)
	c.m1_enemy_speed_px_per_unit = 1.0  # crawl: never reach the hero
	c.m1_base_enemy_count = 2
	c.m1_enemy_count_step = 0
	c.m1_spawn_interval = 0.05
	c.m1_validate()
	c.m2_waves_per_floor = 3            # boss is the last of 3 => quick run
	c.m2_floor_count_add = 0
	c.m2_mods_per_floor_min = 0         # no modifiers: keep gold tally clean (×1.0)
	c.m2_mods_per_floor_max = 0
	c.m2_boss_base_hp = 1               # boss dies to one shot
	c.m2_boss_summon_count = 0          # no adds to chase
	c.m2_card_draw_count = 1
	c.m2_validate()
	return c


func _verify() -> void:
	# Gold accrued to the run pool during the fight.
	_assert(not _run_gold_log.is_empty(), "run pool received at least one run_gold_changed")
	var pool_peak: int = 0
	for v: int in _run_gold_log:
		pool_peak = maxi(pool_peak, v)
	_assert(pool_peak > 0, "run pool rose above 0 (peak=%d)" % pool_peak)

	# Wallet did NOT move while the run was in progress.
	_assert(_wallet_during_run == _wallet_at_run_start,
		"wallet unchanged during run (start=%d, mid-run=%d)" % [_wallet_at_run_start, _wallet_during_run])

	# Run banked exactly once, on retreat (died == false), banking 100% of the pool.
	_assert(_banked_log.size() == 1, "exactly one run_banked, got %s" % str(_banked_log))
	if _banked_log.size() == 1:
		var amount: int = _banked_log[0][0]
		var died: bool = _banked_log[0][1]
		_assert(died == false, "retreat banks with died==false, got %s" % str(died))
		_assert(amount == pool_peak, "retreat banks 100%% of pool (banked=%d, pool=%d)" % [amount, pool_peak])
		# Wallet moved exactly by the banked amount, only at end.
		_assert(_gold() == _wallet_at_run_start + amount,
			"wallet credited by banked amount (now=%d, expected=%d)" % [_gold(), _wallet_at_run_start + amount])

	_assert(_ended_log.size() == 1 and _ended_log[0] == false,
		"run_ended(false) fired once on retreat, got %s" % str(_ended_log))

	_teardown()


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("FAIL  %s" % msg)
	else:
		print("ok    %s" % msg)


func _finish() -> void:
	if _failures.is_empty():
		print("\nCombat (run-pool) integration OK.")
		quit(0)
	else:
		print("\n%d failure(s)." % _failures.size())
		quit(1)
