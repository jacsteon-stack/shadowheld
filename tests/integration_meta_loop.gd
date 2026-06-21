## Meta-loop headless integration — the M3a exit-criteria proxy.
##
## ONE persistent test save root across all phases (so the reload assert is real).
##   A) Death run on a known meta build: hero effective() reflects the permanent
##      layer (stronger than a zero baseline); the run grants Essence on DEATH
##      (>0) == EssenceReward formula over the run's tallies x the build find-mult;
##      the wallet ESSENCE balance rose by exactly that grant; essence_lifetime
##      accumulated it.
##   B) Spend: MetaUpgrades.buy + CurrencyWallet.try_spend on `vitality` lowers the
##      Essence balance by the cost, raises the saved level, and persists across a
##      SaveSystem.save() + fresh load_game() (reload).
##   C) Next run on the reloaded (stronger) build: effective() max_hp is STRICTLY
##      higher than phase A's run -> "the next run is measurably stronger."
## Exits non-zero on any failure.
##
## Run with:  godot --headless --path . --script tests/integration_meta_loop.gd
extends SceneTree

enum Phase { A_SETUP, A_RUN, A_VERIFY, B_BUY, B_VERIFY, C_SETUP, C_RUN, C_VERIFY, DONE }

const TICK: float = 0.05
const MAX_TICKS: int = 200000
const SEED_VALUE: int = 4242

## Loaded at RUNTIME (M1 deferred-load lesson): RunController + the M3a classes
## reference autoload globals as bare identifiers, unresolved when a `--script`
## SceneTree file is first compiled at startup.
const RUN_CONTROLLER_PATH: String = "res://scripts/gameplay/run_controller.gd"
const META_UPGRADES_PATH: String = "res://scripts/gameplay/meta/meta_upgrades.gd"
const ESSENCE_REWARD_PATH: String = "res://scripts/gameplay/meta/essence_reward.gd"

## A known non-uniform meta build. vitality drives max_hp (the cross-phase strict
## stronger assert), attunement drives the essence find-mult so the formula assert
## is non-trivial (find_mult != 1.0). Power/overcharge fold the other combat fields.
const META_BUILD: Dictionary = {
	"vitality": 4,
	"power": 2,
	"haste": 0,
	"overcharge": 1,
	"attunement": 3,
}

var _phase: int = -1
var _controller: Node = null
var _ticks: int = 0

# Event captures.
var _essence_earned_log: Array[int] = []
var _banked_log: Array = []                 # [amount, died]
var _meta_purchased_log: Array = []         # [track_id, new_level]

# Cross-phase captures.
var _save_root: String = ""
var _essence_before_run: int = 0            # wallet ESSENCE before phase A run end
var _lifetime_before_run: int = 0
var _runA_max_hp: int = -1                  # effective() max_hp on the phase-A build
var _runA_tallies: Dictionary = {}          # {floors,waves,bosses} captured at run end
var _baseline_max_hp: int = -1              # effective() max_hp with NO meta build
var _buy_cost: int = -1
var _essence_after_buy: int = -1
var _vitality_before_buy: int = -1
var _vitality_after_reload: int = -1
var _runC_max_hp: int = -1

var _failures: Array[String] = []


