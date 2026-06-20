## Autoload singleton — typed signals for every cross-system event.
##
## Idiomatic Godot replaces Unity's "generic typed pub/sub" with native signals
## on an autoload. Subscribers connect once, usually in `_ready()`, and receive
## callbacks on the main thread. Disconnection happens automatically when a
## connected Node is freed, so most callers don't need to manage lifetime.
##
## Usage:
##   EventBus.enemy_killed.connect(_on_enemy_killed)
##   EventBus.enemy_killed.emit(enemy_data, wave_number)
##
## Any new cross-system event goes here, not as a direct Node reference between
## subsystems. See plan §4.3 architectural rule #2.
extends Node

## Emitted once after the bootstrap node finishes wiring core services.
## Consumers can safely resolve autoloads from this point on.
signal game_booted

## Emitted after SaveSystem.load() completes (from disk or fresh).
signal save_loaded(data: SaveData)

## Emitted after a successful atomic save flush to disk.
signal save_written(slot: int, sequence: int)

## Emitted by CurrencyWallet whenever a balance changes.
## `type` is an `Enums.CurrencyType` value.
signal currency_changed(type: int, old_value: int, new_value: int)

## Stub gameplay event — raised by the (future) spawner, consumed by CurrencyWallet in M0.
## `enemy` is an EnemyData resource, `wave_number` is the 1-based wave index.
signal enemy_killed(enemy: EnemyData, wave_number: int)

## Run lifecycle.
signal run_started
signal run_ended(died: bool)

## Combat wave lifecycle (M1). `total_waves` lets the HUD render a tracker.
signal wave_started(wave_number: int, total_waves: int)
signal wave_cleared(wave_number: int)

## Hero HP changed (M1). Drives the combat HUD health bar.
signal player_health_changed(current: int, max: int)

## Scene transition requests. SceneRouter autoload listens and performs the load.
## Direct calls to `get_tree().change_scene_to_file()` outside SceneRouter are forbidden.
signal scene_transition_requested(scene_path: String)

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

## Essence granted at run end (M3a). Emitted once by RunController._end_run,
## after the wallet grant. `amount` is the EssenceReward.essence_for_run value.
signal essence_earned(amount: int)

## A permanent meta upgrade was bought (M3a). Emitted by MetaUpgradeScreen on a
## successful purchase. `new_level` is the track's level AFTER the buy.
signal meta_upgrade_purchased(track_id: String, new_level: int)
