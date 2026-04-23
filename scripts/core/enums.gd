## Global enum namespace. Access as `Enums.CurrencyType.GOLD`, `Enums.Rarity.EPIC`, etc.
## Kept in one file so adding a new enum or value is a single-file change.
class_name Enums
extends RefCounted

## Every soft and hard currency tracked by the wallet. See plan §3.9.
enum CurrencyType {
	GOLD,
	SCRAP,
	ESSENCE,
	ESSENCE_SHARDS,
	ASCENSION_SHARDS,
	GEMS,
}

## Equipment slots per plan §3.4. Six total.
enum GearSlot {
	WEAPON,
	ARMOR,
	HELM,
	RING,
	AMULET,
	RELIC,
}

## Gear and drop rarity ladder per plan §3.4. Order is significant — callers assume higher index = higher rarity.
enum Rarity {
	COMMON,
	UNCOMMON,
	RARE,
	EPIC,
	LEGENDARY,
	MYTHIC,
}

## Stat channels targeted by affixes and talents.
## FLAT_* use raw integer values; PERCENT_* use hundred-basis (15 = +15%).
enum StatType {
	FLAT_HEALTH,
	FLAT_DAMAGE,
	FLAT_ARMOR,
	PERCENT_HEALTH,
	PERCENT_DAMAGE,
	PERCENT_ARMOR,
	PERCENT_ATTACK_SPEED,
	PERCENT_CRIT_CHANCE,
	PERCENT_CRIT_DAMAGE,
	PERCENT_MOVE_SPEED,
	PERCENT_DROP_RATE,
	PERCENT_XP_GAIN,
	PERCENT_GOLD_FIND,
	PERCENT_COOLDOWN_REDUCTION,
}

## Talent tree branches per plan §3.5. Every class has all three.
enum TalentBranch {
	OFFENSE,
	DEFENSE,
	UTILITY,
}

## Iterable of every CurrencyType value. Used by the wallet to hydrate balances.
const ALL_CURRENCY_TYPES: Array[int] = [
	CurrencyType.GOLD,
	CurrencyType.SCRAP,
	CurrencyType.ESSENCE,
	CurrencyType.ESSENCE_SHARDS,
	CurrencyType.ASCENSION_SHARDS,
	CurrencyType.GEMS,
]

## Stable string keys for CurrencyType. Persisted in save JSON — never change these.
const CURRENCY_TYPE_KEYS: Dictionary = {
	CurrencyType.GOLD: "gold",
	CurrencyType.SCRAP: "scrap",
	CurrencyType.ESSENCE: "essence",
	CurrencyType.ESSENCE_SHARDS: "essence_shards",
	CurrencyType.ASCENSION_SHARDS: "ascension_shards",
	CurrencyType.GEMS: "gems",
}