func _process(_delta: float) -> bool:
	var bus: Node = root.get_node_or_null("EventBus")
	if bus == null:
		return false

	if _phase == -1:
		bus.essence_earned.connect(func(a: int) -> void: _essence_earned_log.append(a))
		bus.run_banked.connect(func(a: int, d: bool) -> void: _banked_log.append([a, d]))
		bus.meta_upgrade_purchased.connect(func(id: String, lv: int) -> void: _meta_purchased_log.append([id, lv]))
		# One persistent save root for the WHOLE test (so phase B's reload is real).
		var save: Node = root.get_node("SaveSystem")
		_save_root = "user://test_metaloop_%d/" % Time.get_ticks_usec()
		save.set_save_root_for_tests(_save_root)
		_phase = Phase.A_SETUP

	match _phase:
		Phase.A_SETUP:
			# Start the run with META_BUILD seeded on SaveSystem.current BEFORE the
			# controller's _ready (which applies the permanent layer). Then compute the
			# zero-build baseline using the SAME death config the run uses (so the
			# delta assertion is against the same hp base).
			_start_controller_with_build(META_BUILD, SEED_VALUE)
			_essence_before_run = _essence()
			_lifetime_before_run = int(root.get_node("SaveSystem").current.essence_lifetime)
			# Capture the run's hero effective() max_hp once _ready has applied the
			# permanent layer (run_state exists immediately after add_child).
			_runA_max_hp = _run_effective_max_hp()
			# Baseline: a fresh HeroStatBlock with NO meta layer, same death config.
			_baseline_max_hp = _baseline_effective_max_hp()
			_phase = Phase.A_RUN
		Phase.A_RUN:
			if _drive_until_banked():
				_phase = Phase.A_VERIFY
		Phase.A_VERIFY:
			_capture_runA_tallies()
			_verify_a()
			_teardown_controller()
			_phase = Phase.B_BUY
		Phase.B_BUY:
			_do_buy_and_reload()
			_phase = Phase.B_VERIFY
		Phase.B_VERIFY:
			_verify_b()
			_phase = Phase.C_SETUP
		Phase.C_SETUP:
			# Fresh run; SaveSystem.current already holds the reloaded (stronger)
			# build with vitality +1, so _ready applies it via the production path.
			_essence_earned_log = []
			_banked_log = []
			var reloaded_levels: Dictionary = root.get_node("SaveSystem").current.meta_upgrade_levels
			_start_controller_keeping_save(reloaded_levels, SEED_VALUE)
			_runC_max_hp = _run_effective_max_hp()
			_phase = Phase.C_RUN
		Phase.C_RUN:
			# We only need _ready to have applied the build; one tick is plenty, but
			# drive to death so the run is a real full run (and grants Essence again).
			if _drive_until_banked():
				_phase = Phase.C_VERIFY
		Phase.C_VERIFY:
			_verify_c()
			_teardown_controller()
			_phase = Phase.DONE
		Phase.DONE:
			_finish()
			return true
	return false


# -------- drivers --------

## Drive the live controller to death-bank: never retreat, auto-pick the first
## eligible card whenever the choice overlay opens. The death config one-shots the
## crawling floor enemies (banking waves of gold + Essence credit) but cannot kill
## the boss, which one-shots the hero -> run ends via DEATH with non-zero tallies.
func _drive_until_banked() -> bool:
	for i: int in range(40):
		_controller._physics_process(TICK)
		_auto_pick_card()
		_ticks += 1
		if not _banked_log.is_empty() or _ticks >= MAX_TICKS:
			return true
	return false


func _auto_pick_card() -> void:
	var overlay: Object = _controller.get("choice_card_overlay")
	if overlay == null:
		return
	if overlay.has_method("is_showing") and overlay.is_showing() and overlay.has_method("first_card_id"):
		var id: String = overlay.first_card_id()
		if id != "":
			overlay.card_picked.emit(id)


# -------- captures / helpers --------

func _essence() -> int:
	return root.get_node("CurrencyWallet").get_balance(Enums.CurrencyType.ESSENCE)


## effective() max_hp of a brand-new HeroStatBlock with NO meta layer applied — the
## zero baseline the seeded run must beat.
func _baseline_effective_max_hp() -> int:
	var cfg: BalanceConfig = root.get_node("Balance").config
	var sb := HeroStatBlock.new()
	return int(sb.effective(cfg)["max_hp"])


## effective() max_hp of the live controller's run_state (the permanent layer is
## already folded in by RunController._ready).
func _run_effective_max_hp() -> int:
	var rs: Object = _controller.get("run_state")
	if rs == null:
		return -1
	var cfg: BalanceConfig = root.get_node("Balance").config
	return int(rs.stat_block.effective(cfg)["max_hp"])


