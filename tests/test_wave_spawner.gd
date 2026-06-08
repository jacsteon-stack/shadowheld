## WaveSpawner — drips a wave's enemies out over time.
extends TestCase


func test_no_spawns_before_an_interval_elapses() -> void:
	var s := WaveSpawner.new()
	s.begin_wave(3, 0.5)
	assert_eq(0, s.update(0.4))


func test_one_spawn_per_interval() -> void:
	var s := WaveSpawner.new()
	s.begin_wave(3, 0.5)
	assert_eq(1, s.update(0.5))
	assert_eq(1, s.update(0.5))


func test_big_delta_releases_multiple_but_caps_at_quota() -> void:
	var s := WaveSpawner.new()
	s.begin_wave(3, 0.5)
	# 2.0s would be 4 intervals, but quota is 3.
	assert_eq(3, s.update(2.0))
	assert_true(s.quota_met())


func test_no_spawns_after_quota_met() -> void:
	var s := WaveSpawner.new()
	s.begin_wave(2, 0.5)
	s.update(10.0)
	assert_eq(0, s.update(10.0))
