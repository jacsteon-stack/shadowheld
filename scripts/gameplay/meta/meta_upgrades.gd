## MetaUpgrades — the 5 permanent upgrade tracks: catalog, the geometric cost curve,
## and the two folds (combat stats onto a HeroStatBlock; the Essence-find multiplier).
## Pure RefCounted like CardPool — all-static, no scene tree, no save mutation. The
## spend-side mutation of SaveData.meta_upgrade_levels lives in MetaUpgradeScreen via
## buy() (which returns a NEW dict and never touches the save). Headlessly testable.
class_name MetaUpgrades
extends RefCounted

## Stable ids. The four combat tracks mirror the M2 cards (so a meta level and a
## card on the same stat compose additively); `attunement` is meta-only (Essence find).
const TRACK_IDS: Array[String] = ["vitality", "power", "haste", "overcharge", "attunement"]

const NAMES: Dictionary = {
	"vitality": "Vitality",
	"power": "Power",
	"haste": "Haste",
	"overcharge": "Overcharge",
	"attunement": "Attunement",
}


## Human-readable track name. Empty string for unknown ids.
static func display_name(id: String) -> String:
	return NAMES.get(id, "")


## Short effect text, "+N <effect> / level". Empty string for unknown ids.
static func description(id: String, cfg: BalanceConfig) -> String:
	match id:
		"vitality":
			return "+%d Max HP / level" % cfg.m3_meta_hp_step
		"power":
			return "+%d%% Damage / level" % int(round(cfg.m3_meta_damage_step * 100.0))
		"haste":
			return "+%d%% Fire rate / level" % int(round(cfg.m3_meta_fire_rate_step * 100.0))
		"overcharge":
			return "+%d%% Nova damage / level" % int(round(cfg.m3_meta_nova_damage_step * 100.0))
		"attunement":
			return "+%d%% Essence earned / level" % int(round(cfg.m3_meta_essence_find_step * 100.0))
		_:
			return ""


## Per-track level cap (shared across tracks).
static func max_level(cfg: BalanceConfig) -> int:
	return cfg.m3_meta_max_level


## Current level of `id`, 0 when absent.
static func level_of(levels: Dictionary, id: String) -> int:
	return levels.get(id, 0)


## True when `id` is at (or past) the cap.
static func is_maxed(levels: Dictionary, id: String, cfg: BalanceConfig) -> bool:
	return level_of(levels, id) >= max_level(cfg)


## Essence cost to go from `current_level` to `current_level + 1`. 0 when maxed.
static func cost(id: String, current_level: int, cfg: BalanceConfig) -> int:
	if current_level >= max_level(cfg):
		return 0
	return int(round(float(cfg.m3_meta_cost_base) * pow(cfg.m3_meta_cost_growth, current_level)))


## True when `id` is not maxed and `essence_balance` covers the next-level cost.
static func can_buy(levels: Dictionary, id: String, essence_balance: int, cfg: BalanceConfig) -> bool:
	if is_maxed(levels, id, cfg):
		return false
	return essence_balance >= cost(id, level_of(levels, id), cfg)


## Return a NEW levels dict with `id` incremented (clamped to max_level). Pure:
## the input dict is not mutated and the save is never touched. Buying a maxed
## track is a no-op (returns an equivalent dict still at max).
static func buy(levels: Dictionary, id: String, cfg: BalanceConfig) -> Dictionary:
	var result: Dictionary = levels.duplicate(true)
	var next: int = mini(level_of(levels, id) + 1, max_level(cfg))
	result[id] = next
	return result


## Fold the permanent combat tracks ADDITIVELY onto a fresh HeroStatBlock. Called
## once at run start (RunController._ready) before per-run cards stack on top.
## `attunement` is NOT a combat stat — it only feeds essence_find_mult.
static func apply_to_stat_block(levels: Dictionary, sb: HeroStatBlock, cfg: BalanceConfig) -> void:
	sb.max_hp_add += level_of(levels, "vitality") * cfg.m3_meta_hp_step
	sb.damage_mult += float(level_of(levels, "power")) * cfg.m3_meta_damage_step
	sb.fire_rate_mult += float(level_of(levels, "haste")) * cfg.m3_meta_fire_rate_step
	sb.nova_damage_mult += float(level_of(levels, "overcharge")) * cfg.m3_meta_nova_damage_step


## The Essence-find multiplier (the Attunement track). 1.0 with no Attunement.
static func essence_find_mult(levels: Dictionary, cfg: BalanceConfig) -> float:
	return 1.0 + float(level_of(levels, "attunement")) * cfg.m3_meta_essence_find_step
