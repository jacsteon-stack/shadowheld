# M1 Combat Prototype Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the empty M0 Run scene into a playable centered-arena auto-battler where a stationary ranged hero clears 5 waves of swarming enemies (or dies), then returns to the menu.

**Architecture:** Idiomatic Godot `Node2D` entities, but the whole fight is a deterministic `tick(delta)` simulation with manual circle-distance collision (no physics `Area2D`). Numeric rules (damage, target selection, wave scaling, spawn cadence) live in pure, headlessly-tested helpers under `scripts/gameplay/combat/`. The `CombatArena` orchestrates entities + waves; a `CanvasLayer` HUD reads EventBus signals; `run_controller` owns the scene + result overlay. Reuses M0's `EventBus.enemy_killed` (gold auto-credits via the existing `CurrencyWallet`) and `SceneRouter`.

**Tech Stack:** Godot 4.6.2 stable, GDScript (strict typing), Compatibility renderer. Custom headless test runner (`tests/test_runner.tscn`) + `SceneTree` integration scripts. Portrait 1080×1920.

**Spec:** `docs/superpowers/specs/2026-06-08-m1-combat-prototype-design.md`

---

## Design notes for the implementer (read once)

- **Autoloads exist for tests.** The test runner scene loads all five M0 autoloads (`EventBus`, `Balance`, `SaveSystem`, `CurrencyWallet`, `SceneRouter`). In a `TestCase`, reach them via `Engine.get_main_loop().root.get_node("EventBus")` etc. (see `tests/test_currency_wallet.gd`).
- **`Balance.set_config_for_tests(cfg)`** swaps in a predictable `BalanceConfig` (see the wallet test). Integration scripts use this to make win/lose deterministic regardless of shipped tuning.
- **No physics.** Entities are `Node2D` with a float `radius` and an `alive` flag. Collision = `CombatMath.circles_overlap(...)`. Movement = set `position`. Visuals via `_draw()` in local space (moving the node moves the drawing; no re-`queue_redraw()` needed on move except for the damage-number alpha fade).
- **Pooling.** `CombatArena` keeps `Array`s of entities and reuses any whose `alive == false` before allocating a new one. Dead entities stay as children with `visible = false`.
- **Determinism for tests.** The arena never uses `Timer` nodes or `randf()` for anything a test asserts. Spawn *positions* may use `randf_range` (cosmetic), but counts/hp/damage/cadence are all from the pure helpers.
- **Conventional Commits**, branch `feat/m1-combat-prototype` (already created). One commit per task step group as shown.
- **Run the suite** after code tasks: `godot --headless --path . tests/test_runner.tscn` (exit 0). The runner auto-discovers any `tests/test_*.gd` — no registration needed.

## File structure

**New — pure helpers (`scripts/gameplay/combat/`):**
- `combat_math.gd` — `class_name CombatMath`: damage application, lethality, circle overlap.
- `targeting.gd` — `class_name Targeting`: nearest live enemy.
- `wave_table.gd` — `class_name WaveTable`: per-wave count / hp / damage.
- `wave_spawner.gd` — `class_name WaveSpawner`: per-wave spawn drip schedule.

**New — entities (`scripts/gameplay/`):**
- `hero.gd` — `class_name Hero`: HP, fire timer, take damage.
- `enemy.gd` — `class_name Enemy`: HP, move-to-center, contact timer.
- `projectile.gd` — `class_name Projectile`: travels, carries damage.
- `damage_number.gd` — `class_name DamageNumber`: floating text, fades.
- `combat_arena.gd` — `class_name CombatArena`: orchestrates the fight.
- `run_controller.gd` — root of `run.tscn`; builds arena + HUD + result overlay.

**New — UI:** `scripts/ui/combat_hud.gd` — `class_name CombatHud`.

**New — tests:** `tests/test_combat_math.gd`, `test_targeting.gd`, `test_wave_table.gd`, `test_wave_spawner.gd`, `test_combat_signals.gd`, `test_balance_config_m1.gd`, `test_damage_number.gd`, `test_projectile.gd`, `test_enemy.gd`, `test_hero.gd`, `tests/integration_combat.gd`.

**Modified:**
- `scripts/core/event_bus.gd` — +3 signals.
- `scripts/core/balance_config.gd` — +M1 combat block + `_validate` clamps.
- `scenes/run.tscn` — rebuilt as a `Node2D` root with `run_controller.gd`.
- `scripts/ui/run_scene_controller.gd` — **deleted** (replaced by `run_controller.gd`).
- `tests/integration_scene_flow.gd` — updated for the new Run scene (no "End Run" button).
- `docs/m0-status.md`, `docs/session-notes.md` — append M1 section on completion.

---

## Task 1: CombatMath pure helper

**Files:**
- Create: `scripts/gameplay/combat/combat_math.gd`
- Test: `tests/test_combat_math.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_combat_math.gd`:

```gdscript
## CombatMath — pure damage + collision math.
extends TestCase


func test_apply_damage_reduces_hp() -> void:
	assert_eq(8, CombatMath.apply_damage(10, 2))


func test_apply_damage_clamps_at_zero() -> void:
	assert_eq(0, CombatMath.apply_damage(3, 10))


func test_apply_damage_ignores_negative_damage() -> void:
	assert_eq(10, CombatMath.apply_damage(10, -5))


func test_is_lethal_true_when_damage_meets_hp() -> void:
	assert_true(CombatMath.is_lethal(5, 5))
	assert_true(CombatMath.is_lethal(5, 9))


func test_is_lethal_false_when_damage_below_hp() -> void:
	assert_false(CombatMath.is_lethal(5, 4))


func test_circles_overlap_true_when_within_sum_of_radii() -> void:
	assert_true(CombatMath.circles_overlap(Vector2(0, 0), 10.0, Vector2(15, 0), 10.0))


func test_circles_overlap_false_when_apart() -> void:
	assert_false(CombatMath.circles_overlap(Vector2(0, 0), 5.0, Vector2(100, 0), 5.0))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `CombatMath` is an unresolved identifier (parse error on the suite).

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/combat/combat_math.gd`:

