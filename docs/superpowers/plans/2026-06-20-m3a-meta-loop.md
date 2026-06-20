# M3a — Core Meta Loop — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a meta-progression loop to the merged M2 run loop — Essence earned per run (by depth, on retreat AND death) spent on permanent stat upgrades that make the next run measurably stronger — plus a headless balance sim.

**Architecture:** Approach 1 — a saved meta_upgrade_levels layer seeds the run's HeroStatBlock at run start (RunController._ready), so M2's effective() fold carries it everywhere; Hero/CombatArena/CombatHud are unchanged. New pure helpers (EssenceReward, MetaUpgrades), a SaveData v1->v2 field, a main-menu Meta Upgrade screen, and scripts/tools/balance_sim.gd.

**Tech Stack:** Godot 4.6.3 stable, GDScript (strict typing, TAB indent), custom headless test runner (tests/test_runner.tscn auto-discovers tests/test_*.gd) + SceneTree integration scripts.

**Spec:** docs/superpowers/specs/2026-06-20-m3a-meta-loop-design.md

## Global Constraints
- TAB indent, strict static typing, one class_name per file; commit each new .gd WITH its .gd.uid sidecar.
- New class_name scripts need one 'godot --headless --path . --import' to resolve; NEVER use --check-only (hangs on 4.6.x). Never commit .godot/, builds/, .claude/.
- Unit run: 'godot --headless --path . tests/test_runner.tscn' -> 'Failures: 0'. Integration: 'godot --headless --path . --script tests/<f>.gd' -> exit 0.
- Frozen contracts (do not drift): see docs/superpowers/specs/2026-06-20-m3a-meta-loop-design.md §13.
- Conventional Commits; commit per task.

---

## Execution corrections (post-critic — these OVERRIDE the task text below)

An adversarial coverage/consistency critic reviewed this plan. Apply these when executing the named tasks:

1. **Task 9 — wire `m3_validate()` into production (spec §11 parity).** `RunController._ready` already calls `_cfg.m1_validate()` then `_cfg.m2_validate()`; add `_cfg.m3_validate()` immediately after `_cfg.m2_validate()`. Without this the `m3_*` knobs are never clamped after load (they were only clamped manually inside test configs). Add it as part of Task 9's `_ready` edits.
2. **Task 12 vs Task 14 — file-name collision.** Both tasks as written create `tests/integration_balance_sim.gd`. Resolve: **Task 12's** white-box test (drives the sim's `parse_args`/`uniform_build`/`run_build` helpers + a live in-process sweep) is created at **`tests/integration_balance_sim_core.gd`** (and its run command, success message "Balance-sim core smoke OK.", and `git add` use that path). **Task 14** keeps `tests/integration_balance_sim.gd` (the black-box CLI smoke that runs the real `--script` binary). **Task 15** runs BOTH (`integration_balance_sim_core.gd` and `integration_balance_sim.gd`).
3. **Task 6 — ADD, don't replace.** Keep the existing `tests/test_save_migrator.gd` v0→v1 single-hop test; APPEND the new `v1→v2` and chained `v0→v2` cases (don't drop existing coverage).
4. **Label fix:** `MetaUpgrades` is created in **Task 4** (not "Task 2", which is the EventBus signals task) — wherever the task bodies cite "Task 2" for `MetaUpgrades`, read Task 4. Build order is already correct.
5. **Task 15 session-notes:** the M3a unit suites are `tests/test_save_migrator.gd` and `tests/test_run_state.gd` (not `..._v2`/`..._tallies`); use the real file names when listing suites.

6. **Task 9 — `waves_cleared` counts NON-boss waves only** (matching the `RunState` docstring; the boss is credited once, via the per-boss term — no double count). In `_on_wave_cleared`, increment `waves_cleared` on the non-boss branch and `floors_cleared`/`bosses_killed` on the boss branch. A fully-cleared floor → `waves_cleared += (m2_waves_per_floor - 1)`, `floors_cleared += 1`, `bosses_killed += 1`. Exact shape (replaces the M2 body):

```gdscript
func _on_wave_cleared() -> void:
	EventBus.wave_cleared.emit(_wave)
	if _wave == _cfg.m2_waves_per_floor:
		run_state.floors_cleared += 1
		run_state.bosses_killed += 1
		EventBus.floor_cleared.emit(run_state.floor)
		_open_card_pick("floor_end")
	else:
		run_state.waves_cleared += 1
		if _wave % 5 == 0:
			_open_card_pick("next_wave")
		else:
			_advance_wave()
```

