# M0 Foundations — Status (Godot edition)

## What's in the repo

- Godot 4.x project skeleton: `project.godot` with autoloads + Android display/render config, `export_presets.cfg` for debug APK, placeholder `icon.svg`.
- Five Autoload singletons registered in `project.godot`:
  - **EventBus** — typed signals for every cross-system event.
  - **Balance** — loads `balance_config.tres`; exposes as `Balance.config`.
  - **SaveSystem** — gzip JSON + dual-slot rotation + versioned schema migrator.
  - **CurrencyWallet** — reacts to `enemy_killed`, clamps to caps.
  - **SceneRouter** — the one place that calls `change_scene_to_file()`.
- 8 data Resource classes (`enemy_data.gd`, `gear_data.gd`, `affix_data.gd`, `talent_node_data.gd`, `wave_data.gd`, `floor_data.gd`, `class_data.gd`, `relic_data.gd`) + 2 helper resources (`enemy_roll.gd`, `base_stat.gd`).
- All enums in one file at `scripts/core/enums.gd` (`CurrencyType`, `GearSlot`, `Rarity`, `StatType`, `TalentBranch`) plus `ALL_CURRENCY_TYPES` iteration list and `CURRENCY_TYPE_KEYS` string map used for stable JSON keys.
- 3 scenes: `bootstrap.tscn`, `main_menu.tscn`, `run.tscn`. UI built programmatically on `_ready` so the scene files stay minimal.
- One authored `.tres` per data type under `assets/data/` + `balance_config.tres` under `assets/config/`.
- Custom minimal test runner (`tests/test_runner.gd` + `.tscn`) with a `TestCase` base + assertion helpers. Five suites: event bus, save migrator, save system, currency wallet, scene router sanity.
- Docs: this file, `session-notes.md`, `continue-m0-prompt.md`.

## Deviations from the original Unity plan

The plan doc was rewritten for Godot (see §4 of `shadowheld-framework-and-build-plan.md`). Deviations from the Unity-era architecture decisions specifically:

1. **Autoloads replace `ServiceLocator`.** Godot's autoload system is idiomatic for long-lived globals. There is no ServiceLocator class. Cost: no runtime service swap from test code without touching the autoload directly. Mitigation: test seams are explicit methods on each autoload (`SaveSystem.set_save_root_for_tests`, `Balance.set_config_for_tests`).

2. **Native signals replace the custom `EventBus` class.** `EventBus` is still a single Node (the autoload) but its "events" are Godot signals declared on that Node, not custom delegate machinery. Subscribers use `EventBus.enemy_killed.connect(...)`. Cost: no `IDisposable` subscription handles — disconnection is via `disconnect(callable)` or automatic when the connected Node is freed.

3. **`GameManager` split into two pieces.** `Bootstrap` is a plain Node script on the Bootstrap scene that runs once on game start. `SceneRouter` is the autoload that owns scene transitions. The Unity-era "single GameManager that does everything" doesn't map cleanly onto Godot's autoload model.

4. **`ScriptableObject` → `Resource`.** Every data type inherits from `Resource` and is authored as a `.tres` file. `OnValidate` doesn't exist; `@export_range` and `_validate()` cover clamping.

5. **SaveData uses stable string keys for currencies.** Plan said `Dictionary<CurrencyType, long>` — in Godot the JSON serialises enum ints as "0"/"1"/etc., which would break if the enum ever gets a new value inserted. Stable snake_case strings (`"gold"`, `"gems"`) in `Enums.CURRENCY_TYPE_KEYS` are the durable choice.

6. **Test framework is custom, not GUT.** GUT is the Godot standard but adds ~50 files for M0's 30-ish tests. The custom runner (`tests/test_runner.gd`) is 100 lines, headless-CI-friendly, and exits non-zero on failure. Upgrade to GUT when the suite crosses ~50 tests or starts needing mocks.

