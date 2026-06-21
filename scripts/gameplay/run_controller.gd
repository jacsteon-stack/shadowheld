## Root of run.tscn (M2). The run-level state machine above the per-floor
## CombatArena tick-sim. Owns RunState, drives the Arena via _physics_process,
## tallies kill gold into the at-risk run pool, and (Tasks 25/26) runs the card
## picks, floor-end continue/retreat, and banking.
##
## Pausing is gameplay-level: in CARD_PICK / FLOOR_END / ENDED the Arena simply
## isn't ticked (no get_tree().paused), so overlays stay interactive.
extends Node2D

const MAIN_MENU_SCENE_PATH: String = "res://scenes/main_menu.tscn"
const DEFAULT_SEED: int = 1337

enum RunPhase { FLOOR_INTRO, FIGHTING, CARD_PICK, BOSS, FLOOR_END, ENDED }

var _cfg: BalanceConfig
var run_state: RunState
var _modifiers: FloorModifiers

var _arena: CombatArena
var _hud: CombatHud
var choice_card_overlay: ChoiceCardOverlay
var floor_end_overlay: FloorEndOverlay

var _phase: int = RunPhase.FLOOR_INTRO
var _wave: int = 0
var _pending_after: String = ""
var _rng := RandomNumberGenerator.new()

## Essence-Find multiplier (M3a). Cached once at run start from the permanent
## Attunement track and applied to the end-of-run Essence grant in _end_run.
var _essence_find_mult: float = 1.0

## Test seam: when >= 0, overrides DEFAULT_SEED (integration_run_loop sets this via
## `.set("injected_seed", ...)` before the node enters the tree, i.e. before _ready).
var injected_seed: int = -1


func _ready() -> void:
	# Read the live Balance.config (the single config source) rather than load()ing
	# the .tres directly: load() returns the cached disk resource and would bypass
	# the Balance.set_config_for_tests() seam the integration tests rely on.
	_cfg = Balance.config
	_cfg.m1_validate()
	_cfg.m2_validate()
	_cfg.m3_validate()

	var seed_value: int = injected_seed if injected_seed >= 0 else DEFAULT_SEED
	run_state = RunState.new(seed_value)
	_rng.seed = run_state.seed

	# Fold the permanent meta-upgrade layer into the run's starting stat block
	# (Approach 1): the meta levels become the base that per-run cards stack onto,
	# and effective() already reads the whole stack — so Hero/Arena/HUD are unchanged.
	var meta_levels: Dictionary = SaveSystem.current.meta_upgrade_levels
	MetaUpgrades.apply_to_stat_block(meta_levels, run_state.stat_block, _cfg)
	_essence_find_mult = MetaUpgrades.essence_find_mult(meta_levels, _cfg)

	_arena = CombatArena.new()
	add_child(_arena)
	_arena.configure(_cfg, _play_rect())

	_hud = CombatHud.new()
	_hud.setup(_cfg, _cfg.m2_waves_per_floor)
	add_child(_hud)
	_hud.nova_pressed.connect(func() -> void: _arena.nova())

	choice_card_overlay = ChoiceCardOverlay.new()
	add_child(choice_card_overlay)
	choice_card_overlay.card_picked.connect(_on_card_picked)

	floor_end_overlay = FloorEndOverlay.new()
	add_child(floor_end_overlay)
	floor_end_overlay.continue_pressed.connect(_on_continue_pressed)
	floor_end_overlay.retreat_pressed.connect(_on_retreat_pressed)
	floor_end_overlay.dismissed.connect(_on_summary_dismissed)

	EventBus.enemy_killed.connect(_on_enemy_killed)
	EventBus.run_started.emit()
	_begin_floor()


func _physics_process(delta: float) -> void:
	if _phase != RunPhase.FIGHTING and _phase != RunPhase.BOSS:
		return
	_arena.tick(delta)
	_hud.update_enemies_left(_arena.alive_enemy_count())
	if not _arena.hero_alive():
		_end_run(true)
	elif _arena.current_wave_cleared():
		_on_wave_cleared()


func _play_rect() -> Rect2:
	# Full viewport minus top HUD band and bottom button band (M1 values).
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var top_band: float = 110.0
	var bottom_band: float = 220.0
	return Rect2(Vector2(0, top_band), Vector2(vp.x, vp.y - top_band - bottom_band))


func _begin_floor() -> void:
	var rng: RandomNumberGenerator = FloorGenerator.make_rng(run_state.seed, run_state.floor)
	var plan: Dictionary = FloorGenerator.generate(run_state.floor, rng, _cfg)
	_modifiers = FloorModifiers.new(plan.modifiers, _cfg)
	EventBus.floor_started.emit(run_state.floor, plan.modifiers)
	_arena.begin_floor(plan, _modifiers, run_state.stat_block)
	_sync_hud_nova_cooldown()
	_wave = 1
	_arena.start_wave(1)
	_phase = RunPhase.BOSS if _wave == _cfg.m2_waves_per_floor else RunPhase.FIGHTING


