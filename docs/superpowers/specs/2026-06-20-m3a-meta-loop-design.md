# M3a — Core Meta Loop — Design Spec

**Status:** approved (Jackson delegated lead for this session; recommendations taken as approved)
**Date:** 2026-06-20
**Milestone:** M3a, the first slice of M3 (Meta Progression). Builds on merged M2 (`main` @ `1aa7c62`).

## 1. Goal & exit criterion

Turn the self-contained M2 run loop into a **meta-progression loop**: every run (win *or* lose) awards **Essence** scaled to how deep you got; Essence is spent between runs on **permanent stat upgrades** that make the hero start every future run stronger. Ship a **headless balance sim** to tune the endless-scaling curves (Risk Register: "Build headless sim in M3; tune via curves, not constants").

**Exit criterion (from the roadmap):** *Dying upgrades you; the next run is measurably stronger.* Concretely, headless-provable: a run grants Essence > 0 even on death; buying a permanent track raises the hero's `effective()` stats on the next run; the balance sim shows higher meta levels reach strictly deeper floors on average.

## 2. Scope

**In scope (M3a):**
- Essence earned per run (progress formula), banked on every run end (retreat and death).
- A persistent permanent-upgrade layer: 5 linear tracks, bought with Essence, saved.
- The permanent layer folds into the hero via the existing `HeroStatBlock` (Approach 1).
- A main-menu **Meta Upgrade screen** to spend Essence.
- The run-end summary shows Essence earned.
- A **headless balance sim** that sweeps meta-builds and emits CSV.
- Save schema v1 → v2 (adds `meta_upgrade_levels`), round-trip + migration tested.

**Out of scope (YAGNI — each a later M3 slice):** gear (drop/equip/upgrade/salvage), talents tree, relics, the Scrap currency, the gold shop (gold still has no sink — fine), ascension/prestige, idle/offline. No respec/refund. No new enemy/floor content.

## 3. Architecture (Approach 1 — permanent base layer on `HeroStatBlock`)

The permanent meta upgrades become the **starting values** of the run's `HeroStatBlock`, which per-run cards then stack onto. M2's `HeroStatBlock.effective(cfg)` already folds the whole stack into the dict the Hero/arena/HUD read — so **no change to `Hero`, `CombatArena`, `CombatHud`, or `effective()`**.

```
run start (RunController._ready):
  run_state = RunState.new(seed)
  MetaUpgrades.apply_to_stat_block(meta_levels, run_state.stat_block, cfg)   # permanent base
  # ... then begin_floor; per-run cards CardPool.apply(...) stack on top
  effective() = m1_* base knobs  ⊕  permanent meta layer  ⊕  per-run card stacks
```

New, all small and isolated:
- `EssenceReward` (pure helper) — the run→essence formula.
- `MetaUpgrades` (pure helper) — the track catalog, cost curve, and the two folds (combat stats onto `HeroStatBlock`; the Essence-Find multiplier).
- `SaveData.meta_upgrade_levels` + a `SaveMigrator` v1→v2 step.
- `RunController` hooks: seed the stat block at run start; tally floors/waves/bosses; award Essence at run end.
- `MetaUpgradeScreen` (UI) + a main-menu entry button.
- `scripts/tools/balance_sim.gd` (headless tool).
- EventBus: `essence_earned`, `meta_upgrade_purchased`.
- `BalanceConfig` `m3_*` knobs + `m3_validate()`.

## 4. Currencies & the Essence reward

Essence is already a first-class currency (`Enums.CurrencyType.ESSENCE`, capped by `essence_cap`, persisted in `SaveData.currencies`, banked via `CurrencyWallet.add`). M3a wires the **earn** and **spend** sides.

**Earn** — pure `EssenceReward.essence_for_run`:
```gdscript
static func essence_for_run(floors_cleared:int, waves_cleared:int, bosses_killed:int,
		find_mult:float, cfg:BalanceConfig) -> int:
	var raw:int = cfg.m3_essence_base \
		+ cfg.m3_essence_per_floor * floors_cleared \
		+ cfg.m3_essence_per_wave  * waves_cleared \
		+ cfg.m3_essence_per_boss  * bosses_killed
	return int(floor(float(raw) * maxf(0.0, find_mult)))
```
- `floors_cleared` = floors fully cleared (boss killed). `bosses_killed` = same count (one boss/floor) — kept distinct so the formula can weight a boss kill separately. `waves_cleared` = total **non-boss** waves cleared across all floors, including partial progress on the floor where the hero died (so a death still pays Essence, "scaled to depth"). The boss wave is credited once via the per-boss term — it is NOT also counted in `waves_cleared` (no double-count).
- Awarded on **every** run end. Death still pays (you cleared waves before dying), satisfying "dying upgrades you."
- `find_mult` = `MetaUpgrades.essence_find_mult(levels, cfg)` (the Attunement track).

