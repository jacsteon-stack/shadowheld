## Pure target selection. Duck-types its inputs: each element needs a
## `position: Vector2` and an `alive: bool`. No range gate in M1 — the whole
## arena is in range (see spec §4.1).
class_name Targeting
extends RefCounted


## Nearest living element to `from_pos`, or null if none are alive.
static func nearest(from_pos: Vector2, candidates: Array) -> Object:
	var best: Object = null
	var best_dist_sq: float = INF
	for c: Object in candidates:
		if c == null or not c.alive:
			continue
		var d: float = from_pos.distance_squared_to(c.position)
		if d < best_dist_sq:
			best_dist_sq = d
			best = c
	return best
