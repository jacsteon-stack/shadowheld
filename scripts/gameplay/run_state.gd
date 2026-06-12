## Per-run mutable state, held in memory for the lifetime of one run (no save).
## Owns the floor counter, the at-risk run-gold pool, the deterministic seed
## (per-floor RNG derives from seed + floor), and the accumulated HeroStatBlock
## that card picks mutate. Pure data (RefCounted) — no scene tree.
class_name RunState
extends RefCounted

var floor: int = 1
var run_gold: int = 0
var seed: int = 0
var stat_block: HeroStatBlock


func _init(seed_value: int = 0) -> void:
	seed = seed_value
	stat_block = HeroStatBlock.new()


## Credit `amount` gold into the at-risk run pool. Negative amounts are ignored.
func add_gold(amount: int) -> void:
	run_gold += maxi(0, amount)
