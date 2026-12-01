# Contributing

## Branches

- `feat/<slug>`: new functionality
- `fix/<slug>`: bug fixes
- `chore/<slug>`: refactors, tooling, docs-only, build config
- `test/<slug>`: test-only changes

Branch off `main`. Rebase before opening PR. No long-lived branches.

## Commits

Conventional Commits. Imperative subject, 72-char cap.

```
<type>(<optional-scope>): <subject>

<optional body>
```

Types: `feat`, `fix`, `chore`, `test`, `docs`, `refactor`, `perf`, `build`, `ci`.

Examples:
- `feat(core): add EventBus autoload with typed signals`
- `fix(save): rotate slots even when slot_a write fails mid-flush`
- `test(economy): cover CurrencyWallet negative-spend rejection`

## PR checklist

Before requesting review:

- [ ] Project opens in Godot 4.6+ with zero errors in the Debugger / Output panel
- [ ] `godot --headless --path . tests/test_runner.tscn` exits zero
- [ ] Any integration suite you touched exits zero (`godot --headless --path . --script tests/integration_<name>.gd`); CI runs all of them
- [ ] New public API has doc comments (`## Summary`)
- [ ] New cross-system event added to `EventBus` signals, not a direct Node reference
- [ ] If you touched `SaveData` shape: bumped `CURRENT_SCHEMA_VERSION`, added migrator entry, added test
- [ ] If you added an Autoload: justify in the PR description (we keep the list short on purpose)
- [ ] No magic numbers: they go in `BalanceConfig` or a `const`
- [ ] `README.md` updated if you changed build/run/test steps
- [ ] No accidental editor-only state committed (check `.godot/` is ignored)

## Style

- GDScript, indented with **tabs** (Godot convention, enforced by `.editorconfig`)
- File names: `snake_case.gd`, `snake_case.tscn`, `snake_case.tres`
- Class names: `PascalCase` via `class_name` when the type is referenced cross-file
- Private members: `_leading_underscore`
- Constants: `ALL_CAPS`
- Prefer **static typing** (`var foo: int = 0`, `func bar(x: String) -> void`). It catches bugs at parse time and feeds the editor's type inference
- Guard clauses over nested `if`s. Early returns
- `@onready` for node references pulled from the scene tree
- No `get_tree().change_scene_to_file` outside `SceneRouter`. Always go through the `scene_transition_requested` signal
