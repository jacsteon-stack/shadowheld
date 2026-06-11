## Maps stable archetype ids to their authored EnemyData .tres. Pure lookup — no
## scene state. The .tres carry first-pass stats + identity (id, display_name,
## gold_reward); in-run combat values are scaled per wave/floor at spawn time by
## FloorScaling and the rolled FloorModifiers.
class_name EnemyRegistry
extends RefCounted

const PATHS: Dictionary = {
	"swarmer": "res://assets/data/enemies/swarmer.tres",
	"runner": "res://assets/data/enemies/runner.tres",
	"brute": "res://assets/data/enemies/brute.tres",
	"boss": "res://assets/data/enemies/boss.tres",
}


## EnemyData for `id`, or null if `id` is unknown.
static func get_data(id: String) -> EnemyData:
	if not PATHS.has(id):
		return null
	return load(PATHS[id]) as EnemyData


## True if `id` names a known archetype.
static func has(id: String) -> bool:
	return PATHS.has(id)
