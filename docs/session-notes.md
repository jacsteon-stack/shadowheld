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

---

## 2026-06-08 — M1 combat prototype: design + plan done, build in progress (paused)

Working on branch **`feat/m1-combat-prototype`** (NOT merged to `main`). M0 stays verified/complete.

### What this session produced

1. **Brainstormed + locked the M1 design** (via the superpowers brainstorming flow, with a browser visual companion for the perspective/HUD calls). Key decisions:
   - **Perspective:** centered arena (horde/survivor — swarm closes in), diverging from the plan's old side-scrolling default.
   - **Hero:** stationary ranged turret, auto-fires at nearest enemy.
   - **Interactivity:** auto-attack + **one** manual active ability ("Nova", tap = damage-all + cooldown).
   - **Architecture:** hybrid — idiomatic `Node2D` entities, but the whole fight is a deterministic `tick(delta)` sim with **manual circle-distance collision** (no physics `Area2D`), and numeric rules live in pure headlessly-tested helpers.
   - **HUD:** "Option A" (HP top-left, wave top-center, Nova bottom-center) **plus a top-right gold ticker**.
   - **Deferred (M7):** customizable/movable HUD (drag-place, per-element scale/opacity, handedness presets, layout persisted in save). Recorded in spec §18 + mirrored next to M7 in the build plan. M1 only builds the forward-compat HUD structuring.

2. **Spec** committed: `docs/superpowers/specs/2026-06-08-m1-combat-prototype-design.md` (approved by Jackson).

3. **Implementation plan** committed: `docs/superpowers/plans/2026-06-08-m1-combat-prototype.md` — **17 TDD tasks**, each with complete GDScript, exact `godot --headless` commands, and expected output. This is the source of truth for the remaining build.

4. **Executing via subagent-driven development** (fresh subagent per task + spec review + code-quality review). Progress so far:
   - **Tasks 1–6 implemented and committed; suite green at 59 tests, 0 failures.**
     - T1 CombatMath, T2 Targeting, T3 WaveTable, T4 WaveSpawner (pure helpers)
     - T5 EventBus combat signals (`wave_started`, `wave_cleared`, `player_health_changed`)
     - T6 BalanceConfig M1 knobs (`m1_*` block + `m1_validate()`)
   - T1 passed both reviews (spec ✅ + quality ✅; two boundary tests added). **T2 spec-reviewed ✅ but its code-quality review and the T3–T6 reviews were not all confirmed in-session** — re-run those, or rely on the final whole-branch review (plan Task 18) to catch anything.

### How to resume (next session)

1. `cd OUTPUTS/Game-Godot`, confirm branch `feat/m1-combat-prototype`, run `godot --headless --path . tests/test_runner.tscn` → expect `Failures: 0`.
2. Open the plan `docs/superpowers/plans/2026-06-08-m1-combat-prototype.md` and continue **subagent-driven execution from Task 7** (DamageNumber) through Task 17. Each task's full text + code is in the plan — hand it to the implementer subagent verbatim; don't make the subagent re-read the file.
3. Then plan Task 18 (final whole-branch code review) and Task 19 (finish the branch → merge/PR per `superpowers:finishing-a-development-branch`).

### Two Godot gotchas that bit us (carry forward to every new-script task)

- **Class cache:** a new `class_name` script must be in Godot's **gitignored** `.godot/global_script_class_cache.cfg` for the headless runner to resolve it. If a test run fails with "Identifier '<Class>' not declared", run `godot --headless --path . --import` once to regenerate caches, then re-run tests. Never commit `.godot/`.
- **`.uid` sidecars:** this repo **tracks** `*.uid` files next to scripts (M0 did this deliberately). Commit each new script's `.uid` alongside it; otherwise they linger untracked.

### Still pending from M0 (unchanged)

On-device APK smoke test still needs a physical Android phone attached — not done. M1 is verified headless + in-editor only, same as M0.

---

## 2026-06-08 (session 2) — M1 build: Tasks 7–11 landed, paused mid-Task-11 review

Branch **`feat/m1-combat-prototype`** (NOT merged). HEAD = `8be9120`. **Suite green: 75 tests, 0 failures, exit 0.** Working tree clean (only untracked `.claude/`, which must NEVER be committed).

### Progress this session (Tasks 7–11 — all implemented & committed)

| Task | Commit | What | Review status |
|---|---|---|---|
| 7 DamageNumber | `a0359c1` | pooled floating combat text | Built by a prior session; verified plan-identical + 62/62 green directly this session ✅ |
| 8 Projectile | `84d2ecc` | pooled straight-line projectile | Combined spec+quality review ✅ APPROVED |
| 9 Enemy | `251af47` | pooled swarm enemy (move/damage/contact-timer) | Combined spec+quality review ✅ APPROVED |
| 10 Hero | `a2c381c` | stationary ranged turret (fire timer/HP/death→bus) | Combined spec+quality review ✅ APPROVED |
| 11 CombatArena | `8be9120` | tick-based fight orchestrator + pooling + win/lose state machine | **IMPLEMENTED & COMMITTED, but the two-stage review was NOT run before pausing** |

### ⚠️ FIRST thing to do on pickup

**Run Task 11 (CombatArena) review before starting Task 12.** Per method, Arena/HUD/controller/integration get *separate* spec-compliance and code-quality reviewers (not combined). CombatArena (`scripts/gameplay/combat_arena.gd`, 235 lines, committed verbatim from the plan) has **no unit test by design** — it needs a live scene tree and is fully exercised by `tests/integration_combat.gd` (Task 16). So the review is a code read against plan Task 11 + confirm the suite is still 75/0. The behaviour gets proven in Task 16.

### Then continue subagent-driven execution from Task 12 → 17

Order, all in the plan with full code: **12 Combat HUD** (`scripts/ui/combat_hud.gd`) → **13 run_controller** (`scripts/gameplay/run_controller.gd`; also `git rm scripts/ui/run_scene_controller.gd` + its `.uid`) → **14 rebuild `scenes/run.tscn`** → **15 update `tests/integration_scene_flow.gd`** → **16 `tests/integration_combat.gd`** (win+lose, the real proof of the arena) → **17 verification + docs**. Then: final whole-branch code review → `superpowers:finishing-a-development-branch` (merge/PR).

Method reminders: one fresh **sonnet** implementer subagent per task, fed the plan's task text verbatim (don't make it re-read the file). Combined review fine for trivial tasks; **separate spec + quality reviewers for HUD (12), controller (13), and the integration tasks (15, 16)**. Commit per task; `git add` the `.gd` **and** its `.gd.uid`.

### NEW gotcha found this session (carry forward)

- **`godot --headless --path . --check-only <file>` HANGS** on this Godot 4.6.2 build (times out → exit 124). The plan's Task 11/12/13/14 "verify it parses" steps say to use `--check-only` — **don't**. Instead: run `godot --headless --path . --import` (exit 0, regenerates the class cache) and then the full suite / boot to confirm a new script parses and resolves. This is how Tasks 7–11 were verified.
- (Still true) New `class_name` scripts won't resolve until `--import` is run once; repo **tracks** `.uid` sidecars — `git add` them; never commit `.godot/`, `builds/`, or `.claude/`; TAB indent, strict static typing, Conventional Commits.

### Backstop on early-task reviews

Tasks 1–6 reviews were not all confirmed in earlier sessions (see the section above). The **final whole-branch code review** (after Task 17, before finishing) is the catch-all for anything in T1–T6 and the unreviewed parts — don't skip it.
