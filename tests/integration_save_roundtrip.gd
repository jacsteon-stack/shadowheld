## Headless integration: process-restart save persistence.
##
## Run with one of two modes:
##   godot --headless --path . --script tests/integration_save_roundtrip.gd -- write
##   godot --headless --path . --script tests/integration_save_roundtrip.gd -- read
##
## `write` resets the wallet, credits 500 gold, saves, exits.
## `read` loads the save and asserts gold == 500. Together they prove that
## currency state survives a real process restart through user://.
extends SceneTree


const EXPECTED_GOLD: int = 500
const TARGET_PATH: String = "user://slot_a.sav"
const TARGET_PATH_B: String = "user://slot_b.sav"

var _did_work: bool = false


func _process(_delta: float) -> bool:
	if _did_work:
		return false
	_did_work = true

	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		print("FAIL  pass `-- write` or `-- read`")
		quit(1)
		return true

	var save: Node = root.get_node_or_null("SaveSystem")
	var wallet: Node = root.get_node_or_null("CurrencyWallet")
	var enums_script: Script = load("res://scripts/core/enums.gd")
	if save == null or wallet == null or enums_script == null:
		print("FAIL  required autoloads / Enums missing")
		quit(1)
		return true

	# Reach the GOLD enum value via the Script's class members.
	var gold: int = enums_script.CurrencyType.GOLD

	match args[0]:
		"write":
			# Force a clean baseline, then credit and save.
			save.current = save.current.new_game()
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TARGET_PATH))
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TARGET_PATH_B))
			wallet.add(gold, EXPECTED_GOLD)
			var before: int = wallet.get_balance(gold)
			save.save()
			var slot_a_exists := FileAccess.file_exists(TARGET_PATH)
			print("write: balance pre-save=%d slot_a=%s" % [before, slot_a_exists])
			if not slot_a_exists:
				print("FAIL  slot_a.sav not written")
				quit(1)
				return true
			print("OK    save written")
			quit(0)
		"read":
			save.load_game()
			var observed: int = wallet.get_balance(gold)
			print("read:  balance=%d (expected=%d)" % [observed, EXPECTED_GOLD])
			if observed != EXPECTED_GOLD:
				print("FAIL  gold did not persist across restart")
				quit(1)
				return true
			# Cleanup so subsequent boots don't see stale state.
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TARGET_PATH))
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TARGET_PATH_B))
			print("OK    save round-trip across process restart")
			quit(0)
		_:
			print("FAIL  unknown mode: %s" % args[0])
			quit(1)
	return true
