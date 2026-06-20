## EssenceReward — the pure run→Essence formula. Awarded on EVERY run end (retreat
## AND death), scaled to depth: floors fully cleared, total waves cleared (incl. the
## partial floor where the hero died), and boss kills, then scaled by the Attunement
## "essence find" multiplier and floored to an int. No scene tree — headlessly tested.
class_name EssenceReward
extends RefCounted


## Essence granted for a run. `find_mult` is MetaUpgrades.essence_find_mult(levels, cfg)
## (1.0 with no Attunement). Negative find_mult is clamped to 0 so essence is never
## negative; the result is floored (never rounded up).
static func essence_for_run(floors_cleared: int, waves_cleared: int, bosses_killed: int,
		find_mult: float, cfg: BalanceConfig) -> int:
	var raw: int = cfg.m3_essence_base \
		+ cfg.m3_essence_per_floor * floors_cleared \
		+ cfg.m3_essence_per_wave * waves_cleared \
		+ cfg.m3_essence_per_boss * bosses_killed
	return int(floor(float(raw) * maxf(0.0, find_mult)))
