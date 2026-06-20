## Combat HUD (M2). A CanvasLayer that subscribes to EventBus and renders HP,
## floor, wave progress, an at-risk run-gold ticker, an enemies-left pill, a boss
## HP bar, and the Nova button.
##
## Each element's position/scale/opacity comes from LAYOUT so a later
## customizable-HUD pass (spec §11/§18) is "feed a different dictionary", not a
## rewrite. M2 ships this one default layout.
##
## M2 changes vs M1: + floor indicator (floor_started), Wave N/10 (total comes
## from wave_started), a boss HP bar (boss_spawned / boss_health_changed), and
## the gold ticker now shows the at-risk run pool (run_gold_changed, not
## currency_changed).
class_name CombatHud
extends CanvasLayer

signal nova_pressed

## Per-element layout. anchor is a Control preset; offset is from that anchor.
const LAYOUT: Dictionary = {
	"hp":       {"offset": Vector2(24, 20),   "scale": 1.0, "opacity": 1.0},
	"floor":    {"offset": Vector2(0, 18),    "scale": 1.0, "opacity": 1.0},
	"wave":     {"offset": Vector2(0, 58),    "scale": 1.0, "opacity": 1.0},
	"gold":     {"offset": Vector2(-24, 20),  "scale": 1.0, "opacity": 1.0},
	"enemies":  {"offset": Vector2(24, 64),   "scale": 1.0, "opacity": 1.0},
	"boss":     {"offset": Vector2(0, 104),   "scale": 1.0, "opacity": 1.0},
	"nova":     {"offset": Vector2(0, -150),  "scale": 1.0, "opacity": 1.0},
}

const BOSS_BAR_SIZE: Vector2 = Vector2(640, 28)
const BOSS_BAR_BG: Color = Color(0.15, 0.05, 0.06, 0.9)
const BOSS_BAR_FILL: Color = Color(0.86, 0.2, 0.24, 1.0)

var _hp_label: Label
var _floor_label: Label
var _wave_label: Label
var _gold_label: Label
var _enemies_label: Label
var _nova_button: Button

var _boss_bar_bg: ColorRect
var _boss_bar_fill: ColorRect

var _nova_cooldown: float = 6.0
var _nova_ready_at: float = 0.0
var _elapsed: float = 0.0
var _total_waves: int = 1
var _floor: int = 1


func setup(cfg: BalanceConfig, total_waves: int) -> void:
	_nova_cooldown = cfg.m1_nova_cooldown
	_total_waves = total_waves


## The live Nova cooldown the gate enforces, in seconds. RunController pushes the
## hero's effective() nova_cooldown here after every card pick / floor start so the
## quick_nova upgrade actually shortens the in-game cooldown (the gate is owned
## here, not by the arena). Clamped to a sane floor.
func set_nova_cooldown(seconds: float) -> void:
	_nova_cooldown = maxf(0.5, seconds)


## Current live Nova cooldown in seconds (the value the gate uses).
func nova_cooldown_seconds() -> float:
	return _nova_cooldown