```gdscript
## Pure combat math. No engine state — every method is static and testable
## headlessly. Collision is circle-vs-circle distance (no physics Area2D), which
## keeps the whole fight deterministically fast-forwardable in tests.
class_name CombatMath
extends RefCounted


## Subtract `damage` from `current_hp`, clamped to [0, current_hp]. Negative
## damage is ignored (treated as 0).
static func apply_damage(current_hp: int, damage: int) -> int:
	return maxi(0, current_hp - maxi(0, damage))


## True if `damage` would reduce `current_hp` to 0 or below.
static func is_lethal(current_hp: int, damage: int) -> bool:
	return damage >= current_hp


## True if two circles overlap or touch. Uses squared distance to avoid a sqrt.
static func circles_overlap(a: Vector2, radius_a: float, b: Vector2, radius_b: float) -> bool:
	var sum: float = radius_a + radius_b
	return a.distance_squared_to(b) <= sum * sum
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_combat_math` suite shows 7 PASS lines, `Failures: 0`.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/combat/combat_math.gd tests/test_combat_math.gd
git commit -m "feat(combat): add CombatMath pure damage + circle-overlap helpers"
```

---

## Task 2: Targeting pure helper

**Files:**
- Create: `scripts/gameplay/combat/targeting.gd`
- Test: `tests/test_targeting.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_targeting.gd`:

```gdscript
## Targeting — nearest live enemy selection.
extends TestCase


## Minimal stand-in for an enemy: just the fields Targeting reads.
class StubTarget:
	var position: Vector2
	var alive: bool = true
	func _init(p: Vector2, a: bool = true) -> void:
		position = p
		alive = a


func test_nearest_returns_closest_live_target() -> void:
	var near := StubTarget.new(Vector2(10, 0))
	var far := StubTarget.new(Vector2(500, 0))
	var picked: Object = Targeting.nearest(Vector2.ZERO, [far, near])
	assert_eq(near, picked)


func test_nearest_skips_dead_targets() -> void:
	var dead_near := StubTarget.new(Vector2(5, 0), false)
	var live_far := StubTarget.new(Vector2(50, 0), true)
	var picked: Object = Targeting.nearest(Vector2.ZERO, [dead_near, live_far])
	assert_eq(live_far, picked)


func test_nearest_returns_null_for_empty_list() -> void:
	assert_null(Targeting.nearest(Vector2.ZERO, []))


func test_nearest_returns_null_when_all_dead() -> void:
	var dead := StubTarget.new(Vector2(1, 1), false)
	assert_null(Targeting.nearest(Vector2.ZERO, [dead]))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `Targeting` unresolved.

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/combat/targeting.gd`:

```gdscript
## Pure target selection. Duck-types its inputs: each element needs a
## `position: Vector2` and an `alive: bool`. No range gate in M1 — the whole
## arena is in range (see spec §4.1).
class_name Targeting
extends RefCounted


## Nearest living element to `from_pos`, or null if none are alive.
static func nearest(from_pos: Vector2, candidates: Array) -> Object:
	var best: Object = null
	var best_dist_sq: float = INF
	for c: Object in candidates:
		if c == null or not c.alive:
			continue
		var d: float = from_pos.distance_squared_to(c.position)
		if d < best_dist_sq:
			best_dist_sq = d
			best = c
	return best
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_targeting` shows 4 PASS lines.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/combat/targeting.gd tests/test_targeting.gd
git commit -m "feat(combat): add Targeting nearest-live-enemy helper"
```

---

## Task 3: WaveTable pure helper

**Files:**
- Create: `scripts/gameplay/combat/wave_table.gd`
- Test: `tests/test_wave_table.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_wave_table.gd`:

```gdscript
## WaveTable — per-wave enemy count / hp / damage scaling.
extends TestCase


func test_enemy_count_grows_linearly() -> void:
	# base 6, step 3 -> 6, 9, 12, 15, 18
	assert_eq(6, WaveTable.enemy_count(1, 6, 3))
	assert_eq(9, WaveTable.enemy_count(2, 6, 3))
	assert_eq(18, WaveTable.enemy_count(5, 6, 3))


func test_enemy_hp_grows_geometrically_and_is_monotonic() -> void:
	var prev: int = 0
	for wave: int in range(1, 6):
		var hp: int = WaveTable.enemy_hp(wave, 20, 1.35)
		assert_true(hp > prev, "hp should strictly increase at wave %d" % wave)
		prev = hp


func test_enemy_hp_wave_one_equals_base() -> void:
	assert_eq(20, WaveTable.enemy_hp(1, 20, 1.35))


func test_enemy_damage_is_flat_in_m1() -> void:
	assert_eq(3, WaveTable.enemy_damage(1, 3))
	assert_eq(3, WaveTable.enemy_damage(5, 3))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `WaveTable` unresolved.

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/combat/wave_table.gd`:

```gdscript
## Pure per-wave scaling. Seeded by an EnemyData baseline (base_hp / base_damage)
## times BalanceConfig growth knobs. Wave numbers are 1-based.
class_name WaveTable
extends RefCounted


## Number of enemies in `wave`: base_count + (wave-1) * step.
static func enemy_count(wave: int, base_count: int, step: int) -> int:
	return base_count + (wave - 1) * step


## Enemy HP in `wave`: round(base_hp * growth^(wave-1)). Wave 1 == base_hp.
static func enemy_hp(wave: int, base_hp: int, growth: float) -> int:
	return int(round(base_hp * pow(growth, wave - 1)))


## Enemy contact damage in `wave`. Flat in M1; a scaling hook for later.
static func enemy_damage(wave: int, base_damage: int) -> int:
	return base_damage
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_wave_table` shows 4 PASS lines.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/combat/wave_table.gd tests/test_wave_table.gd
git commit -m "feat(combat): add WaveTable per-wave count/hp/damage scaling"
```

---

## Task 4: WaveSpawner drip schedule

**Files:**
- Create: `scripts/gameplay/combat/wave_spawner.gd`
- Test: `tests/test_wave_spawner.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_wave_spawner.gd`:

```gdscript
## WaveSpawner — drips a wave's enemies out over time.
extends TestCase


