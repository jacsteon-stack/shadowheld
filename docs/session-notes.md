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

---

## 2026-06-09 — M1 combat prototype: COMPLETE (Tasks 11 review + 12–17 + final review)

Branch **`feat/m1-combat-prototype`** (NOT yet merged to `main`; diverged at `48815d7`). **All 17 plan tasks are built, verified, and committed.** This session resumed from "review Task 11, then build 12–17."

### What M1 is

A playable **centered-arena auto-battler**: a stationary ranged hero pinned at the arena center auto-fires at the nearest enemy; 5 waves of swarm enemies spawn on a ring and close in; one manual **Nova** ability (tap → damage-all, then cooldown). Clear all 5 waves → "Floor Cleared" → MainMenu; die → "Defeated" → MainMenu. Gold auto-credits via the existing `CurrencyWallet` on `enemy_killed`.

**Architecture:** idiomatic `Node2D` entities, but the whole fight is a deterministic `tick(delta)` sim with **manual circle-distance collision** (no physics `Area2D`) and **entity pooling**. Numeric rules live in pure, headlessly-tested helpers (`CombatMath`, `Targeting`, `WaveTable`, `WaveSpawner`). The `CombatArena` orchestrates; a `CanvasLayer` `CombatHud` reads EventBus signals; `run_controller` owns the scene + result overlay.

### This session's work

- **Task 11 (CombatArena) review** (was committed-but-unreviewed): 3-lens review (spec / quality / determinism) + adversarial verification → **verbatim-faithful, correct state machine, correct pooling, clean determinism. No changes needed.** The one "blocker" raised (projectile tunneling) was verified NOT a defect in the arena — it's a property of the (then-unwritten) Task 16 win-config, pre-flagged by the plan.
- **Tasks 12–17 built & committed** (subagent-reviewed; full code in the plan):
  | Task | Commit | Notes |
  |---|---|---|
  | 12 Combat HUD | `e79fad9` | `scripts/ui/combat_hud.gd`, layout-dict driven |
  | 13 run_controller | `f3e0e41` | + `git rm` old `run_scene_controller.gd`(+`.uid`) |
  | 14 rebuild run.tscn | `104a01e` | Node2D root, scene uid preserved |
  | 15 scene-flow integration | `1ecd560` | boot→Run→HUD+`run_started` |
  | 16 combat integration | `231435d` | win+lose, the real arena proof |
  | (extra) pool-reuse tests | `6fbeb4e` | from final-review gap |
- **Final whole-branch review** (6 dimensions + adversarial verification): **0 confirmed blocker/major findings.** All findings nit/minor (see below).

### Two deliberate deviations from the plan's verbatim Task 16 (both review-confirmed correct)

1. **Deferred arena load.** The plan's `CombatArena.new()` in `tests/integration_combat.gd` forced compile-time loading of `combat_arena.gd` *before* the `EventBus` autoload global was registered in `--script` mode → hard `Compile Error: Identifier not found: EventBus` (and could even hang). Fixed by `load("res://scripts/gameplay/combat_arena.gd")` at runtime inside `_start_arena()`. The **live** `run_controller` correctly keeps `CombatArena.new()` — normal engine boot registers autoloads before any scene script compiles. (Carry-forward: any future `--script` SceneTree test that instantiates a class which references an autoload global must defer the load the same way.)
2. **Win-config projectile speed = 320, not 100000.** Point-sample circle collision (spec design) means a per-tick step larger than the overlap window tunnels through the enemy. At `TICK=0.1`, the plan's `100000` → 10000px/tick past a ~497px-distant enemy (40px window) → win path never lands a hit → runs to `MAX_TICKS` and fails. `320` → 32px/tick < 40px window → guaranteed first-shot hit (sample lands ≤16.8px from enemy center). Win path then legitimately clears all 25 enemies (3+4+5+6+7) — verified by `gold 0 → 25`.

### Verification (all green, headless)

- Unit suite: **78 tests / 0 failures** (75 from T1–11 + 3 new pool-reuse tests). `godot --headless --path . tests/test_runner.tscn`
- `tests/integration_scene_flow.gd` → exit 0 ("Integration smoke OK.")
- `tests/integration_combat.gd` → exit 0 ("Combat integration OK."; win `run_ended(false)` + gold 0→25, lose `run_ended(true)`)
- `tests/verify_tres.gd` → all 9 `.tres` deserialise cleanly (benign `resources in use at exit` shutdown warning is pre-existing M0, not M1)
- `tests/integration_save_roundtrip.gd -- write` / `-- read` → exit 0

### Final-review findings — recorded, NOT blocking (revisit at M7 / future polish)

- **Pooling-reset was untested** → FIXED this session (`6fbeb4e`): kill→respawn cycle test for Enemy/Projectile/DamageNumber proves no stale state (position/hp/flags + contact/life accumulators) survives reuse.
- **Deferred to M7 (presentation only, spec §8):** 5-pip wave tracker (only text `Wave N/5` ships); Nova **radial** cooldown sweep (text countdown ships; cooldown contract honored). Both are plan-verbatim Task 12 — M1 only builds the forward-compat `LAYOUT` dict structure.
- **Nits (leave / optional later):** `CombatMath.is_lethal` is dead code (defined+tested, unused by production); win-path gold assert is `> start` not `== 25` (backstopped by `run_ended(false)` which only fires on full clear); scene_flow case 3 accepts any first button (only Nova exists); `m1_*` knobs not persisted into `balance_config.tres` (export defaults match spec §10); `wave_cleared` payload + spawn-radius lower-clamp lack a dedicated unit assert (both exercised end-to-end).

