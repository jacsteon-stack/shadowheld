## Pure run-pool banking math. The headline 100% (Retreat) / 50% (Death) split
## is a one-liner, but it is unit-pinned because the rule is a milestone exit
## criterion. No engine state — every method is static and headlessly testable.
class_name RunEconomy
extends RefCounted


## Banked gold = floor(max(0, run_gold) * clamp(fraction, 0, 1)), never negative.
static func bank_amount(run_gold: int, fraction: float) -> int:
	return maxi(0, int(floor(float(maxi(0, run_gold)) * clampf(fraction, 0.0, 1.0))))