func test_no_spawns_before_an_interval_elapses() -> void:
	var s := WaveSpawner.new()
	s.begin_wave(3, 0.5)
	assert_eq(0, s.update(0.4))


func test_one_spawn_per_interval() -> void:
	var s := WaveSpawner.new()
	s.begin_wave(3, 0.5)
	assert_eq(1, s.update(0.5))
	assert_eq(1, s.update(0.5))


func test_big_delta_releases_multiple_but_caps_at_quota() -> void:
	var s := WaveSpawner.new()
	s.begin_wave(3, 0.5)
	# 2.0s would be 4 intervals, but quota is 3.
	assert_eq(3, s.update(2.0))
	assert_true(s.quota_met())


func test_no_spawns_after_quota_met() -> void:
	var s := WaveSpawner.new()
	s.begin_wave(2, 0.5)
	s.update(10.0)
	assert_eq(0, s.update(10.0))
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `WaveSpawner` unresolved.

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/combat/wave_spawner.gd`:

```gdscript
## Per-wave spawn drip. Pure logic (RefCounted, no node). The CombatArena owns
## wave numbering, inter-wave delay, clear detection, and win/lose — this only
## answers "how many enemies should appear this tick for the current wave?"
class_name WaveSpawner
extends RefCounted

var _quota: int = 0
var _spawned: int = 0
var _interval: float = 0.5
var _accum: float = 0.0


## Start dripping a wave of `count` enemies, one every `interval` seconds.
func begin_wave(count: int, interval: float) -> void:
	_quota = count
	_spawned = 0
	_interval = maxf(0.0001, interval)
	_accum = 0.0


## Advance by `delta` and return how many enemies to spawn now (0+).
func update(delta: float) -> int:
	if _spawned >= _quota:
		return 0
	_accum += delta
	var n: int = 0
	while _accum >= _interval and _spawned < _quota:
		_accum -= _interval
		_spawned += 1
		n += 1
	return n


## True once every enemy for this wave has been released.
func quota_met() -> bool:
	return _spawned >= _quota
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_wave_spawner` shows 4 PASS lines.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/combat/wave_spawner.gd tests/test_wave_spawner.gd
git commit -m "feat(combat): add WaveSpawner per-wave drip schedule"
```

---

## Task 5: EventBus combat signals

**Files:**
- Modify: `scripts/core/event_bus.gd`
- Test: `tests/test_combat_signals.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_combat_signals.gd`:

```gdscript
## EventBus — M1 combat signals exist and carry the right args.
extends TestCase

var _bus: Node
var _log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_log = []


func test_wave_started_signal_exists() -> void:
	assert_true(_bus.has_signal("wave_started"))


func test_wave_cleared_signal_exists() -> void:
	assert_true(_bus.has_signal("wave_cleared"))


func test_player_health_changed_signal_exists() -> void:
	assert_true(_bus.has_signal("player_health_changed"))


func test_wave_started_emits_number_and_total() -> void:
	var cb := func(n: int, total: int) -> void: _log.append([n, total])
	_bus.wave_started.connect(cb)
	_bus.wave_started.emit(2, 5)
	_bus.wave_started.disconnect(cb)
	assert_eq([[2, 5]], _log)


func test_player_health_changed_emits_current_and_max() -> void:
	var cb := func(cur: int, mx: int) -> void: _log.append([cur, mx])
	_bus.player_health_changed.connect(cb)
	_bus.player_health_changed.emit(80, 100)
	_bus.player_health_changed.disconnect(cb)
	assert_eq([[80, 100]], _log)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `test_wave_started_signal_exists` etc. fail (signals not defined).

- [ ] **Step 3: Add the signals**

In `scripts/core/event_bus.gd`, after the existing `run_started` / `run_ended` block, add:

```gdscript
## Combat wave lifecycle (M1). `total_waves` lets the HUD render a tracker.
signal wave_started(wave_number: int, total_waves: int)
signal wave_cleared(wave_number: int)

## Hero HP changed (M1). Drives the combat HUD health bar.
signal player_health_changed(current: int, max: int)
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_combat_signals` shows 5 PASS lines.

- [ ] **Step 5: Commit**

```bash
git add scripts/core/event_bus.gd tests/test_combat_signals.gd
git commit -m "feat(core): add wave + player-health EventBus signals for M1"
```

---

## Task 6: BalanceConfig M1 combat knobs

**Files:**
- Modify: `scripts/core/balance_config.gd`
- Test: `tests/test_balance_config_m1.gd`

> The new fields are `@export` with defaults, so the existing `balance_config.tres` keeps loading unchanged (omitted keys fall back to these defaults). Persisting the knobs into the `.tres` is optional and done by opening + re-saving it in the editor later.

- [ ] **Step 1: Write the failing test**

Create `tests/test_balance_config_m1.gd`:

```gdscript
## BalanceConfig — M1 combat fields exist with sane defaults and clamp.
extends TestCase


func test_m1_defaults_present() -> void:
	var cfg := BalanceConfig.new()
	assert_eq(100, cfg.m1_hero_max_hp)
	assert_eq(12, cfg.m1_hero_damage)
	assert_eq(5, cfg.m1_wave_count)
	assert_eq(6, cfg.m1_base_enemy_count)
	assert_eq(3, cfg.m1_enemy_count_step)


func test_validate_clamps_nonpositive_intervals() -> void:
	var cfg := BalanceConfig.new()
	cfg.m1_hero_fire_interval = 0.0
	cfg.m1_spawn_interval = -1.0
	cfg.m1_validate()
	assert_true(cfg.m1_hero_fire_interval > 0.0)
	assert_true(cfg.m1_spawn_interval > 0.0)
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `m1_hero_max_hp` etc. unknown properties.

- [ ] **Step 3: Add the fields + clamps**

In `scripts/core/balance_config.gd`, before the `func _validate()` definition, add:

