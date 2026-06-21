## Headless balance sim (M3a, spec §9). A SceneTree --script tool that sweeps
## uniform meta-builds and drives the REAL RunController to its scaling wall
## (never retreat; auto-pick the first card) so the recorded depth is the build's
## ceiling. Emits per-run CSV + a per-build mean summary to stdout (and an out=
## file if given). The CSV columns and policy are frozen by spec §13.
##
## Run with:
##   godot --headless --path . --script scripts/tools/balance_sim.gd -- \
##       runs=20 levels=0,2,5,8,10 floors_cap=40 [out=res://balance.csv]
##
## NO class_name: this is a --script entry point, not a compile-time global. It
## references autoload globals (Balance/SaveSystem/EventBus) and M2/M3 class_names
## ONLY via runtime load() — carrying the M1 deferred-load lesson, exactly as
## tests/integration_run_loop.gd does — so the file compiles standalone at startup.
extends SceneTree

const TICK: float = 0.05
const RUN_CONTROLLER_PATH: String = "res://scripts/gameplay/run_controller.gd"
const META_UPGRADES_PATH: String = "res://scripts/gameplay/meta/meta_upgrades.gd"

const CSV_HEADER: String = "build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died"

# Per-run safety stop: ticks. A build that somehow never dies is recorded as
# died=false once it hits floors_cap OR this tick ceiling, and flagged by died.
const MAX_TICKS_PER_RUN: int = 200000

var _did_work: bool = false


## Do all work on the first frame, NOT in _initialize(): autoloads (Balance/
## SaveSystem/EventBus) only attach under /root once the SceneTree is running,
## not during _initialize() (see tests/integration_save_roundtrip.gd). Returning
## true stops the main loop.
func _process(_delta: float) -> bool:
	if _did_work:
		return true
	_did_work = true

	var argv: PackedStringArray = _user_args()
	var opts: Dictionary = parse_args(argv)
	var runs: int = int(opts["runs"])
	var levels: Array = Array(opts["levels"])
	var floors_cap: int = int(opts["floors_cap"])
	var out_path: String = String(opts["out"])

	# Wire a fresh, isolated save so the production meta-injection path is used and
	# no real player save is touched. (load_game() resets current to a fresh save.)
	var save: Node = root.get_node("SaveSystem")
	save.set_save_root_for_tests("user://balance_sim_%d/" % Time.get_ticks_usec())
	save.load_game()

	var lines: Array[String] = []
	lines.append(CSV_HEADER)
	print(CSV_HEADER)

	var summaries: Array[String] = []
	for level: int in levels:
		var recs: Array = []
		for i: int in range(runs):
			var rec: Dictionary = run_build(root, int(level), int(level) * 100000 + i, floors_cap)
			recs.append(rec)
			var row: String = row_csv(rec)
			lines.append(row)
			print(row)
		var summary: String = summary_line(int(level), recs)
		summaries.append(summary)
		lines.append(summary)
		print(summary)

	save.clear_save_root_for_tests()

	if out_path != "":
		_write_out(out_path, lines)
		print("# wrote %s (%d lines)" % [out_path, lines.size()])

	quit(0)
	return true


## Args after the literal `--`. OS.get_cmdline_user_args() returns exactly those
## (Godot strips its own flags and the `--`), so we don't hand-scan argv.
func _user_args() -> PackedStringArray:
	return PackedStringArray(OS.get_cmdline_user_args())


## Parse `key=value` tokens. Unknown keys are ignored; missing keys take the
## spec defaults. `levels` is a comma list of ints. Returns:
##   { "runs": int, "levels": Array[int], "floors_cap": int, "out": String }
static func parse_args(argv: PackedStringArray) -> Dictionary:
	var opts: Dictionary = {
		"runs": 20,
		"levels": [0, 2, 5, 8, 10],
		"floors_cap": 40,
		"out": "",
	}
	for token: String in argv:
		var eq: int = token.find("=")
		if eq < 0:
			continue
		var key: String = token.substr(0, eq)
		var val: String = token.substr(eq + 1)
		match key:
			"runs":
				opts["runs"] = maxi(1, int(val))
			"floors_cap":
				opts["floors_cap"] = maxi(1, int(val))
			"out":
				opts["out"] = val
			"levels":
				var parsed: Array[int] = []
				for part: String in val.split(",", false):
					parsed.append(int(part.strip_edges()))
				if not parsed.is_empty():
					opts["levels"] = parsed
	return opts


## A uniform meta build: every MetaUpgrades.TRACK_IDS key at `level`. Loaded at
## runtime to keep this file compilable standalone.
static func uniform_build(level: int) -> Dictionary:
	var Meta: GDScript = load(META_UPGRADES_PATH)
	var build: Dictionary = {}
	for id: String in Meta.TRACK_IDS:
		build[id] = level
	return build


