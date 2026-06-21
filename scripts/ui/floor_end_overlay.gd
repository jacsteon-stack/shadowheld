## Floor-end overlay (M2). Two faces, both CanvasLayer + Control, M1 LAYOUT-style:
##  * show_continue_retreat(run_gold) — after the boss: Continue (next floor) vs
##    Retreat (bank the run pool, end the run). Emits continue_pressed /
##    retreat_pressed.
##  * show_summary(banked_gold, essence_earned, floor_reached) — the end-of-run
##    reward panel (banked gold, Essence earned, floor reached); a tap
##    emits `dismissed` (RunController routes to MainMenu).
##
## Blocks the Arena tick while shown (RunController is in FLOOR_END / ENDED).
class_name FloorEndOverlay
extends CanvasLayer

signal continue_pressed
signal retreat_pressed
signal dismissed

enum Mode { NONE, CONTINUE_RETREAT, SUMMARY }

var _mode: int = Mode.NONE
var _root: Control
var _dim: ColorRect
var _title: Label
var _box: VBoxContainer


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.82)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_dim)

	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 52)
	_title.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_title.position += Vector2(-360, 160)
	_title.custom_minimum_size = Vector2(720, 0)
	_root.add_child(_title)

	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 28)
	_box.set_anchors_preset(Control.PRESET_CENTER)
	_box.position += Vector2(-180, 0)
	_root.add_child(_box)

	visible = false


## Floor cleared: offer Continue (next floor) or Retreat (bank `run_gold`).
func show_continue_retreat(run_gold: int) -> void:
	_clear_box()
	_mode = Mode.CONTINUE_RETREAT
	_title.text = "Floor Cleared"

	var cont := Button.new()
	cont.text = "Continue"
	cont.custom_minimum_size = Vector2(360, 96)
	cont.add_theme_font_size_override("font_size", 36)
	cont.pressed.connect(_on_continue)
	_box.add_child(cont)

	var retreat := Button.new()
	retreat.text = "Retreat (bank %d)" % run_gold
	retreat.custom_minimum_size = Vector2(360, 96)
	retreat.add_theme_font_size_override("font_size", 36)
	retreat.pressed.connect(_on_retreat)
	_box.add_child(retreat)

	visible = true


## End of run: show banked gold + Essence earned + floor reached; a tap dismisses
## to menu. (M3a) Essence is the fixed end-of-run meta grant — shown on its own
## "Essence +N" line under the banked gold, above the floor reached.
func show_summary(banked_gold: int, essence_earned: int, floor_reached: int) -> void:
	_clear_box()
	_mode = Mode.SUMMARY
	_title.text = "Run Over"

	var summary := Label.new()
	summary.text = "Banked %d gold\nEssence +%d\nReached floor %d" % [banked_gold, essence_earned, floor_reached]
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.add_theme_font_size_override("font_size", 40)
	summary.custom_minimum_size = Vector2(360, 0)
	_box.add_child(summary)

	var tap := Button.new()
	tap.text = "Tap to continue"
	tap.custom_minimum_size = Vector2(360, 96)
	tap.add_theme_font_size_override("font_size", 36)
	tap.pressed.connect(_on_dismissed)
	_box.add_child(tap)

	visible = true


func hide_overlay() -> void:
	visible = false
	_mode = Mode.NONE


## True only while the post-boss Continue/Retreat choice is on screen (integration seam).
func is_showing_continue_retreat() -> bool:
	return visible and _mode == Mode.CONTINUE_RETREAT


func _clear_box() -> void:
	for child: Node in _box.get_children():
		child.queue_free()


func _on_continue() -> void:
	visible = false
	continue_pressed.emit()


func _on_retreat() -> void:
	visible = false
	retreat_pressed.emit()


func _on_dismissed() -> void:
	visible = false
	dismissed.emit()
