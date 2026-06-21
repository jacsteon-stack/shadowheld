## Balance-sim smoke — runs the REAL headless sim binary on a tiny sweep and
## asserts its CSV contract + monotonic depth.
##   - The frozen CSV header is the first non-blank line.
##   - Every data row has exactly 9 fields, all the right types, build_level in
##     {0,10}, and there are `runs` rows per build (2+2 = 4 data rows).
##   - mean(waves_cleared | level 10) > mean(waves_cleared | level 0)
##     ("higher meta levels reach strictly deeper (more waves cleared) on average").
## Exits non-zero on any failure.
##
## Run with:  godot --headless --path . --script tests/integration_balance_sim.gd
extends SceneTree

const SIM_SCRIPT: String = "res://scripts/tools/balance_sim.gd"
const RUNS: int = 2
const HEADER: String = "build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died"

var _failures: Array[String] = []


func _process(_delta: float) -> bool:
	# Re-invoke godot as a child process running the sim against THIS project. We
	# use OS.execute (blocking) so the whole smoke completes in this single frame.
	var godot_bin: String = OS.get_executable_path()
	var args: PackedStringArray = [
		"--headless", "--path", ".", "--script", SIM_SCRIPT,
		"--", "runs=%d" % RUNS, "levels=0,10",
	]
	var out: Array = []
	var code: int = OS.execute(godot_bin, args, out, true)
	var stdout: String = ""
	if not out.is_empty():
		stdout = String(out[0])

	_assert(code == 0, "sim process exited 0 (code=%d)" % code)
	_assert(stdout.find(HEADER) != -1, "stdout contains the frozen CSV header")

	# Parse the CSV: collect every well-formed 9-field data row (skip the header,
	# the per-build mean summary lines, and any blank/log lines).
	var rows: Array = []                          # Array of parsed field dicts
	for raw_line: String in stdout.split("\n", false):
		var line: String = raw_line.strip_edges()
		if line == "" or line == HEADER:
			continue
		var parts: PackedStringArray = line.split(",", false)
		if parts.size() != 9:
			continue                              # summary/log line — not a data row
		# A data row's first field is an int (build_level); summary lines won't be.
		if not parts[0].is_valid_int():
			continue
		var row: Dictionary = _parse_row(parts)
		if not row.is_empty():
			rows.append(row)

	_assert(rows.size() == RUNS * 2, "got runs*levels data rows (=%d, expected %d)" % [rows.size(), RUNS * 2])

	# Field-type / domain checks on every row.
	var lvl0_waves: Array[int] = []
	var lvl10_waves: Array[int] = []
	for row: Dictionary in rows:
		var lvl: int = int(row["build_level"])
		_assert(lvl == 0 or lvl == 10, "build_level in {0,10} (got %d)" % lvl)
		_assert(int(row["floors_cleared"]) >= 0, "floors_cleared >= 0 (got %d)" % int(row["floors_cleared"]))
		_assert(int(row["waves_cleared"]) >= 0, "waves_cleared >= 0 (got %d)" % int(row["waves_cleared"]))
		_assert(int(row["bosses_killed"]) >= 0, "bosses_killed >= 0 (got %d)" % int(row["bosses_killed"]))
		_assert(int(row["essence_earned"]) >= 0, "essence_earned >= 0 (got %d)" % int(row["essence_earned"]))
		_assert(int(row["gold_banked"]) >= 0, "gold_banked >= 0 (got %d)" % int(row["gold_banked"]))
		_assert(int(row["ticks"]) > 0, "ticks > 0 (got %d)" % int(row["ticks"]))
		_assert(row["died"] == "true" or row["died"] == "false", "died is a bool literal (got '%s')" % str(row["died"]))
		if lvl == 0:
			lvl0_waves.append(int(row["waves_cleared"]))
		elif lvl == 10:
			lvl10_waves.append(int(row["waves_cleared"]))

	_assert(lvl0_waves.size() == RUNS, "level 0 has runs rows (=%d)" % lvl0_waves.size())
	_assert(lvl10_waves.size() == RUNS, "level 10 has runs rows (=%d)" % lvl10_waves.size())

	var mean0: float = _mean(lvl0_waves)
	var mean10: float = _mean(lvl10_waves)
	_assert(mean10 > mean0,
		"mean waves_cleared(level 10) > level 0 — measurably deeper (%.2f > %.2f)" % [mean10, mean0])

	_finish()
	return true


## Map a 9-field row onto the frozen column names.
func _parse_row(parts: PackedStringArray) -> Dictionary:
	if not (parts[0].is_valid_int() and parts[1].is_valid_int() and parts[2].is_valid_int()
			and parts[3].is_valid_int() and parts[4].is_valid_int() and parts[5].is_valid_int()
			and parts[6].is_valid_int() and parts[7].is_valid_int()):
		return {}
	return {
		"build_level": parts[0],
		"seed": parts[1],
		"floors_cleared": parts[2],
		"waves_cleared": parts[3],
		"bosses_killed": parts[4],
		"essence_earned": parts[5],
		"gold_banked": parts[6],
		"ticks": parts[7],
		"died": parts[8].strip_edges(),
	}


func _mean(values: Array[int]) -> float:
	if values.is_empty():
		return 0.0
	var total: int = 0
	for v: int in values:
		total += v
	return float(total) / float(values.size())


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("FAIL  %s" % msg)
	else:
		print("ok    %s" % msg)


func _finish() -> void:
	if _failures.is_empty():
		print("\nBalance-sim smoke OK.")
		quit(0)
	else:
		print("\n%d failure(s)." % _failures.size())
		quit(1)