## Drive ONE run of the real RunController under a uniform `level` build and a
## deterministic `seed`, never retreating and auto-picking the first card, until
## the hero dies or `floors_cap`/MAX_TICKS_PER_RUN is reached. Returns a record:
##   { build_level, seed, floors_cleared, waves_cleared, bosses_killed,
##     essence_earned, gold_banked, ticks, died }
## Injects the build via SaveSystem.current.meta_upgrade_levels BEFORE add_child
## so RunController._ready applies it through the production §6 path. The caller
## owns the save root (set_save_root_for_tests/load_game) so `current` is fresh.
static func run_build(tree_root: Node, level: int, seed_value: int, floors_cap: int) -> Dictionary:
	var save: Node = tree_root.get_node("SaveSystem")
	# Fresh meta state for THIS run; the build is the whole permanent layer.
	save.current.meta_upgrade_levels = uniform_build(level)

	# Capture run-end grants. The controller emits run_banked then essence_earned
	# exactly once at _end_run; connect on EventBus and disconnect after.
	var bus: Node = tree_root.get_node("EventBus")
	var captured: Dictionary = {"essence": 0, "gold": 0, "got_essence": false, "got_banked": false, "run_died": false}
	var on_essence: Callable = func(amount: int) -> void:
		captured["essence"] = amount
		captured["got_essence"] = true
	var on_banked: Callable = func(amount: int, run_died: bool) -> void:
		captured["gold"] = amount
		captured["run_died"] = run_died
		captured["got_banked"] = true
	bus.essence_earned.connect(on_essence)
	bus.run_banked.connect(on_banked)

	var controller_script: GDScript = load(RUN_CONTROLLER_PATH)
	var controller: Node = controller_script.new()
	controller.set("injected_seed", seed_value)
	tree_root.add_child(controller)

	var ticks: int = 0
	while true:
		controller._physics_process(TICK)
		ticks += 1
		_auto_pick_first_card(controller)
		_auto_continue_or_retreat_at_cap(controller, floors_cap)
		# Run ended (death or retreat-at-cap):
		# run_banked fired exactly once. essence_earned fires right after it.
		if captured["got_banked"]:
			break
		# Runaway safety stop (should rarely trigger since retreat-at-cap handles
		# the floors_cap bound, and the config's boss damage kills the hero otherwise).
		if ticks >= MAX_TICKS_PER_RUN:
			break

	var rs2: Object = controller.get("run_state")
	var floors_cleared: int = int(rs2.floors_cleared) if rs2 != null else 0
	var waves_cleared: int = int(rs2.waves_cleared) if rs2 != null else 0
	var bosses_killed: int = int(rs2.bosses_killed) if rs2 != null else 0

	bus.essence_earned.disconnect(on_essence)
	bus.run_banked.disconnect(on_banked)
	controller.queue_free()

	return {
		"build_level": level,
		"seed": seed_value,
		"floors_cleared": floors_cleared,
		"waves_cleared": waves_cleared,
		"bosses_killed": bosses_killed,
		"essence_earned": int(captured["essence"]),
		"gold_banked": int(captured["gold"]),
		"ticks": ticks,
		"died": bool(captured["run_died"]),
	}


## When a card overlay is up, pick its first eligible card (fixed policy). Reads
## the same is_showing()/first_card_id()/card_picked seam integration_run_loop uses.
static func _auto_pick_first_card(controller: Node) -> void:
	var overlay: Object = controller.get("choice_card_overlay")
	if overlay == null:
		return
	if overlay.has_method("is_showing") and overlay.is_showing() and overlay.has_method("first_card_id"):
		var id: String = overlay.first_card_id()
		if id != "":
			overlay.card_picked.emit(id)


## At a floor-end Continue/Retreat choice: Continue until the hero would exceed
## `floors_cap`, then Retreat (so the run ends via _end_run(false) and the
## Essence grant is computed from the depth reached). This avoids a zero-essence
## record when a strong build survives past the cap.
static func _auto_continue_or_retreat_at_cap(controller: Node, floors_cap: int) -> void:
	var overlay: Object = controller.get("floor_end_overlay")
	if overlay == null:
		return
	if overlay.has_method("is_showing_continue_retreat") and overlay.is_showing_continue_retreat():
		var rs: Object = controller.get("run_state")
		var floor_now: int = int(rs.floor) if rs != null else 0
		if floor_now >= floors_cap:
			# At or past the cap: retreat to end the run with its Essence grant.
			overlay.retreat_pressed.emit()
		else:
			overlay.continue_pressed.emit()


## One CSV data line for a result record, columns in CSV_HEADER order. `died` is
## lowercased "true"/"false" (stable across locales).
static func row_csv(rec: Dictionary) -> String:
	return "%d,%d,%d,%d,%d,%d,%d,%d,%s" % [
		int(rec["build_level"]),
		int(rec["seed"]),
		int(rec["floors_cleared"]),
		int(rec["waves_cleared"]),
		int(rec["bosses_killed"]),
		int(rec["essence_earned"]),
		int(rec["gold_banked"]),
		int(rec["ticks"]),
		"true" if bool(rec["died"]) else "false",
	]


## A trailing `# build_level=L mean_floors=F.FF mean_essence=E.EE (n=N)` line.
static func summary_line(level: int, recs: Array) -> String:
	var n: int = recs.size()
	var floors_total: int = 0
	var essence_total: int = 0
	for r: Dictionary in recs:
		floors_total += int(r["floors_cleared"])
		essence_total += int(r["essence_earned"])
	var mean_floors: float = float(floors_total) / float(n) if n > 0 else 0.0
	var mean_essence: float = float(essence_total) / float(n) if n > 0 else 0.0
	return "# build_level=%d mean_floors=%.2f mean_essence=%.2f (n=%d)" % [level, mean_floors, mean_essence, n]


func _write_out(out_path: String, lines: Array[String]) -> void:
	var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		push_error("balance_sim: could not open %s for write (err %d)" % [out_path, FileAccess.get_open_error()])
		return
	for line: String in lines:
		f.store_line(line)
	f.close()
