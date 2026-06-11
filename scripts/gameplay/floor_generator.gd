## Pure, seeded floor-plan generation. Deterministic from (seed, floor): the
## controller calls make_rng(seed, floor) then generate(floor, rng, cfg). The
## returned FloorPlan is a plain Dictionary (no WaveData/EnemyRoll resources) so
## it is trivially serialisable and unit-testable.
##
## FloorPlan shape (FROZEN):
##   {
##     "floor": int,
##     "modifiers": PackedStringArray,           # distinct catalog ids
##     "boss_id": "boss",
##     "waves": Array,                            # length cfg.m2_waves_per_floor
##   }
## waves[0 .. n-2] are compositions: Array of { "archetype_id": String, "count": int }
## over only "swarmer"/"runner"/"brute". waves[n-1] is the boss sentinel { "boss": true }.
##
## ARCHETYPE-MIX ALGORITHM (deterministic, documented):
##   Each non-boss wave's total enemy count comes from FloorScaling.enemy_count,
##   seeded with the count_add of the rolled FloorModifiers (so "horde" widens
##   every wave). That total is split across the three archetypes by a weight
##   triple whose runner/brute share grows linearly with a "pressure" value:
##       pressure = (wave - 1) + (floor_n - 1)        # 0-based, monotone in both
##   Weights (floats, never negative):
##       w_swarmer = maxf(0.0, BASE_SWARM - PRESSURE_STEP * pressure)
##       w_runner  = RUNNER_BASE + PRESSURE_STEP * pressure * 0.5
##       w_brute   = BRUTE_BASE  + PRESSURE_STEP * pressure * 0.5
##   As pressure rises, swarmer weight falls and runner+brute rise, so the
##   swarmer SHARE is monotonically non-increasing in both wave and floor — the
##   property the tests assert. Counts are apportioned largest-remainder so the
##   per-archetype counts always sum to exactly `total` and the split is a pure
##   function of (weights, total) — the rng is used ONLY for modifier selection,
##   keeping the composition fully determined by (seed, floor) via make_rng.
##   Zero-weight archetypes are dropped from the composition entirely.
class_name FloorGenerator
extends RefCounted

const _ARCHETYPES: PackedStringArray = ["swarmer", "runner", "brute"]

# Mix-weight tuning. First-pass; deterministic and unit-tested, not a balance knob.
const _BASE_SWARM: float = 1.0
const _RUNNER_BASE: float = 0.15
const _BRUTE_BASE: float = 0.10
const _PRESSURE_STEP: float = 0.07


## RNG seeded so the same (seed_value, floor_n) reproduces an identical stream.
static func make_rng(seed_value: int, floor_n: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + floor_n
	return rng


## Build the FloorPlan for `floor_n` from `rng` and `cfg`. See the file header for
## the frozen shape and the mix algorithm.
static func generate(floor_n: int, rng: RandomNumberGenerator, cfg: BalanceConfig) -> Dictionary:
	var modifiers: PackedStringArray = _roll_modifiers(rng, cfg)
	var mods := FloorModifiers.new(modifiers, cfg)

	var waves: Array = []
	var waves_per_floor: int = cfg.m2_waves_per_floor
	for w: int in range(1, waves_per_floor):
		var total: int = FloorScaling.enemy_count(
			cfg.m1_base_enemy_count, cfg.m1_enemy_count_step, w, floor_n,
			cfg.m2_floor_count_add, mods.enemy_count_add)
		waves.append(_compose_wave(total, w, floor_n))
	waves.append({"boss": true})

	return {
		"floor": floor_n,
		"modifiers": modifiers,
		"boss_id": "boss",
		"waves": waves,
	}


## Roll a distinct subset of FloorModifiers.all_ids(). Count is rng-chosen in
## [min, max] inclusive; ids are drawn without replacement via Fisher–Yates.
static func _roll_modifiers(rng: RandomNumberGenerator, cfg: BalanceConfig) -> PackedStringArray:
	var pool: PackedStringArray = FloorModifiers.all_ids()
	var lo: int = cfg.m2_mods_per_floor_min
	var hi: int = cfg.m2_mods_per_floor_max
	if hi > pool.size():
		hi = pool.size()
	if lo > hi:
		lo = hi
	var count: int = lo if hi <= lo else rng.randi_range(lo, hi)
	# Fisher–Yates partial shuffle of an index list, then take the first `count`.
	var idx: Array = []
	for i: int in range(pool.size()):
		idx.append(i)
	var n: int = idx.size()
	for i: int in range(n):
		var j: int = rng.randi_range(i, n - 1)
		var tmp: int = idx[i]
		idx[i] = idx[j]
		idx[j] = tmp
	var picked: PackedStringArray = []
	for k: int in range(count):
		picked.append(pool[idx[k]])
	return picked


## Split `total` enemies across swarmer/runner/brute by pressure-derived weights,
## using largest-remainder apportionment so the counts sum to exactly `total`.
static func _compose_wave(total: int, wave: int, floor_n: int) -> Array:
	if total <= 0:
		return []
	var pressure: float = float((wave - 1) + (floor_n - 1))
	var weights: PackedFloat32Array = [
		maxf(0.0, _BASE_SWARM - _PRESSURE_STEP * pressure),
		_RUNNER_BASE + _PRESSURE_STEP * pressure * 0.5,
		_BRUTE_BASE + _PRESSURE_STEP * pressure * 0.5,
	]
	var weight_sum: float = 0.0
	for wgt: float in weights:
		weight_sum += wgt
	if weight_sum <= 0.0:
		# Degenerate guard: all swarmer.
		return [{"archetype_id": "swarmer", "count": total}]

	# Floor each ideal share; distribute the remainder to the largest fractions.
	var counts: PackedInt32Array = [0, 0, 0]
	var remainders: PackedFloat32Array = [0.0, 0.0, 0.0]
	var assigned: int = 0
	for i: int in range(weights.size()):
		var ideal: float = float(total) * weights[i] / weight_sum
		var base: int = int(floor(ideal))
		counts[i] = base
		remainders[i] = ideal - float(base)
		assigned += base
	var leftover: int = total - assigned
	while leftover > 0:
		var best: int = 0
		var best_rem: float = -1.0
		for i: int in range(remainders.size()):
			if remainders[i] > best_rem:
				best_rem = remainders[i]
				best = i
		counts[best] += 1
		remainders[best] = -1.0  # never pick the same slot twice
		leftover -= 1

	var comp: Array = []
	for i: int in range(_ARCHETYPES.size()):
		if counts[i] > 0:
			comp.append({"archetype_id": _ARCHETYPES[i], "count": counts[i]})
	return comp