func _capture_runA_tallies() -> void:
	var rs: Object = _controller.get("run_state")
	if rs == null:
		return
	_runA_tallies = {
		"floors": int(rs.get("floors_cleared")),
		"waves": int(rs.get("waves_cleared")),
		"bosses": int(rs.get("bosses_killed")),
	}


# -------- lifecycle --------

## Set the meta build on a FRESH save (load_game on the shared root), then start a
## controller so its _ready applies the build via the production path (§6).
func _start_controller_with_build(build: Dictionary, seed_value: int) -> void:
	var balance: Node = root.get_node("Balance")
	balance.set_config_for_tests(_death_config())
	var save: Node = root.get_node("SaveSystem")
	save.load_game()                                  # fresh SaveData on the shared root
	save.current.meta_upgrade_levels = build.duplicate(true)
	_spawn_controller(seed_value)


## Start a controller WITHOUT reloading the save (phase C: SaveSystem.current
## already holds the reloaded build). `levels` is read for nothing here beyond a
## guard — the controller reads SaveSystem.current itself.
func _start_controller_keeping_save(levels: Dictionary, seed_value: int) -> void:
	root.get_node("Balance").set_config_for_tests(_death_config())
	if levels.is_empty():
		_assert(false, "phase C: reloaded meta_upgrade_levels unexpectedly empty")
	_spawn_controller(seed_value)


func _spawn_controller(seed_value: int) -> void:
	_ticks = 0
	var controller_script: GDScript = load(RUN_CONTROLLER_PATH)
	_controller = controller_script.new()
	_controller.set("injected_seed", seed_value)
	root.add_child(_controller)


func _teardown_controller() -> void:
	if _controller != null:
		_controller.queue_free()
		_controller = null


## Buy `vitality` once through the SAME path the MetaUpgradeScreen uses: cost via
## MetaUpgrades.cost, spend via CurrencyWallet.try_spend, level via the pure
## MetaUpgrades.buy, persist via SaveSystem.save(), then a FRESH load_game() proves
## the level survived a reload. Emits meta_upgrade_purchased.
func _do_buy_and_reload() -> void:
	var meta: GDScript = load(META_UPGRADES_PATH)
	var save: Node = root.get_node("SaveSystem")
	var cfg: BalanceConfig = root.get_node("Balance").config
	var levels: Dictionary = save.current.meta_upgrade_levels
	_vitality_before_buy = meta.level_of(levels, "vitality")
	_buy_cost = meta.cost("vitality", _vitality_before_buy, cfg)
	var wallet: Node = root.get_node("CurrencyWallet")
	var ok: bool = meta.can_buy(levels, "vitality", wallet.get_balance(Enums.CurrencyType.ESSENCE), cfg)
	if not ok:
		_assert(false, "phase B: expected can_buy(vitality) true (balance=%d cost=%d)" % [_essence(), _buy_cost])
		return
	var spent: bool = wallet.try_spend(Enums.CurrencyType.ESSENCE, _buy_cost)
	if not spent:
		_assert(false, "phase B: try_spend ESSENCE %d failed (balance=%d)" % [_buy_cost, _essence()])
		return
	save.current.meta_upgrade_levels = meta.buy(levels, "vitality", cfg)
	_essence_after_buy = _essence()
	root.get_node("EventBus").meta_upgrade_purchased.emit("vitality", meta.level_of(save.current.meta_upgrade_levels, "vitality"))
	save.save()
	# Reload from disk into a fresh SaveData on the SAME root -> proves persistence.
	save.load_game()
	_vitality_after_reload = meta.level_of(save.current.meta_upgrade_levels, "vitality")


# -------- verifiers --------