```gdscript
# -------- M1 combat (spec §10; first-pass, all tunable) --------

@export var m1_hero_max_hp: int = 100
@export var m1_hero_damage: int = 12
@export_range(0.05, 5.0, 0.05) var m1_hero_fire_interval: float = 0.6
@export var m1_projectile_speed: float = 320.0
@export var m1_hero_radius: float = 18.0

@export var m1_nova_damage: int = 40
@export_range(0.5, 60.0, 0.5) var m1_nova_cooldown: float = 6.0

@export_range(1.0, 4.0, 0.01) var m1_enemy_hp_growth: float = 1.35
@export_range(0.05, 5.0, 0.05) var m1_enemy_contact_interval: float = 1.0
@export var m1_enemy_radius: float = 14.0
## Multiplier turning EnemyData.move_speed (abstract units) into px/s.
@export var m1_enemy_speed_px_per_unit: float = 50.0
@export var m1_projectile_radius: float = 6.0

@export var m1_wave_count: int = 5
@export var m1_base_enemy_count: int = 6
@export var m1_enemy_count_step: int = 3
@export_range(0.05, 5.0, 0.05) var m1_spawn_interval: float = 0.5
@export_range(0.0, 10.0, 0.1) var m1_inter_wave_delay: float = 1.5
## Spawn-ring radius as a fraction of half the play-field's shorter side.
@export_range(0.3, 1.0, 0.01) var m1_spawn_radius_factor: float = 0.92
```

Then add an `m1_validate()` method (kept separate from `_validate()` so M0 callers are untouched) after the existing `_validate()`:

```gdscript
## Clamp M1 combat knobs after deserialisation / test mutation.
func m1_validate() -> void:
	m1_hero_max_hp = maxi(1, m1_hero_max_hp)
	m1_hero_damage = maxi(0, m1_hero_damage)
	m1_hero_fire_interval = maxf(0.05, m1_hero_fire_interval)
	m1_nova_cooldown = maxf(0.5, m1_nova_cooldown)
	m1_enemy_hp_growth = maxf(1.0, m1_enemy_hp_growth)
	m1_enemy_contact_interval = maxf(0.05, m1_enemy_contact_interval)
	m1_wave_count = maxi(1, m1_wave_count)
	m1_base_enemy_count = maxi(1, m1_base_enemy_count)
	m1_enemy_count_step = maxi(0, m1_enemy_count_step)
	m1_spawn_interval = maxf(0.05, m1_spawn_interval)
	m1_inter_wave_delay = maxf(0.0, m1_inter_wave_delay)
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_balance_config_m1` shows 2 PASS lines. (All other suites still pass.)

- [ ] **Step 5: Commit**

```bash
git add scripts/core/balance_config.gd tests/test_balance_config_m1.gd
git commit -m "feat(core): add M1 combat tuning knobs to BalanceConfig"
```

---

## Task 7: DamageNumber floating text

**Files:**
- Create: `scripts/gameplay/damage_number.gd`
- Test: `tests/test_damage_number.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_damage_number.gd`:

```gdscript
## DamageNumber — floats up and dies after its TTL.
extends TestCase


func test_spawn_makes_it_alive_and_sets_text() -> void:
	var d := DamageNumber.new()
	d.spawn(Vector2(100, 100), 42, Color.YELLOW)
	assert_true(d.alive)
	assert_eq("42", d.text)
	d.free()


func test_floats_upward_over_time() -> void:
	var d := DamageNumber.new()
	d.spawn(Vector2(0, 100), 1, Color.YELLOW)
	d.tick(0.1)
	assert_true(d.position.y < 100.0, "should move up (-y)")
	d.free()


func test_dies_after_ttl() -> void:
	var d := DamageNumber.new()
	d.spawn(Vector2.ZERO, 1, Color.YELLOW)
	d.tick(10.0)
	assert_false(d.alive)
	d.free()
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `DamageNumber` unresolved.

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/damage_number.gd`:

```gdscript
## Pooled floating combat text. Node2D so it lives in the world; draws its own
## string in local space and fades over TTL. Reused via spawn() after death.
class_name DamageNumber
extends Node2D

const TTL: float = 0.5
const RISE_SPEED: float = 40.0   # px/s upward
const FONT_SIZE: int = 22

var alive: bool = false
var text: String = ""
var _color: Color = Color.YELLOW
var _life: float = 0.0


func spawn(at: Vector2, value: int, color: Color) -> void:
	position = at
	text = str(value)
	_color = color
	_life = 0.0
	alive = true
	visible = true
	queue_redraw()


func tick(delta: float) -> void:
	if not alive:
		return
	_life += delta
	position.y -= RISE_SPEED * delta
	if _life >= TTL:
		alive = false
		visible = false
	queue_redraw()


func _draw() -> void:
	if not alive:
		return
	var font: Font = ThemeDB.fallback_font
	var alpha: float = clampf(1.0 - _life / TTL, 0.0, 1.0)
	var col := Color(_color.r, _color.g, _color.b, alpha)
	draw_string(font, Vector2(-12, 0), text, HORIZONTAL_ALIGNMENT_CENTER, -1, FONT_SIZE, col)
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_damage_number` shows 3 PASS lines.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/damage_number.gd tests/test_damage_number.gd
git commit -m "feat(combat): add pooled floating DamageNumber"
```

---

## Task 8: Projectile

**Files:**
- Create: `scripts/gameplay/projectile.gd`
- Test: `tests/test_projectile.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_projectile.gd`:

```gdscript
## Projectile — travels along its velocity and expires after max life.
extends TestCase


func test_spawn_sets_velocity_toward_direction() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 100.0, 12, 6.0)
	p.tick(1.0)
	assert_true(p.position.x > 99.0, "should travel ~100px in +x")
	p.free()


func test_carries_damage_and_radius() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(0, 1), 50.0, 7, 5.0)
	assert_eq(7, p.damage)
	assert_eq(5.0, p.radius)
	p.free()


func test_expires_after_max_life() -> void:
	var p := Projectile.new()
	p.spawn(Vector2.ZERO, Vector2(1, 0), 10.0, 1, 6.0)
	p.tick(100.0)
	assert_false(p.alive)
	p.free()
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `Projectile` unresolved.

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/projectile.gd`:

```gdscript
## Pooled straight-line projectile. No homing in M1 — it flies toward the target
## position captured at fire time. The CombatArena resolves hits each tick.
class_name Projectile
extends Node2D