Default knobs (tunable via the sim): `m3_essence_base=5`, `m3_essence_per_floor=10`, `m3_essence_per_wave=1`, `m3_essence_per_boss=15`.

## 5. Permanent upgrade tracks (`MetaUpgrades`)

Five linear tracks. The four combat tracks mirror the M2 cards (so a meta level and a card on the same stat compose naturally); Attunement is meta-only.

| id | display | effect per level | HeroStatBlock field | default step |
|---|---|---|---|---|
| `vitality` | Vitality | +Max HP | `max_hp_add` (int) | `m3_meta_hp_step = 10` |
| `power` | Power | +Damage % | `damage_mult` (float) | `m3_meta_damage_step = 0.05` |
| `haste` | Haste | +Fire rate % | `fire_rate_mult` (float) | `m3_meta_fire_rate_step = 0.03` |
| `overcharge` | Overcharge | +Nova damage % | `nova_damage_mult` (float) | `m3_meta_nova_damage_step = 0.06` |
| `attunement` | Attunement | +Essence earned % | (meta-only) | `m3_meta_essence_find_step = 0.05` |

- Max level per track: `m3_meta_max_level = 10`.
- Cost to go from level `L` to `L+1` (geometric, integer): `round(m3_meta_cost_base * pow(m3_meta_cost_growth, L))`, defaults `m3_meta_cost_base = 20`, `m3_meta_cost_growth = 1.6`. At `L >= max_level`, cost is `0` and the track is MAX (un-buyable).

**`MetaUpgrades` API (pure RefCounted, like `CardPool`):**
```gdscript
const TRACK_IDS: Array[String] = ["vitality","power","haste","overcharge","attunement"]
static func display_name(id:String) -> String
static func description(id:String, cfg:BalanceConfig) -> String      # "+10 Max HP / level", etc.
static func max_level(cfg:BalanceConfig) -> int
static func level_of(levels:Dictionary, id:String) -> int            # levels.get(id, 0)
static func is_maxed(levels:Dictionary, id:String, cfg) -> bool
static func cost(id:String, current_level:int, cfg) -> int           # 0 if maxed
static func can_buy(levels:Dictionary, id:String, essence_balance:int, cfg) -> bool
static func buy(levels:Dictionary, id:String, cfg) -> Dictionary      # returns a NEW levels dict with id incremented (clamped to max); pure
static func apply_to_stat_block(levels:Dictionary, sb:HeroStatBlock, cfg) -> void
static func essence_find_mult(levels:Dictionary, cfg) -> float        # 1.0 + attunement_level * step
```
`apply_to_stat_block` ADDS the permanent base onto a fresh `HeroStatBlock` (defaults `damage_mult=1.0`, `fire_rate_mult=1.0`, `nova_damage_mult=1.0`, `max_hp_add=0`):
```
sb.max_hp_add       += level_of(vitality)   * m3_meta_hp_step
sb.damage_mult      += level_of(power)      * m3_meta_damage_step
sb.fire_rate_mult   += level_of(haste)      * m3_meta_fire_rate_step
sb.nova_damage_mult += level_of(overcharge) * m3_meta_nova_damage_step
```
(`attunement` is not a combat stat — it only feeds `essence_find_mult`.) The wallet's spend-side mutation of `SaveData.meta_upgrade_levels` is owned by the screen (§8), not `MetaUpgrades` (which stays a pure calculator; `buy()` returns a new dict and never touches the save).

## 6. Run integration (`RunController` / `RunState`)

`RunState` gains tallies (default 0): `floors_cleared`, `waves_cleared`, `bosses_killed`.

