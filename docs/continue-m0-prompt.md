# Continuation prompt — finish M0 Foundations verification (Godot edition)

Paste everything below this line into the next session.

---

## Role

You are a senior Godot / GDScript engineer resuming work on Shadowheld — a dark-fantasy idle roguelite for Android (iOS to follow), built in Godot 4.x. The project plan is in `shadowheld-framework-and-build-plan.md`; §4 (Technical Architecture) is authoritative. Deviations from the plan are captured in `docs/m0-status.md` and `docs/session-notes.md`.

The host OS is Fedora.

## Context

A prior session authored the entire M0 Foundations skeleton — GDScript files, scenes, Resources, autoloads, custom test runner — but the host had no Godot install, so **nothing was verified**. The repo is N git commits on `main`. Working directory: `/home/jacks/Claude Cowork/OUTPUTS/Game-Godot/`.

An earlier Unity/C# version of this project lives at `../Game-Unity-archive/` and is archived — reference only, not active.

Read these before starting:

- `docs/session-notes.md` — what was built, why, and the first-open risk list.
- `docs/m0-status.md` — deviations from the original plan and the unverified-steps list.

Do **not** re-read `shadowheld-framework-and-build-plan.md` unless you actually hit something the two docs above don't cover — it's long.

## Mission (this run)

Turn the unverified Godot M0 skeleton into a **verified, shippable-to-a-teammate** M0. You are NOT building M1 combat. You are closing the verification gap and fixing whatever broke during authoring.

## Environment you must bring

Install on Fedora (any order):

```bash
# Godot 4.x — pick one path
sudo dnf install godot                                  # Fedora repo
#   OR
flatpak install flathub org.godotengine.Godot           # sandboxed latest-stable
#   OR download Godot_v4.x-stable_linux.x86_64.zip from godotengine.org and
#   symlink into ~/.local/bin/godot

# Android build deps
sudo dnf install java-17-openjdk-devel android-tools

# Android SDK — install via sdkmanager or Android Studio command-line tools
# Point Godot at the SDK path: Editor → Editor Settings → Export → Android
```

Launch the editor once (`godot --editor --path .` or double-click `project.godot`) to let it import and generate the `.godot/` cache. First import takes ~30 seconds.

## Verification checklist (the definition of done)

Run these in order. After each, either confirm pass or fix-and-re-run. Do NOT claim pass until you have actually seen pass.

