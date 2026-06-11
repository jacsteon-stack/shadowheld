## Pure per-floor enemy scaling. Layers a per-floor growth on top of the M1
## per-wave growth (WaveTable). Floor 1 (floor_n == 1) reproduces the M1 numbers
## exactly because pow(growth, 0) == 1.0.
##
## `floor` is a GDScript builtin — the floor index parameter is named `floor_n`
## everywhere. `wave` and `floor_n` are both 1-based.
class_name FloorScaling
extends RefCounted


## Per-enemy HP: base_hp scaled by the wave growth (wave-1) and the floor growth
## (floor_n-1). At floor_n == 1 this equals WaveTable.enemy_hp(wave, base_hp, wave_growth).
static func enemy_hp(base_hp: int, wave: int, floor_n: int, wave_growth: float, floor_growth: float) -> int:
	return int(round(base_hp * pow(wave_growth, wave - 1) * pow(floor_growth, floor_n - 1)))


## Per-enemy contact damage: flat within a floor (per M1), scaled by floor growth.
## At floor_n == 1 this equals base_damage.
static func enemy_damage(base_damage: int, floor_n: int, floor_growth: float) -> int:
	return int(round(base_damage * pow(floor_growth, floor_n - 1)))


## Number of enemies in (wave, floor_n): the M1 linear count, plus a per-floor
## additive term and a modifier additive term. Clamped at 0.
static func enemy_count(base_count: int, step: int, wave: int, floor_n: int, floor_count_add: int, modifier_count_add: int) -> int:
	return maxi(0, base_count + (wave - 1) * step + (floor_n - 1) * floor_count_add + modifier_count_add)
