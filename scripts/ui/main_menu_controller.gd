## Placeholder main menu. Builds a full-screen canvas with a "Start Run" button
## and (M3a) an "Upgrades" button below it, in code, so the scene file stays
## minimal. Pressing either emits `scene_transition_requested` — no direct
## `change_scene_to_file` calls from UI, per plan §4.3.
extends Control

const RUN_SCENE_PATH: String = "res://scenes/run.tscn"
const META_UPGRADE_SCENE_PATH: String = "res://scenes/meta_upgrade.tscn"


func _ready() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	_build_ui()


func _build_ui() -> void:
	# Full-screen dark background.
	var bg := ColorRect.new()
	bg.color = Color(0.07, 0.06, 0.09, 1.0)
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# "Start Run" — added FIRST so the scene-flow test's positional _find_button
	# (first Button in tree order) keeps returning it.
	var start_button := Button.new()
	start_button.text = "Start Run"
	start_button.custom_minimum_size = Vector2(320, 96)
	start_button.anchor_left = 0.5
	start_button.anchor_right = 0.5
	start_button.anchor_top = 0.5
	start_button.anchor_bottom = 0.5
	start_button.offset_left = -160
	start_button.offset_right = 160
	start_button.offset_top = -120
	start_button.offset_bottom = -24

	var start_style := StyleBoxFlat.new()
	start_style.bg_color = Color(0.35, 0.12, 0.15, 1.0)
	start_style.corner_radius_top_left = 6
	start_style.corner_radius_top_right = 6
	start_style.corner_radius_bottom_left = 6
	start_style.corner_radius_bottom_right = 6
	start_button.add_theme_stylebox_override("normal", start_style)

	start_button.pressed.connect(_on_start_run_pressed)
	add_child(start_button)

	# "Upgrades" — added SECOND, sitting just below "Start Run".
	var upgrades_button := Button.new()
	upgrades_button.text = "Upgrades"
	upgrades_button.custom_minimum_size = Vector2(320, 96)
	upgrades_button.anchor_left = 0.5
	upgrades_button.anchor_right = 0.5
	upgrades_button.anchor_top = 0.5
	upgrades_button.anchor_bottom = 0.5
	upgrades_button.offset_left = -160
	upgrades_button.offset_right = 160
	upgrades_button.offset_top = 24
	upgrades_button.offset_bottom = 120

	var upgrades_style := StyleBoxFlat.new()
	upgrades_style.bg_color = Color(0.16, 0.14, 0.30, 1.0)
	upgrades_style.corner_radius_top_left = 6
	upgrades_style.corner_radius_top_right = 6
	upgrades_style.corner_radius_bottom_left = 6
	upgrades_style.corner_radius_bottom_right = 6
	upgrades_button.add_theme_stylebox_override("normal", upgrades_style)

	upgrades_button.pressed.connect(_on_upgrades_pressed)
	add_child(upgrades_button)


func _on_start_run_pressed() -> void:
	EventBus.scene_transition_requested.emit(RUN_SCENE_PATH)


func _on_upgrades_pressed() -> void:
	EventBus.scene_transition_requested.emit(META_UPGRADE_SCENE_PATH)
