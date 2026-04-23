## A playable class. Iron Knight, Ashen Witch, Grave Warden at launch per plan §3.3.
class_name ClassData
extends Resource

@export var id: String = ""
@export var display_name: String = ""

@export var base_stats: Array[BaseStat] = []

## Ability ids granted at level 1. Real ability data lands in M3.
@export var starting_abilities: PackedStringArray = PackedStringArray()

@export var portrait: Texture2D
