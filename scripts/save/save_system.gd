## Autoload singleton — gzip + JSON save with dual-slot rotation and versioned schema.
##
## Writes alternate between `slot_a.sav` and `slot_b.sav` under the save root
## (defaults to `user://`, which maps to the app's private data dir on Android).
## A monotonically increasing sequence number lives inside the envelope so the
## loader can pick the freshest valid slot. A crash mid-write always leaves
## the sibling slot's last-known-good state intact.
##
## Writes trigger on:
##   - Explicit `save()` call
##   - NOTIFICATION_APPLICATION_PAUSED (Android foreground→background)
##   - NOTIFICATION_WM_CLOSE_REQUEST (desktop window close)
##   - Every `Balance.config.auto_save_interval_seconds` via an internal timer
##
## Access:
##   SaveSystem.load_game()   → populates SaveSystem.current, emits save_loaded
##   SaveSystem.save()        → atomic write, emits save_written
##   SaveSystem.current       → the live SaveData (mutate in place; wallet does)
extends Node

const SLOT_A_FILENAME: String = "slot_a.sav"
const SLOT_B_FILENAME: String = "slot_b.sav"
const TMP_SUFFIX: String = ".tmp"

## Save root. Defaults to `user://`; tests override via `set_save_root_for_tests`.
var _save_root: String = "user://"

## Sequence counter for the last written slot. Starts at 0 (no saves yet).
var _last_sequence: int = 0

## 0 = next write goes to slot_a, 1 = next write goes to slot_b.
var _next_slot_index: int = 0

## The currently-loaded save. Callers mutate in place; wallet writes currencies here.
var current: SaveData

var _auto_save_timer: Timer


func _ready() -> void:
	current = SaveData.new_game()
	_setup_auto_save_timer()


func _setup_auto_save_timer() -> void:
	_auto_save_timer = Timer.new()
	_auto_save_timer.one_shot = false
	_auto_save_timer.autostart = false
	_auto_save_timer.timeout.connect(_on_auto_save_tick)
	add_child(_auto_save_timer)


## Called by Bootstrap once Balance has loaded. We can't start the timer until
## we know the configured interval.
func start_auto_save() -> void:
	var interval: float = 60.0
	if Engine.has_singleton("Balance") or Engine.get_main_loop().has_node("/root/Balance"):
		# Balance autoload available — use configured interval.
		interval = Balance.config.auto_save_interval_seconds
	_auto_save_timer.wait_time = maxf(1.0, interval)
	_auto_save_timer.start()


func stop_auto_save() -> void:
	if _auto_save_timer and _auto_save_timer.is_inside_tree():
		_auto_save_timer.stop()


func _on_auto_save_tick() -> void:
	save()


## Load the freshest valid slot. Falls back to the other slot if one is corrupt.
## If both are missing or corrupt, `current` is set to a new save.
## Emits EventBus.save_loaded.
func load_game() -> SaveData:
	var a: Dictionary = _try_read_slot(SLOT_A_FILENAME)
	var b: Dictionary = _try_read_slot(SLOT_B_FILENAME)

	var picked: Dictionary = {}
	var picked_slot: int = -1

	if not a.is_empty() and not b.is_empty():
		if int(a.get("sequence", 0)) >= int(b.get("sequence", 0)):
			picked = a
			picked_slot = 0
		else:
			picked = b
			picked_slot = 1
	elif not a.is_empty():
		picked = a
		picked_slot = 0
	elif not b.is_empty():
		picked = b
		picked_slot = 1

	if picked.is_empty():
		current = SaveData.new_game()
		_last_sequence = 0
		_next_slot_index = 0
		if has_node("/root/EventBus"):
			EventBus.save_loaded.emit(current)
		return current

	var migrated: Dictionary = SaveMigrator.migrate(picked.get("data", {}))
	if migrated.is_empty():
		push_warning("SaveSystem.load_game: migration failed, starting fresh game")
		current = SaveData.new_game()
		_last_sequence = 0
		_next_slot_index = 0
	else:
		current = SaveData.from_dict(migrated)
		_last_sequence = int(picked.get("sequence", 0))
		_next_slot_index = 1 if picked_slot == 0 else 0

	if has_node("/root/EventBus"):
		EventBus.save_loaded.emit(current)
	return current


