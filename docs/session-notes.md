# Session notes

## 2026-04-23 — Godot port of the M0 skeleton (unverified)

### What shipped

Full M0 skeleton authored in Godot 4.x / GDScript, replacing the Unity 6 / C# version that now lives at `../Game-Unity-archive/`:

- `project.godot` configures product/company, Android portrait orientation, Compatibility renderer, and five autoloads (EventBus, Balance, SaveSystem, CurrencyWallet, SceneRouter) in correct init order.
- Repo hygiene: `.gitignore` (Godot `.godot/` caches, Android `*.keystore`, builds), `.gitattributes` (LF line endings, binary classifications), `.editorconfig` (tab indent per Godot convention).
- Core scripts: `enums.gd` with five enums plus an iteration list and stable string keys for JSON; `event_bus.gd` with typed signals; `balance_config.gd` (Resource class); `balance.gd` (autoload wrapper).
- Data Resources: `enemy_data`, `gear_data`, `affix_data`, `talent_node_data`, `wave_data`, `floor_data`, `class_data`, `relic_data` plus helper `enemy_roll` and `base_stat`.
- Save system: `save_data` with hydration, `save_migrator` with v0→v1, `save_system` autoload implementing gzip-compressed JSON dual-slot rotation with atomic write via tmp+rename. Auto-save timer driven by `Balance.config.auto_save_interval_seconds`. Responds to `NOTIFICATION_APPLICATION_PAUSED` and `NOTIFICATION_WM_CLOSE_REQUEST`.
- Economy: `currency_wallet.gd` autoload subscribes to `enemy_killed`, clamps `add` to per-currency caps, rejects bad `try_spend` with `false` return.
- Bootstrap: `bootstrap.gd` on the Bootstrap scene kicks off Load → auto-save timer → `game_booted` → scene transition to MainMenu. `scene_router.gd` autoload is the single owner of `change_scene_to_file`.
- UI: `main_menu_controller.gd` + `run_scene_controller.gd` build canvas + button programmatically so scene files stay minimal.
- Three scenes: `bootstrap.tscn`, `main_menu.tscn`, `run.tscn`.
- One authored `.tres` per data type under `assets/data/` + `balance_config.tres` under `assets/config/`.
- Test runner + 5 suites (event bus, save migrator, save system, currency wallet, scene router sanity). ~35 tests total.
- `export_presets.cfg` for Android: package `com.shadowheld.game`, ARM64 only, portrait fullscreen.
- Docs: this file, `m0-status.md`, `continue-m0-prompt.md`.

### What did NOT run

Godot was not installed on the authoring host. So:

- Project has **never been opened** in the Godot editor.
- **Zero tests have executed.**
- **No APK has been built.**
- Scene Bootstrap → MainMenu → Run transition **never exercised**.
- Save round-trip on real disk (`user://`) **never exercised**.

Everything was authored from the Godot 4.x GDScript and resource-file specifications. First time Godot opens this, things will either work or fail loud — fix root causes, do not paper over.

### Key design decisions (differences from the Unity skeleton)

Captured in `m0-status.md`. Biggest ones:

1. **Autoloads replace `ServiceLocator`.** Five of them (EventBus, Balance, SaveSystem, CurrencyWallet, SceneRouter). Test seams are explicit methods on each autoload.
2. **Native signals replace the custom typed event bus class.** `EventBus` is still one Node, but it's just a collection of typed signals.
3. **`GameManager` split**: `Bootstrap` (scene-attached Node) owns the boot sequence, `SceneRouter` (autoload) owns scene transitions.
4. **Currencies persisted with stable string keys** (`"gold"`, `"gems"`) rather than enum ints — durable across enum refactors.
5. **Test framework is custom** (100-line runner + assertion helpers), upgradeable to GUT when the suite crosses ~50 tests.
6. **User-scoped test sandboxing** via `set_save_root_for_tests("user://test_<ts>/")`, replacing the C# `InMemoryFileStore` seam.
7. **Engine-neutral sections of the plan doc kept verbatim** (§1-3, §5-11); §4 rewritten for Godot; §12 rewritten for Fedora + `godot --headless` tooling.

