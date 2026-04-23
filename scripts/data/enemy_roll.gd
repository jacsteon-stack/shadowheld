## (enemy + count) pair authored inline on a WaveData.
## Declared as its own Resource so the editor inspector can inline-edit it.
class_name EnemyRoll
extends Resource

@export var enemy: EnemyData
@export_range(1, 1_000) var count: int = 1