- **Run start** (`RunController._ready`, after `run_state = RunState.new(seed)` and before `_begin_floor`): read `meta_levels` from `SaveSystem.current.meta_upgrade_levels`; `MetaUpgrades.apply_to_stat_block(meta_levels, run_state.stat_block, _cfg)`; cache `_essence_find_mult = MetaUpgrades.essence_find_mult(meta_levels, _cfg)`. (Because the HUD nova-cooldown sync at floor start already reads `effective()`, the permanent layer is reflected everywhere automatically.)
- **Tallies**: in `_on_wave_cleared`, a non-boss wave does `run_state.waves_cleared += 1`; the boss wave (`floor_cleared` path) does `run_state.floors_cleared += 1` and `run_state.bosses_killed += 1` instead (so a full floor = `m2_waves_per_floor - 1` waves + 1 boss).
- **Run end** (`RunController._end_run`, after the existing gold bank): 
  ```
  var essence := EssenceReward.essence_for_run(run_state.floors_cleared, run_state.waves_cleared,
      run_state.bosses_killed, _essence_find_mult, _cfg)
  CurrencyWallet.add(Enums.CurrencyType.ESSENCE, essence)
  SaveSystem.current.essence_lifetime += essence
  EventBus.essence_earned.emit(essence)
  floor_end_overlay.show_summary(banked_gold, essence, run_state.floor)
  ```
- `FloorEndOverlay.show_summary` extends from `(banked, floor_reached)` to `(banked_gold, essence_earned, floor_reached)` and shows a "Essence +N" line. (The only signature change to an existing M2 surface.)

The run pool (gold) economy is unchanged. Essence is independent and not at-risk (it is a fixed end-of-run grant, not a banked pool).

## 7. Persistence & migration

`SaveData` (schema v1 → **v2**):
- Add `var meta_upgrade_levels: Dictionary = {}` (track_id → int level).
- `to_dict`/`from_dict` carry it (default `{}`); `hydrate()` ensures every `MetaUpgrades.TRACK_IDS` key is present (default 0) so reads never KeyError.
- Bump `CURRENT_SCHEMA_VERSION = 2`.
- `SaveMigrator._migrate_v1_to_v2`: additive — set `meta_upgrade_levels = {}` if absent, `schema_version = 2`. (v0→v1 stays; the migrate loop already chains.)
- `essence_lifetime` (already present) accumulates total Essence ever earned.

## 8. Meta Upgrade screen (UI) + main-menu entry

- `scenes/meta_upgrade.tscn` + `scripts/ui/meta_upgrade_screen.gd` (a `Control`, built programmatically in the M1 LAYOUT style like the M2 overlays). Shows: Essence balance (top), one row per track (display name, `Lv X/10`, effect text, and a buy button reading either the next cost or `MAX`), and a **Back** button.
- **Buy**: on a track's buy button, if `MetaUpgrades.can_buy(levels, id, wallet.get_balance(ESSENCE), cfg)`: `CurrencyWallet.try_spend(ESSENCE, cost)` → on success, replace the levels via the pure helper (`SaveSystem.current.meta_upgrade_levels = MetaUpgrades.buy(levels, id, cfg)`, which clamps at max), persist via the existing SaveSystem save path, `EventBus.meta_upgrade_purchased.emit(id, MetaUpgrades.level_of(new_levels, id))`, and refresh the row + balance. `try_spend` already rejects insufficient funds, so the UI guard + the wallet guard are belt-and-suspenders. (The level mutation lives only here, through `buy()`; `MetaUpgrades` itself never touches the save.)
- **Main menu**: `main_menu_controller` gains an **"Upgrades"** button under "Start Run" that emits `scene_transition_requested` for `res://scenes/meta_upgrade.tscn`. The meta screen's Back button routes to `res://scenes/main_menu.tscn`. (All routing through `SceneRouter` via `scene_transition_requested`, per the M0 rule — no direct `change_scene_to_file` from UI.)

## 9. Headless balance sim

`scripts/tools/balance_sim.gd` — a `SceneTree` script run as:
```
godot --headless --path . --script scripts/tools/balance_sim.gd -- runs=20 levels=0,2,5,8,10 floors_cap=40 [out=res://...csv]
```
- **Builds**: a uniform-level sweep — for each `L` in `levels`, a `MetaProfile` with every track at level `L`. (Uniform sweep is enough to prove monotonic depth and tune the cost/scaling curves; per-track sweeps are a later refinement.)
- **Policy**: drive the real `RunController` headlessly (load at runtime; set `SaveSystem.current.meta_upgrade_levels` to the build so the controller applies them in `_ready`; set `injected_seed`; then `_physics_process(TICK)` to completion) with a fixed policy: **never retreat** (continue until death), auto-pick the first eligible card. So every run ends in death and the recorded depth is the build's scaling wall. Injecting via `SaveSystem.current` (not by poking `run_state.stat_block`) drives the exact production path §6 uses.
- **Determinism**: `seed = base_seed + run_index`; `floors_cap` is a safety stop (a run that somehow never dies is recorded as `died=false` at the cap and flagged).
- **Output**: CSV to stdout (and `out=` file if given). Columns: `build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died`. A trailing summary line per build: mean floors_cleared and mean essence.
- The sim is the headless realization of the same drive loop `tests/integration_run_loop.gd` already proves works (load at runtime, tick the controller) — so it carries the M1 deferred-load lesson.

