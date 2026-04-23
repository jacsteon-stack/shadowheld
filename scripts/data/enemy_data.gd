## Authoring data for a single enemy archetype.
## Combat stats are baselines — actual in-run values are scaled by wave/floor
## modifiers at spawn time (M2+).
class_name EnemyData
extends Resource

## Stable identifier. Never change once shipped — save files reference this string.
@export var id: String = ""

@export var display_name: String = ""

@export_range(1, 1_000_000) var base_hp: int = 10
@export_range(0, 1_000_000) var base_damage: int = 1
@export_range(0.0, 20.0, 0.1) var move_speed: float = 1.0
@export_range(0, 1_000_000) var xp_reward: int = 1

## Deviation from plan field list (which only named xp_reward) — the wallet
## needs a concrete gold value to credit on kill. Falls back to
## Balance.config.stub_gold_per_kill when zero.
@export_range(0, 1_000_000) var gold_reward: int = 1

@export var icon: Texture2D
