# M1 — Combat Prototype — Design Spec

- **Date:** 2026-06-08
- **Milestone:** M1 (Combat prototype) — follows verified M0 Foundations
- **Status:** Approved design, pre-implementation
- **Engine:** Godot 4.6.2 stable, GDScript, Compatibility renderer (per M0)
- **Plan reference:** `shadowheld-framework-and-build-plan.md` §3.1 (combat model), §7 (milestones), §9 (testing)

## 1. Goal & exit criteria

Turn the verified-but-empty M0 skeleton into a playable combat loop. The milestone's
exit bar (plan §7): **"one class clears 5 waves, dies, returns to menu."**

Concretely, M1 is done when:

1. Entering the Run scene starts a fight: a hero auto-attacks and enemies spawn in waves.
2. Clearing all 5 waves → a "Floor Cleared" result → back to MainMenu.
3. Letting the hero die → a "Defeated" result → back to MainMenu.
4. Gold earned from kills persists (via the existing M0 wallet + save).
5. The whole loop is covered by headless tests that run on Fedora with no device attached.

"Ugly is fine" (plan §12, Day 8–10): placeholder shapes, no art/audio/VFX.

## 2. Decisions locked during brainstorming

| Decision | Choice | Rationale |
|---|---|---|
| Combat perspective | **Centered arena** (horde/survivor) | Most "watchable" framing for an idle/auto-battler; swarm density is the threat. Diverges from the plan's side-scrolling default. |
| Hero archetype | **Stationary ranged turret** | Best fit for a pinned-center hero; simplest code; a stationary melee hero in a closing ring just gets mobbed. |
| Interactivity | **Auto-attack + one manual active ability** ("Nova") | Proves the "player triggers actives" pillar (§3.1) without building all 3 HUD slots; keeps the prototype from being a screensaver. |
| Code structure | **Hybrid (Approach 3)** | Idiomatic Godot nodes for the playable prototype, but numeric rules extracted into pure, headlessly-tested helpers. Matches M0's test culture and sets up the M3 balance sim. |
| HUD layout | **Top status bars + center Nova button, plus a top-right gold ticker** | Keeps HUD out of the play field, either-thumb friendly, retains the "coins go up" feedback. |

## 3. Architecture

The placeholder `scripts/ui/run_scene_controller.gd` is replaced. `scenes/run.tscn` becomes
the real combat scene: a `Node2D` world for entities + a `CanvasLayer` for HUD.

```
Run (Node2D)                  scripts/gameplay/run_controller.gd   (replaces run_scene_controller.gd)
├─ Arena (Node2D)             scripts/gameplay/combat_arena.gd     ← owns the fight, holds pools
│  ├─ Hero (Node2D)           scripts/gameplay/hero.gd             ← pinned at arena center
│  ├─ EnemyContainer (Node2D)        (pooled Enemy instances)
│  ├─ ProjectileContainer (Node2D)   (pooled Projectile instances)
│  ├─ FxContainer (Node2D)           (pooled floating DamageNumber labels)
│  └─ WaveSpawner (Node)      scripts/gameplay/wave_spawner.gd     ← drips enemies per wave
└─ HUD (CanvasLayer)          scripts/ui/combat_hud.gd
```

**The Approach-3 split — where logic lives.** Nodes do rendering, movement, and collision.
The *numbers* live in pure, headlessly-testable helpers under `scripts/gameplay/combat/`:

- `wave_table.gd` — pure. Given `wave_index`, an `EnemyData` baseline, and `BalanceConfig`
  growth knobs → returns `{ count: int, hp: int, damage: int }` for that wave.
- `targeting.gd` — pure. Given a source position and a list of live enemies → returns the
  nearest one (or null). No engine state.
- `combat_math.gd` — pure/static. Apply damage to a hp value (clamp at 0), detect lethal.

These helpers never touch the scene tree, so the test runner can call them directly.

## 4. Combat entities

All entities are placeholder shapes (ColorRect / simple draw); art is M5/M7.

### 4.1 Hero (`hero.gd`, Node2D, fixed at arena center)
- State: `max_hp`, `current_hp`, `damage`, `fire_interval`, `projectile_speed` (seeded from `BalanceConfig`).
- Fire loop: every `fire_interval` seconds, ask `targeting.gd` for the nearest live enemy; if one
  exists, spawn a pooled Projectile aimed at that enemy's current position. **No attack-range gate in
  M1** — targeting considers every live enemy in the arena (the field is small enough that range
  limiting adds nothing yet; a range stat is an M3 gear/talent concern).
