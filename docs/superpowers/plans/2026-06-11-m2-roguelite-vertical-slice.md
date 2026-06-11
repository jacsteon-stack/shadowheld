# M2 — Roguelite Vertical Slice — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the single-fight M1 arena into an endless roguelite run loop — 10-wave floors with mixed enemy archetypes and 1–2 modifiers, a Summon boss on wave 10, pick-1-of-3 upgrade cards at waves 5 & 10, and a gold-only run pool that banks 100% on retreat / 50% on death.

**Architecture:** Keep M1's proven `CombatArena` tick-sim as the per-floor fight engine (made config-driven), and add a run-level state machine in `RunController` plus pure, headlessly-tested helpers for every new numeric rule (floor generation/scaling, cards, hero stat layer, modifiers, boss timing, banking). EventBus stays the only cross-system channel; entities stay pooled.

**Tech Stack:** Godot 4.6.3 stable, GDScript (strict typing, TAB indent), custom headless test runner (`tests/test_runner.tscn`) + SceneTree integration scripts.

**Spec:** `docs/superpowers/specs/2026-06-11-m2-roguelite-vertical-slice-design.md`

---

## Conventions (apply to EVERY task)
- TAB indent, strict static typing, one `class_name` per file. Commit each new script WITH its `.gd.uid` sidecar (`git add foo.gd foo.gd.uid`).
- A brand-new `class_name` script won't resolve until `godot --headless --path . --import` runs once (regenerates the class cache). **Never** use `--check-only` (it HANGS on this 4.6.x build). Never commit `.godot/`, `builds/`, or `.claude/`.
- Unit run: `godot --headless --path . tests/test_runner.tscn` → expect `Failures: 0`. Integration: `godot --headless --path . --script tests/<file>.gd` → exit 0 (append `-- <arg>` for args).
- Autoload access inside a SceneTree/integration test: `Engine.get_main_loop().root.get_node("EventBus")` (also `Balance`, `SaveSystem`, `CurrencyWallet`, `SceneRouter`).
- Conventional Commits (`feat(...)`, `test(...)`, `docs(...)`).

## Frozen cross-task shapes (do not drift — the whole plan depends on these)
- `HeroStatBlock.effective(cfg) -> Dictionary` keys/types: `{ "max_hp":int, "damage":int, "fire_interval":float, "nova_damage":int, "nova_cooldown":float, "lifesteal_per_kill":int, "projectile_count":int, "pierce_count":int }`.
- `FloorGenerator.generate(floor_n, rng, cfg) -> Dictionary` FloorPlan: `{ "floor":int, "modifiers":PackedStringArray, "boss_id":"boss", "waves":Array }` — `waves` has `cfg.m2_waves_per_floor` entries; entries `0..n-2` are `Array` of `{ "archetype_id":String, "count":int }` (ids `swarmer`/`runner`/`brute`); the LAST entry is the boss sentinel `{ "boss": true }`.
- 7 new EventBus signals: `floor_started(floor_number:int, modifiers:PackedStringArray)`, `floor_cleared(floor_number:int)`, `boss_spawned(max_hp:int)`, `boss_health_changed(current:int, max:int)`, `card_chosen(card_id:String)`, `run_gold_changed(run_pool:int)`, `run_banked(amount:int, died:bool)`.

## Phase map (build order; see spec §21)
1. **Foundations** (Tasks 1–6): EventBus signals, BalanceConfig `m2_*`, RunEconomy, HeroStatBlock, CardPool, FloorModifiers.
2. **Floors** (Tasks 7–9): FloorScaling, archetype `.tres` + EnemyRegistry, FloorGenerator.
3. **Entities** (Tasks 10–13): Projectile pierce, Hero apply_stats/heal, BossSummonTimer, Boss.
4. **Arena** (Tasks 14–18): rewrite `CombatArena` to the controller-driven API (multi-archetype, modifier-scaled, multishot/pierce, boss + summon, nova/lifesteal).
5. **Controller & UI** (Tasks 19–26): RunState, drop wallet auto-credit, overlays, HUD extensions, RunController state machine.
6. **Integration & docs** (Tasks 27–31): rewrite/extend integration tests, full run-loop proof, suite registration, session notes.

---


The `scripts/gameplay/cards` directory doesn't exist yet (expected). I have all the API details I need. Now I'll write the six tasks following the M1 plan format precisely.

### Task 1: EventBus M2 roguelite signals

**Files:**
- Modify: `scripts/core/event_bus.gd`
- Test: `tests/test_m2_signals.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_m2_signals.gd`:

```gdscript
## EventBus — M2 roguelite signals exist and carry the right args.
extends TestCase

var _bus: Node
var _log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_log = []


func test_floor_started_signal_exists() -> void:
	assert_true(_bus.has_signal("floor_started"))


func test_floor_cleared_signal_exists() -> void:
	assert_true(_bus.has_signal("floor_cleared"))


func test_boss_spawned_signal_exists() -> void:
	assert_true(_bus.has_signal("boss_spawned"))


func test_boss_health_changed_signal_exists() -> void:
	assert_true(_bus.has_signal("boss_health_changed"))


func test_card_chosen_signal_exists() -> void:
	assert_true(_bus.has_signal("card_chosen"))


func test_run_gold_changed_signal_exists() -> void:
	assert_true(_bus.has_signal("run_gold_changed"))


func test_run_banked_signal_exists() -> void:
	assert_true(_bus.has_signal("run_banked"))


func test_floor_started_emits_number_and_modifiers() -> void:
	var cb := func(n: int, mods: PackedStringArray) -> void: _log.append([n, mods])
	_bus.floor_started.connect(cb)
	_bus.floor_started.emit(2, PackedStringArray(["frenzy", "horde"]))
	_bus.floor_started.disconnect(cb)
	assert_eq(1, _log.size())
	assert_eq(2, _log[0][0])
	assert_eq(PackedStringArray(["frenzy", "horde"]), _log[0][1])


func test_floor_cleared_emits_number() -> void:
	var cb := func(n: int) -> void: _log.append(n)
	_bus.floor_cleared.connect(cb)
	_bus.floor_cleared.emit(3)
	_bus.floor_cleared.disconnect(cb)
	assert_eq([3], _log)


func test_boss_spawned_emits_max_hp() -> void:
	var cb := func(mx: int) -> void: _log.append(mx)
	_bus.boss_spawned.connect(cb)
	_bus.boss_spawned.emit(800)
	_bus.boss_spawned.disconnect(cb)
	assert_eq([800], _log)


func test_boss_health_changed_emits_current_and_max() -> void:
	var cb := func(cur: int, mx: int) -> void: _log.append([cur, mx])
	_bus.boss_health_changed.connect(cb)
	_bus.boss_health_changed.emit(640, 800)
	_bus.boss_health_changed.disconnect(cb)
	assert_eq([[640, 800]], _log)


func test_card_chosen_emits_id() -> void:
	var cb := func(id: String) -> void: _log.append(id)
	_bus.card_chosen.connect(cb)
	_bus.card_chosen.emit("honed_edge")
	_bus.card_chosen.disconnect(cb)
	assert_eq(["honed_edge"], _log)


func test_run_gold_changed_emits_pool() -> void:
	var cb := func(pool: int) -> void: _log.append(pool)
	_bus.run_gold_changed.connect(cb)
	_bus.run_gold_changed.emit(42)
	_bus.run_gold_changed.disconnect(cb)
	assert_eq([42], _log)


func test_run_banked_emits_amount_and_died() -> void:
	var cb := func(amount: int, died: bool) -> void: _log.append([amount, died])
	_bus.run_banked.connect(cb)
	_bus.run_banked.emit(50, true)
	_bus.run_banked.disconnect(cb)
	assert_eq([[50, true]], _log)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `test_floor_started_signal_exists` etc. fail (the 7 signals are not defined; `_bus.has_signal(...)` returns false and the `.connect` lines error on unknown signals).

- [ ] **Step 3: Add the signals**

In `scripts/core/event_bus.gd`, after the existing `scene_transition_requested` signal (the last line of the file), add:

```gdscript

## Floor lifecycle (M2). `modifiers` are the rolled FloorModifiers ids for the HUD banner.
signal floor_started(floor_number: int, modifiers: PackedStringArray)
signal floor_cleared(floor_number: int)

## Boss lifecycle (M2). Drives the HUD boss HP bar.
signal boss_spawned(max_hp: int)
signal boss_health_changed(current: int, max: int)

## Upgrade-card pick (M2).
signal card_chosen(card_id: String)

## Run-gold pool changed (M2). Drives the HUD gold ticker (at-risk pool, not the wallet).
signal run_gold_changed(run_pool: int)

## Emitted once at run end, just before run_ended, after banking into the wallet.
signal run_banked(amount: int, died: bool)
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_m2_signals` shows 14 PASS lines, `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/event_bus.gd tests/test_m2_signals.gd
git commit -m "feat(core): add 7 M2 roguelite EventBus signals"
```

---

### Task 2: BalanceConfig M2 roguelite knobs

**Files:**
- Modify: `scripts/core/balance_config.gd`
- Modify: `assets/config/balance_config.tres`
- Test: `tests/test_balance_config_m2.gd`

> The new fields are `@export` with defaults, so the existing `.tres` keeps loading; this task also authors the `m2_*` keys into `balance_config.tres` so the shipped resource carries the tuning explicitly.

- [ ] **Step 1: Write the failing test**

Create `tests/test_balance_config_m2.gd`:

```gdscript
## BalanceConfig — M2 roguelite fields exist with sane defaults and clamp.
extends TestCase


func test_m2_defaults_present() -> void:
	var cfg := BalanceConfig.new()
	assert_eq(10, cfg.m2_waves_per_floor)
	assert_eq(1.15, cfg.m2_floor_hp_growth)
	assert_eq(1.10, cfg.m2_floor_damage_growth)
	assert_eq(0, cfg.m2_floor_count_add)
	assert_eq(1, cfg.m2_mods_per_floor_min)
	assert_eq(2, cfg.m2_mods_per_floor_max)
	assert_eq(1.25, cfg.m2_mod_frenzy_speed_mult)
	assert_eq(1.30, cfg.m2_mod_toughened_hp_mult)
	assert_eq(1, cfg.m2_mod_horde_count_add)
	assert_eq(1.30, cfg.m2_mod_savage_contact_mult)
	assert_eq(1.50, cfg.m2_mod_bounty_gold_mult)
	assert_eq(800, cfg.m2_boss_base_hp)
	assert_eq(15, cfg.m2_boss_contact_damage)
	assert_eq(0.6, cfg.m2_boss_move_speed_units)
	assert_eq(40.0, cfg.m2_boss_radius)
	assert_eq(6.0, cfg.m2_boss_summon_interval)
	assert_eq(1.0, cfg.m2_boss_summon_telegraph)
	assert_eq(4, cfg.m2_boss_summon_count)
	assert_eq("runner", cfg.m2_boss_summon_archetype)
	assert_eq(3, cfg.m2_card_draw_count)
	assert_eq(0.20, cfg.m2_card_damage_mult_step)
	assert_eq(0.15, cfg.m2_card_fire_rate_step)
	assert_eq(25, cfg.m2_card_max_hp_step)
	assert_eq(0.30, cfg.m2_card_nova_damage_step)
	assert_eq(0.85, cfg.m2_card_nova_cd_mult)
	assert_eq(2, cfg.m2_card_siphon_heal)
	assert_eq(3, cfg.m2_card_split_cap)
	assert_eq(3, cfg.m2_card_pierce_cap)
	assert_eq(12.0, cfg.m2_multishot_spread_deg)
	assert_eq(0.5, cfg.m2_death_bank_fraction)


func test_m2_validate_clamps_growths_to_one() -> void:
	var cfg := BalanceConfig.new()
	cfg.m2_floor_hp_growth = 0.5
	cfg.m2_floor_damage_growth = 0.0
	cfg.m2_mod_frenzy_speed_mult = 0.1
	cfg.m2_mod_toughened_hp_mult = 0.9
	cfg.m2_mod_savage_contact_mult = -1.0
	cfg.m2_mod_bounty_gold_mult = 0.2
	cfg.m2_validate()
	assert_true(cfg.m2_floor_hp_growth >= 1.0)
	assert_true(cfg.m2_floor_damage_growth >= 1.0)
	assert_true(cfg.m2_mod_frenzy_speed_mult >= 1.0)
	assert_true(cfg.m2_mod_toughened_hp_mult >= 1.0)
	assert_true(cfg.m2_mod_savage_contact_mult >= 1.0)
	assert_true(cfg.m2_mod_bounty_gold_mult >= 1.0)


func test_m2_validate_clamps_nova_cd_mult_into_unit_interval() -> void:
	var cfg := BalanceConfig.new()
	cfg.m2_card_nova_cd_mult = 0.0
	cfg.m2_validate()
	assert_true(cfg.m2_card_nova_cd_mult > 0.0 and cfg.m2_card_nova_cd_mult <= 1.0)
	cfg.m2_card_nova_cd_mult = 5.0
	cfg.m2_validate()
	assert_true(cfg.m2_card_nova_cd_mult <= 1.0)


func test_m2_validate_clamps_bank_fraction() -> void:
	var cfg := BalanceConfig.new()
	cfg.m2_death_bank_fraction = 2.0
	cfg.m2_validate()
	assert_eq(1.0, cfg.m2_death_bank_fraction)
	cfg.m2_death_bank_fraction = -1.0
	cfg.m2_validate()
	assert_eq(0.0, cfg.m2_death_bank_fraction)


func test_m2_validate_clamps_counts_and_mods_range() -> void:
	var cfg := BalanceConfig.new()
	cfg.m2_waves_per_floor = 1
	cfg.m2_mods_per_floor_min = -3
	cfg.m2_mods_per_floor_max = -10
	cfg.m2_card_draw_count = 0
	cfg.m2_card_split_cap = 0
	cfg.m2_card_pierce_cap = -2
	cfg.m2_boss_base_hp = 0
	cfg.m2_boss_summon_count = -5
	cfg.m2_validate()
	assert_true(cfg.m2_waves_per_floor >= 2)
	assert_true(cfg.m2_mods_per_floor_min >= 0)
	assert_true(cfg.m2_mods_per_floor_max >= cfg.m2_mods_per_floor_min)
	assert_true(cfg.m2_card_draw_count >= 1)
	assert_true(cfg.m2_card_split_cap >= 1)
	assert_true(cfg.m2_card_pierce_cap >= 0)
	assert_true(cfg.m2_boss_base_hp >= 1)
	assert_true(cfg.m2_boss_summon_count >= 0)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `m2_waves_per_floor` etc. are unknown properties; the suite parse-errors on `test_balance_config_m2`.

- [ ] **Step 3: Add the fields + clamps**

In `scripts/core/balance_config.gd`, after the M1 combat `@export` block (after the `m1_spawn_radius_factor` line, before `func _validate()`), add:

```gdscript

# -------- M2 roguelite (spec §13; first-pass, all tunable) --------

@export var m2_waves_per_floor: int = 10
@export_range(1.0, 4.0, 0.01) var m2_floor_hp_growth: float = 1.15
@export_range(1.0, 4.0, 0.01) var m2_floor_damage_growth: float = 1.10
@export var m2_floor_count_add: int = 0

@export var m2_mods_per_floor_min: int = 1
@export var m2_mods_per_floor_max: int = 2

@export_range(1.0, 4.0, 0.01) var m2_mod_frenzy_speed_mult: float = 1.25
@export_range(1.0, 4.0, 0.01) var m2_mod_toughened_hp_mult: float = 1.30
@export var m2_mod_horde_count_add: int = 1
@export_range(1.0, 4.0, 0.01) var m2_mod_savage_contact_mult: float = 1.30
@export_range(1.0, 4.0, 0.01) var m2_mod_bounty_gold_mult: float = 1.50

@export var m2_boss_base_hp: int = 800
@export var m2_boss_contact_damage: int = 15
@export var m2_boss_move_speed_units: float = 0.6
@export var m2_boss_radius: float = 40.0
@export_range(0.5, 60.0, 0.5) var m2_boss_summon_interval: float = 6.0
@export_range(0.0, 10.0, 0.1) var m2_boss_summon_telegraph: float = 1.0
@export var m2_boss_summon_count: int = 4
@export var m2_boss_summon_archetype: String = "runner"

@export var m2_card_draw_count: int = 3
@export_range(0.0, 2.0, 0.01) var m2_card_damage_mult_step: float = 0.20
@export_range(0.0, 2.0, 0.01) var m2_card_fire_rate_step: float = 0.15
@export var m2_card_max_hp_step: int = 25
@export_range(0.0, 2.0, 0.01) var m2_card_nova_damage_step: float = 0.30
@export_range(0.05, 1.0, 0.01) var m2_card_nova_cd_mult: float = 0.85
@export var m2_card_siphon_heal: int = 2
@export var m2_card_split_cap: int = 3
@export var m2_card_pierce_cap: int = 3
@export_range(0.0, 90.0, 1.0) var m2_multishot_spread_deg: float = 12.0

@export_range(0.0, 1.0, 0.01) var m2_death_bank_fraction: float = 0.5
```

Then add an `m2_validate()` method (kept separate from `_validate()` and `m1_validate()`) after the existing `m1_validate()`:

```gdscript

## Clamp M2 roguelite knobs after deserialisation / test mutation.
func m2_validate() -> void:
	m2_waves_per_floor = maxi(2, m2_waves_per_floor)
	m2_floor_hp_growth = maxf(1.0, m2_floor_hp_growth)
	m2_floor_damage_growth = maxf(1.0, m2_floor_damage_growth)
	m2_floor_count_add = maxi(0, m2_floor_count_add)

	m2_mods_per_floor_min = maxi(0, m2_mods_per_floor_min)
	m2_mods_per_floor_max = maxi(m2_mods_per_floor_min, m2_mods_per_floor_max)

	m2_mod_frenzy_speed_mult = maxf(1.0, m2_mod_frenzy_speed_mult)
	m2_mod_toughened_hp_mult = maxf(1.0, m2_mod_toughened_hp_mult)
	m2_mod_horde_count_add = maxi(0, m2_mod_horde_count_add)
	m2_mod_savage_contact_mult = maxf(1.0, m2_mod_savage_contact_mult)
	m2_mod_bounty_gold_mult = maxf(1.0, m2_mod_bounty_gold_mult)

	m2_boss_base_hp = maxi(1, m2_boss_base_hp)
	m2_boss_contact_damage = maxi(0, m2_boss_contact_damage)
	m2_boss_move_speed_units = maxf(0.0, m2_boss_move_speed_units)
	m2_boss_radius = maxf(1.0, m2_boss_radius)
	m2_boss_summon_interval = maxf(0.5, m2_boss_summon_interval)
	m2_boss_summon_telegraph = clampf(m2_boss_summon_telegraph, 0.0, m2_boss_summon_interval)
	m2_boss_summon_count = maxi(0, m2_boss_summon_count)

	m2_card_draw_count = maxi(1, m2_card_draw_count)
	m2_card_damage_mult_step = maxf(0.0, m2_card_damage_mult_step)
	m2_card_fire_rate_step = maxf(0.0, m2_card_fire_rate_step)
	m2_card_max_hp_step = maxi(0, m2_card_max_hp_step)
	m2_card_nova_damage_step = maxf(0.0, m2_card_nova_damage_step)
	m2_card_nova_cd_mult = clampf(m2_card_nova_cd_mult, 0.01, 1.0)
	m2_card_siphon_heal = maxi(0, m2_card_siphon_heal)
	m2_card_split_cap = maxi(1, m2_card_split_cap)
	m2_card_pierce_cap = maxi(0, m2_card_pierce_cap)
	m2_multishot_spread_deg = maxf(0.0, m2_multishot_spread_deg)

	m2_death_bank_fraction = clampf(m2_death_bank_fraction, 0.0, 1.0)
```

Then author the defaults into the `.tres`. **Append** the `m2_*` keys below to the existing `[resource]` block of `assets/config/balance_config.tres` — do NOT replace the file or remove any existing `m1_*` / economy keys. (Those keys carry the authored M0/M1 tuning; dropping them silently reverts that tuning to the script defaults.) Read the current file first, then add these lines at the end of its `[resource]` block (leave `load_steps`, the `ext_resource`, and every existing key untouched):

```
m2_waves_per_floor = 10
m2_floor_hp_growth = 1.15
m2_floor_damage_growth = 1.1
m2_floor_count_add = 0
m2_mods_per_floor_min = 1
m2_mods_per_floor_max = 2
m2_mod_frenzy_speed_mult = 1.25
m2_mod_toughened_hp_mult = 1.3
m2_mod_horde_count_add = 1
m2_mod_savage_contact_mult = 1.3
m2_mod_bounty_gold_mult = 1.5
m2_boss_base_hp = 800
m2_boss_contact_damage = 15
m2_boss_move_speed_units = 0.6
m2_boss_radius = 40.0
m2_boss_summon_interval = 6.0
m2_boss_summon_telegraph = 1.0
m2_boss_summon_count = 4
m2_boss_summon_archetype = "runner"
m2_card_draw_count = 3
m2_card_damage_mult_step = 0.2
m2_card_fire_rate_step = 0.15
m2_card_max_hp_step = 25
m2_card_nova_damage_step = 0.3
m2_card_nova_cd_mult = 0.85
m2_card_siphon_heal = 2
m2_card_split_cap = 3
m2_card_pierce_cap = 3
m2_multishot_spread_deg = 12.0
m2_death_bank_fraction = 0.5
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_balance_config_m2` shows 5 PASS lines; `Failures: 0`. (All other suites, including `test_balance_config_m1`, still pass.)

- [ ] **Step 5: Commit**

```bash
git add scripts/core/balance_config.gd assets/config/balance_config.tres tests/test_balance_config_m2.gd
git commit -m "feat(core): add M2 roguelite tuning knobs to BalanceConfig + .tres"
```

---

### Task 3: RunEconomy banking helper

**Files:**
- Create: `scripts/gameplay/run_economy.gd`
- Test: `tests/test_run_economy.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_run_economy.gd`:

```gdscript
## RunEconomy — pure run-pool banking math (Retreat 100% / Death 50%).
extends TestCase


func test_full_fraction_banks_everything() -> void:
	assert_eq(120, RunEconomy.bank_amount(120, 1.0))


func test_half_fraction_floors() -> void:
	# 121 * 0.5 = 60.5 -> floor 60
	assert_eq(60, RunEconomy.bank_amount(121, 0.5))


func test_half_of_even_pool() -> void:
	assert_eq(50, RunEconomy.bank_amount(100, 0.5))


func test_zero_pool_banks_zero() -> void:
	assert_eq(0, RunEconomy.bank_amount(0, 1.0))
	assert_eq(0, RunEconomy.bank_amount(0, 0.5))


func test_negative_pool_guarded_to_zero() -> void:
	assert_eq(0, RunEconomy.bank_amount(-500, 1.0))


func test_fraction_above_one_clamps_to_one() -> void:
	assert_eq(100, RunEconomy.bank_amount(100, 2.0))


func test_negative_fraction_clamps_to_zero() -> void:
	assert_eq(0, RunEconomy.bank_amount(100, -1.0))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `RunEconomy` is an unresolved identifier (suite parse error on `test_run_economy`).

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/run_economy.gd`:

