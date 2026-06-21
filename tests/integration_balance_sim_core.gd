## Balance-sim smoke — the M3a "measurably stronger, at the sim level" proof.
## Loads the sim script at RUNTIME (it references autoload globals as bare
## identifiers, unresolved when a --script SceneTree file first compiles), then:
##   1) checks its pure helpers (parse_args defaults/overrides, uniform_build,
##      CSV header/row/summary shapes), and
##   2) runs a TINY live sweep (runs=2 levels=0,10 floors_cap=12) by calling the
##      sim's own run_build(...) against the real RunController, asserting the CSV
##      is well-formed and mean floors_cleared at level 10 > level 0 (monotonic
##      depth — higher meta reaches strictly deeper on average).
##
## Run with:  godot --headless --path . --script tests/integration_balance_sim_core.gd
extends SceneTree

const BALANCE_SIM_PATH: String = "res://scripts/tools/balance_sim.gd"
const META_UPGRADES_PATH: String = "res://scripts/gameplay/meta/meta_upgrades.gd"

var _failures: Array[String] = []
var _did_work: bool = false


## Work on the first frame, NOT in _initialize(): autoloads (Balance/SaveSystem/
## EventBus) only attach under /root once the SceneTree is running, not during
## _initialize() (see tests/integration_save_roundtrip.gd). Return true to stop.
func _process(_delta: float) -> bool:
	if _did_work:
		return true
	_did_work = true

	var Sim: GDScript = load(BALANCE_SIM_PATH)
	var Meta: GDScript = load(META_UPGRADES_PATH)

	# --- pure helpers ---
	var def: Dictionary = Sim.parse_args(PackedStringArray([]))
	_assert(int(def["runs"]) == 20, "parse_args default runs=20 (got %s)" % str(def["runs"]))
	_assert(Array(def["levels"]) == [0, 2, 5, 8, 10], "parse_args default levels (got %s)" % str(def["levels"]))
	_assert(int(def["floors_cap"]) == 40, "parse_args default floors_cap=40 (got %s)" % str(def["floors_cap"]))
	_assert(String(def["out"]) == "", "parse_args default out='' (got %s)" % str(def["out"]))

	var ov: Dictionary = Sim.parse_args(PackedStringArray(["runs=3", "levels=0,10", "floors_cap=12", "out=res://x.csv"]))
	_assert(int(ov["runs"]) == 3, "parse_args override runs=3 (got %s)" % str(ov["runs"]))
	_assert(Array(ov["levels"]) == [0, 10], "parse_args override levels=[0,10] (got %s)" % str(ov["levels"]))
	_assert(int(ov["floors_cap"]) == 12, "parse_args override floors_cap=12 (got %s)" % str(ov["floors_cap"]))
	_assert(String(ov["out"]) == "res://x.csv", "parse_args override out (got %s)" % str(ov["out"]))

	var build: Dictionary = Sim.uniform_build(5)
	var ids: Array = Meta.TRACK_IDS
	_assert(build.size() == ids.size(), "uniform_build covers all tracks (got %d, want %d)" % [build.size(), ids.size()])
	for id: String in ids:
		_assert(int(build.get(id, -1)) == 5, "uniform_build sets %s=5 (got %s)" % [id, str(build.get(id, -1))])

	_assert(Sim.CSV_HEADER == "build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died",
		"CSV_HEADER exact columns (got '%s')" % Sim.CSV_HEADER)

	var rec: Dictionary = {
		"build_level": 3, "seed": 99, "floors_cleared": 2, "waves_cleared": 21,
		"bosses_killed": 2, "essence_earned": 88, "gold_banked": 140, "ticks": 512, "died": true,
	}
	_assert(Sim.row_csv(rec) == "3,99,2,21,2,88,140,512,true",
		"row_csv exact (got '%s')" % Sim.row_csv(rec))
	_assert(Sim.row_csv(rec).split(",").size() == Sim.CSV_HEADER.split(",").size(),
		"row_csv column count matches header")

	var summ: String = Sim.summary_line(3, [rec, rec])
	_assert(summ.begins_with("# build_level=3"), "summary_line begins '# build_level=3' (got '%s')" % summ)
	_assert(summ.contains("mean_floors=2.00"), "summary_line mean_floors=2.00 (got '%s')" % summ)
	_assert(summ.contains("mean_essence=88.00"), "summary_line mean_essence=88.00 (got '%s')" % summ)

	# --- tiny live sweep against the real RunController (the depth-monotonicity proof) ---
	var sweep: Dictionary = _live_sweep(Sim, [0, 10], 2, 12)
	var lvl0: Array = sweep[0]
	var lvl10: Array = sweep[10]
	_assert(lvl0.size() == 2 and lvl10.size() == 2, "2 runs recorded per level (got %d / %d)" % [lvl0.size(), lvl10.size()])
	for r: Dictionary in lvl0 + lvl10:
		_assert(Sim.row_csv(r).split(",").size() == 9, "each record yields a 9-col CSV row")
		_assert(int(r["essence_earned"]) > 0, "essence earned on death > 0 (got %d)" % int(r["essence_earned"]))
	var mean0: float = _mean_floors(lvl0)
	var mean10: float = _mean_floors(lvl10)
	_assert(mean10 > mean0, "mean floors at level 10 (%.2f) > level 0 (%.2f) — measurably stronger" % [mean10, mean0])

	_finish()
	return true


