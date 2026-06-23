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

	# --- nova mode + cfg.* overrides parsing (tuning-oracle additions) ---
	_assert(String(def["nova"]) == "off", "parse_args default nova='off' (got %s)" % str(def["nova"]))
	_assert((def["overrides"] as Dictionary).is_empty(), "parse_args default overrides={} (got %s)" % str(def["overrides"]))

	var no: Dictionary = Sim.parse_args(PackedStringArray([
		"nova=auto", "cfg.m1_hero_damage=99", "cfg.m2_boss_base_hp=123", "cfg.m1_enemy_hp_growth=1.1",
		"cfg.m2_boss_summon_archetype=brute",
	]))
	_assert(String(no["nova"]) == "auto", "parse_args nova=auto (got %s)" % str(no["nova"]))
	var nov_over: Dictionary = no["overrides"]
	_assert(String(nov_over.get("m1_hero_damage", "")) == "99", "override m1_hero_damage=99 (got %s)" % str(nov_over.get("m1_hero_damage")))
	_assert(String(nov_over.get("m2_boss_base_hp", "")) == "123", "override m2_boss_base_hp=123 (got %s)" % str(nov_over.get("m2_boss_base_hp")))
	_assert(String(nov_over.get("m1_enemy_hp_growth", "")) == "1.1", "override m1_enemy_hp_growth=1.1 (got %s)" % str(nov_over.get("m1_enemy_hp_growth")))
	# String-valued knob survives the cfg.* parse path (not just direct apply_overrides).
	_assert(String(nov_over.get("m2_boss_summon_archetype", "")) == "brute", "override string knob via parse_args (got %s)" % str(nov_over.get("m2_boss_summon_archetype")))
	_assert(String(Sim.parse_args(PackedStringArray(["nova=bogus"]))["nova"]) == "off", "unknown nova value falls back to 'off'")

	# --- apply_overrides mutates a BalanceConfig with type-correct coercion ---
	var oc := BalanceConfig.new()
	Sim.apply_overrides(oc, {"m1_hero_damage": "77", "m1_enemy_hp_growth": "1.08", "m2_boss_summon_archetype": "brute", "nonexistent_knob": "5"})
	_assert(oc.m1_hero_damage == 77, "apply_overrides sets int knob (got %d)" % oc.m1_hero_damage)
	_assert(is_equal_approx(oc.m1_enemy_hp_growth, 1.08), "apply_overrides sets float knob (got %f)" % oc.m1_enemy_hp_growth)
	_assert(oc.m2_boss_summon_archetype == "brute", "apply_overrides sets string knob (got %s)" % oc.m2_boss_summon_archetype)
	# Unknown knob is ignored, not fatal — reaching here without a crash proves it.
	_assert(true, "apply_overrides ignores unknown knob without crashing")

	# apply_overrides does NOT bypass the runtime *_validate() clamps: an out-of-range
	# override is written raw, then clamped when the sim (and RunController) validate.
	var oc2 := BalanceConfig.new()
	Sim.apply_overrides(oc2, {"m1_enemy_hp_growth": "0.5"})  # below the 1.0 floor
	_assert(is_equal_approx(oc2.m1_enemy_hp_growth, 0.5), "override written raw before validate (got %f)" % oc2.m1_enemy_hp_growth)
	oc2.m1_validate()
	_assert(oc2.m1_enemy_hp_growth >= 1.0, "m1_validate clamps an overridden out-of-range knob (got %f)" % oc2.m1_enemy_hp_growth)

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

	# --- live sweep against the real RunController (the depth-monotonicity proof) ---
	var sweep_runs: int = 4
	var sweep_cap: int = 12
	var sweep: Dictionary = _live_sweep(Sim, [0, 10], sweep_runs, sweep_cap)
	var lvl0: Array = sweep[0]
	var lvl10: Array = sweep[10]
	_assert(lvl0.size() == sweep_runs and lvl10.size() == sweep_runs, "%d runs recorded per level (got %d / %d)" % [sweep_runs, lvl0.size(), lvl10.size()])
	for r: Dictionary in lvl0 + lvl10:
		_assert(Sim.row_csv(r).split(",").size() == 9, "each record yields a 9-col CSV row")
		_assert(int(r["essence_earned"]) > 0, "essence earned on death > 0 (got %d)" % int(r["essence_earned"]))
	var mean0: float = _mean_floors(lvl0)
	var mean10: float = _mean_floors(lvl10)
	# Non-vacuity: level 0 must wall WELL below the cap (else both levels saturate and
	# the monotonicity check is meaningless), and level 10 must reach measurably deeper.
	_assert(mean0 < float(sweep_cap) - 2.0, "level 0 walls below the cap — non-vacuous (mean %.2f < cap %d - 2)" % [mean0, sweep_cap])
	_assert(mean10 > mean0, "mean floors at level 10 (%.2f) > level 0 (%.2f) — measurably stronger" % [mean10, mean0])

	# --- nova=auto models the active ability and reaches deeper than nova=off ---
	_nova_ab_test(Sim)

	_finish()
	return true


