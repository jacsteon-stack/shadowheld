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

# Per-WAVE enemy HP growth within a floor. Tuned 1.35 -> 1.20 by the M3 balance-sim
# pass: 1.35 compounded to ~15x by wave 10 (a 10-wave floor) and made even a maxed,
# Nova-using build unable to clear floor 1. At 1.20 wave 10 is ~5.2x wave 1; the
# active-play (nova=auto) sim curve is then a clean monotonic floors-vs-meta climb
# (fresh L0 ~2 floors -> maxed L10 ~11). See docs/session-notes.md (2026-06-23 pass).
@export_range(1.0, 4.0, 0.01) var m1_enemy_hp_growth: float = 1.20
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


# -------- M2 roguelite (spec §13; first-pass, all tunable) --------

@export var m2_waves_per_floor: int = 10
@export_range(1.0, 4.0, 0.01) var m2_floor_hp_growth: float = 1.15
@export_range(1.0, 4.0, 0.01) var m2_floor_damage_growth: float = 1.12
@export var m2_floor_count_add: int = 0

@export var m2_mods_per_floor_min: int = 1
@export var m2_mods_per_floor_max: int = 2

@export_range(1.0, 4.0, 0.01) var m2_mod_frenzy_speed_mult: float = 1.25
@export_range(1.0, 4.0, 0.01) var m2_mod_toughened_hp_mult: float = 1.30
@export var m2_mod_horde_count_add: int = 1
@export_range(1.0, 4.0, 0.01) var m2_mod_savage_contact_mult: float = 1.30
@export_range(1.0, 4.0, 0.01) var m2_mod_bounty_gold_mult: float = 1.50

# Boss base HP / contact tuned down (800->400, 15->14) and summons 4->3 in the M3
# balance pass so the wave-10 boss is a beatable floor gate, not an instant wall,
# under the retuned per-wave HP curve. Boss still scales by m2_floor_hp_growth.
@export var m2_boss_base_hp: int = 400
@export var m2_boss_contact_damage: int = 14
@export var m2_boss_move_speed_units: float = 0.6
@export var m2_boss_radius: float = 40.0
@export_range(0.5, 60.0, 0.5) var m2_boss_summon_interval: float = 6.0
@export_range(0.0, 10.0, 0.1) var m2_boss_summon_telegraph: float = 1.0
@export var m2_boss_summon_count: int = 3
@export var m2_boss_summon_archetype: String = "runner"

@export var m2_card_draw_count: int = 3
@export_range(0.0, 2.0, 0.01) var m2_card_damage_mult_step: float = 0.20
@export_range(0.0, 2.0, 0.01) var m2_card_fire_rate_step: float = 0.15
@export var m2_card_max_hp_step: int = 25
@export_range(0.0, 2.0, 0.01) var m2_card_nova_damage_step: float = 0.30
@export_range(0.05, 1.0, 0.01) var m2_card_nova_cd_mult: float = 0.85
@export var m2_card_siphon_heal: int = 2
@export var m2_card_split_cap: int = 3
@export var m2_card_pierce_cap: int = 3
@export_range(0.0, 90.0, 1.0) var m2_multishot_spread_deg: float = 12.0

@export_range(0.0, 1.0, 0.01) var m2_death_bank_fraction: float = 0.5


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


## Clamp M2 roguelite knobs after deserialisation / test mutation.
func m2_validate() -> void:
	m2_waves_per_floor = maxi(2, m2_waves_per_floor)
	m2_floor_hp_growth = maxf(1.0, m2_floor_hp_growth)
	m2_floor_damage_growth = maxf(1.0, m2_floor_damage_growth)
	m2_floor_count_add = maxi(0, m2_floor_count_add)

	m2_mods_per_floor_min = maxi(0, m2_mods_per_floor_min)
	m2_mods_per_floor_max = maxi(m2_mods_per_floor_min, m2_mods_per_floor_max)

	m2_mod_frenzy_speed_mult = maxf(1.0, m2_mod_frenzy_speed_mult)
	m2_mod_toughened_hp_mult = maxf(1.0, m2_mod_toughened_hp_mult)
	m2_mod_horde_count_add = maxi(0, m2_mod_horde_count_add)
	m2_mod_savage_contact_mult = maxf(1.0, m2_mod_savage_contact_mult)
	m2_mod_bounty_gold_mult = maxf(1.0, m2_mod_bounty_gold_mult)

	m2_boss_base_hp = maxi(1, m2_boss_base_hp)
	m2_boss_contact_damage = maxi(0, m2_boss_contact_damage)
	m2_boss_move_speed_units = maxf(0.0, m2_boss_move_speed_units)
	m2_boss_radius = maxf(1.0, m2_boss_radius)
	m2_boss_summon_interval = maxf(0.5, m2_boss_summon_interval)
	m2_boss_summon_telegraph = clampf(m2_boss_summon_telegraph, 0.0, m2_boss_summon_interval)
	m2_boss_summon_count = maxi(0, m2_boss_summon_count)

	m2_card_draw_count = maxi(1, m2_card_draw_count)
	m2_card_damage_mult_step = maxf(0.0, m2_card_damage_mult_step)
	m2_card_fire_rate_step = maxf(0.0, m2_card_fire_rate_step)
	m2_card_max_hp_step = maxi(0, m2_card_max_hp_step)
	m2_card_nova_damage_step = maxf(0.0, m2_card_nova_damage_step)
	m2_card_nova_cd_mult = clampf(m2_card_nova_cd_mult, 0.01, 1.0)
	m2_card_siphon_heal = maxi(0, m2_card_siphon_heal)
	m2_card_split_cap = maxi(1, m2_card_split_cap)
	m2_card_pierce_cap = maxi(0, m2_card_pierce_cap)
	m2_multishot_spread_deg = maxf(0.0, m2_multishot_spread_deg)

	m2_death_bank_fraction = clampf(m2_death_bank_fraction, 0.0, 1.0)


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
