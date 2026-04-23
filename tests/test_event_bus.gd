## EventBus (autoload signal bus) — verifies signals connect, emit, and deliver
## to multiple subscribers. The bus IS Godot signals so we're really testing
## that the signal names / shapes we've declared exist and work.
extends TestCase


var _tree: SceneTree
var _received: Array = []


func _get_bus() -> Node:
	# Autoload accessed via the scene tree — we can't use the `EventBus` global
	# from here because this class extends RefCounted, not Node.
	return Engine.get_main_loop().root.get_node("EventBus")


func before_each() -> void:
	_received = []


func test_run_started_delivers_to_subscriber() -> void:
	var bus: Node = _get_bus()
	var callable: Callable = Callable(self, "_record_run_started")
	bus.run_started.connect(callable)
	bus.run_started.emit()
	bus.run_started.disconnect(callable)

	assert_eq(1, _received.size(), "should have received one run_started")


func test_run_ended_delivers_payload() -> void:
	var bus: Node = _get_bus()
	var callable: Callable = Callable(self, "_record_run_ended")
	bus.run_ended.connect(callable)
	bus.run_ended.emit(true)
	bus.run_ended.disconnect(callable)

	assert_eq(1, _received.size())
	assert_eq(true, _received[0], "run_ended should carry the died bool")


func test_disconnect_stops_delivery() -> void:
	var bus: Node = _get_bus()
	var callable: Callable = Callable(self, "_record_run_started")
	bus.run_started.connect(callable)
	bus.run_started.emit()
	bus.run_started.disconnect(callable)
	bus.run_started.emit()

	assert_eq(1, _received.size(), "second emit after disconnect should not record")


func test_multiple_subscribers_all_fire() -> void:
	var bus: Node = _get_bus()
	var a: Callable = Callable(self, "_record_a")
	var b: Callable = Callable(self, "_record_b")
	bus.run_started.connect(a)
	bus.run_started.connect(b)
	bus.run_started.emit()
	bus.run_started.disconnect(a)
	bus.run_started.disconnect(b)

	assert_eq(2, _received.size())
	assert_true(_received.has("a") and _received.has("b"))


func test_currency_changed_payload_shape() -> void:
	var bus: Node = _get_bus()
	var callable: Callable = Callable(self, "_record_currency_changed")
	bus.currency_changed.connect(callable)
	bus.currency_changed.emit(Enums.CurrencyType.GOLD, 0, 42)
	bus.currency_changed.disconnect(callable)

	assert_eq(1, _received.size())
	var payload: Array = _received[0]
	assert_eq(Enums.CurrencyType.GOLD, payload[0])
	assert_eq(0, payload[1])
	assert_eq(42, payload[2])


# ---- recorders ----
func _record_run_started() -> void: _received.append("run_started")
func _record_run_ended(died: bool) -> void: _received.append(died)
func _record_a() -> void: _received.append("a")
func _record_b() -> void: _received.append("b")
func _record_currency_changed(type: int, old_value: int, new_value: int) -> void:
	_received.append([type, old_value, new_value])