### Still pending (unchanged — both need a human / device, not headless)

- **In-editor F5 visual smoke** (Task 17 step 4): hero centered, enemies close in, projectiles/damage-numbers, HP/Wave/Gold/Nova HUD, Nova tap, both end overlays → menu, no console errors. Closest headless proxy (scene-flow integration) passes.
- **On-device APK smoke test** (from M0): still needs a physical Android device attached.

### How to resume

**M1 is DONE and merged to `main`** (2026-06-09, clean fast-forward to `cf02e72`; the `feat/m1-combat-prototype` branch was deleted). Working tree clean. Next: start **M2** (floors / boss / choice-cards) per `shadowheld-framework-and-build-plan.md` — likely a fresh `feat/m2-*` branch using the same subagent-driven TDD + final-whole-branch-review method. Optional manual checks first (both need a human/device, not headless): in-editor F5 visual smoke, on-device APK smoke.

> Note: stray `.claude/worktrees/*` scratch worktrees (harness-owned, left over from agent runs) show up in `git worktree list`; they don't affect `main` — ignore them or `git worktree remove` to tidy up.

---

## 2026-06-11 — M2 design + plan complete; ready to execute

Branch **`feat/m2-roguelite-vertical-slice`** (off `main` @ `79cc6e2`). Baseline reconfirmed green at start: **78 tests, 0 failures**, Godot 4.6.3.

### What this session produced (no production code yet)

1. **Brainstormed + locked the M2 design** (superpowers brainstorming flow). Decisions: choice **cards only** (1 of 3 after waves 5 & 10, lost on death); boss = big single enemy + **one telegraphed Summon mechanic** (spawns adds; makes Nova-timing the core decision); **continue-or-retreat endless floors** with per-floor scaling; **3 enemy archetypes** (swarmer/runner/brute) + **1–2 floor modifiers** per floor; **gold-only run-pool** banking — retreat 100% / death 50% (this drops M1's instant wallet auto-credit; gold now accrues to an at-risk run pool). Essence + the M3 economy stayed out of scope.
2. **Spec** committed `1c4b67f`: `docs/superpowers/specs/2026-06-11-m2-roguelite-vertical-slice-design.md` (21 sections; approved by Jackson).
3. **Implementation plan** committed `e4d20f4`: `docs/superpowers/plans/2026-06-11-m2-roguelite-vertical-slice.md` — **31 TDD tasks across 6 phases**, full GDScript per task. Authored in parallel by 6 phase-agents against a frozen contract sheet, then run through an adversarial consistency/coverage critic; all 5 integration-boundary defects it found were fixed at their owning tasks.

### Architecture (minimal delta on M1)

Keep `CombatArena` as the per-floor fight engine, made **controller-driven** (no internal wave auto-advance / win-lose). A run-level state machine in `RunController` (`FLOOR_INTRO→FIGHTING→CARD_PICK→BOSS→FLOOR_END→ENDED`) drives it via `start_wave` + `current_wave_cleared()` polling. All new numeric rules are **pure, headlessly-tested helpers**: `RunEconomy`, `FloorScaling`, `FloorGenerator`, `FloorModifiers`, `HeroStatBlock`, `CardPool`, `BossSummonTimer`, plus `EnemyRegistry`, `RunState`, `Boss`, and the two overlays.

### How to resume (next session)

1. `cd OUTPUTS/Game-Godot`, confirm branch `feat/m2-roguelite-vertical-slice`, run `godot --headless --path . tests/test_runner.tscn` → expect `Failures: 0` (78).
2. Execute the plan **subagent-driven from Task 1** (fresh implementer subagent per task fed the task text verbatim; combined review for pure helpers, separate spec + quality reviewers for arena/controller/overlay/integration tasks). Phase order: Foundations (1–6) → Floors (7–9) → Entities (10–13) → Arena (14–18) → Controller & UI (19–26) → Integration & docs (27–31).
3. Then final whole-branch review → `superpowers:finishing-a-development-branch` (merge to `main`).

### Carry-forward gotchas (unchanged)

New `class_name` scripts won't resolve until `godot --headless --path . --import` runs once; **never** `--check-only` (hangs on 4.6.x); commit each new `.gd` **with** its `.gd.uid`; never commit `.godot/`, `builds/`, `.claude/`. Frozen contract shapes (don't drift): `HeroStatBlock.effective()` dict keys and the `FloorGenerator` `FloorPlan` shape are documented at the top of the plan.

---

## 2026-06-11 (session 2) — M2 build: Phases A–D + E(19–23) landed; **resume from Task 24**