7. **`InMemoryFileStore` seam replaced by `user://` subdirectories.** Each test creates `user://test_saves_<timestamp>/` and cleans up in `after_each`. No seam class needed — Godot's `user://` maps to a real filesystem we can just carve up.

8. **Added `GoldReward` field to `EnemyData`.** Same deviation as the Unity build — the wallet needs a concrete gold value to credit on kill. Falls back to `Balance.config.stub_gold_per_kill` when zero.

## Verified — 2026-05-04 (Godot 4.6.2 stable, Fedora)

- Project boots headless with **zero errors** after `.godot/` cache is generated. `godot --headless --path . --quit-after N` runs clean.
- All 30 unit tests pass: `godot --headless --path . tests/test_runner.tscn` → `Failures: 0`, exit 0.
- All 9 `.tres` files deserialise into their declared Resource subclass: `godot --headless --path . --script tests/verify_tres.gd` → all OK.
- Full Bootstrap → MainMenu → Run → MainMenu scene flow drives end-to-end, with every expected EventBus signal firing in order: `godot --headless --path . --script tests/integration_scene_flow.gd`.
- Save round-trip survives a real process restart through `user://`: `… --script tests/integration_save_roundtrip.gd -- write` then `… -- read` confirms 500 gold persists across two distinct invocations.

Two real fixes were needed during verification:

1. `SaveSystem.start_auto_save()` called `Engine.get_main_loop().has_node(...)` — `SceneTree` has no `has_node`. Replaced with `(Engine.get_main_loop() as SceneTree).root.has_node("Balance")`.
2. `tests/test_scene_router.test_save_system_current_is_hydrated_on_boot` was order-dependent — earlier suites mutate `SaveSystem.current`. Now resets to a fresh save root inside the test itself.

Two new headless integration scripts were added so future contributors can re-run the verification without the editor:

- `tests/verify_tres.gd` — Resource-load smoke for every authored `.tres`.
- `tests/integration_scene_flow.gd` — drives Bootstrap → MainMenu → Run → MainMenu and asserts the EventBus log.
- `tests/integration_save_roundtrip.gd` — `-- write` then `-- read` proves disk persistence across a process restart.

## Not yet executed / blocked on Android prereqs

The remaining checklist items require a one-time host setup that wasn't done in this session:

- **Android APK build** (`--export-debug "Android" builds/android/shadowheld-m0-debug.apk`). Currently fails: no Java JDK installed, no Android SDK path configured in Editor Settings, no Godot Android export templates downloaded.
- **APK install + on-device smoke test.** Requires `adb` (`android-tools` package) and a physical device with USB debugging.

To unblock these, the next engineer needs to:

```bash
sudo dnf install java-17-openjdk-devel android-tools
# Install Android command-line tools / SDK and point Godot at it via
#   Editor Settings → Export → Android → Android SDK Path
# Editor → Manage Export Templates → Download and Install (matching the editor's exact 4.6.2 version)
# Auto-create debug keystore:
keytool -genkey -v -keystore ~/.android/debug.keystore -alias androiddebugkey -keyalg RSA -validity 10000
```

Then the export-debug + adb install + device smoke can run.

- **No URP/2D lighting assets.** Pure `ColorRect` placeholder backgrounds in the scenes; real CanvasModulate / Light2D work is M1+.

- **No CI.** Fedora runner with `godot --headless` is trivial to set up now that all three integration scripts exist; add when the suite grows or a second contributor joins.

## Recommended next step

Before any M1 combat code: the Day 2 plan item — **on-device smoke test**. Open Godot, verify no console errors, run `tests/test_runner.tscn` and confirm all suites pass, export a debug APK via the GUI, `adb install` and open on a real Android device, confirm Bootstrap → MainMenu → Run works and a save file lands under `/data/data/com.shadowheld.game/files/` (or wherever Godot maps `user://` on your device). Every M1 feature assumes the skeleton boots; catching scene/resource/autoload drift *now* is cheaper than catching it when combat code is masking a misconfigured project.