const MAX_LIFE: float = 3.0
const DRAW_COLOR: Color = Color(1.0, 0.89, 0.6)

var alive: bool = false
var damage: int = 0
var radius: float = 6.0
var _velocity: Vector2 = Vector2.ZERO
var _life: float = 0.0


func spawn(at: Vector2, direction: Vector2, speed: float, dmg: int, r: float) -> void:
	position = at
	_velocity = direction.normalized() * speed
	damage = dmg
	radius = r
	_life = 0.0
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


## Called by the arena when this projectile hits an enemy.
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

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_projectile` shows 3 PASS lines.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/projectile.gd tests/test_projectile.gd
git commit -m "feat(combat): add pooled Projectile entity"
```

---

## Task 9: Enemy

**Files:**
- Create: `scripts/gameplay/enemy.gd`
- Test: `tests/test_enemy.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_enemy.gd`:

```gdscript
## Enemy — marches toward a point, takes damage, contact-ticks on a timer.
extends TestCase


func _make() -> Enemy:
	var e := Enemy.new()
	# spawn(at, data, hp, contact_damage, speed_px, radius, contact_interval)
	e.spawn(Vector2(100, 0), null, 20, 3, 50.0, 14.0, 1.0)
	return e


func test_spawn_makes_it_alive_with_hp() -> void:
	var e := _make()
	assert_true(e.alive)
	assert_eq(20, e.hp)
	e.free()


func test_moves_toward_target_point() -> void:
	var e := _make()
	e.move_toward_point(Vector2.ZERO, 1.0)   # 50px/s for 1s = 50px closer
	assert_true(e.position.x < 100.0 and e.position.x >= 49.0)
	e.free()


func test_does_not_overshoot_target() -> void:
	var e := _make()
	e.move_toward_point(Vector2.ZERO, 100.0)   # would be 5000px; clamp to target
	assert_eq(Vector2.ZERO, e.position)
	e.free()


func test_take_damage_kills_when_lethal() -> void:
	var e := _make()
	var killed: bool = e.take_damage(25)
	assert_true(killed)
	assert_false(e.alive)
	e.free()


func test_take_damage_survives_when_not_lethal() -> void:
	var e := _make()
	assert_false(e.take_damage(5))
	assert_eq(15, e.hp)
	e.free()


func test_contact_timer_fires_once_per_interval() -> void:
	var e := _make()
	assert_false(e.update_contact_timer(0.5))
	assert_true(e.update_contact_timer(0.6))   # 1.1s total >= 1.0 interval
	e.free()
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `Enemy` unresolved.

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/enemy.gd`:

```gdscript
## Pooled swarm enemy. Walks straight at the arena center; deals contact damage
## on a per-enemy timer while overlapping the hero (overlap is checked by the
## arena). Reused via spawn() after death.
class_name Enemy
extends Node2D

const DRAW_COLOR: Color = Color(0.88, 0.35, 0.31)

var alive: bool = false
var hp: int = 0
var contact_damage: int = 0
var radius: float = 14.0
var source_data: EnemyData = null
var _speed_px: float = 0.0
var _contact_interval: float = 1.0
var _contact_accum: float = 0.0


func spawn(at: Vector2, data: EnemyData, hp_value: int, contact_dmg: int,
		speed_px: float, r: float, contact_interval: float) -> void:
	position = at
	source_data = data
	hp = hp_value
	contact_damage = contact_dmg
	_speed_px = speed_px
	radius = r
	_contact_interval = maxf(0.05, contact_interval)
	_contact_accum = 0.0
	alive = true
	visible = true
	queue_redraw()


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


## Apply `amount` damage. Returns true if this killed the enemy.
func take_damage(amount: int) -> bool:
	if not alive:
		return false
	hp = CombatMath.apply_damage(hp, amount)
	if hp <= 0:
		alive = false
		visible = false
		return true
	return false


## Advance the contact timer; returns true when a contact hit is due. Caller
## only calls this while the enemy overlaps the hero.
func update_contact_timer(delta: float) -> bool:
	_contact_accum += delta
	if _contact_accum >= _contact_interval:
		_contact_accum -= _contact_interval
		return true
	return false


func _draw() -> void:
	if not alive:
		return
	draw_circle(Vector2.ZERO, radius, DRAW_COLOR)
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_enemy` shows 6 PASS lines.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/enemy.gd tests/test_enemy.gd
git commit -m "feat(combat): add pooled Enemy entity"
```

---

## Task 10: Hero

**Files:**
- Create: `scripts/gameplay/hero.gd`
- Test: `tests/test_hero.gd`

- [ ] **Step 1: Write the failing test**

Create `tests/test_hero.gd`:

```gdscript
## Hero — stationary turret: fire timer, HP, death. take_damage emits on the bus.
extends TestCase

var _bus: Node
var _health_log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_health_log = []


func _make() -> Hero:
	var h := Hero.new()
	var cfg := BalanceConfig.new()
	cfg.m1_hero_max_hp = 30
	cfg.m1_hero_damage = 12
	cfg.m1_hero_fire_interval = 0.6
	cfg.m1_projectile_speed = 320.0
	cfg.m1_hero_radius = 18.0
	h.configure(cfg)
	return h


func test_configure_sets_full_hp() -> void:
	var h := _make()
	assert_eq(30, h.max_hp)
	assert_eq(30, h.current_hp)
	assert_true(h.alive)
	h.free()


func test_fire_timer_ready_after_interval() -> void:
	var h := _make()
	assert_false(h.update_fire_timer(0.5))
	assert_true(h.update_fire_timer(0.2))   # 0.7 >= 0.6
	h.free()


func test_take_damage_emits_health_changed() -> void:
	var h := _make()
	var cb := func(cur: int, mx: int) -> void: _health_log.append([cur, mx])
	_bus.player_health_changed.connect(cb)
	h.take_damage(10)
	_bus.player_health_changed.disconnect(cb)
	assert_eq([[20, 30]], _health_log)
	h.free()


