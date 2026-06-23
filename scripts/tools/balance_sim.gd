## Headless balance sim (M3a, spec §9). A SceneTree --script tool that sweeps
## uniform meta-builds and drives the REAL RunController to its scaling wall
## (never retreat; auto-pick the first card) so the recorded depth is the build's
## ceiling. Emits per-run CSV + a per-build mean summary to stdout (and an out=
## file if given). The CSV columns and policy are frozen by spec §13.
##
## Run with:
##   godot --headless --path . --script scripts/tools/balance_sim.gd -- \
##       runs=20 levels=0,2,5,8,10 floors_cap=40 [out=res://balance.csv] \
##       [nova=off|auto] [cfg.<knob>=<value> ...]
##
## Tuning seam: any `cfg.<knob>=<value>` token overrides that BalanceConfig knob on
## the live config before the sweep, so candidate configs are tried WITHOUT editing
## balance_config.tres, e.g. `cfg.m1_enemy_hp_growth=1.12 cfg.m2_boss_base_hp=400`.
## `nova=off` (default) is the idle/auto baseline (no Nova); `nova=auto` fires Nova
## on cooldown to model active play. The first stdout line echoes nova + overrides.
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

# Run i uses seed SEED_BASE+i at EVERY meta level — a paired comparison: levels face
# the identical floor plans, modifier rolls, and card draws, so the only difference
# across levels is the meta build. This removes cross-level RNG noise and makes the
# depth-vs-level curve monotonic in expectation (more meta => at least as deep).
const SEED_BASE: int = 1000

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
	var nova_mode: String = String(opts["nova"])
	var overrides: Dictionary = opts["overrides"]

	# Apply candidate-config overrides to the LIVE Balance.config before any run, then
	# re-validate so out-of-range knobs clamp (the controller re-reads Balance.config
	# by reference and re-validates, so this is the single source of truth for the sweep).
	var balance: Node = root.get_node("Balance")
	apply_overrides(balance.config, overrides)
	balance.config.m1_validate()
	balance.config.m2_validate()
	balance.config.m3_validate()

	# Provenance header so a CSV is reproducible from its own first lines.
	var prov: String = "# nova=%s overrides=%s" % [nova_mode, _overrides_repr(overrides)]

	# Wire a fresh, isolated save so the production meta-injection path is used and
	# no real player save is touched. (load_game() resets current to a fresh save.)
	var save: Node = root.get_node("SaveSystem")
	save.set_save_root_for_tests("user://balance_sim_%d/" % Time.get_ticks_usec())
	save.load_game()

	var lines: Array[String] = []
	lines.append(prov)
	print(prov)
	lines.append(CSV_HEADER)
	print(CSV_HEADER)

	var summaries: Array[String] = []
	for level: int in levels:
		var recs: Array = []
		for i: int in range(runs):
			var rec: Dictionary = run_build(root, int(level), SEED_BASE + i, floors_cap, nova_mode)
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
		# nova policy: "off" = idle/auto baseline (no Nova taps — the canonical, most
		# conservative measure); "auto" = fire Nova on cooldown to model active play.
		"nova": "off",
		# Per-knob BalanceConfig overrides, collected from `cfg.<knob>=<value>` tokens
		# and applied to the live Balance.config before the sweep (the tuning seam).
		"overrides": {},
	}
	for token: String in argv:
		var eq: int = token.find("=")
		if eq < 0:
			continue
		var key: String = token.substr(0, eq)
		var val: String = token.substr(eq + 1)
		if key.begins_with("cfg."):
			var knob: String = key.substr(4)
			if knob != "":
				(opts["overrides"] as Dictionary)[knob] = val
			continue
		match key:
			"runs":
				opts["runs"] = maxi(1, int(val))
			"floors_cap":
				opts["floors_cap"] = maxi(1, int(val))
			"out":
				opts["out"] = val
			"nova":
				opts["nova"] = "auto" if val == "auto" else "off"
			"levels":
				var parsed: Array[int] = []
				for part: String in val.split(",", false):
					parsed.append(int(part.strip_edges()))
				if not parsed.is_empty():
					opts["levels"] = parsed
	return opts


## Apply `overrides` (knob_name -> string value) onto `cfg` in place, coercing each
## value to the target property's existing type (int / float / String). Unknown knobs
## are warned and skipped so a typo is loud but non-fatal. This is the tuning seam:
## the CLI applies the parsed overrides to the live Balance.config BEFORE any run, so
## the whole sweep uses the candidate config without editing balance_config.tres.
static func apply_overrides(cfg: BalanceConfig, overrides: Dictionary) -> void:
	for knob: String in overrides.keys():
		var raw: String = String(overrides[knob])
		var current: Variant = cfg.get(knob)
		if current == null:
			push_warning("balance_sim: unknown cfg knob '%s' ignored" % knob)
			continue
		match typeof(current):
			TYPE_INT:
				cfg.set(knob, int(raw))
			TYPE_FLOAT:
				cfg.set(knob, float(raw))
			TYPE_STRING:
				cfg.set(knob, raw)
			_:
				push_warning("balance_sim: knob '%s' has unsupported type %d, ignored" % [knob, typeof(current)])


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
##
## `nova_mode` "off" leaves Nova unused (idle/auto baseline — the most conservative
## measure). "auto" fires Nova whenever it is off cooldown and at least one enemy is
## alive, modeling an engaged player tapping the active ability on cadence. The Nova
## cooldown is re-read from the live effective() each tick so a quick_nova card pick
## shortens it exactly as in game.
static func run_build(tree_root: Node, level: int, seed_value: int, floors_cap: int, nova_mode: String = "off") -> Dictionary:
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

	# Arena handle for the auto-Nova policy (created in controller._ready above).
	var arena: Object = controller.get("_arena")
	# Start Nova ready (the in-game HUD gate is ready at t=0): a large accumulator.
	var nova_timer: float = 1.0e9

	var ticks: int = 0
	while true:
		controller._physics_process(TICK)
		ticks += 1
		if nova_mode == "auto" and arena != null:
			nova_timer += TICK
			if nova_timer >= _effective_nova_cooldown(controller, tree_root) and int(arena.alive_enemy_count()) > 0:
				arena.nova()
				nova_timer = 0.0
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


## The hero's current effective Nova cooldown (seconds), re-derived from the live
## run_state stat block each tick so a quick_nova card pick shortens it just like in
## game. Falls back to a large value (Nova effectively disabled) if state is missing.
static func _effective_nova_cooldown(controller: Node, tree_root: Node) -> float:
	var rs: Object = controller.get("run_state")
	if rs == null:
		return 1.0e9
	var sb: Object = rs.get("stat_block")
	if sb == null:
		return 1.0e9
	var cfg: Object = tree_root.get_node("Balance").get("config")
	var eff: Dictionary = sb.effective(cfg)
	return float(eff["nova_cooldown"])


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


## Compact, deterministic (sorted-key) one-line repr of the override set for the
## provenance header. "{}" when no overrides were given.
static func _overrides_repr(overrides: Dictionary) -> String:
	if overrides.is_empty():
		return "{}"
	var keys: Array = overrides.keys()
	keys.sort()
	var parts: PackedStringArray = []
	for k: String in keys:
		parts.append("%s=%s" % [k, String(overrides[k])])
	return ";".join(parts)


func _write_out(out_path: String, lines: Array[String]) -> void:
	var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		push_error("balance_sim: could not open %s for write (err %d)" % [out_path, FileAccess.get_open_error()])
		return
	for line: String in lines:
		f.store_line(line)
	f.close()