```gdscript
## Pure run-pool banking math. The headline 100% (Retreat) / 50% (Death) split
## is a one-liner, but it is unit-pinned because the rule is a milestone exit
## criterion. No engine state — every method is static and headlessly testable.
class_name RunEconomy
extends RefCounted


## Banked gold = floor(max(0, run_gold) * clamp(fraction, 0, 1)), never negative.
static func bank_amount(run_gold: int, fraction: float) -> int:
	return maxi(0, int(floor(float(maxi(0, run_gold)) * clampf(fraction, 0.0, 1.0))))
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_run_economy` shows 7 PASS lines; `Failures: 0`.

> Note: this is a brand-new `class_name` script. If the suite reports `RunEconomy` unresolved even after creating the file, run `godot --headless --path . --import` once (regenerates `.godot/global_script_class_cache.cfg`) then re-run the suite. Never use `--check-only` (hangs on this 4.6.x build).

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/run_economy.gd scripts/gameplay/run_economy.gd.uid tests/test_run_economy.gd
git commit -m "feat(economy): add RunEconomy bank_amount helper"
```

---

### Task 4: HeroStatBlock card-stack stat layer

**Files:**
- Create: `scripts/gameplay/cards/hero_stat_block.gd`
- Test: `tests/test_hero_stat_block.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_hero_stat_block.gd`:

```gdscript
## HeroStatBlock — accumulates card stacks and computes effective hero stats off
## the M1 base knobs. Pure RefCounted; no scene tree.
extends TestCase


func _cfg() -> BalanceConfig:
	# Predictable base: M1 defaults are the design baseline.
	var cfg := BalanceConfig.new()
	cfg.m1_hero_max_hp = 100
	cfg.m1_hero_damage = 12
	cfg.m1_hero_fire_interval = 0.6
	cfg.m1_nova_damage = 40
	cfg.m1_nova_cooldown = 6.0
	return cfg


func test_neutral_block_equals_base_stats() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	var eff: Dictionary = sb.effective(cfg)
	assert_eq(100, eff["max_hp"])
	assert_eq(12, eff["damage"])
	assert_eq(0.6, eff["fire_interval"])
	assert_eq(40, eff["nova_damage"])
	assert_eq(6.0, eff["nova_cooldown"])
	assert_eq(0, eff["lifesteal_per_kill"])
	assert_eq(1, eff["projectile_count"])
	assert_eq(0, eff["pierce_count"])


func test_damage_mult_raises_damage() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.damage_mult = 1.2
	# round(12 * 1.2) = round(14.4) = 14
	assert_eq(14, sb.effective(cfg)["damage"])


func test_fire_rate_mult_lowers_interval() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.fire_rate_mult = 1.5
	# 0.6 / 1.5 = 0.4
	assert_eq(0.4, sb.effective(cfg)["fire_interval"])


func test_max_hp_add_raises_max() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.max_hp_add = 25
	assert_eq(125, sb.effective(cfg)["max_hp"])


func test_nova_damage_mult_raises_nova_damage() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.nova_damage_mult = 1.3
	# round(40 * 1.3) = 52
	assert_eq(52, sb.effective(cfg)["nova_damage"])


func test_nova_cooldown_mult_lowers_cooldown() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.nova_cooldown_mult = 0.85
	# 6.0 * 0.85 = 5.1
	assert_true(absf(sb.effective(cfg)["nova_cooldown"] - 5.1) < 0.0001)


func test_lifesteal_projectile_and_pierce_pass_through() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.lifesteal_per_kill = 4
	sb.projectile_count = 3
	sb.pierce_count = 2
	var eff: Dictionary = sb.effective(cfg)
	assert_eq(4, eff["lifesteal_per_kill"])
	assert_eq(3, eff["projectile_count"])
	assert_eq(2, eff["pierce_count"])


func test_honed_edge_stacks_three_times() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	# Three honed_edge picks: +0.20 each -> 1.60.
	sb.damage_mult += 0.20
	sb.damage_mult += 0.20
	sb.damage_mult += 0.20
	# round(12 * 1.6) = round(19.2) = 19
	assert_eq(19, sb.effective(cfg)["damage"])


func test_fire_interval_clamps_at_floor() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.fire_rate_mult = 100.0   # 0.6 / 100 = 0.006, below the 0.05 floor
	assert_eq(0.05, sb.effective(cfg)["fire_interval"])


func test_nova_cooldown_clamps_at_floor() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.nova_cooldown_mult = 0.01   # 6.0 * 0.01 = 0.06, below the 0.5 floor
	assert_eq(0.5, sb.effective(cfg)["nova_cooldown"])
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `HeroStatBlock` is an unresolved identifier (suite parse error on `test_hero_stat_block`).

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/cards/hero_stat_block.gd`:

```gdscript
## Accumulated upgrade-card stacks for the hero. `effective(cfg)` folds the
## stacks onto the M1 base knobs to produce the hero's current stats; the Hero
## entity is (re)seeded from this after every card pick. Pure RefCounted — no
## scene tree, so it is headlessly testable.
class_name HeroStatBlock
extends RefCounted

var damage_mult: float = 1.0
var fire_rate_mult: float = 1.0
var max_hp_add: int = 0
var nova_damage_mult: float = 1.0
var nova_cooldown_mult: float = 1.0
var lifesteal_per_kill: int = 0
var projectile_count: int = 1
var pierce_count: int = 0


## Fold the stacks onto the M1 base knobs. Returns a Dictionary with the EXACT
## keys/types the Arena and Hero read.
func effective(cfg: BalanceConfig) -> Dictionary:
	return {
		"max_hp": cfg.m1_hero_max_hp + max_hp_add,
		"damage": int(round(cfg.m1_hero_damage * damage_mult)),
		"fire_interval": maxf(0.05, cfg.m1_hero_fire_interval / fire_rate_mult),
		"nova_damage": int(round(cfg.m1_nova_damage * nova_damage_mult)),
		"nova_cooldown": maxf(0.5, cfg.m1_nova_cooldown * nova_cooldown_mult),
		"lifesteal_per_kill": lifesteal_per_kill,
		"projectile_count": projectile_count,
		"pierce_count": pierce_count,
	}
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_hero_stat_block` shows 10 PASS lines; `Failures: 0`.

> Note: brand-new `class_name`. If the suite reports `HeroStatBlock` unresolved after creating the file, run `godot --headless --path . --import` once then re-run the suite. Never use `--check-only`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/cards/hero_stat_block.gd scripts/gameplay/cards/hero_stat_block.gd.uid tests/test_hero_stat_block.gd
git commit -m "feat(gameplay): add HeroStatBlock card-stack stat layer"
```

---

### Task 5: CardPool catalog & draw/apply

**Files:**
- Create: `scripts/gameplay/cards/card_pool.gd`
- Test: `tests/test_card_pool.gd`

> Depends on `HeroStatBlock` (Task 4) and the `m2_card_*` BalanceConfig knobs (Task 2).

- [ ] **Step 1: Write the failing test**

Create `tests/test_card_pool.gd`:

```gdscript
## CardPool — 8-card catalog: ids/names/descriptions, distinct rng draws
## (respecting caps), and apply mutating the right stat-block field.
extends TestCase


func _cfg() -> BalanceConfig:
	var cfg := BalanceConfig.new()
	cfg.m2_card_draw_count = 3
	cfg.m2_card_damage_mult_step = 0.20
	cfg.m2_card_fire_rate_step = 0.15
	cfg.m2_card_max_hp_step = 25
	cfg.m2_card_nova_damage_step = 0.30
	cfg.m2_card_nova_cd_mult = 0.85
	cfg.m2_card_siphon_heal = 2
	cfg.m2_card_split_cap = 3
	cfg.m2_card_pierce_cap = 3
	return cfg


func _rng(seed_value: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = seed_value
	return r


func test_catalog_has_eight_ids() -> void:
	assert_eq(8, CardPool.all_ids().size())


func test_all_expected_ids_present() -> void:
	var ids: PackedStringArray = CardPool.all_ids()
	for want: String in ["honed_edge", "rapid_fire", "vitality", "overcharge",
			"quick_nova", "siphon", "split_shot", "piercing_shot"]:
		assert_true(ids.has(want), "missing id %s" % want)


func test_display_names() -> void:
	assert_eq("Honed Edge", CardPool.display_name("honed_edge"))
	assert_eq("Rapid Fire", CardPool.display_name("rapid_fire"))
	assert_eq("Vitality", CardPool.display_name("vitality"))
	assert_eq("Overcharge", CardPool.display_name("overcharge"))
	assert_eq("Quick Nova", CardPool.display_name("quick_nova"))
	assert_eq("Siphon", CardPool.display_name("siphon"))
	assert_eq("Split Shot", CardPool.display_name("split_shot"))
	assert_eq("Piercing Shot", CardPool.display_name("piercing_shot"))


func test_description_nonempty_for_every_id() -> void:
	for id: String in CardPool.all_ids():
		assert_true(CardPool.description(id).length() > 0, "empty desc for %s" % id)


func test_draw_returns_n_distinct() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	var drawn: PackedStringArray = CardPool.draw(_rng(1234), 3, sb, cfg)
	assert_eq(3, drawn.size())
	# distinct
	var seen: Dictionary = {}
	for id: String in drawn:
		assert_false(seen.has(id), "duplicate id in draw: %s" % id)
		seen[id] = true


func test_draw_excludes_split_when_at_cap() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.projectile_count = cfg.m2_card_split_cap   # 3 == cap
	# Draw the whole pool (n large): split_shot must be absent.
	var drawn: PackedStringArray = CardPool.draw(_rng(7), 8, sb, cfg)
	assert_false(drawn.has("split_shot"))


func test_draw_excludes_pierce_when_at_cap() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.pierce_count = cfg.m2_card_pierce_cap   # 3 == cap
	var drawn: PackedStringArray = CardPool.draw(_rng(7), 8, sb, cfg)
	assert_false(drawn.has("piercing_shot"))


func test_draw_returns_all_eligible_when_n_exceeds_pool() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	sb.projectile_count = cfg.m2_card_split_cap
	sb.pierce_count = cfg.m2_card_pierce_cap
	# Both mechanic cards capped -> 6 eligible; ask for 100.
	var drawn: PackedStringArray = CardPool.draw(_rng(99), 100, sb, cfg)
	assert_eq(6, drawn.size())


func test_draw_is_deterministic_for_same_seed() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	var a: PackedStringArray = CardPool.draw(_rng(555), 3, sb, cfg)
	var b: PackedStringArray = CardPool.draw(_rng(555), 3, sb, cfg)
	assert_eq(a, b)


func test_apply_honed_edge_raises_damage_mult() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("honed_edge", sb, cfg)
	assert_true(absf(sb.damage_mult - 1.20) < 0.0001)


func test_apply_rapid_fire_raises_fire_rate_mult() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("rapid_fire", sb, cfg)
	assert_true(absf(sb.fire_rate_mult - 1.15) < 0.0001)


func test_apply_vitality_raises_max_hp_add_only() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("vitality", sb, cfg)
	assert_eq(25, sb.max_hp_add)


func test_apply_overcharge_raises_nova_damage_mult() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("overcharge", sb, cfg)
	assert_true(absf(sb.nova_damage_mult - 1.30) < 0.0001)


func test_apply_quick_nova_multiplies_cooldown_mult() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("quick_nova", sb, cfg)
	assert_true(absf(sb.nova_cooldown_mult - 0.85) < 0.0001)


func test_apply_siphon_raises_lifesteal() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("siphon", sb, cfg)
	assert_eq(2, sb.lifesteal_per_kill)


func test_apply_split_shot_increments_and_caps() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("split_shot", sb, cfg)
	assert_eq(2, sb.projectile_count)
	CardPool.apply("split_shot", sb, cfg)
	assert_eq(3, sb.projectile_count)
	CardPool.apply("split_shot", sb, cfg)   # already at cap 3
	assert_eq(3, sb.projectile_count)


func test_apply_piercing_shot_increments_and_caps() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	CardPool.apply("piercing_shot", sb, cfg)
	assert_eq(1, sb.pierce_count)
	CardPool.apply("piercing_shot", sb, cfg)
	CardPool.apply("piercing_shot", sb, cfg)
	assert_eq(3, sb.pierce_count)
	CardPool.apply("piercing_shot", sb, cfg)   # already at cap 3
	assert_eq(3, sb.pierce_count)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `CardPool` is an unresolved identifier (suite parse error on `test_card_pool`).

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/cards/card_pool.gd`:

```gdscript
## The 8-card upgrade catalog. Pure RefCounted: const catalog data, an rng-driven
## distinct draw that respects per-card caps, and an apply() that mutates a
## HeroStatBlock. No scene tree — headlessly testable.
class_name CardPool
extends RefCounted

## Stable ids. Order is the catalog order used as the draw candidate pool.
const IDS: PackedStringArray = PackedStringArray([
	"honed_edge", "rapid_fire", "vitality", "overcharge",
	"quick_nova", "siphon", "split_shot", "piercing_shot",
])

const NAMES: Dictionary = {
	"honed_edge": "Honed Edge",
	"rapid_fire": "Rapid Fire",
	"vitality": "Vitality",
	"overcharge": "Overcharge",
	"quick_nova": "Quick Nova",
	"siphon": "Siphon",
	"split_shot": "Split Shot",
	"piercing_shot": "Piercing Shot",
}

const DESCRIPTIONS: Dictionary = {
	"honed_edge": "+20% damage",
	"rapid_fire": "+15% fire rate",
	"vitality": "+25 max HP (and heal)",
	"overcharge": "+30% Nova damage",
	"quick_nova": "-15% Nova cooldown",
	"siphon": "Heal 2 per kill",
	"split_shot": "+1 projectile per shot",
	"piercing_shot": "Projectiles pierce +1 enemy",
}


## Every catalog id, in catalog order.
static func all_ids() -> PackedStringArray:
	return IDS.duplicate()


## Human-readable card name. Empty string for unknown ids.
static func display_name(id: String) -> String:
	return NAMES.get(id, "")


## Short human-readable card effect. Empty string for unknown ids.
static func description(id: String) -> String:
	return DESCRIPTIONS.get(id, "")


## Up to `n` DISTINCT ids chosen via `rng`. Cards already at their cap are
## excluded (split_shot at projectile cap, piercing_shot at pierce cap). If
## fewer than `n` are eligible, returns all eligible (still distinct).
static func draw(rng: RandomNumberGenerator, n: int, stat_block: HeroStatBlock, cfg: BalanceConfig) -> PackedStringArray:
	var eligible: Array[String] = []
	for id: String in IDS:
		if id == "split_shot" and stat_block.projectile_count >= cfg.m2_card_split_cap:
			continue
		if id == "piercing_shot" and stat_block.pierce_count >= cfg.m2_card_pierce_cap:
			continue
		eligible.append(id)

	var want: int = mini(maxi(0, n), eligible.size())
	var result := PackedStringArray()
	# Fisher–Yates partial shuffle driven by rng for a distinct, deterministic draw.
	for i: int in range(want):
		var j: int = rng.randi_range(i, eligible.size() - 1)
		var tmp: String = eligible[i]
		eligible[i] = eligible[j]
		eligible[j] = tmp
		result.append(eligible[i])
	return result


## Mutate `stat_block` by one pick of `card_id`. Unknown ids are ignored.
static func apply(card_id: String, stat_block: HeroStatBlock, cfg: BalanceConfig) -> void:
	match card_id:
		"honed_edge":
			stat_block.damage_mult += cfg.m2_card_damage_mult_step
		"rapid_fire":
			stat_block.fire_rate_mult += cfg.m2_card_fire_rate_step
		"vitality":
			stat_block.max_hp_add += cfg.m2_card_max_hp_step
		"overcharge":
			stat_block.nova_damage_mult += cfg.m2_card_nova_damage_step
		"quick_nova":
			stat_block.nova_cooldown_mult *= cfg.m2_card_nova_cd_mult
		"siphon":
			stat_block.lifesteal_per_kill += cfg.m2_card_siphon_heal
		"split_shot":
			stat_block.projectile_count = mini(cfg.m2_card_split_cap, stat_block.projectile_count + 1)
		"piercing_shot":
			stat_block.pierce_count = mini(cfg.m2_card_pierce_cap, stat_block.pierce_count + 1)
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_card_pool` shows 18 PASS lines; `Failures: 0`.

> Note: brand-new `class_name`. If the suite reports `CardPool` unresolved after creating the file, run `godot --headless --path . --import` once then re-run the suite. Never use `--check-only`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/cards/card_pool.gd scripts/gameplay/cards/card_pool.gd.uid tests/test_card_pool.gd
git commit -m "feat(gameplay): add CardPool catalog with draw/apply"
```

---

### Task 6: FloorModifiers catalog & resolution

**Files:**
- Create: `scripts/gameplay/floor_modifiers.gd`
- Test: `tests/test_floor_modifiers.gd`

> Depends on the `m2_mod_*` BalanceConfig knobs (Task 2).

- [ ] **Step 1: Write the failing test**

Create `tests/test_floor_modifiers.gd`:

```gdscript
## FloorModifiers — resolves a set of active ids into neutral-default
## multipliers/addends. Pure RefCounted; no scene tree.
extends TestCase


func _cfg() -> BalanceConfig:
	var cfg := BalanceConfig.new()
	cfg.m2_mod_frenzy_speed_mult = 1.25
	cfg.m2_mod_toughened_hp_mult = 1.30
	cfg.m2_mod_horde_count_add = 1
	cfg.m2_mod_savage_contact_mult = 1.30
	cfg.m2_mod_bounty_gold_mult = 1.50
	return cfg


func test_catalog_has_five_ids() -> void:
	assert_eq(5, FloorModifiers.all_ids().size())


func test_all_expected_ids_present() -> void:
	var ids: PackedStringArray = FloorModifiers.all_ids()
	for want: String in ["frenzy", "toughened", "horde", "savage", "bounty"]:
		assert_true(ids.has(want), "missing id %s" % want)


func test_display_names() -> void:
	assert_eq("Frenzy", FloorModifiers.display_name("frenzy"))
	assert_eq("Toughened", FloorModifiers.display_name("toughened"))
	assert_eq("Horde", FloorModifiers.display_name("horde"))
	assert_eq("Savage", FloorModifiers.display_name("savage"))
	assert_eq("Bounty", FloorModifiers.display_name("bounty"))


func test_empty_set_is_neutral() -> void:
	var fm := FloorModifiers.new(PackedStringArray(), _cfg())
	assert_eq(1.0, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)
	assert_eq(1.0, fm.gold_mult)


func test_frenzy_sets_only_speed() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["frenzy"]), cfg)
	assert_eq(1.25, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)
	assert_eq(1.0, fm.gold_mult)


func test_toughened_sets_only_hp() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["toughened"]), cfg)
	assert_eq(1.30, fm.enemy_hp_mult)
	assert_eq(1.0, fm.enemy_speed_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)
	assert_eq(1.0, fm.gold_mult)


func test_horde_sets_only_count_add() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["horde"]), cfg)
	assert_eq(1, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(1.0, fm.enemy_contact_mult)
	assert_eq(1.0, fm.gold_mult)


func test_savage_sets_only_contact() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["savage"]), cfg)
	assert_eq(1.30, fm.enemy_contact_mult)
	assert_eq(1.0, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.gold_mult)


func test_bounty_sets_only_gold() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["bounty"]), cfg)
	assert_eq(1.50, fm.gold_mult)
	assert_eq(1.0, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)


func test_two_ids_compose() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["frenzy", "bounty"]), cfg)
	assert_eq(1.25, fm.enemy_speed_mult)
	assert_eq(1.50, fm.gold_mult)
	# Untouched fields stay neutral.
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)


func test_horde_adds_when_listed_twice() -> void:
	var cfg := _cfg()
	# horde adds, so two horde entries add twice (defensive: ids are normally distinct).
	var fm := FloorModifiers.new(PackedStringArray(["horde", "horde"]), cfg)
	assert_eq(2, fm.enemy_count_add)


func test_unknown_ids_ignored() -> void:
	var cfg := _cfg()
	var fm := FloorModifiers.new(PackedStringArray(["frenzy", "nope"]), cfg)
	assert_eq(1.25, fm.enemy_speed_mult)
	assert_eq(1.0, fm.enemy_hp_mult)
	assert_eq(0, fm.enemy_count_add)
	assert_eq(1.0, fm.enemy_contact_mult)
	assert_eq(1.0, fm.gold_mult)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `FloorModifiers` is an unresolved identifier (suite parse error on `test_floor_modifiers`).

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/floor_modifiers.gd`:

```gdscript
## A resolved set of per-floor modifiers. Built from a PackedStringArray of
## active ids and a BalanceConfig; exposes neutral-default multipliers/addends
## the Arena reads at spawn/scale/tally time. Holds the modifier catalog as const
## data. Pure RefCounted — no scene tree.
class_name FloorModifiers
extends RefCounted

## Stable catalog ids (5). Order is the pool order FloorGenerator rolls from.
const IDS: PackedStringArray = PackedStringArray([
	"frenzy", "toughened", "horde", "savage", "bounty",
])

const NAMES: Dictionary = {
	"frenzy": "Frenzy",
	"toughened": "Toughened",
	"horde": "Horde",
	"savage": "Savage",
	"bounty": "Bounty",
}

var enemy_speed_mult: float = 1.0
var enemy_hp_mult: float = 1.0
var enemy_count_add: int = 0
var enemy_contact_mult: float = 1.0
var gold_mult: float = 1.0


## Every catalog id, in catalog order.
static func all_ids() -> PackedStringArray:
	return IDS.duplicate()


## Human-readable modifier name. Empty string for unknown ids.
static func display_name(id: String) -> String:
	return NAMES.get(id, "")


## Resolve `active_ids` against `cfg`. Each known id sets its own field; horde
## ADDS to enemy_count_add. Unknown ids are ignored. Multiple ids compose.
func _init(active_ids: PackedStringArray, cfg: BalanceConfig) -> void:
	for id: String in active_ids:
		match id:
			"frenzy":
				enemy_speed_mult = cfg.m2_mod_frenzy_speed_mult
			"toughened":
				enemy_hp_mult = cfg.m2_mod_toughened_hp_mult
			"horde":
				enemy_count_add += cfg.m2_mod_horde_count_add
			"savage":
				enemy_contact_mult = cfg.m2_mod_savage_contact_mult
			"bounty":
				gold_mult = cfg.m2_mod_bounty_gold_mult
			_:
				pass
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_floor_modifiers` shows 12 PASS lines; `Failures: 0`.

> Note: brand-new `class_name`. If the suite reports `FloorModifiers` unresolved after creating the file, run `godot --headless --path . --import` once then re-run the suite. Never use `--check-only`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/floor_modifiers.gd scripts/gameplay/floor_modifiers.gd.uid tests/test_floor_modifiers.gd
git commit -m "feat(gameplay): add FloorModifiers catalog and resolution"
```