- Takes contact damage: an `Area2D` on the hero detects overlapping enemies; each enemy applies its
  contact damage on its own tick (see 4.2). On HP change → `EventBus.player_health_changed.emit(current, max)`.
- Death: `current_hp <= 0` → hero stops firing → `Arena` ends the run as a loss.

### 4.2 Enemy (`enemy.gd`, Area2D, pooled)
- Spawned by `WaveSpawner` at a random point on the arena edge ring; walks straight toward the
  hero (arena center) at `move_speed` (from `EnemyData`). The **arena bounds / spawn ring are derived
  from the play-field rect** — the viewport minus the top HUD band and bottom button band — so the
  ring scales with whatever portrait resolution the device reports.
- State: `hp`, `contact_damage`, `move_speed`, plus a reference to the source `EnemyData` resource.
- Contact: while overlapping the hero, deals `contact_damage` every `m1_enemy_contact_interval`
  seconds (a per-enemy timer), spawning a red damage number on the hero.
- Death: `hp <= 0` → emit the **existing** `EventBus.enemy_killed(enemy_data, wave_number)` (gold
  auto-credits via `CurrencyWallet`) → return to pool → notify `Arena` (wave-clear bookkeeping).

### 4.3 Projectile (`projectile.gd`, Area2D, pooled)
- Fired toward the captured target position at `projectile_speed`; straight-line (no homing) for M1.
- On first overlap with a live enemy: apply hero `damage` via `combat_math` → spawn a yellow damage
  number → return to pool.
- Despawns on leaving the arena bounds or after a max lifetime, whichever first (pool safety).

### 4.4 Damage numbers (`damage_number.gd`, Label, pooled)
- Pooled labels that pop at the hit point, rise a few px, and fade over ~0.5s, then return to pool.
- Yellow for hero→enemy, red for enemy→hero.

### 4.5 Pooling
- `EnemyContainer`, `ProjectileContainer`, `FxContainer` each own a simple free-list pool. Spawning
  reuses a dead instance when available; only allocates when the pool is empty. Avoids per-frame GC
  churn at high enemy counts on mobile. Pool implementation is a small shared helper or inline per
  container — the planner picks the lightest option; this is an implementation detail, not a contract.

## 5. Wave system & scaling

- **5 waves** (`m1_wave_count`). `WaveSpawner` drips one enemy every `m1_spawn_interval` seconds until
  the wave's `count` is reached.
- A wave is **cleared** when every spawned enemy is dead AND the spawn quota is exhausted.
- On clear → `EventBus.wave_cleared.emit(wave)` → wait `m1_inter_wave_delay` → start next wave with
  `EventBus.wave_started.emit(next_wave, total)`.
- Scaling comes from `wave_table.gd` (pure), seeded by the `EnemyData` baseline × `BalanceConfig` curve:
  - `count = m1_base_enemy_count + (wave - 1) * m1_enemy_count_step` → first-pass `6, 9, 12, 15, 18`
  - `hp = round(EnemyData.base_hp * m1_enemy_hp_growth^(wave - 1))` → monotonically increasing
  - `damage = EnemyData.base_damage` (flat for M1; curve hook exists for later)
- After wave 5 clears → **victory** (see §7).

## 6. Active ability — "Nova"

- One ability. Tapping the HUD Nova button deals `m1_nova_damage` to **all** live enemies at once,
  then enters cooldown for `m1_nova_cooldown` seconds.
- The button shows a radial cooldown sweep and is disabled until ready. Cooldown is **HUD-local
  state** — no EventBus signal required. The HUD calls a method on `Arena`/`Hero` to apply the nuke.
- Fantasy beat: "the swarm is overwhelming me — nuke it."

## 7. Run lifecycle & end states

- On Run scene enter: `run_controller` emits the existing `EventBus.run_started`, builds the Arena +
  HUD, and starts wave 1.
- **Both end states return to MainMenu** (exit criteria):
  - Hero dies → `EventBus.run_ended.emit(true)` → result overlay "Defeated".
  - Wave 5 cleared → `EventBus.run_ended.emit(false)` → result overlay "Floor Cleared".
- The result overlay is a tap-to-continue panel → `EventBus.scene_transition_requested.emit(MAIN_MENU_SCENE_PATH)`
  (SceneRouter performs the load — the one owner of scene changes, per M0).

