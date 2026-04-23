## Base class for M0 test suites. Each test_*.gd extends this, defines test_*
## methods, and the runner instantiates one per suite and dispatches.
##
## Assertion helpers record failures onto `failures` rather than aborting, so a
## single failed assert in a test doesn't mask later tests in the same method.
## If you want a hard stop on first fail within a method, use `assert()` directly.
class_name TestCase
extends RefCounted

var failures: Array[String] = []
var _current_test: String = ""


## Called before every test_* method.
func before_each() -> void:
	pass


## Called after every test_* method.
func after_each() -> void:
	pass


func _set_current_test(name: String) -> void:
	_current_test = name


func assert_eq(expected: Variant, actual: Variant, msg: String = "") -> void:
	if expected != actual:
		failures.append("%s: assert_eq failed — expected %s, got %s %s" % [_current_test, str(expected), str(actual), msg])


func assert_true(value: Variant, msg: String = "") -> void:
	if not value:
		failures.append("%s: assert_true failed %s" % [_current_test, msg])


func assert_false(value: Variant, msg: String = "") -> void:
	if value:
		failures.append("%s: assert_false failed %s" % [_current_test, msg])


func assert_null(value: Variant, msg: String = "") -> void:
	if value != null:
		failures.append("%s: assert_null failed — got %s %s" % [_current_test, str(value), msg])


func assert_not_null(value: Variant, msg: String = "") -> void:
	if value == null:
		failures.append("%s: assert_not_null failed %s" % [_current_test, msg])


func assert_contains(haystack: String, needle: String, msg: String = "") -> void:
	if haystack.find(needle) < 0:
		failures.append("%s: assert_contains failed — '%s' not found in '%s' %s" % [_current_test, needle, haystack, msg])


func fail(msg: String) -> void:
	failures.append("%s: fail() — %s" % [_current_test, msg])
