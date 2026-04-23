## Script attached to the root Node of `scenes/bootstrap.tscn`.
##
## Runs once on game start. Responsibilities:
##   1. Validate that required autoloads are present.
##   2. Trigger SaveSystem to load the save (so save_loaded fires before MainMenu renders).
##   3. Start the auto-save timer.
##   4. Emit game_booted.
##   5. Request transition to MainMenu.
##
## Keeps zero state of its own — everything cross-scene lives in autoloads.
extends Node

const MAIN_MENU_SCENE_PATH: String = "res://scenes/main_menu.tscn"


func _ready() -> void:
	_assert_autoloads_present()

	SaveSystem.load_game()
	SaveSystem.start_auto_save()

	EventBus.game_booted.emit()

	# Defer the transition so any other autoload's _ready connected to game_booted
	# has run. Godot calls _ready from leaf to root, but call_deferred runs after the
	# current frame.
	call_deferred("_request_main_menu")


func _request_main_menu() -> void:
	EventBus.scene_transition_requested.emit(MAIN_MENU_SCENE_PATH)


func _assert_autoloads_present() -> void:
	var required: Array[String] = ["EventBus", "Balance", "SaveSystem", "CurrencyWallet", "SceneRouter"]
	for name: String in required:
		assert(
			get_tree().root.has_node(name),
			"Bootstrap: required autoload '%s' is missing — check project.godot [autoload] section." % name
		)
