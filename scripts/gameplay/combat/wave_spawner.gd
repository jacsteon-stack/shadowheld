## Per-wave spawn drip. Pure logic (RefCounted, no node). The CombatArena owns
## wave numbering, inter-wave delay, clear detection, and win/lose — this only
## answers "how many enemies should appear this tick for the current wave?"
class_name WaveSpawner
extends RefCounted

var _quota: int = 0
var _spawned: int = 0
var _interval: float = 0.5
var _accum: float = 0.0


## Start dripping a wave of `count` enemies, one every `interval` seconds.
func begin_wave(count: int, interval: float) -> void:
	_quota = count
	_spawned = 0
	_interval = maxf(0.0001, interval)
	_accum = 0.0


## Advance by `delta` and return how many enemies to spawn now (0+).
func update(delta: float) -> int:
	if _spawned >= _quota:
		return 0
	_accum += delta
	var n: int = 0
	while _accum >= _interval and _spawned < _quota:
		_accum -= _interval
		_spawned += 1
		n += 1
	return n


## True once every enemy for this wave has been released.
func quota_met() -> bool:
	return _spawned >= _quota