---


I have all the APIs confirmed. Now I'll write the three tasks (7, 8, 9) for the "Floors" phase.

### Task 7: FloorScaling per-floor enemy scaling

**Files:**
- Create: `scripts/gameplay/combat/floor_scaling.gd`
- Test: `tests/test_floor_scaling.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_floor_scaling.gd`:

```gdscript
## FloorScaling — per-floor enemy HP / damage / count scaling layered on top of
## the M1 per-wave growth. Floor 1 must reproduce the M1 wave numbers exactly.
extends TestCase


# M1 baselines reused throughout so floor-1 parity is checkable against WaveTable.
const BASE_HP: int = 20
const BASE_DAMAGE: int = 3
const WAVE_GROWTH: float = 1.35
const FLOOR_HP_GROWTH: float = 1.15
const FLOOR_DAMAGE_GROWTH: float = 1.10
const BASE_COUNT: int = 6
const COUNT_STEP: int = 3


func test_floor_one_hp_equals_m1_wave_value() -> void:
	# floor_n = 1 -> floor multiplier is pow(growth, 0) == 1.0, so identical to WaveTable.
	for wave: int in range(1, 6):
		var floor_hp: int = FloorScaling.enemy_hp(BASE_HP, wave, 1, WAVE_GROWTH, FLOOR_HP_GROWTH)
		var m1_hp: int = WaveTable.enemy_hp(wave, BASE_HP, WAVE_GROWTH)
		assert_eq(m1_hp, floor_hp, "floor-1 hp must match M1 at wave %d" % wave)


func test_floor_one_damage_equals_base() -> void:
	# floor_n = 1 -> damage multiplier is 1.0; M1 contact damage is flat == base.
	assert_eq(BASE_DAMAGE, FloorScaling.enemy_damage(BASE_DAMAGE, 1, FLOOR_DAMAGE_GROWTH))


func test_floor_one_count_equals_m1_wave_value() -> void:
	# floor_count_add and modifier_count_add both 0 -> identical to WaveTable.enemy_count.
	for wave: int in range(1, 6):
		var floor_count: int = FloorScaling.enemy_count(BASE_COUNT, COUNT_STEP, wave, 1, 0, 0)
		var m1_count: int = WaveTable.enemy_count(wave, BASE_COUNT, COUNT_STEP)
		assert_eq(m1_count, floor_count, "floor-1 count must match M1 at wave %d" % wave)


func test_hp_is_monotonic_across_floors_at_fixed_wave() -> void:
	var prev: int = 0
	for floor_n: int in range(1, 6):
		var hp: int = FloorScaling.enemy_hp(BASE_HP, 1, floor_n, WAVE_GROWTH, FLOOR_HP_GROWTH)
		assert_true(hp > prev, "hp should strictly rise at floor %d" % floor_n)
		prev = hp


func test_hp_is_monotonic_across_waves_at_fixed_floor() -> void:
	var prev: int = 0
	for wave: int in range(1, 6):
		var hp: int = FloorScaling.enemy_hp(BASE_HP, wave, 3, WAVE_GROWTH, FLOOR_HP_GROWTH)
		assert_true(hp > prev, "hp should strictly rise at wave %d (floor 3)" % wave)
		prev = hp


func test_damage_is_monotonic_across_floors() -> void:
	var prev: int = 0
	for floor_n: int in range(1, 6):
		var dmg: int = FloorScaling.enemy_damage(BASE_DAMAGE, floor_n, FLOOR_DAMAGE_GROWTH)
		assert_true(dmg >= prev, "damage should not fall at floor %d" % floor_n)
		prev = dmg


func test_count_formula_adds_floor_and_modifier_terms() -> void:
	# wave 2, floor 3: base 6 + (2-1)*3 + (3-1)*2 + 4 = 6 + 3 + 4 + 4 = 17
	assert_eq(17, FloorScaling.enemy_count(6, 3, 2, 3, 2, 4))


func test_count_never_negative() -> void:
	# Pathological negative modifier addend must clamp at 0.
	assert_eq(0, FloorScaling.enemy_count(1, 0, 1, 1, 0, -50))
```

- [ ] **Step 2: Run to verify it FAILS**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — the suite fails to parse with `Identifier "FloorScaling" not declared in the current scope` (unresolved `class_name`), so `test_floor_scaling` reports errors rather than `Failures: 0`.

- [ ] **Step 3: Implement minimal code**

Create `scripts/gameplay/combat/floor_scaling.gd`:

```gdscript
## Pure per-floor enemy scaling. Layers a per-floor growth on top of the M1
## per-wave growth (WaveTable). Floor 1 (floor_n == 1) reproduces the M1 numbers
## exactly because pow(growth, 0) == 1.0.
##
## `floor` is a GDScript builtin — the floor index parameter is named `floor_n`
## everywhere. `wave` and `floor_n` are both 1-based.
class_name FloorScaling
extends RefCounted


## Per-enemy HP: base_hp scaled by the wave growth (wave-1) and the floor growth
## (floor_n-1). At floor_n == 1 this equals WaveTable.enemy_hp(wave, base_hp, wave_growth).
static func enemy_hp(base_hp: int, wave: int, floor_n: int, wave_growth: float, floor_growth: float) -> int:
	return int(round(base_hp * pow(wave_growth, wave - 1) * pow(floor_growth, floor_n - 1)))


## Per-enemy contact damage: flat within a floor (per M1), scaled by floor growth.
## At floor_n == 1 this equals base_damage.
static func enemy_damage(base_damage: int, floor_n: int, floor_growth: float) -> int:
	return int(round(base_damage * pow(floor_growth, floor_n - 1)))


## Number of enemies in (wave, floor_n): the M1 linear count, plus a per-floor
## additive term and a modifier additive term. Clamped at 0.
static func enemy_count(base_count: int, step: int, wave: int, floor_n: int, floor_count_add: int, modifier_count_add: int) -> int:
	return maxi(0, base_count + (wave - 1) * step + (floor_n - 1) * floor_count_add + modifier_count_add)
```

- [ ] **Step 4: Run to verify PASS**

Run: `godot --headless --path . --import` (exit 0; regenerates the global class cache so `FloorScaling` resolves), then `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_floor_scaling` shows 8 PASS lines and the suite prints `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/combat/floor_scaling.gd scripts/gameplay/combat/floor_scaling.gd.uid tests/test_floor_scaling.gd
git commit -m "feat(combat): add FloorScaling per-floor enemy hp/damage/count"
```

---

### Task 8: Archetype .tres + EnemyRegistry

**Files:**
- Create: `assets/data/enemies/swarmer.tres`, `assets/data/enemies/runner.tres`, `assets/data/enemies/brute.tres`, `assets/data/enemies/boss.tres`
- Create: `scripts/gameplay/enemy_registry.gd`
- Test: `tests/test_enemy_registry.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_enemy_registry.gd`:

```gdscript
## EnemyRegistry — loads the authored archetype .tres by stable id. Each id must
## resolve to an EnemyData whose `id` matches and whose first-pass base_hp is as
## authored (§6 / §9 of the M2 spec).
extends TestCase


func test_all_four_ids_are_known() -> void:
	assert_true(EnemyRegistry.has("swarmer"))
	assert_true(EnemyRegistry.has("runner"))
	assert_true(EnemyRegistry.has("brute"))
	assert_true(EnemyRegistry.has("boss"))


func test_unknown_id_is_not_known() -> void:
	assert_false(EnemyRegistry.has("dragon"))


func test_swarmer_loads_with_expected_stats() -> void:
	var d: EnemyData = EnemyRegistry.get_data("swarmer")
	assert_not_null(d)
	assert_eq("swarmer", d.id)
	assert_eq(10, d.base_hp)
	assert_eq(4, d.base_damage)
	assert_eq(1, d.gold_reward)


func test_runner_loads_with_expected_stats() -> void:
	var d: EnemyData = EnemyRegistry.get_data("runner")
	assert_not_null(d)
	assert_eq("runner", d.id)
	assert_eq(6, d.base_hp)
	assert_eq(5, d.base_damage)
	assert_eq(1, d.gold_reward)


func test_brute_loads_with_expected_stats() -> void:
	var d: EnemyData = EnemyRegistry.get_data("brute")
	assert_not_null(d)
	assert_eq("brute", d.id)
	assert_eq(40, d.base_hp)
	assert_eq(12, d.base_damage)
	assert_eq(3, d.gold_reward)


func test_boss_loads_with_expected_identity() -> void:
	var d: EnemyData = EnemyRegistry.get_data("boss")
	assert_not_null(d)
	assert_eq("boss", d.id)
	assert_eq("Floorlord", d.display_name)
	assert_eq(800, d.base_hp)
	assert_eq(25, d.gold_reward)
```

- [ ] **Step 2: Run to verify it FAILS**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — the suite fails to parse with `Identifier "EnemyRegistry" not declared in the current scope` (the script and the four `.tres` files do not exist yet).

- [ ] **Step 3: Implement minimal code**

Create `assets/data/enemies/swarmer.tres` (header format copied from `enemy_example.tres`; unique uid):

```
[gd_resource type="Resource" script_class="EnemyData" load_steps=2 format=3 uid="uid://cm2enemyswarmer00001"]

[ext_resource type="Script" path="res://scripts/data/enemy_data.gd" id="1_enemy"]

[resource]
script = ExtResource("1_enemy")
id = "swarmer"
display_name = "Swarmer"
base_hp = 10
base_damage = 4
move_speed = 1.0
xp_reward = 1
gold_reward = 1
```

Create `assets/data/enemies/runner.tres`:

```
[gd_resource type="Resource" script_class="EnemyData" load_steps=2 format=3 uid="uid://cm2enemyrunner000001"]

[ext_resource type="Script" path="res://scripts/data/enemy_data.gd" id="1_enemy"]

[resource]
script = ExtResource("1_enemy")
id = "runner"
display_name = "Runner"
base_hp = 6
base_damage = 5
move_speed = 1.8
xp_reward = 1
gold_reward = 1
```

Create `assets/data/enemies/brute.tres`:

```
[gd_resource type="Resource" script_class="EnemyData" load_steps=2 format=3 uid="uid://cm2enemybrute0000001"]

[ext_resource type="Script" path="res://scripts/data/enemy_data.gd" id="1_enemy"]

[resource]
script = ExtResource("1_enemy")
id = "brute"
display_name = "Brute"
base_hp = 40
base_damage = 12
move_speed = 0.55
xp_reward = 3
gold_reward = 3
```

Create `assets/data/enemies/boss.tres`:

```
[gd_resource type="Resource" script_class="EnemyData" load_steps=2 format=3 uid="uid://cm2enemyboss00000001"]

[ext_resource type="Script" path="res://scripts/data/enemy_data.gd" id="1_enemy"]

[resource]
script = ExtResource("1_enemy")
id = "boss"
display_name = "Floorlord"
base_hp = 800
base_damage = 15
move_speed = 0.6
xp_reward = 25
gold_reward = 25
```

Create `scripts/gameplay/enemy_registry.gd`:

```gdscript
## Maps stable archetype ids to their authored EnemyData .tres. Pure lookup — no
## scene state. The .tres carry first-pass stats + identity (id, display_name,
## gold_reward); in-run combat values are scaled per wave/floor at spawn time by
## FloorScaling and the rolled FloorModifiers.
class_name EnemyRegistry
extends RefCounted

const PATHS: Dictionary = {
	"swarmer": "res://assets/data/enemies/swarmer.tres",
	"runner": "res://assets/data/enemies/runner.tres",
	"brute": "res://assets/data/enemies/brute.tres",
	"boss": "res://assets/data/enemies/boss.tres",
}


## EnemyData for `id`, or null if `id` is unknown.
static func get_data(id: String) -> EnemyData:
	if not PATHS.has(id):
		return null
	return load(PATHS[id]) as EnemyData


## True if `id` names a known archetype.
static func has(id: String) -> bool:
	return PATHS.has(id)
```

Also register the four new archetypes with the `.tres` deserialisation check so `verify_tres.gd` (run in Task 31) covers them. In `tests/verify_tres.gd`, add these entries to the `paths` array, right after the existing `enemy_example.tres` line:

```gdscript
		["res://assets/data/enemies/swarmer.tres", "EnemyData"],
		["res://assets/data/enemies/runner.tres", "EnemyData"],
		["res://assets/data/enemies/brute.tres", "EnemyData"],
		["res://assets/data/enemies/boss.tres", "EnemyData"],
```

- [ ] **Step 4: Run to verify PASS**

Run: `godot --headless --path . --import` (exit 0; imports the four new `.tres` and resolves `EnemyRegistry`), then `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_enemy_registry` shows 7 PASS lines and the suite prints `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add assets/data/enemies/swarmer.tres assets/data/enemies/runner.tres assets/data/enemies/brute.tres assets/data/enemies/boss.tres scripts/gameplay/enemy_registry.gd scripts/gameplay/enemy_registry.gd.uid tests/test_enemy_registry.gd tests/verify_tres.gd
git commit -m "feat(gameplay): add archetype .tres + EnemyRegistry id lookup"
```

---

### Task 9: FloorGenerator deterministic plan

**Files:**
- Create: `scripts/gameplay/floor_generator.gd`
- Test: `tests/test_floor_generator.gd`

> Depends on Task 7 (`FloorScaling`) for per-wave count and on the contract's `FloorModifiers` (Phase B / earlier task) for `all_ids()` and the `enemy_count_add` of the rolled modifiers. `FloorModifiers` must already exist in the repo before this task runs.

- [ ] **Step 1: Write the failing test**

Create `tests/test_floor_generator.gd`:

```gdscript
## FloorGenerator — pure, seeded floor plan generation. A (seed, floor) pair must
## reproduce an identical FloorPlan. The plan shape is FROZEN: floor int, a
## distinct modifier id list, boss_id "boss", and a waves Array of length
## m2_waves_per_floor whose last entry is the {boss:true} sentinel.
extends TestCase


func _cfg() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.m1_validate()
	c.m2_validate()
	return c


func _non_boss_archetypes(plan: Dictionary) -> PackedStringArray:
	# Collect every archetype_id appearing in the non-boss waves.
	var ids: PackedStringArray = []
	var waves: Array = plan["waves"]
	for i: int in range(waves.size() - 1):
		var comp: Array = waves[i]
		for entry: Dictionary in comp:
			var aid: String = entry["archetype_id"]
			if not ids.has(aid):
				ids.append(aid)
	return ids


func _wave_total(comp: Array) -> int:
	var total: int = 0
	for entry: Dictionary in comp:
		total += int(entry["count"])
	return total


func test_same_seed_and_floor_reproduce_identical_plan() -> void:
	var cfg := _cfg()
	var a: Dictionary = FloorGenerator.generate(2, FloorGenerator.make_rng(12345, 2), cfg)
	var b: Dictionary = FloorGenerator.generate(2, FloorGenerator.make_rng(12345, 2), cfg)
	assert_eq(a["floor"], b["floor"])
	assert_eq(a["boss_id"], b["boss_id"])
	assert_eq(str(a["modifiers"]), str(b["modifiers"]), "modifiers must be reproducible")
	assert_eq(str(a["waves"]), str(b["waves"]), "waves must be reproducible")


func test_different_seed_can_differ() -> void:
	var cfg := _cfg()
	var a: Dictionary = FloorGenerator.generate(1, FloorGenerator.make_rng(1, 1), cfg)
	var b: Dictionary = FloorGenerator.generate(1, FloorGenerator.make_rng(999, 1), cfg)
	# Not a hard guarantee for every pair, but these two seeds must produce a
	# different composition or modifier roll; assert at least one field differs.
	var differs: bool = str(a["waves"]) != str(b["waves"]) or str(a["modifiers"]) != str(b["modifiers"])
	assert_true(differs, "distinct seeds should yield a distinct plan")


func test_make_rng_is_seed_plus_floor() -> void:
	var r1: RandomNumberGenerator = FloorGenerator.make_rng(100, 5)
	var r2: RandomNumberGenerator = FloorGenerator.make_rng(105, 0)
	# seed 100 + floor 5 == seed 105 + floor 0 -> identical streams.
	assert_eq(r1.randi(), r2.randi())


func test_plan_floor_field_matches_argument() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(4, FloorGenerator.make_rng(7, 4), cfg)
	assert_eq(4, plan["floor"])
	assert_eq("boss", plan["boss_id"])


func test_waves_length_equals_waves_per_floor() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(1, FloorGenerator.make_rng(42, 1), cfg)
	assert_eq(cfg.m2_waves_per_floor, (plan["waves"] as Array).size())


func test_last_wave_is_boss_sentinel() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(1, FloorGenerator.make_rng(42, 1), cfg)
	var waves: Array = plan["waves"]
	var last: Dictionary = waves[waves.size() - 1]
	assert_eq(true, last["boss"])


func test_modifier_count_within_configured_range() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(3, FloorGenerator.make_rng(77, 3), cfg)
	var mods: PackedStringArray = plan["modifiers"]
	assert_true(mods.size() >= cfg.m2_mods_per_floor_min, "at least min modifiers")
	assert_true(mods.size() <= cfg.m2_mods_per_floor_max, "at most max modifiers")


func test_modifiers_are_distinct_and_from_catalog() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(3, FloorGenerator.make_rng(77, 3), cfg)
	var mods: PackedStringArray = plan["modifiers"]
	var catalog: PackedStringArray = FloorModifiers.all_ids()
	var seen: PackedStringArray = []
	for m: String in mods:
		assert_true(catalog.has(m), "modifier '%s' must be in the catalog" % m)
		assert_false(seen.has(m), "modifier '%s' must be distinct" % m)
		seen.append(m)


func test_non_boss_waves_use_only_known_archetypes() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(2, FloorGenerator.make_rng(555, 2), cfg)
	var allowed: PackedStringArray = ["swarmer", "runner", "brute"]
	for aid: String in _non_boss_archetypes(plan):
		assert_true(allowed.has(aid), "archetype '%s' must be swarmer/runner/brute" % aid)


func test_non_boss_wave_totals_match_floor_scaling() -> void:
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(2, FloorGenerator.make_rng(2024, 2), cfg)
	var mods := FloorModifiers.new(plan["modifiers"], cfg)
	var waves: Array = plan["waves"]
	for i: int in range(waves.size() - 1):
		var wave: int = i + 1
		var expected: int = FloorScaling.enemy_count(
			cfg.m1_base_enemy_count, cfg.m1_enemy_count_step, wave, 2,
			cfg.m2_floor_count_add, mods.enemy_count_add)
		assert_eq(expected, _wave_total(waves[i]), "wave %d total must match FloorScaling" % wave)


func test_later_floors_bias_toward_runner_and_brute() -> void:
	# Compare floor 1 wave 1 (mostly swarmer) against floor 6 wave 1 (more
	# runner/brute) under the SAME modifier-free roll path. The fast/heavy share
	# must not fall as the floor climbs.
	var cfg := _cfg()
	var early: Dictionary = FloorGenerator.generate(1, FloorGenerator.make_rng(8, 1), cfg)
	var late: Dictionary = FloorGenerator.generate(6, FloorGenerator.make_rng(8, 6), cfg)
	var early_swarm_share: float = _swarmer_share((early["waves"] as Array)[0])
	var late_swarm_share: float = _swarmer_share((late["waves"] as Array)[0])
	assert_true(late_swarm_share <= early_swarm_share + 0.0001,
		"swarmer share should not rise on a later floor (%f -> %f)" % [early_swarm_share, late_swarm_share])


func test_later_waves_bias_toward_runner_and_brute() -> void:
	# Within one floor, the swarmer share at wave 1 must not be below wave 9's.
	var cfg := _cfg()
	var plan: Dictionary = FloorGenerator.generate(3, FloorGenerator.make_rng(31, 3), cfg)
	var waves: Array = plan["waves"]
	var early_swarm_share: float = _swarmer_share(waves[0])
	var late_swarm_share: float = _swarmer_share(waves[waves.size() - 2])
	assert_true(late_swarm_share <= early_swarm_share + 0.0001,
		"swarmer share should not rise on a later wave (%f -> %f)" % [early_swarm_share, late_swarm_share])


func _swarmer_share(comp: Array) -> float:
	var total: int = 0
	var swarm: int = 0
	for entry: Dictionary in comp:
		var c: int = int(entry["count"])
		total += c
		if String(entry["archetype_id"]) == "swarmer":
			swarm += c
	if total <= 0:
		return 0.0
	return float(swarm) / float(total)
```

- [ ] **Step 2: Run to verify it FAILS**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — the suite fails to parse with `Identifier "FloorGenerator" not declared in the current scope` (the script does not exist yet), so `test_floor_generator` reports errors rather than `Failures: 0`.

- [ ] **Step 3: Implement minimal code**

Create `scripts/gameplay/floor_generator.gd`:

```gdscript
## Pure, seeded floor-plan generation. Deterministic from (seed, floor): the
## controller calls make_rng(seed, floor) then generate(floor, rng, cfg). The
## returned FloorPlan is a plain Dictionary (no WaveData/EnemyRoll resources) so
## it is trivially serialisable and unit-testable.
##
## FloorPlan shape (FROZEN):
##   {
##     "floor": int,
##     "modifiers": PackedStringArray,           # distinct catalog ids
##     "boss_id": "boss",
##     "waves": Array,                            # length cfg.m2_waves_per_floor
##   }
## waves[0 .. n-2] are compositions: Array of { "archetype_id": String, "count": int }
## over only "swarmer"/"runner"/"brute". waves[n-1] is the boss sentinel { "boss": true }.
##
## ARCHETYPE-MIX ALGORITHM (deterministic, documented):
##   Each non-boss wave's total enemy count comes from FloorScaling.enemy_count,
##   seeded with the count_add of the rolled FloorModifiers (so "horde" widens
##   every wave). That total is split across the three archetypes by a weight
##   triple whose runner/brute share grows linearly with a "pressure" value:
##       pressure = (wave - 1) + (floor_n - 1)        # 0-based, monotone in both
##   Weights (floats, never negative):
##       w_swarmer = maxf(0.0, BASE_SWARM - PRESSURE_STEP * pressure)
##       w_runner  = RUNNER_BASE + PRESSURE_STEP * pressure * 0.5
##       w_brute   = BRUTE_BASE  + PRESSURE_STEP * pressure * 0.5
##   As pressure rises, swarmer weight falls and runner+brute rise, so the
##   swarmer SHARE is monotonically non-increasing in both wave and floor — the
##   property the tests assert. Counts are apportioned largest-remainder so the
##   per-archetype counts always sum to exactly `total` and the split is a pure
##   function of (weights, total) — the rng is used ONLY for modifier selection,
##   keeping the composition fully determined by (seed, floor) via make_rng.
##   Zero-weight archetypes are dropped from the composition entirely.
class_name FloorGenerator
extends RefCounted

const _ARCHETYPES: PackedStringArray = ["swarmer", "runner", "brute"]

# Mix-weight tuning. First-pass; deterministic and unit-tested, not a balance knob.
const _BASE_SWARM: float = 1.0
const _RUNNER_BASE: float = 0.15
const _BRUTE_BASE: float = 0.10
const _PRESSURE_STEP: float = 0.07


## RNG seeded so the same (seed_value, floor_n) reproduces an identical stream.
static func make_rng(seed_value: int, floor_n: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + floor_n
	return rng


## Build the FloorPlan for `floor_n` from `rng` and `cfg`. See the file header for
## the frozen shape and the mix algorithm.
static func generate(floor_n: int, rng: RandomNumberGenerator, cfg: BalanceConfig) -> Dictionary:
	var modifiers: PackedStringArray = _roll_modifiers(rng, cfg)
	var mods := FloorModifiers.new(modifiers, cfg)

	var waves: Array = []
	var waves_per_floor: int = cfg.m2_waves_per_floor
	for w: int in range(1, waves_per_floor):
		var total: int = FloorScaling.enemy_count(
			cfg.m1_base_enemy_count, cfg.m1_enemy_count_step, w, floor_n,
			cfg.m2_floor_count_add, mods.enemy_count_add)
		waves.append(_compose_wave(total, w, floor_n))
	waves.append({"boss": true})

	return {
		"floor": floor_n,
		"modifiers": modifiers,
		"boss_id": "boss",
		"waves": waves,
	}


## Roll a distinct subset of FloorModifiers.all_ids(). Count is rng-chosen in
## [min, max] inclusive; ids are drawn without replacement via Fisher–Yates.
static func _roll_modifiers(rng: RandomNumberGenerator, cfg: BalanceConfig) -> PackedStringArray:
	var pool: PackedStringArray = FloorModifiers.all_ids()
	var lo: int = cfg.m2_mods_per_floor_min
	var hi: int = cfg.m2_mods_per_floor_max
	if hi > pool.size():
		hi = pool.size()
	if lo > hi:
		lo = hi
	var count: int = lo if hi <= lo else rng.randi_range(lo, hi)
	# Fisher–Yates partial shuffle of an index list, then take the first `count`.
	var idx: Array = []
	for i: int in range(pool.size()):
		idx.append(i)
	var n: int = idx.size()
	for i: int in range(n):
		var j: int = rng.randi_range(i, n - 1)
		var tmp: int = idx[i]
		idx[i] = idx[j]
		idx[j] = tmp
	var picked: PackedStringArray = []
	for k: int in range(count):
		picked.append(pool[idx[k]])
	return picked


## Split `total` enemies across swarmer/runner/brute by pressure-derived weights,
## using largest-remainder apportionment so the counts sum to exactly `total`.
static func _compose_wave(total: int, wave: int, floor_n: int) -> Array:
	if total <= 0:
		return []
	var pressure: float = float((wave - 1) + (floor_n - 1))
	var weights: PackedFloat32Array = [
		maxf(0.0, _BASE_SWARM - _PRESSURE_STEP * pressure),
		_RUNNER_BASE + _PRESSURE_STEP * pressure * 0.5,
		_BRUTE_BASE + _PRESSURE_STEP * pressure * 0.5,
	]
	var weight_sum: float = 0.0
	for wgt: float in weights:
		weight_sum += wgt
	if weight_sum <= 0.0:
		# Degenerate guard: all swarmer.
		return [{"archetype_id": "swarmer", "count": total}]

	# Floor each ideal share; distribute the remainder to the largest fractions.
	var counts: PackedInt32Array = [0, 0, 0]
	var remainders: PackedFloat32Array = [0.0, 0.0, 0.0]
	var assigned: int = 0
	for i: int in range(weights.size()):
		var ideal: float = float(total) * weights[i] / weight_sum
		var base: int = int(floor(ideal))
		counts[i] = base
		remainders[i] = ideal - float(base)
		assigned += base
	var leftover: int = total - assigned
	while leftover > 0:
		var best: int = 0
		var best_rem: float = -1.0
		for i: int in range(remainders.size()):
			if remainders[i] > best_rem:
				best_rem = remainders[i]
				best = i
		counts[best] += 1
		remainders[best] = -1.0  # never pick the same slot twice
		leftover -= 1

	var comp: Array = []
	for i: int in range(_ARCHETYPES.size()):
		if counts[i] > 0:
			comp.append({"archetype_id": _ARCHETYPES[i], "count": counts[i]})
	return comp
```

- [ ] **Step 4: Run to verify PASS**

Run: `godot --headless --path . --import` (exit 0; resolves `FloorGenerator`), then `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_floor_generator` shows 12 PASS lines and the suite prints `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/floor_generator.gd scripts/gameplay/floor_generator.gd.uid tests/test_floor_generator.gd
git commit -m "feat(gameplay): add seeded FloorGenerator with deterministic archetype mix"
```


---


I have the complete format. Now I'll write Tasks 10-13 following the `### Task N:` format specified in my instructions, with the contract's frozen signatures, using `--import` + the runner (never `--check-only`).

---

### Task 10: Projectile pierce

**Files:**
- Modify: `scripts/gameplay/projectile.gd`
- Test: `tests/test_projectile_pierce.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_projectile_pierce.gd`:

```gdscript
## Projectile pierce — a projectile records each enemy it hits at most once and
## only asks the caller to consume() after `pierce` pass-throughs. With pierce=0
## it consumes on the first hit (M1 behaviour). The arena calls has_hit() to skip
## already-hit enemies, then record_hit() to advance pierce / decide consumption.
extends TestCase


func test_pierce_zero_consumes_on_first_hit() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0, 0)
	assert_false(p.has_hit(101), "fresh projectile has hit nobody")
	# First (and only) hit: pierce=0 -> record_hit returns true (caller consumes).
	assert_true(p.record_hit(101), "pierce=0 must consume on first hit")
	p.free()


func test_pierce_two_survives_two_distinct_hits_then_consumes() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0, 2)
	# Hit #1: _pierce_remaining 2 -> 1, keep flying.
	assert_false(p.record_hit(201), "1st of 2 pierces: keep flying")
	# Hit #2: _pierce_remaining 1 -> 0, keep flying.
	assert_false(p.record_hit(202), "2nd of 2 pierces: keep flying")
	# Hit #3: _pierce_remaining 0 -> consume.
	assert_true(p.record_hit(203), "after 2 pierces the 3rd hit consumes")
	p.free()


func test_has_hit_dedups_same_enemy_id() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0, 3)
	assert_false(p.has_hit(301), "not yet recorded")
	p.record_hit(301)
	assert_true(p.has_hit(301), "recorded id is now seen")
	assert_false(p.has_hit(302), "a different id is not seen")
	p.free()


## Pool-reuse: a recycled projectile must clear its hit log and pierce budget, or a
## reused projectile would refuse to hit a freshly-spawned enemy that reuses an id.
func test_respawn_clears_hit_log_and_pierce() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0, 1)
	p.record_hit(401)
	assert_true(p.has_hit(401))
	# Recycle with a fresh pierce budget.
	p.spawn(Vector2(10, 10), Vector2(0, 1), 50.0, 7, 5.0, 2)
	assert_false(p.has_hit(401), "hit log must reset on respawn")
	# Fresh budget=2: two pierces keep flying, third consumes.
	assert_false(p.record_hit(401))
	assert_false(p.record_hit(402))
	assert_true(p.record_hit(403))
	p.free()


## The M1 spawn signature still works (pierce defaults to 0) and old behaviour holds.
func test_default_pierce_keeps_m1_spawn_and_tick() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 9, 6.0)   # no pierce arg
	assert_eq(9, p.damage)
	assert_true(p.record_hit(501), "default pierce=0 consumes on first hit")
	p.free()
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `Invalid call. Nonexistent function 'has_hit' in base 'Projectile'` (and `record_hit`), plus the 6-arg `spawn` call fails arity; suite ends with `Failures:` > 0.

- [ ] **Step 3: Implement minimal code**

Replace `scripts/gameplay/projectile.gd` with:

```gdscript
## Pooled straight-line projectile. No homing in M1 — it flies toward the target
## position captured at fire time. The CombatArena resolves hits each tick.
##
## M2: gains a `pierce` budget and an already-hit guard (instance ids) so one
## projectile damages each enemy at most once and only consume()s after `pierce`
## pass-throughs. pierce=0 reproduces the M1 "consume on first hit" behaviour.
class_name Projectile
extends Node2D

const MAX_LIFE: float = 3.0
const DRAW_COLOR: Color = Color(1.0, 0.89, 0.6)

var alive: bool = false
var damage: int = 0
var radius: float = 6.0
var _velocity: Vector2 = Vector2.ZERO
var _life: float = 0.0
var _pierce_remaining: int = 0
var _hit_ids: PackedInt64Array = PackedInt64Array()


func spawn(at: Vector2, direction: Vector2, speed: float, dmg: int, r: float, pierce: int = 0) -> void:
	position = at
	_velocity = direction.normalized() * speed
	damage = dmg
	radius = r
	_life = 0.0
	_pierce_remaining = maxi(0, pierce)
	_hit_ids = PackedInt64Array()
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


## True if `enemy_id` has already been damaged by this projectile.
func has_hit(enemy_id: int) -> bool:
	return _hit_ids.has(enemy_id)


## Record a fresh hit on `enemy_id`. If pierce budget remains, spend one and keep
## flying (return false). Otherwise the caller must consume() this projectile
## (return true). Callers should has_hit()-gate before calling this.
func record_hit(enemy_id: int) -> bool:
	_hit_ids.append(enemy_id)
	if _pierce_remaining > 0:
		_pierce_remaining -= 1
		return false
	return true


## Called by the arena when this projectile is spent.
func consume() -> void:
	_kill()


func _kill() -> void:
	alive = false
	visible = false


func _draw() -> void:
	if not alive:
		return
	draw_circle(Vector2.ZERO, radius, DRAW_COLOR)
```

- [ ] **Step 4: Run to verify PASS**

Run (regenerate the class cache first, then the suite):

```bash
godot --headless --path . --import
godot --headless --path . tests/test_runner.tscn
```

Expected: `--import` exits 0; the runner prints the `test_projectile_pierce` PASS lines and `test_projectile` (M1) is still green; final line `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/projectile.gd scripts/gameplay/projectile.gd.uid tests/test_projectile_pierce.gd
git commit -m "feat(combat): add Projectile pierce budget + already-hit guard"
```

---

### Task 11: Hero apply_stats + heal

**Files:**
- Modify: `scripts/gameplay/hero.gd`
- Test: `tests/test_hero_apply_stats.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_hero_apply_stats.gd`:

```gdscript
## Hero M2 re-seed path: apply_stats() pushes a HeroStatBlock.effective() dict into
## the hero (max_hp/damage/fire_interval) WITHOUT raising current_hp (and clamping
## current down if max shrank); heal() raises current capped at max and emits
## player_health_changed on the bus.
extends TestCase

var _bus: Node
var _health_log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_health_log = []


func _make(max_hp: int = 30) -> Hero:
	var h := Hero.new()
	var cfg := BalanceConfig.new()
	cfg.m1_hero_max_hp = max_hp
	cfg.m1_hero_damage = 12
	cfg.m1_hero_fire_interval = 0.6
	cfg.m1_projectile_speed = 320.0
	cfg.m1_hero_radius = 18.0
	h.configure(cfg)
	return h


func test_apply_stats_sets_combat_fields_without_raising_current() -> void:
	var h := _make(30)            # current_hp == 30
	h.apply_stats({
		"max_hp": 55,
		"damage": 20,
		"fire_interval": 0.4,
		"nova_damage": 52,
		"nova_cooldown": 5.1,
		"lifesteal_per_kill": 0,
		"projectile_count": 1,
		"pierce_count": 0,
	})
	assert_eq(55, h.max_hp, "max_hp re-seeded")
	assert_eq(20, h.damage, "damage re-seeded")
	assert_eq(0.4, h.fire_interval, "fire_interval re-seeded")
	assert_eq(30, h.current_hp, "raising max must NOT raise current")
	h.free()


func test_apply_stats_clamps_current_when_max_shrinks() -> void:
	var h := _make(30)            # current_hp == 30
	h.apply_stats({
		"max_hp": 18,
		"damage": 12,
		"fire_interval": 0.6,
		"nova_damage": 40,
		"nova_cooldown": 6.0,
		"lifesteal_per_kill": 0,
		"projectile_count": 1,
		"pierce_count": 0,
	})
	assert_eq(18, h.max_hp)
	assert_eq(18, h.current_hp, "current clamps down to the new max")
	h.free()


func test_heal_raises_current_capped_at_max_and_emits() -> void:
	var h := _make(30)
	h.take_damage(20)            # current 30 -> 10 (also emits, but we log only the heal)
	_health_log = []
	var cb := func(cur: int, mx: int) -> void: _health_log.append([cur, mx])
	_bus.player_health_changed.connect(cb)
	h.heal(5)
	_bus.player_health_changed.disconnect(cb)
	assert_eq(15, h.current_hp, "10 + 5 = 15")
	assert_eq([[15, 30]], _health_log, "heal emits player_health_changed")
	h.free()


func test_heal_caps_at_max() -> void:
	var h := _make(30)
	h.take_damage(5)             # current -> 25
	h.heal(999)
	assert_eq(30, h.current_hp, "heal never exceeds max")
	h.free()


func test_heal_ignores_negative_amount() -> void:
	var h := _make(30)
	h.take_damage(10)            # current -> 20
	h.heal(-100)
	assert_eq(20, h.current_hp, "negative heal is treated as 0")
	h.free()
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `Invalid call. Nonexistent function 'apply_stats' in base 'Hero'` (and `heal`); `Failures:` > 0.

- [ ] **Step 3: Implement minimal code**

Replace `scripts/gameplay/hero.gd` with:

```gdscript
## Stationary ranged hero pinned at the arena center. Auto-fires on a timer; the
## arena reads update_fire_timer() and spawns the projectile at the chosen target.
##
## M2: apply_stats() re-seeds the combat fields from HeroStatBlock.effective() each
## time a card is picked (raising max_hp must NOT raise current_hp); heal() is the
## card/lifesteal heal path. configure(cfg) stays for back-compat (first boot).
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


## Re-seed the combat fields from a HeroStatBlock.effective() dictionary. Raising
## max_hp never raises current_hp; if max shrinks below current, current clamps to
## the new max. projectile_count / pierce_count / lifesteal are read by the arena,
## not stored on the hero.
func apply_stats(stats: Dictionary) -> void:
	max_hp = maxi(1, int(stats["max_hp"]))
	current_hp = mini(current_hp, max_hp)
	damage = maxi(0, int(stats["damage"]))
	fire_interval = maxf(0.05, float(stats["fire_interval"]))


## Heal `amount` HP, capped at max_hp. Negative amounts are ignored. Always emits
## the current HP so the HUD bar tracks card/lifesteal heals.
func heal(amount: int) -> void:
	current_hp = mini(max_hp, current_hp + maxi(0, amount))
	EventBus.player_health_changed.emit(current_hp, max_hp)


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
```

- [ ] **Step 4: Run to verify PASS**

Run:

```bash
godot --headless --path . --import
godot --headless --path . tests/test_runner.tscn
```

Expected: `--import` exits 0; the runner shows the `test_hero_apply_stats` PASS lines and the M1 `test_hero` suite is still green; final line `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/hero.gd scripts/gameplay/hero.gd.uid tests/test_hero_apply_stats.gd
git commit -m "feat(combat): add Hero.apply_stats re-seed + heal for M2 stat layer"
```

---

### Task 12: BossSummonTimer

**Files:**
- Create: `scripts/gameplay/boss_summon_timer.gd`
- Test: `tests/test_boss_summon_timer.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_boss_summon_timer.gd`:

```gdscript
## BossSummonTimer — pure idle→telegraph→fire cycle. Accumulates delta; reports
## TELEGRAPH within the last `telegraph` seconds of each `interval`-long cycle, and
## update() returns true exactly once per interval (the fire tick), wrapping _t.
extends TestCase


func test_idle_before_telegraph_window() -> void:
	# interval 6, telegraph 1 -> telegraph starts at t >= 5.0.
	var t := BossSummonTimer.new(6.0, 1.0)
	assert_eq(BossSummonTimer.Phase.IDLE, t.phase, "starts idle")
	assert_false(t.update(4.0), "no fire at t=4.0")
	assert_eq(BossSummonTimer.Phase.IDLE, t.phase, "t=4.0 < 5.0 telegraph start -> idle")


func test_telegraph_within_last_telegraph_seconds() -> void:
	var t := BossSummonTimer.new(6.0, 1.0)
	assert_false(t.update(5.0), "t=5.0 is the telegraph boundary, not yet firing")
	assert_eq(BossSummonTimer.Phase.TELEGRAPH, t.phase, "t=5.0 >= (6-1) -> telegraph")


func test_fires_exactly_once_per_interval() -> void:
	var t := BossSummonTimer.new(6.0, 1.0)
	# Walk 0.5s steps across one full 6.0s cycle: exactly one tick fires.
	var fires: int = 0
	for i: int in range(12):              # 12 * 0.5 = 6.0s
		if t.update(0.5):
			fires += 1
	assert_eq(1, fires, "exactly one summon per 6.0s cycle")


func test_wraps_t_and_returns_idle_after_fire() -> void:
	# A delta that overshoots the interval: fire, wrap _t into [0, interval), reset to idle.
	var t := BossSummonTimer.new(6.0, 1.0)
	assert_true(t.update(6.5), "t=6.5 >= interval -> fire this tick")
	assert_eq(BossSummonTimer.Phase.IDLE, t.phase, "phase resets to idle after firing")
	assert_true(t._t < 6.0, "_t wraps below the interval after firing")
	assert_true(is_equal_approx(t._t, 0.5), "6.5 - 6.0 = 0.5 carried over")


func test_two_cycles_fire_twice() -> void:
	var t := BossSummonTimer.new(6.0, 1.0)
	var fires: int = 0
	for i: int in range(24):              # 24 * 0.5 = 12.0s = two cycles
		if t.update(0.5):
			fires += 1
	assert_eq(2, fires, "two full cycles fire twice")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `BossSummonTimer` is an unresolved identifier (parse error on the new suite); `Failures:` > 0.

- [ ] **Step 3: Implement minimal code**

Create `scripts/gameplay/boss_summon_timer.gd`:

```gdscript
## Pure boss-summon cadence. Advances a single idle→telegraph→fire cycle by delta.
## The cycle length is `interval`; the boss is in TELEGRAPH during the last
## `telegraph` seconds of each cycle (so the arena/HUD can flash a warning ring).
## update() returns true on exactly the tick the summon fires, then wraps _t.
## The arena owns the actual add-spawning; this only owns timing/phase.
class_name BossSummonTimer
extends RefCounted

enum Phase { IDLE, TELEGRAPH }

var phase: int = Phase.IDLE
var _interval: float = 6.0
var _telegraph: float = 1.0
var _t: float = 0.0


func _init(interval: float, telegraph: float) -> void:
	_interval = maxf(0.0001, interval)
	_telegraph = clampf(telegraph, 0.0, _interval)
	_t = 0.0
	phase = Phase.IDLE


## Advance by `delta`. Returns true on the fire tick (once per `interval`). After a
## fire, _t wraps by subtracting one interval and phase resets to IDLE. Otherwise
## phase is TELEGRAPH within the last `telegraph` seconds of the cycle, else IDLE.
func update(delta: float) -> bool:
	_t += delta
	if _t >= _interval:
		_t -= _interval
		phase = Phase.IDLE
		return true
	if _t >= (_interval - _telegraph):
		phase = Phase.TELEGRAPH
	else:
		phase = Phase.IDLE
	return false
```

- [ ] **Step 4: Run to verify PASS**

Run:

```bash
godot --headless --path . --import
godot --headless --path . tests/test_runner.tscn
```

Expected: `--import` exits 0 (the new `class_name` resolves); the runner shows the `test_boss_summon_timer` PASS lines; final line `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/boss_summon_timer.gd scripts/gameplay/boss_summon_timer.gd.uid tests/test_boss_summon_timer.gd
git commit -m "feat(combat): add pure BossSummonTimer idle/telegraph/fire cadence"
```

---

### Task 13: Boss entity

**Files:**
- Create: `scripts/gameplay/boss.gd`
- Test: `tests/test_boss.gd`

> Depends on Task 12 (`BossSummonTimer`). The boss is a single non-pooled `Node2D` that reuses the Enemy move-to-center + contact-timer model and adds the Summon mechanic via an internal `BossSummonTimer`. It emits `boss_spawned` / `boss_health_changed` on the bus so the HUD's boss HP bar can drive itself.

- [ ] **Step 1: Write the failing test**

Create `tests/test_boss.gd`:

```gdscript
## Boss — single non-pooled enemy. spawn sets alive+hp and emits boss_spawned;
## take_damage emits boss_health_changed and kills at 0; update_summon fires on the
## BossSummonTimer cadence; telegraphing() reflects the timer phase; it moves toward
## a point and contact-ticks on a timer like a normal enemy.
extends TestCase

var _bus: Node
var _spawn_log: Array = []
var _health_log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_spawn_log = []
	_health_log = []


## spawn(at, data, hp, contact_dmg, speed_px, r, contact_interval, summon_interval, summon_telegraph)
func _make() -> Boss:
	var b := Boss.new()
	b.spawn(Vector2(0, 0), null, 800, 15, 30.0, 40.0, 1.0, 6.0, 1.0)
	return b


func test_spawn_sets_alive_hp_and_emits_boss_spawned() -> void:
	var cb := func(mx: int) -> void: _spawn_log.append(mx)
	_bus.boss_spawned.connect(cb)
	var b := Boss.new()
	b.spawn(Vector2(50, 60), null, 800, 15, 30.0, 40.0, 1.0, 6.0, 1.0)
	_bus.boss_spawned.disconnect(cb)
	assert_true(b.alive)
	assert_eq(800, b.hp)
	assert_eq(800, b.max_hp)
	assert_eq(40.0, b.radius)
	assert_eq(Vector2(50, 60), b.position)
	assert_eq([800], _spawn_log, "boss_spawned emits max_hp once")
	b.free()


func test_take_damage_emits_health_changed_and_survives() -> void:
	var b := _make()
	var cb := func(cur: int, mx: int) -> void: _health_log.append([cur, mx])
	_bus.boss_health_changed.connect(cb)
	var killed: bool = b.take_damage(300)
	_bus.boss_health_changed.disconnect(cb)
	assert_false(killed, "300 < 800 -> still alive")
	assert_true(b.alive)
	assert_eq(500, b.hp)
	assert_eq([[500, 800]], _health_log)
	b.free()