## Run the sim's own per-build driver against the real controller for a uniform
## sweep, returning { level: Array[record] }. Uses a deep, escalating-enemy config
## so a level-0 build hits its scaling wall sooner than a fully-upgraded level-10
## build — making the depth gap observable in just 2 runs.
func _live_sweep(Sim: GDScript, levels: Array, runs: int, floors_cap: int) -> Dictionary:
	var balance: Node = root.get_node("Balance")
	balance.set_config_for_tests(_sweep_config())
	var save: Node = root.get_node("SaveSystem")
	save.set_save_root_for_tests("user://test_balsim_%d/" % Time.get_ticks_usec())
	save.load_game()

	var out: Dictionary = {}
	for level: int in levels:
		var recs: Array = []
		for i: int in range(runs):
			var rec: Dictionary = Sim.run_build(root, level, 7000 + i, floors_cap)
			recs.append(rec)
		out[level] = recs
	save.clear_save_root_for_tests()
	return out


func _mean_floors(recs: Array) -> float:
	if recs.is_empty():
		return 0.0
	var total: int = 0
	for r: Dictionary in recs:
		total += int(r["floors_cleared"])
	return float(total) / float(recs.size())


## A config that produces a real scaling wall: a modest hero against enemies that
## escalate per floor, so depth is meta-sensitive. Small per-floor waves keep each
## run short enough for a 2-run-per-level smoke.
func _sweep_config() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.gold_cap = 1_000_000_000
	c.essence_cap = 1_000_000_000
	c.m1_hero_max_hp = 60
	c.m1_hero_damage = 40
	c.m1_hero_fire_interval = 0.25
	c.m1_projectile_speed = 320.0
	c.m1_enemy_speed_px_per_unit = 36.0
	c.m1_enemy_contact_interval = 0.5
	c.m1_base_enemy_count = 3
	c.m1_enemy_count_step = 1
	c.m1_spawn_interval = 0.25
	c.m1_validate()
	c.m2_waves_per_floor = 4
	c.m2_floor_count_add = 0
	c.m2_mods_per_floor_min = 0
	c.m2_mods_per_floor_max = 1
	c.m2_floor_hp_growth = 1.35
	c.m2_floor_damage_growth = 1.25
	c.m2_boss_base_hp = 200
	c.m2_boss_contact_damage = 25
	c.m2_boss_summon_count = 1
	c.m2_card_draw_count = 3
	c.m2_validate()
	c.m3_validate()
	return c


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		print("FAIL  %s" % msg)
	else:
		print("ok    %s" % msg)


func _finish() -> void:
	if _failures.is_empty():
		print("\nBalance-sim core smoke OK.")
		quit(0)
	else:
		print("\n%d failure(s)." % _failures.size())
		quit(1)