(Task 13's integration recomputes the grant from the observed tallies, so it stays self-consistent regardless; this just fixes Task 9 vs its own `RunState` docstring.)

---

### Task 1: BalanceConfig `m3_*` meta knobs + `m3_validate()`

**Files:**
- Modify: `scripts/core/balance_config.gd` (add the `m3_*` `@export` block after the M2 block, before `func _validate()`; add a new `m3_validate()` method after `m2_validate()`)
- Test: `tests/test_balance_config_m3.gd`

**Interfaces:**
- Consumes: nothing (root config object).
- Produces (later tasks rely on these fields/method):
  - `BalanceConfig.m3_essence_base: int` (5), `m3_essence_per_floor: int` (10), `m3_essence_per_wave: int` (1), `m3_essence_per_boss: int` (15)
  - `BalanceConfig.m3_meta_hp_step: int` (10), `m3_meta_damage_step: float` (0.05), `m3_meta_fire_rate_step: float` (0.03), `m3_meta_nova_damage_step: float` (0.06), `m3_meta_essence_find_step: float` (0.05)
  - `BalanceConfig.m3_meta_max_level: int` (10), `m3_meta_cost_base: int` (20), `m3_meta_cost_growth: float` (1.6)
  - `BalanceConfig.m3_validate() -> void` — clamps (non-negative ints, growth ≥ 1.0, max_level ≥ 1, steps ≥ 0.0).

> The new fields are `@export` with defaults, so the existing `.tres` keeps loading unchanged. We do NOT author the `m3_*` keys into `balance_config.tres` in M3a — defaults are first-pass and the balance sim (Phase E) is what tunes them; the script defaults are the source of truth until then. (This is the only divergence from the M2 Task 2 pattern, and it is deliberate.)

- [ ] **Step 1: Write the failing test**

Create `tests/test_balance_config_m3.gd`:

```gdscript
## BalanceConfig — M3 meta-loop fields exist with the frozen defaults and clamp.
extends TestCase


func test_m3_defaults_present() -> void:
	var cfg := BalanceConfig.new()
	assert_eq(5, cfg.m3_essence_base)
	assert_eq(10, cfg.m3_essence_per_floor)
	assert_eq(1, cfg.m3_essence_per_wave)
	assert_eq(15, cfg.m3_essence_per_boss)
	assert_eq(10, cfg.m3_meta_hp_step)
	assert_eq(0.05, cfg.m3_meta_damage_step)
	assert_eq(0.03, cfg.m3_meta_fire_rate_step)
	assert_eq(0.06, cfg.m3_meta_nova_damage_step)
	assert_eq(0.05, cfg.m3_meta_essence_find_step)
	assert_eq(10, cfg.m3_meta_max_level)
	assert_eq(20, cfg.m3_meta_cost_base)
	assert_eq(1.6, cfg.m3_meta_cost_growth)


func test_m3_validate_clamps_negative_ints_to_zero() -> void:
	var cfg := BalanceConfig.new()
	cfg.m3_essence_base = -5
	cfg.m3_essence_per_floor = -1
	cfg.m3_essence_per_wave = -3
	cfg.m3_essence_per_boss = -7
	cfg.m3_meta_hp_step = -10
	cfg.m3_meta_cost_base = -20
	cfg.m3_validate()
	assert_true(cfg.m3_essence_base >= 0)
	assert_true(cfg.m3_essence_per_floor >= 0)
	assert_true(cfg.m3_essence_per_wave >= 0)
	assert_true(cfg.m3_essence_per_boss >= 0)
	assert_true(cfg.m3_meta_hp_step >= 0)
	assert_true(cfg.m3_meta_cost_base >= 0)


func test_m3_validate_clamps_steps_non_negative() -> void:
	var cfg := BalanceConfig.new()
	cfg.m3_meta_damage_step = -0.5
	cfg.m3_meta_fire_rate_step = -1.0
	cfg.m3_meta_nova_damage_step = -0.2
	cfg.m3_meta_essence_find_step = -0.3
	cfg.m3_validate()
	assert_true(cfg.m3_meta_damage_step >= 0.0)
	assert_true(cfg.m3_meta_fire_rate_step >= 0.0)
	assert_true(cfg.m3_meta_nova_damage_step >= 0.0)
	assert_true(cfg.m3_meta_essence_find_step >= 0.0)


func test_m3_validate_clamps_max_level_to_at_least_one() -> void:
	var cfg := BalanceConfig.new()
	cfg.m3_meta_max_level = 0
	cfg.m3_validate()
	assert_true(cfg.m3_meta_max_level >= 1)
	cfg.m3_meta_max_level = -4
	cfg.m3_validate()
	assert_true(cfg.m3_meta_max_level >= 1)


func test_m3_validate_clamps_cost_growth_to_at_least_one() -> void:
	var cfg := BalanceConfig.new()
	cfg.m3_meta_cost_growth = 0.5
	cfg.m3_validate()
	assert_true(cfg.m3_meta_cost_growth >= 1.0)
	cfg.m3_meta_cost_growth = 0.0
	cfg.m3_validate()
	assert_true(cfg.m3_meta_cost_growth >= 1.0)


func test_m3_validate_leaves_valid_defaults_untouched() -> void:
	var cfg := BalanceConfig.new()
	cfg.m3_validate()
	assert_eq(5, cfg.m3_essence_base)
	assert_eq(10, cfg.m3_essence_per_floor)
	assert_eq(15, cfg.m3_essence_per_boss)
	assert_eq(10, cfg.m3_meta_max_level)
	assert_eq(1.6, cfg.m3_meta_cost_growth)
	assert_eq(0.05, cfg.m3_meta_damage_step)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `m3_essence_base` etc. are unknown properties on `BalanceConfig`; the suite parse-errors on `test_balance_config_m3` and `test_m3_validate_*` calls error on the missing `m3_validate()` method.

- [ ] **Step 3: Add the fields + clamps**

In `scripts/core/balance_config.gd`, after the M2 roguelite `@export` block (after the `m2_death_bank_fraction` line, before `func _validate()`), add:

```gdscript

# -------- M3a meta loop (spec §13; first-pass, tuned later by the balance sim) --------

## Essence reward formula knobs (EssenceReward.essence_for_run).
@export var m3_essence_base: int = 5
@export var m3_essence_per_floor: int = 10
@export var m3_essence_per_wave: int = 1
@export var m3_essence_per_boss: int = 15

## Permanent-track per-level steps (MetaUpgrades.apply_to_stat_block / essence_find_mult).
@export var m3_meta_hp_step: int = 10
@export_range(0.0, 2.0, 0.01) var m3_meta_damage_step: float = 0.05
@export_range(0.0, 2.0, 0.01) var m3_meta_fire_rate_step: float = 0.03
@export_range(0.0, 2.0, 0.01) var m3_meta_nova_damage_step: float = 0.06
@export_range(0.0, 2.0, 0.01) var m3_meta_essence_find_step: float = 0.05

## Track level cap and the geometric cost curve (MetaUpgrades.cost).
@export var m3_meta_max_level: int = 10
@export var m3_meta_cost_base: int = 20
@export_range(1.0, 4.0, 0.01) var m3_meta_cost_growth: float = 1.6
```

Then add an `m3_validate()` method (kept separate from `_validate()`, `m1_validate()`, and `m2_validate()`) after the existing `m2_validate()`:

```gdscript

## Clamp M3a meta-loop knobs after deserialisation / test mutation.
func m3_validate() -> void:
	m3_essence_base = maxi(0, m3_essence_base)
	m3_essence_per_floor = maxi(0, m3_essence_per_floor)
	m3_essence_per_wave = maxi(0, m3_essence_per_wave)
	m3_essence_per_boss = maxi(0, m3_essence_per_boss)

	m3_meta_hp_step = maxi(0, m3_meta_hp_step)
	m3_meta_damage_step = maxf(0.0, m3_meta_damage_step)
	m3_meta_fire_rate_step = maxf(0.0, m3_meta_fire_rate_step)
	m3_meta_nova_damage_step = maxf(0.0, m3_meta_nova_damage_step)
	m3_meta_essence_find_step = maxf(0.0, m3_meta_essence_find_step)

	m3_meta_max_level = maxi(1, m3_meta_max_level)
	m3_meta_cost_base = maxi(0, m3_meta_cost_base)
	m3_meta_cost_growth = maxf(1.0, m3_meta_cost_growth)
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_balance_config_m3` shows 6 PASS lines (`test_m3_defaults_present`, `test_m3_validate_clamps_negative_ints_to_zero`, `test_m3_validate_clamps_steps_non_negative`, `test_m3_validate_clamps_max_level_to_at_least_one`, `test_m3_validate_clamps_cost_growth_to_at_least_one`, `test_m3_validate_leaves_valid_defaults_untouched`), suite-wide `Failures: 0`.

> No new `class_name` script here (only edits to an existing one), so no `--import` step is needed.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/balance_config.gd tests/test_balance_config_m3.gd
git commit -m "feat(core): add M3a meta-loop BalanceConfig knobs + m3_validate()"
```

---

### Task 2: EventBus M3a meta-loop signals

**Files:**
- Modify: `scripts/core/event_bus.gd` (append two signal declarations after the existing `run_banked` signal, the last line of the file)
- Test: `tests/test_m3_signals.gd`

**Interfaces:**
- Consumes: nothing.
- Produces (later tasks emit/connect these):
  - `EventBus.essence_earned(amount: int)` — emitted once at run end by `RunController._end_run` after the grant (Phase D).
  - `EventBus.meta_upgrade_purchased(track_id: String, new_level: int)` — emitted by `MetaUpgradeScreen` on a successful buy (Phase D).

- [ ] **Step 1: Write the failing test**

Create `tests/test_m3_signals.gd`:

```gdscript
## EventBus — M3a meta-loop signals exist and carry the right args.
extends TestCase

var _bus: Node
var _log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_log = []


func test_essence_earned_signal_exists() -> void:
	assert_true(_bus.has_signal("essence_earned"))


func test_meta_upgrade_purchased_signal_exists() -> void:
	assert_true(_bus.has_signal("meta_upgrade_purchased"))


func test_essence_earned_emits_amount() -> void:
	var cb := func(amount: int) -> void: _log.append(amount)
	_bus.essence_earned.connect(cb)
	_bus.essence_earned.emit(37)
	_bus.essence_earned.disconnect(cb)
	assert_eq([37], _log)


func test_meta_upgrade_purchased_emits_track_and_level() -> void:
	var cb := func(track_id: String, new_level: int) -> void: _log.append([track_id, new_level])
	_bus.meta_upgrade_purchased.connect(cb)
	_bus.meta_upgrade_purchased.emit("vitality", 3)
	_bus.meta_upgrade_purchased.disconnect(cb)
	assert_eq([["vitality", 3]], _log)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `test_essence_earned_signal_exists` / `test_meta_upgrade_purchased_signal_exists` fail (the two signals are not defined; `_bus.has_signal(...)` returns false and the `.connect` lines error on unknown signals).

- [ ] **Step 3: Add the signals**

In `scripts/core/event_bus.gd`, after the existing `run_banked` signal (the last line of the file), add:

```gdscript

## Essence granted at run end (M3a). Emitted once by RunController._end_run,
## after the wallet grant. `amount` is the EssenceReward.essence_for_run value.
signal essence_earned(amount: int)

## A permanent meta upgrade was bought (M3a). Emitted by MetaUpgradeScreen on a
## successful purchase. `new_level` is the track's level AFTER the buy.
signal meta_upgrade_purchased(track_id: String, new_level: int)
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_m3_signals` shows 4 PASS lines (`test_essence_earned_signal_exists`, `test_meta_upgrade_purchased_signal_exists`, `test_essence_earned_emits_amount`, `test_meta_upgrade_purchased_emits_track_and_level`), suite-wide `Failures: 0`.

> No new `class_name` script (EventBus is an autoload Node, already class-cached), so no `--import` step is needed.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/event_bus.gd tests/test_m3_signals.gd
git commit -m "feat(core): add M3a essence_earned + meta_upgrade_purchased signals"
```

---

### Task 3: `EssenceReward` pure run→essence helper

**Files:**
- Create: `scripts/gameplay/meta/essence_reward.gd` (+ its generated `.gd.uid` sidecar)
- Test: `tests/test_essence_reward.gd`

**Interfaces:**
- Consumes: `BalanceConfig.m3_essence_base/m3_essence_per_floor/m3_essence_per_wave/m3_essence_per_boss: int` (Task 1).
- Produces (Phase D `RunController._end_run` + the balance sim + `integration_meta_loop` rely on this EXACT signature):
  - `EssenceReward.essence_for_run(floors_cleared: int, waves_cleared: int, bosses_killed: int, find_mult: float, cfg: BalanceConfig) -> int`
    `== int(floor((m3_essence_base + m3_essence_per_floor*floors_cleared + m3_essence_per_wave*waves_cleared + m3_essence_per_boss*bosses_killed) * maxf(0.0, find_mult)))`.

- [ ] **Step 1: Write the failing test**

Create `tests/test_essence_reward.gd`:

```gdscript
## EssenceReward — the pure run→essence formula. Base/partial/death/zero/find_mult.
extends TestCase


func _cfg() -> BalanceConfig:
	var cfg := BalanceConfig.new()
	cfg.m3_essence_base = 5
	cfg.m3_essence_per_floor = 10
	cfg.m3_essence_per_wave = 1
	cfg.m3_essence_per_boss = 15
	return cfg


func test_base_only_when_no_progress() -> void:
	# raw = 5 + 0 + 0 + 0 = 5 ; find_mult 1.0 -> 5
	assert_eq(5, EssenceReward.essence_for_run(0, 0, 0, 1.0, _cfg()))


func test_full_floor_clear() -> void:
	# 1 floor (10 waves + boss): raw = 5 + 10*1 + 1*10 + 15*1 = 40
	assert_eq(40, EssenceReward.essence_for_run(1, 10, 1, 1.0, _cfg()))


func test_partial_progress_on_death_pays() -> void:
	# Died on floor 1 after clearing 6 waves, no boss, no floor:
	# raw = 5 + 0 + 6 + 0 = 11 (> 0 -> dying still upgrades you)
	var essence := EssenceReward.essence_for_run(0, 6, 0, 1.0, _cfg())
	assert_eq(11, essence)
	assert_true(essence > 0, "death must still grant essence")


func test_multi_floor_progress() -> void:
	# 2 floors cleared (22 waves incl bosses' floors) + 2 bosses:
	# raw = 5 + 10*2 + 1*22 + 15*2 = 5 + 20 + 22 + 30 = 77
	assert_eq(77, EssenceReward.essence_for_run(2, 22, 2, 1.0, _cfg()))


func test_find_mult_scales_and_floors() -> void:
	# raw = 40 (full floor), find_mult 1.5 -> 60.0 -> 60
	assert_eq(60, EssenceReward.essence_for_run(1, 10, 1, 1.5, _cfg()))
	# raw = 11, find_mult 1.05 -> 11.55 -> floor -> 11
	assert_eq(11, EssenceReward.essence_for_run(0, 6, 0, 1.05, _cfg()))


func test_find_mult_below_one_reduces() -> void:
	# raw = 40, find_mult 0.5 -> 20.0 -> 20
	assert_eq(20, EssenceReward.essence_for_run(1, 10, 1, 0.5, _cfg()))


func test_negative_find_mult_clamped_to_zero() -> void:
	# maxf(0.0, -2.0) -> 0.0 -> 0 essence (never negative)
	assert_eq(0, EssenceReward.essence_for_run(5, 50, 5, -2.0, _cfg()))


func test_zero_everything_with_zero_base() -> void:
	var cfg := _cfg()
	cfg.m3_essence_base = 0
	assert_eq(0, EssenceReward.essence_for_run(0, 0, 0, 1.0, cfg))


func test_respects_config_knobs() -> void:
	var cfg := _cfg()
	cfg.m3_essence_base = 2
	cfg.m3_essence_per_floor = 100
	cfg.m3_essence_per_wave = 3
	cfg.m3_essence_per_boss = 50
	# raw = 2 + 100*1 + 3*4 + 50*1 = 2 + 100 + 12 + 50 = 164
	assert_eq(164, EssenceReward.essence_for_run(1, 4, 1, 1.0, cfg))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `EssenceReward` is an unknown identifier (the class does not exist yet); the suite parse-errors on `test_essence_reward`.

- [ ] **Step 3: Implement**

Create `scripts/gameplay/meta/essence_reward.gd`:

```gdscript
## EssenceReward — the pure run→Essence formula. Awarded on EVERY run end (retreat
## AND death), scaled to depth: floors fully cleared, total waves cleared (incl. the
## partial floor where the hero died), and boss kills, then scaled by the Attunement
## "essence find" multiplier and floored to an int. No scene tree — headlessly tested.
class_name EssenceReward
extends RefCounted


## Essence granted for a run. `find_mult` is MetaUpgrades.essence_find_mult(levels, cfg)
## (1.0 with no Attunement). Negative find_mult is clamped to 0 so essence is never
## negative; the result is floored (never rounded up).
static func essence_for_run(floors_cleared: int, waves_cleared: int, bosses_killed: int,
		find_mult: float, cfg: BalanceConfig) -> int:
	var raw: int = cfg.m3_essence_base \
		+ cfg.m3_essence_per_floor * floors_cleared \
		+ cfg.m3_essence_per_wave * waves_cleared \
		+ cfg.m3_essence_per_boss * bosses_killed
	return int(floor(float(raw) * maxf(0.0, find_mult)))
```

- [ ] **Step 4: Import, then run to verify it passes**

First regenerate the class cache for the new `class_name` (NEVER use `--check-only` — it hangs on 4.6.x):
`godot --headless --path . --import`
Then run the suite:
`godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_essence_reward` shows 9 PASS lines (`test_base_only_when_no_progress`, `test_full_floor_clear`, `test_partial_progress_on_death_pays`, `test_multi_floor_progress`, `test_find_mult_scales_and_floors`, `test_find_mult_below_one_reduces`, `test_negative_find_mult_clamped_to_zero`, `test_zero_everything_with_zero_base`, `test_respects_config_knobs`), suite-wide `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/meta/essence_reward.gd scripts/gameplay/meta/essence_reward.gd.uid tests/test_essence_reward.gd
git commit -m "feat(meta): add EssenceReward pure run-to-essence formula"
```

---

### Task 4: `MetaUpgrades` pure permanent-track helper

**Files:**
- Create: `scripts/gameplay/meta/meta_upgrades.gd` (+ its generated `.gd.uid` sidecar)
- Test: `tests/test_meta_upgrades.gd`

**Interfaces:**
- Consumes:
  - `BalanceConfig.m3_meta_max_level: int`, `m3_meta_cost_base: int`, `m3_meta_cost_growth: float`, `m3_meta_hp_step: int`, `m3_meta_damage_step/m3_meta_fire_rate_step/m3_meta_nova_damage_step/m3_meta_essence_find_step: float` (Task 1).
  - `HeroStatBlock` (existing, `scripts/gameplay/cards/hero_stat_block.gd`): fields `max_hp_add: int = 0`, `damage_mult: float = 1.0`, `fire_rate_mult: float = 1.0`, `nova_damage_mult: float = 1.0`.
- Produces (Phase B/D `SaveData`, `RunController`, `MetaUpgradeScreen`, the balance sim, and both integration tests rely on these EXACT signatures):
  - `const MetaUpgrades.TRACK_IDS: Array[String] = ["vitality","power","haste","overcharge","attunement"]`
  - `MetaUpgrades.display_name(id: String) -> String`
  - `MetaUpgrades.description(id: String, cfg: BalanceConfig) -> String`
  - `MetaUpgrades.max_level(cfg: BalanceConfig) -> int`
  - `MetaUpgrades.level_of(levels: Dictionary, id: String) -> int` (`levels.get(id, 0)`)
  - `MetaUpgrades.is_maxed(levels: Dictionary, id: String, cfg: BalanceConfig) -> bool`
  - `MetaUpgrades.cost(id: String, current_level: int, cfg: BalanceConfig) -> int` (`0` if maxed; else `round(m3_meta_cost_base * pow(m3_meta_cost_growth, current_level))`)
  - `MetaUpgrades.can_buy(levels: Dictionary, id: String, essence_balance: int, cfg: BalanceConfig) -> bool`
  - `MetaUpgrades.buy(levels: Dictionary, id: String, cfg: BalanceConfig) -> Dictionary` (NEW dict, id level +1, clamped to max; pure, never touches the save)
  - `MetaUpgrades.apply_to_stat_block(levels: Dictionary, sb: HeroStatBlock, cfg: BalanceConfig) -> void`
  - `MetaUpgrades.essence_find_mult(levels: Dictionary, cfg: BalanceConfig) -> float` (`1.0 + level_of(attunement) * m3_meta_essence_find_step`)

- [ ] **Step 1: Write the failing test**

Create `tests/test_meta_upgrades.gd`:

```gdscript
## MetaUpgrades — the 5 permanent tracks: catalog, geometric cost curve (monotonic,
## maxed=0), the two folds (combat stats onto HeroStatBlock + composes with a card;
## essence-find multiplier), buy() purity + clamp, and can_buy/is_maxed/level_of.
extends TestCase


func _cfg() -> BalanceConfig:
	var cfg := BalanceConfig.new()
	cfg.m3_meta_hp_step = 10
	cfg.m3_meta_damage_step = 0.05
	cfg.m3_meta_fire_rate_step = 0.03
	cfg.m3_meta_nova_damage_step = 0.06
	cfg.m3_meta_essence_find_step = 0.05
	cfg.m3_meta_max_level = 10
	cfg.m3_meta_cost_base = 20
	cfg.m3_meta_cost_growth = 1.6
	return cfg


# ---- catalog ----

func test_track_ids_are_the_five_frozen_ids() -> void:
	assert_eq(5, MetaUpgrades.TRACK_IDS.size())
	assert_eq(["vitality", "power", "haste", "overcharge", "attunement"], Array(MetaUpgrades.TRACK_IDS))


func test_display_names() -> void:
	assert_eq("Vitality", MetaUpgrades.display_name("vitality"))
	assert_eq("Power", MetaUpgrades.display_name("power"))
	assert_eq("Haste", MetaUpgrades.display_name("haste"))
	assert_eq("Overcharge", MetaUpgrades.display_name("overcharge"))
	assert_eq("Attunement", MetaUpgrades.display_name("attunement"))
	assert_eq("", MetaUpgrades.display_name("nope"))


func test_descriptions_nonempty_for_each_track() -> void:
	var cfg := _cfg()
	for id: String in MetaUpgrades.TRACK_IDS:
		assert_true(MetaUpgrades.description(id, cfg).length() > 0, "empty description for %s" % id)
	assert_eq("", MetaUpgrades.description("nope", cfg))


func test_max_level_reads_config() -> void:
	assert_eq(10, MetaUpgrades.max_level(_cfg()))


# ---- level_of ----

func test_level_of_defaults_missing_to_zero() -> void:
	assert_eq(0, MetaUpgrades.level_of({}, "vitality"))
	assert_eq(3, MetaUpgrades.level_of({"vitality": 3}, "vitality"))
	assert_eq(0, MetaUpgrades.level_of({"power": 2}, "vitality"))


# ---- cost curve ----

func test_cost_at_level_zero_is_base() -> void:
	# round(20 * 1.6^0) = round(20) = 20
	assert_eq(20, MetaUpgrades.cost("vitality", 0, _cfg()))


func test_cost_curve_values() -> void:
	var cfg := _cfg()
	# round(20 * 1.6^1)=32 ; round(20*1.6^2)=round(51.2)=51 ; round(20*1.6^3)=round(81.92)=82
	assert_eq(32, MetaUpgrades.cost("vitality", 1, cfg))
	assert_eq(51, MetaUpgrades.cost("vitality", 2, cfg))
	assert_eq(82, MetaUpgrades.cost("vitality", 3, cfg))


func test_cost_is_strictly_monotonic_increasing() -> void:
	var cfg := _cfg()
	var prev: int = -1
	for lvl: int in range(0, cfg.m3_meta_max_level):
		var c: int = MetaUpgrades.cost("power", lvl, cfg)
		assert_true(c > prev, "cost not increasing at level %d: %d <= %d" % [lvl, c, prev])
		prev = c


func test_cost_is_zero_when_maxed() -> void:
	var cfg := _cfg()
	# current_level == max_level -> maxed -> cost 0
	assert_eq(0, MetaUpgrades.cost("vitality", cfg.m3_meta_max_level, cfg))
	assert_eq(0, MetaUpgrades.cost("vitality", cfg.m3_meta_max_level + 3, cfg))


# ---- is_maxed ----

func test_is_maxed() -> void:
	var cfg := _cfg()
	assert_false(MetaUpgrades.is_maxed({"vitality": 9}, "vitality", cfg))
	assert_true(MetaUpgrades.is_maxed({"vitality": 10}, "vitality", cfg))
	assert_true(MetaUpgrades.is_maxed({"vitality": 11}, "vitality", cfg))
	assert_false(MetaUpgrades.is_maxed({}, "vitality", cfg))


# ---- can_buy ----

func test_can_buy_requires_affordable_and_not_maxed() -> void:
	var cfg := _cfg()
	# cost at level 0 is 20
	assert_true(MetaUpgrades.can_buy({}, "vitality", 20, cfg), "exactly affordable")
	assert_true(MetaUpgrades.can_buy({}, "vitality", 999, cfg), "plenty")
	assert_false(MetaUpgrades.can_buy({}, "vitality", 19, cfg), "one short")


func test_can_buy_false_when_maxed() -> void:
	var cfg := _cfg()
	assert_false(MetaUpgrades.can_buy({"vitality": 10}, "vitality", 999_999, cfg),
		"maxed track is never buyable regardless of balance")


# ---- buy() purity + clamp ----

func test_buy_returns_new_dict_and_does_not_mutate_input() -> void:
	var cfg := _cfg()
	var levels := {"vitality": 2, "power": 1}
	var result := MetaUpgrades.buy(levels, "vitality", cfg)
	assert_eq(3, result["vitality"], "bought level incremented")
	assert_eq(1, result["power"], "other tracks preserved")
	assert_eq(2, levels["vitality"], "input dict untouched (pure)")
	assert_false(result == levels, "a NEW dict is returned")


func test_buy_clamps_at_max_level() -> void:
	var cfg := _cfg()
	var levels := {"vitality": 10}
	var result := MetaUpgrades.buy(levels, "vitality", cfg)
	assert_eq(10, result["vitality"], "buy at max stays at max (clamped)")


func test_buy_from_missing_key_starts_at_one() -> void:
	var cfg := _cfg()
	var result := MetaUpgrades.buy({}, "haste", cfg)
	assert_eq(1, result["haste"])


# ---- apply_to_stat_block ----

func test_apply_to_stat_block_folds_each_combat_track() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	var levels := {"vitality": 3, "power": 2, "haste": 4, "overcharge": 1, "attunement": 5}
	MetaUpgrades.apply_to_stat_block(levels, sb, cfg)
	# vitality: 0 + 3*10 = 30
	assert_eq(30, sb.max_hp_add)
	# power: 1.0 + 2*0.05 = 1.10
	assert_eq(1.10, sb.damage_mult)
	# haste: 1.0 + 4*0.03 = 1.12
	assert_eq(1.12, sb.fire_rate_mult)
	# overcharge: 1.0 + 1*0.06 = 1.06
	assert_eq(1.06, sb.nova_damage_mult)


func test_apply_ignores_attunement_as_combat_stat() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	MetaUpgrades.apply_to_stat_block({"attunement": 8}, sb, cfg)
	# attunement is meta-only: combat fields stay at their HeroStatBlock defaults
	assert_eq(0, sb.max_hp_add)
	assert_eq(1.0, sb.damage_mult)
	assert_eq(1.0, sb.fire_rate_mult)
	assert_eq(1.0, sb.nova_damage_mult)


func test_apply_empty_levels_leaves_defaults() -> void:
	var cfg := _cfg()
	var sb := HeroStatBlock.new()
	MetaUpgrades.apply_to_stat_block({}, sb, cfg)
	assert_eq(0, sb.max_hp_add)
	assert_eq(1.0, sb.damage_mult)
	assert_eq(1.0, sb.fire_rate_mult)
	assert_eq(1.0, sb.nova_damage_mult)


func test_apply_composes_additively_with_a_card_on_same_stat() -> void:
	var cfg := _cfg()
	cfg.m2_card_damage_mult_step = 0.20
	var sb := HeroStatBlock.new()
	# Permanent Power level 2 (+0.10), then a Honed Edge card (+0.20) stack additively.
	MetaUpgrades.apply_to_stat_block({"power": 2}, sb, cfg)
	CardPool.apply("honed_edge", sb, cfg)
	# 1.0 + 0.10 (meta) + 0.20 (card) = 1.30
	assert_eq(1.30, sb.damage_mult)


# ---- essence_find_mult ----

func test_essence_find_mult_base_is_one_with_no_attunement() -> void:
	assert_eq(1.0, MetaUpgrades.essence_find_mult({}, _cfg()))
	assert_eq(1.0, MetaUpgrades.essence_find_mult({"vitality": 9}, _cfg()))


func test_essence_find_mult_scales_with_attunement_level() -> void:
	# 1.0 + 4 * 0.05 = 1.20
	assert_eq(1.20, MetaUpgrades.essence_find_mult({"attunement": 4}, _cfg()))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `MetaUpgrades` is an unknown identifier (the class does not exist yet); the suite parse-errors on `test_meta_upgrades`.

- [ ] **Step 3: Implement**

Create `scripts/gameplay/meta/meta_upgrades.gd`:

```gdscript
## MetaUpgrades — the 5 permanent upgrade tracks: catalog, the geometric cost curve,
## and the two folds (combat stats onto a HeroStatBlock; the Essence-find multiplier).
## Pure RefCounted like CardPool — all-static, no scene tree, no save mutation. The
## spend-side mutation of SaveData.meta_upgrade_levels lives in MetaUpgradeScreen via
## buy() (which returns a NEW dict and never touches the save). Headlessly testable.
class_name MetaUpgrades
extends RefCounted

## Stable ids. The four combat tracks mirror the M2 cards (so a meta level and a
## card on the same stat compose additively); `attunement` is meta-only (Essence find).
const TRACK_IDS: Array[String] = ["vitality", "power", "haste", "overcharge", "attunement"]

const NAMES: Dictionary = {
	"vitality": "Vitality",
	"power": "Power",
	"haste": "Haste",
	"overcharge": "Overcharge",
	"attunement": "Attunement",
}


## Human-readable track name. Empty string for unknown ids.
static func display_name(id: String) -> String:
	return NAMES.get(id, "")


## Short effect text, "+N <effect> / level". Empty string for unknown ids.
static func description(id: String, cfg: BalanceConfig) -> String:
	match id:
		"vitality":
			return "+%d Max HP / level" % cfg.m3_meta_hp_step
		"power":
			return "+%d%% Damage / level" % int(round(cfg.m3_meta_damage_step * 100.0))
		"haste":
			return "+%d%% Fire rate / level" % int(round(cfg.m3_meta_fire_rate_step * 100.0))
		"overcharge":
			return "+%d%% Nova damage / level" % int(round(cfg.m3_meta_nova_damage_step * 100.0))
		"attunement":
			return "+%d%% Essence earned / level" % int(round(cfg.m3_meta_essence_find_step * 100.0))
		_:
			return ""


## Per-track level cap (shared across tracks).
static func max_level(cfg: BalanceConfig) -> int:
	return cfg.m3_meta_max_level


## Current level of `id`, 0 when absent.
static func level_of(levels: Dictionary, id: String) -> int:
	return levels.get(id, 0)


## True when `id` is at (or past) the cap.
static func is_maxed(levels: Dictionary, id: String, cfg: BalanceConfig) -> bool:
	return level_of(levels, id) >= max_level(cfg)


## Essence cost to go from `current_level` to `current_level + 1`. 0 when maxed.
static func cost(id: String, current_level: int, cfg: BalanceConfig) -> int:
	if current_level >= max_level(cfg):
		return 0
	return int(round(float(cfg.m3_meta_cost_base) * pow(cfg.m3_meta_cost_growth, current_level)))


## True when `id` is not maxed and `essence_balance` covers the next-level cost.
static func can_buy(levels: Dictionary, id: String, essence_balance: int, cfg: BalanceConfig) -> bool:
	if is_maxed(levels, id, cfg):
		return false
	return essence_balance >= cost(id, level_of(levels, id), cfg)


## Return a NEW levels dict with `id` incremented (clamped to max_level). Pure:
## the input dict is not mutated and the save is never touched. Buying a maxed
## track is a no-op (returns an equivalent dict still at max).
static func buy(levels: Dictionary, id: String, cfg: BalanceConfig) -> Dictionary:
	var result: Dictionary = levels.duplicate(true)
	var next: int = mini(level_of(levels, id) + 1, max_level(cfg))
	result[id] = next
	return result


## Fold the permanent combat tracks ADDITIVELY onto a fresh HeroStatBlock. Called
## once at run start (RunController._ready) before per-run cards stack on top.
## `attunement` is NOT a combat stat — it only feeds essence_find_mult.
static func apply_to_stat_block(levels: Dictionary, sb: HeroStatBlock, cfg: BalanceConfig) -> void:
	sb.max_hp_add += level_of(levels, "vitality") * cfg.m3_meta_hp_step
	sb.damage_mult += float(level_of(levels, "power")) * cfg.m3_meta_damage_step
	sb.fire_rate_mult += float(level_of(levels, "haste")) * cfg.m3_meta_fire_rate_step
	sb.nova_damage_mult += float(level_of(levels, "overcharge")) * cfg.m3_meta_nova_damage_step


## The Essence-find multiplier (the Attunement track). 1.0 with no Attunement.
static func essence_find_mult(levels: Dictionary, cfg: BalanceConfig) -> float:
	return 1.0 + float(level_of(levels, "attunement")) * cfg.m3_meta_essence_find_step
```

- [ ] **Step 4: Import, then run to verify it passes**

First regenerate the class cache for the new `class_name` (NEVER use `--check-only` — it hangs on 4.6.x):
`godot --headless --path . --import`
Then run the suite:
`godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_meta_upgrades` shows 23 PASS lines (catalog: `test_track_ids_are_the_five_frozen_ids`, `test_display_names`, `test_descriptions_nonempty_for_each_track`, `test_max_level_reads_config`; level_of: `test_level_of_defaults_missing_to_zero`; cost: `test_cost_at_level_zero_is_base`, `test_cost_curve_values`, `test_cost_is_strictly_monotonic_increasing`, `test_cost_is_zero_when_maxed`; `test_is_maxed`; can_buy: `test_can_buy_requires_affordable_and_not_maxed`, `test_can_buy_false_when_maxed`; buy: `test_buy_returns_new_dict_and_does_not_mutate_input`, `test_buy_clamps_at_max_level`, `test_buy_from_missing_key_starts_at_one`; apply: `test_apply_to_stat_block_folds_each_combat_track`, `test_apply_ignores_attunement_as_combat_stat`, `test_apply_empty_levels_leaves_defaults`, `test_apply_composes_additively_with_a_card_on_same_stat`; find_mult: `test_essence_find_mult_base_is_one_with_no_attunement`, `test_essence_find_mult_scales_with_attunement_level`), suite-wide `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/meta/meta_upgrades.gd scripts/gameplay/meta/meta_upgrades.gd.uid tests/test_meta_upgrades.gd
git commit -m "feat(meta): add MetaUpgrades pure permanent-track helper"
```

---

---

### Task 5: SaveData.meta_upgrade_levels + schema v1→v2 + round-trip + hydrate backfill

**Files:**
- Modify: `scripts/save/save_data.gd` — `CURRENT_SCHEMA_VERSION` (1→2), add field `meta_upgrade_levels`, `hydrate()`, `to_dict()`, `from_dict()`.
- Test: `tests/test_save_data_meta.gd` (new).

**Interfaces:**
- Consumes: `MetaUpgrades.TRACK_IDS: Array[String]` (Phase A, Task 2 — `["vitality","power","haste","overcharge","attunement"]`); `Enums.ALL_CURRENCY_TYPES`, `Enums.CURRENCY_TYPE_KEYS` (existing).
- Produces: `SaveData.CURRENT_SCHEMA_VERSION == 2`; `SaveData.meta_upgrade_levels: Dictionary` (track_id:String → level:int); `SaveData.to_dict()` carries `"meta_upgrade_levels"`; `SaveData.from_dict(d)` reads it then `hydrate()` backfills every `MetaUpgrades.TRACK_IDS` key to `0`. Relied on by Task 6 (migrator target version), the MetaUpgradeScreen, RunController, and `integration_meta_loop`.

- [ ] **Step 1: Write the failing test**

Create `tests/test_save_data_meta.gd`:

```gdscript
## SaveData — M3a meta-upgrade levels persistence: round-trip, hydrate backfill,
## schema version bump. Pure RefCounted logic, no SceneTree needed.
extends TestCase


func test_schema_version_is_two() -> void:
	assert_eq(2, SaveData.CURRENT_SCHEMA_VERSION, "M3a bumps schema to v2")


func test_new_game_hydrates_all_tracks_to_zero() -> void:
	var data: SaveData = SaveData.new_game()
	for track_id: String in MetaUpgrades.TRACK_IDS:
		assert_true(
			data.meta_upgrade_levels.has(track_id),
			"new_game must backfill track '%s'" % track_id
		)
		assert_eq(0, int(data.meta_upgrade_levels[track_id]), "default level is 0")


func test_round_trip_preserves_levels() -> void:
	var data: SaveData = SaveData.new_game()
	data.meta_upgrade_levels["vitality"] = 5
	data.meta_upgrade_levels["power"] = 3
	data.meta_upgrade_levels["attunement"] = 10

	var doc: Dictionary = data.to_dict()
	assert_true(doc.has("meta_upgrade_levels"), "to_dict must carry meta_upgrade_levels")

	var restored: SaveData = SaveData.from_dict(doc)
	assert_eq(5, int(restored.meta_upgrade_levels["vitality"]))
	assert_eq(3, int(restored.meta_upgrade_levels["power"]))
	assert_eq(10, int(restored.meta_upgrade_levels["attunement"]))


func test_to_dict_does_not_alias_internal_dict() -> void:
	# Mutating the dict returned by to_dict must not corrupt the live SaveData.
	var data: SaveData = SaveData.new_game()
	data.meta_upgrade_levels["haste"] = 2
	var doc: Dictionary = data.to_dict()
	(doc["meta_upgrade_levels"] as Dictionary)["haste"] = 999
	assert_eq(2, int(data.meta_upgrade_levels["haste"]), "to_dict must deep-copy the dict")


func test_from_dict_backfills_missing_tracks() -> void:
	# A partial dict (only one track present) must come back fully hydrated.
	var doc: Dictionary = {
		"schema_version": 2,
		"currencies": {},
		"meta_upgrade_levels": {"power": 4},
	}
	var data: SaveData = SaveData.from_dict(doc)
	assert_eq(4, int(data.meta_upgrade_levels["power"]))
	for track_id: String in MetaUpgrades.TRACK_IDS:
		assert_true(data.meta_upgrade_levels.has(track_id), "hydrate backfills '%s'" % track_id)
	assert_eq(0, int(data.meta_upgrade_levels["vitality"]), "absent track backfilled to 0")


func test_from_dict_without_meta_key_yields_all_zero() -> void:
	# A v1-shaped (already migrated) doc with no meta key still hydrates cleanly.
	var doc: Dictionary = {"schema_version": 2, "currencies": {}}
	var data: SaveData = SaveData.from_dict(doc)
	for track_id: String in MetaUpgrades.TRACK_IDS:
		assert_eq(0, int(data.meta_upgrade_levels.get(track_id, -1)), "missing key → 0")


func test_hydrate_is_idempotent_and_preserves_nonzero() -> void:
	var data: SaveData = SaveData.new()
	data.meta_upgrade_levels = {"overcharge": 7}
	data.hydrate()
	data.hydrate()
	assert_eq(7, int(data.meta_upgrade_levels["overcharge"]), "hydrate must not reset existing levels")
	assert_eq(0, int(data.meta_upgrade_levels["vitality"]))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `test_save_data_meta` reports failures (`test_schema_version_is_two` expects 2 but `CURRENT_SCHEMA_VERSION` is still 1; `test_new_game_hydrates_all_tracks_to_zero` fails because `meta_upgrade_levels` is unset/empty). Suite line shows `Failures:` greater than 0.

- [ ] **Step 3: Write minimal implementation**

Replace `scripts/save/save_data.gd` in full:

```gdscript
## The canonical persisted state of the game.
##
## JSON-serialised by `SaveSystem` as plain dicts/arrays (not via Resource serialisation —
## that path ties us to Godot internals and is brittle across engine upgrades).
##
## When this shape changes, bump `CURRENT_SCHEMA_VERSION` and add a migration in
## `SaveMigrator`. Fields must be additive; renames break legacy saves.
class_name SaveData
extends RefCounted

## Current schema version authored in code. Bump on every shape change.
## v2 (M3a): adds `meta_upgrade_levels` for the permanent meta-progression layer.
const CURRENT_SCHEMA_VERSION: int = 2

var schema_version: int = CURRENT_SCHEMA_VERSION

## Currency balances keyed by stable string (see Enums.CURRENCY_TYPE_KEYS).
## String keys — not enum values — because JSON keys must be strings and we want
## schema stability across Godot enum-name refactors.
var currencies: Dictionary = {}

var total_play_seconds: int = 0
var last_saved_unix_ms: int = 0
var ascension_level: int = 0
var essence_lifetime: int = 0

## M3a meta-progression: permanent upgrade levels keyed by MetaUpgrades.TRACK_IDS.
## track_id:String -> level:int. hydrate() backfills every track to 0.
var meta_upgrade_levels: Dictionary = {}


## Factory for a brand-new save. Already hydrated.
static func new_game() -> SaveData:
	var data := SaveData.new()
	data.last_saved_unix_ms = Time.get_unix_time_from_system() * 1000
	data.hydrate()
	return data


## Populate any missing structural defaults. Safe to call multiple times.
## Called by SaveSystem after each successful load.
func hydrate() -> void:
	for type: int in Enums.ALL_CURRENCY_TYPES:
		var key: String = Enums.CURRENCY_TYPE_KEYS[type]
		if not currencies.has(key):
			currencies[key] = 0
	for track_id: String in MetaUpgrades.TRACK_IDS:
		if not meta_upgrade_levels.has(track_id):
			meta_upgrade_levels[track_id] = 0


## Convert to a plain Dictionary suitable for JSON.stringify.
func to_dict() -> Dictionary:
	return {
		"schema_version": schema_version,
		"currencies": currencies.duplicate(),
		"total_play_seconds": total_play_seconds,
		"last_saved_unix_ms": last_saved_unix_ms,
		"ascension_level": ascension_level,
		"essence_lifetime": essence_lifetime,
		"meta_upgrade_levels": meta_upgrade_levels.duplicate(),
	}


## Inverse of `to_dict`. Expects an already-migrated dictionary.
static func from_dict(d: Dictionary) -> SaveData:
	var data := SaveData.new()
	data.schema_version = int(d.get("schema_version", CURRENT_SCHEMA_VERSION))
	data.currencies = (d.get("currencies", {}) as Dictionary).duplicate()
	data.total_play_seconds = int(d.get("total_play_seconds", 0))
	data.last_saved_unix_ms = int(d.get("last_saved_unix_ms", 0))
	data.ascension_level = int(d.get("ascension_level", 0))
	data.essence_lifetime = int(d.get("essence_lifetime", 0))
	data.meta_upgrade_levels = (d.get("meta_upgrade_levels", {}) as Dictionary).duplicate()
	data.hydrate()
	return data


## Helper for wallet/etc. to read a currency balance.
func get_currency(type: int) -> int:
	hydrate()
	return int(currencies[Enums.CURRENCY_TYPE_KEYS[type]])


## Helper — setter that goes through the string-key map.
func set_currency(type: int, value: int) -> void:
	hydrate()
	currencies[Enums.CURRENCY_TYPE_KEYS[type]] = value
```

- [ ] **Step 4: Run test to verify it passes**

> Note: `MetaUpgrades` is a `class_name` introduced in Phase A (Task 2). It is referenced here at compile time. If the suite reports `MetaUpgrades` unresolved, run `godot --headless --path . --import` once (regenerates `.godot/global_script_class_cache.cfg`) then re-run the suite. Never use `--check-only` (hangs on this 4.6.x build).

Run: `godot --headless --path . --import`
Then run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_save_data_meta` shows 7 PASS lines; the suite footer reports `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/save/save_data.gd scripts/save/save_data.gd.uid tests/test_save_data_meta.gd tests/test_save_data_meta.gd.uid
git commit -m "feat(save): persist meta_upgrade_levels and bump schema to v2"
```

---

### Task 6: SaveMigrator._migrate_v1_to_v2 (additive) + chained v0→v2

**Files:**
- Modify: `scripts/save/save_migrator.gd` — `migrate()` (extend the `match version` with a `1:` arm), add `_migrate_v1_to_v2()`.
- Test: `tests/test_save_migrator.gd` — ADD cases (existing cases stay; the three legacy cases that assert `schema_version == 1` are updated to the new target where they hit the full chain).

**Interfaces:**
- Consumes: `SaveData.CURRENT_SCHEMA_VERSION` (now `2`, from Task 5); existing `SaveMigrator.migrate(document)` loop + `_migrate_v0_to_v1(doc)`.
- Produces: `SaveMigrator._migrate_v1_to_v2(doc) -> Dictionary` (additive: sets `meta_upgrade_levels = {}` if absent, `schema_version = 2`, never touches currencies/other data); the `migrate()` loop now chains `v0 -> v1 -> v2`. Relied on by SaveSystem load path and `integration_save_roundtrip`.

- [ ] **Step 1: Write the failing test**

Replace `tests/test_save_migrator.gd` in full (existing cases retained, three updated for the v2 chain, four new v1→v2 / chain cases added):

```gdscript
## SaveMigrator — schema migration correctness (v0 → v1 → v2).
extends TestCase


func test_v0_to_v2_chains_and_preserves_currencies() -> void:
	# v0 has no gems and no meta layer; the full chain must add both, bump to v2,
	# and leave the real currency values untouched.
	var v0: Dictionary = {
		"schema_version": 0,
		"currencies": {
			"gold": 1234,
			"scrap": 50,
			"essence": 10,
			"essence_shards": 0,
			"ascension_shards": 0,
		},
		"total_play_seconds": 0,
	}

	var migrated: Dictionary = SaveMigrator.migrate(v0)

	assert_eq(2, migrated["schema_version"], "v0 must chain all the way to v2")
	assert_eq(1234, migrated["currencies"]["gold"])
	assert_eq(50, migrated["currencies"]["scrap"])
	assert_eq(0, migrated["currencies"]["gems"], "v0→v1 must add gems with default 0")
	assert_true(migrated.has("meta_upgrade_levels"), "v1→v2 must add meta_upgrade_levels")
	assert_true(
		(migrated["meta_upgrade_levels"] as Dictionary).is_empty(),
		"v1→v2 seeds an empty dict (SaveData.hydrate backfills tracks later)"
	)


func test_v1_to_v2_adds_empty_meta_dict_and_bumps_version() -> void:
	var v1: Dictionary = {
		"schema_version": 1,
		"currencies": {"gold": 7, "gems": 3},
		"essence_lifetime": 42,
	}

	var migrated: Dictionary = SaveMigrator.migrate(v1)

	assert_eq(2, migrated["schema_version"])
	assert_eq(7, migrated["currencies"]["gold"], "v1→v2 must not touch currencies")
	assert_eq(3, migrated["currencies"]["gems"])
	assert_eq(42, migrated["essence_lifetime"], "v1→v2 must not touch unrelated fields")
	assert_true(migrated.has("meta_upgrade_levels"))
	assert_true((migrated["meta_upgrade_levels"] as Dictionary).is_empty())


func test_v1_to_v2_preserves_existing_meta_levels() -> void:
	# If a v1 doc somehow already carries meta levels, the migration is a no-op
	# on that field (additive only — never clobbers).
	var v1: Dictionary = {
		"schema_version": 1,
		"currencies": {"gold": 1},
		"meta_upgrade_levels": {"vitality": 4, "power": 2},
	}

	var migrated: Dictionary = SaveMigrator.migrate(v1)

	assert_eq(2, migrated["schema_version"])
	assert_eq(4, int(migrated["meta_upgrade_levels"]["vitality"]))
	assert_eq(2, int(migrated["meta_upgrade_levels"]["power"]))


func test_missing_schema_version_treated_as_zero_chains_to_v2() -> void:
	var legacy: Dictionary = {"currencies": {"gold": 5}}
	var migrated: Dictionary = SaveMigrator.migrate(legacy)
	assert_eq(2, migrated["schema_version"], "absent version starts at v0, chains to v2")
	assert_eq(0, migrated["currencies"]["gems"])
	assert_true(migrated.has("meta_upgrade_levels"))


func test_current_version_unchanged() -> void:
	var current: Dictionary = {
		"schema_version": SaveData.CURRENT_SCHEMA_VERSION,
		"currencies": {"gold": 1, "gems": 2},
		"meta_upgrade_levels": {"haste": 9},
	}
	var result: Dictionary = SaveMigrator.migrate(current)
	assert_eq(SaveData.CURRENT_SCHEMA_VERSION, result["schema_version"])
	assert_eq(2, result["currencies"]["gems"])
	assert_eq(9, int(result["meta_upgrade_levels"]["haste"]), "already-current doc is untouched")


func test_future_version_returns_empty_dict_and_logs_error() -> void:
	# We can't easily intercept push_error in pure GDScript, but we can verify
	# the contract: returns empty dict to signal failure.
	var future: Dictionary = {"schema_version": SaveData.CURRENT_SCHEMA_VERSION + 1}
	var result: Dictionary = SaveMigrator.migrate(future)
	assert_true(result.is_empty(), "future schema_version must fail loud (empty dict)")


func test_migrate_does_not_mutate_input() -> void:
	var original: Dictionary = {
		"schema_version": 0,
		"currencies": {"gold": 100},
	}
	var snapshot: Dictionary = original.duplicate(true)

	SaveMigrator.migrate(original)

	assert_eq(snapshot["schema_version"], original["schema_version"], "input must not be mutated")
	assert_eq(snapshot["currencies"]["gold"], original["currencies"]["gold"])
	assert_false(original["currencies"].has("gems"), "input must not be mutated (no new fields)")
	assert_false(original.has("meta_upgrade_levels"), "input must not gain meta_upgrade_levels")
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `test_save_migrator` reports failures. `test_v0_to_v2_chains_and_preserves_currencies` and `test_v1_to_v2_*` fail because no `1:` arm exists in `migrate()`, so a v1 doc trips the `_:` branch (`No migration registered for schema v1 → v2`) and `migrate()` returns `{}` (empty). Suite footer reports `Failures:` greater than 0.

- [ ] **Step 3: Write minimal implementation**

Edit `scripts/save/save_migrator.gd` — add the `1:` arm to the `match version` block and append `_migrate_v1_to_v2()`.

In `migrate()`, change the match block from:

```gdscript
		match version:
			0:
				doc = _migrate_v0_to_v1(doc)
			_:
				push_error(
					"No migration registered for schema v%d → v%d. Add one in save_migrator.gd."
					% [version, version + 1]
				)
				return {}
```

to:

```gdscript
		match version:
			0:
				doc = _migrate_v0_to_v1(doc)
			1:
				doc = _migrate_v1_to_v2(doc)
			_:
				push_error(
					"No migration registered for schema v%d → v%d. Add one in save_migrator.gd."
					% [version, version + 1]
				)
				return {}
```

Then append this method to the end of the file (after `_migrate_v0_to_v1`):

```gdscript


## v1 → v2 migration (M3a). v1 had no permanent meta-progression; v2 introduces
## `meta_upgrade_levels`. Additive: seed an empty dict (SaveData.hydrate backfills
## every MetaUpgrades.TRACK_IDS to 0 on load). Never touches currencies or other fields.
static func _migrate_v1_to_v2(doc: Dictionary) -> Dictionary:
	var out: Dictionary = doc.duplicate(true)
	if not out.has("meta_upgrade_levels"):
		out["meta_upgrade_levels"] = {}
	out["schema_version"] = 2
	return out
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_save_migrator` shows 7 PASS lines (the renamed/updated cases plus the new v1→v2 and chain cases); the suite footer reports `Failures: 0`. No new `class_name` was added, so no `--import` is required.

- [ ] **Step 5: Commit**

```bash
git add scripts/save/save_migrator.gd scripts/save/save_migrator.gd.uid tests/test_save_migrator.gd tests/test_save_migrator.gd.uid
git commit -m "feat(save): add v1->v2 migration seeding meta_upgrade_levels"
```

---

---

### Task 7: RunState — floors/waves/bosses run tallies

**Files:**
- Modify: `scripts/gameplay/run_state.gd` (add `floors_cleared`, `waves_cleared`, `bosses_killed` fields, default 0).
- Test: `tests/test_run_state.gd` (extend — assert the three new tallies default to 0).

**Interfaces:**
- Consumes (existing): `RunState.new(seed_value: int = 0)`, `RunState.floor:int`, `RunState.run_gold:int`, `RunState.stat_block:HeroStatBlock`.
- Produces: `RunState.floors_cleared:int=0`, `RunState.waves_cleared:int=0`, `RunState.bosses_killed:int=0` — the run-progress counters Task 9's `_end_run` feeds into `EssenceReward.essence_for_run(...)`.

- [ ] **Step 1: Write the failing test**

In `tests/test_run_state.gd`, append the following test functions after the existing `test_add_gold_zero_is_noop` function (the last function in the file):

```gdscript


func test_floors_cleared_defaults_zero() -> void:
	var rs := RunState.new()
	assert_eq(0, rs.floors_cleared)


func test_waves_cleared_defaults_zero() -> void:
	var rs := RunState.new()
	assert_eq(0, rs.waves_cleared)


func test_bosses_killed_defaults_zero() -> void:
	var rs := RunState.new()
	assert_eq(0, rs.bosses_killed)


func test_tallies_default_zero_with_seed() -> void:
	var rs := RunState.new(99)
	assert_eq(0, rs.floors_cleared)
	assert_eq(0, rs.waves_cleared)
	assert_eq(0, rs.bosses_killed)
```

- [ ] **Step 2: Run it, verify it FAILS**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `test_run_state` reports failures (and/or parse/resolve errors) because `RunState` has no `floors_cleared` / `waves_cleared` / `bosses_killed` members yet; `rs.floors_cleared` does not resolve and the new tests cannot pass. The `Failures:` line is non-zero.

- [ ] **Step 3: Implement**

In `scripts/gameplay/run_state.gd`, add the three tally fields. Replace this exact block:

```gdscript
var floor: int = 1
var run_gold: int = 0
var seed: int = 0
var stat_block: HeroStatBlock
```

with:

```gdscript
var floor: int = 1
var run_gold: int = 0
var seed: int = 0
var stat_block: HeroStatBlock

## Run-progress tallies (M3a). Incremented by RunController during the run and
## read at run end to compute the Essence reward (EssenceReward.essence_for_run).
## floors_cleared = floors whose boss was killed; bosses_killed = same count
## (one boss per floor, kept distinct so the formula can weight boss kills);
## waves_cleared = total non-boss waves cleared across all floors (partial-floor
## progress credited, so a death still pays Essence).
var floors_cleared: int = 0
var waves_cleared: int = 0
var bosses_killed: int = 0
```

- [ ] **Step 4: Run, verify PASS**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_run_state` shows all its PASS lines including the four new ones (`test_floors_cleared_defaults_zero`, `test_waves_cleared_defaults_zero`, `test_bosses_killed_defaults_zero`, `test_tallies_default_zero_with_seed`); the suite reports `Failures: 0`.

(No `--import` needed: `RunState` is an existing `class_name`; this task only adds fields, it does not introduce a new global.)

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/run_state.gd tests/test_run_state.gd
git commit -m "feat(gameplay): add RunState floors/waves/bosses run tallies"
```

---

### Task 8: FloorEndOverlay — 3-arg show_summary with Essence line

**Files:**
- Modify: `scripts/ui/floor_end_overlay.gd` (`show_summary` signature `(banked, floor_reached)` → `(banked_gold, essence_earned, floor_reached)`; add an "Essence +N" line).

**Interfaces:**
- Consumes (existing): the overlay's own `_clear_box()`, `_mode`, `Mode.SUMMARY`, `_title`, `_box`, `_on_dismissed`.
- Produces: `FloorEndOverlay.show_summary(banked_gold: int, essence_earned: int, floor_reached: int) -> void` — the frozen §13 signature that Task 9's `_end_run` calls as `floor_end_overlay.show_summary(banked, essence, run_state.floor)`.

> No isolated unit test by design (a Control-building CanvasLayer needs a live tree). Verify parse+resolve via `--import` and a green suite; the new summary line + 3-arg call are proven end-to-end by `integration_meta_loop.gd` (Phase E). **Separate review.**

- [ ] **Step 1: Assert the suite is green before the change**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` (baseline — no new unit test; this overlay surface is visual and is driven by Phase E's integration test).

- [ ] **Step 2: Replace `show_summary` with the 3-arg, Essence-aware version**

In `scripts/ui/floor_end_overlay.gd`, replace this exact function (the `show_summary` under the `## End of run:` doc comment):

```gdscript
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
```

with:

```gdscript
## End of run: show banked gold + Essence earned + floor reached; a tap dismisses
## to menu. (M3a) Essence is the fixed end-of-run meta grant — shown on its own
## "Essence +N" line under the banked gold, above the floor reached.
func show_summary(banked_gold: int, essence_earned: int, floor_reached: int) -> void:
	_clear_box()
	_mode = Mode.SUMMARY
	_title.text = "Run Over"

	var summary := Label.new()
	summary.text = "Banked %d gold\nEssence +%d\nReached floor %d" % [banked_gold, essence_earned, floor_reached]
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
```

Also update the class doc comment at the top of the file so it documents the new signature. Replace this exact line:

```gdscript
##  * show_summary(banked, floor_reached) — the end-of-run reward panel; a tap
```

with:

```gdscript
##  * show_summary(banked_gold, essence_earned, floor_reached) — the end-of-run
##    reward panel (banked gold, Essence earned, floor reached); a tap
```

- [ ] **Step 3: Verify it parses + resolves and the suite stays green**

Run: `godot --headless --path . --import`
Expected: exit 0, no parse/resolve errors (`FloorEndOverlay` re-resolves; the 3-arg `show_summary` is the only call surface that changes).

Then run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` — the whole suite still passes (no unit references `show_summary`; the only caller is `RunController`, updated in Task 9).

(No `--import` is strictly required here — `FloorEndOverlay` is an existing `class_name`, not a new global — but the project convention runs `--import` once before the suite after any script edit; either order produces a clean parse.)

- [ ] **Step 4: Commit**

```bash
git add scripts/ui/floor_end_overlay.gd
git commit -m "feat(ui): FloorEndOverlay.show_summary shows Essence earned (3-arg)"
```

---

### Task 9: RunController — meta-apply at run start, run tallies, Essence award

**Files:**
- Modify: `scripts/gameplay/run_controller.gd`:
  - `_ready` — after `run_state = RunState.new(seed_value)` and before `_begin_floor()`: read meta levels from `SaveSystem.current.meta_upgrade_levels`, fold them into `run_state.stat_block` via `MetaUpgrades.apply_to_stat_block`, and cache `_essence_find_mult`.
  - `_on_wave_cleared` — tally `run_state.waves_cleared += 1` (every wave), and on the `floor_cleared` branch tally `run_state.floors_cleared += 1` + `run_state.bosses_killed += 1`.
  - `_end_run` — after the existing gold bank: compute Essence via `EssenceReward.essence_for_run`, credit the wallet, accumulate `essence_lifetime`, emit `essence_earned`, and call the 3-arg `floor_end_overlay.show_summary`.
  - Add field `var _essence_find_mult: float = 1.0`.

**Interfaces:**
- Consumes (Phase A/B + existing): `MetaUpgrades.apply_to_stat_block(levels: Dictionary, sb: HeroStatBlock, cfg: BalanceConfig) -> void`; `MetaUpgrades.essence_find_mult(levels: Dictionary, cfg: BalanceConfig) -> float`; `EssenceReward.essence_for_run(floors_cleared: int, waves_cleared: int, bosses_killed: int, find_mult: float, cfg: BalanceConfig) -> int`; `SaveSystem.current.meta_upgrade_levels: Dictionary`; `SaveSystem.current.essence_lifetime: int`; `CurrencyWallet.add(type: int, amount: int) -> void`; `Enums.CurrencyType.ESSENCE`; `EventBus.essence_earned(amount: int)`; `FloorEndOverlay.show_summary(banked_gold: int, essence_earned: int, floor_reached: int) -> void` (Task 8); `RunState.floors_cleared/waves_cleared/bosses_killed` (Task 7).
- Produces: nothing new for later tasks — this is the behavioural wiring the M3a exit criterion runs through (proven by Task 13 `integration_meta_loop.gd` and the balance sim).

> No isolated unit test by design (live tree + Arena + overlay + autoloads). Verify it parses + the suite stays green via `--import` + `tests/test_runner.tscn`; the meta-seed → tally → award path is proven end-to-end by `integration_meta_loop.gd` (Phase E). **Separate review.**

- [ ] **Step 1: Assert the suite is green before the change**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` (baseline — RunController has no unit; its behaviour is proven in Phase E, not by a unit).

- [ ] **Step 2: Add the `_essence_find_mult` field**

In `scripts/gameplay/run_controller.gd`, replace this exact block:

```gdscript
var _phase: int = RunPhase.FLOOR_INTRO
var _wave: int = 0
var _pending_after: String = ""
var _rng := RandomNumberGenerator.new()
```

with:

```gdscript
var _phase: int = RunPhase.FLOOR_INTRO
var _wave: int = 0
var _pending_after: String = ""
var _rng := RandomNumberGenerator.new()

## Essence-Find multiplier (M3a). Cached once at run start from the permanent
## Attunement track and applied to the end-of-run Essence grant in _end_run.
var _essence_find_mult: float = 1.0
```

- [ ] **Step 3: Seed the permanent meta layer at run start**

In `_ready`, replace this exact block:

```gdscript
	var seed_value: int = injected_seed if injected_seed >= 0 else DEFAULT_SEED
	run_state = RunState.new(seed_value)
	_rng.seed = run_state.seed
```

with:

```gdscript
	var seed_value: int = injected_seed if injected_seed >= 0 else DEFAULT_SEED
	run_state = RunState.new(seed_value)
	_rng.seed = run_state.seed

	# Fold the permanent meta-upgrade layer into the run's starting stat block
	# (Approach 1): the meta levels become the base that per-run cards stack onto,
	# and effective() already reads the whole stack — so Hero/Arena/HUD are unchanged.
	var meta_levels: Dictionary = SaveSystem.current.meta_upgrade_levels
	MetaUpgrades.apply_to_stat_block(meta_levels, run_state.stat_block, _cfg)
	_essence_find_mult = MetaUpgrades.essence_find_mult(meta_levels, _cfg)
```

- [ ] **Step 4: Tally waves/floors/bosses on wave clear**

In `_on_wave_cleared`, replace this exact function:

```gdscript
func _on_wave_cleared() -> void:
	EventBus.wave_cleared.emit(_wave)
	if _wave == _cfg.m2_waves_per_floor:
		EventBus.floor_cleared.emit(run_state.floor)
		_open_card_pick("floor_end")
	elif _wave % 5 == 0:
		_open_card_pick("next_wave")
	else:
		_advance_wave()
```

with:

```gdscript
func _on_wave_cleared() -> void:
	run_state.waves_cleared += 1
	EventBus.wave_cleared.emit(_wave)
	if _wave == _cfg.m2_waves_per_floor:
		run_state.floors_cleared += 1
		run_state.bosses_killed += 1
		EventBus.floor_cleared.emit(run_state.floor)
		_open_card_pick("floor_end")
	elif _wave % 5 == 0:
		_open_card_pick("next_wave")
	else:
		_advance_wave()
```

- [ ] **Step 5: Award Essence at run end**

In `_end_run`, replace this exact function:

```gdscript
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
```

with:

```gdscript
func _end_run(died: bool) -> void:
	if _phase == RunPhase.ENDED:
		return
	_phase = RunPhase.ENDED
	var frac: float = _cfg.m2_death_bank_fraction if died else 1.0
	var banked: int = RunEconomy.bank_amount(run_state.run_gold, frac)
	CurrencyWallet.add(Enums.CurrencyType.GOLD, banked)
	EventBus.run_banked.emit(banked, died)
	EventBus.run_ended.emit(died)

	# M3a: award Essence scaled to run depth (paid on every run end, win or lose;
	# a death still pays for the waves cleared, satisfying "dying upgrades you").
	var essence: int = EssenceReward.essence_for_run(
		run_state.floors_cleared, run_state.waves_cleared, run_state.bosses_killed,
		_essence_find_mult, _cfg)
	CurrencyWallet.add(Enums.CurrencyType.ESSENCE, essence)
	SaveSystem.current.essence_lifetime += essence
	EventBus.essence_earned.emit(essence)

	floor_end_overlay.show_summary(banked, essence, run_state.floor)
```

- [ ] **Step 6: Verify it parses + resolves and the suite stays green**

Run: `godot --headless --path . --import`
Expected: exit 0, no parse/resolve errors (`MetaUpgrades.apply_to_stat_block` / `essence_find_mult`, `EssenceReward.essence_for_run`, `SaveSystem.current.meta_upgrade_levels` / `essence_lifetime`, `CurrencyWallet.add`, `Enums.CurrencyType.ESSENCE`, `EventBus.essence_earned`, and the 3-arg `FloorEndOverlay.show_summary` all resolve — they were produced in Phases A/B and Task 8).

Then run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` — the whole suite still passes (RunController has no unit; the rest of the suite is unaffected).

Then boot-check the run scene still loads cleanly: `godot --headless --path . --quit-after 5`
Expected: boots, exit 0, no errors referencing `run_controller.gd` or `run.tscn` (the run scene root resolves all its M3a dependencies).

- [ ] **Step 7: Commit**

```bash
git add scripts/gameplay/run_controller.gd
git commit -m "feat(gameplay): RunController seeds meta layer, tallies depth, awards Essence"
```

---

### Task 10: MetaUpgradeScreen + `scenes/meta_upgrade.tscn`

**Files:**
- Create: `scripts/ui/meta_upgrade_screen.gd` (`class_name MetaUpgradeScreen extends Control`)
- Create: `scenes/meta_upgrade.tscn` (root node uses the above script)

**Interfaces:**
- Consumes:
  - `MetaUpgrades.TRACK_IDS: Array[String]` (Phase B); `MetaUpgrades.display_name(id: String) -> String`; `MetaUpgrades.description(id: String, cfg: BalanceConfig) -> String`; `MetaUpgrades.level_of(levels: Dictionary, id: String) -> int`; `MetaUpgrades.max_level(cfg: BalanceConfig) -> int`; `MetaUpgrades.is_maxed(levels: Dictionary, id: String, cfg: BalanceConfig) -> bool`; `MetaUpgrades.cost(id: String, current_level: int, cfg: BalanceConfig) -> int`; `MetaUpgrades.can_buy(levels: Dictionary, id: String, essence_balance: int, cfg: BalanceConfig) -> bool`; `MetaUpgrades.buy(levels: Dictionary, id: String, cfg: BalanceConfig) -> Dictionary`.
  - Autoloads: `CurrencyWallet.get_balance(type: int) -> int`, `CurrencyWallet.try_spend(type: int, amount: int) -> bool`; `SaveSystem.current` (a `SaveData` with `var meta_upgrade_levels: Dictionary`), `SaveSystem.save() -> void`; `Balance.config -> BalanceConfig`; `EventBus.meta_upgrade_purchased(track_id: String, new_level: int)` and `EventBus.scene_transition_requested(scene_path: String)`.
  - `Enums.CurrencyType.ESSENCE` (existing).
- Produces:
  - `MetaUpgradeScreen` (Control, programmatic). No public methods other than `_ready()`; behaviour proven by `integration_meta_loop.gd` (Phase E) which boots `scenes/meta_upgrade.tscn`, reads its essence label, drives a track buy button, and asserts the level/balance/persistence change. The integration seams it exposes: `essence_balance_text() -> String`, `buy_button_for(id: String) -> Button`, `level_text_for(id: String) -> String` (read by the integration test).

> No isolated unit test: the screen builds Control nodes and needs a live tree (it `add_child`s rows/buttons), and is fully exercised by `integration_meta_loop.gd` (Phase E). Verify here that it parses + resolves via `--import`, that the scene file boots headlessly without error, and that the suite stays green. Built programmatically in the M1 LAYOUT style like `ChoiceCardOverlay` / `FloorEndOverlay` (spec §8).

- [ ] **Step 1: Assert the suite is green before the change**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` (baseline — no new unit test is added for this visual screen; behaviour is proven in Phase E's `integration_meta_loop.gd`). This confirms Phases A–C are in and `MetaUpgrades` resolves before building UI on top of it.

- [ ] **Step 2: Write the screen**

Create `scripts/ui/meta_upgrade_screen.gd`:

```gdscript
## Meta Upgrade screen (M3a). A Control built programmatically in the M1 LAYOUT
## style (like ChoiceCardOverlay / FloorEndOverlay / main_menu_controller). Shows
## the current Essence balance at the top, one row per MetaUpgrades track
## (display name, "Lv X/10", effect text, and a buy button reading the next cost
## or "MAX"), and a Back button.
##
## Buy path (spec §8, frozen contract §13): on a track's buy button, if
## MetaUpgrades.can_buy(levels, id, wallet ESSENCE balance, cfg):
##   CurrencyWallet.try_spend(ESSENCE, cost)  ->  on success
##   SaveSystem.current.meta_upgrade_levels = MetaUpgrades.buy(levels, id, cfg)
##   SaveSystem.save()                        (persist via the existing save path)
##   EventBus.meta_upgrade_purchased.emit(id, MetaUpgrades.level_of(new_levels, id))
##   refresh the row + the balance label.
## The level mutation lives ONLY here, through buy(); MetaUpgrades stays pure.
##
## Back -> EventBus.scene_transition_requested.emit("res://scenes/main_menu.tscn")
## (all routing through SceneRouter, per the M0 rule — no direct change_scene_to_file).
class_name MetaUpgradeScreen
extends Control

const MAIN_MENU_PATH: String = "res://scenes/main_menu.tscn"

var _cfg: BalanceConfig
var _balance_label: Label
## track_id -> the row's level Label, effect Label, and buy Button (refreshed on buy).
var _level_labels: Dictionary = {}
var _effect_labels: Dictionary = {}
var _buy_buttons: Dictionary = {}


func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	_cfg = Balance.config
	_build_ui()
	_refresh()


func _build_ui() -> void:
	# Full-screen dark background.
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.06, 0.09, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# Vertical column, centred-top, holding the balance header, the track rows,
	# and the Back button.
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 24)
	column.anchor_left = 0.5
	column.anchor_right = 0.5
	column.anchor_top = 0.0
	column.offset_left = -460
	column.offset_right = 460
	column.offset_top = 120
	add_child(column)

	var title := Label.new()
	title.text = "Upgrades"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 52)
	title.custom_minimum_size = Vector2(920, 0)
	column.add_child(title)

	_balance_label = Label.new()
	_balance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_balance_label.add_theme_font_size_override("font_size", 36)
	_balance_label.custom_minimum_size = Vector2(920, 0)
	column.add_child(_balance_label)

	for id: String in MetaUpgrades.TRACK_IDS:
		column.add_child(_build_row(id))

	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(360, 88)
	back.add_theme_font_size_override("font_size", 34)
	back.pressed.connect(_on_back_pressed)
	column.add_child(back)


## One row per track: [ name + Lv X/10 + effect ] on the left, buy button on the right.
func _build_row(id: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	row.custom_minimum_size = Vector2(920, 120)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size = Vector2(560, 0)

	var name_label := Label.new()
	name_label.add_theme_font_size_override("font_size", 34)
	info.add_child(name_label)

	var level_label := Label.new()
	level_label.add_theme_font_size_override("font_size", 28)
	info.add_child(level_label)
	_level_labels[id] = level_label

	var effect_label := Label.new()
	effect_label.add_theme_font_size_override("font_size", 24)
	effect_label.text = MetaUpgrades.description(id, _cfg)
	info.add_child(effect_label)
	_effect_labels[id] = effect_label

	# Name is static; set it once here (level text is refreshed).
	name_label.text = MetaUpgrades.display_name(id)

	row.add_child(info)

	var buy := Button.new()
	buy.custom_minimum_size = Vector2(280, 96)
	buy.add_theme_font_size_override("font_size", 30)
	buy.pressed.connect(_on_buy_pressed.bind(id))
	_buy_buttons[id] = buy
	row.add_child(buy)

	return row


func _refresh() -> void:
	var levels: Dictionary = SaveSystem.current.meta_upgrade_levels
	var balance: int = CurrencyWallet.get_balance(Enums.CurrencyType.ESSENCE)
	_balance_label.text = "Essence: %d" % balance

	for id: String in MetaUpgrades.TRACK_IDS:
		var lvl: int = MetaUpgrades.level_of(levels, id)
		var max_lvl: int = MetaUpgrades.max_level(_cfg)
		var level_label: Label = _level_labels[id]
		level_label.text = "Lv %d/%d" % [lvl, max_lvl]

		var buy: Button = _buy_buttons[id]
		if MetaUpgrades.is_maxed(levels, id, _cfg):
			buy.text = "MAX"
			buy.disabled = true
		else:
			var c: int = MetaUpgrades.cost(id, lvl, _cfg)
			buy.text = "Buy (%d)" % c
			buy.disabled = not MetaUpgrades.can_buy(levels, id, balance, _cfg)


func _on_buy_pressed(id: String) -> void:
	var levels: Dictionary = SaveSystem.current.meta_upgrade_levels
	var balance: int = CurrencyWallet.get_balance(Enums.CurrencyType.ESSENCE)
	if not MetaUpgrades.can_buy(levels, id, balance, _cfg):
		return
	var c: int = MetaUpgrades.cost(id, MetaUpgrades.level_of(levels, id), _cfg)
	if not CurrencyWallet.try_spend(Enums.CurrencyType.ESSENCE, c):
		return   # belt-and-suspenders: wallet guard rejected (insufficient funds)
	var new_levels: Dictionary = MetaUpgrades.buy(levels, id, _cfg)
	SaveSystem.current.meta_upgrade_levels = new_levels
	SaveSystem.save()
	EventBus.meta_upgrade_purchased.emit(id, MetaUpgrades.level_of(new_levels, id))
	_refresh()


func _on_back_pressed() -> void:
	EventBus.scene_transition_requested.emit(MAIN_MENU_PATH)


# ---- Integration seams (read by integration_meta_loop.gd) ----

## The Essence header text, e.g. "Essence: 60".
func essence_balance_text() -> String:
	return _balance_label.text


## The buy Button node for a track id (so a test can press it).
func buy_button_for(id: String) -> Button:
	return _buy_buttons.get(id, null) as Button


## The "Lv X/10" text for a track id.
func level_text_for(id: String) -> String:
	var label: Label = _level_labels.get(id, null) as Label
	return label.text if label != null else ""
```

- [ ] **Step 3: Create the scene that hosts the screen**

Create `scenes/meta_upgrade.tscn` (a single Control root running the screen script — same minimal shape as `scenes/main_menu.tscn`, which lets the controller build the UI in `_ready`):

```
[gd_scene load_steps=2 format=3 uid="uid://c3m0e0t0a0u0p0g0r0a0d0e0"]

[ext_resource type="Script" path="res://scripts/ui/meta_upgrade_screen.gd" id="1_meta_upgrade"]

[node name="MetaUpgrade" type="Control"]
layout_mode = 3
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
script = ExtResource("1_meta_upgrade")
```

- [ ] **Step 4: Verify it parses + resolves, the scene boots, and the suite stays green** (NEW `class_name` → `--import` first)

Run: `godot --headless --path . --import`
Expected: exit 0, no parse/resolve errors (the `--import` regenerates the global class cache so `MetaUpgradeScreen` resolves and imports `scenes/meta_upgrade.tscn`; `MetaUpgrades` already exists from Phase B). **Never** `--check-only` (hangs on 4.6.x).

Then run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0` — the whole suite still passes (the new `class_name` now resolves; no test references the screen yet).

Then boot-check the scene loads + builds its UI without error:
Run: `godot --headless --path . scenes/meta_upgrade.tscn --quit-after 3`
Expected: exit 0, no `SCRIPT ERROR` / `Parse Error` / `ERROR` lines in output (the screen builds its rows in `_ready`; `Balance.config`, `SaveSystem.current.meta_upgrade_levels`, and `MetaUpgrades.*` all resolve at runtime under the booted autoloads). `--quit-after 3` runs 3 frames then exits so it does not hang headless.

- [ ] **Step 5: Commit**

```bash
git add scripts/ui/meta_upgrade_screen.gd scripts/ui/meta_upgrade_screen.gd.uid scenes/meta_upgrade.tscn
git commit -m "feat(ui): add MetaUpgradeScreen + meta_upgrade scene (spend Essence on tracks)"
```

---

### Task 11: Main-menu "Upgrades" button → meta scene + scene-flow assertion

**Files:**
- Modify: `scripts/ui/main_menu_controller.gd` — `_build_ui()` (add a second "Upgrades" button) + a new `_on_upgrades_pressed()` handler.
- Modify: `tests/integration_scene_flow.gd` — `_process()` `match _step` (add an Upgrades round-trip arm before the existing Start-Run flow) + the `expected_first` list in `_finish()`.

**Interfaces:**
- Consumes:
  - `EventBus.scene_transition_requested(scene_path: String)` (existing) → `SceneRouter` performs the load.
  - `scenes/meta_upgrade.tscn` (Task 10) at `res://scenes/meta_upgrade.tscn`; `MetaUpgradeScreen` root with a `Back` button that emits `scene_transition_requested("res://scenes/main_menu.tscn")`.
  - `tests/integration_scene_flow.gd` helpers `_find_button(root) -> Button` (returns the FIRST Button in tree order — Start Run must remain the first button added), `_advance(label)`, `_fail(reason)`, `_finish()` (existing).
- Produces: a routed "Upgrades" entry on the main menu and a headless proof that MainMenu → MetaUpgrade → (Back) → MainMenu → Start Run → Run still flows.

> The existing `integration_scene_flow.gd` `_find_button` returns the FIRST `Button` it finds in tree order. The current menu adds the background `ColorRect` then the "Start Run" `Button`. To keep step 1's `"Start Run"` assertion valid, "Start Run" MUST stay the first Button added; "Upgrades" is added AFTER it. The test finds a specific button by text via a new `_find_button_by_text` helper for the Upgrades step, not the positional `_find_button`.

- [ ] **Step 1: Write the failing scene-flow assertion first**

In `tests/integration_scene_flow.gd`, add a `_find_button_by_text` helper (a text-targeted variant of the existing `_find_button`). Insert it immediately AFTER the existing `_find_button` function:

```gdscript
func _find_button_by_text(node: Node, want: String) -> Button:
	if node == null:
		return null
	for child in node.get_children():
		if child is Button and (child as Button).text == want:
			return child as Button
		var nested := _find_button_by_text(child, want)
		if nested != null:
			return nested
	return null
```

Then replace the whole `match _step:` block in `_process()` with the version below. It inserts an **Upgrades round-trip** (new steps 1–4) before the original Start-Run flow (now steps 5–8); the original arms are unchanged except for their step numbers:

```gdscript
	match _step:
		0:
			# Wait for Bootstrap → MainMenu transition to settle.
			var current: Node = current_scene
			if current != null and current.scene_file_path == MAIN_MENU_PATH:
				_advance("Bootstrap → MainMenu reached")
		1:
			# Press the "Upgrades" button (added in M3a, under "Start Run").
			var up_button: Button = _find_button_by_text(current_scene, "Upgrades")
			if up_button == null:
				return false   # menu not built yet
			up_button.pressed.emit()
			_advance("MainMenu Upgrades pressed")
		2:
			# Wait for MainMenu → MetaUpgrade.
			var current: Node = current_scene
			if current != null and current.scene_file_path == META_UPGRADE_PATH:
				_advance("MainMenu → MetaUpgrade reached")
		3:
			# Press the meta screen's "Back" button to route home.
			var back_button: Button = _find_button_by_text(current_scene, "Back")
			if back_button == null:
				return false   # meta screen not built yet
			back_button.pressed.emit()
			_advance("MetaUpgrade Back pressed")
		4:
			# Wait for MetaUpgrade → MainMenu (round trip complete).
			var current: Node = current_scene
			if current != null and current.scene_file_path == MAIN_MENU_PATH:
				_advance("MetaUpgrade → MainMenu reached")
		5:
			# Press the "Start Run" button (still the first Button on the menu).
			var button: Button = _find_button(current_scene)
			if button == null:
				return false   # not yet built
			if button.text != "Start Run":
				_fail("expected 'Start Run' as first button on MainMenu, got '%s'" % button.text)
				_finish()
				return true
			button.pressed.emit()
			_advance("MainMenu Start Run pressed")
		6:
			# Wait for MainMenu → Run.
			var current: Node = current_scene
			if current != null and current.scene_file_path == RUN_PATH:
				_advance("MainMenu → Run reached")
		7:
			# Combat scene builds its HUD on _ready; confirm a HUD button shows up
			# and that the run actually started a floor.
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
		8:
			_finish()
			return true
	return false
```

Add the `META_UPGRADE_PATH` constant next to the existing path constants near the top of the file (after `RUN_PATH`):

```gdscript
const META_UPGRADE_PATH: String = "res://scenes/meta_upgrade.tscn"
```

And add the meta-route hops to the `expected_first` ordering check in `_finish()` (replace the existing `expected_first` array):

```gdscript
	var expected_first: Array[String] = [
		"game_booted",
		"transition:" + MAIN_MENU_PATH,
		"transition:" + META_UPGRADE_PATH,
		"transition:" + MAIN_MENU_PATH,
		"transition:" + RUN_PATH,
		"run_started",
		"floor_started:1",
	]
```

- [ ] **Step 2: Run it, verify it FAILS**

Run: `godot --headless --path . --script tests/integration_scene_flow.gd`
Expected: FAIL (non-zero exit). Step 1 times out after `TIMEOUT_FRAMES` because the menu has no "Upgrades" button yet (`_find_button_by_text(current_scene, "Upgrades")` stays `null`), printing `step 1 timed out ...` and `1 failure(s).`. (The menu currently only renders "Start Run".)

- [ ] **Step 3: Implement — add the Upgrades button + handler**

Edit `scripts/ui/main_menu_controller.gd`. Add the meta scene path constant and an "Upgrades" button positioned BELOW "Start Run" (Start Run stays the first Button added so the positional `_find_button` in the scene-flow test still returns it).

Replace the entire file with:

```gdscript
## Placeholder main menu. Builds a full-screen canvas with a "Start Run" button
## and (M3a) an "Upgrades" button below it, in code, so the scene file stays
## minimal. Pressing either emits `scene_transition_requested` — no direct
## `change_scene_to_file` calls from UI, per plan §4.3.
extends Control

const RUN_SCENE_PATH: String = "res://scenes/run.tscn"
const META_UPGRADE_SCENE_PATH: String = "res://scenes/meta_upgrade.tscn"


func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	_build_ui()


func _build_ui() -> void:
	# Full-screen dark background.
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.06, 0.09, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# "Start Run" — added FIRST so the scene-flow test's positional _find_button
	# (first Button in tree order) keeps returning it.
	var start_button := Button.new()
	start_button.text = "Start Run"
	start_button.custom_minimum_size = Vector2(320, 96)
	start_button.anchor_left = 0.5
	start_button.anchor_right = 0.5
	start_button.anchor_top = 0.5
	start_button.anchor_bottom = 0.5
	start_button.offset_left = -160
	start_button.offset_right = 160
	start_button.offset_top = -120
	start_button.offset_bottom = -24

	var start_style := StyleBoxFlat.new()
	start_style.bg_color = Color(0.35, 0.12, 0.15, 1.0)
	start_style.corner_radius_top_left = 6
	start_style.corner_radius_top_right = 6
	start_style.corner_radius_bottom_left = 6
	start_style.corner_radius_bottom_right = 6
	start_button.add_theme_stylebox_override("normal", start_style)

	start_button.pressed.connect(_on_start_run_pressed)
	add_child(start_button)

	# "Upgrades" — added SECOND, sitting just below "Start Run".
	var upgrades_button := Button.new()
	upgrades_button.text = "Upgrades"
	upgrades_button.custom_minimum_size = Vector2(320, 96)
	upgrades_button.anchor_left = 0.5
	upgrades_button.anchor_right = 0.5
	upgrades_button.anchor_top = 0.5
	upgrades_button.anchor_bottom = 0.5
	upgrades_button.offset_left = -160
	upgrades_button.offset_right = 160
	upgrades_button.offset_top = 24
	upgrades_button.offset_bottom = 120

	var upgrades_style := StyleBoxFlat.new()
	upgrades_style.bg_color = Color(0.16, 0.14, 0.30, 1.0)
	upgrades_style.corner_radius_top_left = 6
	upgrades_style.corner_radius_top_right = 6
	upgrades_style.corner_radius_bottom_left = 6
	upgrades_style.corner_radius_bottom_right = 6
	upgrades_button.add_theme_stylebox_override("normal", upgrades_style)

	upgrades_button.pressed.connect(_on_upgrades_pressed)
	add_child(upgrades_button)


func _on_start_run_pressed() -> void:
	EventBus.scene_transition_requested.emit(RUN_SCENE_PATH)


func _on_upgrades_pressed() -> void:
	EventBus.scene_transition_requested.emit(META_UPGRADE_SCENE_PATH)
```

- [ ] **Step 4: Run, verify PASS**

Run: `godot --headless --path . --script tests/integration_scene_flow.gd`
Expected: prints `STEP 0..7`, an event log including `transition:res://scenes/meta_upgrade.tscn`, the return `transition:res://scenes/main_menu.tscn`, `transition:res://scenes/run.tscn`, `run_started`, and `floor_started:1`, then `Integration smoke OK.` and exit 0.

Then confirm the unit suite is still green (no regression from touching the menu controller):
Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0`.

> `main_menu_controller.gd` is not a new `class_name` (it `extends Control` with no `class_name`), so no `--import` is required for this task. If the run errors with `meta_upgrade.tscn does not exist`, Task 10 has not landed — run Task 10 first.

- [ ] **Step 5: Commit**

```bash
git add scripts/ui/main_menu_controller.gd scripts/ui/main_menu_controller.gd.uid tests/integration_scene_flow.gd
git commit -m "feat(ui): add main-menu Upgrades button routing to the meta screen + scene-flow proof"
```

---

---

### Task 12: Headless balance sim — uniform meta-build sweep, CSV out

**Files:**
- Create: `scripts/tools/balance_sim.gd` (a `SceneTree` `--script` tool — NO `class_name`, so no `.gd.uid` unless `--import` generates one)
- Test: `tests/integration_balance_sim.gd` (SceneTree `--script` smoke — drives the sim's pure helpers + a tiny live sweep; the M3a "measurably stronger at the sim level" proof)

**Interfaces:**
- *Consumes (existing / earlier-task signatures, read from the real files):*
	- `RunController` (`res://scripts/gameplay/run_controller.gd`, loaded at RUNTIME): exported test seam `var injected_seed: int = -1` (set BEFORE `add_child`); `var run_state: RunState`; `func _physics_process(delta: float) -> void` (only ticks the Arena in `FIGHTING`/`BOSS`, calls `_end_run(true)` on hero death); overlay members `choice_card_overlay: ChoiceCardOverlay` and `floor_end_overlay: FloorEndOverlay`; on run end emits (Tasks 8–10) `EventBus.run_banked(banked:int, died:bool)` then `EventBus.essence_earned(essence:int)`.
	- `RunState` (`scripts/gameplay/run_state.gd`): `var floor: int`; M3a tallies (Task 7) `var floors_cleared: int`, `var waves_cleared: int`, `var bosses_killed: int`.
	- `ChoiceCardOverlay` (`scripts/ui/choice_card_overlay.gd`): `func is_showing() -> bool`; `func first_card_id() -> String`; `signal card_picked(card_id: String)`.
	- `FloorEndOverlay` (`scripts/ui/floor_end_overlay.gd`): `func is_showing_continue_retreat() -> bool` (the post-boss Continue/Retreat face; the sim NEVER retreats so it just keeps ticking — Continue is auto-pressed so the run keeps descending to its scaling wall).
	- `MetaUpgrades.TRACK_IDS: Array[String]` (`scripts/gameplay/meta/meta_upgrades.gd`, Task 2) — the keys for the uniform build.
	- Autoloads via `root.get_node(...)`: `Balance` (`var config: BalanceConfig`, `func set_config_for_tests(test_config: BalanceConfig) -> void`), `SaveSystem` (`var current: SaveData`, `func set_save_root_for_tests(path: String) -> void`, `func load_game() -> SaveData`, `func clear_save_root_for_tests() -> void`), `EventBus`.
	- `SaveData.meta_upgrade_levels: Dictionary` (Task 6) — the uniform build is written here BEFORE `add_child` so `RunController._ready` (Task 8) applies it via the production path.
	- `Enums.CurrencyType.ESSENCE`.
- *Produces (later tasks / the sim smoke test rely on these exact names):*
	- `BalanceSim.uniform_build(level: int) -> Dictionary` — `{ track_id: level }` for every `MetaUpgrades.TRACK_IDS` (a `static func` on the inner-less script; called as `BalanceSim.uniform_build(...)` where `BalanceSim` is the loaded `GDScript`).
	- `BalanceSim.parse_args(argv: PackedStringArray) -> Dictionary` — `{ "runs": int, "levels": Array[int], "floors_cap": int, "out": String }` with defaults `runs=20`, `levels=[0,2,5,8,10]`, `floors_cap=40`, `out=""`.
	- `BalanceSim.CSV_HEADER: String` = `"build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died"`.
	- `BalanceSim.row_csv(rec: Dictionary) -> String` — one CSV line from a result record.
	- `BalanceSim.summary_line(level: int, recs: Array) -> String` — `"# build_level=L mean_floors=F.FF mean_essence=E.EE (n=N)"`.

> The sim is the headless realization of the SAME drive loop `tests/integration_run_loop.gd` already proves (load `RunController` at runtime; `set("injected_seed", ...)` before `add_child`; tick `_controller._physics_process(TICK)`; auto-pick the first card via the overlay seam). Carries the M1 deferred-load lesson: the script references NO M2/M3 `class_name` global as a compile-time identifier — every such class is `load()`ed at runtime. Meta is injected via `SaveSystem.current.meta_upgrade_levels` (NOT by poking `run_state.stat_block`), so the sim exercises the exact production §6 path.

- [ ] **Step 1: Write the failing test**

Create `tests/integration_balance_sim.gd`:

```gdscript
## Balance-sim smoke — the M3a "measurably stronger, at the sim level" proof.
## Loads the sim script at RUNTIME (it references autoload globals as bare
## identifiers, unresolved when a --script SceneTree file first compiles), then:
##   1) checks its pure helpers (parse_args defaults/overrides, uniform_build,
##      CSV header/row/summary shapes), and
##   2) runs a TINY live sweep (runs=2 levels=0,10 floors_cap=12) by calling the
##      sim's own run_build(...) against the real RunController, asserting the CSV
##      is well-formed and mean floors_cleared at level 10 > level 0 (monotonic
##      depth — higher meta reaches strictly deeper on average).
##
## Run with:  godot --headless --path . --script tests/integration_balance_sim.gd
extends SceneTree

const BALANCE_SIM_PATH: String = "res://scripts/tools/balance_sim.gd"
const META_UPGRADES_PATH: String = "res://scripts/gameplay/meta/meta_upgrades.gd"

var _failures: Array[String] = []
var _did_work: bool = false


## Work on the first frame, NOT in _initialize(): autoloads (Balance/SaveSystem/
## EventBus) only attach under /root once the SceneTree is running, not during
## _initialize() (see tests/integration_save_roundtrip.gd). Return true to stop.
func _process(_delta: float) -> bool:
	if _did_work:
		return true
	_did_work = true

	var Sim: GDScript = load(BALANCE_SIM_PATH)
	var Meta: GDScript = load(META_UPGRADES_PATH)

	# --- pure helpers ---
	var def: Dictionary = Sim.parse_args(PackedStringArray([]))
	_assert(int(def["runs"]) == 20, "parse_args default runs=20 (got %s)" % str(def["runs"]))
	_assert(Array(def["levels"]) == [0, 2, 5, 8, 10], "parse_args default levels (got %s)" % str(def["levels"]))
	_assert(int(def["floors_cap"]) == 40, "parse_args default floors_cap=40 (got %s)" % str(def["floors_cap"]))
	_assert(String(def["out"]) == "", "parse_args default out='' (got %s)" % str(def["out"]))

	var ov: Dictionary = Sim.parse_args(PackedStringArray(["runs=3", "levels=0,10", "floors_cap=12", "out=res://x.csv"]))
	_assert(int(ov["runs"]) == 3, "parse_args override runs=3 (got %s)" % str(ov["runs"]))
	_assert(Array(ov["levels"]) == [0, 10], "parse_args override levels=[0,10] (got %s)" % str(ov["levels"]))
	_assert(int(ov["floors_cap"]) == 12, "parse_args override floors_cap=12 (got %s)" % str(ov["floors_cap"]))
	_assert(String(ov["out"]) == "res://x.csv", "parse_args override out (got %s)" % str(ov["out"]))

	var build: Dictionary = Sim.uniform_build(5)
	var ids: Array = Meta.TRACK_IDS
	_assert(build.size() == ids.size(), "uniform_build covers all tracks (got %d, want %d)" % [build.size(), ids.size()])
	for id: String in ids:
		_assert(int(build.get(id, -1)) == 5, "uniform_build sets %s=5 (got %s)" % [id, str(build.get(id, -1))])

	_assert(Sim.CSV_HEADER == "build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died",
		"CSV_HEADER exact columns (got '%s')" % Sim.CSV_HEADER)

	var rec: Dictionary = {
		"build_level": 3, "seed": 99, "floors_cleared": 2, "waves_cleared": 21,
		"bosses_killed": 2, "essence_earned": 88, "gold_banked": 140, "ticks": 512, "died": true,
	}
	_assert(Sim.row_csv(rec) == "3,99,2,21,2,88,140,512,true",
		"row_csv exact (got '%s')" % Sim.row_csv(rec))
	_assert(Sim.row_csv(rec).split(",").size() == Sim.CSV_HEADER.split(",").size(),
		"row_csv column count matches header")

	var summ: String = Sim.summary_line(3, [rec, rec])
	_assert(summ.begins_with("# build_level=3"), "summary_line begins '# build_level=3' (got '%s')" % summ)
	_assert(summ.contains("mean_floors=2.00"), "summary_line mean_floors=2.00 (got '%s')" % summ)
	_assert(summ.contains("mean_essence=88.00"), "summary_line mean_essence=88.00 (got '%s')" % summ)

	# --- tiny live sweep against the real RunController (the depth-monotonicity proof) ---
	var sweep: Dictionary = _live_sweep(Sim, [0, 10], 2, 12)
	var lvl0: Array = sweep[0]
	var lvl10: Array = sweep[10]
	_assert(lvl0.size() == 2 and lvl10.size() == 2, "2 runs recorded per level (got %d / %d)" % [lvl0.size(), lvl10.size()])
	for r: Dictionary in lvl0 + lvl10:
		_assert(Sim.row_csv(r).split(",").size() == 9, "each record yields a 9-col CSV row")
		_assert(int(r["essence_earned"]) > 0, "essence earned on death > 0 (got %d)" % int(r["essence_earned"]))
	var mean0: float = _mean_floors(lvl0)
	var mean10: float = _mean_floors(lvl10)
	_assert(mean10 > mean0, "mean floors at level 10 (%.2f) > level 0 (%.2f) — measurably stronger" % [mean10, mean0])

	_finish()
	return true


## Run the sim's own per-build driver against the real controller for a uniform
## sweep, returning { level: Array[record] }. Uses a deep, escalating-enemy config
## so a level-0 build hits its scaling wall sooner than a fully-upgraded level-10
## build — making the depth gap observable in just 2 runs.
func _live_sweep(Sim: GDScript, levels: Array, runs: int, floors_cap: int) -> Dictionary:
	var balance: Node = root.get_node("Balance")
	balance.set_config_for_tests(_sweep_config())
	var save: Node = root.get_node("SaveSystem")
	save.set_save_root_for_tests("user://test_balsim_%d/" % Time.get_ticks_usec())
	save.load_game()

	var out: Dictionary = {}
	for level: int in levels:
		var recs: Array = []
		for i: int in range(runs):
			var rec: Dictionary = Sim.run_build(root, level, 7000 + i, floors_cap)
			recs.append(rec)
		out[level] = recs
	save.clear_save_root_for_tests()
	return out


func _mean_floors(recs: Array) -> float:
	if recs.is_empty():
		return 0.0
	var total: int = 0
	for r: Dictionary in recs:
		total += int(r["floors_cleared"])
	return float(total) / float(recs.size())


## A config that produces a real scaling wall: a modest hero against enemies that
## escalate per floor, so depth is meta-sensitive. Small per-floor waves keep each
## run short enough for a 2-run-per-level smoke.
func _sweep_config() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.gold_cap = 1_000_000_000
	c.essence_cap = 1_000_000_000
	c.m1_hero_max_hp = 60
	c.m1_hero_damage = 40
	c.m1_hero_fire_interval = 0.25
	c.m1_projectile_speed = 320.0
	c.m1_enemy_speed_px_per_unit = 36.0
	c.m1_enemy_contact_interval = 0.5
	c.m1_base_enemy_count = 3
	c.m1_enemy_count_step = 1
	c.m1_spawn_interval = 0.25
	c.m1_validate()
	c.m2_waves_per_floor = 4
	c.m2_floor_count_add = 0
	c.m2_mods_per_floor_min = 0
	c.m2_mods_per_floor_max = 1
	c.m2_floor_hp_growth = 1.35
	c.m2_floor_damage_growth = 1.25
	c.m2_boss_base_hp = 200
	c.m2_boss_contact_damage = 25
	c.m2_boss_summon_count = 1
	c.m2_card_draw_count = 3
	c.m2_validate()
	c.m3_validate()
	return c


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("FAIL  %s" % msg)
	else:
		print("ok    %s" % msg)


func _finish() -> void:
	if _failures.is_empty():
		print("\nBalance-sim smoke OK.")
		quit(0)
	else:
		print("\n%d failure(s)." % _failures.size())
		quit(1)
```

- [ ] **Step 2: Run it, verify it FAILS**

Run: `godot --headless --path . --script tests/integration_balance_sim.gd`
Expected: FAIL — the script can't `load("res://scripts/tools/balance_sim.gd")` (the file does not exist yet), so the run errors out / exits non-zero before any `ok` line. (Once Task 7/8 are merged, `RunState` tallies and the `RunController` essence hooks exist; this task only adds the sim file the test loads.)

- [ ] **Step 3: Implement**

Create `scripts/tools/balance_sim.gd`:

```gdscript
## Headless balance sim (M3a, spec §9). A SceneTree --script tool that sweeps
## uniform meta-builds and drives the REAL RunController to its scaling wall
## (never retreat; auto-pick the first card) so the recorded depth is the build's
## ceiling. Emits per-run CSV + a per-build mean summary to stdout (and an out=
## file if given). The CSV columns and policy are frozen by spec §13.
##
## Run with:
##   godot --headless --path . --script scripts/tools/balance_sim.gd -- \
##       runs=20 levels=0,2,5,8,10 floors_cap=40 [out=res://balance.csv]
##
## NO class_name: this is a --script entry point, not a compile-time global. It
## references autoload globals (Balance/SaveSystem/EventBus) and M2/M3 class_names
## ONLY via runtime load() — carrying the M1 deferred-load lesson, exactly as
## tests/integration_run_loop.gd does — so the file compiles standalone at startup.
extends SceneTree

const TICK: float = 0.05
const RUN_CONTROLLER_PATH: String = "res://scripts/gameplay/run_controller.gd"
const META_UPGRADES_PATH: String = "res://scripts/gameplay/meta/meta_upgrades.gd"

const CSV_HEADER: String = "build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died"

# Per-run safety stop: ticks. A build that somehow never dies is recorded as
# died=false once it hits floors_cap OR this tick ceiling, and flagged by died.
const MAX_TICKS_PER_RUN: int = 200000

var _did_work: bool = false


## Do all work on the first frame, NOT in _initialize(): autoloads (Balance/
## SaveSystem/EventBus) only attach under /root once the SceneTree is running,
## not during _initialize() (see tests/integration_save_roundtrip.gd). Returning
## true stops the main loop.
func _process(_delta: float) -> bool:
	if _did_work:
		return true
	_did_work = true

	var argv: PackedStringArray = _user_args()
	var opts: Dictionary = parse_args(argv)
	var runs: int = int(opts["runs"])
	var levels: Array = Array(opts["levels"])
	var floors_cap: int = int(opts["floors_cap"])
	var out_path: String = String(opts["out"])

	# Wire a fresh, isolated save so the production meta-injection path is used and
	# no real player save is touched. (load_game() resets current to a fresh save.)
	var save: Node = root.get_node("SaveSystem")
	save.set_save_root_for_tests("user://balance_sim_%d/" % Time.get_ticks_usec())
	save.load_game()

	var lines: Array[String] = []
	lines.append(CSV_HEADER)
	print(CSV_HEADER)

	var summaries: Array[String] = []
	for level: int in levels:
		var recs: Array = []
		for i: int in range(runs):
			var rec: Dictionary = run_build(root, int(level), int(level) * 100000 + i, floors_cap)
			recs.append(rec)
			var row: String = row_csv(rec)
			lines.append(row)
			print(row)
		var summary: String = summary_line(int(level), recs)
		summaries.append(summary)
		lines.append(summary)
		print(summary)

	save.clear_save_root_for_tests()

	if out_path != "":
		_write_out(out_path, lines)
		print("# wrote %s (%d lines)" % [out_path, lines.size()])

	quit(0)
	return true


## Args after the literal `--`. OS.get_cmdline_user_args() returns exactly those
## (Godot strips its own flags and the `--`), so we don't hand-scan argv.
func _user_args() -> PackedStringArray:
	return PackedStringArray(OS.get_cmdline_user_args())


## Parse `key=value` tokens. Unknown keys are ignored; missing keys take the
## spec defaults. `levels` is a comma list of ints. Returns:
##   { "runs": int, "levels": Array[int], "floors_cap": int, "out": String }
static func parse_args(argv: PackedStringArray) -> Dictionary:
	var opts: Dictionary = {
		"runs": 20,
		"levels": [0, 2, 5, 8, 10],
		"floors_cap": 40,
		"out": "",
	}
	for token: String in argv:
		var eq: int = token.find("=")
		if eq < 0:
			continue
		var key: String = token.substr(0, eq)
		var val: String = token.substr(eq + 1)
		match key:
			"runs":
				opts["runs"] = maxi(1, int(val))
			"floors_cap":
				opts["floors_cap"] = maxi(1, int(val))
			"out":
				opts["out"] = val
			"levels":
				var parsed: Array[int] = []
				for part: String in val.split(",", false):
					parsed.append(int(part.strip_edges()))
				if not parsed.is_empty():
					opts["levels"] = parsed
	return opts


## A uniform meta build: every MetaUpgrades.TRACK_IDS key at `level`. Loaded at
## runtime to keep this file compilable standalone.
static func uniform_build(level: int) -> Dictionary:
	var Meta: GDScript = load(META_UPGRADES_PATH)
	var build: Dictionary = {}
	for id: String in Meta.TRACK_IDS:
		build[id] = level
	return build


## Drive ONE run of the real RunController under a uniform `level` build and a
## deterministic `seed`, never retreating and auto-picking the first card, until
## the hero dies or `floors_cap`/MAX_TICKS_PER_RUN is reached. Returns a record:
##   { build_level, seed, floors_cleared, waves_cleared, bosses_killed,
##     essence_earned, gold_banked, ticks, died }
## Injects the build via SaveSystem.current.meta_upgrade_levels BEFORE add_child
## so RunController._ready applies it through the production §6 path. The caller
## owns the save root (set_save_root_for_tests/load_game) so `current` is fresh.
static func run_build(tree_root: Node, level: int, seed_value: int, floors_cap: int) -> Dictionary:
	var save: Node = tree_root.get_node("SaveSystem")
	# Fresh meta state for THIS run; the build is the whole permanent layer.
	save.current.meta_upgrade_levels = uniform_build(level)

	# Capture run-end grants. The controller emits run_banked then essence_earned
	# exactly once at _end_run; connect on EventBus and disconnect after.
	var bus: Node = tree_root.get_node("EventBus")
	var captured: Dictionary = {"essence": 0, "gold": 0, "got_essence": false, "got_banked": false}
	var on_essence: Callable = func(amount: int) -> void:
		captured["essence"] = amount
		captured["got_essence"] = true
	var on_banked: Callable = func(amount: int, _died: bool) -> void:
		captured["gold"] = amount
		captured["got_banked"] = true
	bus.essence_earned.connect(on_essence)
	bus.run_banked.connect(on_banked)

	var controller_script: GDScript = load(RUN_CONTROLLER_PATH)
	var controller: Node = controller_script.new()
	controller.set("injected_seed", seed_value)
	tree_root.add_child(controller)

	var ticks: int = 0
	var died: bool = false
	while true:
		controller._physics_process(TICK)
		ticks += 1
		_auto_pick_first_card(controller)
		_auto_continue(controller)
		# Run ended (death or — never here, since we never retreat — retreat):
		# run_banked fired exactly once. essence_earned fires right after it.
		if captured["got_banked"]:
			died = true
			break
		# Safety stops: a build that somehow clears past the cap, or a runaway.
		var rs: Object = controller.get("run_state")
		var floor_now: int = int(rs.floor) if rs != null else 0
		if floor_now > floors_cap or ticks >= MAX_TICKS_PER_RUN:
			died = false
			break

	var rs2: Object = controller.get("run_state")
	var floors_cleared: int = int(rs2.floors_cleared) if rs2 != null else 0
	var waves_cleared: int = int(rs2.waves_cleared) if rs2 != null else 0
	var bosses_killed: int = int(rs2.bosses_killed) if rs2 != null else 0

	bus.essence_earned.disconnect(on_essence)
	bus.run_banked.disconnect(on_banked)
	controller.queue_free()

	return {
		"build_level": level,
		"seed": seed_value,
		"floors_cleared": floors_cleared,
		"waves_cleared": waves_cleared,
		"bosses_killed": bosses_killed,
		"essence_earned": int(captured["essence"]),
		"gold_banked": int(captured["gold"]),
		"ticks": ticks,
		"died": died,
	}


## When a card overlay is up, pick its first eligible card (fixed policy). Reads
## the same is_showing()/first_card_id()/card_picked seam integration_run_loop uses.
static func _auto_pick_first_card(controller: Node) -> void:
	var overlay: Object = controller.get("choice_card_overlay")
	if overlay == null:
		return
	if overlay.has_method("is_showing") and overlay.is_showing() and overlay.has_method("first_card_id"):
		var id: String = overlay.first_card_id()
		if id != "":
			overlay.card_picked.emit(id)


## At a floor-end Continue/Retreat choice, ALWAYS Continue (never retreat) so the
## run descends to its scaling wall and ends in death.
static func _auto_continue(controller: Node) -> void:
	var overlay: Object = controller.get("floor_end_overlay")
	if overlay == null:
		return
	if overlay.has_method("is_showing_continue_retreat") and overlay.is_showing_continue_retreat():
		overlay.continue_pressed.emit()


## One CSV data line for a result record, columns in CSV_HEADER order. `died` is
## lowercased "true"/"false" (stable across locales).
static func row_csv(rec: Dictionary) -> String:
	return "%d,%d,%d,%d,%d,%d,%d,%d,%s" % [
		int(rec["build_level"]),
		int(rec["seed"]),
		int(rec["floors_cleared"]),
		int(rec["waves_cleared"]),
		int(rec["bosses_killed"]),
		int(rec["essence_earned"]),
		int(rec["gold_banked"]),
		int(rec["ticks"]),
		"true" if bool(rec["died"]) else "false",
	]


## A trailing `# build_level=L mean_floors=F.FF mean_essence=E.EE (n=N)` line.
static func summary_line(level: int, recs: Array) -> String:
	var n: int = recs.size()
	var floors_total: int = 0
	var essence_total: int = 0
	for r: Dictionary in recs:
		floors_total += int(r["floors_cleared"])
		essence_total += int(r["essence_earned"])
	var mean_floors: float = float(floors_total) / float(n) if n > 0 else 0.0
	var mean_essence: float = float(essence_total) / float(n) if n > 0 else 0.0
	return "# build_level=%d mean_floors=%.2f mean_essence=%.2f (n=%d)" % [level, mean_floors, mean_essence, n]


func _write_out(out_path: String, lines: Array[String]) -> void:
	var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		push_error("balance_sim: could not open %s for write (err %d)" % [out_path, FileAccess.get_open_error()])
		return
	for line: String in lines:
		f.store_line(line)
	f.close()
```

- [ ] **Step 4: Run, verify PASS**

First import once so the new script + any referenced M3 `class_name` resolve (a `--script` tool with no `class_name` needs no class-cache entry of its own, but the M3 classes it `load()`s — `MetaUpgrades` from Task 2 — must already be in the cache):

Run: `godot --headless --path . --import`
Expected: import completes, exits 0 (no "Parse Error" / "Cannot resolve" lines).

Then run the smoke test:

Run: `godot --headless --path . --script tests/integration_balance_sim.gd`
Expected: PASS — every line is `ok ...`, ending with `Balance-sim smoke OK.`, exit 0. Key lines:
```
ok    parse_args default runs=20 (got 20)
ok    uniform_build covers all tracks (got 5, want 5)
ok    CSV_HEADER exact columns (got 'build_level,seed,floors_cleared,...,died')
ok    row_csv exact (got '3,99,2,21,2,88,140,512,true')
ok    2 runs recorded per level (got 2 / 2)
ok    essence earned on death > 0 (got ...)
ok    mean floors at level 10 (...) > level 0 (...) — measurably stronger

Balance-sim smoke OK.
```

Then exercise the tool itself end-to-end (the contract's verification command — a 2-run, 2-level sweep with a small cap):

Run: `godot --headless --path . --script scripts/tools/balance_sim.gd -- runs=2 levels=0,5 floors_cap=20`
Expected: well-formed CSV on stdout — the exact header, 2 data rows per level (4 total), and a `# build_level=...` summary after each level's rows. The summary for level 5 shows `mean_floors` >= the level-0 summary's (deeper or equal on a strictly stronger build). Shape:
```
build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died
0,0,<f>,<w>,<b>,<e>,<g>,<t>,true
0,1,<f>,<w>,<b>,<e>,<g>,<t>,true
# build_level=0 mean_floors=<F.FF> mean_essence=<E.EE> (n=2)
5,500000,<f>,<w>,<b>,<e>,<g>,<t>,true
5,500001,<f>,<w>,<b>,<e>,<g>,<t>,true
# build_level=5 mean_floors=<F.FF> mean_essence=<E.EE> (n=2)
```
(Each data row has exactly 9 comma-separated fields; `died` is `true` because the no-retreat policy runs every build to death within the cap. Process exits 0.)

- [ ] **Step 5: Commit**

If `--import` generated a `.gd.uid` sidecar for the tool, include it; otherwise omit it (a `--script` file with no `class_name` typically gets none).

```bash
git add scripts/tools/balance_sim.gd tests/integration_balance_sim.gd
git add scripts/tools/balance_sim.gd.uid 2>/dev/null || true
git commit -m "feat(tools): headless balance sim — uniform meta-build sweep to CSV + monotonic-depth smoke"
```

---

### Task 13: integration_meta_loop.gd — the M3a exit-criteria proxy

**Files:**
- Create: `tests/integration_meta_loop.gd`

**Interfaces:**
- Consumes (existing / earlier-task surfaces, exact signatures):
	- `RunController` (`res://scripts/gameplay/run_controller.gd`): `injected_seed: int` set before `add_child`; `_physics_process(delta: float)`; exposes `run_state: RunState`, `choice_card_overlay: ChoiceCardOverlay`, `floor_end_overlay: FloorEndOverlay`. In `_ready` (Phase E) it reads `SaveSystem.current.meta_upgrade_levels`, calls `MetaUpgrades.apply_to_stat_block(meta_levels, run_state.stat_block, _cfg)`, caches `_essence_find_mult`, and on `_end_run` grants Essence via `EssenceReward` + `CurrencyWallet.add(Enums.CurrencyType.ESSENCE, essence)` + `SaveSystem.current.essence_lifetime += essence` + `EventBus.essence_earned.emit(essence)`.
	- `HeroStatBlock.effective(cfg: BalanceConfig) -> Dictionary` (keys incl. `"max_hp":int`, `"damage":int`, `"nova_damage":int`).
	- `MetaUpgrades` (`res://scripts/gameplay/meta/meta_upgrades.gd`): `const TRACK_IDS: Array[String]`; `level_of(levels: Dictionary, id: String) -> int`; `cost(id: String, current_level: int, cfg) -> int`; `can_buy(levels, id, essence_balance, cfg) -> bool`; `buy(levels, id, cfg) -> Dictionary`.
	- `EssenceReward.essence_for_run(floors_cleared:int, waves_cleared:int, bosses_killed:int, find_mult:float, cfg) -> int` (`res://scripts/gameplay/meta/essence_reward.gd`).
	- `EventBus.essence_earned(amount:int)`; `EventBus.meta_upgrade_purchased(track_id:String, new_level:int)`; `EventBus.run_banked(amount:int, died:bool)`.
	- `CurrencyWallet.get_balance(type:int) -> int`; `CurrencyWallet.try_spend(type:int, amount:int) -> bool`; `Enums.CurrencyType.ESSENCE`.
	- `SaveSystem`: `current: SaveData`, `load_game() -> SaveData`, `save()`, `set_save_root_for_tests(path:String)`, `clear_save_root_for_tests()`. `SaveData.meta_upgrade_levels: Dictionary`, `SaveData.essence_lifetime: int`.
	- `ChoiceCardOverlay.is_showing() -> bool`, `first_card_id() -> String`, signal `card_picked(card_id:String)`. `FloorEndOverlay.is_showing_continue_retreat() -> bool`, signal `retreat_pressed`.
- Produces: nothing consumed by later tasks (terminal proof). Prints `Meta-loop integration OK.` and `quit(0)` on success; `quit(1)` on any failure.

> The device-free proxy for the M3a milestone exit bar ("dying upgrades you; the next run is measurably stronger"). One `SceneTree` `--script` file, three phases sharing ONE persistent test save root so the cross-reload assert is real. Phase A: with a known meta build set on `SaveSystem.current.meta_upgrade_levels` BEFORE the controller enters the tree, drive a full run to **DEATH**; assert (1) the run's hero `effective()` reflects the permanent layer (stronger than a zero-build baseline), (2) Essence is granted on death `> 0` and equals the frozen `EssenceReward` formula over the run's tallies × the build's find-mult, and (3) the wallet ESSENCE balance rose by exactly that grant. Phase B: `MetaUpgrades.buy` + `CurrencyWallet.try_spend` on `vitality` lowers the Essence balance by the cost, raises the saved level, and (after `SaveSystem.save()` + a fresh `load_game()`) **persists across reload**. Phase C: a fresh run on the reloaded (stronger) build has a strictly higher `max_hp` in `effective()` than Phase A's run. M1 deferred-load lesson applies: `RunController` is `load()`ed at RUNTIME inside the running tree (it references autoload globals as bare identifiers).

- [ ] **Step 1: Write the failing test**

Create `tests/integration_meta_loop.gd`:

```gdscript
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
			# Compute the zero-build baseline max_hp first (proves the permanent
			# layer actually moved effective() in the run), then start the run with
			# META_BUILD seeded on SaveSystem.current BEFORE the controller's _ready.
			_baseline_max_hp = _baseline_effective_max_hp()
			_start_controller_with_build(META_BUILD, SEED_VALUE)
			_essence_before_run = _essence()
			_lifetime_before_run = int(root.get_node("SaveSystem").current.essence_lifetime)
			# Capture the run's hero effective() max_hp once _ready has applied the
			# permanent layer (run_state exists immediately after add_child).
			_runA_max_hp = _run_effective_max_hp()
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
```

- [ ] **Step 2: Run it, verify it FAILS**

Run: `godot --headless --path . --script tests/integration_meta_loop.gd`

Expected: exit 1 (non-zero). Until Phases A–E land, this fails at the FIRST contract that is missing — typically a parse/connect error on `EventBus.essence_earned` / `EventBus.meta_upgrade_purchased` not existing yet, or `load("res://scripts/gameplay/meta/meta_upgrades.gd")` returning `null` (no such file), or `SaveSystem.current.meta_upgrade_levels` being absent. If those are already present but `RunController._ready` does not yet seed the stat block / grant Essence, it fails on the first verifier (`meta build raised run effective() max_hp above baseline` or `Essence granted on DEATH is > 0`). Any of these is the expected RED.

- [ ] **Step 3: Implement** — no implementation in this task. Task 13 is the integration proof; the surfaces it consumes are all produced by Phases A–E (`BalanceConfig.m3_*` + `m3_validate`, `EventBus` signals, `EssenceReward`, `MetaUpgrades`, `SaveData.meta_upgrade_levels`, `RunState` tallies, the `RunController` hooks, `FloorEndOverlay.show_summary` 3-arg). This task ONLY adds the test file. Once Phases A–E are merged, the test goes green with no further code.

- [ ] **Step 4: Run, verify PASS**

Run: `godot --headless --path . --script tests/integration_meta_loop.gd`

Expected output ends with:
```
Meta-loop integration OK.
```
and the process exits 0. (No `--import` needed — this file defines no `class_name`; it loads `RunController`/`MetaUpgrades`/`EssenceReward` at runtime.)

- [ ] **Step 5: Commit**

```bash
git add tests/integration_meta_loop.gd
git commit -m "test(m3a): integration_meta_loop — exit-criteria proxy (death grants essence, buy persists, next run stronger)"
```
(No `.gd.uid` sidecar: `--script` SceneTree files are not `class_name` resources and Godot does not generate a `.uid` for them — confirm with `git status` that no `tests/integration_meta_loop.gd.uid` appeared; if it did, `git add` it too.)


### Task 14: integration_balance_sim.gd — sim smoke (well-formed CSV + monotonic depth)

**Files:**
- Create: `tests/integration_balance_sim.gd`

**Interfaces:**
- Consumes: the headless sim binary `scripts/tools/balance_sim.gd` (produced in Phase D), invoked exactly as its contract specifies — `godot --headless --path . --script scripts/tools/balance_sim.gd -- runs=<n> levels=<csv> [out=<res://...>]`. The sim prints to stdout a CSV with the FROZEN header `build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died` followed by one row per run, plus a trailing per-build mean summary line. Also consumes `OS.execute(path, args, output, read_stderr) -> int` and `OS.get_executable_path() -> String` to re-invoke godot in-process.
- Produces: nothing (terminal proof). Prints `Balance-sim smoke OK.` + `quit(0)` on success; `quit(1)` otherwise.

> The "measurably stronger at the sim level" proof. Rather than re-implement the sim's drive loop, this smoke test RUNS the real sim binary (a child `godot --headless --script` process) on a tiny sweep (`runs=2 levels=0,10`), parses its stdout CSV, asserts (a) the FROZEN header is present and every data row has exactly 9 typed fields, (b) both build levels (0 and 10) appear with the right row count, and (c) `mean(floors_cleared | level 10) > mean(floors_cleared | level 0)` — monotonic depth. This is a black-box test of the exact CSV contract downstream tuning will parse, so it can't drift from the sim. The child process inherits this project (`--path .`) so all autoloads/config are real.

- [ ] **Step 1: Write the failing test**

Create `tests/integration_balance_sim.gd`:

```gdscript
## Balance-sim smoke — runs the REAL headless sim binary on a tiny sweep and
## asserts its CSV contract + monotonic depth.
##   - The frozen CSV header is the first non-blank line.
##   - Every data row has exactly 9 fields, all the right types, build_level in
##     {0,10}, and there are `runs` rows per build (2+2 = 4 data rows).
##   - mean(floors_cleared | level 10) > mean(floors_cleared | level 0)
##     ("higher meta levels reach strictly deeper floors on average").
## Exits non-zero on any failure.
##
## Run with:  godot --headless --path . --script tests/integration_balance_sim.gd
extends SceneTree

const SIM_SCRIPT: String = "res://scripts/tools/balance_sim.gd"
const RUNS: int = 2
const HEADER: String = "build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died"

var _failures: Array[String] = []


func _process(_delta: float) -> bool:
	# Re-invoke godot as a child process running the sim against THIS project. We
	# use OS.execute (blocking) so the whole smoke completes in this single frame.
	var godot_bin: String = OS.get_executable_path()
	var args: PackedStringArray = [
		"--headless", "--path", ".", "--script", SIM_SCRIPT,
		"--", "runs=%d" % RUNS, "levels=0,10",
	]
	var out: Array = []
	var code: int = OS.execute(godot_bin, args, out, true)
	var stdout: String = ""
	if not out.is_empty():
		stdout = String(out[0])

	_assert(code == 0, "sim process exited 0 (code=%d)" % code)
	_assert(stdout.find(HEADER) != -1, "stdout contains the frozen CSV header")

	# Parse the CSV: collect every well-formed 9-field data row (skip the header,
	# the per-build mean summary lines, and any blank/log lines).
	var rows: Array = []                          # Array of parsed field dicts
	for raw_line: String in stdout.split("\n", false):
		var line: String = raw_line.strip_edges()
		if line == "" or line == HEADER:
			continue
		var parts: PackedStringArray = line.split(",", false)
		if parts.size() != 9:
			continue                              # summary/log line — not a data row
		# A data row's first field is an int (build_level); summary lines won't be.
		if not parts[0].is_valid_int():
			continue
		var row: Dictionary = _parse_row(parts)
		if not row.is_empty():
			rows.append(row)

	_assert(rows.size() == RUNS * 2, "got runs*levels data rows (=%d, expected %d)" % [rows.size(), RUNS * 2])

	# Field-type / domain checks on every row.
	var lvl0_floors: Array[int] = []
	var lvl10_floors: Array[int] = []
	for row: Dictionary in rows:
		var lvl: int = int(row["build_level"])
		_assert(lvl == 0 or lvl == 10, "build_level in {0,10} (got %d)" % lvl)
		_assert(int(row["floors_cleared"]) >= 0, "floors_cleared >= 0 (got %d)" % int(row["floors_cleared"]))
		_assert(int(row["waves_cleared"]) >= 0, "waves_cleared >= 0 (got %d)" % int(row["waves_cleared"]))
		_assert(int(row["bosses_killed"]) >= 0, "bosses_killed >= 0 (got %d)" % int(row["bosses_killed"]))
		_assert(int(row["essence_earned"]) >= 0, "essence_earned >= 0 (got %d)" % int(row["essence_earned"]))
		_assert(int(row["gold_banked"]) >= 0, "gold_banked >= 0 (got %d)" % int(row["gold_banked"]))
		_assert(int(row["ticks"]) > 0, "ticks > 0 (got %d)" % int(row["ticks"]))
		_assert(row["died"] == "true" or row["died"] == "false", "died is a bool literal (got '%s')" % str(row["died"]))
		if lvl == 0:
			lvl0_floors.append(int(row["floors_cleared"]))
		elif lvl == 10:
			lvl10_floors.append(int(row["floors_cleared"]))

	_assert(lvl0_floors.size() == RUNS, "level 0 has runs rows (=%d)" % lvl0_floors.size())
	_assert(lvl10_floors.size() == RUNS, "level 10 has runs rows (=%d)" % lvl10_floors.size())

	var mean0: float = _mean(lvl0_floors)
	var mean10: float = _mean(lvl10_floors)
	_assert(mean10 > mean0,
		"mean floors_cleared(level 10) > level 0 — measurably deeper (%.2f > %.2f)" % [mean10, mean0])

	_finish()
	return true


## Map a 9-field row onto the frozen column names.
func _parse_row(parts: PackedStringArray) -> Dictionary:
	if not (parts[0].is_valid_int() and parts[1].is_valid_int() and parts[2].is_valid_int()
			and parts[3].is_valid_int() and parts[4].is_valid_int() and parts[5].is_valid_int()
			and parts[6].is_valid_int() and parts[7].is_valid_int()):
		return {}
	return {
		"build_level": parts[0],
		"seed": parts[1],
		"floors_cleared": parts[2],
		"waves_cleared": parts[3],
		"bosses_killed": parts[4],
		"essence_earned": parts[5],
		"gold_banked": parts[6],
		"ticks": parts[7],
		"died": parts[8].strip_edges(),
	}


func _mean(values: Array[int]) -> float:
	if values.is_empty():
		return 0.0
	var total: int = 0
	for v: int in values:
		total += v
	return float(total) / float(values.size())


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("FAIL  %s" % msg)
	else:
		print("ok    %s" % msg)


func _finish() -> void:
	if _failures.is_empty():
		print("\nBalance-sim smoke OK.")
		quit(0)
	else:
		print("\n%d failure(s)." % _failures.size())
		quit(1)
```

- [ ] **Step 2: Run it, verify it FAILS**

Run: `godot --headless --path . --script tests/integration_balance_sim.gd`

Expected: exit 1. Until the sim binary (`scripts/tools/balance_sim.gd`, Phase D) exists and emits the frozen CSV, the child `OS.execute` either exits non-zero (no such script -> the `code == 0` assert fails) or prints nothing matching `HEADER` (the header assert fails) and yields 0 data rows (the `runs*levels` assert fails). That is the expected RED.

- [ ] **Step 3: Implement** — no implementation in this task. The sim binary is produced in Phase D against the frozen CSV contract; Task 14 only adds the smoke test that black-box-validates that contract. Once Phase D's `balance_sim.gd` is merged, this test goes green with no further code.

- [ ] **Step 4: Run, verify PASS**

Run: `godot --headless --path . --script tests/integration_balance_sim.gd`

Expected output ends with:
```
Balance-sim smoke OK.
```
and the process exits 0. (No `--import` needed — defines no `class_name`; the sim runs as a child process. Note the child process prints the sim's own CSV to this process's captured stdout via `OS.execute`'s output array, so the parent's printed log shows only the `ok ...` lines.)

- [ ] **Step 5: Commit**

```bash
git add tests/integration_balance_sim.gd
git commit -m "test(m3a): integration_balance_sim — sim CSV smoke + monotonic depth (lvl10 floors > lvl0)"
```
(No `.gd.uid` sidecar for a `--script` file; confirm via `git status` that no `tests/integration_balance_sim.gd.uid` appeared.)


### Task 15: Final verification, session notes, docs commit

**Files:**
- Modify: `docs/session-notes.md`

> The M3a done-bar. Run the full headless checklist (unit suite + every integration script + verify_tres + save round-trip + the balance sim), confirm all green / exit 0, then append a dated `COMPLETE` section to `docs/session-notes.md` recording the final `Total tests:` count, and commit the docs.

- [ ] **Step 1: Run the full verification checklist**

Run each, confirming the stated result:

```bash
# 1. Unit suite green (M0 + M1 + M2 + M3a). Record the final "Total tests:" line.
godot --headless --path . tests/test_runner.tscn                          # expect "Failures: 0", exit 0

# 2. Meta-loop integration (the M3a exit-criteria proxy).
godot --headless --path . --script tests/integration_meta_loop.gd         # expect "Meta-loop integration OK.", exit 0

# 3. Balance-sim smoke (CSV contract + monotonic depth).
godot --headless --path . --script tests/integration_balance_sim.gd       # expect "Balance-sim smoke OK.", exit 0

# 4. M2 run-loop + combat + scene-flow integrations unregressed.
godot --headless --path . --script tests/integration_run_loop.gd          # expect "Run-loop integration OK.", exit 0
godot --headless --path . --script tests/integration_combat.gd            # expect "Combat (run-pool) integration OK.", exit 0
godot --headless --path . --script tests/integration_scene_flow.gd        # expect "Integration smoke OK.", exit 0

# 5. .tres still deserialise cleanly.
godot --headless --path . --script tests/verify_tres.gd                   # expect all .tres OK, exit 0

# 6. Save round-trip unregressed across the v2 schema bump.
godot --headless --path . --script tests/integration_save_roundtrip.gd -- write   # exit 0
godot --headless --path . --script tests/integration_save_roundtrip.gd -- read    # exit 0

# 7. The balance sim itself runs end-to-end and emits CSV (default sweep).
godot --headless --path . --script scripts/tools/balance_sim.gd -- runs=3 levels=0,5,10 floors_cap=40   # exit 0, prints CSV + per-build means
```

Expected: every command exits 0. The unit suite prints `Failures: 0`; note the `Total tests:` number it reports (the M3a suites — `test_essence_reward`, `test_meta_upgrades`, `test_balance_config_m3`, `test_save_data_meta`, `test_save_migrator_v2`, `test_run_state_tallies`, plus any updated suites — push it above the M2 count of 196). The sim in step 7 prints the frozen-header CSV and a per-build `mean floors=... essence=...` summary line for each of levels 0/5/10, with the level-10 mean floors highest.

- [ ] **Step 2: Confirm git is clean (no cache/build leakage)**

Run: `git status`
Expected: clean working tree — no `.godot/`, `builds/`, or `.claude/` tracked; every new M3a `.gd` script (`essence_reward.gd`, `meta_upgrades.gd`, `meta_upgrade_screen.gd`, `balance_sim.gd`, and any others) has its committed `.gd.uid` sidecar; the two new `--script` integration files have NO stray `.uid`.

- [ ] **Step 3: Append the M3a session-notes section**

Append to `docs/session-notes.md` (after the final M2 section) a new dated section. Use exactly this content (backfill the recorded `Total tests:` number in the Verification block before committing):

```markdown

---

## 2026-06-20 — M3a meta loop: COMPLETE

Branch **`feat/m3a-meta-loop`**. Builds on merged M2 (`1aa7c62`). The self-contained M2 run loop is now a **meta-progression loop**: every run (win or lose) earns **Essence** scaled to depth; Essence buys **permanent stat upgrades** that make every future run start stronger.

### What M3a is

Each run grants **Essence** at run end (retreat AND death) via the pure `EssenceReward.essence_for_run` formula over the run's `floors_cleared`/`waves_cleared`/`bosses_killed` tallies × an Attunement **find-mult** — so *dying still upgrades you*. Essence banks into the persistent `CurrencyWallet` (`Enums.CurrencyType.ESSENCE`) and accumulates in `SaveData.essence_lifetime`. A new **Meta Upgrade screen** (off the main menu) spends Essence on **5 linear permanent tracks** — `vitality`/`power`/`haste`/`overcharge` (the four M2 combat fields) + `attunement` (Essence-find, meta-only) — each up to level 10 on a geometric cost curve. The permanent layer **seeds the run's `HeroStatBlock`** at run start (Approach 1), so M2's existing `effective(cfg)` folds it with no change to `Hero`/`CombatArena`/`CombatHud`. The run-end summary shows `Essence +N`. A headless **balance sim** sweeps uniform meta-builds and emits CSV to tune the curves.

### Architecture (delta on M2)

- **Pure helpers** (headlessly unit-tested): `EssenceReward` (run→essence) and `MetaUpgrades` (track catalog, geometric cost curve, the two folds: combat stats onto `HeroStatBlock` + the Essence-find mult; `buy()` returns a NEW levels dict, never touches the save).
- **`RunController` hooks**: `_ready` reads `SaveSystem.current.meta_upgrade_levels`, applies them to `run_state.stat_block` via `MetaUpgrades.apply_to_stat_block`, and caches `_essence_find_mult`; `_on_wave_cleared` tallies waves/floors/bosses on `RunState`; `_end_run` grants Essence (`EssenceReward` → `CurrencyWallet.add(ESSENCE, …)` → `essence_lifetime += …` → `EventBus.essence_earned.emit`) after the gold bank.
- **`RunState`** gains `floors_cleared`/`waves_cleared`/`bosses_killed` (default 0).
- **Persistence**: `SaveData` schema **v1 → v2** adds `meta_upgrade_levels: Dictionary`; `to_dict`/`from_dict` carry it; `hydrate()` backfills every `MetaUpgrades.TRACK_IDS` key to 0; `SaveMigrator._migrate_v1_to_v2` is additive (the migrate loop chains v0→v1→v2).
- **UI**: `MetaUpgradeScreen` (`scenes/meta_upgrade.tscn` + `scripts/ui/meta_upgrade_screen.gd`, programmatic M1 LAYOUT style) — Essence balance, one row/track (name, `Lv X/10`, effect, buy = next cost or `MAX`), Back. Buy: `can_buy` → `CurrencyWallet.try_spend(ESSENCE, cost)` → `SaveSystem.current.meta_upgrade_levels = MetaUpgrades.buy(…)` → persist → `EventBus.meta_upgrade_purchased.emit` → refresh. `main_menu_controller` gains an **"Upgrades"** button.
- **`FloorEndOverlay.show_summary`** extends to `(banked_gold:int, essence_earned:int, floor_reached:int)` with an `Essence +N` line (the only changed M2 surface).
- **+2 EventBus signals**: `essence_earned(amount:int)`, `meta_upgrade_purchased(track_id:String, new_level:int)`.
- **`BalanceConfig` `m3_*` knobs** + `m3_validate()` (mirrors `m1_validate`/`m2_validate`).
- **Headless sim**: `scripts/tools/balance_sim.gd` — drives the real `RunController` per uniform build, never retreats, auto-picks the first card, records the frozen CSV `build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died` + per-build means.

### Verification (all headless, green)

- Unit suite: **`Failures: 0`**, **Total tests: `<BACKFILL>`** — `godot --headless --path . tests/test_runner.tscn` (new M3a suites: `test_essence_reward`, `test_meta_upgrades`, `test_balance_config_m3`, `test_save_data_meta`, `test_save_migrator_v2`, `test_run_state_tallies`).
- `tests/integration_meta_loop.gd` → exit 0 ("Meta-loop integration OK.") — the exit-criteria proxy: meta build reflected in run `effective()` (max_hp above the zero baseline); a death run grants Essence > 0 == the `EssenceReward` formula and credits the wallet + lifetime; `MetaUpgrades.buy` + `try_spend` lowers Essence, raises the level, persists across a `save()`/`load_game()` reload; the next run's `effective()` max_hp is strictly higher.
- `tests/integration_balance_sim.gd` → exit 0 ("Balance-sim smoke OK.") — runs the real sim binary (`runs=2 levels=0,10`); frozen CSV header present, every row 9 well-typed fields, `mean floors_cleared(level 10) > level 0`.
- `tests/integration_run_loop.gd` / `integration_combat.gd` / `integration_scene_flow.gd` → exit 0 — M2 unregressed.
- `tests/verify_tres.gd` → all `.tres` OK. Save round-trip (`write`/`read`) exit 0 across the v2 schema bump.

### Gotchas carried / found

- **`--script` deferred load** (M1/M2 lesson, still load-bearing): `integration_meta_loop.gd` loads `RunController` / `MetaUpgrades` / `EssenceReward` at RUNTIME (`load(path)`), never as compile-time globals — autoloads aren't registered when a `--script` SceneTree file first compiles. `balance_sim.gd` carries the same lesson.
- **`--check-only` still HANGS** (exit 124) on this 4.6.x build — never use it. Use `godot --headless --path . --import` once for each new `class_name` (`EssenceReward`, `MetaUpgrades`) before running the suite.
- **New `class_name` scripts won't resolve until `--import` runs once**; the repo **tracks** `.gd.uid` sidecars — `git add` them; never commit `.godot/`, `builds/`, `.claude/`. The two `--script` integration files have NO `.uid`.
- **Approach 1 keeps the blast radius tiny**: seeding `run_state.stat_block` and letting M2's `effective(cfg)` fold the permanent layer meant `Hero`/`CombatArena`/`CombatHud`/`effective()` were untouched — the meta build is reflected everywhere automatically (incl. the HUD nova-cooldown sync at floor start).
- **Schema v2 is additive only**: `_migrate_v1_to_v2` just ensures `meta_upgrade_levels = {}` and bumps the version; `hydrate()` backfills the track keys so reads never KeyError on a legacy save.
- **The sim and the meta-loop integration share the production path**: both inject the build via `SaveSystem.current.meta_upgrade_levels` BEFORE `add_child` (never by poking `run_state.stat_block`), so they exercise exactly the §6 run-start fold.

### How to resume

M3a is built + verified headless. Next: final whole-branch code review, then `superpowers:finishing-a-development-branch` (merge/PR for `feat/m3a-meta-loop`). Standing manual/device checks (not headless): in-editor F5 visual smoke (Upgrades button → meta screen, buy a track, the `Essence +N` line on the run-end summary); on-device APK smoke. Use the balance sim (`scripts/tools/balance_sim.gd -- runs=20 levels=0,2,5,8,10 floors_cap=40`) to tune the `m3_*` curves before the next M3 slice (gear/affixes/talents/relics + Scrap + the gold shop, which builds on this currency + persistence + sim foundation).
```

- [ ] **Step 4: Final verification checklist (record results inline)**

Confirm all of the following pass before committing docs (this is the M3a done-bar):
- [ ] **Unit suite green** — `tests/test_runner.tscn` prints `Failures: 0`, exit 0; `Total tests:` recorded.
- [ ] **`integration_meta_loop.gd` exit 0** — prints "Meta-loop integration OK.".
- [ ] **`integration_balance_sim.gd` exit 0** — prints "Balance-sim smoke OK.".
- [ ] **`integration_run_loop.gd` exit 0** — prints "Run-loop integration OK." (M2 unregressed).
- [ ] **`integration_combat.gd` exit 0** — prints "Combat (run-pool) integration OK.".
- [ ] **`integration_scene_flow.gd` exit 0** — prints "Integration smoke OK.".
- [ ] **`verify_tres.gd` still clean** — all `.tres` deserialise, exit 0.
- [ ] **Save round-trip** — `integration_save_roundtrip.gd -- write` then `-- read` both exit 0.
- [ ] **Balance sim runs** — `balance_sim.gd -- runs=3 levels=0,5,10 floors_cap=40` exit 0, prints CSV + per-build means.
- [ ] **`git status` clean** — no `.godot/`/`builds/`/`.claude/` leakage; all `.gd.uid` sidecars committed.

Backfill the recorded `Total tests:` number into the session-notes section from Step 3 before committing.

- [ ] **Step 5: Commit docs**

```bash
git add docs/session-notes.md
git commit -m "docs(m3a): record meta-loop landing + resume notes"
```
