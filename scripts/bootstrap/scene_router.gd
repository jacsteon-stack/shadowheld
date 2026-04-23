## Autoload — listens for scene_transition_requested and performs the scene change.
##
## Enforces plan §4.3 rule: nothing outside this script may call
## `get_tree().change_scene_to_file()`. UI, bootstrap, and gameplay all emit the
## signal; the router alone owns the transition mechanics.
extends Node


func _ready() -> void:
	EventBus.scene_transition_requested.connect(_on_scene_transition_requested)


func _on_scene_transition_requested(scene_path: String) -> void:
	if scene_path.is_empty():
		push_error("SceneRouter: empty scene_path requested")
		return
	if not ResourceLoader.exists(scene_path):
		push_error("SceneRouter: scene '%s' does not exist. Check the path and that the scene is saved." % scene_path)
		return

	var err: int = get_tree().change_scene_to_file(scene_path)
	if err != OK:
		push_error("SceneRouter: change_scene_to_file('%s') failed with err %d" % [scene_path, err])