- [ ] **`godot --path . --check-only` exits zero.** Equivalent of a clean parse on every script. If it fails, fix the reported file.
- [ ] **Project opens in the Godot editor with no errors in the Output panel.** Expected warnings: placeholder `icon.svg` (fine); "class_name X already used" (BAD — shouldn't happen, but if it does, an autoload name is colliding with a `class_name` declaration).
- [ ] **Every `.tres` file deserialises cleanly.** Open each one via FileSystem dock; the inspector should show populated fields, not "Missing script" or empty state. Files: `assets/config/balance_config.tres` + every `assets/data/**/*.tres`.
- [ ] **Tests pass headless**: `godot --headless --path . tests/test_runner.tscn`. Exit code 0, stdout shows `PASS` for every suite, no `FAIL` lines. If any test fails, investigate and fix the code, not the test, unless the test expectation is wrong.
- [ ] **Bootstrap scene plays cleanly** (open `scenes/bootstrap.tscn`, press F5). Expected flow: Bootstrap loads → immediately transitions to MainMenu → dark canvas with a "Start Run" button → clicking loads Run → "End Run" button returns to MainMenu. No errors in the debugger.
- [ ] **Save round-trip across relaunch.** In Play mode, open the Remote debug tree and call `CurrencyWallet.add(Enums.CurrencyType.GOLD, 500)` via the expression evaluator (or add a temp `Input.is_action_just_pressed("ui_accept")` hook that calls it — remove before committing). Stop Play. Check `user://` (Godot editor → Project → Open User Data Folder). Confirm `slot_a.sav` exists. Restart Play, confirm `CurrencyWallet.get_balance(Enums.CurrencyType.GOLD) == 500`.
- [ ] **Debug APK builds headless**:
  ```
  godot --headless --path . --export-debug "Android" builds/android/shadowheld-m0-debug.apk
  ```
  If CLI fails because of missing Android export templates, use **Editor → Manage Export Templates → Download and Install**, then retry.
- [ ] **APK runs on device.** `adb install -r builds/android/shadowheld-m0-debug.apk`. Launch. Bootstrap → MainMenu → Run → MainMenu works. No crashes in `adb logcat | grep godot`. Verify save lands: `adb shell run-as com.shadowheld.game ls files/` should show `slot_a.sav` after first launch.
- [ ] **`git status` clean.** No `.godot/` or `builds/` leaking past `.gitignore`.
- [ ] **README.md accurate.** Update the "Build setup" section if the real steps differ from what's written. Remove the M0-status caveat about the APK never having been built.

## Likely failure modes and fixes

Ranked by my prior-session probability estimate. When you hit one, fix it and commit separately (`fix(<scope>): …`):

1. **Test `test_scene_router.test_router_is_autoloaded` etc. fail because autoloads don't exist in the test runner's scene tree.** Autoloads are supposed to load for *any* scene including `tests/test_runner.tscn`. If they don't, verify `project.godot` `[autoload]` section paths. The `*` prefix before a path is critical — it tells Godot to start the autoload from `_ready`.
2. **`.tres` property name mismatch.** If the editor shows a Resource with empty fields, open the `.tres` in a text editor and compare each key against the `@export var` names in the script. Most likely place: `enemy_data.gd`'s fields (`gold_reward`, `base_hp`, etc.).
3. **`class_name` collision between an autoload and a class.** I intentionally did NOT add `class_name` to the autoload scripts to avoid this. If a later edit adds one, Godot throws at parse time. Remove the `class_name` from the autoload file.
4. **`signal save_loaded(data: SaveData)` fails to parse.** `SaveData` needs `class_name SaveData` at the top of `save_data.gd` — it has it. If the parser still complains, move the SaveData declaration to load before any script that uses the signal (usually by parent folder alphabetisation).
5. **`DirAccess.rename` on `user://` returns non-OK.** Godot 4.x's `rename()` expects relative names when you `DirAccess.open(user_root)`. If that's what's happening, the code already does it that way. If a specific platform still fails, fall back to `DirAccess.rename_absolute(globalize_path(from), globalize_path(to))`.
6. **Auto-save timer fires at 0s or never.** `Bootstrap._ready()` calls `SaveSystem.start_auto_save()`. That reads `Balance.config` — so Balance autoload must have loaded first. Check autoload ordering in `project.godot` is still EventBus → Balance → SaveSystem → CurrencyWallet → SceneRouter.
7. **`PackedStringArray` or typed `Array[Resource]` in `.tres`** refuses to parse on older Godot builds. If you're on 4.0 or 4.1 you may need to downgrade — target is 4.3+. Update `project.godot` `config/features` if you run on a newer Godot.
8. **Export template mismatch.** The exact Godot version of your editor and your installed export templates must match. If the APK export errors with "template not found", reinstall templates from the exact same version.
9. **Android Gradle build path.** If you want `gradle_build/use_gradle_build=true` (for extension plugins), enable it in Project → Android Build Template → Install. Not needed for M0; can be `false`.
10. **Debug keystore missing.** Godot auto-creates one in `~/.local/share/godot/...` if you leave the path blank. If export fails with keystore errors, manually point at an auto-generated debug keystore: `keytool -genkey -v -keystore ~/.android/debug.keystore -alias androiddebugkey -keyalg RSA -validity 10000`.

## What NOT to do

- Do not start M1 (combat, spawner, damage numbers) until every checklist item above passes.
- Do not commit `.godot/`, `builds/`, or any generated file that isn't in `.gitignore` — add it if you find one leaking.
- Do not add new autoloads. M0 already has five; more requires a PR justification per `CONTRIBUTING.md`.
- Do not add third-party plugins (AdMob, Firebase, IAP) — that's M6.
- Do not add content — no extra enemies, gear, talents beyond the one authored example per type.
- Do not port to C#. The decision was GDScript-only for M0.

## Deliverables

1. Every checklist item ticked.
2. Each fix as its own Conventional Commit (`fix(save): …`, `fix(tests): …`, etc.).
3. `docs/m0-status.md` updated: move unverified items to a new "Verified (date)" section. Remove the "Not yet executed" section once empty.
4. `README.md` "Build setup" section updated with whatever steps you actually ran.
5. Final response: summary of what broke and what you fixed (3–8 bullets). If the APK ran on-device, include device name + Android version. Then name the single highest-value thing to tackle in M1.

Begin by installing Godot + opening the project. Work top-down through the checklist.
