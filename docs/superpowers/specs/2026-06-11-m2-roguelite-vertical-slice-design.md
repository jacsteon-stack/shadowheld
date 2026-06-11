# M2 — Roguelite Vertical Slice — Design Spec

- **Date:** 2026-06-11
- **Milestone:** M2 (Roguelite vertical slice) — follows verified+merged M1 Combat Prototype
- **Status:** Approved design, pre-implementation
- **Engine:** Godot 4.6.3 stable, GDScript, Compatibility renderer (per M0/M1)
- **Plan reference:** `shadowheld-framework-and-build-plan.md` §2.1 (active loop), §3.2 (run structure), §3.9 (currencies), §7 (milestones), §9 (testing)
- **Builds on:** M1 spec `docs/superpowers/specs/2026-06-08-m1-combat-prototype-design.md` (centered-arena tick-sim, pooled entities, pure combat helpers, `LAYOUT`-dict HUD)

## 1. Goal & exit criteria

Turn the single-fight M1 arena into a **roguelite run loop**. The milestone's exit bar (plan §7):
**"Playable loop: enter → clear 10 waves → boss → die → reward."**

Concretely, M2 is done when:

1. Entering the Run scene starts **floor 1**: 10 waves of **mixed enemy archetypes**, scaled by floor and by 1–2 rolled **floor modifiers**.
2. After **wave 5** and after **wave 10**, the player **picks 1 of 3 upgrade cards**; the pick measurably changes the hero for the rest of the run.
3. **Wave 10 is a boss** with a telegraphed **Summon** mechanic (periodically spawns adds).
4. Clearing the boss → **Continue** (next floor, harder) **or Retreat** (end run).
5. Gold earned during a run accumulates in an at-risk **run pool**; **Retreat banks 100%**, **Death banks 50%**, into the persistent `CurrencyWallet`.
6. Death and Retreat both end the run → a **reward summary** (banked gold + floor reached) → MainMenu.
7. The whole loop — floor generation, cards, modifiers, boss, banking — is covered by **headless tests** that run on Fedora with no device attached.

"Ugly is fine" still holds: placeholder shapes, no art/audio/VFX (M5/M7).

## 2. Decisions locked during brainstorming

| Decision | Choice | Rationale |
|---|---|---|
| In-run upgrades | **Choice cards only** (1 of 3, after waves 5 & 10) | Cleanest path to "meaningful runs" (§P2). No gold shop in M2 — gold has no in-run sink yet; the shop waits until there's something worth buying. |
| Boss | **One signature mechanic — Summon** (big single enemy + telegraphed add-spawns) | Feels like a boss, reuses the enemy pool, and makes **Nova timing a real decision** (clear adds vs. save for the boss) — the right mechanic for a stationary turret whose only active is Nova. |
| Floor flow | **Continue-or-retreat, endless floors** | Exercises the core roguelite risk/reward decision and the "no ceiling" pillar (§P5) using the same loop, scaled per floor. |
| Texture | **Multiple enemy archetypes + floor modifiers** | Cheap variety (archetypes via `enemy_rolls`) + run-to-run variance (modifiers via `floor_data.modifier_pool`). |
| Economy stake | **Gold-only run pool; Retreat 100% / Death 50%** | The §3.2 banking economy, **gold only** (no Essence/Scrap, no M3 setup). The minimal change that makes the continue/retreat decision non-hollow. |
| Architecture | **Extend the M1 tick-sim**; new logic in pure helpers | Smallest correct delta on proven, reviewed M1 code; keeps the headless-test culture. (Rejected: a new `RunDirector` autoload that demotes `CombatArena` — churns working code for no gain.) |

## 3. Architecture

M1's `CombatArena` is the proven per-fight tick-sim. M2 **keeps it as the per-floor fight engine** and makes it config-driven, then adds a **run-level state machine** above it in `RunController`, plus a set of pure helpers for the new numeric rules.

