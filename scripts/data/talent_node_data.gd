## A single node in a class talent tree.
## Node effects are free text in M0; M3 replaces the string with a structured
## effect graph, and the migration keeps this field as a display fallback.
class_name TalentNodeData
extends Resource

@export var id: String = ""
@export var branch: Enums.TalentBranch = Enums.TalentBranch.OFFENSE

## Talent nodes that must be purchased before this one unlocks.
@export var prerequisites: Array[TalentNodeData] = []

@export_multiline var effect_description: String = ""

@export_range(0, 10_000) var essence_cost: int = 1
