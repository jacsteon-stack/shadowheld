# Shadowheld — Framework & Build Plan

> **Working title.** Dark-fantasy idle roguelite for Android (iOS port to follow). Built in Godot 4.x (2D), GDScript.
> This document is the canonical build reference — systems, architecture, milestones, and open questions live here.
> **Engine pivot note (2026-04-23):** Original plan targeted Unity 6 LTS / C#. Engine changed to Godot 4.x / GDScript. §4 has been updated; the Unity-era version lives in `../Game-Unity-archive/` as reference. Sections 1–3, 5–11 are engine-agnostic and unchanged. Section 12 is rewritten for the Godot workflow.

---

## 1. Vision & Pillars

**Vision.** A tactile, always-progressing dark-fantasy survivor. You pick a class, descend into the waves, die, upgrade, and return sharper. While you're away, your shade keeps fighting — but slower. Every session should feel like *you came back to something*.

**Design pillars (in priority order).**

| # | Pillar | What it means in practice |
|---|---|---|
| P1 | **Always progressing** | Offline idle yields ~50–70% of active-play gains. Opening the app rewards you. |
| P2 | **Meaningful runs** | Procedural wave sets, in-run choices, and build divergence so no two runs feel the same. |
| P3 | **The gear chase** | Loot drops matter. Rarity tiers are visually and mechanically distinct. |
| P4 | **Build-craft depth** | Talents × gear × relics create real archetype differences (burst vs. sustain vs. DoT vs. summoner). |
| P5 | **No ceiling** | Endless scaling with ascension/prestige so late-game players still have a hill to climb. |