func _verify_a() -> void:
	# (1) Permanent layer reflected in the run's effective() — stronger than zero.
	_assert(_baseline_max_hp > 0, "captured zero-build baseline max_hp (=%d)" % _baseline_max_hp)
	_assert(_runA_max_hp > _baseline_max_hp,
		"meta build raised run effective() max_hp above baseline (run=%d, baseline=%d)" % [_runA_max_hp, _baseline_max_hp])
	# vitality 4 * m3_meta_hp_step(10) = +40 over baseline, exactly.
	var cfg: BalanceConfig = root.get_node("Balance").config
	_assert(_runA_max_hp == _baseline_max_hp + META_BUILD["vitality"] * cfg.m3_meta_hp_step,
		"max_hp delta == vitality*hp_step (delta=%d, expected=%d)" % [_runA_max_hp - _baseline_max_hp, META_BUILD["vitality"] * cfg.m3_meta_hp_step])

	# (2) Run ended via DEATH and granted Essence > 0.
	_assert(_banked_log.size() == 1, "exactly one run_banked, got %s" % str(_banked_log))
	if _banked_log.size() == 1:
		_assert(_banked_log[0][1] == true, "run ended via DEATH (died==true), got %s" % str(_banked_log[0][1]))
	_assert(_essence_earned_log.size() == 1, "exactly one essence_earned, got %s" % str(_essence_earned_log))
	var granted: int = _essence_earned_log[0] if _essence_earned_log.size() == 1 else -1
	_assert(granted > 0, "Essence granted on DEATH is > 0 (granted=%d)" % granted)

	# (2b) The grant equals the frozen EssenceReward formula over the run's tallies
	# x the build's find-mult — recomputed independently here.
	var reward: GDScript = load(ESSENCE_REWARD_PATH)
	var meta: GDScript = load(META_UPGRADES_PATH)
	var find_mult: float = meta.essence_find_mult(META_BUILD, cfg)
	var expected_essence: int = reward.essence_for_run(
		int(_runA_tallies.get("floors", 0)),
		int(_runA_tallies.get("waves", 0)),
		int(_runA_tallies.get("bosses", 0)),
		find_mult, cfg)
	_assert(granted == expected_essence,
		"grant == EssenceReward formula (granted=%d, expected=%d, tallies=%s, find_mult=%.3f)" % [granted, expected_essence, str(_runA_tallies), find_mult])
	# Find-mult is actually engaged (attunement 3 -> != 1.0), so the assert isn't vacuous.
	_assert(find_mult > 1.0, "attunement engaged the find-mult (=%.3f > 1.0)" % find_mult)

	# (3) The wallet ESSENCE balance rose by exactly the grant; lifetime accumulated it.
	_assert(_essence() == _essence_before_run + granted,
		"wallet ESSENCE rose by the grant (delta=%d, granted=%d)" % [_essence() - _essence_before_run, granted])
	var lifetime: int = int(root.get_node("SaveSystem").current.essence_lifetime)
	_assert(lifetime == _lifetime_before_run + granted,
		"essence_lifetime accumulated the grant (delta=%d, granted=%d)" % [lifetime - _lifetime_before_run, granted])


func _verify_b() -> void:
	_assert(_buy_cost > 0, "buy cost is positive (=%d)" % _buy_cost)
	# Spend lowered the Essence balance by exactly the cost.
	_assert(_essence_after_buy == (_essence_before_run + _essence_earned_log_total()) - _buy_cost,
		"try_spend lowered ESSENCE by the cost (after_buy=%d, cost=%d)" % [_essence_after_buy, _buy_cost])
	# Level rose by 1 and persisted across the reload.
	_assert(_vitality_after_reload == _vitality_before_buy + 1,
		"vitality level rose by 1 and persisted across reload (before=%d, after_reload=%d)" % [_vitality_before_buy, _vitality_after_reload])
	# The purchase signal fired with the new level.
	_assert(_meta_purchased_log.size() == 1, "exactly one meta_upgrade_purchased, got %s" % str(_meta_purchased_log))
	if _meta_purchased_log.size() == 1:
		_assert(_meta_purchased_log[0][0] == "vitality", "purchased track id == vitality, got %s" % str(_meta_purchased_log[0][0]))
		_assert(_meta_purchased_log[0][1] == _vitality_before_buy + 1,
			"purchased new_level == before+1 (got %d)" % int(_meta_purchased_log[0][1]))


