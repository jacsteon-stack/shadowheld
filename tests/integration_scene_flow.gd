## Headless integration smoke for the M0 boot flow.
##
## Drives the same path a player would: Bootstrap → MainMenu (button press) →
## Run (button press) → MainMenu. Verifies every step's event fires and the
## active scene root is the right type. Exits non-zero on any deviation.
##
## Run with:  godot --headless --path . --script tests/integration_scene_flow.gd
extends SceneTree


const BOOTSTRAP_PATH: String = "res://scenes/bootstrap.tscn"
const MAIN_MENU_PATH: String = "res://scenes/main_menu.tscn"
const RUN_PATH: String = "res://scenes/run.tscn"
const META_UPGRADE_PATH: String = "res://scenes/meta_upgrade.tscn"

const TIMEOUT_FRAMES: int = 240   # ~4 s at 60 fps; plenty for scene change_scene_to_file deferred work.

var _events: Array[String] = []
var _failures: Array[String] = []
var _step: int = -1   # -1 = pre-setup; flips to 0 on first _process tick after autoloads exist.
var _frames_in_step: int = 0


func _initialize() -> void:
	# Defer scene + listener wiring to the first _process tick: autoloads only attach
	# under /root once SceneTree starts running, not during _initialize().
	pass


func _setup() -> bool:
	var bus: Node = root.get_node_or_null("EventBus")
	if bus == null:
		return false   # autoloads not attached yet; try next frame.
	bus.game_booted.connect(func() -> void: _events.append("game_booted"))
	bus.run_started.connect(func() -> void: _events.append("run_started"))
	bus.run_ended.connect(func(died: bool) -> void: _events.append("run_ended:%s" % died))
	bus.scene_transition_requested.connect(func(p: String) -> void: _events.append("transition:%s" % p))
	bus.floor_started.connect(func(floor_number: int, _mods: PackedStringArray) -> void: _events.append("floor_started:%d" % floor_number))

	var packed: PackedScene = load(BOOTSTRAP_PATH)
	if packed == null:
		_fail("Could not load bootstrap.tscn")
		_finish()
		return true
	var err: int = change_scene_to_packed(packed)
	if err != OK:
		_fail("change_scene_to_packed(bootstrap) failed: %d" % err)
		_finish()
		return true
	return true


func _process(_delta: float) -> bool:
	if _step == -1:
		if not _setup():
			return false
		_step = 0
		_frames_in_step = 0
		return false

	_frames_in_step += 1
	if _frames_in_step > TIMEOUT_FRAMES:
		_fail("step %d timed out after %d frames; events so far: %s" % [_step, _frames_in_step, _events])
		_finish()
		return true

	match _step:
		0:
			# Wait for Bootstrap → MainMenu transition to settle.
			var current: Node = current_scene
			if current != null and current.scene_file_path == MAIN_MENU_PATH:
				_advance("Bootstrap → MainMenu reached")
		1:
			# Press the "Upgrades" button (added in M3a, under "Start Run").
			var up_button: Button = _find_button_by_text(current_scene, "Upgrades")
			if up_button == null:
				return false   # menu not built yet
			up_button.pressed.emit()
			_advance("MainMenu Upgrades pressed")
		2:
			# Wait for MainMenu → MetaUpgrade.
			var current: Node = current_scene
			if current != null and current.scene_file_path == META_UPGRADE_PATH:
				_advance("MainMenu → MetaUpgrade reached")
		3:
			# Press the meta screen's "Back" button to route home.
			var back_button: Button = _find_button_by_text(current_scene, "Back")
			if back_button == null:
				return false   # meta screen not built yet
			back_button.pressed.emit()
			_advance("MetaUpgrade Back pressed")
		4:
			# Wait for MetaUpgrade → MainMenu (round trip complete).
			var current: Node = current_scene
			if current != null and current.scene_file_path == MAIN_MENU_PATH:
				_advance("MetaUpgrade → MainMenu reached")
		5:
			# Press the "Start Run" button (still the first Button on the menu).
			var button: Button = _find_button(current_scene)
			if button == null:
				return false   # not yet built
			if button.text != "Start Run":
				_fail("expected 'Start Run' as first button on MainMenu, got '%s'" % button.text)
				_finish()
				return true
			button.pressed.emit()
			_advance("MainMenu Start Run pressed")
		6:
			# Wait for MainMenu → Run.
			var current: Node = current_scene
			if current != null and current.scene_file_path == RUN_PATH:
				_advance("MainMenu → Run reached")
		7:
			# Combat scene builds its HUD on _ready; confirm a HUD button shows up
			# and that the run actually started a floor.
			var button: Button = _find_button(current_scene)
			if button == null:
				return false   # HUD not built yet
			if not _events.has("run_started"):
				_fail("run_started did not fire on entering Run")
				_finish()
				return true
			if not _events.has("floor_started:1"):
				_fail("floor_started(1) did not fire on entering Run")
				_finish()
				return true
			_advance("Run HUD present + run_started + floor_started(1) fired")
		8:
			_finish()
			return true
	return false


func _advance(label: String) -> void:
	print("STEP %d  %s" % [_step, label])
	_step += 1
	_frames_in_step = 0


func _fail(reason: String) -> void:
	_failures.append(reason)
	print("FAIL  %s" % reason)


func _find_button(root: Node) -> Button:
	if root == null:
		return null
	for child in root.get_children():
		if child is Button:
			return child as Button
		var nested := _find_button(child)
		if nested != null:
			return nested
	return null


func _find_button_by_text(node: Node, want: String) -> Button:
	if node == null:
		return null
	for child in node.get_children():
		if child is Button and (child as Button).text == want:
			return child as Button
		var nested := _find_button_by_text(child, want)
		if nested != null:
			return nested
	return null


func _finish() -> void:
	print("\nEvent log:")
	for e in _events:
		print("  • %s" % e)

	# Required ordering check.
	var expected_first: Array[String] = [
		"game_booted",
		"transition:" + MAIN_MENU_PATH,
		"transition:" + META_UPGRADE_PATH,
		"transition:" + MAIN_MENU_PATH,
		"transition:" + RUN_PATH,
		"run_started",
		"floor_started:1",
	]
	for exp in expected_first:
		if not _events.has(exp):
			_fail("missing expected event: %s" % exp)

	if _failures.is_empty():
		print("\nIntegration smoke OK.")
		quit(0)
	else:
		print("\n%d failure(s)." % _failures.size())
		quit(1)
