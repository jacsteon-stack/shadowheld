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
- **Debug APK builds** to `builds/android/shadowheld-m0-debug.apk` — 78 MB, package `com.shadowheld.game`, target SDK 34, version 0.1.0-m0, signed with v2 scheme.

Real fixes during verification:

1. `SaveSystem.start_auto_save()` called `Engine.get_main_loop().has_node(...)` — `SceneTree` has no `has_node`. Replaced with `(Engine.get_main_loop() as SceneTree).root.has_node("Balance")`.
2. `tests/test_scene_router.test_save_system_current_is_hydrated_on_boot` was order-dependent — earlier suites mutate `SaveSystem.current`. Now resets to a fresh save root inside the test itself.
3. `project.godot` now sets `rendering/textures/vram_compression/import_etc2_astc=true`. Without it, `ResourceImporterTextureSettings::should_import_etc2_astc()` returns false on Linux desktops, and the Android export validator silently rejects the build with an empty error message.
4. `export_presets.cfg`: `gradle_build/use_gradle_build=true`, explicit `gradle_build/min_sdk=24`/`target_sdk=34`. The `keystore/debug` triplet is left empty in the preset — Godot's signing code falls back to the per-machine values in `editor_settings-4.6.tres` (`export/android/debug_keystore` + `_pass`). All three preset fields must be empty (or all three filled) — a half-filled triplet trips a misleading validator error.

New headless integration scripts so the verification is repeatable and CI-friendly:

- `tests/verify_tres.gd` — Resource-load smoke for every authored `.tres`.
- `tests/integration_scene_flow.gd` — drives Bootstrap → MainMenu → Run → MainMenu and asserts the EventBus log.
- `tests/integration_save_roundtrip.gd` — `-- write` then `-- read` proves disk persistence across a process restart.

## Android build setup (one-time per machine)

Setup that worked on Fedora 43 with no sudo (system Java was 25, which Gradle 8.11 rejects):

```bash
# 1. Android SDK command-line tools
mkdir -p ~/Android/Sdk/cmdline-tools
cd /tmp && curl -L -o cmdline-tools.zip \
  https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip
unzip cmdline-tools.zip && mv cmdline-tools ~/Android/Sdk/cmdline-tools/latest

# 2. Required SDK packages (~500 MB)
export ANDROID_HOME=$HOME/Android/Sdk
export PATH=$ANDROID_HOME/cmdline-tools/latest/bin:$PATH
yes | sdkmanager --licenses
sdkmanager "platform-tools" "build-tools;34.0.0" "platforms;android-34"

# 3. Godot 4.6.2 export templates (~1.3 GB)
mkdir -p ~/.local/share/godot/export_templates
cd ~/.local/share/godot/export_templates
curl -L -o templates.tpz \
  https://github.com/godotengine/godot-builds/releases/download/4.6.2-stable/Godot_v4.6.2-stable_export_templates.tpz
unzip templates.tpz && mv templates 4.6.2.stable && rm templates.tpz

# 4. Portable Temurin JDK 17 (Gradle 8.11 doesn't support newer JDKs; ~190 MB)
mkdir -p ~/.local/jvm
cd ~/.local/jvm
curl -L -o jdk17.tar.gz \
  'https://github.com/adoptium/temurin17-binaries/releases/download/jdk-17.0.13%2B11/OpenJDK17U-jdk_x64_linux_hotspot_17.0.13_11.tar.gz'
tar -xzf jdk17.tar.gz && rm jdk17.tar.gz

# 5. Generate the debug keystore
mkdir -p ~/.local/share/godot/keystores
keytool -genkey -v -keystore ~/.local/share/godot/keystores/debug.keystore \
  -alias androiddebugkey -keyalg RSA -keysize 2048 -validity 10000 \
  -storepass android -keypass android -dname "CN=Android Debug,O=Android,C=US"

# 6. Tell Godot where everything lives — open the editor once so it writes the
#    settings file, then patch in the paths:
sed -i \
  -e 's|^export/android/java_sdk_path = .*|export/android/java_sdk_path = "/home/'$USER'/.local/jvm/jdk-17.0.13+11"|' \
  -e 's|^export/android/android_sdk_path = .*|export/android/android_sdk_path = "/home/'$USER'/Android/Sdk"|' \
  -e 's|^export/android/debug_keystore = .*|export/android/debug_keystore = "/home/'$USER'/.local/share/godot/keystores/debug.keystore"|' \
  -e 's|^export/android/debug_keystore_pass = .*|export/android/debug_keystore_pass = "android"|' \
  ~/.config/godot/editor_settings-4.6.tres

# 7. Per-project: install the Android Gradle build template into android/
#    The android/ folder is gitignored — every dev does this once.
mkdir -p android/build && cd android/build
unzip -q ~/.local/share/godot/export_templates/4.6.2.stable/android_source.zip
cd .. && touch .gdignore && echo "4.6.2.stable" > .build_version

# 8. Build the APK
cd <project_root>
export ANDROID_HOME=$HOME/Android/Sdk
export JAVA_HOME=$HOME/.local/jvm/jdk-17.0.13+11
godot --headless --path . --export-debug "Android" builds/android/shadowheld-m0-debug.apk
```

If `dnf` access is available, replace step 4 with `sudo dnf install java-17-openjdk-devel` and skip the JDK 17 download — but the `export/android/java_sdk_path` path then points at `/usr/lib/jvm/java-17-openjdk` instead.

## Still pending

- **APK install + on-device smoke test.** Needs a physical Android device with USB debugging enabled; no device was attached during this session. Once attached: `adb install -r builds/android/shadowheld-m0-debug.apk`, launch, confirm Bootstrap → MainMenu → Run → MainMenu and that `slot_a.sav` lands in `/data/data/com.shadowheld.game/files/`.

- **No URP/2D lighting assets.** Pure `ColorRect` placeholder backgrounds in the scenes; real CanvasModulate / Light2D work is M1+.

- **No CI.** Fedora runner with `godot --headless` is trivial to set up now that all three integration scripts exist; add when the suite grows or a second contributor joins.

## Recommended next step

Before any M1 combat code: the Day 2 plan item — **on-device smoke test**. Open Godot, verify no console errors, run `tests/test_runner.tscn` and confirm all suites pass, export a debug APK via the GUI, `adb install` and open on a real Android device, confirm Bootstrap → MainMenu → Run works and a save file lands under `/data/data/com.shadowheld.game/files/` (or wherever Godot maps `user://` on your device). Every M1 feature assumes the skeleton boots; catching scene/resource/autoload drift *now* is cheaper than catching it when combat code is masking a misconfigured project.

> **Update 2026-06-09 — M1 combat prototype has landed.** All 17 tasks built, verified (78 unit tests + 2 headless integration scripts, all green), and committed on `feat/m1-combat-prototype` (not yet merged); final whole-branch review found 0 blocker/major issues. See `session-notes.md` (the "2026-06-09 — M1 combat prototype: COMPLETE" section) for the full rundown, deviations, and recorded nits. The on-device APK smoke above is still pending (needs a physical device); an in-editor F5 visual smoke is the remaining manual check. **Next milestone: M2 — floors / boss / choice-cards** (see `shadowheld-framework-and-build-plan.md`).
