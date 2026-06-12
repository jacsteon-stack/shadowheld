## Choice-card overlay (M2). A CanvasLayer that, given up to 3 card ids, shows
## one tappable button per card (name + description from CardPool) and reports
## the pick via `card_picked`. Built programmatically in the M1 LAYOUT style so a
## later customizable-HUD pass is a data swap, not a rewrite (spec §11/§18).
##
## The overlay blocks the Arena tick while shown (RunController stops ticking in
## CARD_PICK). Pausing is gameplay-level — the overlay itself stays interactive.
class_name ChoiceCardOverlay
extends CanvasLayer

signal card_picked(card_id: String)

const CARD_SIZE: Vector2 = Vector2(720, 200)
const CARD_GAP: float = 28.0

var _root: Control
var _dim: ColorRect
var _box: VBoxContainer
var _shown_ids: PackedStringArray = PackedStringArray()


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.78)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_dim)

	var title := Label.new()
	title.text = "Choose an upgrade"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 48)
	title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title.position += Vector2(-360, 120)
	title.custom_minimum_size = Vector2(720, 0)
	_root.add_child(title)

	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", int(CARD_GAP))
	_box.set_anchors_preset(Control.PRESET_CENTER)
	_box.position += Vector2(-CARD_SIZE.x * 0.5, -CARD_SIZE.y * 1.5)
	_root.add_child(_box)

	visible = false


## Build one button per id and show the overlay. Pressing a card emits
## `card_picked(id)` and hides the overlay.
func show_cards(ids: PackedStringArray) -> void:
	_shown_ids = ids
	for child: Node in _box.get_children():
		child.queue_free()

	for id: String in ids:
		var button := Button.new()
		button.custom_minimum_size = CARD_SIZE
		button.text = "%s\n%s" % [CardPool.display_name(id), CardPool.description(id)]
		button.add_theme_font_size_override("font_size", 34)
		button.pressed.connect(_on_card_pressed.bind(id))
		_box.add_child(button)

	visible = true


func hide_overlay() -> void:
	visible = false


## True while the overlay is on screen (integration seam read by integration_run_loop).
func is_showing() -> bool:
	return visible


## The first offered card id, or "" when nothing is shown (integration seam).
func first_card_id() -> String:
	return _shown_ids[0] if _shown_ids.size() > 0 else ""


func _on_card_pressed(card_id: String) -> void:
	visible = false
	card_picked.emit(card_id)
