## Pure boss-summon cadence. Advances a single idle→telegraph→fire cycle by delta.
## The cycle length is `interval`; the boss is in TELEGRAPH during the last
## `telegraph` seconds of each cycle (so the arena/HUD can flash a warning ring).
## update() returns true on exactly the tick the summon fires, then wraps _t.
## The arena owns the actual add-spawning; this only owns timing/phase.
class_name BossSummonTimer
extends RefCounted

enum Phase { IDLE, TELEGRAPH }

var phase: int = Phase.IDLE
var _interval: float = 6.0
var _telegraph: float = 1.0
var _t: float = 0.0


func _init(interval: float, telegraph: float) -> void:
	_interval = maxf(0.0001, interval)
	_telegraph = clampf(telegraph, 0.0, _interval)
	_t = 0.0
	phase = Phase.IDLE


## Advance by `delta`. Returns true on the fire tick (once per `interval`). After a
## fire, _t wraps by subtracting one interval and phase resets to IDLE. Otherwise
## phase is TELEGRAPH within the last `telegraph` seconds of the cycle, else IDLE.
func update(delta: float) -> bool:
	_t += delta
	if _t >= _interval:
		_t -= _interval
		phase = Phase.IDLE
		return true
	if _t >= (_interval - _telegraph):
		phase = Phase.TELEGRAPH
	else:
		phase = Phase.IDLE
	return false