func test_take_damage_kills_at_zero() -> void:
	var b := _make()
	var killed: bool = b.take_damage(999)
	assert_true(killed, "lethal damage returns true")
	assert_false(b.alive)
	assert_eq(0, b.hp)
	b.free()


func test_update_summon_fires_on_cadence() -> void:
	var b := _make()             # summon_interval 6.0, telegraph 1.0
	var fires: int = 0
	for i: int in range(12):     # 12 * 0.5 = 6.0s = one cycle
		if b.update_summon(0.5):
			fires += 1
	assert_eq(1, fires, "exactly one summon per 6.0s cycle")
	b.free()


func test_telegraphing_reflects_phase() -> void:
	var b := _make()
	b.update_summon(5.0)         # t=5.0 >= (6-1) -> telegraph
	assert_true(b.telegraphing(), "boss telegraphs in the last second")
	b.free()


func test_moves_toward_point_and_contact_ticks() -> void:
	var b := Boss.new()
	b.spawn(Vector2(100, 0), null, 800, 15, 50.0, 40.0, 1.0, 6.0, 1.0)
	b.move_toward_point(Vector2.ZERO, 1.0)      # 50px/s for 1s
	assert_true(b.position.x < 100.0 and b.position.x >= 49.0)
	assert_false(b.update_contact_timer(0.5))
	assert_true(b.update_contact_timer(0.6), "1.1s >= 1.0 interval -> contact due")
	b.free()
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `Boss` is an unresolved identifier (parse error on the new suite); `Failures:` > 0.

- [ ] **Step 3: Implement minimal code**

Create `scripts/gameplay/boss.gd`:

```gdscript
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
```

- [ ] **Step 4: Run to verify PASS**

Run:

```bash
godot --headless --path . --import
godot --headless --path . tests/test_runner.tscn
```

Expected: `--import` exits 0 (the `Boss` and `BossSummonTimer` classes resolve); the runner shows the `test_boss` PASS lines; final line `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/boss.gd scripts/gameplay/boss.gd.uid tests/test_boss.gd
git commit -m "feat(combat): add Boss entity with summon timer + HP signals"
```


---


I have all the context I need. Now I'll write the five Arena tasks (14-18). These rewrite `combat_arena.gd` incrementally. Since the arena has no isolated unit test (needs a live tree), each task's Steps 1/2 state the contract behaviour and assert the suite stays green, with verification via `--import` then the test runner, per the instructions. Note: the full file is rewritten across tasks, but I must give FULL GDScript at each step (no ellipses). I'll build it cumulatively so each task's Step 3 shows the complete file at that point.

Let me verify the EventBus/Boss/Registry APIs I'll call are exactly as in the contract, then author the tasks.

### Task 14: CombatArena rewrite — controller-driven NORMAL waves

**Files:**
- Modify: `scripts/gameplay/combat_arena.gd`
- (No new test file — the arena needs a live scene tree; behaviour is proven by Phase F's `tests/integration_run_loop.gd`. Verification here is: the project imports/parses and the existing unit suite stays green.)

- [ ] **Step 1: State the contract behaviour (no isolated unit test)**

The arena has no standalone unit test (it `add_child`s pooled entities and a `Boss`, so it needs a live tree — the same pattern as M1 Task 11). This task replaces the M1 self-driving arena with the FROZEN controller-driven API. After this task the arena must satisfy:

- `configure(cfg: BalanceConfig, play_rect: Rect2) -> void` — store `cfg` + `play_rect`; build the Hero, the three pools (enemy / projectile / fx) and a single `Boss` child. The signature DROPS the M1 `enemy_data` param.
- `begin_floor(plan: Dictionary, modifiers: FloorModifiers, stat_block: HeroStatBlock) -> void` — store `plan` (and `plan.floor`) + `modifiers`; call `apply_stat_block(stat_block)`; despawn all pooled enemies/projectiles/fx and the boss; reset `_wave_index = 0`; reset hero HP to full `max`.
- `apply_stat_block(stat_block: HeroStatBlock) -> void` — `stats = stat_block.effective(cfg)`; `hero.apply_stats(stats)`; store `_projectile_count`, `_pierce_count`, `_lifesteal`, `_nova_damage` from `stats` (full multishot/pierce/lifesteal/nova are wired in Tasks 15–18; this task only stores them so the field set is final).
- `start_wave(wave_index: int) -> void` — 1-based. For a NORMAL wave (`wave_index < cfg.m2_waves_per_floor`): read `plan.waves[wave_index-1]` (an `Array` of `{archetype_id, count}` dicts) and queue every archetype's enemies into the drip, each carrying floor-+modifier-scaled hp / contact / speed. Emit `EventBus.wave_started(wave_index, cfg.m2_waves_per_floor)`. (The boss branch arrives in Task 16; for now a `wave_index == m2_waves_per_floor` request is a no-op placeholder that still emits `wave_started`.)
- `tick(delta: float) -> void` — drip-spawn queued enemies for the current wave; advance hero fire (single shot this task), projectiles, enemies, contact damage, and fx. NO internal wave auto-advance, NO win/lose detection, NO `arena_finished` signal.
- `current_wave_cleared() -> bool` — spawn quota exhausted AND no live enemies.
- `hero_alive() -> bool`, `hero_health() -> Array` (`[current, max]`), `alive_enemy_count() -> int` (live enemies only this task; the boss term is added in Task 16).

This task's "test" is that the project still imports and the full existing unit suite stays green (the per-archetype scaling math lives in the already-unit-tested `FloorScaling`; the live wave behaviour is asserted by Phase F's `integration_run_loop.gd`).

- [ ] **Step 2: Confirm the suite is green BEFORE the rewrite (baseline)**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0`, exit 0. (This is the pre-change baseline — the M1 arena is still in place and every M2 helper from Phases A–C is already unit-tested.)

- [ ] **Step 3: Rewrite the arena (full GDScript, no placeholders)**

Overwrite `scripts/gameplay/combat_arena.gd` with the controller-driven NORMAL-wave version. (Multishot/pierce/boss/summon/nova-on-boss are layered in by Tasks 15–18; the public API below is already the FROZEN final shape.)

```gdscript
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
	# else: boss wave (Task 16). For now no enemies are queued.

	EventBus.wave_started.emit(wave_index, _cfg.m2_waves_per_floor)


## Advance the whole fight by `delta`.
func tick(delta: float) -> void:
	_drip_spawn(delta)
	_update_hero_fire(delta)
	_update_projectiles(delta)
	_update_enemies(delta)
	_update_fx(delta)


## Player tapped Nova: damage every live enemy at once.
func nova() -> void:
	for e: Enemy in _enemies:
		if not e.alive:
			continue
		_spawn_damage_number(e.position, _nova_damage, DMG_NOVA)
		if e.take_damage(_nova_damage):
			_on_enemy_killed(e)


func hero_alive() -> bool:
	return _hero.alive


func hero_health() -> Array:
	return [_hero.current_hp, _hero.max_hp]


func alive_enemy_count() -> int:
	var c: int = 0
	for e: Enemy in _enemies:
		if e.alive:
			c += 1
	return c


## The current wave is cleared once the drip is exhausted and nothing is alive.
func current_wave_cleared() -> bool:
	if _queue_head < _spawn_queue.size():
		return false
	if not _spawner.quota_met():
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
	var target: Object = Targeting.nearest(_hero.position, _enemies)
	if target == null:
		return
	var dir: Vector2 = (target.position - _hero.position)
	if dir.length() <= 0.001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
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
				_spawn_damage_number(e.position, p.damage, DMG_PROJECTILE)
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
				_spawn_damage_number(_hero.position, e.contact_damage, DMG_CONTACT)
				_hero.take_damage(e.contact_damage)


func _update_fx(delta: float) -> void:
	for d: DamageNumber in _fx:
		if d.alive:
			d.tick(delta)


func _on_enemy_killed(e: Enemy) -> void:
	# e.alive is already false. The controller tallies run gold off this signal.
	EventBus.enemy_killed.emit(e.source_data, _wave_index)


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
```

- [ ] **Step 4: Re-import, then run the suite to verify it stays green**

The arena now references the M2 `class_name`s `FloorScaling`, `FloorModifiers`, `HeroStatBlock`, `EnemyRegistry`, and `Boss` (all built in Phases A–C). A freshly-touched `class_name` graph only resolves after a re-import, so run the import first, then the suite:

```bash
godot --headless --path . --import
godot --headless --path . tests/test_runner.tscn
```
Expected: `--import` exits 0 with no parse errors referencing `combat_arena.gd` (the file resolves all the M2 symbols). The suite prints `Failures: 0`, exit 0 — the M2 helper unit suites (`test_floor_scaling`, `test_floor_modifiers`, `test_card_pool`, `test_hero_stat_block`, `test_boss_summon_timer`, `test_run_economy`, `test_projectile_pierce`, `test_balance_config_m2`) and every M1/M0 suite still pass. (Do NOT use `--check-only`; it hangs on this 4.6.x build.)

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/combat_arena.gd scripts/gameplay/combat_arena.gd.uid
git commit -m "feat(combat): rewrite CombatArena as controller-driven NORMAL-wave arena"
```

---

### Task 15: Hero multishot fan + pierce hit resolution

**Files:**
- Modify: `scripts/gameplay/combat_arena.gd`
- (No new test file — proven by Phase F's `tests/integration_run_loop.gd`; the underlying fan/pierce math is unit-covered by `test_projectile_pierce.gd`.)

- [ ] **Step 1: State the contract behaviour (no isolated unit test)**

This task wires the multishot + pierce stat layer (already stored by `apply_stat_block` in Task 14) into the live fire and hit-resolution path. After this task:

- **Fire** — when `hero.update_fire_timer(delta)` returns true and a target exists, the arena spawns `_projectile_count` projectiles fanned around the aim direction by `cfg.m2_multishot_spread_deg` between adjacent shots (a single shot when `_projectile_count == 1`). Each projectile is spawned with `pierce = _pierce_count` via the M2 `Projectile.spawn(at, direction, speed, dmg, r, pierce)` overload.
- **Pierce hit resolution** — in the projectile/enemy loop, a live projectile that overlaps a live enemy it has NOT already hit (`not proj.has_hit(enemy_id)`) deals `proj.damage`, spawns a yellow number, and records the hit. `proj.record_hit(enemy_id)` returns `true` when the projectile is out of pierces (the caller must `consume()` it and stop), or `false` to keep flying through. A projectile never double-hits the same enemy (the `_hit_ids` guard).
- `apply_stat_block` already stores `_projectile_count` / `_pierce_count` / `_lifesteal` / `_nova_damage` from Task 14 — this task only consumes those fields; the storage contract is unchanged.
- `hero_heal(n)` (added in Task 14) delegates to `hero.heal(n)` and stays as the controller's vitality hook.

The fan/pierce/no-double-hit math is unit-tested in `test_projectile_pierce.gd` (Phase C). The live-arena behaviour is asserted by Phase F's `integration_run_loop.gd`. This task's verification is import + a green suite.

- [ ] **Step 2: Confirm the suite is green (baseline before this change)**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0`, exit 0 (the Task 14 arena plus all helper suites).

- [ ] **Step 3: Replace the fire + projectile-resolution functions (full GDScript)**

In `scripts/gameplay/combat_arena.gd`, replace `_update_hero_fire` and `_update_projectiles` with the multishot + pierce versions. Replace this exact block:

```gdscript
func _update_hero_fire(delta: float) -> void:
	if not _hero.update_fire_timer(delta):
		return
	var target: Object = Targeting.nearest(_hero.position, _enemies)
	if target == null:
		return
	var dir: Vector2 = (target.position - _hero.position)
	if dir.length() <= 0.001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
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
				_spawn_damage_number(e.position, p.damage, DMG_PROJECTILE)
				var killed: bool = e.take_damage(p.damage)
				p.consume()
				if killed:
					_on_enemy_killed(e)
				break
```

with:

```gdscript
func _update_hero_fire(delta: float) -> void:
	if not _hero.update_fire_timer(delta):
		return
	var target: Object = Targeting.nearest(_hero.position, _enemies)
	if target == null:
		return
	var dir: Vector2 = (target.position - _hero.position)
	if dir.length() <= 0.001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	_fire_fan(dir)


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
					break
```

- [ ] **Step 4: Re-import, then run the suite to verify it stays green**

```bash
godot --headless --path . --import
godot --headless --path . tests/test_runner.tscn
```
Expected: `--import` exits 0 (the arena resolves the M2 `Projectile.spawn(..., pierce)` / `has_hit` / `record_hit` overloads). The suite prints `Failures: 0`, exit 0 — `test_projectile_pierce` and every other suite still pass. (Do NOT use `--check-only`.)

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/combat_arena.gd scripts/gameplay/combat_arena.gd.uid
git commit -m "feat(combat): wire multishot fan + pierce hit resolution into CombatArena"
```

---

### Task 16: Boss wave

**Files:**
- Modify: `scripts/gameplay/combat_arena.gd`
- (No new test file — proven by Phase F's `tests/integration_run_loop.gd`.)

- [ ] **Step 1: State the contract behaviour (no isolated unit test)**

This task makes the final wave of a floor spawn and resolve the Boss. After this task:

- `start_wave(wave_index)` — when `wave_index == cfg.m2_waves_per_floor`, instead of queuing a composition, spawn the single `Boss`:
  - `hp = FloorScaling.enemy_hp(cfg.m2_boss_base_hp, 1, plan.floor, 1.0, cfg.m2_floor_hp_growth)` (no per-wave growth on the boss — wave term is 1 with growth 1.0; only the per-floor multiplier applies),
  - `contact = round(cfg.m2_boss_contact_damage * modifiers.enemy_contact_mult)`,
  - `speed = cfg.m2_boss_move_speed_units * cfg.m1_enemy_speed_px_per_unit * modifiers.enemy_speed_mult`,
  - `r = cfg.m2_boss_radius`, `summon_interval = cfg.m2_boss_summon_interval`, `summon_telegraph = cfg.m2_boss_summon_telegraph`,
  - using `EnemyRegistry.get_data("boss")` as `source_data`. `Boss.spawn(...)` emits `EventBus.boss_spawned(max_hp)`. The arena still emits `wave_started(wave_index, cfg.m2_waves_per_floor)`.
- `tick(delta)` — when the boss is alive: move it toward center, apply contact damage to the hero on each contact tick (red number), and resolve projectile hits against the boss exactly like an enemy (overlap + `has_hit`/`record_hit`/pierce). On boss death (`boss.take_damage(...)` returns `true`), emit `EventBus.enemy_killed(boss.source_data, _wave_index)` and apply lifesteal (Task 18 generalises lifesteal; the boss-kill path is included here so the boss wave is self-contained).
- `current_wave_cleared()` — on the boss wave, also requires the boss to be dead.
- `alive_enemy_count()` — adds 1 while the boss is alive.

Boss timing/summons are pure (`BossSummonTimer`, unit-tested) and Summon spawning lands in Task 17. The live boss behaviour is asserted by Phase F's `integration_run_loop.gd`. Verification here is import + a green suite.

- [ ] **Step 2: Confirm the suite is green (baseline before this change)**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0`, exit 0.

- [ ] **Step 3: Add the boss branch, boss tick, and boss-aware clear/count (full GDScript)**

In `scripts/gameplay/combat_arena.gd` make four edits.

(a) In `start_wave`, replace this exact block:

```gdscript
	if wave_index < _cfg.m2_waves_per_floor:
		_queue_normal_wave(wave_index)
	# else: boss wave (Task 16). For now no enemies are queued.

	EventBus.wave_started.emit(wave_index, _cfg.m2_waves_per_floor)
```

with:

```gdscript
	if wave_index < _cfg.m2_waves_per_floor:
		_queue_normal_wave(wave_index)
	else:
		_spawn_boss()

	EventBus.wave_started.emit(wave_index, _cfg.m2_waves_per_floor)
```

(b) After `_queue_normal_wave`, add the boss-spawn helper:

```gdscript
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
```

(c) In `tick`, add the boss update between the enemy update and the fx update. Replace this exact block:

```gdscript
func tick(delta: float) -> void:
	_drip_spawn(delta)
	_update_hero_fire(delta)
	_update_projectiles(delta)
	_update_enemies(delta)
	_update_fx(delta)
```

with:

```gdscript
func tick(delta: float) -> void:
	_drip_spawn(delta)
	_update_hero_fire(delta)
	_update_projectiles(delta)
	_update_enemies(delta)
	_update_boss(delta)
	_update_fx(delta)
```

(d) Update `_update_projectiles` so projectiles also hit the boss, and add the `_update_boss` mover. Replace this exact block:

```gdscript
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
					break
```

with:

```gdscript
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


## Move the boss toward center and apply its contact damage to the hero.
func _update_boss(delta: float) -> void:
	if not _boss.alive:
		return
	_boss.move_toward_point(_center, delta)
	if CombatMath.circles_overlap(_boss.position, _boss.radius, _hero.position, _hero.radius):
		if _boss.update_contact_timer(delta):
			_spawn_damage_number(_hero.position, _boss.contact_damage, DMG_CONTACT)
			_hero.take_damage(_boss.contact_damage)


## Boss died: tally it as a kill and lifesteal off it like any enemy.
func _on_boss_killed() -> void:
	EventBus.enemy_killed.emit(_boss.source_data, _wave_index)
	if _lifesteal > 0:
		_hero.heal(_lifesteal)
```

(e) Make `alive_enemy_count` and `current_wave_cleared` boss-aware. Replace this exact block:

```gdscript
func alive_enemy_count() -> int:
	var c: int = 0
	for e: Enemy in _enemies:
		if e.alive:
			c += 1
	return c


## The current wave is cleared once the drip is exhausted and nothing is alive.
func current_wave_cleared() -> bool:
	if _queue_head < _spawn_queue.size():
		return false
	if not _spawner.quota_met():
		return false
	return alive_enemy_count() == 0
```

with:

```gdscript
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
```

- [ ] **Step 4: Re-import, then run the suite to verify it stays green**

```bash
godot --headless --path . --import
godot --headless --path . tests/test_runner.tscn
```
Expected: `--import` exits 0 (the arena resolves `Boss` and `EnemyRegistry.get_data("boss")` against the authored `boss.tres`). The suite prints `Failures: 0`, exit 0 — every suite still passes. (Do NOT use `--check-only`.)

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/combat_arena.gd scripts/gameplay/combat_arena.gd.uid
git commit -m "feat(combat): add boss wave spawn + movement + projectile/death resolution"
```

---

### Task 17: Boss Summon — ring of adds

**Files:**
- Modify: `scripts/gameplay/combat_arena.gd`
- (No new test file — proven by Phase F's `tests/integration_run_loop.gd`; the cadence is unit-covered by `test_boss_summon_timer.gd`.)

- [ ] **Step 1: State the contract behaviour (no isolated unit test)**

This task makes the boss summon adds. After this task, inside `tick(delta)`, when the boss is alive and `boss.update_summon(delta)` returns `true` (the `BossSummonTimer` fire tick), the arena immediately spawns `cfg.m2_boss_summon_count` adds of archetype `cfg.m2_boss_summon_archetype` on a ring around the boss, scaled through the SAME floor-+modifier path as a normal-wave enemy (`_scaled_spec` at the current `_wave_index`). The summoned adds are pooled enemies and participate in clear detection and `alive_enemy_count()` like any wave enemy. The summon cadence/telegraph is pure and unit-tested (`test_boss_summon_timer.gd`); only the spawning is the arena's job. Verification here is import + a green suite; the live summon is asserted by Phase F.

- [ ] **Step 2: Confirm the suite is green (baseline before this change)**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0`, exit 0.

- [ ] **Step 3: Drive summons from the boss update (full GDScript)**

In `scripts/gameplay/combat_arena.gd`, replace `_update_boss` (added in Task 16) with the summon-aware version. Replace this exact block:

```gdscript
## Move the boss toward center and apply its contact damage to the hero.
func _update_boss(delta: float) -> void:
	if not _boss.alive:
		return
	_boss.move_toward_point(_center, delta)
	if CombatMath.circles_overlap(_boss.position, _boss.radius, _hero.position, _hero.radius):
		if _boss.update_contact_timer(delta):
			_spawn_damage_number(_hero.position, _boss.contact_damage, DMG_CONTACT)
			_hero.take_damage(_boss.contact_damage)
```

with:

```gdscript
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
```

- [ ] **Step 4: Re-import, then run the suite to verify it stays green**

```bash
godot --headless --path . --import
godot --headless --path . tests/test_runner.tscn
```
Expected: `--import` exits 0 (the arena resolves `Boss.update_summon` and `EnemyRegistry.has`). The suite prints `Failures: 0`, exit 0 — `test_boss_summon_timer` and every other suite still pass. (Do NOT use `--check-only`.)

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/combat_arena.gd scripts/gameplay/combat_arena.gd.uid
git commit -m "feat(combat): spawn boss summon adds on a ring via the scaling path"
```

---

### Task 18: Nova hits enemies + boss; unify lifesteal on every kill path

**Files:**
- Modify: `scripts/gameplay/combat_arena.gd`
- (No new test file — proven by Phase F's `tests/integration_run_loop.gd`.)

- [ ] **Step 1: State the contract behaviour (no isolated unit test)**

This task finalises Nova and lifesteal. After this task:

- `nova()` deals `_nova_damage` to every live enemy AND the boss, with purple damage numbers. Each Nova kill emits `EventBus.enemy_killed(...)` and, when `_lifesteal > 0`, heals the hero by `_lifesteal`. (Nova on a dead arena — no live targets — is a harmless no-op.)
- **Lifesteal is applied on EVERY kill path** — projectile-killed enemy, projectile-killed boss, Nova-killed enemy, and Nova-killed boss — by routing every kill through a single `_register_kill(source_data)` helper that emits `enemy_killed` and heals when `_lifesteal > 0`. The projectile-enemy, projectile-boss (`_on_boss_killed`), and enemy-`_on_enemy_killed` paths all funnel through it so the behaviour is identical regardless of how the kill happened.

The live behaviour (Nova clears adds, Nova chunks the boss, siphon/lifesteal heals on kills) is asserted by Phase F's `integration_run_loop.gd`. Verification here is import + a green suite.

- [ ] **Step 2: Confirm the suite is green (baseline before this change)**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0`, exit 0.

- [ ] **Step 3: Route every kill through one lifesteal-aware helper; extend Nova to the boss (full GDScript)**

In `scripts/gameplay/combat_arena.gd` make three edits.

(a) Replace `nova` so it also hits the boss and lifesteals. Replace this exact block:

```gdscript
## Player tapped Nova: damage every live enemy at once.
func nova() -> void:
	for e: Enemy in _enemies:
		if not e.alive:
			continue
		_spawn_damage_number(e.position, _nova_damage, DMG_NOVA)
		if e.take_damage(_nova_damage):
			_on_enemy_killed(e)
```

with:

```gdscript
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
```

(b) Replace `_on_enemy_killed` and `_on_boss_killed` so both funnel through one helper. Replace this exact block:

```gdscript
func _on_enemy_killed(e: Enemy) -> void:
	# e.alive is already false. The controller tallies run gold off this signal.
	EventBus.enemy_killed.emit(e.source_data, _wave_index)
```

with:

```gdscript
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
```

(c) Replace `_on_boss_killed` (added in Task 16) so it routes through the shared helper. Replace this exact block:

```gdscript
## Boss died: tally it as a kill and lifesteal off it like any enemy.
func _on_boss_killed() -> void:
	EventBus.enemy_killed.emit(_boss.source_data, _wave_index)
	if _lifesteal > 0:
		_hero.heal(_lifesteal)
```

with:

```gdscript
## Boss died: tally it as a kill and lifesteal off it like any enemy.
func _on_boss_killed() -> void:
	_register_kill(_boss.source_data)
```

- [ ] **Step 4: Re-import, then run the suite to verify it stays green**

```bash
godot --headless --path . --import
godot --headless --path . tests/test_runner.tscn
```
Expected: `--import` exits 0 (the arena parses and resolves every symbol). The suite prints `Failures: 0`, exit 0 — every suite still passes. (Do NOT use `--check-only`.) The full M2 fight behaviour — multishot/pierce, boss wave, summons, Nova on enemies + boss, and lifesteal on every kill — is proven end-to-end by Phase F's `tests/integration_run_loop.gd`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/combat_arena.gd scripts/gameplay/combat_arena.gd.uid
git commit -m "feat(combat): Nova hits enemies + boss; unify lifesteal on every kill path"
```


---


I now have everything I need: the exact M1 plan format, all the existing APIs, the M2 contract sheet, and the spec. I'll write Tasks 19-26 matching the M1 format precisely.

### Task 19: RunState — floor/run_gold/seed/stat_block

**Files:**
- Create: `scripts/gameplay/run_state.gd`
- Test: `tests/test_run_state.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_run_state.gd`:

```gdscript
## RunState — per-run mutable state: floor, run gold pool, seed, stat block.
extends TestCase


func test_defaults() -> void:
	var rs := RunState.new()
	assert_eq(1, rs.floor)
	assert_eq(0, rs.run_gold)
	assert_eq(0, rs.seed)


func test_seed_value_is_stored() -> void:
	var rs := RunState.new(12345)
	assert_eq(12345, rs.seed)


func test_stat_block_is_initialised() -> void:
	var rs := RunState.new()
	assert_not_null(rs.stat_block)
	assert_true(rs.stat_block is HeroStatBlock)


func test_add_gold_accumulates() -> void:
	var rs := RunState.new()
	rs.add_gold(10)
	rs.add_gold(5)
	assert_eq(15, rs.run_gold)


func test_add_gold_ignores_negatives() -> void:
	var rs := RunState.new()
	rs.add_gold(20)
	rs.add_gold(-50)
	assert_eq(20, rs.run_gold)


func test_add_gold_zero_is_noop() -> void:
	var rs := RunState.new()
	rs.add_gold(0)
	assert_eq(0, rs.run_gold)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `RunState` is an unresolved identifier (parse error on the suite). (If the suite refuses to start, run `godot --headless --path . --import` once, then re-run.)

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/run_state.gd`:

```gdscript
## Per-run mutable state, held in memory for the lifetime of one run (no save).
## Owns the floor counter, the at-risk run-gold pool, the deterministic seed
## (per-floor RNG derives from seed + floor), and the accumulated HeroStatBlock
## that card picks mutate. Pure data (RefCounted) — no scene tree.
class_name RunState
extends RefCounted

var floor: int = 1
var run_gold: int = 0
var seed: int = 0
var stat_block: HeroStatBlock


func _init(seed_value: int = 0) -> void:
	seed = seed_value
	stat_block = HeroStatBlock.new()


## Credit `amount` gold into the at-risk run pool. Negative amounts are ignored.
func add_gold(amount: int) -> void:
	run_gold += maxi(0, amount)
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . --import` then `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_run_state` shows 6 PASS lines, `Failures: 0`. (The `--import` regenerates the global class cache so `RunState` and `HeroStatBlock` resolve; HeroStatBlock already exists from the cards phase.)

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/run_state.gd scripts/gameplay/run_state.gd.uid tests/test_run_state.gd
git commit -m "feat(gameplay): add RunState (floor/run-gold/seed/stat block)"
```

---

### Task 20: CurrencyWallet — drop the enemy_killed auto-credit

**Files:**
- Modify: `scripts/economy/currency_wallet.gd`
- Test: `tests/test_currency_wallet.gd`

> M2's deliberate behaviour change (spec §5): the wallet stops banking kills directly. Gold now accrues to `RunState.run_gold` during a run and is banked once on run end. `add` / `try_spend` / caps / `currency_changed` are untouched — the wallet remains the single authority for *persistent* balances.

- [ ] **Step 1: Update the wallet's test to drop the auto-credit assertions**

In `tests/test_currency_wallet.gd`, delete the two enemy-kill tests and replace them with direct `add`/`try_spend` assertions, and drop the now-unused `_changes` capture of an `enemy_killed` path. Replace the whole file with:

```gdscript
## CurrencyWallet — clamps to cap, refuses bad spends, no auto-credit on kills.
extends TestCase


var _wallet: Node
var _save: Node
var _bus: Node
var _balance: Node
var _test_root: String

# For capturing currency_changed events
var _changes: Array = []


func before_each() -> void:
	_wallet = Engine.get_main_loop().root.get_node("CurrencyWallet")
	_save = Engine.get_main_loop().root.get_node("SaveSystem")
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_balance = Engine.get_main_loop().root.get_node("Balance")

	_test_root = "user://test_wallet_%d/" % Time.get_ticks_usec()
	_save.set_save_root_for_tests(_test_root)
	_save.load_game()

	# Swap in a predictable config for the tests.
	var cfg := BalanceConfig.new()
	cfg.stub_gold_per_kill = 10
	cfg.gold_cap = 1_000_000
	cfg.scrap_cap = 1_000_000
	cfg.essence_cap = 1_000_000
	cfg.essence_shards_cap = 1_000_000
	cfg.ascension_shards_cap = 1_000_000
	cfg.gems_cap = 1_000_000
	_balance.set_config_for_tests(cfg)

	_changes = []
	_bus.currency_changed.connect(_record_change)


func after_each() -> void:
	if _bus.currency_changed.is_connected(_record_change):
		_bus.currency_changed.disconnect(_record_change)
	_save.clear_save_root_for_tests()


func test_starts_at_zero_for_all_currencies() -> void:
	for type: int in Enums.ALL_CURRENCY_TYPES:
		assert_eq(0, _wallet.get_balance(type), "%s should start at 0" % Enums.CURRENCY_TYPE_KEYS[type])


func test_enemy_killed_no_longer_auto_credits_gold() -> void:
	# M2: the wallet ignores enemy_killed entirely; gold accrues to the run pool.
	var enemy := EnemyData.new()
	enemy.id = "test_enemy"
	enemy.gold_reward = 42

	_bus.enemy_killed.emit(enemy, 1)

	assert_eq(0, _wallet.get_balance(Enums.CurrencyType.GOLD))
	assert_true(_changes.is_empty(), "enemy_killed must not raise currency_changed in M2")


func test_add_credits_gold_directly() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 42)
	assert_eq(42, _wallet.get_balance(Enums.CurrencyType.GOLD))


func test_currency_changed_event_fires_on_add_with_old_and_new_values() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 25)
	_wallet.add(Enums.CurrencyType.GOLD, 75)

	assert_eq(2, _changes.size())
	assert_eq([Enums.CurrencyType.GOLD, 0, 25], _changes[0])
	assert_eq([Enums.CurrencyType.GOLD, 25, 100], _changes[1])


func test_add_zero_is_noop_no_event() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 0)
	assert_eq(0, _wallet.get_balance(Enums.CurrencyType.GOLD))
	assert_true(_changes.is_empty())


func test_add_negative_is_ignored_and_logs_error() -> void:
	# push_error surfaces in the log; we just verify no state change.
	_wallet.add(Enums.CurrencyType.GOLD, -1)
	assert_eq(0, _wallet.get_balance(Enums.CurrencyType.GOLD))


func test_try_spend_rejects_insufficient_balance() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 10)
	var ok: bool = _wallet.try_spend(Enums.CurrencyType.GOLD, 50)

	assert_false(ok)
	assert_eq(10, _wallet.get_balance(Enums.CurrencyType.GOLD))


