## Project-wide tuning knobs.
##
## Authored once as `res://assets/config/balance_config.tres`. Loaded at boot by
## the `Balance` autoload and accessed as `Balance.config.*`. When Firebase
## Remote Config lands (M6), overrides will be applied to this resource in-memory
## at boot, before any subsystem reads from it.
##
## Keep fields additive — removing one is a breaking save/tuning change.
class_name BalanceConfig
extends Resource

# -------- Offline --------

## Fraction of active-play gains earned while the app is backgrounded. 0..1.
## Starts at 0.5 per plan §3.8; scalable via talents/relics to 0.7.
@export_range(0.0, 1.0, 0.01) var offline_efficiency: float = 0.5

## Default cap on offline hours counted on resume. Talents can raise this.
@export_range(0.5, 48.0, 0.5) var offline_cap_hours_default: float = 12.0

# -------- Currency caps --------

@export var gold_cap: int = 999_999_999_999
@export var scrap_cap: int = 999_999_999_999
@export var essence_cap: int = 999_999_999
@export var essence_shards_cap: int = 999_999_999
@export var ascension_shards_cap: int = 999_999_999
@export var gems_cap: int = 999_999

# -------- Save --------

## Seconds between automatic background saves during a run.
@export_range(1.0, 600.0, 1.0) var auto_save_interval_seconds: float = 60.0

# -------- M0 stubs (replaced by loot tables in M2) --------

## Fallback gold granted per enemy kill when the enemy's GoldReward is 0.
## Exists so the M0 wallet has something to credit without the spawner.
@export var stub_gold_per_kill: int = 1


func _validate() -> void:
	# Called opportunistically by the Balance autoload and by `_ready` in tests
	# to keep values sane after deserialisation. Resource subclasses do not
	# have an OnValidate equivalent; Godot's @export_range already clamps
	# via the editor, this catches runtime mutation.
	offline_efficiency = clampf(offline_efficiency, 0.0, 1.0)
	auto_save_interval_seconds = maxf(1.0, auto_save_interval_seconds)
	stub_gold_per_kill = maxi(0, stub_gold_per_kill)
