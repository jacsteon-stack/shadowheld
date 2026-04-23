# Shadowheld (Godot)

Dark-fantasy idle roguelite for Android (iOS to follow). Built in **Godot 4.x**, GDScript. Data-driven via `Resource` classes, Autoload-based event bus and service registry, versioned save system, Firebase Remote Config seam in place (not wired yet). Full design in [shadowheld-framework-and-build-plan.md](shadowheld-framework-and-build-plan.md) — §4 is authoritative.

This repo is the M0 Foundations skeleton: project bootstraps, has the full folder structure, core systems (EventBus, Balance, SaveSystem, CurrencyWallet, SceneRouter) are real and tested, scenes wire Bootstrap → MainMenu → Run and back. No gameplay, no SDKs, no content beyond one example resource per data type.

> The earlier Unity version of this project is archived at `../Game-Unity-archive/` for reference only.

---

## Fedora setup

### Install Godot 4

Pick one:

```bash
# Option A — Fedora repo (usually slightly behind latest)
sudo dnf install godot

# Option B — Flatpak (sandboxed, latest-stable)
flatpak install flathub org.godotengine.Godot

# Option C — Direct binary from godotengine.org (latest, simplest for export templates)
#   Download Godot_v4.x-stable_linux.x86_64.zip
#   unzip -d ~/.local/opt/godot/
#   ln -s ~/.local/opt/godot/Godot_v4.x-stable_linux.x86_64 ~/.local/bin/godot
```

### Install Android build deps

```bash
sudo dnf install java-17-openjdk-devel android-tools
```

Then in Godot: **Editor → Manage Export Templates → Download and Install**. Also point Godot at your Android SDK: **Editor → Editor Settings → Export/Android** — set the SDK path (install via Android Studio command-line tools or `sdkmanager`).

Debug keystore Godot will auto-generate if you leave the path blank.

### Open the project

```bash
godot --editor --path "$(pwd)"
```

First open resolves imports for ~30 seconds. Main scene is `scenes/bootstrap.tscn`. Press F5 or click Play — Bootstrap should auto-transition to MainMenu, clicking **Start Run** loads Run, clicking **End Run** returns.

---

## Run tests

```bash
godot --headless --path "$(pwd)" --quit-after 30 tests/test_runner.tscn
```

The test runner logs PASS/FAIL per case and exits non-zero on any failure, so it's CI-friendly as-is.

---

## Build Android APK

### Via GUI

**Project → Export → Android → Export Project…** → `builds/android/shadowheld-m0-debug.apk`.

### Via CLI

```bash
godot --headless --path "$(pwd)" \
  --export-debug "Android" "builds/android/shadowheld-m0-debug.apk"
```

Preset `Android` is defined in `export_presets.cfg`.

> **M0 status:** The Godot authoring host had no Godot install so the project has never been opened or built. See [docs/m0-status.md](docs/m0-status.md) and [docs/continue-m0-prompt.md](docs/continue-m0-prompt.md).

---

## Folder structure

```
/
  project.godot                Godot project config + autoloads
  export_presets.cfg           Android export preset
  icon.svg                     Placeholder app icon
  /scripts
    /core                      EventBus, Balance, BalanceConfig, enums
    /data                      Resource classes + /events/
    /save                      SaveSystem, SaveData, SaveMigrator
    /economy                   CurrencyWallet
    /bootstrap                 SceneRouter, bootstrap node script
    /ui                        MainMenuController, RunSceneController
    /gameplay /progression /idle /services   (empty skeletons for M1+)
  /scenes                      bootstrap.tscn, main_menu.tscn, run.tscn
  /assets
    /config/balance_config.tres
    /data/{enemies,gear,affixes,talents,waves,floors,classes,relics}/
  /tests                       test_runner.tscn + test_*.gd
  /docs                        m0-status, session-notes, continue-m0-prompt
```

### Autoload singletons

Set up in `project.godot` under `[autoload]`:

- **EventBus** — typed signals for every cross-system event (`enemy_killed`, `currency_changed`, `scene_transition_requested`, …).
- **Balance** — loads `balance_config.tres`; exposes as `Balance.config.*`.
- **SaveSystem** — loads save on boot, writes on pause / quit / 60s ticker / explicit call.
- **CurrencyWallet** — subscribes to `enemy_killed`, mutates persisted currency state.
- **SceneRouter** — subscribes to `scene_transition_requested`, calls `get_tree().change_scene_to_file()`. UI never calls scene transitions directly.

### Architectural rules

- No new autoloads without a PR justification. Autoloads are global state.
- No direct Node references across systems. Go through EventBus signals.
- `SaveData` shape changes require a `SaveMigrator` entry + bump of `SaveData.CURRENT_SCHEMA_VERSION` + a migration test.
- Enums live in `scripts/core/enums.gd`, referenced as e.g. `Enums.CurrencyType.GOLD`.

## Design doc

[shadowheld-framework-and-build-plan.md](shadowheld-framework-and-build-plan.md) — systems, architecture, roadmap, open questions. §4 wins over anything else.