func _ready() -> void:
	_hp_label = _make_label("hp", Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)
	_floor_label = _make_label("floor", Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	_wave_label = _make_label("wave", Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	_gold_label = _make_label("gold", Control.PRESET_TOP_RIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	_enemies_label = _make_label("enemies", Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)

	_make_boss_bar()

	_nova_button = Button.new()
	_nova_button.text = "NOVA"
	_nova_button.custom_minimum_size = Vector2(180, 96)
	_apply_layout(_nova_button, "nova", Control.PRESET_CENTER_BOTTOM)
	_nova_button.pressed.connect(func() -> void: _on_nova_pressed())
	add_child(_nova_button)

	# Initial text + subscriptions.
	_hp_label.text = "HP --/--"
	_floor_label.text = "Floor %d" % _floor
	_gold_label.text = "Gold 0"
	_enemies_label.text = ""
	_wave_label.text = ""

	EventBus.player_health_changed.connect(_on_health)
	EventBus.floor_started.connect(_on_floor_started)
	EventBus.floor_cleared.connect(_on_floor_cleared)
	EventBus.wave_started.connect(_on_wave_started)
	EventBus.wave_cleared.connect(_on_wave_cleared)
	EventBus.run_gold_changed.connect(_on_run_gold_changed)
	EventBus.boss_spawned.connect(_on_boss_spawned)
	EventBus.boss_health_changed.connect(_on_boss_health_changed)

	# Run pool starts empty.
	_on_run_gold_changed(0)


func _process(delta: float) -> void:
	_elapsed += delta
	var remaining: float = _nova_ready_at - _elapsed
	if remaining > 0.0:
		_nova_button.disabled = true
		_nova_button.text = "NOVA  %0.1fs" % remaining
	else:
		_nova_button.disabled = false
		_nova_button.text = "NOVA"


func update_enemies_left(n: int) -> void:
	_enemies_label.text = "%d left" % n


## Set the floor indicator directly (also driven by floor_started).
func set_floor(n: int) -> void:
	_floor = n
	_floor_label.text = "Floor %d" % n


func _on_nova_pressed() -> void:
	if _elapsed < _nova_ready_at:
		return
	_nova_ready_at = _elapsed + _nova_cooldown
	nova_pressed.emit()


func _on_health(current: int, maximum: int) -> void:
	_hp_label.text = "HP %d/%d" % [current, maximum]


func _on_floor_started(floor_number: int, _modifiers: PackedStringArray) -> void:
	set_floor(floor_number)
	_hide_boss_bar()


func _on_floor_cleared(_floor_number: int) -> void:
	_hide_boss_bar()


func _on_wave_started(wave_number: int, total_waves: int) -> void:
	_total_waves = total_waves
	_wave_label.text = "Wave %d/%d" % [wave_number, total_waves]


func _on_wave_cleared(_wave_number: int) -> void:
	pass


func _on_run_gold_changed(run_pool: int) -> void:
	_gold_label.text = "Gold %d" % run_pool


func _on_boss_spawned(max_hp: int) -> void:
	_boss_bar_bg.visible = true
	_boss_bar_fill.visible = true
	_set_boss_fill(max_hp, max_hp)


func _on_boss_health_changed(current: int, maximum: int) -> void:
	_set_boss_fill(current, maximum)
	if current <= 0:
		_hide_boss_bar()


func _set_boss_fill(current: int, maximum: int) -> void:
	var frac: float = 0.0
	if maximum > 0:
		frac = clampf(float(current) / float(maximum), 0.0, 1.0)
	_boss_bar_fill.size = Vector2(BOSS_BAR_SIZE.x * frac, BOSS_BAR_SIZE.y)


func _hide_boss_bar() -> void:
	_boss_bar_bg.visible = false
	_boss_bar_fill.visible = false


func _make_boss_bar() -> void:
	_boss_bar_bg = ColorRect.new()
	_boss_bar_bg.color = BOSS_BAR_BG
	_boss_bar_bg.custom_minimum_size = BOSS_BAR_SIZE
	_boss_bar_bg.size = BOSS_BAR_SIZE
	_apply_layout(_boss_bar_bg, "boss", Control.PRESET_CENTER_TOP)
	_boss_bar_bg.position += Vector2(-BOSS_BAR_SIZE.x * 0.5, 0)
	_boss_bar_bg.visible = false
	add_child(_boss_bar_bg)

	_boss_bar_fill = ColorRect.new()
	_boss_bar_fill.color = BOSS_BAR_FILL
	_boss_bar_fill.size = BOSS_BAR_SIZE
	_boss_bar_fill.position = _boss_bar_bg.position
	_boss_bar_fill.visible = false
	add_child(_boss_bar_fill)


func _make_label(key: String, preset: int, align: int) -> Label:
	var l := Label.new()
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", 32)
	_apply_layout(l, key, preset)
	add_child(l)
	return l


func _apply_layout(c: Control, key: String, preset: int) -> void:
	c.set_anchors_preset(preset)
	var entry: Dictionary = LAYOUT[key]
	c.position += entry["offset"]
	c.scale = Vector2.ONE * float(entry["scale"])
	c.modulate.a = float(entry["opacity"])
