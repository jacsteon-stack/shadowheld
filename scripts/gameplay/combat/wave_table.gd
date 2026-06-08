## Pure per-wave scaling. Seeded by an EnemyData baseline (base_hp / base_damage)
## times BalanceConfig growth knobs. Wave numbers are 1-based.
class_name WaveTable
extends RefCounted


## Number of enemies in `wave`: base_count + (wave-1) * step.
static func enemy_count(wave: int, base_count: int, step: int) -> int:
	return base_count + (wave - 1) * step


## Enemy HP in `wave`: round(base_hp * growth^(wave-1)). Wave 1 == base_hp.
static func enemy_hp(wave: int, base_hp: int, growth: float) -> int:
	return int(round(base_hp * pow(growth, wave - 1)))


## Enemy contact damage in `wave`. Flat in M1; a scaling hook for later.
static func enemy_damage(wave: int, base_damage: int) -> int:
	return base_damage
