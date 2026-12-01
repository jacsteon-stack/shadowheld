# Shadowheld

[![CI](https://github.com/jacsteon-stack/shadowheld/actions/workflows/ci.yml/badge.svg)](https://github.com/jacsteon-stack/shadowheld/actions/workflows/ci.yml)

A dark-fantasy idle roguelite for Android, built in Godot 4 with GDScript. Data-driven through `Resource` classes, wired together by an autoload event bus, with a versioned save system that refuses to load a schema it cannot migrate.

This is a work in progress, not a shipped game. Milestones M0 through M3a are on `main`: foundations, combat prototype, roguelite vertical slice, and the meta-progression loop, plus a balance simulator used to tune floor difficulty. There is no store SDK, no monetization, and no art beyond a placeholder icon.

The design document is [`shadowheld-framework-and-build-plan.md`](shadowheld-framework-and-build-plan.md). Section 4 is authoritative over anything else in the repo.

## Architecture

Five autoload singletons own all long-lived state. Systems never hold direct references to each other; they talk through typed signals on `EventBus`.

```mermaid
flowchart TD
    Bootstrap[bootstrap.tscn] --> Router
    subgraph Autoloads
        EventBus[EventBus<br/>typed signals]
        Balance[Balance<br/>balance_config.tres]
        SaveSystem[SaveSystem<br/>gzip JSON, dual slot, migrator]
        Wallet[CurrencyWallet]
        Router[SceneRouter<br/>only caller of change_scene_to_file]
    end
    Router --> MainMenu[main_menu.tscn]
    Router --> Run[run.tscn]
    Router --> Meta[meta_upgrade.tscn]
    Run --> Arena[combat_arena]
    Arena --> Hero
    Arena --> Spawner[wave_spawner + wave_table]
    Spawner --> Enemy
    Arena --> Boss
    Hero --> Projectile
    Arena -->|enemy_killed| EventBus
    EventBus --> Wallet
    EventBus --> Router
    Wallet --> SaveSystem
    Run --> Economy[run_economy + run_state]
    Economy --> Essence[essence_reward]
    Essence --> MetaUp[meta_upgrades]
    MetaUp --> SaveSystem
    Balance --> Arena
    Balance --> Spawner
```

### Architectural rules

These are enforced by review, and breaking them is how the codebase rots.

- **No new autoloads without justification.** Autoloads are global state and every one added is a dependency everything can reach.
- **No direct node references across systems.** Go through `EventBus` signals.
- **UI never changes scenes.** It emits `scene_transition_requested`. `SceneRouter` is the only code that calls `change_scene_to_file()`.
- **Save schema changes require three things**: a `SaveMigrator` entry, a bump of `SaveData.CURRENT_SCHEMA_VERSION`, and a migration test. A change with fewer than all three does not merge.
- **Enums live in one file**, `scripts/core/enums.gd`, referenced as `Enums.CurrencyType.GOLD`.

## What is built

| Area | Contents |
|---|---|
| Core | `event_bus`, `balance`, `balance_config`, `enums` |
| Save | `save_system` (gzip JSON, dual-slot rotation), `save_data`, `save_migrator` |
| Combat | `combat_math`, `targeting`, `floor_scaling`, `wave_spawner`, `wave_table`, `combat_arena`, `hero`, `enemy`, `enemy_registry`, `projectile`, `damage_number` |
| Bosses | `boss`, `boss_summon_timer` |
| Floors | `floor_generator`, `floor_modifiers` |
| Run loop | `run_controller`, `run_state`, `run_economy` |
| Cards | `card_pool`, `hero_stat_block` |
| Meta | `essence_reward`, `meta_upgrades` |
| Tools | `balance_sim`, a headless simulator for tuning difficulty curves |
| UI | `combat_hud`, `choice_card_overlay`, `floor_end_overlay`, `meta_upgrade_screen`, `main_menu_controller` |

Authored enemy data: `swarmer`, `runner`, `brute`, `boss`, plus one example resource per data type.

## Tests

Three layers, all run by CI on every push and pull request.

- **34 unit suites, 250 cases**, discovered and run by a custom headless runner (`tests/test_runner.tscn`). It prints PASS or FAIL per case and exits non-zero on any failure.
- **7 integration suites**, each a standalone `SceneTree` script that drives real systems end to end: scene flow, combat, the full run loop, the meta loop, save round-trip across two processes, and the balance simulator.
- **Resource verification** (`tests/verify_tres.gd`), which loads every authored `.tres` and checks it resolves to the expected class.

```bash
# unit suites
godot --headless --path "$(pwd)" --quit-after 30 tests/test_runner.tscn

# one integration suite
godot --headless --path "$(pwd)" --script tests/integration_run_loop.gd

# save round-trip runs in two processes
godot --headless --path "$(pwd)" --script tests/integration_save_roundtrip.gd -- write
godot --headless --path "$(pwd)" --script tests/integration_save_roundtrip.gd -- read
```

See `.github/workflows/ci.yml` for the full sequence.

The balance simulator is worth calling out. `scripts/tools/balance_sim.gd` runs the combat model headlessly across seeds and meta levels, and `integration_balance_sim.gd` asserts monotonic depth, that a level-10 run clears more waves than a level-0 run. Tuning numbers by running the simulation beats tuning them by feel.

## Getting started

Requires **Godot 4.6 or newer**. Development happened on 4.6.2 and 4.6.3, and CI pins 4.6.3. Download it from [godotengine.org](https://godotengine.org/download) or install through your platform's package manager.

```bash
git clone https://github.com/jacsteon-stack/shadowheld.git
cd shadowheld
godot --editor --path "$(pwd)"
```

First open resolves imports and takes roughly 30 seconds. The main scene is `scenes/bootstrap.tscn`. Press F5. Bootstrap transitions to the main menu, Start Run loads the run scene.

### Android build

The `android/` folder is generated by **Project → Install Android Build Template** and is gitignored, since it pulls about 200 MB of Godot native libraries and is regenerated per developer. You also need a JDK 17 and the Android SDK, with the SDK path set in **Editor → Editor Settings → Export → Android**.

```bash
godot --headless --path "$(pwd)" --export-debug "Android" builds/android/shadowheld-debug.apk
```

The `Android` preset is defined in `export_presets.cfg`.

## Layout

```
scripts/
  core/        EventBus, Balance, enums
  data/        Resource classes for enemies, gear, affixes, talents, waves, floors, classes, relics
  save/        SaveSystem, SaveData, SaveMigrator
  economy/     CurrencyWallet
  bootstrap/   Bootstrap node, SceneRouter
  gameplay/    combat, cards, meta, floors, run loop
  tools/       balance_sim
  ui/          HUD and overlays
scenes/        bootstrap, main_menu, run, meta_upgrade
assets/        balance_config.tres, authored .tres data
tests/         test_runner, 34 unit suites, 7 integration suites, verify_tres
docs/          milestone status, session notes, plans and design specs
```

`docs/superpowers/` holds the plan and design spec written before each milestone was built. They are kept because the reasoning is more useful than the diff.

## What this does not do

Stated plainly, because a portfolio repo that hides its limits is worse than one that names them.

- No monetization, ads, analytics, or store SDK. The Firebase Remote Config seam exists and is not wired.
- No art. The icon is a placeholder and the UI is built programmatically.
- Android only in practice. iOS is planned, untested, and unbuilt.
- Not balanced for a full game. The simulator tunes the floors that exist.
- `scripts/idle/`, `scripts/progression/`, and `scripts/services/` are reserved directories, still empty.

## How this was built

Developed with AI-assisted engineering, using Claude Code, across April to June 2026. I directed the architecture, set the milestone scope, made the design calls recorded in `docs/superpowers/specs/`, ran the review passes, and tuned balance against simulator output. The commit history reflects that workflow, including the review-driven fix commits.

I mention it because the history shows it and because the workflow is part of what the repo demonstrates.

## License

MIT. See [LICENSE](LICENSE).
