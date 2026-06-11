## BossSummonTimer — pure idle→telegraph→fire cycle. Accumulates delta; reports
## TELEGRAPH within the last `telegraph` seconds of each `interval`-long cycle, and
## update() returns true exactly once per interval (the fire tick), wrapping _t.
extends TestCase


func test_idle_before_telegraph_window() -> void:
	# interval 6, telegraph 1 -> telegraph starts at t >= 5.0.
	var t := BossSummonTimer.new(6.0, 1.0)
	assert_eq(BossSummonTimer.Phase.IDLE, t.phase, "starts idle")
	assert_false(t.update(4.0), "no fire at t=4.0")
	assert_eq(BossSummonTimer.Phase.IDLE, t.phase, "t=4.0 < 5.0 telegraph start -> idle")


func test_telegraph_within_last_telegraph_seconds() -> void:
	var t := BossSummonTimer.new(6.0, 1.0)
	assert_false(t.update(5.0), "t=5.0 is the telegraph boundary, not yet firing")
	assert_eq(BossSummonTimer.Phase.TELEGRAPH, t.phase, "t=5.0 >= (6-1) -> telegraph")


func test_fires_exactly_once_per_interval() -> void:
	var t := BossSummonTimer.new(6.0, 1.0)
	# Walk 0.5s steps across one full 6.0s cycle: exactly one tick fires.
	var fires: int = 0
	for i: int in range(12):              # 12 * 0.5 = 6.0s
		if t.update(0.5):
			fires += 1
	assert_eq(1, fires, "exactly one summon per 6.0s cycle")


func test_wraps_t_and_returns_idle_after_fire() -> void:
	# A delta that overshoots the interval: fire, wrap _t into [0, interval), reset to idle.
	var t := BossSummonTimer.new(6.0, 1.0)
	assert_true(t.update(6.5), "t=6.5 >= interval -> fire this tick")
	assert_eq(BossSummonTimer.Phase.IDLE, t.phase, "phase resets to idle after firing")
	assert_true(t._t < 6.0, "_t wraps below the interval after firing")
	assert_true(is_equal_approx(t._t, 0.5), "6.5 - 6.0 = 0.5 carried over")


func test_two_cycles_fire_twice() -> void:
	var t := BossSummonTimer.new(6.0, 1.0)
	var fires: int = 0
	for i: int in range(24):              # 24 * 0.5 = 12.0s = two cycles
		if t.update(0.5):
			fires += 1
	assert_eq(2, fires, "two full cycles fire twice")