## 8. HUD layout (final)

`combat_hud.gd` builds a `CanvasLayer` HUD (programmatic, matching M0's UI style):

- **Top-left:** HP bar + text (`current / max`), driven by `player_health_changed`.
- **Top-center:** "Wave N/5" label + a 5-pip wave tracker, driven by `wave_started` / `wave_cleared`.
- **Top-right:** gold ticker, driven by the existing `currency_changed` signal.
- **Mid-field (optional):** small "N left" enemies-remaining pill.
- **Bottom-center:** large Nova button with radial cooldown sweep (either-thumb reachable).

**Forward-compatibility (build for it, don't build it).** Construct each HUD element (HP bar, wave
tracker, gold ticker, enemies-left pill, Nova button) as an independent, individually-addressable
node that reads its position/anchor, scale, and `modulate` (opacity) from a small layout dictionary
rather than from literals scattered through the build code. M1 ships a single hardcoded default
layout — but this structuring means the deferred **customizable HUD** feature (§18) later becomes
"feed a different dictionary + attach drag handles," not a HUD rewrite. This is a ~zero-cost
structural choice for M1; it is **not** the feature itself, which stays out of scope (§15).

## 9. EventBus changes

Reused (no change): `enemy_killed`, `run_started`, `run_ended(died)`, `scene_transition_requested`,
`currency_changed`.

Added (three signals, in `scripts/core/event_bus.gd`):

```gdscript
signal wave_started(wave_number: int, total_waves: int)
signal wave_cleared(wave_number: int)
signal player_health_changed(current: int, max: int)
```

## 10. BalanceConfig changes (additive)

New `# -------- M1 combat --------` block in `scripts/core/balance_config.gd` and the authored
`assets/config/balance_config.tres`. Fields are additive (the file's documented rule). First-pass,
all tunable:

| Field | Default | Meaning |
|---|---|---|
| `m1_hero_max_hp` | 100 | Hero starting/max HP |
| `m1_hero_damage` | 12 | Per-projectile damage |
| `m1_hero_fire_interval` | 0.6 | Seconds between shots |
| `m1_projectile_speed` | 320 | px/s |
| `m1_nova_damage` | 40 | Damage to all enemies on Nova |
| `m1_nova_cooldown` | 6.0 | Seconds |
| `m1_enemy_hp_growth` | 1.35 | Per-wave HP multiplier |
| `m1_enemy_contact_interval` | 1.0 | Seconds between an enemy's contact hits |
| `m1_wave_count` | 5 | Waves to clear |
| `m1_base_enemy_count` | 6 | Enemies in wave 1 |
| `m1_enemy_count_step` | 3 | Added enemies per subsequent wave |
| `m1_spawn_interval` | 0.5 | Seconds between spawns within a wave |
| `m1_inter_wave_delay` | 1.5 | Pause between waves |

`_validate()` gains clamps for the new fields (mirroring the existing pattern).

## 11. EnemyData usage & content

- M1 ships **one** enemy archetype, reusing the existing authored `assets/data/**/*.tres` example
  (its `base_hp`, `base_damage`, `move_speed`, `gold_reward` feed the wave table and spawns).
- No new enemy types. Multiple archetypes are M5 content.

## 12. Save impact

**None.** Gold credited on kill flows through the existing `CurrencyWallet` → `SaveData` → existing
dual-slot save. No new persisted fields, **no v1→v2 migration**. Mid-run resume is explicitly not an
M1 concern.

## 13. Testing strategy

Pure helpers via the existing custom headless runner (`tests/test_runner.tscn`):

- `tests/test_wave_table.gd` — counts `6/9/12/15/18`; HP curve strictly increasing; spot-check wave-5 values.
- `tests/test_targeting.gd` — nearest pick among several positions; empty-list returns null safely.
- `tests/test_combat_math.gd` — damage reduces HP; clamps at 0; lethal detection at exactly 0.

New headless integration script (the automated proxy for the exit criteria, no device needed):

- `tests/integration_combat.gd`:
  - **Win path:** instantiate Arena, fast-forward simulated time; assert enemies spawn, hero kills
    them, `enemy_killed` fires and gold rises, all 5 waves clear, `run_ended(false)` fires.
  - **Loss path:** buff enemies / zero hero damage; assert hero HP reaches 0 and `run_ended(true)` fires.

Follows M0's precedent (`tests/integration_scene_flow.gd`, `tests/integration_save_roundtrip.gd`).

## 14. File manifest

**New:**
- `scripts/gameplay/run_controller.gd`
- `scripts/gameplay/combat_arena.gd`
- `scripts/gameplay/hero.gd`
- `scripts/gameplay/enemy.gd`
- `scripts/gameplay/projectile.gd`
- `scripts/gameplay/damage_number.gd`
- `scripts/gameplay/wave_spawner.gd`
- `scripts/gameplay/combat/wave_table.gd`
- `scripts/gameplay/combat/targeting.gd`
- `scripts/gameplay/combat/combat_math.gd`
- `scripts/ui/combat_hud.gd`
- `tests/test_wave_table.gd`, `tests/test_targeting.gd`, `tests/test_combat_math.gd`
- `tests/integration_combat.gd`
- Possibly small `.tscn` scenes for Hero/Enemy/Projectile if the planner prefers packed scenes over
  pure-script instancing (planner's call; either is consistent with M0).

**Changed:**
- `scenes/run.tscn` — rebuilt as the combat scene root.
- `scripts/core/event_bus.gd` — +3 signals.
- `scripts/core/balance_config.gd` + `assets/config/balance_config.tres` — +M1 combat block.
- `scripts/ui/run_scene_controller.gd` — removed/replaced by `run_controller.gd`.
- `tests/test_runner.gd` (or its suite list) — register the new suites.
- `docs/m0-status.md` / `docs/session-notes.md` — append an M1 section on completion.

## 15. Out of scope (YAGNI for M1)

- Boss, in-run choice cards, floor modifiers → M2
- Multiple enemy types, real art/animation/VFX, sound → M5/M7
- Class identity & signature mechanics (M1 hero is a generic ranged stand-in) → M5
- Targeting-priority toggle (nearest only), retreat, 50%-gold-on-death economy → M2
- Gear / talents / essence → M3; idle/offline → M4
- Save-schema change / mid-run resume
- More than one active ability
- Customizable / movable HUD (drag-place elements, per-element scale & opacity, left/right-handed
  presets) → M7 (see §18); M1 only builds the forward-compat structuring described in §8
- On-device test (stays the same pending item as M0; M1 verified headless + in-editor)

## 16. First-pass tuning — known unknowns

All combat constants in §10 are first-pass guesses to make the loop *function*, not to make it
*feel balanced*. Expect a tuning pass once the loop runs (and a proper balance sim in M3). The win
path must be *clearable* and the loss path *reachable* with default numbers; exact pacing is not an
M1 acceptance criterion.

## 17. Exit-criteria traceability

| Exit criterion | Satisfied by |
|---|---|
| Hero auto-attacks | §4.1 fire loop |
| Enemies spawn in waves | §5 WaveSpawner + wave_table |
| Damage numbers | §4.4 |
| Clears 5 waves → menu | §5 victory + §7 |
| Dies → menu | §4.1 death + §7 |
| (Verifiable without a device) | §13 `integration_combat.gd` |

## 18. Deferred feature note — customizable HUD (target: M7)

Captured here so it survives this spec being archived; also mirrored in
`shadowheld-framework-and-build-plan.md` next to the M7 milestone.

- **What.** Let players reposition HUD elements by dragging them anywhere on screen, with per-element
  **scale** and **opacity** sliders, **reset-to-default**, and ideally **left/right-handed presets**.
- **Why.** Comfort and accessibility — right- vs left-handed thumb reach, larger/smaller targets for
  motor or low-vision needs, and plain personal preference. An auto-battler is half-watched and
  one-thumb-operated, so reach ergonomics carry more weight here than in most genres.
- **Scope when built.** An edit/customize mode (settings entry or long-press) exposing per-element
  drag handles + scale slider + opacity slider, snapping/safe-area guides, handedness presets, reset,
  and **persistence of the chosen layout in `SaveData`** (new save field → `CURRENT_SCHEMA_VERSION`
  bump + migrator entry + test, per `CONTRIBUTING.md`).
- **Where it fits.** **M7** (Polish + balance → UI polish + accessibility). Not M1–M6.
- **M1 enabler.** Only the §8 forward-compatibility structuring (independent, dictionary-positioned
  HUD elements with their own scale/opacity). No other M1 work; the feature itself is out of scope (§15).