func test_lethal_damage_kills_and_stops_firing() -> void:
	var h := _make()
	h.take_damage(999)
	assert_false(h.alive)
	assert_false(h.update_fire_timer(100.0), "dead hero never fires")
	h.free()
```

- [ ] **Step 2: Run test to verify it fails**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: FAIL — `Hero` unresolved.

- [ ] **Step 3: Write minimal implementation**

Create `scripts/gameplay/hero.gd`:

```gdscript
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
```

- [ ] **Step 4: Run test to verify it passes**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: PASS — `test_hero` shows 4 PASS lines.

- [ ] **Step 5: Commit**

```bash
git add scripts/gameplay/hero.gd tests/test_hero.gd
git commit -m "feat(combat): add stationary ranged Hero"
```

---

## Task 11: CombatArena orchestrator

**Files:**
- Create: `scripts/gameplay/combat_arena.gd`

> No standalone unit test: the arena needs a live scene tree (it `add_child`s pooled entities) and is fully exercised by `tests/integration_combat.gd` (Task 16), which drives both the win and lose paths deterministically. This is the project's established pattern (cf. `integration_scene_flow.gd` for M0 scene plumbing).

- [ ] **Step 1: Write the arena**

Create `scripts/gameplay/combat_arena.gd`:

```gdscript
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
```

- [ ] **Step 2: Verify it parses**

Run: `godot --headless --path . --check-only scripts/gameplay/combat_arena.gd`
Expected: no parse errors printed; exit 0. (Full behavior is verified in Task 16.)

- [ ] **Step 3: Commit**

```bash
git add scripts/gameplay/combat_arena.gd
git commit -m "feat(combat): add CombatArena tick-based fight orchestrator"
```

---

## Task 12: Combat HUD

**Files:**
- Create: `scripts/ui/combat_hud.gd`

> HUD is visual; verified in-editor (Task 17) and via the integration run. Built from a layout dictionary so each element is independently positioned/scaled/faded — the forward-compat hook for the deferred customizable-HUD feature (spec §8 / §18). Emits `nova_pressed` for the run controller to forward to the arena.

- [ ] **Step 1: Write the HUD**

Create `scripts/ui/combat_hud.gd`:

```gdscript
## Combat HUD (M1). A CanvasLayer that subscribes to EventBus and renders HP,
## wave progress, a gold ticker, an enemies-left pill, and the Nova button.
##
## Each element's position/scale/opacity comes from LAYOUT so a later
## customizable-HUD pass (spec §18) is "feed a different dictionary", not a
## rewrite. M1 ships this one default layout.
class_name CombatHud
extends CanvasLayer

signal nova_pressed

## Per-element layout. anchor is a Control preset; offset is from that anchor.
const LAYOUT: Dictionary = {
	"hp":       {"offset": Vector2(24, 20),   "scale": 1.0, "opacity": 1.0},
	"wave":     {"offset": Vector2(0, 18),    "scale": 1.0, "opacity": 1.0},
	"gold":     {"offset": Vector2(-24, 20),  "scale": 1.0, "opacity": 1.0},
	"enemies":  {"offset": Vector2(24, 64),   "scale": 1.0, "opacity": 1.0},
	"nova":     {"offset": Vector2(0, -150),  "scale": 1.0, "opacity": 1.0},
}

var _hp_label: Label
var _wave_label: Label
var _gold_label: Label
var _enemies_label: Label
var _nova_button: Button

var _nova_cooldown: float = 6.0
var _nova_ready_at: float = 0.0
var _elapsed: float = 0.0
var _total_waves: int = 1


func setup(cfg: BalanceConfig, total_waves: int) -> void:
	_nova_cooldown = cfg.m1_nova_cooldown
	_total_waves = total_waves


