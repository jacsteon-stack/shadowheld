## Meta Upgrade screen (M3a). A Control built programmatically in the M1 LAYOUT
## style (like ChoiceCardOverlay / FloorEndOverlay / main_menu_controller). Shows
## the current Essence balance at the top, one row per MetaUpgrades track
## (display name, "Lv X/10", effect text, and a buy button reading the next cost
## or "MAX"), and a Back button.
##
## Buy path (spec §8, frozen contract §13): on a track's buy button, if
## MetaUpgrades.can_buy(levels, id, wallet ESSENCE balance, cfg):
##   CurrencyWallet.try_spend(ESSENCE, cost)  ->  on success
##   SaveSystem.current.meta_upgrade_levels = MetaUpgrades.buy(levels, id, cfg)
##   SaveSystem.save()                        (persist via the existing save path)
##   EventBus.meta_upgrade_purchased.emit(id, MetaUpgrades.level_of(new_levels, id))
##   refresh the row + the balance label.
## The level mutation lives ONLY here, through buy(); MetaUpgrades stays pure.
##
## Back -> EventBus.scene_transition_requested.emit("res://scenes/main_menu.tscn")
## (all routing through SceneRouter, per the M0 rule — no direct change_scene_to_file).
class_name MetaUpgradeScreen
extends Control

const MAIN_MENU_PATH: String = "res://scenes/main_menu.tscn"

var _cfg: BalanceConfig
var _balance_label: Label
## track_id -> the row's level Label and buy Button (both refreshed on buy). The
## effect text is static per track, so the effect Label is not retained.
var _level_labels: Dictionary = {}
var _buy_buttons: Dictionary = {}


func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	_cfg = Balance.config
	_build_ui()
	_refresh()


func _build_ui() -> void:
	# Full-screen dark background.
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.06, 0.09, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# Vertical column, centred-top, holding the balance header, the track rows,
	# and the Back button.
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 24)
	column.anchor_left = 0.5
	column.anchor_right = 0.5
	column.anchor_top = 0.0
	column.offset_left = -460
	column.offset_right = 460
	column.offset_top = 120
	add_child(column)

	var title := Label.new()
	title.text = "Upgrades"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 52)
	title.custom_minimum_size = Vector2(920, 0)
	column.add_child(title)

	_balance_label = Label.new()
	_balance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_balance_label.add_theme_font_size_override("font_size", 36)
	_balance_label.custom_minimum_size = Vector2(920, 0)
	column.add_child(_balance_label)

	for id: String in MetaUpgrades.TRACK_IDS:
		column.add_child(_build_row(id))

	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(360, 88)
	back.add_theme_font_size_override("font_size", 34)
	back.pressed.connect(_on_back_pressed)
	column.add_child(back)


## One row per track: [ name + Lv X/10 + effect ] on the left, buy button on the right.
func _build_row(id: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	row.custom_minimum_size = Vector2(920, 120)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.custom_minimum_size = Vector2(560, 0)

	var name_label := Label.new()
	name_label.add_theme_font_size_override("font_size", 34)
	info.add_child(name_label)

	var level_label := Label.new()
	level_label.add_theme_font_size_override("font_size", 28)
	info.add_child(level_label)
	_level_labels[id] = level_label

	# Effect text is static per track (never changes between buys), so the label is
	# parented into the tree and not retained for refresh.
	var effect_label := Label.new()
	effect_label.add_theme_font_size_override("font_size", 24)
	effect_label.text = MetaUpgrades.description(id, _cfg)
	info.add_child(effect_label)

	# Name is static; set it once here (level text is refreshed).
	name_label.text = MetaUpgrades.display_name(id)

	row.add_child(info)

	var buy := Button.new()
	buy.custom_minimum_size = Vector2(280, 96)
	buy.add_theme_font_size_override("font_size", 30)
	buy.pressed.connect(_on_buy_pressed.bind(id))
	_buy_buttons[id] = buy
	row.add_child(buy)

	return row


func _refresh() -> void:
	var levels: Dictionary = SaveSystem.current.meta_upgrade_levels
	var balance: int = CurrencyWallet.get_balance(Enums.CurrencyType.ESSENCE)
	_balance_label.text = "Essence: %d" % balance

	for id: String in MetaUpgrades.TRACK_IDS:
		var lvl: int = MetaUpgrades.level_of(levels, id)
		var max_lvl: int = MetaUpgrades.max_level(_cfg)
		var level_label: Label = _level_labels[id]
		level_label.text = "Lv %d/%d" % [lvl, max_lvl]

		var buy: Button = _buy_buttons[id]
		if MetaUpgrades.is_maxed(levels, id, _cfg):
			buy.text = "MAX"
			buy.disabled = true
		else:
			var c: int = MetaUpgrades.cost(id, lvl, _cfg)
			buy.text = "Buy (%d)" % c
			buy.disabled = not MetaUpgrades.can_buy(levels, id, balance, _cfg)


func _on_buy_pressed(id: String) -> void:
	var levels: Dictionary = SaveSystem.current.meta_upgrade_levels
	var balance: int = CurrencyWallet.get_balance(Enums.CurrencyType.ESSENCE)
	if not MetaUpgrades.can_buy(levels, id, balance, _cfg):
		return
	var c: int = MetaUpgrades.cost(id, MetaUpgrades.level_of(levels, id), _cfg)
	if not CurrencyWallet.try_spend(Enums.CurrencyType.ESSENCE, c):
		return   # belt-and-suspenders: wallet guard rejected (insufficient funds)
	var new_levels: Dictionary = MetaUpgrades.buy(levels, id, _cfg)
	SaveSystem.current.meta_upgrade_levels = new_levels
	SaveSystem.save()
	EventBus.meta_upgrade_purchased.emit(id, MetaUpgrades.level_of(new_levels, id))
	_refresh()


func _on_back_pressed() -> void:
	EventBus.scene_transition_requested.emit(MAIN_MENU_PATH)


# ---- Integration seams (read by integration_meta_loop.gd) ----

## The Essence header text, e.g. "Essence: 60".
func essence_balance_text() -> String:
	return _balance_label.text


## The buy Button node for a track id (so a test can press it).
func buy_button_for(id: String) -> Button:
	return _buy_buttons.get(id, null) as Button


## The "Lv X/10" text for a track id.
func level_text_for(id: String) -> String:
	var label: Label = _level_labels.get(id, null) as Label
	return label.text if label != null else ""
