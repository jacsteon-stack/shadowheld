## Minimal GDScript test runner. Loads every `test_*.gd` script in `res://tests/`,
## instantiates it, calls every method matching `^test_`, and prints PASS/FAIL.
##
## Usage (headless, CI-friendly):
##   godot --headless --path . tests/test_runner.tscn
##
## Exits with code 0 on success, 1 on any failure. Intentionally lightweight —
## upgrade to GUT (https://github.com/bitwes/Gut) when the suite outgrows this
## (~50+ tests, fixtures, mocking needs).
extends Node

const TESTS_DIR: String = "res://tests/"
const TEST_SCRIPT_PATTERN: String = "test_"

var _total_tests: int = 0
var _total_failures: int = 0
var _suite_durations_ms: Array[int] = []


func _ready() -> void:
	print("")
	print("=== Shadowheld test runner ===")
	print("")
	_discover_and_run()
	print("")
	print("=== Summary ===")
	print("Total tests: %d" % _total_tests)
	print("Failures:    %d" % _total_failures)
	if _suite_durations_ms.size() > 0:
		print("Wall-clock:  %d ms" % _suite_durations_ms.reduce(func(a, b): return a + b, 0))
	print("")

	var exit_code: int = 1 if _total_failures > 0 else 0
	get_tree().quit(exit_code)


func _discover_and_run() -> void:
	var dir: DirAccess = DirAccess.open(TESTS_DIR)
	if dir == null:
		push_error("Test runner: could not open %s" % TESTS_DIR)
		_total_failures = 1
		return

	dir.list_dir_begin()
	var name: String = dir.get_next()
	var scripts: Array[String] = []
	while name != "":
		if not dir.current_is_dir() \
				and name.begins_with(TEST_SCRIPT_PATTERN) \
				and name.ends_with(".gd") \
				and name != "test_runner.gd" \
				and name != "test_case.gd":
			scripts.append(TESTS_DIR + name)
		name = dir.get_next()
	dir.list_dir_end()
	scripts.sort()

	for path: String in scripts:
		_run_suite(path)


func _run_suite(script_path: String) -> void:
	var script: GDScript = load(script_path) as GDScript
	if script == null:
		push_error("Test runner: failed to load %s" % script_path)
		_total_failures += 1
		return

	var instance: Object = script.new()
	if instance == null or not (instance is TestCase):
		push_error("Test runner: %s does not extend TestCase, skipping" % script_path)
		_total_failures += 1
		return

	var suite_name: String = script_path.get_file().get_basename()
	print("--- %s ---" % suite_name)
	var suite_start: int = Time.get_ticks_msec()

	var method_list: Array = script.get_script_method_list()
	var test_methods: Array[String] = []
	for info: Dictionary in method_list:
		var m: String = info["name"]
		if m.begins_with("test_"):
			test_methods.append(m)
	test_methods.sort()

	for method_name: String in test_methods:
		_total_tests += 1
		var case: TestCase = instance as TestCase
		case._set_current_test(method_name)
		case.failures = []

		var caught_error: String = ""
		# Godot doesn't have try/catch; assertion helpers record failures,
		# engine errors will surface in the log separately.
		case.before_each()
		instance.call(method_name)
		case.after_each()

		if case.failures.is_empty():
			print("  PASS  %s" % method_name)
		else:
			_total_failures += case.failures.size()
			print("  FAIL  %s" % method_name)
			for f: String in case.failures:
				print("        %s" % f)

	var suite_ms: int = Time.get_ticks_msec() - suite_start
	_suite_durations_ms.append(suite_ms)