**Anti-pillars** (things we deliberately don't do):
- No forced PvP.
- No timers that block play (energy systems, build timers).
- No pay-to-progress — monetization is cosmetics, convenience, and rewarded ads.

---

## 2. Core Loop

### 2.1 Active loop (seconds → minutes)
```
Enter run → auto-combat wave → wave clear reward → every 5 waves: pick 1 of 3 upgrades
  → every 10 waves: boss → loot drop → continue or retreat → die/retreat → meta upgrade screen
```

### 2.2 Meta loop (minutes → sessions)
```
End of run → spend Essence on Talents → equip/upgrade Gear → reroll Relics → start next run
```

### 2.3 Idle loop (offline)
```
App closed → shade simulates waves at reduced rate → on reopen: show "while you were away" report
  → collect Gold, Scrap, Essence → optionally watch ad for 2x
```

---

## 3. Game Systems

### 3.1 Combat model
Auto-battler. Player character fights automatically; player controls:
- **Build** (class, gear, talents, relics) chosen before the run
- **Active abilities** (2–3 slots, manually triggered during combat)
- **Targeting priority** (toggle: lowest HP / highest threat / nearest)
- **Retreat** (bank progress, end run early)

### 3.2 Run structure
- **Floors**: 10 waves per floor, boss on wave 10.
- **Modifiers**: Each floor rolls 1–2 modifiers (e.g., *Enemies reflect 5% damage*, *Fire damage +20%*).
- **Choice nodes**: Every 5 waves, pick one of 3 upgrade cards (in-run only, lost on death).
- **Death vs. retreat**: Death keeps 50% of Gold/Scrap. Retreat keeps 100%. Essence banks fully either way.

### 3.3 Classes (launch target: 3 → 5 post-launch)
| Class | Archetype | Signature |
|---|---|---|
| **Iron Knight** | Tank / sustain | Self-heal on block |
| **Ashen Witch** | Burst / DoT | Burn stacking |
| **Grave Warden** | Summoner | Raises fallen enemies as temporary allies |

### 3.4 Gear
- **Slots**: Weapon, Armor, Helm, Ring, Amulet, Relic (6).
- **Rarity**: Common → Uncommon → Rare → Epic → Legendary → Mythic. Color-coded, distinct VFX on drop.
- **Affixes**: 1–4 random affixes per item scaling with rarity (flat stats, % stats, procs, set bonuses).
- **Upgrading**: Spend Scrap to level an item (+5% stats per level, cap scales with rarity).
- **Salvaging**: Destroy unwanted gear → Scrap + Essence Shards.

### 3.5 Talents
Permanent skill tree, spent with Essence. Three branches per class:
- **Offense** (damage, crit, attack speed)
- **Defense** (HP, armor, resistances)
- **Utility** (drop rate, XP gain, cooldown reduction)

Each branch has **minor nodes** (small incremental buffs) and **keystone nodes** (build-defining — e.g., *Convert 50% of crit damage into a DoT*). Respec with in-game currency, not premium.

### 3.6 Relics
Rare permanent buffs from milestone achievements (e.g., *Clear Floor 25 with Iron Knight*). Equip up to 3 at a time. Main source of build-altering lategame variance.

### 3.7 Ascension / Prestige
When the player hits a wall (can't clear their current floor after N attempts), they can **Ascend** — reset run progress and talents in exchange for permanent multiplicative bonuses (Ascension Shards). Unlocks harder difficulty tier with better loot.

### 3.8 Idle / offline simulation
- Track `last_played_timestamp` on quit.
- On resume, compute `elapsed_time` (cap at e.g., 12 hours default, 24 hours with upgrade).
- Simulate: `offline_waves = (active_waves_per_min × offline_efficiency) × elapsed_minutes`.
  - `offline_efficiency` starts at 0.5, scalable via talents/relics to 0.7.
- Apply accumulated Gold, Scrap, Essence. Show a summary panel on login.
- **Rewarded ad**: 2× offline rewards (capped to 1 per cooldown).

### 3.9 Currencies

| Currency | Source | Spent on |
|---|---|---|
| **Gold** | Wave clears | In-run upgrades, gear upgrade |
| **Scrap** | Salvaging, wave drops | Gear upgrading |
| **Essence** | Boss kills, milestones | Talents |
| **Essence Shards** | Salvaging rares+ | Gear rerolling affixes |
| **Ascension Shards** | Ascending | Permanent meta multipliers |
| **Gems** (premium) | IAP, ad rewards, rare drops | Convenience, cosmetics |

---

## 4. Technical Architecture  *(rewritten for Godot 4.x)*

### 4.1 Stack
- **Engine**: Godot 4.x (targeting latest stable at build start; currently 4.3)
- **Renderer**: Compatibility (OpenGL ES 3.0) — broadest Android device support. Mobile (Vulkan) is an option later if min-spec rises.
- **Language**: GDScript (strict static typing where it helps)
- **UI**: Godot Control nodes — native, mature for runtime game UI in 4.x, theme-editable
- **Input**: Godot InputMap
- **Content pipeline**: Godot Resources (`.tres`) in `res://`; packed scenes; PackedByteArray archives for later remote-loaded content

### 4.2 Third-party SDKs (unchanged intents, new plugins)

| Purpose | Recommended | Notes |
|---|---|---|
| Ads | Godot AdMob plugin (poing-studios maintained fork) | Rewarded + interstitial. Avoid banner for this genre. |
| IAP | godot-google-play-billing | Gems bundles, "remove ads" one-time, starter packs |
| Analytics | Godot Firebase plugin (Firebase Analytics) + GameAnalytics | Firebase for raw events, GA for genre benchmarks |
| Crash reporting | Firebase Crashlytics (via Godot Firebase plugin) | Free, reliable |
| Cloud save | Firebase Firestore (via Godot Firebase plugin) | Cross-platform player DB. Unity Cloud Save no longer applicable. |
| Remote config | Firebase Remote Config | Tuning knobs without pushing a build |

### 4.3 Code architecture

**Pattern**: Data-driven with Godot `Resource` classes + Autoload singletons serving as an event bus and service registry.

```
/
  project.godot
  /scripts
    /core
      event_bus.gd            ← Autoload; typed signals for global events
      balance.gd              ← Autoload; loads balance_config.tres
      balance_config.gd       ← Resource class (tuning knobs)
      enums.gd                ← all enum namespaces (CurrencyType, GearSlot, Rarity, …)
    /data     (Resource subclasses, authored as .tres in /assets/data/)
      enemy_data.gd
      gear_data.gd / affix_data.gd
      talent_node_data.gd
      wave_data.gd / floor_data.gd
      class_data.gd
      relic_data.gd
    /save
      save_system.gd          ← Autoload; JSON + gzip + versioned schema, dual-slot rotation
      save_data.gd            ← Resource class (persisted state shape)
      save_migrator.gd        ← per-version migration functions
    /economy
      currency_wallet.gd      ← Autoload; reacts to enemy_killed signal
      loot_roller.gd          (later; rarity + affix rolling)
    /bootstrap
      bootstrap.gd            ← Node script attached to bootstrap.tscn
      scene_router.gd         ← Autoload; listens for scene_transition_requested
    /gameplay                 (M1+)
      combat/ spawning/ player/ ai/
    /progression              (M3+)
    /idle                     (M4+)
    /ui
      main_menu_controller.gd
      run_scene_controller.gd
      /common                 ← modal, toast, tooltip
    /services                 (M6+)
  /scenes
    bootstrap.tscn
    main_menu.tscn
    run.tscn
  /assets
    /config
      balance_config.tres     ← the authored Balance config
    /data
      enemies/ gear/ affixes/ talents/ waves/ floors/ classes/ relics/
        *.tres                ← one example authored resource per type
  /tests
    test_runner.tscn          ← headless-runnable test scene
    test_event_bus.gd
    test_save_system.gd
    test_save_migrator.gd
    test_currency_wallet.gd
    test_scene_router.gd
```

**Key architectural rules.**
1. **Data is resources, not code.** Enemies, gear, affixes, talents — all `Resource` subclasses. Tuning = editing `.tres` files, not recompiling.
2. **Cross-system communication goes through `EventBus` signals.** UI, analytics, loot, save all connect to the bus; direct Node references across systems are forbidden.
3. **Save format is versioned.** Every save has a `schema_version`. Migration functions live in `save_migrator.gd`. Unknown versions fail loud.
4. **Deterministic combat where possible.** Seedable `RandomNumberGenerator` for runs → enables replay/debug and future PvP-ish async features.
5. **Pool everything that spawns.** Enemies, projectiles, damage numbers, VFX. Shared pool Nodes, no per-frame `instantiate`.
6. **Only approved Autoloads.** EventBus, Balance, SaveSystem, CurrencyWallet, SceneRouter. Every new autoload gets a PR justification.

### 4.4 Save system
- **Local**: JSON-serialized via `JSON.stringify`, stored under `user://` (maps to Android's per-app private data dir), gzip-compressed via `FileAccess.open_compressed(..., COMPRESSION_GZIP)`. Atomic via write-to-tmp + rename. Dual-slot rotation (`slot_a.sav` + `slot_b.sav`) keyed by monotonic sequence number in the envelope. Write on `NOTIFICATION_APPLICATION_PAUSED`, explicit calls, and a 60s ticker.
- **Cloud**: Conflict resolution by `total_play_seconds` + `ascension_level` + `essence_lifetime` — highest wins with a user-confirm prompt on suspicious divergence.
- **Anti-cheat-lite**: HMAC the save with a per-device key. Not real anti-cheat, just keeps casual save editors out.

### 4.5 Balance & tuning
All tuning constants live in a `BalanceConfig` resource (`res://assets/config/balance_config.tres`) pulled from Firebase Remote Config at boot (with local fallback). Exposed via the `Balance` autoload. This includes:
- Wave HP/DMG curves
- Drop rates per rarity
- Offline efficiency
- Ad reward multipliers
- Ascension costs

---

## 5. Art & Audio Direction

**Visual style.** Pixel art (probably 32×32 characters, 16×16 tiles) with a muted, cold palette — blacks, deep purples, iron grays, with accent colors from magic schools (crimson fire, cyan frost, green plague, gold holy). Think *Loop Hero* × *Archero*. Godot's 2D lighting (CanvasModulate + Light2D + occluders) covers the atmospheric lighting need without URP's overhead.

**Why pixel art.**
- Smaller asset pipeline = faster solo iteration.
- Lower Android device footprint.
- Easier to commission/replace individual assets.

**Audio.** Dark ambient bed (drones, low strings) + punchy combat hits. SFX matters more than music in idle games — players mute music fast, so invest in satisfying hit, drop, and level-up sounds.

**Asset sources (initial).**
- itch.io: 0x72's dungeon tileset, Kenney.nl for UI, various pixel dark-fantasy packs
- OpenGameArt.org for CC0 SFX
- Commission a single artist later for signature class portraits + boss art

---

## 6. Monetization Plan

(Unchanged from original plan — philosophy and streams are engine-agnostic.)

| Stream | Mechanic | Est. revenue share |
|---|---|---|
| Rewarded ads | 2× offline, extra chest after boss, free gem pinch | 50–60% |
| Gem bundles | Standard tiered IAP ($0.99 → $99) | 25–30% |
| Battle pass | 30-day seasonal pass, mostly cosmetics + small boost | 10–15% |
| Remove-ads | One-time purchase, removes interstitials only (not rewarded opt-ins) | 5% |

**Cosmetics**: Class skins, weapon skins, portrait frames, run-end banners. No gameplay effect.
**What we don't do**: sell power, sell time skips that gate progression, use dark patterns, gacha for required gear.

---

## 7. Milestones & Roadmap

(Milestone scope unchanged; swap Unity-specific wording for Godot equivalents.)

| Milestone | Scope | Est. time | Exit criteria |
|---|---|---|---|
| **M0 — Foundations** | Godot project, repo, CI, core architecture skeleton, asset pipeline, empty scenes wiring | 2 weeks | Empty game boots to home screen → run scene → back, no errors |
| **M1 — Combat prototype** | Player auto-attacks, enemies spawn in waves, damage numbers, death/respawn | 3 weeks | One class clears 5 waves, dies, returns to menu |
| **M2 — Roguelite vertical slice** | Floor system, boss, in-run upgrade picks, gold drops, in-run upgrade shop | 4 weeks | Playable loop: enter → clear 10 waves → boss → die → reward |
| **M3 — Meta progression** | Gear (drop → equip → upgrade → salvage), Talents tree, Essence currency | 5 weeks | Dying upgrades you; next run is measurably stronger |
| **M4 — Idle + offline** | Idle simulator, "while you were away" panel, rewarded-ad 2× | 2 weeks | Close app, reopen 2 hours later → correct rewards |
| **M5 — Content pass 1** | 3 classes, 10 floors, 30 enemies, 5 bosses, ~60 gear items, full talent tree per class | 6 weeks | Could be played for 10+ hours without repeating content |
| **M6 — Services layer** | Godot AdMob + Google Play Billing + Firebase plugins wired | 3 weeks | Live SDKs firing in Debug builds, analytics dashboard populated |
| **M7 — Polish + balance** | Tuning pass, UI polish, VFX polish, SFX, onboarding/tutorial, accessibility | 4 weeks | Feels shippable to a closed beta tester |
| **M8 — Closed beta (Android)** | Google Play internal track, 50–200 testers | 3 weeks | Day-1 retention > 35%, Day-7 > 10%, no P0 crashes |
| **M9 — Soft launch (Android, selected regions)** | PH / CA / SE soft-launch for CPI + retention data | 4 weeks | Validated CPI < target, D7 > 15%, D30 > 5% |
| **M10 — iOS port** | Godot iOS export, StoreKit via plugin, ATT prompt, App Store assets | 3 weeks | Feature-parity iOS build on TestFlight |
| **M11 — Global launch** | Marketing, ASO, featuring pitch | — | Launched |

**Rough total**: ~9 months solo full-time to global launch. Realistically 12–18 months with a day job.

> **Accessibility backlog (M7) — customizable HUD.** Let players drag-place HUD elements and adjust
> per-element scale and opacity, with left/right-handed presets and reset-to-default; the chosen
> layout persists in the save. Goal: one-thumb comfort and accessibility for both handedness and
> motor/low-vision needs. Build HUD elements from M1 onward as independent, config-positioned nodes so
> this lands as a settings layer later, not a rewrite. Full note: M1 combat spec §18
> (`docs/superpowers/specs/2026-06-08-m1-combat-prototype-design.md`).

---

## 8. LiveOps Foundations (build in from day one, not retrofitted)

- **Remote Config for everything tuneable.** Economy, drop rates, ad frequency.
- **Event-driven content.** Weekend events = a `BalanceConfig` override resource pushed via remote config (e.g., "Double Essence Weekend").
- **Season framework.** Battle pass is just a season config + reward table — build the framework once, author content monthly.
- **A/B testing hook.** Firebase Remote Config supports this natively; use it for tuning, monetization, onboarding.

---

## 9. Testing Strategy

- **Unit tests** for pure-logic systems: LootRoller, IdleSimulator, SaveMigrator, damage calc. Custom lightweight test runner in M0 (in `/tests`); upgrade to [GUT](https://github.com/bitwes/Gut) when the suite outgrows it (~50+ tests).
- **Scene / integration tests**: `SceneTree`-based tests that spawn a real `bootstrap.tscn` and assert state transitions.
- **Headless balance sim**: `godot --headless --script res://scripts/tools/balance_sim.gd` simulates 1000 runs with a given build config, outputs CSV. Essential for endless-scaling games.
- **Device testing matrix**: min-spec Android (e.g., 3GB RAM, Adreno 505-class GPU), mid, and flagship. iOS: oldest supported + current.

---

## 10. Risk Register

| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| Endless scaling math breaks late-game pacing | High | High | Build headless sim in M3; tune via curves, not constants |
| Content volume overwhelms solo dev | High | Med | Data-driven design, procedural affixes, community-created content later |
| Monetization feels coercive after tuning | Med | High | Ship a "no-ads no-IAP" playtest to friends; get gut-check feedback |
| Save corruption / loss | Med | Very High | Versioned schema, cloud backup, local redundancy (dual-slot rotation) |
| iOS port drags (Godot iOS export quirks) | Med | Med | Build at least one iOS export in M6 as a dry run, even if launch is Android-only |
| Idle sim exploited (time-skip via clock change) | High | Low | Server-time check via Firebase Functions on suspicious deltas |
| Scope creep on classes/gear | Very High | Med | Freeze M5 scope in writing; everything else is post-launch |
| Godot mobile plugin ecosystem fragility | Med | High | Pin plugin versions; test plugin swaps on a dedicated branch; have a "plugin removed from maintenance" fallback per SDK |

---

## 11. Open Questions (to resolve before M2)

- Combat perspective — top-down, side-scrolling, or screen-centered arena? *(Recommend: side-scrolling for readability and pixel art budget.)*
- Pacing target — how long is an average run? *(Recommend: 3–5 min early, 10–15 min lategame.)*
- Run count per session — sessions should target ~6 min? 20 min? *(Affects ad frequency and reward cadence.)*
- Tutorial approach — contextual tooltips vs. forced guided first run?
- Monetization milestone — at what D-level do we introduce first IAP prompt?

---

## 12. First 14 Days of Work (concrete, Godot edition)

1. **Day 1** — Install Godot 4.x (via `sudo dnf install godot` or direct binary from godotengine.org). Install Android SDK + JDK 17 + adb (`sudo dnf install java-17-openjdk-devel android-tools`). Open this project (`OUTPUTS/Game-Godot/`). Git init if not already, push to private repo.
2. **Day 2** — On-device smoke test: export `bootstrap.tscn` → debug APK → runs on your phone. Do not skip this.
3. **Day 3–4** — Verify the M0 skeleton (see `docs/continue-m0-prompt.md`). Fix anything that broke during authoring.
4. **Day 5** — Extend `SaveSystem` with a more realistic `SaveData` shape (gear list, talent tree state) and migrate v1 → v2.
5. **Day 6–7** — Build `CurrencyWallet` integration with a real `LootRoller` stub so `enemy_killed` drops scale with wave number.
6. **Day 8–10** — Build "combat prototype Room 0": one enemy walks toward a stationary player, player auto-attacks, enemy dies, gold is awarded. Damage numbers pop. Ugly is fine.
7. **Day 11–12** — Pool the enemies. Add a `WaveSpawner` that spawns 10 enemies with increasing HP. Exit criteria: "wave cleared" event fires correctly.
8. **Day 13–14** — Wire save writes on scene exit (Godot `NOTIFICATION_APPLICATION_PAUSED` + `_exit_tree`). On-device retest. You now have the shell of the game.

At end of Day 14 you'll know whether the tooling, your attention budget, and the genre still feel right — before any real content is made.

---

## 13. Next Document Outputs (we'll build these as needed)

- `economy-curves.xlsx` — wave scaling, drop rates, tuning knobs
- `talent-tree.md` (per class) — node graph + effects
- `affix-table.md` — every gear affix, tier ranges, drop weights
- `content-checklist.md` — gated list per milestone
- `services-runbook.md` — plugin versions, Firebase/AdMob keys, dashboards, alerting

---

*End of document. Keep this file in version control; revise as decisions solidify.*
