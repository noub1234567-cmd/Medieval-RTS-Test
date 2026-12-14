# Phase 0 — PvP Branch Regression Baseline

Branch: `pvp` (base architecture inherited from `enemy-ai-parity`).

Phase 0 prepares the `pvp` branch for the future LAN PvP architecture by
adding regression protection **without changing any gameplay behavior**. It
does not implement TeamState, entity identity changes, team symmetry,
networking, or any architectural refactor — that work belongs to later
phases and must not start before this baseline exists and is green.

## 1. Purpose

1. Establish a reliable, automated regression baseline that runs on every
   push / pull request touching `pvp`, so future PvP architecture work
   cannot silently break the existing PvE game.
2. Add a full save/load round-trip regression test that covers both teams'
   persistent state and the version 1 save format.
3. Add a non-blocking static audit that reports NEW hardcoded Team 0 / Team 1
   assumptions introduced into gameplay scripts.
4. Keep the GitHub Pages production deployment fully isolated from `pvp`
   test automation.

## 2. Exact test commands

All tests run from the repository root with Godot 4.3-stable, exactly like
the existing workflows:

```bash
# One-time resource import (same step CI uses)
godot --headless --editor --path . --quit

# Phase 0 save/load round-trip suite (new)
godot --headless --path . --script tests/test_save_roundtrip.gd

# Enemy AI parity suites
godot --headless --path . --script tests/test_enemy_orders.gd
godot --headless --path . --script tests/test_enemy_orders_group.gd
godot --headless --path . --script tests/test_enemy_parity.gd
godot --headless --path . --script tests/test_enemy_tactics.gd
godot --headless --path . --fixed-fps 60 --script tests/test_bot_vs_bot_matrix.gd
godot --headless --path . --fixed-fps 60 --script tests/test_debug_mode.gd

# Economy conservation audit (per its own header: must use --fixed-fps 60)
godot --headless --path . --fixed-fps 60 --script tests/test_economy_delta_audit.gd

# Team-specific persistent state
godot --headless --path . --script tests/test_blacksmith_modifier_integration.gd
godot --headless --path . --script tests/test_general_recruitment.gd
godot --headless --path . --script tests/test_enemy_economy.gd

# Determinism and gameplay-fingerprint quality suites
godot --headless --path . --script tests/test_determinism_verifier.gd
godot --headless --path . --script tests/test_behavioral_fingerprint.gd
godot --headless --path . --script tests/test_battle_properties.gd
godot --headless --path . --script tests/test_chaos_resilience.gd

# Fog of war sanity
godot --headless --path . --script tests/test_fog.gd

# Team-assumption audit (non-blocking report)
python3 tools/team_assumption_audit.py --baseline tools/team_assumption_baseline.json
```

Each Godot test prints `PASS` / `FAIL` and exits with 0 / 1, following the
repository's existing `SceneTree` test convention.

## 3. Tests included in the regression workflow

`.github/workflows/pvp-regression.yml` runs, in order:

| Group | Tests |
| --- | --- |
| Save/load integrity | `test_save_roundtrip.gd` (new in Phase 0) |
| Phase 0 required minimum | `test_enemy_orders.gd`, `test_enemy_orders_group.gd`, `test_enemy_parity.gd`, `test_enemy_tactics.gd`, `test_bot_vs_bot_matrix.gd` (`--fixed-fps 60`), `test_debug_mode.gd` (`--fixed-fps 60`) |
| Economy | `test_economy_delta_audit.gd` (`--fixed-fps 60`) |
| Team-specific persistent state | `test_blacksmith_modifier_integration.gd`, `test_general_recruitment.gd`, `test_enemy_economy.gd` |
| Determinism / fingerprints | `test_determinism_verifier.gd`, `test_behavioral_fingerprint.gd`, `test_battle_properties.gd`, `test_chaos_resilience.gd` |
| Fog | `test_fog.gd` |

These are the directly gameplay-regression-relevant subset. The full
"every test on disk" suite remains `modifier-manager-tests.yml`, which is
maintained by `tools/generate_ci_workflow.py` and triggers on the other
branches; when the Phase 0 changes are eventually merged onward, regenerate
that workflow with `python3 tools/generate_ci_workflow.py` so the new
round-trip test is also included there. Phase 0 deliberately did not touch
that file.

No existing tests were modified, weakened, or deleted.

## 4. How to run the workflow manually

GitHub → **Actions** → **PvP Regression Tests** → **Run workflow** → choose
the `pvp` branch → **Run workflow**.