func _on_wave_cleared() -> void:
	EventBus.wave_cleared.emit(_wave)
	if _wave == _cfg.m2_waves_per_floor:
		run_state.floors_cleared += 1
		run_state.bosses_killed += 1
		EventBus.floor_cleared.emit(run_state.floor)
		_open_card_pick("floor_end")
	else:
		run_state.waves_cleared += 1
		if _wave % 5 == 0:
			_open_card_pick("next_wave")
		else:
			_advance_wave()


func _advance_wave() -> void:
	_wave += 1
	_arena.start_wave(_wave)
	_phase = RunPhase.BOSS if _wave == _cfg.m2_waves_per_floor else RunPhase.FIGHTING


func _on_enemy_killed(data: EnemyData, _wave_n: int) -> void:
	if data == null:
		return
	var g: int = data.gold_reward if data.gold_reward > 0 else _cfg.stub_gold_per_kill
	g = int(round(g * _modifiers.gold_mult))
	run_state.add_gold(g)
	EventBus.run_gold_changed.emit(run_state.run_gold)


# -------- card pick --------

func _open_card_pick(after: String) -> void:
	_phase = RunPhase.CARD_PICK
	_pending_after = after
	var ids: PackedStringArray = CardPool.draw(_rng, _cfg.m2_card_draw_count, run_state.stat_block, _cfg)
	if ids.is_empty():
		# Nothing eligible to offer (all caps reached): skip straight to resume.
		_resume_after_card()
		return
	choice_card_overlay.show_cards(ids)


func _on_card_picked(card_id: String) -> void:
	if _phase != RunPhase.CARD_PICK:
		return
	CardPool.apply(card_id, run_state.stat_block, _cfg)
	_arena.apply_stat_block(run_state.stat_block)
	_sync_hud_nova_cooldown()
	if card_id == "vitality":
		_arena.hero_heal(_cfg.m2_card_max_hp_step)
	EventBus.card_chosen.emit(card_id)
	choice_card_overlay.hide_overlay()
	_resume_after_card()


func _resume_after_card() -> void:
	if _pending_after == "floor_end":
		_open_floor_end()
	else:
		_advance_wave()


## Push the hero's current effective() Nova cooldown into the HUD, which owns the
## live cooldown gate. Without this the quick_nova card lowers nova_cooldown_mult
## but the in-game cooldown stays pinned at cfg.m1_nova_cooldown.
func _sync_hud_nova_cooldown() -> void:
	var eff: Dictionary = run_state.stat_block.effective(_cfg)
	_hud.set_nova_cooldown(float(eff["nova_cooldown"]))


# -------- floor end + banking --------

func _open_floor_end() -> void:
	_phase = RunPhase.FLOOR_END
	floor_end_overlay.show_continue_retreat(run_state.run_gold)


func _on_continue_pressed() -> void:
	if _phase != RunPhase.FLOOR_END:
		return
	floor_end_overlay.hide_overlay()
	run_state.floor += 1
	_begin_floor()


func _on_retreat_pressed() -> void:
	if _phase != RunPhase.FLOOR_END:
		return
	floor_end_overlay.hide_overlay()
	_end_run(false)


func _end_run(died: bool) -> void:
	if _phase == RunPhase.ENDED:
		return
	_phase = RunPhase.ENDED
	var frac: float = _cfg.m2_death_bank_fraction if died else 1.0
	var banked: int = RunEconomy.bank_amount(run_state.run_gold, frac)
	CurrencyWallet.add(Enums.CurrencyType.GOLD, banked)
	EventBus.run_banked.emit(banked, died)
	EventBus.run_ended.emit(died)

	# M3a: award Essence scaled to run depth (paid on every run end, win or lose;
	# a death still pays for the waves cleared, satisfying "dying upgrades you").
	var essence: int = EssenceReward.essence_for_run(
		run_state.floors_cleared, run_state.waves_cleared, run_state.bosses_killed,
		_essence_find_mult, _cfg)
	CurrencyWallet.add(Enums.CurrencyType.ESSENCE, essence)
	SaveSystem.current.essence_lifetime += essence
	EventBus.essence_earned.emit(essence)

	floor_end_overlay.show_summary(banked, essence, run_state.floor)


func _on_summary_dismissed() -> void:
	EventBus.scene_transition_requested.emit(MAIN_MENU_SCENE_PATH)
