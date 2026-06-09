## Root of run.tscn. Builds the CombatArena + HUD, wires Nova, drives the fight
## via _physics_process, and on finish shows a tap-to-continue result overlay
## that routes back to the MainMenu through SceneRouter.
extends Node2D

const MAIN_MENU_SCENE_PATH: String = "res://scenes/main_menu.tscn"
const ENEMY_DATA_PATH: String = "res://assets/data/enemies/enemy_example.tres"

var _arena: CombatArena
var _hud: CombatHud
var _finished: bool = false


func _ready() -> void:
	var cfg: BalanceConfig = Balance.config
	cfg.m1_validate()

	var enemy_data: EnemyData = load(ENEMY_DATA_PATH) as EnemyData
	var play_rect: Rect2 = _play_rect()

	_arena = CombatArena.new()
	add_child(_arena)
	_arena.configure(cfg, enemy_data, play_rect)
	_arena.arena_finished.connect(_on_arena_finished)

	_hud = CombatHud.new()
	_hud.setup(cfg, cfg.m1_wave_count)
	add_child(_hud)
	_hud.nova_pressed.connect(func() -> void: _arena.nova())

	_arena.start()


func _physics_process(delta: float) -> void:
	if _finished or _arena == null:
		return
	_arena.tick(delta)
	_hud.update_enemies_left(_arena.alive_enemy_count())


func _play_rect() -> Rect2:
	# Full viewport minus top HUD band and bottom button band.
	var vp: Vector2 = get_viewport().get_visible_rect().size
	var top_band: float = 110.0
	var bottom_band: float = 220.0
	return Rect2(Vector2(0, top_band), Vector2(vp.x, vp.y - top_band - bottom_band))


func _on_arena_finished(player_won: bool) -> void:
	_finished = true
	_show_result(player_won)


func _show_result(player_won: bool) -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.add_child(dim)

	var label := Label.new()
	label.text = "Floor Cleared" if player_won else "Defeated"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 64)
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(label)

	var button := Button.new()
	button.text = "Tap to continue"
	button.custom_minimum_size = Vector2(360, 96)
	button.set_anchors_preset(Control.PRESET_CENTER)
	button.position += Vector2(-180, 120)
	button.pressed.connect(_on_continue)
	layer.add_child(button)


func _on_continue() -> void:
	EventBus.scene_transition_requested.emit(MAIN_MENU_SCENE_PATH)