Automatic execution:

- `push` to `pvp`
- `pull_request` targeting `pvp`
- `workflow_dispatch` (manual, any branch)

The workflow uses `permissions: contents: read` only, never uploads a Pages
artifact, and never touches the `github-pages` environment.

## 5. How the save/load round-trip test works

`tests/test_save_roundtrip.gd` (`extends SceneTree`, headless):

1. Instantiates the real `scenes/main.tscn` (production game scene), lets it
   initialize, then builds a deterministic representative state **for both
   teams** using production helpers: player House (damaged), player
   Warehouse, level 2 player Barracks (+150 max health, then damaged), an
   unfinished player Watchtower, a dead player Guard Tower, enemy House,
   enemy Warehouse, a player spearman (health 42, worker carrying 7.5 wood),
   an enemy archer (health 17), a dead enemy worker, and recruited generals
   for BOTH teams (`ironclad_vanguard` team 0, `storm_marshal` team 1). It
   also sets both teams' resources, population/caps, storage capacities,
   enemy attack state, blacksmith upgrades and paths, building upgrade
   levels, mutates a resource node, and appends a decision-log probe entry.
2. Captures the expected state with an independent collector that reads the
   game fields directly (it does not call the save system).
3. Round-trips through the **production** API only:
   `save_system.snapshot()` → `JSON.stringify` → `JSON.parse_string` (the
   exact payload path of `write_save()` / `read_save()`), then
   `save_system.load_from()`. It additionally calls the real
   `write_save()` / `read_save()` file API and verifies the file payload
   matches the snapshot payload.
4. Compares every serialized field after the load against the expected
   state: match meta, both teams' resources, population and caps for both
   teams, storage for both teams, enemy attack state, blacksmith upgrades +
   paths for both teams, building upgrade levels, every building field
   (type, team, position, health, max_health, level, completion, gate mode,
   wall attachment), every unit (team, worker/soldier/general identity,
   health, carried cargo), resource nodes, both teams' general manager
   lifecycle states, and the decision log. Dead buildings/units must be
   dropped and not recreated.
5. Backward compatibility: loads a minimal but valid **version 1** payload
   (missing optional sections) and verifies it is accepted and its meta is
   restored. Empty data and a future version (2) are rejected **without**
   wiping the live state.
6. User data safety: if a real user save exists at
   `user://medieval_rts_save.json`, its exact bytes are backed up before the
   file-level checks and restored afterwards; if no save existed, the file
   the test wrote is removed. The test never modifies real user save data.

### Save/load defects found and minimally corrected (Phase 0)

Running the new test against the **unmodified** restore path failed with
exactly three mismatches, all in `SaveSystem._restore_building()`:

1. Population caps were double-counted on load for both teams: the snapshot
   stores the final caps (`population.cap` / `population.enemy_cap`), which
   already include House bonuses applied at build/upgrade time, but the
   restore path re-applied +5/+8 per restored House again (observed:
   cap 23 → 28, enemy cap 17 → 22).
2. Storage capacities were double-counted the same way for both teams via
   Warehouse bonuses (observed: player 7000 → 8000, enemy 6000 → 7000).
3. `max_health` was saved but never restored, so an upgraded building (e.g.
   the level 2 Barracks, expected max 450) came back with the type default
   (300) and its restored health could exceed its max health.

The corrections are restore-only, in `scripts/save_system.gd`
`_restore_building()`: restore the saved `max_health`, and stop re-adding
House/Warehouse bonuses to the caps while keeping the per-structure
`population_bonus` / `storage_bonus` fields (now level-aware for team 0
warehouses) so later demolitions and upgrades adjust the caps by exactly the
same amounts as in a fresh match. The save format (version 1) and all
serialization code are unchanged; no gameplay behavior was modified.

After the fix the suite passes: both teams, 10 buildings, 15 units, 33
resource nodes, version 1 compat and rejection checks verified.

### Known limitations (documented, not fixed)

- Restored **incomplete** buildings are recreated with `complete:false` but
  are not re-registered in `game.construction_sites` and no builder is
  re-assigned, so they will not progress on their own. Fixing this means
  replaying builder-assignment gameplay logic — out of Phase 0 scope.
- Restored team 0 **Guard Tower / Barracks / Wall** upgrade bonuses beyond
  `max_health` (attack range/damage, wall level-2 pass) are derived only if
  `create_team_building` applies them; the save format stores the level, not
  the derived stats. The round-trip test asserts exactly the fields the
  current format restores.
