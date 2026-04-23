## Placeholder main menu. Builds a full-screen canvas with a single "Start Run"
## button in code so the scene file can stay minimal. Pressing the button emits
## `scene_transition_requested` for the Run scene — no direct `change_scene_to_file`
## calls from UI, per plan §4.3.
extends Control

const RUN_SCENE_PATH: String = "res://scenes/run.tscn"


func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	_build_ui()


func _build_ui() -> void:
	# Full-screen dark background
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.06, 0.09, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	var button := Button.new()
	button.text = "Start Run"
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
	style.bg_color = Color(0.35, 0.12, 0.15, 1.0)
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_left = 6
	style.corner_radius_bottom_right = 6
	button.add_theme_stylebox_override("normal", style)

	button.pressed.connect(_on_start_run_pressed)
	add_child(button)


func _on_start_run_pressed() -> void:
	EventBus.scene_transition_requested.emit(RUN_SCENE_PATH)
