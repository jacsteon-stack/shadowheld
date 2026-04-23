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

## Scene transition requests. SceneRouter autoload listens and performs the load.
## Direct calls to `get_tree().change_scene_to_file()` outside SceneRouter are forbidden.
signal scene_transition_requested(scene_path: String)
