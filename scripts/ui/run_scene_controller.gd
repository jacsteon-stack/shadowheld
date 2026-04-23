## Placeholder Run scene. Emits run_started on enter, builds a canvas with a
## single "End Run" button. Pressing it emits run_ended(Died=false) and requests
## a transition back to the MainMenu scene.
extends Control

const MAIN_MENU_SCENE_PATH: String = "res://scenes/main_menu.tscn"


func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	EventBus.run_started.emit()
	_build_ui()


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.04, 0.06, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var button := Button.new()
	button.text = "End Run"
	button.custom_minimum_size = Vector2(320, 96)
	button.anchor_left = 0.5
	button.anchor_right = 0.5
	button.anchor_top = 0.5
	button.anchor_bottom = 0.5
	button.offset_left = -160
	button.offset_right = 160
	button.offset_top = -48
	button.offset_bottom = 48

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.18, 0.22, 0.30, 1.0)
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	button.add_theme_stylebox_override("normal", style)

	button.pressed.connect(_on_end_run_pressed)
	add_child(button)


func _on_end_run_pressed() -> void:
	EventBus.run_ended.emit(false)
	EventBus.scene_transition_requested.emit(MAIN_MENU_SCENE_PATH)
