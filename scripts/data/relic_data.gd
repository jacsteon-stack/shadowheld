## A relic — rare permanent buff granted from a milestone. Equip up to 3 per plan §3.6.
## Effect and unlock condition are free text in M0; structured schemas land with M3.
class_name RelicData
extends Resource

@export var id: String = ""
@export var display_name: String = ""

@export_multiline var effect_description: String = ""

## Human-readable unlock condition, e.g. "Clear Floor 25 with Iron Knight".
@export_multiline var unlock_condition: String = ""