func _verify_c() -> void:
	# The reloaded (stronger) build makes the NEXT run measurably stronger: one more
	# vitality level -> exactly +m3_meta_hp_step max_hp over phase A's run.
	var cfg: BalanceConfig = root.get_node("Balance").config
	_assert(_runC_max_hp > _runA_max_hp,
		"next run effective() max_hp strictly stronger (runC=%d > runA=%d)" % [_runC_max_hp, _runA_max_hp])
	_assert(_runC_max_hp == _runA_max_hp + cfg.m3_meta_hp_step,
		"next-run max_hp delta == one vitality step (delta=%d, step=%d)" % [_runC_max_hp - _runA_max_hp, cfg.m3_meta_hp_step])
	# The second run also granted Essence (>0) — meta loop is self-sustaining.
	_assert(_essence_earned_log.size() == 1 and _essence_earned_log[0] > 0,
		"phase-C run also granted Essence > 0 (log=%s)" % str(_essence_earned_log))


## Phase-A wallet credit total (the single grant). Helper so _verify_b's arithmetic
## reads the post-A balance without re-reading the wallet (already moved by the buy).
func _essence_earned_log_total() -> int:
	# _essence_earned_log was reset at C_SETUP, but _verify_b runs BEFORE that, so it
	# still holds phase A's single grant here.
	var total: int = 0
	for v: int in _essence_earned_log:
		total += v
	return total


# -------- config --------

## Death config: the hero one-shots the crawling floor enemies (so waves clear and
## Essence/gold accrue), but the wave-10 boss has an unkillable HP pool and one-shots
## the hero -> the run ends via DEATH with real, non-zero tallies. Mirrors
## integration_run_loop.gd's _death_config so the meta-loop proof uses the same
## battle-tested winnable-then-lethal shape.
func _death_config() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.gold_cap = 1_000_000_000
	c.essence_cap = 1_000_000_000
	c.m1_hero_max_hp = 1000
	c.m1_hero_damage = 100000
	c.m1_hero_fire_interval = 0.05
	c.m1_projectile_speed = 320.0
	c.m1_enemy_speed_px_per_unit = 1.0
	c.m1_enemy_contact_interval = 0.05
	c.m1_base_enemy_count = 2
	c.m1_enemy_count_step = 0
	c.m1_spawn_interval = 0.05
	c.m1_validate()
	c.m2_waves_per_floor = 10
	c.m2_mods_per_floor_min = 0
	c.m2_mods_per_floor_max = 0
	c.m2_boss_base_hp = 1_000_000_000
	c.m2_boss_contact_damage = 100000
	c.m2_boss_move_speed_units = 1000.0
	c.m2_boss_summon_count = 0
	c.m2_card_draw_count = 3
	c.m2_death_bank_fraction = 0.5
	c.m2_validate()
	# High base essence so a 9-wave death run earns enough to afford a vitality buy
	# at level 4 (cost 131). With base=200, 9 waves, attunement find_mult=1.15:
	# raw = 200+9 = 209, granted = floor(209*1.15) = 240 >= 131.
	c.m3_essence_base = 200
	c.m3_validate()
	return c


# -------- finish --------

func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("FAIL  %s" % msg)
	else:
		print("ok    %s" % msg)


func _finish() -> void:
	var save: Node = root.get_node("SaveSystem")
	save.clear_save_root_for_tests()
	if _failures.is_empty():
		print("\nMeta-loop integration OK.")
		quit(0)
	else:
		print("\n%d failure(s)." % _failures.size())
		quit(1)