```
Run (Node2D)                       scripts/gameplay/run_controller.gd     ← run-level state machine (NEW behaviour)
├─ Arena (Node2D)                  scripts/gameplay/combat_arena.gd       ← per-floor fight (EXTENDED, config-driven)
│  ├─ Hero (Node2D)                scripts/gameplay/hero.gd               ← re-seeded from the stat layer (EXTENDED)
│  ├─ Boss (Node2D)                scripts/gameplay/boss.gd               ← single instance, Summon mechanic (NEW)
│  ├─ EnemyContainer (pooled Enemy / adds)
│  ├─ ProjectileContainer (pooled Projectile, now pierce/multishot aware)
│  └─ FxContainer (pooled DamageNumber)
└─ HUD (CanvasLayer)               scripts/ui/combat_hud.gd               ← + floor / boss-HP / run-gold (EXTENDED)
   ├─ ChoiceCardOverlay            scripts/ui/choice_card_overlay.gd      ← pick 1 of 3 (NEW)
   └─ FloorEndOverlay             scripts/ui/floor_end_overlay.gd        ← continue / retreat + result summary (NEW)

RunState (RefCounted)              scripts/gameplay/run_state.gd          ← floor, run_gold, stat block, seed (NEW)
```

**Where the new logic lives — pure, headlessly-tested helpers** under `scripts/gameplay/` (siblings to M1's `combat/`):

- `combat/floor_scaling.gd` — pure. `(base, floor, wave, growths)` → scaled hp / count / damage. Composes with M1's `wave_table.gd` (per-wave) by layering a per-floor multiplier.
- `floor_generator.gd` — pure (seeded `RandomNumberGenerator`). `generate(floor, rng) -> FloorPlan` (a Dictionary): per-wave `enemy_rolls`, the rolled `modifiers`, and the boss id. Deterministic from `(seed, floor)`.
- `floor_modifiers.gd` — pure. Built from a `PackedStringArray` of active ids → exposes neutral-default multipliers/addends (`enemy_speed_mult`, `enemy_hp_mult`, `enemy_count_add`, `enemy_contact_mult`, `gold_mult`). Holds the modifier catalog as const data.
- `cards/card_pool.gd` — pure. Const catalog of 8 cards; `draw(rng, n) -> Array[String]` (n distinct ids, respecting caps); `apply(card_id, stat_block, cfg)` mutates a stat block.
- `cards/hero_stat_block.gd` — `RefCounted`. Holds the accumulated card stacks; `effective(cfg) -> Dictionary` computes the hero's effective stats from the M1 base knobs × stacks. The Hero entity is (re)seeded from this.
- `boss_summon_timer.gd` — pure. Advances a `(idle → telegraph → fire)` cycle by `delta`; reports the current phase and the tick a summon should fire. The Arena does the actual add-spawning.
- `run_economy.gd` — pure. `bank_amount(run_gold, fraction) -> int` (floor). Trivial but unit-pinned, because the 100%/50% split is a headline rule.

These helpers never touch the scene tree, so the runner calls them directly — same contract as M1.

## 4. Run / floor state machine (`run_controller.gd`)

`RunController` owns a state machine above the Arena. One **run** = an endless sequence of **floors**; one **floor** = 10 waves with two card beats and a boss finish.

```
            ┌──────────── (continue) ───────────┐
            ▼                                    │
[FLOOR_INTRO] → [FIGHTING 1..5] → [CARD_PICK] → [FIGHTING 6..9] → [BOSS (wave 10)] → [CARD_PICK] → [FLOOR_END]
                                                                                                        │
                                        (retreat) ─────────────────────────────────────────────────────┤→ [ENDED: banked 100%]
   any state, hero hp ≤ 0 ───────────────────────────────────────────────────────────────────────────►  [ENDED: banked 50%]
```

- **FLOOR_INTRO** — `FloorGenerator.generate(floor, rng)` → roll modifiers; emit `floor_started(floor, modifiers)`; show a brief floor banner; build `FloorModifiers`; (re)seed the Arena for this floor's plan and the current `HeroStatBlock`.
- **FIGHTING n..m** — Arena ticks (M1 loop) using the floor's per-wave compositions + scaling + modifiers. Kills tally gold into the **run pool**, not the wallet (§5).
- **CARD_PICK** — Arena ticking **pauses**; `ChoiceCardOverlay` shows 3 cards (`CardPool.draw`); the pick calls `CardPool.apply` into `RunState.stat_block`, re-seeds the Hero from the new `effective()` stats, emits `card_chosen(id)`, then resumes. Fires after wave 5 and after wave 10.
- **BOSS** — wave 10 spawns the Boss (§9) instead of a normal composition; the Summon mechanic runs; boss HP bar shows. Boss death = wave 10 cleared.
- **FLOOR_END** — after the post-boss card pick, `FloorEndOverlay` offers **Continue** (→ `floor += 1`, regenerate, keep stat block + run pool, back to FLOOR_INTRO) or **Retreat** (→ bank 100%, ENDED).
- **ENDED** — bank the run pool (`run_economy.bank_amount`), `CurrencyWallet.add(GOLD, banked)`, emit `run_banked(banked, died)` then the existing `run_ended(died)`; show the reward summary → MainMenu via `scene_transition_requested`.

Pausing is gameplay-level (Arena stops being ticked), **not** `get_tree().paused` — overlays must still animate/accept input. Same pattern as M1's result overlay.

## 5. Economy — run-gold pool & banking

This is the one deliberate behaviour change to working M1 code, and it is explicit in the spec so the planner doesn't double-credit:

- **`CurrencyWallet` stops auto-crediting gold on `enemy_killed`.** Its `_on_enemy_killed` gold path is removed (the wallet remains the single authority for *persistent* balances and caps; it just no longer banks kills directly). All its other behaviour (`add`, `try_spend`, caps, `currency_changed`) is unchanged.
- During a run, `RunController` (or a thin listener it owns) tallies each kill's gold — `EnemyData.gold_reward` (falling back to `stub_gold_per_kill`), times `FloorModifiers.gold_mult` — into `RunState.run_gold`, and emits `run_gold_changed(run_gold)`.
- The **HUD gold ticker now shows the at-risk run pool** (driven by `run_gold_changed`), which makes the number meaningful: it is what you stand to lose.
- On run end: `banked = run_economy.bank_amount(run_gold, fraction)` where `fraction = 1.0` for Retreat and `m2_death_bank_fraction` (0.5) for Death; then `CurrencyWallet.add(GOLD, banked)`. The wallet's `currency_changed` fires exactly once, on bank.
- **No double bank.** Continuing to a new floor does **not** bank; the pool carries forward and stays at risk until the run ends.

## 6. Enemy archetypes

M1 shipped one archetype. M2 ships **three**, authored as `EnemyData` `.tres` (data-driven rule — stats live in data, not code):

| id | Speed | HP | Contact dmg | Role | First-pass `EnemyData` |
|---|---|---|---|---|---|
| `swarmer` | medium | low | low | filler (M1 baseline) | hp 10, dmg 4, move 1.0, gold 1 |
| `runner` | fast | very low | low–med | rusher; punishes slow clears | hp 6, dmg 5, move 1.8, gold 1 |
| `brute` | slow | high | high | soak; forces Nova/positioning of fire | hp 40, dmg 12, move 0.55, gold 3 |

`FloorGenerator` composes each wave's `enemy_rolls` (which archetypes, how many), biasing toward runners/brutes on later waves and floors. `WaveData.enemy_rolls` (already exists: `Array[EnemyRoll]`) is the carrier; the Arena spawns a mix per wave instead of a single type.

## 7. Floor generation & scaling

- **`FloorGenerator.generate(floor, rng) -> FloorPlan`** (pure, seeded). `FloorPlan` is a Dictionary:
  - `waves`: `Array` of 10 entries; entries 1–9 are `Array[{archetype_id, count}]` compositions; entry 10 marks the boss wave.
  - `modifiers`: `PackedStringArray` of `m2_mods_per_floor_min..max` (1–2) distinct ids drawn from the catalog.
  - `boss_id`: the boss archetype id.
  - Determinism: the run picks a seed at start (`RunState.seed`); per-floor RNG is derived as `seed + floor` so `(seed, floor)` always reproduces the same plan (supports debug/replay, plan §4.4).
- **Scaling** (`floor_scaling.gd`, pure) layers a per-floor multiplier on top of M1's per-wave `wave_table`:
  - `hp = round(archetype.base_hp · m1_enemy_hp_growth^(wave-1) · m2_floor_hp_growth^(floor-1))`
  - `damage = round(archetype.base_damage · m2_floor_damage_growth^(floor-1))` (flat within a floor, per M1)
  - `count` per wave from `m1_base_enemy_count + (wave-1)·m1_enemy_count_step`, plus `m2_floor_count_add·(floor-1)`, plus modifier `enemy_count_add`
  - All further multiplied/added by the active `FloorModifiers` (speed, hp, count, contact).
- Floor 1 ≈ M1 difficulty; later floors get harder via these growths + modifiers — the "no ceiling" knob.

## 8. Floor modifiers

- A pool of **5**, of which **1–2** roll per floor (`m2_mods_per_floor_min/max`), shown on the floor banner:

| id | Effect | Knob |
|---|---|---|
| `frenzy` | enemy move speed ×1.25 | `m2_mod_frenzy_speed_mult` |
| `toughened` | enemy HP ×1.30 | `m2_mod_toughened_hp_mult` |
| `horde` | +1 enemy per wave | `m2_mod_horde_count_add` |
| `savage` | enemy contact damage ×1.30 | `m2_mod_savage_contact_mult` |
| `bounty` | gold per kill ×1.50 (the upside roll) | `m2_mod_bounty_gold_mult` |

- `floor_modifiers.gd` holds the catalog (id → field/value) as const data and resolves an active set into neutral-default multipliers/addends. The Arena reads these at spawn/scale/tally time. Later floors may roll the higher end of the range; magnitudes are first-pass and tunable.

## 9. Boss & signature mechanic

- The boss is an authored `EnemyData` (`boss`, high `base_hp`, high contact damage, slow), instantiated as a **single non-pooled `boss.gd` `Node2D`** that reuses the enemy move-to-center + contact-timer model and adds:
  - **Spawn:** emit `boss_spawned(max_hp)` (HUD shows a boss HP bar); HP scaled by floor via `floor_scaling`.
  - **Health feedback:** emit `boss_health_changed(current, max)` on damage.
  - **Summon mechanic** (the signature): a `boss_summon_timer.gd` cycle — every `m2_boss_summon_interval` s the boss enters a **telegraph** phase for `m2_boss_summon_telegraph` s (visible flash/ring), then **fires**, and the Arena spawns `m2_boss_summon_count` adds (archetype `m2_boss_summon_archetype`, e.g. `runner`) on a ring around the boss. The *timing/phase* logic is pure and unit-tested; the *spawning* is the Arena's job (it owns the pool).
- Boss death → wave 10 cleared → FLOOR_END. Nova hits the boss like any enemy (so banking Nova for the boss vs. spending it on summoned adds is the core moment-to-moment decision).

## 10. Choice cards & hero stat layer

- **`HeroStatBlock`** (`RefCounted`) accumulates card stacks and computes effective hero stats off the **M1 base knobs**:

  | Stack field | Effective stat |
  |---|---|
  | `damage_mult` (×1.0) | `damage = round(m1_hero_damage · damage_mult)` |
  | `fire_rate_mult` (×1.0) | `fire_interval = max(min, m1_hero_fire_interval / fire_rate_mult)` |
  | `max_hp_add` (+0) | `max_hp = m1_hero_max_hp + max_hp_add` |
  | `nova_damage_mult` (×1.0) | `nova_damage = round(m1_nova_damage · nova_damage_mult)` |
  | `nova_cooldown_mult` (×1.0) | `nova_cooldown = max(min, m1_nova_cooldown · nova_cooldown_mult)` |
  | `lifesteal_per_kill` (+0) | heal N on each kill |
  | `projectile_count` (1) | shots per fire (multishot spread `m2_multishot_spread_deg`) |
  | `pierce_count` (0) | projectile passes through N enemies before consuming |

- **`CardPool`** catalog (8 cards; `draw(rng, m2_card_draw_count=3)` returns distinct ids; a card already at its cap is excluded from the draw):

  | id | Name | Effect (per pick) |
  |---|---|---|
  | `honed_edge` | Honed Edge | `damage_mult += m2_card_damage_mult_step` (0.20) |
  | `rapid_fire` | Rapid Fire | `fire_rate_mult += m2_card_fire_rate_step` (0.15) |
  | `vitality` | Vitality | `max_hp_add += m2_card_max_hp_step` (25) **and heal that much** |
  | `overcharge` | Overcharge | `nova_damage_mult += m2_card_nova_damage_step` (0.30) |
  | `quick_nova` | Quick Nova | `nova_cooldown_mult ×= m2_card_nova_cd_mult` (0.85) |
  | `siphon` | Siphon | `lifesteal_per_kill += m2_card_siphon_heal` (2) |
  | `split_shot` | Split Shot | `projectile_count += 1` (cap `m2_card_split_cap` = 3) |
  | `piercing_shot` | Piercing Shot | `pierce_count += 1` (cap `m2_card_pierce_cap` = 3) |

- Cards **can repeat across picks** (stack), so a run can specialise (e.g. `honed_edge ×3`). Applying a card re-seeds the Hero from `stat_block.effective(cfg)`. `vitality` heals on pick; a higher `max_hp` never lowers current HP.
- **Projectile changes for #7/#8:** `Projectile.spawn` gains a `pierce` param and an internal "already-hit" guard (instance ids) so one projectile damages each enemy at most once and only `consume()`s after `pierce` pass-throughs. The Arena's fire step spawns `projectile_count` projectiles in a small fan (`m2_multishot_spread_deg` between them). These are the only mechanic-touching cards; everything else is pure stat re-seed.

## 11. HUD & overlays

All programmatic, following M1's `LAYOUT`-dict convention (independent, dictionary-positioned nodes — the M7 customizable-HUD enabler).

- **`combat_hud.gd` (extended):**
  - **Floor indicator** near the wave tracker (`Floor N`), driven by `floor_started`.
  - **Wave tracker** now `Wave N/10` (was N/5) — reads `wave_started(wave, total)` (total already a signal param).
  - **Boss HP bar** — hidden until `boss_spawned`, then driven by `boss_health_changed`; hidden again on clear.
  - **Gold ticker** repurposed to the **run pool**, driven by `run_gold_changed` (was `currency_changed`).
- **`choice_card_overlay.gd` (new):** a `CanvasLayer`/`Control` that, given 3 card ids, shows three tappable cards (name + description from the catalog) and reports the pick. Blocks the Arena tick while open.
- **`floor_end_overlay.gd` (new):** after the boss, shows run-pool gold and **Continue (→ Floor N+1)** vs **Retreat (→ bank X)**. Reused/extended to render the **reward summary** on Death/Retreat (banked gold + floor reached) before returning to menu.

## 12. EventBus changes

Reused (no change): `enemy_killed`, `run_started`, `run_ended(died)`, `scene_transition_requested`, `currency_changed`, `wave_started(wave, total)`, `wave_cleared(wave)`, `player_health_changed(current, max)`.

Added (in `scripts/core/event_bus.gd`):

```gdscript
signal floor_started(floor_number: int, modifiers: PackedStringArray)
signal floor_cleared(floor_number: int)
signal boss_spawned(max_hp: int)
signal boss_health_changed(current: int, max: int)
signal card_chosen(card_id: String)
signal run_gold_changed(run_pool: int)
signal run_banked(amount: int, died: bool)
```

## 13. BalanceConfig changes (additive)

New `# -------- M2 roguelite --------` block in `scripts/core/balance_config.gd` and the authored `assets/config/balance_config.tres`. Additive (the file's documented rule). First-pass, all tunable:

| Field | Default | Meaning |
|---|---|---|
| `m2_waves_per_floor` | 10 | Waves per floor (boss on the last) |
| `m2_floor_hp_growth` | 1.15 | Per-floor enemy HP multiplier |
| `m2_floor_damage_growth` | 1.10 | Per-floor enemy contact-damage multiplier |
| `m2_floor_count_add` | 0 | Extra enemies/wave per floor (beyond wave step) |
| `m2_mods_per_floor_min` | 1 | Min modifiers rolled per floor |
| `m2_mods_per_floor_max` | 2 | Max modifiers rolled per floor |
| `m2_mod_frenzy_speed_mult` | 1.25 | `frenzy` enemy-speed × |
| `m2_mod_toughened_hp_mult` | 1.30 | `toughened` enemy-HP × |
| `m2_mod_horde_count_add` | 1 | `horde` +enemies/wave |
| `m2_mod_savage_contact_mult` | 1.30 | `savage` contact-damage × |
| `m2_mod_bounty_gold_mult` | 1.50 | `bounty` gold/kill × |
| `m2_boss_base_hp` | 800 | Boss base HP (floor-scaled) |
| `m2_boss_contact_damage` | 15 | Boss contact damage |
| `m2_boss_move_speed_units` | 0.6 | Boss move speed (EnemyData units) |
| `m2_boss_radius` | 40 | Boss collision/draw radius |
| `m2_boss_summon_interval` | 6.0 | Seconds between summon cycles |
| `m2_boss_summon_telegraph` | 1.0 | Telegraph seconds before a summon fires |
| `m2_boss_summon_count` | 4 | Adds per summon |
| `m2_boss_summon_archetype` | `"runner"` | Add archetype id |
| `m2_card_draw_count` | 3 | Cards offered per pick |
| `m2_card_damage_mult_step` | 0.20 | `honed_edge` step |
| `m2_card_fire_rate_step` | 0.15 | `rapid_fire` step |
| `m2_card_max_hp_step` | 25 | `vitality` step (also heals this) |
| `m2_card_nova_damage_step` | 0.30 | `overcharge` step |
| `m2_card_nova_cd_mult` | 0.85 | `quick_nova` multiplier per pick |
| `m2_card_siphon_heal` | 2 | `siphon` heal per kill per pick |
| `m2_card_split_cap` | 3 | Max projectiles/shot |
| `m2_card_pierce_cap` | 3 | Max pierce |
| `m2_multishot_spread_deg` | 12 | Degrees between multishot projectiles |
| `m2_death_bank_fraction` | 0.5 | Fraction of run pool kept on death (retreat = 1.0) |

`m2_validate()` (mirroring `m1_validate()`): growths ≥ 1.0; `m2_death_bank_fraction` ∈ [0,1]; `m2_card_nova_cd_mult` ∈ (0,1]; counts/caps ≥ their floors; `min ≤ max` for mods-per-floor. Called alongside `m1_validate()` at run start.

## 14. Data & content

- **New authored `EnemyData` `.tres`** under `assets/data/enemies/`: `swarmer` (or reuse the M1 example), `runner`, `brute`, `boss` — first-pass stats per §6/§9. Stable `id`s (save/`enemy_rolls`-referenced).
- **Floors are runtime-generated** by `FloorGenerator` referencing those archetypes — no authored infinite `.tres`. The existing `FloorData`/`WaveData` example resources remain valid M0 fixtures; M2 does not require authoring more.
- Archetype lookup: a small id→`EnemyData` registry (loaded from `assets/data/enemies/`) the Arena/generator share.

## 15. Save impact

**None.** Banked gold flows through the existing `CurrencyWallet` → `SaveData` → existing dual-slot save. No new persisted fields, **no schema migration**. **Mid-run resume is explicitly out of scope** — a run lives in memory only; quitting mid-run forfeits the at-risk pool (consistent with M1's "no mid-run save").

## 16. Testing strategy

Pure helpers via the existing headless runner (`tests/test_runner.tscn`):

- `test_floor_scaling.gd` — per-floor HP/damage/count growth; floor 1 == M1 values; monotonic across floors.
- `test_floor_generator.gd` — determinism (`(seed, floor)` reproduces); 10 waves; wave 10 is boss; 1–2 distinct modifiers; archetype bias trends with floor.
- `test_floor_modifiers.gd` — neutral defaults; each id sets exactly its field; stacking two mods composes.
- `test_card_pool.gd` — `draw` returns `m2_card_draw_count` distinct ids; capped cards excluded; `apply` mutates the right field.
- `test_hero_stat_block.gd` — each card's effect on `effective()`; stacking (e.g. `honed_edge ×3`); clamps (fire_interval/nova_cd floors; split/pierce caps); `vitality` raises max & heals, never lowers current.
- `test_boss_summon_timer.gd` — idle→telegraph→fire cadence; fires exactly once per cycle; respects interval/telegraph.
- `test_run_economy.gd` — `bank_amount` floors; retreat 100% / death 50%; zero pool → zero.
- `test_projectile_pierce.gd` — pierces N then consumes; never double-hits the same enemy; multishot count/spread.
- `test_combat_signals.gd` (extend) — the 7 new EventBus signals exist with the right parameter lists.
- `test_balance_config_m2.gd` — `m2_*` fields exist with defaults; `m2_validate()` clamps.

Integration (SceneTree scripts, the device-free exit-criteria proxy):

- `integration_run_loop.gd` (new) — drive a full run headless: clear 10 waves of floor 1 (mixed archetypes), assert a card pick fires after wave 5 and after wave 10 and the chosen card changes hero `effective()`, the boss spawns + summons adds, the boss dies → FLOOR_END; **Continue** → floor 2 is harder (assert scaled HP); **Retreat** banks 100%; a separate **Death** path banks 50% (`run_banked` amount + wallet delta).
- `integration_combat.gd` (rewrite) — the M1 gold-on-kill assertion becomes the **run-pool** model (gold accrues to the pool, not the wallet; wallet changes only on bank).
- `integration_scene_flow.gd` (update) — boot → Run → HUD shows floor/wave/run-gold; `run_started` fires.

Carry forward the M1 gotchas: new `class_name` scripts need a `--import` pass before they resolve; **never** use `--check-only` (hangs on this build); commit each new `.gd` **with** its `.gd.uid`; never commit `.godot/`, `builds/`, `.claude/`.

## 17. File manifest

**New scripts:**
- `scripts/gameplay/run_state.gd`
- `scripts/gameplay/boss.gd`
- `scripts/gameplay/boss_summon_timer.gd`
- `scripts/gameplay/floor_generator.gd`
- `scripts/gameplay/floor_modifiers.gd`
- `scripts/gameplay/combat/floor_scaling.gd`
- `scripts/gameplay/cards/card_pool.gd`
- `scripts/gameplay/cards/hero_stat_block.gd`
- `scripts/gameplay/run_economy.gd`
- `scripts/ui/choice_card_overlay.gd`
- `scripts/ui/floor_end_overlay.gd`
- Tests: `test_floor_scaling.gd`, `test_floor_generator.gd`, `test_floor_modifiers.gd`, `test_card_pool.gd`, `test_hero_stat_block.gd`, `test_boss_summon_timer.gd`, `test_run_economy.gd`, `test_projectile_pierce.gd`, `test_balance_config_m2.gd`, `integration_run_loop.gd`

**New data:**
- `assets/data/enemies/runner.tres`, `brute.tres`, `boss.tres` (+ `swarmer.tres` or reuse the M1 example)

**Changed:**
- `scripts/gameplay/combat_arena.gd` — config-driven waves/compositions, modifier-aware spawns, boss wave, multishot/pierce fire, run-gold tally
- `scripts/gameplay/run_controller.gd` — run-level state machine, floor loop, overlays, banking
- `scripts/gameplay/hero.gd` — re-seed from `HeroStatBlock.effective()`; lifesteal on kill
- `scripts/gameplay/projectile.gd` — pierce param + already-hit guard
- `scripts/ui/combat_hud.gd` — floor indicator, boss HP bar, run-gold ticker, `Wave N/10`
- `scripts/core/event_bus.gd` — +7 signals
- `scripts/core/balance_config.gd` + `assets/config/balance_config.tres` — +M2 block, `m2_validate()`
- `scripts/economy/currency_wallet.gd` — drop the `enemy_killed` gold auto-credit
- `tests/integration_combat.gd`, `tests/integration_scene_flow.gd`, `tests/test_combat_signals.gd`, `tests/test_runner.gd` (suite list) — updated/registered
- `scenes/run.tscn` — only if the planner adds child overlay nodes (else overlays are built programmatically, M1-style)
- `docs/session-notes.md` — append the M2 section on completion

## 18. Out of scope (YAGNI for M2)

- Gold **shop**, gear/affixes/talents/relics, Essence/Scrap/Essence-Shards (M3)
- Idle/offline (M4); services/ads/IAP (M6); class identity & signature class mechanics (M5)
- **Multiple boss types** — one scaled boss archetype with one mechanic; more bosses are M5 content
- Targeting-priority toggle (still nearest-only)
- Mid-run save/resume; any save-schema change
- Real art / animation / VFX / audio (M5/M7); customizable HUD (M7 — M2 only keeps the §11 forward-compat structuring)
- On-device APK test (stays the pending item from M0/M1; M2 verified headless + in-editor)

## 19. First-pass tuning — known unknowns

All §13 constants are first-pass guesses to make the loop *function*, not *feel balanced*. Acceptance is: floor 1 is **clearable**, the boss + summons are **survivable with sensible card picks**, later floors are **reachably harder**, and Death is **reachable**. Real pacing waits for a balance pass and the M3 headless balance sim (plan §9). The win path must clear and the loss path must be reachable with defaults.

## 20. Exit-criteria traceability

| Exit criterion | Satisfied by |
|---|---|
| Enter → 10 waves | §4 FIGHTING + §7 generation/scaling |
| Mixed enemies | §6 archetypes + `enemy_rolls` |
| Pick upgrades (waves 5 & 10) | §4 CARD_PICK + §10 cards/stat layer |
| Boss on wave 10 | §9 boss + Summon |
| Continue or retreat | §4 FLOOR_END + §11 overlay |
| Die → reward (banked) | §5 banking + §4 ENDED + §11 summary |
| Reward kept correctly (100%/50%) | §5 + `run_economy` |
| Verifiable without a device | §16 `integration_run_loop.gd` |

## 21. Build staging

A big milestone (~25–30 TDD tasks). The plan will stage roughly:

1. **Economy & run-state** — `run_economy`, `run_state`, drop wallet auto-credit, run-gold tally + `run_gold_changed`.
2. **Hero stat layer & cards** — `hero_stat_block`, `card_pool`, Hero re-seed, projectile pierce/multishot.
3. **Floors** — `floor_scaling`, `floor_generator`, `floor_modifiers`, multi-archetype Arena spawning, archetype `.tres`.
4. **Boss** — `boss_summon_timer`, `boss.gd`, Arena boss wave + add-spawning, boss HP signals.
5. **Run state machine & UI** — `run_controller` loop, `choice_card_overlay`, `floor_end_overlay`, HUD extensions, EventBus signals.
6. **Integration & docs** — `integration_run_loop`, rewrite `integration_combat`/`integration_scene_flow`, final whole-branch review, session notes.

Each task: one fresh implementer subagent fed the task text verbatim, TDD (failing test → implement → green), Conventional Commits, `git add` the `.gd` **and** `.gd.uid`. Separate spec + quality reviewers for the Arena/controller/overlay/integration tasks; combined review fine for the pure helpers. Final whole-branch review before `superpowers:finishing-a-development-branch`.