## Prove the nova=auto policy is wired and helps: under a swarm config a single-
## target hero (nova=off) is overwhelmed early, while firing Nova on cooldown
## (nova=auto) clears far more waves. The FloorPlan layer is paired-seeded (modifier
## rolls + composition + card draws are identical per seed across the two modes), but
## CombatArena's spawn-RING angles are unseeded (a known M2 minor), so this is NOT a
## perfectly deterministic per-run comparison. We therefore SUM over several seeds and
## assert the aggregate auto >> off — a margin (Nova's big AoE vs single-target against
## swarms) far larger than the spawn-angle noise, so the test is robust, not flaky.
func _nova_ab_test(Sim: GDScript) -> void:
	var balance: Node = root.get_node("Balance")
	balance.set_config_for_tests(_nova_config())
	var save: Node = root.get_node("SaveSystem")
	save.set_save_root_for_tests("user://test_balnova_%d/" % Time.get_ticks_usec())
	save.load_game()

	var seeds: Array[int] = [101, 202, 303, 404]
	var off_total: int = 0
	var auto_total: int = 0
	for s: int in seeds:
		off_total += int(Sim.run_build(root, 0, s, 6, "off")["waves_cleared"])
		auto_total += int(Sim.run_build(root, 0, s, 6, "auto")["waves_cleared"])
	save.clear_save_root_for_tests()

	_assert(auto_total > off_total,
		"nova=auto reaches deeper than nova=off over %d seeds (auto waves %d > off waves %d)"
		% [seeds.size(), auto_total, off_total])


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
	# A modest hero (NOT the strong sweep hero of old — that one nearly saturated the
	# cap at every meta level, making the monotonicity proof near-vacuous). This hero
	# walls well below the cap at level 0 so the meta gap is large and observable.
	c.m1_hero_max_hp = 45
	c.m1_hero_damage = 14
	c.m1_hero_fire_interval = 0.35
	c.m1_projectile_speed = 320.0
	# Explicit so this controlled wall is independent of the shipped default (which
	# the M3 balance pass lowered 1.35 -> 1.20); a steep per-wave curve makes level-0
	# wall well before level-10 within the sweep's floors_cap.
	c.m1_enemy_hp_growth = 1.35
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


## A swarm config where single-target DPS alone walls early but Nova (a large AoE
## on a short cooldown) clears whole waves — so nova=auto out-clears nova=off. Flat
## per-wave HP and no modifiers keep it deterministic.
func _nova_config() -> BalanceConfig:
	var c := BalanceConfig.new()
	c.gold_cap = 1_000_000_000
	c.essence_cap = 1_000_000_000
	c.m1_hero_max_hp = 80
	c.m1_hero_damage = 5             # weak single target
	c.m1_hero_fire_interval = 0.4
	c.m1_projectile_speed = 320.0
	c.m1_nova_damage = 400           # one Nova wipes a swarm of low-hp enemies (and the small boss)
	c.m1_nova_cooldown = 2.0
	c.m1_enemy_hp_growth = 1.0       # flat per-wave hp
	c.m1_enemy_speed_px_per_unit = 44.0
	c.m1_enemy_contact_interval = 0.5
	c.m1_base_enemy_count = 10
	c.m1_enemy_count_step = 2
	c.m1_spawn_interval = 0.2
	c.m1_validate()
	c.m2_waves_per_floor = 5
	c.m2_floor_count_add = 0
	c.m2_mods_per_floor_min = 0
	c.m2_mods_per_floor_max = 0
	c.m2_floor_hp_growth = 1.2
	c.m2_floor_damage_growth = 1.1
	c.m2_boss_base_hp = 120
	c.m2_boss_contact_damage = 20
	c.m2_boss_summon_count = 0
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
