## A single wave on a floor. The list of EnemyRolls describes the spawn composition;
## the spawner (M2) uses this to stagger entries by count.
class_name WaveData
extends Resource

@export var id: String = ""
@export_range(1, 1_000) var floor: int = 1

@export var enemy_rolls: Array[EnemyRoll] = []
