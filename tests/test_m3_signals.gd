## EventBus — M3a meta-loop signals exist and carry the right args.
extends TestCase

var _bus: Node
var _log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_log = []


func test_essence_earned_signal_exists() -> void:
	assert_true(_bus.has_signal("essence_earned"))


func test_meta_upgrade_purchased_signal_exists() -> void:
	assert_true(_bus.has_signal("meta_upgrade_purchased"))


func test_essence_earned_emits_amount() -> void:
	var cb := func(amount: int) -> void: _log.append(amount)
	_bus.essence_earned.connect(cb)
	_bus.essence_earned.emit(37)
	_bus.essence_earned.disconnect(cb)
	assert_eq([37], _log)


func test_meta_upgrade_purchased_emits_track_and_level() -> void:
	var cb := func(track_id: String, new_level: int) -> void: _log.append([track_id, new_level])
	_bus.meta_upgrade_purchased.connect(cb)
	_bus.meta_upgrade_purchased.emit("vitality", 3)
	_bus.meta_upgrade_purchased.disconnect(cb)
	assert_eq([["vitality", 3]], _log)