## 10. EventBus signals (additions)

- `essence_earned(amount: int)` — emitted once at run end (after the grant).
- `meta_upgrade_purchased(track_id: String, new_level: int)` — emitted by the screen on a successful buy.

(Both typed; subscribers pass plain ints/strings. Mirrors the M2 signal additions.)

## 11. BalanceConfig `m3_*` knobs + `m3_validate()`

```
m3_essence_base:int=5  m3_essence_per_floor:int=10  m3_essence_per_wave:int=1  m3_essence_per_boss:int=15
m3_meta_hp_step:int=10  m3_meta_damage_step:float=0.05  m3_meta_fire_rate_step:float=0.03  m3_meta_nova_damage_step:float=0.06
m3_meta_essence_find_step:float=0.05  m3_meta_max_level:int=10  m3_meta_cost_base:int=20  m3_meta_cost_growth:float=1.6
```
`m3_validate()` clamps (non-negative ints, growth ≥ 1.0, max_level ≥ 1, steps ≥ 0), mirroring `m1_validate`/`m2_validate`. Defaults are first-pass; the sim tunes them.

## 12. Determinism & testing strategy (TDD)

Pure helpers and data, headlessly unit-tested; behavioural proof via integration + the sim.
- **Unit**: `EssenceReward.essence_for_run` (base/partial/death cases, find_mult, zero floor); `MetaUpgrades` (cost curve monotonic + maxed=0, `apply_to_stat_block` folds correctly and composes with a card, `essence_find_mult`, `buy()` purity + clamp, `can_buy`/`is_maxed`); `RunState` tally defaults; `SaveData` round-trip with meta levels + `hydrate` backfill; `SaveMigrator` v1→v2 (and v0→v2 chained).
- **Integration** (`tests/integration_meta_loop.gd`, the M3a exit-criteria proxy): with meta levels applied, assert the hero's `effective()` reflects the permanent layer; a full run grants `essence == formula` and credits the wallet on **death** (>0); then `MetaUpgrades.buy` + spend lowers the Essence balance, raises the level, persists across a reload, and the next run's `effective()` is strictly stronger.
- **Balance sim smoke** (`tests/integration_balance_sim.gd` or a guarded sim self-check): a tiny sweep (`runs=2 levels=0,10`) produces well-formed CSV and **mean floors_cleared at level 10 > level 0** (monotonic depth — the "measurably stronger" proof at the sim level).
- **Whole-branch review** before merge (the established method), then `finishing-a-development-branch`.

Carry-forward Godot gotchas (unchanged): new `class_name` needs one `--import`; never `--check-only` (hangs on 4.6.x); commit `.gd.uid` sidecars; `--script` SceneTree files must `load()` autoload-referencing classes at runtime; never commit `.godot/`/`builds/`/`.claude/`.

## 13. Frozen cross-task contracts (do not drift)

- `SaveData.meta_upgrade_levels`: `Dictionary` of `track_id:String -> level:int`; hydrate backfills all `MetaUpgrades.TRACK_IDS` to 0.
- `EssenceReward.essence_for_run(floors_cleared:int, waves_cleared:int, bosses_killed:int, find_mult:float, cfg) -> int`.
- `MetaUpgrades.apply_to_stat_block(levels, sb, cfg)` mutates exactly the 4 combat fields additively; `essence_find_mult(levels, cfg) -> float` returns `1.0 + attunement_level * step`.
- `FloorEndOverlay.show_summary(banked_gold:int, essence_earned:int, floor_reached:int)`.
- Balance-sim CSV columns: `build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died`.

## 14. Open questions / future slices

- Per-track sim sweeps and a "cost-efficiency" report — deferred (uniform sweep suffices for M3a).
- Gold sink (the gold shop) — separate M3 slice; gold continues to accumulate unused for now.
- Gear, talents tree, relics, Scrap, ascension, idle/offline — separate slices, build on this currency + persistence + sim foundation.