func test_try_spend_rejects_negative_and_zero() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 100)
	assert_false(_wallet.try_spend(Enums.CurrencyType.GOLD, -5))
	assert_false(_wallet.try_spend(Enums.CurrencyType.GOLD, 0))
	assert_eq(100, _wallet.get_balance(Enums.CurrencyType.GOLD))


func test_try_spend_debits_on_success_and_raises_event() -> void:
	_wallet.add(Enums.CurrencyType.GOLD, 100)
	_changes = []

	var ok: bool = _wallet.try_spend(Enums.CurrencyType.GOLD, 30)

	assert_true(ok)
	assert_eq(70, _wallet.get_balance(Enums.CurrencyType.GOLD))
	assert_eq(1, _changes.size())
	assert_eq([Enums.CurrencyType.GOLD, 100, 70], _changes[0])


func test_add_clamps_to_configured_cap() -> void:
	var cap: int = _balance.config.gold_cap
	_wallet.add(Enums.CurrencyType.GOLD, cap - 5)
	_wallet.add(Enums.CurrencyType.GOLD, 1_000)

	assert_eq(cap, _wallet.get_balance(Enums.CurrencyType.GOLD))


func _record_change(type: int, old_value: int, new_value: int) -> void:
	_changes.append([type, old_value, new_value])
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `test_enemy_killed_no_longer_auto_credits_gold` fails: the wallet still credits 42 gold on `enemy_killed` (assert_eq expects 0, got 42; the `_changes` array is non-empty).

- [ ] **Step 3: Remove the auto-credit connection + body**

In `scripts/economy/currency_wallet.gd`, delete the `EventBus.enemy_killed.connect(_on_enemy_killed)` line from `_ready()` (leaving `_ready()` with no body — replace it with `pass`), and delete the `_on_enemy_killed` method entirely. Replace the whole file with:

```gdscript
## Autoload — tracks persistent currency balances; the single authority for caps.
##
## Balances live on `SaveSystem.current`; this wallet is the thin view/policy
## layer over that store. Hydration (ensuring every currency key is present)
## is delegated to SaveData.hydrate().
##
## Addition policy: Add silently clamps to the configured cap in BalanceConfig.
## A dropped reward is worse UX than a silently capped one.
## Negative or zero `add()` is rejected (negative pushes an error).
##
## Spend policy: `try_spend()` rejects negative / zero / insufficient-balance
## requests and returns false without mutating state.
##
## M2: this wallet no longer auto-credits gold on `enemy_killed`. During a run,
## kills accrue to the at-risk run pool (RunState.run_gold); RunController banks
## that pool through `add()` exactly once when the run ends (spec §5).
extends Node


func _ready() -> void:
	pass


func get_balance(type: int) -> int:
	return SaveSystem.current.get_currency(type)


## Credit `amount` to `type`. Clamped to the configured cap.
## Negative amounts push an error and are ignored.
func add(type: int, amount: int) -> void:
	if amount < 0:
		push_error("CurrencyWallet.add: negative amount %d — use try_spend()" % amount)
		return
	if amount == 0:
		return

	var old_value: int = get_balance(type)
	var cap: int = _cap_for(type)
	var new_value: int = old_value + amount
	if new_value > cap:
		new_value = cap
	if new_value == old_value:
		return

	SaveSystem.current.set_currency(type, new_value)
	EventBus.currency_changed.emit(type, old_value, new_value)


## Attempt to spend `amount` of `type`. Returns false without mutating state
## if the balance is insufficient, the amount is negative, or the amount is zero.
func try_spend(type: int, amount: int) -> bool:
	if amount <= 0:
		return false

	var old_value: int = get_balance(type)
	if old_value < amount:
		return false

	var new_value: int = old_value - amount
	SaveSystem.current.set_currency(type, new_value)
	EventBus.currency_changed.emit(type, old_value, new_value)
	return true


func _cap_for(type: int) -> int:
	var cfg: BalanceConfig = Balance.config
	match type:
		Enums.CurrencyType.GOLD: return cfg.gold_cap
		Enums.CurrencyType.SCRAP: return cfg.scrap_cap
		Enums.CurrencyType.ESSENCE: return cfg.essence_cap
		Enums.CurrencyType.ESSENCE_SHARDS: return cfg.essence_shards_cap
		Enums.CurrencyType.ASCENSION_SHARDS: return cfg.ascension_shards_cap
		Enums.CurrencyType.GEMS: return cfg.gems_cap
		_:
			push_warning("CurrencyWallet._cap_for: unknown CurrencyType %d" % type)
			return 0x7FFFFFFFFFFFFFFF  # effectively no cap
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_currency_wallet` shows 11 PASS lines including `test_enemy_killed_no_longer_auto_credits_gold` and `test_add_credits_gold_directly`. `Failures: 0`. (`currency_wallet.gd` is an autoload script with no `class_name`, so no `.uid` change and no `--import` is needed here.)

- [ ] **Step 5: Commit**

```bash
git add scripts/economy/currency_wallet.gd tests/test_currency_wallet.gd
git commit -m "feat(economy): drop wallet enemy_killed gold auto-credit (run-pool model)"
```

---

### Task 21: ChoiceCardOverlay — pick 1 of 3

**Files:**
- Create: `scripts/ui/choice_card_overlay.gd`

> No isolated unit test: the overlay builds Control nodes and needs a live tree (it `add_child`s buttons), and is fully exercised by `integration_run_loop.gd` (Phase F). Verify here that it parses + resolves via `--import` and the suite stays green. It reads names/descriptions from `CardPool` (already built in the cards phase) and emits `card_picked(id)`.

- [ ] **Step 1: Assert the suite is green before the change**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` (baseline — no new test is added for this visual overlay; behaviour is proven in Phase F's `integration_run_loop.gd`).

- [ ] **Step 2: Write the overlay**

Create `scripts/ui/choice_card_overlay.gd`:

```gdscript
## Choice-card overlay (M2). A CanvasLayer that, given up to 3 card ids, shows
## one tappable button per card (name + description from CardPool) and reports
## the pick via `card_picked`. Built programmatically in the M1 LAYOUT style so a
## later customizable-HUD pass is a data swap, not a rewrite (spec §11/§18).
##
## The overlay blocks the Arena tick while shown (RunController stops ticking in
## CARD_PICK). Pausing is gameplay-level — the overlay itself stays interactive.
class_name ChoiceCardOverlay
extends CanvasLayer

signal card_picked(card_id: String)

const CARD_SIZE: Vector2 = Vector2(720, 200)
const CARD_GAP: float = 28.0

var _root: Control
var _dim: ColorRect
var _box: VBoxContainer
var _shown_ids: PackedStringArray = PackedStringArray()


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.78)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_dim)

	var title := Label.new()
	title.text = "Choose an upgrade"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 48)
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.position += Vector2(-360, 120)
	title.custom_minimum_size = Vector2(720, 0)
	_root.add_child(title)

	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", int(CARD_GAP))
	_box.set_anchors_preset(Control.PRESET_CENTER)
	_box.position += Vector2(-CARD_SIZE.x * 0.5, -CARD_SIZE.y * 1.5)
	_root.add_child(_box)

	visible = false


## Build one button per id and show the overlay. Pressing a card emits
## `card_picked(id)` and hides the overlay.
func show_cards(ids: PackedStringArray) -> void:
	_shown_ids = ids
	for child: Node in _box.get_children():
		child.queue_free()

	for id: String in ids:
		var button := Button.new()
		button.custom_minimum_size = CARD_SIZE
		button.text = "%s\n%s" % [CardPool.display_name(id), CardPool.description(id)]
		button.add_theme_font_size_override("font_size", 34)
		button.pressed.connect(_on_card_pressed.bind(id))
		_box.add_child(button)

	visible = true


func hide_overlay() -> void:
	visible = false


## True while the overlay is on screen (integration seam read by integration_run_loop).
func is_showing() -> bool:
	return visible


## The first offered card id, or "" when nothing is shown (integration seam).
func first_card_id() -> String:
	return _shown_ids[0] if _shown_ids.size() > 0 else ""


func _on_card_pressed(card_id: String) -> void:
	visible = false
	card_picked.emit(card_id)
```

- [ ] **Step 3: Verify it parses + resolves and the suite stays green**

Run: `godot --headless --path . --import`
Expected: exit 0, no parse/resolve errors (the `--import` regenerates the global class cache so `ChoiceCardOverlay` resolves; `CardPool` already exists from the cards phase).

Then run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` — the whole suite still passes (the new `class_name` now resolves).

- [ ] **Step 4: Commit**

```bash
git add scripts/ui/choice_card_overlay.gd scripts/ui/choice_card_overlay.gd.uid
git commit -m "feat(ui): add ChoiceCardOverlay (pick 1 of 3 from CardPool)"
```

---

### Task 22: FloorEndOverlay — continue / retreat / summary

**Files:**
- Create: `scripts/ui/floor_end_overlay.gd`

> No isolated unit test (Control-building CanvasLayer, needs a live tree). Verify parse+resolve via `--import` and a green suite; behaviour is proven by `integration_run_loop.gd` in Phase F. Two faces: the post-boss **Continue / Retreat** choice, and the end-of-run **summary** (banked gold + floor reached → tap → MainMenu).

- [ ] **Step 1: Assert the suite is green before the change**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` (baseline — no new unit test; this overlay is visual and is driven by Phase F).

- [ ] **Step 2: Write the overlay**

Create `scripts/ui/floor_end_overlay.gd`:

```gdscript
## Floor-end overlay (M2). Two faces, both CanvasLayer + Control, M1 LAYOUT-style:
##  * show_continue_retreat(run_gold) — after the boss: Continue (next floor) vs
##    Retreat (bank the run pool, end the run). Emits continue_pressed /
##    retreat_pressed.
##  * show_summary(banked, floor_reached) — the end-of-run reward panel; a tap
##    emits `dismissed` (RunController routes to MainMenu).
##
## Blocks the Arena tick while shown (RunController is in FLOOR_END / ENDED).
class_name FloorEndOverlay
extends CanvasLayer

signal continue_pressed
signal retreat_pressed
signal dismissed

enum Mode { NONE, CONTINUE_RETREAT, SUMMARY }

var _mode: int = Mode.NONE
var _root: Control
var _dim: ColorRect
var _title: Label
var _box: VBoxContainer


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.82)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_dim)

	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 52)
	_title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_title.position += Vector2(-360, 160)
	_title.custom_minimum_size = Vector2(720, 0)
	_root.add_child(_title)

	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 28)
	_box.set_anchors_preset(Control.PRESET_CENTER)
	_box.position += Vector2(-180, 0)
	_root.add_child(_box)

	visible = false


## Floor cleared: offer Continue (next floor) or Retreat (bank `run_gold`).
func show_continue_retreat(run_gold: int) -> void:
	_clear_box()
	_mode = Mode.CONTINUE_RETREAT
	_title.text = "Floor Cleared"

	var cont := Button.new()
	cont.text = "Continue"
	cont.custom_minimum_size = Vector2(360, 96)
	cont.add_theme_font_size_override("font_size", 36)
	cont.pressed.connect(_on_continue)
	_box.add_child(cont)

	var retreat := Button.new()
	retreat.text = "Retreat (bank %d)" % run_gold
	retreat.custom_minimum_size = Vector2(360, 96)
	retreat.add_theme_font_size_override("font_size", 36)
	retreat.pressed.connect(_on_retreat)
	_box.add_child(retreat)

	visible = true


## End of run: show the banked gold + floor reached; a tap dismisses to menu.
func show_summary(banked: int, floor_reached: int) -> void:
	_clear_box()
	_mode = Mode.SUMMARY
	_title.text = "Run Over"

	var summary := Label.new()
	summary.text = "Banked %d gold\nReached floor %d" % [banked, floor_reached]
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.add_theme_font_size_override("font_size", 40)
	summary.custom_minimum_size = Vector2(360, 0)
	_box.add_child(summary)

	var tap := Button.new()
	tap.text = "Tap to continue"
	tap.custom_minimum_size = Vector2(360, 96)
	tap.add_theme_font_size_override("font_size", 36)
	tap.pressed.connect(_on_dismissed)
	_box.add_child(tap)

	visible = true


func hide_overlay() -> void:
	visible = false
	_mode = Mode.NONE


## True only while the post-boss Continue/Retreat choice is on screen (integration seam).
func is_showing_continue_retreat() -> bool:
	return visible and _mode == Mode.CONTINUE_RETREAT


func _clear_box() -> void:
	for child: Node in _box.get_children():
		child.queue_free()


func _on_continue() -> void:
	visible = false
	continue_pressed.emit()


func _on_retreat() -> void:
	visible = false
	retreat_pressed.emit()


func _on_dismissed() -> void:
	visible = false
	dismissed.emit()
```

- [ ] **Step 3: Verify it parses + resolves and the suite stays green**

Run: `godot --headless --path . --import`
Expected: exit 0, no parse/resolve errors (`FloorEndOverlay` resolves after the cache regenerates).

Then run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` — the whole suite still passes.

- [ ] **Step 4: Commit**

```bash
git add scripts/ui/floor_end_overlay.gd scripts/ui/floor_end_overlay.gd.uid
git commit -m "feat(ui): add FloorEndOverlay (continue/retreat + run summary)"
```

---

### Task 23: CombatHud extensions — floor / wave-N-of-total / boss HP / run-gold

**Files:**
- Modify: `scripts/ui/combat_hud.gd`

> No isolated unit test (the HUD is a CanvasLayer that needs a live tree and reads EventBus). Verify parse+resolve via `--import` and a green suite; the HUD's wiring is exercised by `integration_run_loop.gd` (Phase F). This keeps M1's `nova_pressed` / `LAYOUT` / `setup` / `update_enemies_left` intact and adds: a `floor` LAYOUT element + `set_floor(n)` driven by `floor_started`; the wave tracker reading the `total` param (now `Wave N/10`); a hidden boss HP bar shown on `boss_spawned` and driven by `boss_health_changed`; and the gold ticker repointed from `currency_changed` to `run_gold_changed`.