## Persist `current` to the next rotation slot. Atomic — a failure partway
## through leaves the other slot intact. Emits EventBus.save_written on success.
func save() -> void:
	current.schema_version = SaveData.CURRENT_SCHEMA_VERSION
	current.last_saved_unix_ms = int(Time.get_unix_time_from_system() * 1000.0)

	var next_sequence: int = _last_sequence + 1
	var envelope: Dictionary = {
		"sequence": next_sequence,
		"data": current.to_dict(),
	}

	var json_text: String = JSON.stringify(envelope)
	var slot_filename: String = SLOT_A_FILENAME if _next_slot_index == 0 else SLOT_B_FILENAME

	if not _atomic_write_gzip(slot_filename, json_text):
		push_error("SaveSystem.save: atomic write to %s failed" % slot_filename)
		return

	var written_slot: int = _next_slot_index
	_last_sequence = next_sequence
	_next_slot_index = 1 if _next_slot_index == 0 else 0

	if has_node("/root/EventBus"):
		EventBus.save_written.emit(written_slot, next_sequence)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			save()
		NOTIFICATION_WM_CLOSE_REQUEST:
			save()


# ---- Test seams ----

## Tests call this in setup to redirect writes to a temp dir. Automatically
## creates the directory if it does not exist.
func set_save_root_for_tests(path: String) -> void:
	_save_root = path.rstrip("/") + "/"
	var abs: String = ProjectSettings.globalize_path(_save_root) if _save_root.begins_with("user://") else _save_root
	DirAccess.make_dir_recursive_absolute(abs)
	_last_sequence = 0
	_next_slot_index = 0
	current = SaveData.new_game()


## Tests call this in teardown to delete all slot files under the current root.
func clear_save_root_for_tests() -> void:
	_delete_if_exists(SLOT_A_FILENAME)
	_delete_if_exists(SLOT_B_FILENAME)
	_delete_if_exists(SLOT_A_FILENAME + TMP_SUFFIX)
	_delete_if_exists(SLOT_B_FILENAME + TMP_SUFFIX)


## Tests use this to simulate corruption on one slot.
func corrupt_slot_for_tests(slot_filename: String, bytes: PackedByteArray) -> void:
	var path: String = _save_root + slot_filename
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	assert(f != null, "could not open %s for corruption test" % path)
	f.store_buffer(bytes)
	f.close()


# ---- Private helpers ----

func _try_read_slot(slot_filename: String) -> Dictionary:
	var path: String = _save_root + slot_filename
	if not FileAccess.file_exists(path):
		return {}

	var f: FileAccess = FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_GZIP)
	if f == null:
		# Corrupt gzip header etc. Intentional fallthrough — caller tries the sibling slot.
		return {}

	var text: String = f.get_as_text()
	f.close()

	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed as Dictionary


func _atomic_write_gzip(slot_filename: String, json_text: String) -> bool:
	var final_path: String = _save_root + slot_filename
	var tmp_path: String = final_path + TMP_SUFFIX

	var f: FileAccess = FileAccess.open_compressed(tmp_path, FileAccess.WRITE, FileAccess.COMPRESSION_GZIP)
	if f == null:
		push_error("SaveSystem: FileAccess.open_compressed failed for %s (err %d)" % [tmp_path, FileAccess.get_open_error()])
		return false
	f.store_string(json_text)
	f.close()

	# Rename tmp → final. On POSIX this is atomic; on Android (ext4/f2fs) as well.
	var dir: DirAccess = DirAccess.open(_save_root)
	if dir == null:
		push_error("SaveSystem: could not open save root %s" % _save_root)
		return false

	if dir.file_exists(slot_filename):
		dir.remove(slot_filename)
	var err: int = dir.rename(slot_filename + TMP_SUFFIX, slot_filename)
	if err != OK:
		push_error("SaveSystem: rename %s → %s failed (err %d)" % [tmp_path, final_path, err])
		return false
	return true


func _delete_if_exists(filename: String) -> void:
	var path: String = _save_root + filename
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path) if path.begins_with("user://") else path)