Branch **`feat/m2-roguelite-vertical-slice`**. **HEAD = `24ce3aa`. Suite GREEN: 196 tests, 0 failures. Working tree clean** (only untracked `.claude/`, never commit it). Built subagent-driven via a per-phase workflow (fresh sonnet implementer per task → spec/quality review + fix-loop, sequential on the shared git tree). Every task so far passed review; **no final whole-branch review yet** (that's the catch-all before merge).

### Done & committed (22 of 31 tasks)

| Phase | Tasks | What landed | Suite after |
|---|---|---|---|
| **A Foundations** | 1–6 | 7 EventBus signals; BalanceConfig `m2_*` + `m2_validate`; `RunEconomy`; `HeroStatBlock`; `CardPool` (8 cards); `FloorModifiers` (5) | 143 |
| **B Floors** | 7–9 | `FloorScaling`; 3 archetype `.tres` (swarmer/runner/brute) + `boss.tres` + `EnemyRegistry` (+verify_tres); `FloorGenerator` (deterministic FloorPlan) | 169 |
| **C Entities** | 10–13 | `Projectile` pierce + already-hit guard; `Hero.apply_stats`/`heal`; `BossSummonTimer`; `Boss` entity | 190 |
| **D Arena** | 14–18 | `CombatArena` rewritten controller-driven (begin_floor/start_wave/tick/current_wave_cleared/nova); multishot fan + pierce resolution; boss wave; summon ring; unified nova+lifesteal. **No unit tests by design** — behaviour proven in Task 29. | 190 |
| **E Controller/UI** | 19–23 | `RunState`; **dropped** wallet `enemy_killed` gold auto-credit (run-pool model now); `ChoiceCardOverlay`; `FloorEndOverlay`; `CombatHud` extensions (floor / Wave N/10 / boss HP bar / run-gold ticker) | 196 |

### Remaining (9 tasks) — resume here

Re-run the per-phase executor (pattern saved this session; or drive manually). Each task: feed the implementer the plan's **conventions (lines 1–38)** + its own line range verbatim — do NOT make it read the whole plan. Plan: `docs/superpowers/plans/2026-06-11-m2-roguelite-vertical-slice.md`. Current line ranges + review mode:

| Task | Plan lines | Review | What |
|---|---|---|---|
| **24** RunController rewrite | 4454–4658 | separate | RunPhase machine, `_ready` wiring, `_begin_floor`, tick/hero-death/wave-clear poll, `_on_wave_cleared`, `_advance_wave`, gold tally → `run_gold_changed` (card/floor-end hooks stubbed) |
| **25** card-pick integration | 4659–4724 | separate | draw/apply card, `arena.apply_stat_block`, vitality heal via `arena.hero_heal`, `card_chosen`, resume |
| **26** floor-end + banking | 4725–4804 | separate | continue/retreat overlay, `_end_run` banking via `RunEconomy` + `CurrencyWallet.add` + `run_banked` + summary |
| **27** rewrite integration_combat.gd | 4805–5028 | separate | run-pool model (gold to pool, wallet only on bank) |
| **28** update integration_scene_flow.gd | 5029–5100 | combined | boot→Run→HUD floor/wave/run-gold |
| **29** integration_run_loop.gd | 5101–5565 | separate | **THE PROOF** — full headless run: 10 waves → cards@5&10 → boss+summons → continue→floor 2 harder → retreat 100% / death 50% |
| **30** register suites + full suite | 5566–5614 | combined | confirm discovery; record final count |
| **31** final verify + session notes + docs | 5615–5717 | combined | verify_tres, integration scripts exit 0; append M2-COMPLETE notes |

Then: **final whole-branch code review** (catch-all for the no-unit-test arena/controller/UI tasks + the unconfirmed last review) → `superpowers:finishing-a-development-branch` (merge to `main`). In-editor F5 visual smoke + on-device APK remain the standing manual/device checks (not headless).

**Phase F (27–31) is where any latent arena/controller wiring bug surfaces** — Task 29 drives the real loop. If it fails, debug back into the arena/controller (the unit suite can't catch behavioural bugs there). Executor invokes godot with `--path "<repo>"`; never `--check-only`.

---

## 2026-06-20 — M2 roguelite vertical slice: build + headless verification COMPLETE (Tasks 24–31)

Branch **`feat/m2-roguelite-vertical-slice`** (NOT yet merged). **HEAD `9b2b4cc`.** All 31 plan tasks are built, verified headless, and committed. This session resumed from "Task 24" but found Tasks 24–28 already landed (git was ahead of the stale notes); the real remaining work was **Task 29 (the run-loop proof), 30 (suite run), 31 (these notes)**. The single-fight M1 arena is now a **roguelite run loop**.

### What M2 is

Enter the Run scene → **floor 1**: 10 waves of **mixed archetypes** (`swarmer`/`runner`/`brute`), scaled by floor + 1–2 rolled **floor modifiers** (`frenzy`/`toughened`/`horde`/`savage`/`bounty`). After **wave 5** and **wave 10** the player **picks 1 of 3 upgrade cards** (8-card pool, stacks into a `HeroStatBlock`; pick measurably changes the hero). **Wave 10 is a boss** with a telegraphed **Summon** mechanic. Boss dies → **Continue** (next floor, harder) or **Retreat** (end run). Gold earned during a run accrues to an at-risk **run pool** (not the wallet); **Retreat banks 100%**, **Death banks 50%** into the persistent `CurrencyWallet`. Run end → reward summary → MainMenu.

### Architecture (delta on M1)

- **`CombatArena` is controller-driven**: no internal wave auto-advance, no win/lose detection. `configure(cfg, play_rect)`; `begin_floor(plan, modifiers, stat_block)` / `start_wave(i)` / `tick(delta)` / `current_wave_cleared()` / `hero_alive()`; multishot+pierce fire; boss wave + add-spawning. No unit tests by design — behaviour proven by `integration_run_loop.gd`.
- **`RunController`** owns the run state machine (`FLOOR_INTRO → FIGHTING → CARD_PICK → BOSS → FLOOR_END → ENDED`), tallies kill gold into `RunState.run_gold`, emits `run_gold_changed`, banks on end. Test seam `injected_seed` for determinism.
- **Pure helpers** (headlessly unit-tested): `RunEconomy`, `FloorScaling`, `FloorModifiers`, `HeroStatBlock`, `CardPool`, `FloorGenerator`, `EnemyRegistry`, `BossSummonTimer`.
- **New nodes**: `Boss`, `RunState`, `ChoiceCardOverlay`, `FloorEndOverlay`. **Extended**: `Hero.apply_stats()`/`heal()`, `Projectile` pierce + already-hit guard, `CombatHud` (floor / `Wave N/10` / boss HP bar / run-gold ticker).
- **Economy change**: `CurrencyWallet` no longer auto-credits on `enemy_killed`; it is a pure view over `SaveSystem.current` and moves only on bank.
- **+7 EventBus signals**: `floor_started`, `floor_cleared`, `boss_spawned`, `boss_health_changed`, `card_chosen`, `run_gold_changed`, `run_banked`.

### Verification (all headless, green)

- **Unit suite: `Total tests: 196`, `Failures: 0`** — `godot --headless --path . tests/test_runner.tscn`.
- `tests/integration_run_loop.gd` → exit 0 ("Run-loop integration OK.") — full-run asserts: 10 waves floor 1 (3 distinct archetypes killed); card picks after waves 5 & 10 (sub-run A forces `quick_nova` first, proving the LIVE nova cooldown drops 6.0→5.1 through card→controller→HUD, plus `effective()` changed); boss spawns + summons; `floor_cleared(1)`; Continue → floor 2 HP 10→12; Retreat banks 100% of 68; **Death banks 50% of a non-zero pool (9 of 18)** — die-at-unkillable-boss config, so the halving is genuinely exercised.
- `tests/integration_combat.gd` → exit 0 ("Combat (run-pool) integration OK.").
- `tests/integration_scene_flow.gd` → exit 0 ("Integration smoke OK.").
- `tests/verify_tres.gd` → exit 0 (the "1 resource still in use at exit" line is the pre-existing benign M0 shutdown warning, not a failure). Save round-trip write/read → exit 0.

### Task 29 — two test-harness fixes vs the plan's never-run draft (production code untouched)

The plan authored `integration_run_loop.gd` but it had never executed. Two bugs were in the **test harness only** — every production behaviour was already correct (proven by the other 24 asserts):
1. **Card-effect assert was over-narrow.** It compared only `effective()["damage"]`, but just 1 of 8 cards (`honed_edge`) moves damage; seed 1337 draws `overcharge` first. Fixed to compare the **full `effective()` dict** (seed-independent — every card moves some field), via an explicit value-compare helper (not reliant on `Dictionary ==` semantics).
2. **Stale wallet baseline.** `_wallet_before` was captured *before* `_start_controller` called `load_game()` on a fresh save root, which resets the wallet view (a pure view over `SaveSystem.current`) to 0 — so sub-run C carried sub-run B's banked 68 as a stale baseline (`delta=-68`). Fixed to capture the baseline *post-load*.

### Whole-branch review (2026-06-20) — 10-agent fan-out, then fixes

A final whole-branch review ran 10 dimension reviewers over the full branch diff, adversarially verified each finding, and synthesized a verdict: **`merge_after_fixes`, 0 blockers**. The confirmed findings were fixed (re-reviewed by 3 independent adversarial agents → CORRECT-AND-COMPLETE / ROBUST-AND-NONVACUOUS / regression-PASS):

- **Major (production bug) — `quick_nova` was a no-op end to end.** `HeroStatBlock.effective()` produced a `nova_cooldown` key no runtime consumer read; the live cooldown gate is owned by `CombatHud` (set once in `setup()`) and was never refreshed after a card pick. `overcharge` worked because `nova_damage` IS read by `CombatArena.apply_stat_block` — the asymmetry was the tell. **Fixed** (`53251ad`): `CombatHud.set_nova_cooldown()`/`nova_cooldown_seconds()`; `RunController._sync_hud_nova_cooldown()` pushes `effective()["nova_cooldown"]` to the HUD after every card pick and at floor start.
- **Major (vacuous test) — death-path 50% banking asserted only against a 0 pool.** The old `_death_config` killed the hero before any kill, so `floor(0×0.5)==0` held for ANY fraction (mutation-proof-negative). **Fixed** (`629484d`): the hero now banks waves 1–9 then dies at an unkillable, one-shot-contact boss (pool=18, banked=9); `_verify_c` guards `pool_peak>=2` and asserts the halving is distinct from 0% and 100%. Mutation-tested: death-fraction 1.0/0.0/0.6 are all now caught.
- **Major (missing coverage) — no test proved `quick_nova` affects live cadence.** Closed by the forced-`quick_nova` assertion above.

**Deferred minors (all reviewer-confirmed defer-ok; none merge-blocking):** boss-summon adds aren't isolated in an integration assert (summon archetype `runner` overlaps floor archetypes); `CombatArena._rng` is unseeded for cosmetic spawn-ring angles (FloorPlan determinism is satisfied; pre-existing M1 pattern); projectile tunneling margin is thin only at the test `TICK` (60Hz game is safe); HUD label *text* isn't asserted. **M3 ticket worth filing:** the projectile already-hit guard keys on `get_instance_id()`, which the enemy pool reuses — a still-flying pierced projectile could skip a recycled enemy (needs pierce + same-tick recycle + path overlap; narrow, non-blocking). Cheap fix: bump a per-spawn generation token on `Enemy.spawn()` and gate `has_hit`/`record_hit` on it.

### Gotchas carried / found

- **`--script` deferred load** (M1 lesson, load-bearing): integration scripts `load()` `RunController`/`FloorGenerator`/`FloorScaling`/`EnemyRegistry` at RUNTIME inside the running tree, never as compile-time globals.
- **`--check-only` still HANGS** (exit 124) on 4.6.x — never use it. Use `godot --headless --path . --import` to regenerate the class cache, then run the suite.
- New `class_name` scripts won't resolve until `--import` runs once; repo **tracks** `.gd.uid` sidecars — `git add` them; never commit `.godot/`, `builds/`, `.claude/`.
- **`floor` is a GDScript builtin** — `FloorScaling`/`FloorGenerator` use `floor_n`.

### How to resume

**M2 is COMPLETE and MERGED to `main`** (2026-06-20, clean fast-forward to `1aa7c62`; the `feat/m2-roguelite-vertical-slice` branch was deleted afterward). Build + headless verification + final whole-branch review (majors fixed, re-reviewed clean — see above) all done; suite 196/0 and all integration scripts green on `main`. Standing manual/device checks (not headless): in-editor F5 visual smoke (floor banner, card overlay, boss HP bar, continue/retreat, reward summary); on-device APK smoke. M3 (gear/affixes/talents/relics + Essence/Scrap + gold shop + headless balance sim) is the next milestone; carry the projectile instance-id-reuse guard ticket into it.

---

## 2026-06-20 — M3 started; M3a (core meta loop) IN PROGRESS — paused after Phase B

M3 was **decomposed** into sub-milestones (each its own spec→plan→build): **M3a core meta loop** → M3b gear → M3c talents tree → M3d relics. Building **M3a first** on branch **`feat/m3a-meta-loop`** (off `main` @ `2b67e55`; NOT merged).

### What M3a is

Essence earned per run by depth (`base + per_floor·floors + per_wave·waves + per_boss·bosses`, ×Essence-Find), paid on **retreat AND death** (so dying still advances you). Spent on **5 linear permanent stat tracks** (vitality/power/haste/overcharge = the M2 card stats as a permanent baseline; attunement = Essence-Find), geometric cost, max level 10. **Approach 1**: a saved `meta_upgrade_levels` layer seeds the run's `HeroStatBlock` at run start, so M2's `effective()` fold carries it everywhere — Hero/arena/HUD unchanged. Plus a main-menu **Meta Upgrade screen** and a headless **`scripts/tools/balance_sim.gd`**. Gear/talents/relics/gold-shop are OUT (later slices).

### Artifacts (committed)

- Spec: `docs/superpowers/specs/2026-06-20-m3a-meta-loop-design.md` (`86e31d2`).
- **15-task TDD plan**: `docs/superpowers/plans/2026-06-20-m3a-meta-loop.md` (`23e26f6`). Authored by 6 parallel phase-authors against frozen contracts + an adversarial critic. **Has an "## Execution corrections (post-critic)" block at the top that OVERRIDES the task text — always apply it.** 6 phases: A Foundations (1-4), B Persistence (5-6), C Run-integ (7-9), D UI (10-11), E Sim (12), F Integ+docs (13-15).

### Progress — Phases A & B DONE (Tasks 1–6)

Built via a reusable per-phase workflow (sonnet implementer→reviewer→fixer per task, sequential on the shared tree), gated at phase boundaries. **HEAD `19dcb6a`, suite 246/0, tree clean.**
- **A Foundations:** T1 `BalanceConfig m3_*`+`m3_validate` (`2c44429`, .uid fix `cd3f241`); T2 EventBus `essence_earned`/`meta_upgrade_purchased` (`05c9e7c`); T3 `EssenceReward` (`3192999`); T4 `MetaUpgrades` (`13916f3`, .uid follow-up `765b609`). Suite 236/0.
- **B Persistence:** T5 `SaveData.meta_upgrade_levels` + schema v1→v2 (`6a6bc2b`); T6 `SaveMigrator._migrate_v1_to_v2` + restored v0→v1 single-hop test per correction #3 (`bd21ff1`, fix `19dcb6a`). Suite 246/0.

### RESUME from Phase C (Task 7)

`cd OUTPUTS/Game-Godot`, confirm branch `feat/m3a-meta-loop`, run `godot --headless --path . tests/test_runner.tscn` (expect `Failures: 0`, 246). Then continue **Phase C (T7-9 run integration)** → D (T10-11 UI) → E (T12 sim) → F (T13-15 integration+docs) → final whole-branch review → `finishing-a-development-branch` (merge to `main`). The per-phase executor script is saved under `~/.claude/.../workflows/scripts/m3a-phase-exec-*.js` — invoke with args `{phaseLabel, taskNums}` (it `JSON.parse`s args if they arrive as a string); or drive manually via subagent-driven-development. SDD ledger: `.superpowers/sdd/progress.md` (gitignored). Recurring gotcha: implementers follow the plan's `git add` line literally and sometimes omit a test's `.gd.uid` — `git status` after each task and commit any stray `.gd.uid`.

---

## 2026-06-20 — M3a meta loop: COMPLETE

Branch **`feat/m3a-meta-loop`**. Builds on merged M2 (`1aa7c62`). The self-contained M2 run loop is now a **meta-progression loop**: every run (win or lose) earns **Essence** scaled to depth; Essence buys **permanent stat upgrades** that make every future run start stronger.

### What M3a is

Each run grants **Essence** at run end (retreat AND death) via the pure `EssenceReward.essence_for_run` formula over the run's `floors_cleared`/`waves_cleared`/`bosses_killed` tallies × an Attunement **find-mult** — so *dying still upgrades you*. Essence banks into the persistent `CurrencyWallet` (`Enums.CurrencyType.ESSENCE`) and accumulates in `SaveData.essence_lifetime`. A new **Meta Upgrade screen** (off the main menu) spends Essence on **5 linear permanent tracks** — `vitality`/`power`/`haste`/`overcharge` (the four M2 combat fields) + `attunement` (Essence-find, meta-only) — each up to level 10 on a geometric cost curve. The permanent layer **seeds the run's `HeroStatBlock`** at run start (Approach 1), so M2's existing `effective(cfg)` folds it with no change to `Hero`/`CombatArena`/`CombatHud`. The run-end summary shows `Essence +N`. A headless **balance sim** sweeps uniform meta-builds and emits CSV to tune the curves.

### Architecture (delta on M2)

- **Pure helpers** (headlessly unit-tested): `EssenceReward` (run→essence) and `MetaUpgrades` (track catalog, geometric cost curve, the two folds: combat stats onto `HeroStatBlock` + the Essence-find mult; `buy()` returns a NEW levels dict, never touches the save).
- **`RunController` hooks**: `_ready` reads `SaveSystem.current.meta_upgrade_levels`, applies them to `run_state.stat_block` via `MetaUpgrades.apply_to_stat_block`, and caches `_essence_find_mult`; `_on_wave_cleared` tallies waves/floors/bosses on `RunState`; `_end_run` grants Essence (`EssenceReward` → `CurrencyWallet.add(ESSENCE, …)` → `essence_lifetime += …` → `EventBus.essence_earned.emit`) after the gold bank.
- **`RunState`** gains `floors_cleared`/`waves_cleared`/`bosses_killed` (default 0).
- **Persistence**: `SaveData` schema **v1 → v2** adds `meta_upgrade_levels: Dictionary`; `to_dict`/`from_dict` carry it; `hydrate()` backfills every `MetaUpgrades.TRACK_IDS` key to 0; `SaveMigrator._migrate_v1_to_v2` is additive (the migrate loop chains v0→v1→v2).
- **UI**: `MetaUpgradeScreen` (`scenes/meta_upgrade.tscn` + `scripts/ui/meta_upgrade_screen.gd`, programmatic M1 LAYOUT style) — Essence balance, one row/track (name, `Lv X/10`, effect, buy = next cost or `MAX`), Back. Buy: `can_buy` → `CurrencyWallet.try_spend(ESSENCE, cost)` → `SaveSystem.current.meta_upgrade_levels = MetaUpgrades.buy(…)` → persist → `EventBus.meta_upgrade_purchased.emit` → refresh. `main_menu_controller` gains an **"Upgrades"** button.
- **`FloorEndOverlay.show_summary`** extends to `(banked_gold:int, essence_earned:int, floor_reached:int)` with an `Essence +N` line (the only changed M2 surface).
- **+2 EventBus signals**: `essence_earned(amount:int)`, `meta_upgrade_purchased(track_id:String, new_level:int)`.
- **`BalanceConfig` `m3_*` knobs** + `m3_validate()` (mirrors `m1_validate`/`m2_validate`).
- **Headless sim**: `scripts/tools/balance_sim.gd` — drives the real `RunController` per uniform build, never retreats, auto-picks the first card, records the frozen CSV `build_level,seed,floors_cleared,waves_cleared,bosses_killed,essence_earned,gold_banked,ticks,died` + per-build means.

### Verification (all headless, green)

- Unit suite: **`Failures: 0`**, **Total tests: `250`** — `godot --headless --path . tests/test_runner.tscn` (new M3a suites: `test_balance_config_m3`, `test_essence_reward`, `test_meta_upgrades`, `test_save_data_meta`, `test_save_migrator` (extended with v1→v2 + chain), `test_run_state` (extended with tally fields), `test_m3_signals`).
- `tests/integration_meta_loop.gd` → exit 0 ("Meta-loop integration OK.") — the exit-criteria proxy: meta build reflected in run `effective()` (max_hp above the zero baseline); a death run grants Essence > 0 == the `EssenceReward` formula and credits the wallet + lifetime; `MetaUpgrades.buy` + `try_spend` lowers Essence, raises the level, persists across a `save()`/`load_game()` reload; the next run's `effective()` max_hp is strictly higher.
- `tests/integration_balance_sim.gd` → exit 0 ("Balance-sim smoke OK.") — runs the real sim binary (`runs=2 levels=0,10`); frozen CSV header present, every row 9 well-typed fields, asserts `mean waves_cleared(level 10) > level 0` (monotonic on `waves_cleared`, not `floors_cleared` — all builds die on floor 1 under current tuning; see Balance finding below).
- `tests/integration_balance_sim_core.gd` → exit 0 ("Balance-sim core smoke OK.") — white-box: drives `parse_args`/`uniform_build`/`run_build` helpers + in-process sweep; also asserts `mean floors_cleared(level 10) > level 0` (using the higher `floors_cap` in the core test that reaches floor 2+).
- `tests/integration_run_loop.gd` / `integration_combat.gd` / `integration_scene_flow.gd` → exit 0 — M2 unregressed.
- `tests/verify_tres.gd` → all 13 `.tres` OK. Save round-trip (`write`/`read`) exit 0 across the v2 schema bump.
- `scripts/tools/balance_sim.gd -- runs=3 levels=0,5,10 floors_cap=40` → exit 0, CSV + per-build means printed.

**Balance finding:** under the shipped default `m3_*` config even a maxed (level-10) meta build dies on floor 1 (`floors_cleared==0` for all builds), yet the meta layer still measurably helps — level 10 clears ~5 waves and earns 15 Essence per run vs level 0's ~3.5 waves and ~8 Essence. The progression curve is meaningful for the meta economy even if floors take longer to crack. Tuning the `m3_*` reward curves and/or the M2 floor-scaling (`m2_enemy_hp_growth`, enemy damage) is deferred to the balance-sim pass before the next M3 slice.

### Gotchas carried / found

- **`--script` deferred load** (M1/M2 lesson, still load-bearing): `integration_meta_loop.gd` loads `RunController` / `MetaUpgrades` / `EssenceReward` at RUNTIME (`load(path)`), never as compile-time globals — autoloads aren't registered when a `--script` SceneTree file first compiles. `balance_sim.gd` carries the same lesson.
- **`--check-only` still HANGS** (exit 124) on this 4.6.x build — never use it. Use `godot --headless --path . --import` once for each new `class_name` (`EssenceReward`, `MetaUpgrades`) before running the suite.
- **New `class_name` scripts won't resolve until `--import` runs once**; the repo **tracks** `.gd.uid` sidecars — `git add` them; never commit `.godot/`, `builds/`, `.claude/`. The two `--script` integration files have NO `.uid`.
- **Approach 1 keeps the blast radius tiny**: seeding `run_state.stat_block` and letting M2's `effective(cfg)` fold the permanent layer meant `Hero`/`CombatArena`/`CombatHud`/`effective()` were untouched — the meta build is reflected everywhere automatically (incl. the HUD nova-cooldown sync at floor start).
- **Schema v2 is additive only**: `_migrate_v1_to_v2` just ensures `meta_upgrade_levels = {}` and bumps the version; `hydrate()` backfills the track keys so reads never KeyError on a legacy save.
- **The sim and the meta-loop integration share the production path**: both inject the build via `SaveSystem.current.meta_upgrade_levels` BEFORE `add_child` (never by poking `run_state.stat_block`), so they exercise exactly the §6 run-start fold.
- **Task 12 vs 14 file-name collision (Execution correction #2)**: the white-box sim test lives at `tests/integration_balance_sim_core.gd`; the black-box CLI smoke is `tests/integration_balance_sim.gd`. Both must pass (Task 15 runs both).
- **`waves_cleared` counts NON-boss waves only (Execution correction #6)**: in `_on_wave_cleared`, the boss branch increments `floors_cleared`/`bosses_killed`; the non-boss branch increments `waves_cleared`. Integration and sim are self-consistent because they recompute grants from observed tallies.

### How to resume

M3a is built + verified headless. Next: final whole-branch code review, then `superpowers:finishing-a-development-branch` (merge/PR for `feat/m3a-meta-loop`). Standing manual/device checks (not headless): in-editor F5 visual smoke (Upgrades button → meta screen, buy a track, the `Essence +N` line on the run-end summary); on-device APK smoke. Use the balance sim (`scripts/tools/balance_sim.gd -- runs=20 levels=0,2,5,8,10 floors_cap=40`) to tune the `m3_*` curves before the next M3 slice (gear/affixes/talents/relics + Scrap + the gold shop, which builds on this currency + persistence + sim foundation).

> **Update:** M3a was subsequently merged to `main` (HEAD `c9e3780`, suite 250/0, 0-blocker whole-branch review). The balance-sim tuning pass below was done next, on `feat/m3-balance-tuning` off `c9e3780`.

---

## 2026-06-23 — M3 balance-sim tuning pass (pre-M3b)

Branch **`feat/m3-balance-tuning`** off `main` @ `c9e3780`. The resume note flagged the blocker: under the shipped config **even a maxed meta build died on floor 1**. This pass diagnosed and fixed it, and upgraded the balance sim into a real tuning oracle. Suite **250/0** throughout; all integration scripts green.

### Diagnosis (why nobody cleared floor 1)

- **`m1_enemy_hp_growth` was 1.35 PER WAVE.** It was tuned for M1's 5-wave floors (1.35⁴ ≈ 3.3×). M2 stretched floors to **10 waves** but the curve was never re-fit: 1.35⁹ ≈ **15×** by wave 10 — an impossible wall. Enemy counts (+3/wave → ~30 at wave 9) and the **800-HP boss** (15 contact dmg/s + 4 summons/6s) compounded it.
- **The sim never fired Nova.** Nova is a *manual* active ability (`CombatHud.nova_pressed` → `arena.nova()`); the sim only drove `_physics_process`, so it measured a Nova-less hero. Re-reading spec §3.8, **idle/offline is a separate abstraction** (`active_waves/min × efficiency × minutes`, an M4 system), NOT a no-Nova combat sim. So the canonical tuning target is **active play = Nova used on cooldown**. With Nova modeled, the shipped config STILL couldn't clear floor 1 (maxed reached ~wave 7.75) — confirming it was the HP/boss curve, not a Nova artifact.

### Sim oracle upgrade (`scripts/tools/balance_sim.gd`)

Made the sim a reproducible tuning oracle (TDD; tests in `integration_balance_sim_core.gd`):
- **`cfg.<knob>=<value>` overrides** → `apply_overrides()` sets any BalanceConfig knob (int/float/string coerced) on the *live* `Balance.config` before a sweep, so candidate configs are tried WITHOUT editing `balance_config.tres`. (This is the "Remote Config applies overrides in-place at boot" path the `Balance` autoload already anticipates.)
- **`nova=off|auto`** (default `off` = idle/never-taps lower bound; `auto` fires Nova whenever off-cooldown & enemies alive, cooldown re-read from `effective()` each tick → models active play).
- **Paired seeds** (`SEED_BASE+i` at every meta level) → levels face identical floor plans / modifier rolls / card draws, so the depth-vs-level curve is monotonic in expectation instead of noisy.
- A **provenance header line** (`# nova=… overrides=…`) so a CSV reproduces from its own first line. (Black-box parser unaffected — it skips non-9-field/non-int-first lines.)

Helper: `scratchpad/simrun.sh` runs the sim and prints a per-meta-level curve (floors/waves/bosses/essence/death% — built this session, lives in the session scratchpad, not the repo).

### The retune (committed `baab3f0`)

Only the values that drive the wall changed — **`m2_floor_hp_growth` (1.15) was left alone; the per-FLOOR wall was already fine.**

| knob | old | new | why |
|---|---|---|---|
| `m1_enemy_hp_growth` | 1.35 | **1.20** | per-wave; 15× → ~5.2× by wave 10 |
| `m2_boss_base_hp` | 800 | **400** | beatable floor gate (still floor-scaled) |
| `m2_boss_contact_damage` | 15 | **14** | minor |
| `m2_boss_summon_count` | 4 | **3** | minor |
| `m2_floor_damage_growth` | 1.10 | **1.12** | slightly steeper per-floor threat |

Baked into BOTH `assets/config/balance_config.tres` (runtime-authoritative) and the `@export` defaults in `scripts/core/balance_config.gd`. `test_balance_config_m2` default-pins updated; `integration_balance_sim_core._sweep_config` now sets `m1_enemy_hp_growth=1.35` *explicitly* so its controlled wall is independent of the shipped default.

### Verified curves (uniform meta build, paired-seed sim, mean floors cleared)

**`nova=auto` (active play — the tuning target), reading the baked `.tres`:**

| meta level | 0 | 2 | 5 | 8 | 10 |
|---|---|---|---|---|---|
| floors cleared | ~1.7–2.1 | ~6.6 | ~9.8 | ~10.9 | ~11.6 |
| died % | ~95 | ~92 | ~67 | ~58 | ~58 |

Monotonic; **fresh build clears floor 1 (often 2)**; **maxed clears ~12** with deaths frequent (push-to-wall) — and the ~11-floor M3a-only ceiling leaves headroom for the M3b–d power sources (gear/talents/relics). `nova=off` (never-taps lower bound) walls at floor 1 (waves 4→6.5 across L0→L10, monotonic) — Nova is *required* to progress, exactly as the auto-battler design (§3.1) intends.

### Known limitation / future ticket

- **`CombatArena._rng` is unseeded** (cosmetic spawn-ring angles; pre-existing M2 minor). It is the residual variance source in the sim — individual 12–20-run means wobble by ~±0.7 floors even with paired seeds. The curve SHAPE is unambiguous regardless. Seeding it from the run seed would make the sim fully reproducible (worth a small ticket; it's a production-combat behavior change so it deserves its own review).
- **No auto-Nova in the actual game** — a real player must tap Nova to progress past floor 1. That matches the documented design, but if an "auto-cast actives / true idle clear" mode is ever wanted it's a gameplay feature (M7-ish), not a tuning knob.

### Verification

- Unit suite **250 / 0** (`godot --headless --path . tests/test_runner.tscn`).
- `integration_meta_loop` / `integration_run_loop` / `integration_combat` / `integration_scene_flow` / `integration_balance_sim` / `integration_balance_sim_core` → all OK. `verify_tres` OK; save round-trip write/read OK.
- Whole-branch adversarial review (4 dimension reviewers → adversarial verify) — see commit trail.

### How to resume → M3b (gear)

Tuning pass complete. **M3b (gear/affixes: drop → equip → upgrade → salvage + Scrap)** is next — its own spec→plan→build slice (per the M3 decomposition M3a✓ → M3b gear → M3c talents → M3d relics). Build on the tuned config and the now-richer balance sim (use `cfg.* overrides` + `nova=auto` to re-check the curve once gear adds power; expect to nudge `m2_floor_hp_growth` up as new power sources land). Standing manual/device checks unchanged (in-editor F5 visual smoke; on-device APK). Carry the projectile instance-id-reuse guard ticket + the unseeded-arena-RNG ticket into M3b.
