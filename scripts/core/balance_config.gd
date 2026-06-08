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


func _validate() -> void:
	# Called opportunistically by the Balance autoload and by `_ready` in tests
	# to keep values sane after deserialisation. Resource subclasses do not
	# have an OnValidate equivalent; Godot's @export_range already clamps
	# via the editor, this catches runtime mutation.
	offline_efficiency = clampf(offline_efficiency, 0.0, 1.0)
	auto_save_interval_seconds = maxf(1.0, auto_save_interval_seconds)
	stub_gold_per_kill = maxi(0, stub_gold_per_kill)


## Clamp M1 combat knobs after deserialisation / test mutation.
func m1_validate() -> void:
	m1_hero_max_hp = maxi(1, m1_hero_max_hp)
	m1_hero_damage = maxi(0, m1_hero_damage)
	m1_hero_fire_interval = maxf(0.05, m1_hero_fire_interval)
	m1_nova_cooldown = maxf(0.5, m1_nova_cooldown)
	m1_nova_damage = maxi(0, m1_nova_damage)
	m1_enemy_hp_growth = maxf(1.0, m1_enemy_hp_growth)
	m1_enemy_contact_interval = maxf(0.05, m1_enemy_contact_interval)
	m1_wave_count = maxi(1, m1_wave_count)
	m1_base_enemy_count = maxi(1, m1_base_enemy_count)
	m1_enemy_count_step = maxi(0, m1_enemy_count_step)
	m1_spawn_interval = maxf(0.05, m1_spawn_interval)
	m1_inter_wave_delay = maxf(0.0, m1_inter_wave_delay)
	m1_spawn_radius_factor = clampf(m1_spawn_radius_factor, 0.1, 1.0)
