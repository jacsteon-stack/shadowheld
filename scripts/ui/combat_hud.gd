## Combat HUD (M1). A CanvasLayer that subscribes to EventBus and renders HP,
## wave progress, a gold ticker, an enemies-left pill, and the Nova button.
##
## Each element's position/scale/opacity comes from LAYOUT so a later
## customizable-HUD pass (spec §18) is "feed a different dictionary", not a
## rewrite. M1 ships this one default layout.
class_name CombatHud
extends CanvasLayer

signal nova_pressed

## Per-element layout. anchor is a Control preset; offset is from that anchor.
const LAYOUT: Dictionary = {
	"hp":       {"offset": Vector2(24, 20),   "scale": 1.0, "opacity": 1.0},
	"wave":     {"offset": Vector2(0, 18),    "scale": 1.0, "opacity": 1.0},
	"gold":     {"offset": Vector2(-24, 20),  "scale": 1.0, "opacity": 1.0},
	"enemies":  {"offset": Vector2(24, 64),   "scale": 1.0, "opacity": 1.0},
	"nova":     {"offset": Vector2(0, -150),  "scale": 1.0, "opacity": 1.0},
}

var _hp_label: Label
var _wave_label: Label
var _gold_label: Label
var _enemies_label: Label
var _nova_button: Button

var _nova_cooldown: float = 6.0
var _nova_ready_at: float = 0.0
var _elapsed: float = 0.0
var _total_waves: int = 1


func setup(cfg: BalanceConfig, total_waves: int) -> void:
	_nova_cooldown = cfg.m1_nova_cooldown
	_total_waves = total_waves


func _ready() -> void:
	_hp_label = _make_label("hp", Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)
	_wave_label = _make_label("wave", Control.PRESET_CENTER_TOP, HORIZONTAL_ALIGNMENT_CENTER)
	_gold_label = _make_label("gold", Control.PRESET_TOP_RIGHT, HORIZONTAL_ALIGNMENT_RIGHT)
	_enemies_label = _make_label("enemies", Control.PRESET_TOP_LEFT, HORIZONTAL_ALIGNMENT_LEFT)

	_nova_button = Button.new()
	_nova_button.text = "NOVA"
	_nova_button.custom_minimum_size = Vector2(180, 96)
	_apply_layout(_nova_button, "nova", Control.PRESET_CENTER_BOTTOM)
	_nova_button.pressed.connect(func() -> void: _on_nova_pressed())
	add_child(_nova_button)

	# Initial text + subscriptions.
	_hp_label.text = "HP --/--"
	_gold_label.text = "Gold 0"
	_enemies_label.text = ""
	_wave_label.text = ""

	EventBus.player_health_changed.connect(_on_health)
	EventBus.wave_started.connect(_on_wave_started)
	EventBus.wave_cleared.connect(_on_wave_cleared)
	EventBus.currency_changed.connect(_on_currency)

	# Seed gold from the wallet's current balance.
	_on_currency(Enums.CurrencyType.GOLD, 0, CurrencyWallet.get_balance(Enums.CurrencyType.GOLD))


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


func _on_nova_pressed() -> void:
	if _elapsed < _nova_ready_at:
		return
	_nova_ready_at = _elapsed + _nova_cooldown
	nova_pressed.emit()


func _on_health(current: int, maximum: int) -> void:
	_hp_label.text = "HP %d/%d" % [current, maximum]


func _on_wave_started(wave_number: int, total_waves: int) -> void:
	_total_waves = total_waves
	_wave_label.text = "Wave %d/%d" % [wave_number, total_waves]


func _on_wave_cleared(_wave_number: int) -> void:
	pass


func _on_currency(type: int, _old_value: int, new_value: int) -> void:
	if type == Enums.CurrencyType.GOLD:
		_gold_label.text = "Gold %d" % new_value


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