func _ready() -> void:
	_hp_label = _make_label("hp", Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)
	_wave_label = _make_label("wave", Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	_gold_label = _make_label("gold", Control.PRESET_TOP_RIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	_enemies_label = _make_label("enemies", Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)

	_nova_button = Button.new()
	_nova_button.text = "NOVA"
	_nova_button.custom_minimum_size = Vector2(180, 96)
	_apply_layout(_nova_button, "nova", Control.PRESET_CENTER_BOTTOM)
	_nova_button.pressed.connect(func() -> void: _on_nova_pressed())
	add_child(_nova_button)

	# Initial text + subscriptions.
	_hp_label.text = "HP --/--"
	_gold_label.text = "Gold 0"
	_enemies_label.text = ""
	_wave_label.text = ""

	EventBus.player_health_changed.connect(_on_health)
	EventBus.wave_started.connect(_on_wave_started)
	EventBus.wave_cleared.connect(_on_wave_cleared)
	EventBus.currency_changed.connect(_on_currency)

	# Seed gold from the wallet's current balance.
	_on_currency(Enums.CurrencyType.GOLD, 0, CurrencyWallet.get_balance(Enums.CurrencyType.GOLD))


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


func _on_nova_pressed() -> void:
	if _elapsed < _nova_ready_at:
		return
	_nova_ready_at = _elapsed + _nova_cooldown
	nova_pressed.emit()


func _on_health(current: int, maximum: int) -> void:
	_hp_label.text = "HP %d/%d" % [current, maximum]


func _on_wave_started(wave_number: int, total_waves: int) -> void:
	_total_waves = total_waves
	_wave_label.text = "Wave %d/%d" % [wave_number, total_waves]


func _on_wave_cleared(_wave_number: int) -> void:
	pass


func _on_currency(type: int, _old_value: int, new_value: int) -> void:
	if type == Enums.CurrencyType.GOLD:
		_gold_label.text = "Gold %d" % new_value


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

- [ ] **Step 2: Verify it parses**

Run: `godot --headless --path . --check-only scripts/ui/combat_hud.gd`
Expected: no parse errors; exit 0.

- [ ] **Step 3: Commit**

```bash
git add scripts/ui/combat_hud.gd
git commit -m "feat(ui): add combat HUD with HP/wave/gold/Nova, layout-dict driven"
```

---

## Task 13: Run controller + result overlay

**Files:**
- Create: `scripts/gameplay/run_controller.gd`
- Delete: `scripts/ui/run_scene_controller.gd`

- [ ] **Step 1: Write the run controller**

Create `scripts/gameplay/run_controller.gd`:

```gdscript
## Root of run.tscn. Builds the CombatArena + HUD, wires Nova, drives the fight
## via _physics_process, and on finish shows a tap-to-continue result overlay
## that routes back to the MainMenu through SceneRouter.
extends Node2D

const MAIN_MENU_SCENE_PATH: String = "res://scenes/main_menu.tscn"
const ENEMY_DATA_PATH: String = "res://assets/data/enemies/enemy_example.tres"

var _arena: CombatArena
var _hud: CombatHud
var _finished: bool = false


func _ready() -> void:
	var cfg: BalanceConfig = Balance.config
	cfg.m1_validate()

	var enemy_data: EnemyData = load(ENEMY_DATA_PATH) as EnemyData
	var play_rect: Rect2 = _play_rect()

	_arena = CombatArena.new()
	add_child(_arena)
	_arena.configure(cfg, enemy_data, play_rect)
	_arena.arena_finished.connect(_on_arena_finished)

	_hud = CombatHud.new()
	_hud.setup(cfg, cfg.m1_wave_count)
	add_child(_hud)
	_hud.nova_pressed.connect(func() -> void: _arena.nova())

	_arena.start()


func _physics_process(delta: float) -> void:
	if _finished or _arena == null:
		return
	_arena.tick(delta)
	_hud.update_enemies_left(_arena.alive_enemy_count())


func _play_rect() -> Rect2:
	# Full viewport minus top HUD band and bottom button band.
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var top_band: float = 110.0
	var bottom_band: float = 220.0
	return Rect2(Vector2(0, top_band), Vector2(vp.x, vp.y - top_band - bottom_band))


func _on_arena_finished(player_won: bool) -> void:
	_finished = true
	_show_result(player_won)


func _show_result(player_won: bool) -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)

	var label := Label.new()
	label.text = "Floor Cleared" if player_won else "Defeated"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 64)
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(label)

	var button := Button.new()
	button.text = "Tap to continue"
	button.custom_minimum_size = Vector2(360, 96)
	button.set_anchors_preset(Control.PRESET_CENTER)
	button.position += Vector2(-180, 120)
	button.pressed.connect(_on_continue)
	layer.add_child(button)


func _on_continue() -> void:
	EventBus.scene_transition_requested.emit(MAIN_MENU_SCENE_PATH)
```

- [ ] **Step 2: Delete the old placeholder controller**

```bash
git rm scripts/ui/run_scene_controller.gd
```

(If a `scripts/ui/run_scene_controller.gd.uid` exists, `git rm` it too.)

- [ ] **Step 3: Verify it parses**

Run: `godot --headless --path . --check-only scripts/gameplay/run_controller.gd`
Expected: no parse errors; exit 0.

- [ ] **Step 4: Commit**

```bash
git add scripts/gameplay/run_controller.gd
git commit -m "feat(gameplay): add run controller (arena + HUD + result overlay)"
```

---

## Task 14: Rebuild run.tscn

**Files:**
- Modify: `scenes/run.tscn`

- [ ] **Step 1: Replace the scene contents**

Overwrite `scenes/run.tscn` with (keep the same `uid` so existing references resolve):

```
[gd_scene load_steps=2 format=3 uid="uid://c3r0u0n0s0c0e0n0e0s0h0"]

[ext_resource type="Script" path="res://scripts/gameplay/run_controller.gd" id="1_run"]

[node name="Run" type="Node2D"]
script = ExtResource("1_run")
```

- [ ] **Step 2: Verify the project still parses and boots headless**

Run: `godot --headless --path . --quit-after 5`
Expected: boots, no errors referencing `run.tscn` or `run_scene_controller.gd`. (It loads `bootstrap.tscn`, the main scene.)

- [ ] **Step 3: Commit**

```bash
git add scenes/run.tscn
git commit -m "feat(gameplay): rebuild run.tscn as Node2D combat scene"
```

---

## Task 15: Update the M0 scene-flow integration test

**Files:**
- Modify: `tests/integration_scene_flow.gd`

> The Run scene no longer has an "End Run" button (combat replaces it), so the old steps 3–5 can't run. This test now verifies boot plumbing up to Run + `run_started`; the Run→MainMenu return is owned by `integration_combat.gd` (Task 16).

- [ ] **Step 1: Replace steps 3–5 and the expected-events list**

In `tests/integration_scene_flow.gd`, change the `match _step:` block so that after reaching Run it confirms `run_started` fired and a Nova `Button` exists, then finishes. Replace the `case 2:` / `case 3:` / `case 4:` / `case 5:` arms with:

```gdscript
		2:
			# Wait for MainMenu → Run.
			var current: Node = current_scene
			if current != null and current.scene_file_path == RUN_PATH:
				_advance("MainMenu → Run reached")
		3:
			# Combat scene builds its HUD on _ready; confirm the Nova button shows up
			# and that run_started fired. Then we're done — combat itself is covered
			# by integration_combat.gd.
			var button: Button = _find_button(current_scene)
			if button == null:
				return false   # HUD not built yet
			if not _events.has("run_started"):
				_fail("run_started did not fire on entering Run")
				_finish()
				return true
			_advance("Run combat HUD present + run_started fired")
		4:
			_finish()
			return true
```

- [ ] **Step 2: Update `_finish` expected events**

In `tests/integration_scene_flow.gd`, replace the `expected_first` array in `_finish()` with:

```gdscript
	var expected_first: Array[String] = [
		"game_booted",
		"transition:" + MAIN_MENU_PATH,
		"transition:" + RUN_PATH,
		"run_started",
	]
```

- [ ] **Step 3: Run the integration smoke**

Run: `godot --headless --path . --script tests/integration_scene_flow.gd`
Expected: prints `STEP 0..3`, an event log including `run_started`, then `Integration smoke OK.` and exit 0.

- [ ] **Step 4: Commit**

```bash
git add tests/integration_scene_flow.gd
git commit -m "test(scene): update scene-flow smoke for the M1 combat Run scene"
```

---

## Task 16: Combat integration test (win + lose)

**Files:**
- Create: `tests/integration_combat.gd`

> Drives the `CombatArena` directly with injected `BalanceConfig`s so both paths are deterministic regardless of shipped tuning. Phase A: an overpowered hero clears all waves → `run_ended(false)` + gold credited. Phase B: a glass hero with fast lethal enemies → `run_ended(true)`.

- [ ] **Step 1: Write the integration script**

Create `tests/integration_combat.gd`:

```gdscript
## Headless combat integration. Verifies the win path (clear 5 waves) and the
## lose path (hero dies), each with an injected config so the result is
## deterministic. Exits non-zero on any failure.
##
## Run with:  godot --headless --path . --script tests/integration_combat.gd
extends SceneTree

enum Phase { SETUP_WIN, RUN_WIN, SETUP_LOSE, RUN_LOSE, DONE }

const TICK: float = 0.1
const MAX_TICKS: int = 6000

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

	_arena = CombatArena.new()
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
	c.m1_projectile_speed = 100000.0   # effectively instant hit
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
```

- [ ] **Step 2: Run the win+lose integration**

Run: `godot --headless --path . --script tests/integration_combat.gd`
Expected: a series of `ok ...` lines, then `Combat integration OK.` and exit 0.

If the win phase hits `MAX_TICKS` without finishing, the gold/`run_ended` asserts fail loudly — investigate (likely the projectile never overlaps because `m1_projectile_speed * TICK` skips past the enemy radius in one tick; the `_win_config` uses an effectively-instant speed and a 0.1s tick so the projectile spawns on the hero and reaches the enemy within a couple ticks — if it regresses, lower `m1_projectile_speed` so a projectile lands inside the enemy radius on some tick).

- [ ] **Step 3: Commit**

```bash
git add tests/integration_combat.gd
git commit -m "test(combat): add headless win+lose combat integration"
```

---

## Task 17: Full verification, editor smoke, docs

**Files:**
- Modify: `docs/m0-status.md`, `docs/session-notes.md`

- [ ] **Step 1: Run the whole unit suite**

Run: `godot --headless --path . tests/test_runner.tscn`
Expected: `Failures: 0`, exit 0. New suites visible: `test_combat_math`, `test_targeting`, `test_wave_table`, `test_wave_spawner`, `test_combat_signals`, `test_balance_config_m1`, `test_damage_number`, `test_projectile`, `test_enemy`, `test_hero`. All M0 suites still pass.

- [ ] **Step 2: Run both integration scripts**

```bash
godot --headless --path . --script tests/integration_scene_flow.gd   # expect exit 0
godot --headless --path . --script tests/integration_combat.gd        # expect exit 0
```

- [ ] **Step 3: Confirm the existing .tres + boot still verify**

```bash
godot --headless --path . --script tests/verify_tres.gd               # all .tres OK
godot --headless --path . --script tests/integration_save_roundtrip.gd -- write
godot --headless --path . --script tests/integration_save_roundtrip.gd -- read
```
Expected: all exit 0 (M0 regressions caught here).

- [ ] **Step 4: In-editor smoke (human, not headless)**

Open the project in Godot, press F5 (runs `bootstrap.tscn`):
- Bootstrap → MainMenu → press **Start Run** → combat scene: hero centred, enemies spawn from the edges and close in, projectiles fly out, damage numbers pop, HP bar (top-left), Wave x/5 (top-centre), Gold ticker (top-right), Nova button (bottom-centre).
- Tap **Nova** → all enemies take a hit, button shows a cooldown countdown.
- Clear all 5 waves → "Floor Cleared" overlay → tap → MainMenu. Then start again, let the hero die → "Defeated" → tap → MainMenu.
- No errors in the Output/Debugger panels.

(If the shipped first-pass numbers make the fight unwinnable/unloseable for a human, nudge the `m1_*` knobs in `BalanceConfig` / `balance_config.tres` — this is the spec §16 tuning pass. The integration test does not depend on these values.)

- [ ] **Step 5: Update docs**

Append to `docs/session-notes.md` a new `## 2026-06-08 — M1 combat prototype` section summarising: centered-arena auto-battler, tick-based deterministic sim with manual circle collision, the pure helpers, the win/lose integration coverage, and the on-device test still pending. Append to `docs/m0-status.md` "Recommended next step" a pointer that M1 combat has landed and M2 (floor/boss/choice-cards) is next.

- [ ] **Step 6: Confirm git is clean**

Run: `git status`
Expected: clean (no `.godot/`, `builds/`, or `.uid` churn leaking past `.gitignore`).

- [ ] **Step 7: Commit docs**

```bash
git add docs/session-notes.md docs/m0-status.md
git commit -m "docs(m1): record combat prototype landing + next steps"
```

---

## Self-review notes (author)

- **Spec coverage:** perspective/archetype/abilities (Tasks 7–13), tick architecture + pure helpers (Tasks 1–4, 11), HUD = Option A + gold ticker (Task 12), 3 EventBus signals (Task 5), BalanceConfig knobs (Task 6), no-save-change (no save tasks; integration only swaps test roots), headless test plan (Tasks 1–10, 16), exit criteria win+lose→menu (Tasks 13, 16), forward-compat customizable-HUD hook (Task 12 LAYOUT). All spec sections map to a task.
- **Refinement vs spec:** collision is manual circle-distance (not Area2D) and entities are pure-script `Node2D` drawn via `_draw()` rather than packed scenes — both called out in the plan header + Design notes; behaviour matches the spec, testability improves.
- **Type consistency:** `alive`/`radius`/`position` duck-typed by `Targeting` and present on `Enemy`/`Projectile`/`Hero`; `take_damage` returns bool on `Enemy`, void on `Hero` (intentional — hero death is checked via `alive`); `tick(delta)` on `Projectile`/`DamageNumber`/`CombatArena`; `update_fire_timer`/`update_contact_timer` return bool; `EnemyData` fields used (`base_hp`, `base_damage`, `move_speed`, `gold_reward`) match `scripts/data/enemy_data.gd`.
```
