## EventBus — M2 roguelite signals exist and carry the right args.
extends TestCase

var _bus: Node
var _log: Array = []


func before_each() -> void:
	_bus = Engine.get_main_loop().root.get_node("EventBus")
	_log = []


func test_floor_started_signal_exists() -> void:
	assert_true(_bus.has_signal("floor_started"))


func test_floor_cleared_signal_exists() -> void:
	assert_true(_bus.has_signal("floor_cleared"))


func test_boss_spawned_signal_exists() -> void:
	assert_true(_bus.has_signal("boss_spawned"))


func test_boss_health_changed_signal_exists() -> void:
	assert_true(_bus.has_signal("boss_health_changed"))


func test_card_chosen_signal_exists() -> void:
	assert_true(_bus.has_signal("card_chosen"))


func test_run_gold_changed_signal_exists() -> void:
	assert_true(_bus.has_signal("run_gold_changed"))


func test_run_banked_signal_exists() -> void:
	assert_true(_bus.has_signal("run_banked"))


func test_floor_started_emits_number_and_modifiers() -> void:
	var cb := func(n: int, mods: PackedStringArray) -> void: _log.append([n, mods])
	_bus.floor_started.connect(cb)
	_bus.floor_started.emit(2, PackedStringArray(["frenzy", "horde"]))
	_bus.floor_started.disconnect(cb)
	assert_eq(1, _log.size())
	assert_eq(2, _log[0][0])
	assert_eq(PackedStringArray(["frenzy", "horde"]), _log[0][1])


func test_floor_cleared_emits_number() -> void:
	var cb := func(n: int) -> void: _log.append(n)
	_bus.floor_cleared.connect(cb)
	_bus.floor_cleared.emit(3)
	_bus.floor_cleared.disconnect(cb)
	assert_eq([3], _log)


func test_boss_spawned_emits_max_hp() -> void:
	var cb := func(mx: int) -> void: _log.append(mx)
	_bus.boss_spawned.connect(cb)
	_bus.boss_spawned.emit(800)
	_bus.boss_spawned.disconnect(cb)
	assert_eq([800], _log)


func test_boss_health_changed_emits_current_and_max() -> void:
	var cb := func(cur: int, mx: int) -> void: _log.append([cur, mx])
	_bus.boss_health_changed.connect(cb)
	_bus.boss_health_changed.emit(640, 800)
	_bus.boss_health_changed.disconnect(cb)
	assert_eq([[640, 800]], _log)


func test_card_chosen_emits_id() -> void:
	var cb := func(id: String) -> void: _log.append(id)
	_bus.card_chosen.connect(cb)
	_bus.card_chosen.emit("honed_edge")
	_bus.card_chosen.disconnect(cb)
	assert_eq(["honed_edge"], _log)


func test_run_gold_changed_emits_pool() -> void:
	var cb := func(pool: int) -> void: _log.append(pool)
	_bus.run_gold_changed.connect(cb)
	_bus.run_gold_changed.emit(42)
	_bus.run_gold_changed.disconnect(cb)
	assert_eq([42], _log)


func test_run_banked_emits_amount_and_died() -> void:
	var cb := func(amount: int, died: bool) -> void: _log.append([amount, died])
	_bus.run_banked.connect(cb)
	_bus.run_banked.emit(50, true)
	_bus.run_banked.disconnect(cb)
	assert_eq([[50, true]], _log)