### Risks to watch on first Godot open

Ranked by my guess at probability:

1. **`.tres` property-name mismatch.** The YAML keys in resource files must match `@export` property names verbatim. If a rename happens post-authoring, that resource will fail to load. Double-check `gold_reward`, `stub_gold_per_kill`, `affix_slots`, `value_min`/`value_max`, `enemy_rolls`, `modifier_pool`, `base_stats`, `starting_abilities`, `effect_description`, `essence_cost`.
2. **`script_class` in `.tres` header.** Godot 4 uses `script_class="ClassName"` as a hint; the real binding is via `[ext_resource type="Script"]` + `script = ExtResource(...)` in `[resource]`. If the editor complains about the class hint, strip it — the `script` property is authoritative.
3. **Autoload class name shadow.** If an autoload is named `EventBus` AND the script declares `class_name EventBus`, subsequent `class_name` references will collide. I did NOT add `class_name` to any autoload file. If you see "class already exists" errors, this is the reason.
4. **Typed signal with user class parameter.** `signal save_loaded(data: SaveData)` requires `SaveData` to be a recognised type at parse time. SaveData has `class_name SaveData` at the top of its file, so Godot's parser picks it up. If you see "unresolved type", verify the class_name hasn't been removed.
5. **`DirAccess.rename` vs tmp-suffix path resolution.** The `_atomic_write_gzip` implementation assumes `DirAccess.open(_save_root)` works with `user://` prefix. Godot 4 handles this; if you see rename errors on Android specifically, check sandboxing — `user://` path globalisation has changed across 4.x patches.
6. **`DirAccess.remove_absolute` on `user://` path.** Needs globalisation; I handle that via `ProjectSettings.globalize_path`. If deletion silently fails on any platform, use `DirAccess.open(path).remove(...)` instead.
7. **Auto-save timer started in `start_auto_save()` which reads from `Balance.config`.** Called from `Bootstrap._ready()` AFTER Balance autoload's `_ready` has run. Godot calls autoload `_ready`s in the order they appear in `project.godot`, and Bootstrap runs after autoloads, so this is safe — but only if the Autoload ordering in `project.godot` isn't accidentally reshuffled.
8. **Signal type parameters shown as `int` for enum.** Godot 4 signals can't declare the enum type for parameters directly; `currency_changed(type: int, ...)` is correct. Subscribers should still pass `Enums.CurrencyType.GOLD` which is an int under the hood. Shouldn't cause issues but might confuse someone reading the bus.

### Quick-reference map

```
scripts/core        enums, event_bus (autoload), balance_config, balance (autoload)
scripts/data        8 Resource classes + enemy_roll + base_stat
scripts/save        save_data, save_migrator, save_system (autoload)
scripts/economy     currency_wallet (autoload)
scripts/bootstrap   bootstrap (scene script), scene_router (autoload)
scripts/ui          main_menu_controller, run_scene_controller
scripts/gameplay    (empty; M1+)
scripts/progression (empty; M3+)
scripts/idle        (empty; M4+)
scripts/services    (empty; M6+)
scenes              bootstrap, main_menu, run
assets/config       balance_config.tres
assets/data/*       one example resource per data type
tests               test_case, test_runner (scene + script), 5 suites
```

### Next time

Open `docs/continue-m0-prompt.md` and feed it to the next agent. It's self-contained — no need to re-read the plan or this session-notes.

### Related — Unity version

Archived at `../Game-Unity-archive/` for reference. Same architectural decisions (EventBus, dual-slot save, CurrencyWallet, data as authored assets) — just in C#/MonoBehaviour/ScriptableObject instead of GDScript/Node/Resource. Tests, SaveMigrator logic, and BalanceConfig field list all ported directly.
