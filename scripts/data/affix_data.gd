## Authoring data for an affix template.
## value_min / value_max define the range the roll samples from;
## rarity_weight biases roll frequency relative to other affixes.
class_name AffixData
extends Resource

@export var id: String = ""
@export var stat_type: Enums.StatType = Enums.StatType.FLAT_DAMAGE

## Inclusive lower bound of the rolled value.
@export var value_min: float = 1.0

## Inclusive upper bound of the rolled value.
@export var value_max: float = 1.0

## Higher weight = drops more often during affix rolling. Must be >= 0.
@export_range(0.0, 100.0, 0.1) var rarity_weight: float = 1.0