- [ ] **Step 1: Assert the suite is green before the change**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` (baseline — the HUD has no isolated unit; its EventBus wiring is proven in Phase F).

- [ ] **Step 2: Rewrite the HUD with the M2 elements**

Replace the whole of `scripts/ui/combat_hud.gd` with:

```gdscript
## Combat HUD (M2). A CanvasLayer that subscribes to EventBus and renders HP,
## floor, wave progress, an at-risk run-gold ticker, an enemies-left pill, a boss
## HP bar, and the Nova button.
##
## Each element's position/scale/opacity comes from LAYOUT so a later
## customizable-HUD pass (spec §11/§18) is "feed a different dictionary", not a
## rewrite. M2 ships this one default layout.
##
## M2 changes vs M1: + floor indicator (floor_started), Wave N/10 (total comes
## from wave_started), a boss HP bar (boss_spawned / boss_health_changed), and
## the gold ticker now shows the at-risk run pool (run_gold_changed, not
## currency_changed).
class_name CombatHud
extends CanvasLayer

signal nova_pressed

## Per-element layout. anchor is a Control preset; offset is from that anchor.
const LAYOUT: Dictionary = {
	"hp":       {"offset": Vector2(24, 20),   "scale": 1.0, "opacity": 1.0},
	"floor":    {"offset": Vector2(0, 18),    "scale": 1.0, "opacity": 1.0},
	"wave":     {"offset": Vector2(0, 58),    "scale": 1.0, "opacity": 1.0},
	"gold":     {"offset": Vector2(-24, 20),  "scale": 1.0, "opacity": 1.0},
	"enemies":  {"offset": Vector2(24, 64),   "scale": 1.0, "opacity": 1.0},
	"boss":     {"offset": Vector2(0, 104),   "scale": 1.0, "opacity": 1.0},
	"nova":     {"offset": Vector2(0, -150),  "scale": 1.0, "opacity": 1.0},
}

const BOSS_BAR_SIZE: Vector2 = Vector2(640, 28)
const BOSS_BAR_BG: Color = Color(0.15, 0.05, 0.06, 0.9)
const BOSS_BAR_FILL: Color = Color(0.86, 0.2, 0.24, 1.0)

var _hp_label: Label
var _floor_label: Label
var _wave_label: Label
var _gold_label: Label
var _enemies_label: Label
var _nova_button: Button

var _boss_bar_bg: ColorRect
var _boss_bar_fill: ColorRect

var _nova_cooldown: float = 6.0
var _nova_ready_at: float = 0.0
var _elapsed: float = 0.0
var _total_waves: int = 1
var _floor: int = 1


func setup(cfg: BalanceConfig, total_waves: int) -> void:
	_nova_cooldown = cfg.m1_nova_cooldown
	_total_waves = total_waves


