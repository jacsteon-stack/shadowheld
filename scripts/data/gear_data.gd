## Authoring data for a gear template.
## Individual dropped items are instances whose state lives in save data, generated
## by rolling affixes on this template at drop time.
class_name GearData
extends Resource

@export var id: String = ""
@export var display_name: String = ""
@export var slot: Enums.GearSlot = Enums.GearSlot.WEAPON
@export var base_rarity: Enums.Rarity = Enums.Rarity.COMMON

## Number of affix slots the template supports. Rarity further caps how many roll filled.
@export_range(0, 4) var affix_slots: int = 1

@export var icon: Texture2D
