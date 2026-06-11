## The 8-card upgrade catalog. Pure RefCounted: const catalog data, an rng-driven
## distinct draw that respects per-card caps, and an apply() that mutates a
## HeroStatBlock. No scene tree — headlessly testable.
class_name CardPool
extends RefCounted

## Stable ids. Order is the catalog order used as the draw candidate pool.
const IDS: PackedStringArray = PackedStringArray([
	"honed_edge", "rapid_fire", "vitality", "overcharge",
	"quick_nova", "siphon", "split_shot", "piercing_shot",
])

const NAMES: Dictionary = {
	"honed_edge": "Honed Edge",
	"rapid_fire": "Rapid Fire",
	"vitality": "Vitality",
	"overcharge": "Overcharge",
	"quick_nova": "Quick Nova",
	"siphon": "Siphon",
	"split_shot": "Split Shot",
	"piercing_shot": "Piercing Shot",
}

const DESCRIPTIONS: Dictionary = {
	"honed_edge": "+20% damage",
	"rapid_fire": "+15% fire rate",
	"vitality": "+25 max HP (and heal)",
	"overcharge": "+30% Nova damage",
	"quick_nova": "-15% Nova cooldown",
	"siphon": "Heal 2 per kill",
	"split_shot": "+1 projectile per shot",
	"piercing_shot": "Projectiles pierce +1 enemy",
}


## Every catalog id, in catalog order.
static func all_ids() -> PackedStringArray:
	return IDS.duplicate()


## Human-readable card name. Empty string for unknown ids.
static func display_name(id: String) -> String:
	return NAMES.get(id, "")


## Short human-readable card effect. Empty string for unknown ids.
static func description(id: String) -> String:
	return DESCRIPTIONS.get(id, "")


## Up to `n` DISTINCT ids chosen via `rng`. Cards already at their cap are
## excluded (split_shot at projectile cap, piercing_shot at pierce cap). If
## fewer than `n` are eligible, returns all eligible (still distinct).
static func draw(rng: RandomNumberGenerator, n: int, stat_block: HeroStatBlock, cfg: BalanceConfig) -> PackedStringArray:
	var eligible: Array[String] = []
	for id: String in IDS:
		if id == "split_shot" and stat_block.projectile_count >= cfg.m2_card_split_cap:
			continue
		if id == "piercing_shot" and stat_block.pierce_count >= cfg.m2_card_pierce_cap:
			continue
		eligible.append(id)

	var want: int = mini(maxi(0, n), eligible.size())
	var result := PackedStringArray()
	# Fisher–Yates partial shuffle driven by rng for a distinct, deterministic draw.
	for i: int in range(want):
		var j: int = rng.randi_range(i, eligible.size() - 1)
		var tmp: String = eligible[i]
		eligible[i] = eligible[j]
		eligible[j] = tmp
		result.append(eligible[i])
	return result


## Mutate `stat_block` by one pick of `card_id`. Unknown ids are ignored.
static func apply(card_id: String, stat_block: HeroStatBlock, cfg: BalanceConfig) -> void:
	match card_id:
		"honed_edge":
			stat_block.damage_mult += cfg.m2_card_damage_mult_step
		"rapid_fire":
			stat_block.fire_rate_mult += cfg.m2_card_fire_rate_step
		"vitality":
			stat_block.max_hp_add += cfg.m2_card_max_hp_step
		"overcharge":
			stat_block.nova_damage_mult += cfg.m2_card_nova_damage_step
		"quick_nova":
			stat_block.nova_cooldown_mult *= cfg.m2_card_nova_cd_mult
		"siphon":
			stat_block.lifesteal_per_kill += cfg.m2_card_siphon_heal
		"split_shot":
			stat_block.projectile_count = mini(cfg.m2_card_split_cap, stat_block.projectile_count + 1)
		"piercing_shot":
			stat_block.pierce_count = mini(cfg.m2_card_pierce_cap, stat_block.pierce_count + 1)
