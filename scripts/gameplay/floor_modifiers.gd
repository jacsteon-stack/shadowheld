## A resolved set of per-floor modifiers. Built from a PackedStringArray of
## active ids and a BalanceConfig; exposes neutral-default multipliers/addends
## the Arena reads at spawn/scale/tally time. Holds the modifier catalog as const
## data. Pure RefCounted — no scene tree.
class_name FloorModifiers
extends RefCounted

## Stable catalog ids (5). Order is the pool order FloorGenerator rolls from.
const IDS: PackedStringArray = PackedStringArray([
	"frenzy", "toughened", "horde", "savage", "bounty",
])

const NAMES: Dictionary = {
	"frenzy": "Frenzy",
	"toughened": "Toughened",
	"horde": "Horde",
	"savage": "Savage",
	"bounty": "Bounty",
}

var enemy_speed_mult: float = 1.0
var enemy_hp_mult: float = 1.0
var enemy_count_add: int = 0
var enemy_contact_mult: float = 1.0
var gold_mult: float = 1.0


## Every catalog id, in catalog order.
static func all_ids() -> PackedStringArray:
	return IDS.duplicate()


## Human-readable modifier name. Empty string for unknown ids.
static func display_name(id: String) -> String:
	return NAMES.get(id, "")


## Resolve `active_ids` against `cfg`. Each known id sets its own field; horde
## ADDS to enemy_count_add. Unknown ids are ignored. Multiple ids compose.
func _init(active_ids: PackedStringArray, cfg: BalanceConfig) -> void:
	for id: String in active_ids:
		match id:
			"frenzy":
				enemy_speed_mult = cfg.m2_mod_frenzy_speed_mult
			"toughened":
				enemy_hp_mult = cfg.m2_mod_toughened_hp_mult
			"horde":
				enemy_count_add += cfg.m2_mod_horde_count_add
			"savage":
				enemy_contact_mult = cfg.m2_mod_savage_contact_mult
			"bounty":
				gold_mult = cfg.m2_mod_bounty_gold_mult
			_:
				pass