- Transient state (active orders, tactics, attack groups, alerts) is
  intentionally cleared by load — documented behavior of the save system,
  not a regression.
- During load, `reset_general_managers()` re-runs
  `register_general_definitions()` over managers whose definitions still
  exist; `register_general()` then logs benign `Failed to register ...`
  errors (16 per load) while the restore itself works correctly. This is
  pre-existing log noise, not a functional defect.

## 6. What the team-assumption audit checks

`tools/team_assumption_audit.py` scans all gameplay scripts under
`scripts/*.gd` (54 files on `pvp`) with comment- and string-safe line
matching for three pattern categories:

- `team_comparison`: direct hardcoded identity tests — `team == 0`,
  `team == 1`, `team != 0`, `team != 1`, reversed operands (`1 == team`),
  and member-access forms like `unit.get("team") != 0`.
- `enemy_decl`: declarations of `enemy_*` variables or `enemy*` functions.
- `player_decl`: declarations of `player_*` variables or `player*` functions.

It prints every current occurrence with `file:line`, and raises a WARN only
for occurrences **beyond the baseline** (`tools/team_assumption_baseline.json`)
or for gameplay scripts missing from the baseline. The baseline stores per
file / per category occurrence **counts**, so ordinary line shifts do not
produce false positives.

Modes:

- Default: report mode, **always exits 0** (non-blocking; CI/deployment are
  never affected).
- `--strict`: future opt-in enforcement — exits 1 when new occurrences are
  found. Phase 0 does not use it in CI.
- `--update-baseline`: regenerate the baseline from the current tree after
  reviewing (and accepting) any new occurrences.

At baseline generation time the scan found 280 existing occurrences across
the 54 scripts — all legitimate current Team 0 / Team 1 logic, absorbed by
the baseline. Detection was verified on a scratch copy: adding
`if team == 1:` / `if 1 == team:` / `var enemy_probe_flag` to a script
produces `+2 team_comparison` and `+1 enemy_decl` warnings, while appended
comment lines produce none.

## 7. What the audit intentionally does not check

- Tests (`tests/`), tooling (`tools/`), documentation, scene (`.tscn`) and
  resource (`.tres`) files — only `scripts/*.gd`.
- Comments and string literals (stripped before matching).
- Existing occurrences: no current team-specific logic is flagged or
  classified as an error; Phase 0 must not refactor it.
- Semantic issues a regex cannot see (e.g. team logic expressed without the
  literal patterns, or behavior differences hidden behind shared helpers).
- It is not a linting framework and does not rewrite files.

## 8. How the GitHub Pages deployment remains isolated

- `deploy.yml` ("Build and Deploy Test Game") is **unmodified**. It
  triggers only on `workflow_dispatch` and `push` to `main`, holds the
  `pages: write` / `id-token: write` permissions, and deploys the
  `github-pages` environment — exactly as before Phase 0.
- The new `pvp-regression.yml` is a separate file with
  `permissions: contents: read` only. It has no pages steps, no artifact
  upload, and no environment usage.
- A push to `pvp` therefore cannot trigger production deployment: `deploy.yml`
  does not list `pvp`, and the new workflow cannot publish anything.
- Repository settings, secrets, environments, branch protection, and the
  deployment artifact/output directory were not changed.

## 9. Known limitations and untested areas

- Every test in the workflow was executed locally during the Phase 0
  validation session with Godot 4.3-stable (the same binary the workflows
  install) and passed with exit code 0: the save round-trip suite, both
  enemy orders suites, enemy parity, enemy tactics, the bot-vs-bot matrix,
  debug mode, the economy delta audit, blacksmith/general/enemy-economy
  integration, the determinism verifier, behavioral fingerprint (6 reference
  seeds unchanged), battle properties, chaos resilience and fog. The
  workflow's own CI run remains the authoritative execution environment
  (trigger it manually via workflow_dispatch after merge).
- Delivery note: the GitHub integration used to author this branch cannot
  write `.github/workflows/*` files (it lacks the `workflows` permission),
  so `pvp-regression.yml` is delivered inside the Phase 0 pull request
  description for one-click application (or copy it from the PR body to
  `.github/workflows/pvp-regression.yml` on the branch). The file is final,
  YAML-validated, and identical to what the commands above describe.
- The audit is syntactic; it cannot catch semantic team assumptions.
- Save format evolution (version 2), migration, replay files, and LAN
  networking are explicitly out of Phase 0 scope.
