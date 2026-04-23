## 10-wave floor per plan §3.2. Wave 10 is always the boss.
## modifier_pool is the set of modifier card ids from which the floor rolls 1–2 on entry.
class_name FloorData
extends Resource

@export_range(1, 1_000) var floor_number: int = 1
@export var waves: Array[WaveData] = []
@export var boss: EnemyData

## Modifiers this floor may roll on entry. Authored as a pool, sampled by the run.
@export var modifier_pool: PackedStringArray = PackedStringArray()