func _ready() -> void:
	_hp_label = _make_label("hp", Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)
	_floor_label = _make_label("floor", Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	_wave_label = _make_label("wave", Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	_gold_label = _make_label("gold", Control.PRESET_TOP_RIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	_enemies_label = _make_label("enemies", Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)

	_make_boss_bar()

	_nova_button = Button.new()
	_nova_button.text = "NOVA"
	_nova_button.custom_minimum_size = Vector2(180, 96)
	_apply_layout(_nova_button, "nova", Control.PRESET_CENTER_BOTTOM)
	_nova_button.pressed.connect(func() -> void: _on_nova_pressed())
	add_child(_nova_button)

	# Initial text + subscriptions.
	_hp_label.text = "HP --/--"
	_floor_label.text = "Floor %d" % _floor
	_gold_label.text = "Gold 0"
	_enemies_label.text = ""
	_wave_label.text = ""

	EventBus.player_health_changed.connect(_on_health)
	EventBus.floor_started.connect(_on_floor_started)
	EventBus.floor_cleared.connect(_on_floor_cleared)
	EventBus.wave_started.connect(_on_wave_started)
	EventBus.wave_cleared.connect(_on_wave_cleared)
	EventBus.run_gold_changed.connect(_on_run_gold_changed)
	EventBus.boss_spawned.connect(_on_boss_spawned)
	EventBus.boss_health_changed.connect(_on_boss_health_changed)

	# Run pool starts empty.
	_on_run_gold_changed(0)


func _process(delta: float) -> void:
	_elapsed += delta
	var remaining: float = _nova_ready_at - _elapsed
	if remaining > 0.0:
		_nova_button.disabled = true
		_nova_button.text = "NOVA  %0.1fs" % remaining
	else:
		_nova_button.disabled = false
		_nova_button.text = "NOVA"


func update_enemies_left(n: int) -> void:
	_enemies_label.text = "%d left" % n


## Set the floor indicator directly (also driven by floor_started).
func set_floor(n: int) -> void:
	_floor = n
	_floor_label.text = "Floor %d" % n


func _on_nova_pressed() -> void:
	if _elapsed < _nova_ready_at:
		return
	_nova_ready_at = _elapsed + _nova_cooldown
	nova_pressed.emit()


func _on_health(current: int, maximum: int) -> void:
	_hp_label.text = "HP %d/%d" % [current, maximum]


func _on_floor_started(floor_number: int, _modifiers: PackedStringArray) -> void:
	set_floor(floor_number)
	_hide_boss_bar()


func _on_floor_cleared(_floor_number: int) -> void:
	_hide_boss_bar()


func _on_wave_started(wave_number: int, total_waves: int) -> void:
	_total_waves = total_waves
	_wave_label.text = "Wave %d/%d" % [wave_number, total_waves]


func _on_wave_cleared(_wave_number: int) -> void:
	pass


func _on_run_gold_changed(run_pool: int) -> void:
	_gold_label.text = "Gold %d" % run_pool


func _on_boss_spawned(max_hp: int) -> void:
	_boss_bar_bg.visible = true
	_boss_bar_fill.visible = true
	_set_boss_fill(max_hp, max_hp)


func _on_boss_health_changed(current: int, maximum: int) -> void:
	_set_boss_fill(current, maximum)
	if current <= 0:
		_hide_boss_bar()


func _set_boss_fill(current: int, maximum: int) -> void:
	var frac: float = 0.0
	if maximum > 0:
		frac = clampf(float(current) / float(maximum), 0.0, 1.0)
	_boss_bar_fill.size = Vector2(BOSS_BAR_SIZE.x * frac, BOSS_BAR_SIZE.y)


func _hide_boss_bar() -> void:
	_boss_bar_bg.visible = false
	_boss_bar_fill.visible = false


func _make_boss_bar() -> void:
	_boss_bar_bg = ColorRect.new()
	_boss_bar_bg.color = BOSS_BAR_BG
	_boss_bar_bg.custom_minimum_size = BOSS_BAR_SIZE
	_boss_bar_bg.size = BOSS_BAR_SIZE
	_apply_layout(_boss_bar_bg, "boss", Control.PRESET_CENTER_TOP)
	_boss_bar_bg.position += Vector2(-BOSS_BAR_SIZE.x * 0.5, 0)
	_boss_bar_bg.visible = false
	add_child(_boss_bar_bg)

	_boss_bar_fill = ColorRect.new()
	_boss_bar_fill.color = BOSS_BAR_FILL
	_boss_bar_fill.size = BOSS_BAR_SIZE
	_boss_bar_fill.position = _boss_bar_bg.position
	_boss_bar_fill.visible = false
	add_child(_boss_bar_fill)


func _make_label(key: String, preset: int, align: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", 32)
	_apply_layout(l, key, preset)
	add_child(l)
	return l


func _apply_layout(c: Control, key: String, preset: int) -> void:
	c.set_anchors_preset(preset)
	var entry: Dictionary = LAYOUT[key]
	c.position += entry["offset"]
	c.scale = Vector2.ONE * float(entry["scale"])
	c.modulate.a = float(entry["opacity"])
```

- [ ] **Step 3: Verify it parses + resolves and the suite stays green**

Run: `godot --headless --path . --import`
Expected: exit 0, no parse/resolve errors (the HUD references `floor_started`, `floor_cleared`, `run_gold_changed`, `boss_spawned`, `boss_health_changed` — all added to EventBus in Phase A — so they resolve).

Then run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` — the whole suite still passes.

- [ ] **Step 4: Commit**

```bash
git add scripts/ui/combat_hud.gd
git commit -m "feat(ui): extend CombatHud (floor / Wave N-of-10 / boss HP / run-gold)"
```

---

### Task 24: RunController rewrite — phase machine, floor begin, tick poll, wave clear, kill tally

**Files:**
- Modify: `scripts/gameplay/run_controller.gd`

> No isolated unit test (the controller is the run-scene root; it needs a live tree, autoloads, and the Arena). Verify parse+resolve via `--import` and a green suite; the full loop is proven by `integration_run_loop.gd` (Phase F). This task lands the skeleton: `RunPhase` enum, `_ready` wiring (cfg validate, RunState, Arena, HUD, overlays, EventBus connections, `run_started`, `_begin_floor`), `_begin_floor`, the `_physics_process` tick + hero-death + wave-clear poll, `_on_wave_cleared`, `_advance_wave`, and the `_on_enemy_killed` gold tally feeding `run_gold_changed`. The card-pick and floor-end bodies are stubbed here as no-ops that immediately advance, then fleshed out in Tasks 25 and 26 (so this task parses, resolves, and leaves the suite green on its own).

- [ ] **Step 1: Assert the suite is green before the change**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` (baseline — the controller has no unit; its behaviour is proven by Phase F's `integration_run_loop.gd`).

- [ ] **Step 2: Write the controller (skeleton with stubbed card/floor-end hooks)**

Replace the whole of `scripts/gameplay/run_controller.gd` with:

```gdscript
## Root of run.tscn (M2). The run-level state machine above the per-floor
## CombatArena tick-sim. Owns RunState, drives the Arena via _physics_process,
## tallies kill gold into the at-risk run pool, and (Tasks 25/26) runs the card
## picks, floor-end continue/retreat, and banking.
##
## Pausing is gameplay-level: in CARD_PICK / FLOOR_END / ENDED the Arena simply
## isn't ticked (no get_tree().paused), so overlays stay interactive.
extends Node2D

const MAIN_MENU_SCENE_PATH: String = "res://scenes/main_menu.tscn"
const CONFIG_PATH: String = "res://assets/config/balance_config.tres"
const DEFAULT_SEED: int = 1337

enum RunPhase { FLOOR_INTRO, FIGHTING, CARD_PICK, BOSS, FLOOR_END, ENDED }

var _cfg: BalanceConfig
var run_state: RunState
var _modifiers: FloorModifiers

var _arena: CombatArena
var _hud: CombatHud
var choice_card_overlay: ChoiceCardOverlay
var floor_end_overlay: FloorEndOverlay

var _phase: int = RunPhase.FLOOR_INTRO
var _wave: int = 0
var _pending_after: String = ""
var _rng := RandomNumberGenerator.new()

## Test seam: when >= 0, overrides DEFAULT_SEED (integration_run_loop sets this via
## `.set("injected_seed", ...)` before the node enters the tree, i.e. before _ready).
var injected_seed: int = -1


func _ready() -> void:
	_cfg = load(CONFIG_PATH) as BalanceConfig
	_cfg.m1_validate()
	_cfg.m2_validate()

	var seed_value: int = injected_seed if injected_seed >= 0 else DEFAULT_SEED
	run_state = RunState.new(seed_value)
	_rng.seed = run_state.seed

	_arena = CombatArena.new()
	add_child(_arena)
	_arena.configure(_cfg, _play_rect())

	_hud = CombatHud.new()
	_hud.setup(_cfg, _cfg.m2_waves_per_floor)
	add_child(_hud)
	_hud.nova_pressed.connect(func() -> void: _arena.nova())

	choice_card_overlay = ChoiceCardOverlay.new()
	add_child(choice_card_overlay)
	choice_card_overlay.card_picked.connect(_on_card_picked)

	floor_end_overlay = FloorEndOverlay.new()
	add_child(floor_end_overlay)
	floor_end_overlay.continue_pressed.connect(_on_continue_pressed)
	floor_end_overlay.retreat_pressed.connect(_on_retreat_pressed)
	floor_end_overlay.dismissed.connect(_on_summary_dismissed)

	EventBus.enemy_killed.connect(_on_enemy_killed)
	EventBus.run_started.emit()
	_begin_floor()


func _physics_process(delta: float) -> void:
	if _phase != RunPhase.FIGHTING and _phase != RunPhase.BOSS:
		return
	_arena.tick(delta)
	_hud.update_enemies_left(_arena.alive_enemy_count())
	if not _arena.hero_alive():
		_end_run(true)
	elif _arena.current_wave_cleared():
		_on_wave_cleared()


func _play_rect() -> Rect2:
	# Full viewport minus top HUD band and bottom button band (M1 values).
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var top_band: float = 110.0
	var bottom_band: float = 220.0
	return Rect2(Vector2(0, top_band), Vector2(vp.x, vp.y - top_band - bottom_band))


func _begin_floor() -> void:
	var rng: RandomNumberGenerator = FloorGenerator.make_rng(run_state.seed, run_state.floor)
	var plan: Dictionary = FloorGenerator.generate(run_state.floor, rng, _cfg)
	_modifiers = FloorModifiers.new(plan.modifiers, _cfg)
	EventBus.floor_started.emit(run_state.floor, plan.modifiers)
	_arena.begin_floor(plan, _modifiers, run_state.stat_block)
	_wave = 1
	_arena.start_wave(1)
	_phase = RunPhase.BOSS if _wave == _cfg.m2_waves_per_floor else RunPhase.FIGHTING


func _on_wave_cleared() -> void:
	EventBus.wave_cleared.emit(_wave)
	if _wave == _cfg.m2_waves_per_floor:
		EventBus.floor_cleared.emit(run_state.floor)
		_open_card_pick("floor_end")
	elif _wave % 5 == 0:
		_open_card_pick("next_wave")
	else:
		_advance_wave()


func _advance_wave() -> void:
	_wave += 1
	_arena.start_wave(_wave)
	_phase = RunPhase.BOSS if _wave == _cfg.m2_waves_per_floor else RunPhase.FIGHTING


func _on_enemy_killed(data: EnemyData, _wave_n: int) -> void:
	if data == null:
		return
	var g: int = data.gold_reward if data.gold_reward > 0 else _cfg.stub_gold_per_kill
	g = int(round(g * _modifiers.gold_mult))
	run_state.add_gold(g)
	EventBus.run_gold_changed.emit(run_state.run_gold)


# -------- card pick (fleshed out in Task 25) --------

func _open_card_pick(after: String) -> void:
	_phase = RunPhase.CARD_PICK
	_pending_after = after
	# Task 25 replaces this stub with a real CardPool.draw + overlay show.
	_resume_after_card()


func _on_card_picked(_card_id: String) -> void:
	# Task 25 replaces this stub with CardPool.apply + re-seed + vitality heal.
	_resume_after_card()


func _resume_after_card() -> void:
	if _pending_after == "floor_end":
		_open_floor_end()
	else:
		_advance_wave()


# -------- floor end + banking (fleshed out in Task 26) --------

func _open_floor_end() -> void:
	_phase = RunPhase.FLOOR_END
	# Task 26 replaces this stub with the continue/retreat overlay.
	_on_continue_pressed()


func _on_continue_pressed() -> void:
	run_state.floor += 1
	_begin_floor()


func _on_retreat_pressed() -> void:
	_end_run(false)


func _end_run(died: bool) -> void:
	# Task 26 replaces this stub with RunEconomy banking + summary.
	_phase = RunPhase.ENDED
	EventBus.run_ended.emit(died)


func _on_summary_dismissed() -> void:
	EventBus.scene_transition_requested.emit(MAIN_MENU_SCENE_PATH)
```

- [ ] **Step 3: Verify it parses + resolves and the suite stays green**

Run: `godot --headless --path . --import`
Expected: exit 0, no parse/resolve errors (every referenced symbol — `RunState`, `FloorModifiers`, `CombatArena`, `CombatHud`, `ChoiceCardOverlay`, `FloorEndOverlay`, `FloorGenerator`, `BalanceConfig.m2_validate` / `m2_waves_per_floor`, EventBus's new signals — exists from Phases A–E).

Then run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` — the whole suite still passes (the controller is not exercised by any unit; it resolves and the scene still boots).

- [ ] **Step 4: Commit**

```bash
git add scripts/gameplay/run_controller.gd
git commit -m "feat(gameplay): rewrite RunController state machine (floor loop + kill tally)"
```

---

### Task 25: RunController card-pick integration

**Files:**
- Modify: `scripts/gameplay/run_controller.gd`

> No isolated unit test (live tree + Arena + overlay). Verify parse+resolve via `--import` and a green suite; the card beat is proven by `integration_run_loop.gd` (Phase F). This replaces Task 24's card stubs with the real flow: draw `m2_card_draw_count` ids via `CardPool.draw` (respecting caps off `run_state.stat_block`), show the overlay, and on pick apply the card into `run_state.stat_block`, re-seed the Arena's hero via `arena.apply_stat_block`, heal `m2_card_max_hp_step` through `arena.hero_heal` when `vitality` was picked, emit `card_chosen`, hide the overlay, then resume (floor-end or next wave).

- [ ] **Step 1: Assert the suite is green before the change**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` (baseline — proven in Phase F, not by a unit).

- [ ] **Step 2: Replace the card-pick stubs with the real flow**

In `scripts/gameplay/run_controller.gd`, replace the `_open_card_pick`, `_on_card_picked`, and `_resume_after_card` functions (the three under the `# -------- card pick` comment) with:

```gdscript
# -------- card pick --------

func _open_card_pick(after: String) -> void:
	_phase = RunPhase.CARD_PICK
	_pending_after = after
	var ids: PackedStringArray = CardPool.draw(_rng, _cfg.m2_card_draw_count, run_state.stat_block, _cfg)
	if ids.is_empty():
		# Nothing eligible to offer (all caps reached): skip straight to resume.
		_resume_after_card()
		return
	choice_card_overlay.show_cards(ids)


func _on_card_picked(card_id: String) -> void:
	if _phase != RunPhase.CARD_PICK:
		return
	CardPool.apply(card_id, run_state.stat_block, _cfg)
	_arena.apply_stat_block(run_state.stat_block)
	if card_id == "vitality":
		_arena.hero_heal(_cfg.m2_card_max_hp_step)
	EventBus.card_chosen.emit(card_id)
	choice_card_overlay.hide_overlay()
	_resume_after_card()


func _resume_after_card() -> void:
	if _pending_after == "floor_end":
		_open_floor_end()
	else:
		_advance_wave()
```

- [ ] **Step 3: Verify it parses + resolves and the suite stays green**

Run: `godot --headless --path . --import`
Expected: exit 0, no parse/resolve errors (`CardPool.draw` / `CardPool.apply`, `CombatArena.apply_stat_block` / `hero_heal`, and `EventBus.card_chosen` all exist from the cards / Arena / Phase A work).

Then run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` — the whole suite still passes.

- [ ] **Step 4: Commit**

```bash
git add scripts/gameplay/run_controller.gd
git commit -m "feat(gameplay): wire RunController card pick (draw/apply/re-seed/heal)"
```

---

### Task 26: RunController floor-end + banking

**Files:**
- Modify: `scripts/gameplay/run_controller.gd`

> No isolated unit test (live tree + autoloads + overlay). Verify parse+resolve via `--import` and a green suite; the continue/retreat/death-bank paths are proven by `integration_run_loop.gd` (Phase F). This replaces Task 24's floor-end / end-run stubs with the real overlay-driven flow: `_open_floor_end` shows continue/retreat against the current run pool; Continue increments the floor and regenerates; Retreat ends the run banking 100%; `_end_run` banks via `RunEconomy.bank_amount` (death = `m2_death_bank_fraction`, retreat = 1.0), credits the persistent `CurrencyWallet`, emits `run_banked` then `run_ended`, and shows the summary; dismissing the summary routes to MainMenu.

- [ ] **Step 1: Assert the suite is green before the change**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` (baseline — banking is proven in Phase F, not by a unit).

- [ ] **Step 2: Replace the floor-end + end-run stubs with the real flow**

In `scripts/gameplay/run_controller.gd`, replace the `_open_floor_end`, `_on_continue_pressed`, `_on_retreat_pressed`, `_end_run`, and `_on_summary_dismissed` functions (the block under the `# -------- floor end + banking` comment) with:

```gdscript
# -------- floor end + banking --------

func _open_floor_end() -> void:
	_phase = RunPhase.FLOOR_END
	floor_end_overlay.show_continue_retreat(run_state.run_gold)


func _on_continue_pressed() -> void:
	if _phase != RunPhase.FLOOR_END:
		return
	floor_end_overlay.hide_overlay()
	run_state.floor += 1
	_begin_floor()


func _on_retreat_pressed() -> void:
	if _phase != RunPhase.FLOOR_END:
		return
	floor_end_overlay.hide_overlay()
	_end_run(false)


func _end_run(died: bool) -> void:
	if _phase == RunPhase.ENDED:
		return
	_phase = RunPhase.ENDED
	var frac: float = _cfg.m2_death_bank_fraction if died else 1.0
	var banked: int = RunEconomy.bank_amount(run_state.run_gold, frac)
	CurrencyWallet.add(Enums.CurrencyType.GOLD, banked)
	EventBus.run_banked.emit(banked, died)
	EventBus.run_ended.emit(died)
	floor_end_overlay.show_summary(banked, run_state.floor)


func _on_summary_dismissed() -> void:
	EventBus.scene_transition_requested.emit(MAIN_MENU_SCENE_PATH)
```

- [ ] **Step 3: Verify it parses + resolves and the suite stays green**

Run: `godot --headless --path . --import`
Expected: exit 0, no parse/resolve errors (`RunEconomy.bank_amount`, `CurrencyWallet.add`, `Enums.CurrencyType.GOLD`, and EventBus's `run_banked` / `run_ended` all resolve).

Then run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` — the whole suite still passes.

Then boot-check the scene still loads cleanly: `godot --headless --path . --quit-after 5`
Expected: boots, no errors referencing `run_controller.gd` or `run.tscn` (the run scene's root script now resolves all its M2 dependencies).

- [ ] **Step 4: Commit**

```bash
git add scripts/gameplay/run_controller.gd
git commit -m "feat(gameplay): wire RunController floor-end + banking (RunEconomy + wallet)"
```


---


I have everything I need. The runner auto-discovers `tests/test_*.gd`, so Task 30 will note that integration scripts (not `test_*` prefixed) are run separately. Now I'll write the five tasks (27-31) matching the M1 plan format exactly.

```markdown
### Task 27: Rewrite integration_combat.gd for the run-pool economy

**Files:**
- Modify: `tests/integration_combat.gd`

> M2 changes the economy: `CurrencyWallet` no longer auto-credits gold on `enemy_killed` (Phase E drops that connection), and the M1 `CombatArena` API is gone (its `configure` dropped the `enemy_data` param, it no longer has `start()` / `arena_finished`, and it never banks gold). This rewrite drives a full single-floor run through `RunController` instead of the bare arena, and asserts the new run-pool model: during the run gold accrues to the **run pool** (observed via `EventBus.run_gold_changed`), the **wallet does not move**, and the wallet only changes once the run banks. The M1 deferred-load lesson still applies: load any class that references an autoload global (here `RunController`) at RUNTIME inside the running tree, never at compile time in `--script` mode.

- [ ] **Step 1: Write the failing test**

Overwrite `tests/integration_combat.gd`:

```gdscript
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
		_maybe_retreat()
		_ticks += 1
		if _wallet_during_run == 0 and not _run_gold_log.is_empty() and _run_gold_log[-1] > 0:
			_wallet_during_run = _gold()
		if not _banked_log.is_empty() or _ticks >= MAX_TICKS:
			return true
	return false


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
```

- [ ] **Step 2: Run to verify it FAILS**

Run: `godot --headless --path . --script tests/integration_combat.gd`
Expected failure: the script aborts or exits 1 because the M2 `RunController` / `floor_end_overlay` / `run_gold_changed` / `run_banked` symbols are not yet built (parse error "Identifier not found" or a non-zero exit with `FAIL` lines). This test is authored last in the milestone, so when run before the rest of M2 it must NOT print `Combat (run-pool) integration OK.`.

- [ ] **Step 3: No production code in this task**

This task only rewrites the integration script. All production symbols it exercises (`RunController`, `FloorEndOverlay.is_showing_continue_retreat()`/`retreat_pressed`, `EventBus.run_gold_changed`/`run_banked`, the rewritten `CombatArena`, the dropped wallet auto-credit) are delivered by Phases A–E. There is nothing to implement here beyond the test itself.

> `FloorEndOverlay.is_showing_continue_retreat()` is provided by Task 22 (it returns `visible and _mode == Mode.CONTINUE_RETREAT`); this test only observes that state, it never owns it.

- [ ] **Step 4: Run to verify PASS**

Run: `godot --headless --path . --script tests/integration_combat.gd`
Expected: a series of `ok ...` lines, then `Combat (run-pool) integration OK.` and exit 0. Confirms gold accrued to the run pool, the wallet stayed flat during the fight, and the wallet moved once by the banked amount on retreat.

- [ ] **Step 5: Commit**

```bash
git add tests/integration_combat.gd tests/integration_combat.gd.uid
git commit -m "test(combat): rewrite combat integration for the M2 run-pool economy"
```

---

### Task 28: Update integration_scene_flow.gd for the M2 Run HUD

**Files:**
- Modify: `tests/integration_scene_flow.gd`

> The M0/M1 boot plumbing is unchanged (Bootstrap → MainMenu → Start Run → Run), so the first three steps stay. M2 only changes what the Run scene shows on entry: the HUD now renders a **floor** indicator, a **wave N/<total>** tracker, and a **run-gold** ticker (driven by `run_gold_changed`, not `currency_changed`). This update keeps the existing `run_started` assertion and additionally proves the run actually starts a floor by asserting `floor_started` fires on entering Run.

- [ ] **Step 1: Add the `floor_started` listener and assert it on entering Run**

In `tests/integration_scene_flow.gd`, add a `floor_started` subscription alongside the existing ones in `_setup()`. Replace the existing subscription block (the four `bus.*.connect(...)` lines) with:

```gdscript
	bus.game_booted.connect(func() -> void: _events.append("game_booted"))
	bus.run_started.connect(func() -> void: _events.append("run_started"))
	bus.run_ended.connect(func(died: bool) -> void: _events.append("run_ended:%s" % died))
	bus.scene_transition_requested.connect(func(p: String) -> void: _events.append("transition:%s" % p))
	bus.floor_started.connect(func(floor_number: int, _mods: PackedStringArray) -> void: _events.append("floor_started:%d" % floor_number))
```

- [ ] **Step 2: Assert `floor_started` in the Run step**

In `tests/integration_scene_flow.gd`, replace the `3:` arm of the `match _step:` block with the version that also checks `floor_started`:

```gdscript
		3:
			# Combat scene builds its HUD on _ready; confirm a HUD button (Nova) shows
			# up and that the run actually started a floor. Combat behaviour itself is
			# covered by integration_combat.gd / integration_run_loop.gd.
			var button: Button = _find_button(current_scene)
			if button == null:
				return false   # HUD not built yet
			if not _events.has("run_started"):
				_fail("run_started did not fire on entering Run")
				_finish()
				return true
			if not _events.has("floor_started:1"):
				_fail("floor_started(1) did not fire on entering Run")
				_finish()
				return true
			_advance("Run HUD present + run_started + floor_started(1) fired")
```

- [ ] **Step 3: Add `floor_started:1` to the expected-events list**

In `tests/integration_scene_flow.gd`, replace the `expected_first` array in `_finish()` with:

```gdscript
	var expected_first: Array[String] = [
		"game_booted",
		"transition:" + MAIN_MENU_PATH,
		"transition:" + RUN_PATH,
		"run_started",
		"floor_started:1",
	]
```

- [ ] **Step 4: Run the integration smoke**

Run: `godot --headless --path . --script tests/integration_scene_flow.gd`
Expected: prints `STEP 0..3`, an event log including `run_started` and `floor_started:1`, then `Integration smoke OK.` and exit 0.

> If it fails before the rest of M2 lands, the failure is `floor_started` being an unknown signal or the M2 `RunController` not emitting it — both delivered by Phase A (EventBus signal) and Phase E (controller). Re-run after those.

- [ ] **Step 5: Commit**

```bash
git add tests/integration_scene_flow.gd tests/integration_scene_flow.gd.uid
git commit -m "test(scene): assert floor_started + M2 HUD on entering Run"
```

---

### Task 29: New integration_run_loop.gd — full headless run

**Files:**
- Create: `tests/integration_run_loop.gd`

> The device-free proxy for the milestone exit bar. Drives a real `RunController` through a full floor with an injected seed and a config tuned so the run is deterministic and fast: clear 10 waves of floor 1 (mixed archetypes present), assert a card pick is offered after wave 5 and after wave 10, assert the chosen card changes the hero's `effective()`, assert the boss spawns (`boss_spawned`) and summons adds, the boss dies → `floor_cleared`; then a **Continue** path proves floor-2 enemies are tougher (scaling), a separate **Retreat** path banks 100%, and a separate **Death** path banks 50%. Three independent sub-runs (one controller each) keep the wallet/pool bookkeeping clean. M1 deferred-load lesson applies: load `RunController` at RUNTIME inside the running tree.

- [ ] **Step 1: Write the failing test**

Create `tests/integration_run_loop.gd`:

```gdscript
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

# Card-effect proof (sub-run A).
var _hero_damage_before_card: int = -1
var _hero_damage_after_card: int = -1
var _card_pick_count: int = 0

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
			_wallet_before = _gold()
			_start_controller(_run_config(), SEED_VALUE)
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
			_wallet_before = _gold()
			_start_controller(_death_config(), SEED_VALUE)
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
		# Capture hero effective damage immediately around the FIRST pick.
		if _card_pick_count == 0:
			_hero_damage_before_card = _hero_effective_damage()
		overlay.card_picked.emit(id)
		_card_pick_count += 1
		if _card_pick_count == 1:
			_hero_damage_after_card = _hero_effective_damage()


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


func _hero_effective_damage() -> int:
	# RunController exposes the live RunState; recompute effective() so the assert
	# reads the same path the arena re-seeds the hero from.
	var rs: Object = _controller.get("run_state")
	if rs == null:
		return -1
	var cfg: BalanceConfig = root.get_node("Balance").config
	var eff: Dictionary = rs.stat_block.effective(cfg)
	return int(eff["damage"])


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
	_hero_damage_before_card = -1
	_hero_damage_after_card = -1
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


## Death config: glass hero, enemies reach + kill it fast, so the run ends via hero
## death (50% bank) before any floor end.
func _death_config() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.gold_cap = 1_000_000_000
	c.m1_hero_max_hp = 1                  # one contact kills
	c.m1_hero_damage = 100000            # still bank some gold from early kills
	c.m1_hero_fire_interval = 0.05
	c.m1_projectile_speed = 320.0
	c.m1_enemy_speed_px_per_unit = 100000.0  # reach the hero immediately
	c.m1_enemy_contact_interval = 0.05
	c.m1_base_enemy_count = 2
	c.m1_enemy_count_step = 0
	c.m1_spawn_interval = 0.05
	c.m1_validate()
	c.m2_waves_per_floor = 10
	c.m2_mods_per_floor_min = 0
	c.m2_mods_per_floor_max = 0
	c.m2_boss_base_hp = 1
	c.m2_boss_summon_count = 0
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

	# The chosen card changed the hero's effective() (first pick measurably moved damage).
	_assert(_hero_damage_before_card >= 0 and _hero_damage_after_card >= 0, "captured hero damage around first card pick")
	_assert(_hero_damage_after_card != _hero_damage_before_card,
		"card pick changed hero effective() (damage %d -> %d)" % [_hero_damage_before_card, _hero_damage_after_card])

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
	_assert(_banked_log.size() == 1, "exactly one run_banked on death, got %s" % str(_banked_log))
	if _banked_log.size() == 1:
		var amount: int = _banked_log[0][0]
		var died: bool = _banked_log[0][1]
		_assert(died == true, "death: died==true, got %s" % str(died))
		var expected: int = int(floor(float(pool_peak) * 0.5))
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
```

- [ ] **Step 2: Run to verify it FAILS**

Run: `godot --headless --path . --script tests/integration_run_loop.gd`
Expected failure before the rest of M2 lands: parse error or non-zero exit because `RunController`, the M2 EventBus signals, `FloorGenerator`, `FloorScaling`, `EnemyRegistry`, `ChoiceCardOverlay.is_showing()`/`first_card_id()`, `FloorEndOverlay.is_showing_continue_retreat()`, and the `injected_seed`/`run_state` accessors don't exist yet. It must NOT print `Run-loop integration OK.`.

- [ ] **Step 3: Confirm the controller/overlay test seams exist (no new production logic here)**

This task owns only the integration script. It reads these seams, each PROVIDED by the named production task (verify present before running — never add accessors inside this test):
- `RunController` exposes `injected_seed: int` (read in `_ready` before building the run; if unset, falls back to the deterministic default) and `run_state: RunState`.
- `ChoiceCardOverlay` exposes `is_showing() -> bool` and `first_card_id() -> String` (returns `""` when not showing).
- `FloorEndOverlay` exposes `is_showing_continue_retreat() -> bool`.
- `RunController` holds `choice_card_overlay` and `floor_end_overlay` as readable members (the contract names them in `_ready`).

Each is a one-line accessor over state the contract already defines; add it in the owning script and re-run.

- [ ] **Step 4: Run to verify PASS**

Run: `godot --headless --path . --script tests/integration_run_loop.gd`
Expected: a long series of `ok ...` lines (10 wave starts, mixed archetypes, ≥2 card picks, card changed hero damage, boss spawned, floor_cleared(1), floor 2 started + higher HP, retreat banks 100%, death banks 50%), then `Run-loop integration OK.` and exit 0.

- [ ] **Step 5: Commit**

```bash
git add tests/integration_run_loop.gd tests/integration_run_loop.gd.uid
git commit -m "test(gameplay): add full headless run-loop integration (floors/boss/cards/banking)"
```

---

### Task 30: Register suites / confirm discovery and run the full suite

**Files:**
- Inspect: `tests/test_runner.gd`
- Run: `tests/test_runner.tscn` + all integration scripts

> The runner **auto-discovers** every `tests/test_*.gd` (it scans `res://tests/`, takes files matching `test_*.gd`, excluding `test_runner.gd` / `test_case.gd`) — there is **no explicit suite list to maintain**. So every M2 `test_*.gd` unit suite is picked up automatically; nothing to register. The three integration scripts are *not* `test_*`-prefixed and are *not* run by the runner — they are run individually via `--script`, exactly as in M1. This task confirms discovery, then runs the full suite and records the final count.

- [ ] **Step 1: Confirm the runner auto-discovers (no list to edit)**

Read `tests/test_runner.gd` and confirm `_discover_and_run()` globs `tests/test_*.gd` rather than iterating a hard-coded array. The relevant lines:

```gdscript
		if not dir.current_is_dir() \
				and name.begins_with(TEST_SCRIPT_PATTERN) \
				and name.ends_with(".gd") \
				and name != "test_runner.gd" \
				and name != "test_case.gd":
			scripts.append(TESTS_DIR + name)
```

`TEST_SCRIPT_PATTERN == "test_"`. Conclusion: **no registration step is needed**; every new `test_floor_scaling.gd`, `test_floor_generator.gd`, `test_floor_modifiers.gd`, `test_card_pool.gd`, `test_hero_stat_block.gd`, `test_boss_summon_timer.gd`, `test_run_economy.gd`, `test_projectile_pierce.gd`, `test_balance_config_m2.gd` is discovered automatically. (No edit to `tests/test_runner.gd` in this milestone.)

- [ ] **Step 2: Regenerate the class cache so all new `class_name` scripts resolve**

Run: `godot --headless --path . --import`
Expected: exit 0; regenerates `.godot/global_script_class_cache.cfg` so every M2 `class_name` (RunEconomy, FloorScaling, FloorModifiers, HeroStatBlock, CardPool, FloorGenerator, EnemyRegistry, BossSummonTimer, Boss, RunState, ChoiceCardOverlay, FloorEndOverlay) is known to the headless runner. **Never** use `--check-only` (hangs → exit 124 on this 4.6.x build).

- [ ] **Step 3: Run the FULL unit suite**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0`, exit 0. New M2 suites visible in the output alongside the M0/M1 suites: `test_balance_config_m2`, `test_boss_summon_timer`, `test_card_pool`, `test_floor_generator`, `test_floor_modifiers`, `test_floor_scaling`, `test_hero_stat_block`, `test_projectile_pierce`, `test_run_economy`, `test_m2_signals`, `test_enemy_registry`, `test_run_state` (plus the updated `test_currency_wallet`). Record the printed `Total tests:` and `Failures:` numbers — the final count is the M0+M1+M2 sum and **must show `Failures: 0`**.

- [ ] **Step 4: Run the three integration scripts (not auto-discovered)**

```bash
godot --headless --path . --script tests/integration_scene_flow.gd   # expect exit 0, "Integration smoke OK."
godot --headless --path . --script tests/integration_combat.gd        # expect exit 0, "Combat (run-pool) integration OK."
godot --headless --path . --script tests/integration_run_loop.gd      # expect exit 0, "Run-loop integration OK."
```

Expected: all three exit 0. (These three are the M2 device-free exit-criteria proxies; the runner never touches them because they aren't `test_*`-prefixed.)

- [ ] **Step 5: Record the count (no commit — verification only)**

This task produces no code change, so there is nothing to commit. Note the final `Total tests: <N>` / `Failures: 0` from Step 3 and the three integration exit-0 results into the session notes (Task 31). If any suite or integration fails, fix the root cause in the owning M2 task before proceeding — do not paper over.

---

### Task 31: Final verification, session notes, docs commit

**Files:**
- Modify: `docs/session-notes.md`

- [ ] **Step 1: Run the full verification checklist**

Run each, confirming the stated result:

```bash
# 1. Unit suite green (M0 + M1 + M2).
godot --headless --path . tests/test_runner.tscn                      # expect "Failures: 0", exit 0

# 2. Full run-loop integration (exit-criteria proxy).
godot --headless --path . --script tests/integration_run_loop.gd      # expect "Run-loop integration OK.", exit 0

# 3. Combat (run-pool) + scene-flow integrations.
godot --headless --path . --script tests/integration_combat.gd        # expect "Combat (run-pool) integration OK.", exit 0
godot --headless --path . --script tests/integration_scene_flow.gd    # expect "Integration smoke OK.", exit 0

# 4. .tres still deserialise cleanly (incl. the new enemy archetypes + boss).
godot --headless --path . --script tests/verify_tres.gd               # expect all .tres OK, exit 0

# 5. M0 save round-trip unregressed.
godot --headless --path . --script tests/integration_save_roundtrip.gd -- write   # exit 0
godot --headless --path . --script tests/integration_save_roundtrip.gd -- read    # exit 0
```

Expected: every command exits 0. If `verify_tres.gd` does not already enumerate `assets/data/enemies/runner.tres`, `brute.tres`, `boss.tres` (and `swarmer.tres`), confirm they were added to its `.tres` list in the data-authoring phase; the verification must cover the four M2 archetypes.

- [ ] **Step 2: Confirm git is clean (no cache/build leakage)**

Run: `git status`
Expected: clean working tree — no `.godot/`, `builds/`, or `.claude/` tracked; every new M2 `.gd` has its committed `.gd.uid` sidecar (no untracked `.uid` churn).

- [ ] **Step 3: Append the M2 session-notes section**

Append to `docs/session-notes.md` (after the final M1 section) a new dated section. Use exactly this content:

```markdown

---

## 2026-06-11 — M2 roguelite vertical slice: COMPLETE

Branch **`feat/m2-roguelite-vertical-slice`**. Builds on merged M1 (`cf02e72`). The single-fight M1 arena is now a **roguelite run loop**.

### What M2 is

Enter the Run scene → **floor 1**: 10 waves of **mixed archetypes** (`swarmer`/`runner`/`brute`), scaled by floor + 1–2 rolled **floor modifiers** (`frenzy`/`toughened`/`horde`/`savage`/`bounty`). After **wave 5** and **wave 10** the player **picks 1 of 3 upgrade cards** (8-card pool, stacks into a `HeroStatBlock`; pick measurably changes the hero). **Wave 10 is a boss** (`Floorlord`) with a telegraphed **Summon** mechanic. Boss dies → **Continue** (next floor, harder) or **Retreat** (end run). Gold earned during a run accrues to an at-risk **run pool** (not the wallet); **Retreat banks 100%**, **Death banks 50%** into the persistent `CurrencyWallet`. Run end → reward summary → MainMenu.

### Architecture (delta on M1)

- **`CombatArena` is now controller-driven**: no internal wave auto-advance, no win/lose detection, no `arena_finished`. `configure(cfg, play_rect)` (the M1 `enemy_data` param is gone); `begin_floor(plan, modifiers, stat_block)` / `start_wave(i)` / `tick(delta)` / `current_wave_cleared()` / `hero_alive()`; multishot+pierce fire; boss wave + add-spawning.
- **`RunController`** owns the run state machine (`FLOOR_INTRO → FIGHTING → CARD_PICK → BOSS → FLOOR_END → ENDED`), tallies kill gold into `RunState.run_gold`, emits `run_gold_changed`, banks on end.
- **Pure helpers** (headlessly unit-tested): `RunEconomy`, `FloorScaling`, `FloorModifiers`, `HeroStatBlock`, `CardPool`, `FloorGenerator`, `EnemyRegistry`, `BossSummonTimer`.
- **New nodes**: `Boss` (single, non-pooled, Summon timer), `RunState`, `ChoiceCardOverlay`, `FloorEndOverlay`. **Extended**: `Hero.apply_stats()`/`heal()`, `Projectile` pierce + already-hit guard, `CombatHud` (floor / `Wave N/10` / boss HP bar / run-gold ticker).
- **Economy change**: `CurrencyWallet` no longer auto-credits gold on `enemy_killed` (that connection + body removed); it stays the single authority for persistent balances/caps and moves only on bank.
- **+7 EventBus signals**: `floor_started`, `floor_cleared`, `boss_spawned`, `boss_health_changed`, `card_chosen`, `run_gold_changed`, `run_banked`.

### Verification (all headless, green)

- Unit suite: **`Failures: 0`** — `godot --headless --path . tests/test_runner.tscn` (new M2 suites: floor_scaling, floor_generator, floor_modifiers, card_pool, hero_stat_block, boss_summon_timer, run_economy, projectile_pierce, balance_config_m2; updated combat_signals + currency_wallet). Record the final `Total tests:` here on the run.
- `tests/integration_run_loop.gd` → exit 0 ("Run-loop integration OK.") — full run: 10 waves floor 1 (mixed archetypes), card picks after waves 5 & 10 (pick changes `effective()`), boss spawns + summons, `floor_cleared(1)`, Continue → floor 2 HP scales up, Retreat banks 100%, Death banks 50%.
- `tests/integration_combat.gd` → exit 0 ("Combat (run-pool) integration OK.") — gold to run pool, wallet flat during fight, wallet moves once on bank.
- `tests/integration_scene_flow.gd` → exit 0 ("Integration smoke OK.") — boot → Run → HUD + `run_started` + `floor_started(1)`.
- `tests/verify_tres.gd` → all `.tres` OK (incl. the four enemy archetypes). Save round-trip unregressed.

### Gotchas carried / found

- **`--script` deferred load** (M1 lesson, still load-bearing): integration scripts load `RunController` / `FloorGenerator` / `FloorScaling` / `EnemyRegistry` at RUNTIME inside the running tree (`load(path)`), never as compile-time globals — autoloads aren't registered when a `--script` SceneTree file first compiles.
- **`--check-only` still HANGS** (exit 124) on this 4.6.x build — never use it. Use `godot --headless --path . --import` to regenerate the class cache for new `class_name` scripts, then run the suite.
- New `class_name` scripts won't resolve until `--import` runs once; repo **tracks** `.gd.uid` sidecars — `git add` them; never commit `.godot/`, `builds/`, `.claude/`.
- **Param naming**: `floor` is a GDScript builtin — `FloorScaling`/`FloorGenerator` use `floor_n`, never `floor`, for params/vars.
- **Run pool vs wallet**: kills credit the pool only; double-banking is prevented by Continue carrying the pool forward (no bank) and banking exactly once on run end.

### How to resume

M2 is built + verified headless. Next: final whole-branch code review, then `superpowers:finishing-a-development-branch` (merge/PR for `feat/m2-roguelite-vertical-slice`). Still pending from M0/M1 (need a human/device, not headless): in-editor F5 visual smoke (floor banner, card overlay, boss HP bar, continue/retreat, reward summary); on-device APK smoke. M3 (gear/affixes/talents/relics + Essence/Scrap + gold shop + headless balance sim) is the next milestone.
```

- [ ] **Step 4: Final verification checklist (record results inline)**

Confirm all of the following pass before committing docs (this is the M2 done-bar):
- [ ] **Unit suite green** — `tests/test_runner.tscn` prints `Failures: 0`, exit 0.
- [ ] **`integration_run_loop.gd` exit 0** — prints "Run-loop integration OK.".
- [ ] **`integration_combat.gd` exit 0** — prints "Combat (run-pool) integration OK.".
- [ ] **`integration_scene_flow.gd` exit 0** — prints "Integration smoke OK.".
- [ ] **`verify_tres.gd` still clean** — all `.tres` deserialise, exit 0.
- [ ] **`git status` clean** — no `.godot/`/`builds/`/`.claude/` leakage; all `.gd.uid` sidecars committed.

Backfill the recorded `Total tests:` number into the session-notes section from Step 3 before committing.

- [ ] **Step 5: Commit docs**

```bash
git add docs/session-notes.md
git commit -m "docs(m2): record roguelite vertical slice landing + resume notes"
```
```


---
