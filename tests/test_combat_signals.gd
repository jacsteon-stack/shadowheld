## EventBus — M1 combat signals exist and carry the right args.
extends TestCase

var _bus: Node
var _log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_log = []


func test_wave_started_signal_exists() -> void:
	assert_true(_bus.has_signal("wave_started"))


func test_wave_cleared_signal_exists() -> void:
	assert_true(_bus.has_signal("wave_cleared"))


func test_player_health_changed_signal_exists() -> void:
	assert_true(_bus.has_signal("player_health_changed"))


func test_wave_started_emits_number_and_total() -> void:
	var cb := func(n: int, total: int) -> void: _log.append([n, total])
	_bus.wave_started.connect(cb)
	_bus.wave_started.emit(2, 5)
	_bus.wave_started.disconnect(cb)
	assert_eq([[2, 5]], _log)


func test_player_health_changed_emits_current_and_max() -> void:
	var cb := func(cur: int, mx: int) -> void: _log.append([cur, mx])
	_bus.player_health_changed.connect(cb)
	_bus.player_health_changed.emit(80, 100)
	_bus.player_health_changed.disconnect(cb)
	assert_eq([[80, 100]], _log)
