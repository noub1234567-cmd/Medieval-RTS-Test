# Phase 1 multiplayer authority repairs

## Delivery and scope

- Branch: `pvp`; reviewed base: `921ebeff14e1acf1d7229690b041675052b9d0b0`.
- Implementation is uncommitted and unpushed for review.
- Findings addressed: PVP-001–007 and PVP-010. The original audit remains historical evidence.
- Runtime used: Godot `4.3.stable.official.77dcf97d8`, Linux headless, real loopback ENet sessions with two full game worlds. Physical LAN, touchscreen hardware, and graphical presentation have not been manually verified.

## Status by finding

| Finding | Status | Repair / observed verification |
| --- | --- | --- |
| PVP-001 | FIXED AND TESTED | Explicit-team Hall callbacks route to the host; recruitment returns its actual result; roster/population/spawn/death agree across peers. |
| PVP-002 | FIXED AND TESTED | Resource taps submit resource and unit IDs; host workers gather/deliver and soldiers approach; client makes no local order mutation. |
| PVP-003 | FIXED AND TESTED | Exchange requires a live owned completed Market, known resources, typed bounded amount, affordability and storage space; rates use that Market alone. |
| PVP-004 | FIXED AND TESTED | Unit-only ownership validation rejects non-unit, dead, stale, duplicate, ambiguous, malformed and oversized identifier selections before execution. |
| PVP-005 | FIXED AND TESTED | Recall and Motivation carry explicit building IDs; recall state belongs to each TC; costs/effects and restored orders belong to the requesting team. |
| PVP-006 | FIXED AND TESTED | Healing release is a host command with a separate destruction-cleanup core; shelter/order/visibility state replicates. |
| PVP-007 | FIXED AND TESTED | Specialization is host-authoritative, keys are whitelisted, first purchase locks the path atomically, accepted path/tiers and modifiers synchronize. |
| PVP-010 | FIXED AND TESTED | Set/clear rally are dedicated host commands; accepted state/flag replicate; ordinary remote orders preserve host targeting and production follows the accepted rally. |

“Tested” means the automated runtime coverage below, not a completed physical-device acceptance test.

## Command and replication design

Client input → `mp_client_command` → `client_send_command` → reliable `_rpc_c2h_command` → registry-derived team → strict identifier resolution → explicit operation core → host mutation → replicated event/state/economy → client UI.

- A client gate consumes the action even when transport is missing/unavailable. Submission failure reports unavailability and never enters local execution. Successful queueing is distinct from successful execution.
- Commands have increasing integer sequence numbers. The host rejects repeats/stale sequences and returns `{seq, op, ok}` results. It also reports rate-limit rejection. Sequence and budget state reset with the session.
- `mp_execute_remote_command` returns a boolean; the scoped explicit executors return `{ok, msg}`. Each scoped paid operation checks all prerequisites before resource/ledger mutation.
- Client-supplied team fields are ignored. Typed resolvers distinguish Unit, Building, and resource entities. Selection validation is all-or-nothing, bounded to 1,024 IDs, and rejects ambiguous IDs as well as repeated selections.
- Phase 1 building operations use explicit entity/team arguments rather than host selection. Remote execution preserves host selection, rally targeting, tactical selector, and pending input/overlay values around synchronous unit-order hooks.
- Protocol version is **2** because the command and replica schemas changed. Both peers must use this implementation.
- Replication adds shelter-center references, per-TC recall state, rally state/flag, and the owning client's GeneralManager/Blacksmith/Motivation state. General lifecycle replication is monotonic within a match: available → recruited → dead. A visibility-only despawn does not mark a general dead.

## Per-finding changes and tests

### PVP-001 — Generals Hall

**Cause:** UI supplied an explicit team, bypassing the old implicit-team-only gate; remote recruitment reused host action-window state; replica creation omitted roster lifecycle transitions.

**Functions/files:** `scripts/game.gd`: `recruit_general`, `recruit_general_for_team`, `mp_execute_phase1_command`, `mp_spawn_unit_replica`, `mp_despawn_replica`, `mp_apply_economy_event`; `scripts/general_manager.gd`: `snapshot_states`, `apply_replica_states`; `scripts/net/net_session.gd`: spawn/despawn/economy payloads.

**Observed tests:** actual client Hall button; explicit-team client call without transport; valid host dispatch for both teams; missing/foreign/dead/unfinished/wrong-type Hall; invalid/unavailable/dead general; population-cap failure; duplicate recruitment; exactly one population/spawn transition; death synchronization; fog-only removal/reappearance; stale lifecycle update cannot resurrect; host selection preserved; offline recruitment. Existing GeneralManager/recruitment/leadership suites also pass.

**Limit:** visible button text/disabled state and cross-device interaction require the manual acceptance below.

### PVP-002 — Resource input

**Cause:** the early resource-hit branch directly changed replica harvest/movement state and returned before networking.

**Functions/files:** `scripts/game.gd`: `touch_tap`, `issue_resource_order_for_units`, Phase 1 dispatch; `scripts/net/net_session.gd`: `resolve_resource`, `resolve_ownership`.

**Observed tests:** actual client resource tap with mixed worker/soldier selection; immediate replica order fields unchanged and local selection cleared; host worker receives target, real gather/delivery state machine credits the correct economy, balance replicates; soldier approaches without harvesting; both-team dispatch; wrong/depleted/stale resource, foreign/dead/duplicate/non-unit selection rejected atomically; offline touch behavior retained.

**Limit:** gather/delivery steps drive the real unit processor at controlled arrival boundaries. Continuous travel on physical devices remains a manual acceptance case.

### PVP-003 — Market

**Cause:** no Market ID/prerequisite validation; rate derived from host selection; arbitrary resource names indexed the price dictionary; handler reported success after rejection.

**Functions/files:** `scripts/game.gd`: `execute_market_exchange`, `market_exchange_for_team`, `market_received_amount`, `update_market_preview`, Phase 1 dispatch.

**Observed tests:** both-team L1 and L2 exchanges with different host selections (L1 food→gold: 100→50; L2: 100→60); actual client exchange callback; malformed keys/amount types, below minimum, insufficient resources, excessive integers, storage overflow, missing/foreign/dead/incomplete/wrong/stale Market rejected without state changes; replayed paid request cannot charge again; offline rate preserved.

**Limit:** Market feedback rendering on physical devices remains manual.

### PVP-004 — Ownership boundary

**Cause:** shared entity map accepted arbitrary castable IDs and any team-owned node as a selected unit.

**Functions/files:** `scripts/net/net_session.gd`: `resolve_ownership`, typed resolvers, `_build_id_map`, `resolve_node`, `_rpc_c2h_command`; `scripts/game.gd`: `mp_int_param`, typed ID helpers, envelope validation, command context restoration.

**Observed tests:** owned building/resource/landmark, foreign unit, missing/stale/dead unit, duplicate/mixed selection, string/float/null IDs, oversized array, ambiguous entity IDs, unknown peer and malformed envelopes; invalid selections sent to Stop, Order, Resource, Patrol, Defend, Protect, Volley, Hold, Shield Wall, Formation, Garrison and Assign Builders handlers; unchanged authoritative state and host UI context; real RPC wrong-type rejections for all Phase 1 building operations; rate/replay rejection; ordinary valid unit movement. Existing command, client-authority, siege/builders suites pass.

**Limit:** this verifies the repaired entity boundary and scoped operation results. It does not claim every unrelated legacy handler's semantic success reporting was repaired.

### PVP-005 — Recall and Motivation

**Cause:** empty command parameters inherited host building selection; a single recall boolean controlled both teams.

**Functions/files:** `scripts/game.gd`: `toggle_recall_workers`, `recall_workers_for_team`, `recall_workers_into_tc`, `release_sheltered_workers`, `town_center_destroyed`, `activate_motivation_effect`, `motivate_for_team`; replica payload/application in `scripts/net/net_session.gd` and `scripts/game.gd`.

**Observed tests:** client callbacks and both-team host paths with unrelated host selection; simultaneous TC recall flags; correct worker/TC association and restored harvest orders; independent release; explicit Motivation activation, authoritative resource rejection and duplicate-active rejection; dead/unfinished/foreign/wrong building rejected atomically; own effect replicated; offline recall/release and Motivation cost retained.

**Limit:** automated positive Motivation case uses L1. Existing L2 values remain 900 Gold/1,000 Food and 25%; manual steps include checking L2. No motivation balance/duration formula was changed.

### PVP-006 — Healing release

**Cause:** Release Soldiers directly changed client shelter/movement/visibility fields; no matching server command existed.

**Functions/files:** `scripts/game.gd`: `release_healing_center_units`, `release_healing_for_team`, `_release_healing_center_units`, demolition/destruction cleanup callers; shelter reference replication in `scripts/net/net_session.gd`, `scripts/game.gd`, `scripts/unit.gd`.

**Observed tests:** both-team explicit host release, client callback before/after snapshots, sheltered and center-reference replication, visibility/order cleanup, empty release rejection, invalid center rejection with no state change, unavailable transport, offline release. Both-team destruction handlers release living patients from a dead center independently of remote live-building checks.

**Limit:** demolition while patients are present shares the reviewed cleanup core but is not separately asserted by the new test; included below for manual acceptance.

### PVP-007 — Blacksmith

**Cause:** specialization lambda changed only local state; arbitrary upgrade keys were inferred from suffixes; empty host path was not locked by purchase; replication omitted path/tiers.

**Functions/files:** `scripts/game.gd`: `choose_blacksmith_path`, `select_blacksmith_path_for_team`, `purchase_blacksmith_for_team`, `activate_blacksmith_upgrade`, `purchase_enemy_blacksmith_upgrade`, UI callbacks, economy application; `scripts/net/net_session.gd`: economy payload.

**Observed tests:** both-team path choice and purchase; first purchase without prior choice locks path; wrong path, unknown key/path, dead/unfinished/foreign/wrong building, unaffordable and premature/max-tier purchase rejected without charges; client choice and upgrade callbacks await host; own accepted path/tiers and existing/new replica modifiers agree; 100 Gold + 80 Stone cost retained; offline bot-compatible purchase; existing modifier, AI and economy suites pass. Attack tiers remain +50%/+100%; existing modifier suite covers defense 25%/50%.

**Limit:** graphical reopen/affordability display and uninterrupted play remain manual acceptance cases. Own-team upgrade state is sent in the private economy payload; this work does not add enemy economy disclosures.

### PVP-010 — Production rally

**Cause:** touch assigned a replica's rally directly; ordinary remote orders inherited and consumed the host's pending rally target.

**Functions/files:** `scripts/game.gd`: `finish_setting_rally_point`, `clear_building_rally_point`, `set_rally_for_team`, `attack_or_move`, `mp_order_params`, command context/input preservation, `mp_apply_rally_state`; `scripts/net/net_session.gd`: building spawn/state payloads.

**Observed tests:** both-team set rally, actual client map tap, clear command, invalid position/building rejection, replica rally data and flag node, authoritative production unit receives accepted rally destination, ordinary client movement/resource order while host rally/input modes remain pending; offline interaction retained; non-positional formation payload remains accepted.

**Limit:** visual flag alignment, touch hit testing, and continuous unit travel require manual acceptance.

## Automated validation

All commands ran from the repository root using:

```bash
GODOT=/tmp/opencode/godot-4.3/Godot_v4.3-stable_linux.x86_64
"$GODOT" --headless --editor --path . --quit
"$GODOT" --headless --path . --fixed-fps 60 --script tests/test_net_phase1_commands.gd
git diff --check
```

- Editor/headless parse/import: exit 0, no script errors.
- New suite: **1,614 assertions, 0 failures**, exit 0. Host and client are real ENet peers; unrelated simulation is frozen for deterministic state checks. Port: 47101.
- **22 suites** completed with exit 0 and zero `SCRIPT ERROR` messages. Exact commands/results/logs: `/tmp/opencode/phase1-final-tests/results.json` and adjacent `.log` files.
- Existing suites: `test_net_session`, `test_net_commands`, `test_net_replication`, `test_net_client_authority`, `test_net_client_feedback`, `test_net_pve_regression`, `test_net_siege_and_builders`, `test_net_replication_completeness`, `test_net_building_state_updates`, `test_net_fog_privacy`, `test_general_foundation`, `test_general_recruitment`, `test_general_leadership`, `test_blacksmith_modifier_integration`, `test_commands`, `test_team_controller_parity`, `test_drag_select_toggle`, `test_tactical_team_separation`, `test_pvp_equal_start`, `test_enemy_ai`, `test_enemy_economy` (all `tests/<name>.gd`). Each used the same headless/fixed-fps command as the new suite.
- Relevant suites were rerun after the final UI-refresh adjustment; the new suite was rerun after its final assertions were added.
- `git diff --check`: passed. Full implementation diff and affected callers reviewed, including offline/bot/AI entry points, typed ID callers, unit order hooks, cleanup callers, and replica application.

### Observed diagnostics and limits

- Several runtime tests emit `ObjectDB instances leaked at exit` / `2 resources still in use at exit` while returning 0. The unchanged base reproduces these diagnostics in `test_net_pve_regression`.
- `test_team_controller_parity` reports PASS/exit 0 but emits **32 duplicate general-registration errors**. The unchanged base reproduces those same 32 errors. Baseline logs: `/tmp/opencode/phase1-tests/baseline-*.log`; baseline was extracted from HEAD outside the workspace.
- ENet warns that large unreliable state packets exceed its 1,392-byte MTU (new fixture: 4,796 bytes). Existing replication tests also emit MTU warnings. Packet loss/bandwidth and physical LAN reliability were not measured.
- Initial parallel test execution collided because feedback and siege/builders suites both bind port 47071. Siege/builders passed alone; the final 22-suite batch was serial and all completed successfully.
- These are observed test outcomes, not a claim of diagnostic-free shutdown or exhaustive game correctness. Workflow/export/Pages files were not edited; the new test has an explicit local invocation above.

## Exact physical LAN acceptance procedure (not yet executed)

1. Use Godot 4.3 and this same workspace revision on **both** devices. Start the project with `godot --path <project-directory>` on each. Connect both to the same LAN. Open **LAN** on both; on A select **Host Game (Team 0)** with port **7777**. On B enter A's displayed local IP and port **7777**, then select **Join Game (Team 1)**. Wait for the match world and counters on both devices. A is host, B is client. Repeat relevant steps after swapping which physical device hosts.
2. Prepare both economies normally: assign workers to visible deposits, add Houses for free population (starting population is full), and complete Generals Hall, Market, Blacksmith, Motivation Center and Healing Center on each side. Keep at least 100 Gold/80 Stone for each smith tier and 500 Gold/800 Food for L1 Motivation. Upgrade TC and the relevant building to L2 when checking L2. Keep the host's building selection different from the client's throughout.
3. **PVP-001:** on B open its Generals Hall and press one **Recruit — …** button once. Expect exactly one matching general on A/B, +1 B population and a disabled **Recruited** entry after reopening. Kill that general with A's soldiers; reopen the Hall on B and expect **Fallen**, with no re-recruitment. Recruit a different available general. Repeat with A's Hall. Do not interpret a fog-only disappearance as death.
4. **PVP-002:** select B workers and tap a visible deposit. Watch travel, harvesting, return to storage and resource increase on B; A must show the same workers/orders and authoritative balance. Repeat selecting a worker plus an infantry soldier: worker gathers, soldier approaches and does not harvest. Repeat on A, and with a depleted deposit. No client-only motion or temporary local success should occur on rejected input.
5. **PVP-003:** on B open a completed L1 Market, sell 100 Food for Gold, expect -100 Food/+50 Gold exactly once. While A selects an L2 Market, repeat B's L1 exchange: still +50. Upgrade B's Market to L2, repeat with A selecting an unrelated building: +60 Gold. Attempt an unaffordable sale and a same-resource exchange: balances do not change. Close/reopen and compare counters. Raw invalid-key/foreign-ID and replay inputs are covered by the automated RPC suite, not ordinary UI controls.
6. **PVP-004:** run `test_net_phase1_commands.gd` with the command above on a development machine; ordinary UI cannot construct arbitrary entity arrays. Require zero failures and zero `SCRIPT ERROR` messages. On the LAN, issue normal Move/Stop with own units after the building interactions and verify both players retain their selections/targeting modes and can continue playing.
7. **PVP-005:** give B workers a harvest task; select B's TC and press **Recall Workers**. A keeps its own building selected. Expect B workers to shelter in B's TC and B's button to become **Release Workers**. Recall A's workers too, release only B's: A stays recalled and B resumes its prior work. Release A. On B's completed Motivation Center press **Activate**: expect -500 Gold/-800 Food, active timer and +15% production; a second activation while active does not charge. After expiry, test L2: -900 Gold/-1,000 Food and +25%. Repeat A's independent activation; unaffordable activation changes nothing.
8. **PVP-006:** recruit and injure B infantry using A's army without killing it. On B's Healing Center press **Recall Injured Soldiers**, allow entry/healing, then **Release Soldiers**. Expect the same soldiers visible outside the same center on A/B, no retained shelter/pending flags, and normal subsequent Move orders. Repeat on A. Repeat with a soldier en route to shelter. Separately destroy/demolish a center containing patients and verify living patients are released without requiring a remote command against a dead building.
9. **PVP-007:** on B's Blacksmith choose **Attack Upgrade**; wait for accepted state. Buy Barracks Attack tier 1: -100 Gold/-80 Stone and +50% attack, with one charge. Close/reopen: permanent Attack path and purchased tier persist. Attempt tier 2 before the smith reaches L2: no charge. Upgrade smith to L2, buy tier 2: one further 100/80 charge and +100% total, not +150%. Recruit new infantry and compare its upgrade bonus. Repeat on A using Defense: 25%/50% reduction. Opposite-path requests are rejected in the automated suite; UI should offer only the accepted path.
10. **PVP-010:** on A choose its Barracks **Set Rally Point** but leave the destination unclicked. On B issue a normal infantry movement order: B infantry moves, A's pending rally mode survives. On B choose its Barracks **Set Rally Point**, tap open ground, reopen and verify the accepted flag. Recruit from that Barracks and watch the new unit walk to the rally on A/B. Test the non-touch map-order route too. Press **Clear Rally Point**, recruit again, verify the old rally is not used. Repeat for A and another supported production building.
11. Leave/reconnect or repeat using a fresh match between independent cases as needed. Record device/platform, each step's result, latency/disconnect behavior, and any visible discrepancy. Do not mark these physical-device checks as passed until observed.

## Unresolved audit findings

PVP-008, PVP-009, PVP-011–024 retain their original audit status. Phase 2 tactical lifecycle/parity, placement, match/restart behavior, save/load and other unrelated findings were not implemented here. The scoped input-context guard is limited to synchronous command isolation; it is not a repair of per-frame tactical processors. Path A, collision, wall placement, balance formulas, UI geometry, workflows, Pages and export settings were not changed.

## Review and later delivery

Changed source files: `scripts/game.gd`, `scripts/net/net_session.gd`, `scripts/general_manager.gd`, `scripts/unit.gd`. Added: `tests/test_net_phase1_commands.gd`, this report.

Complete review artifacts (including added files) are in `/tmp/opencode/phase1-review/`: `implementation.diff`, `status.txt`, `diff-stat.txt`, `files.txt`, `checks.txt`. The normal `git diff --stat` omits untracked files; the artifact stat also accounts for them without staging. No implementation commit, push, PR, merge or reset was performed.

After reviewing and **only when explicitly authorized**, the user can run:

```bash
git add scripts/game.gd scripts/net/net_session.gd scripts/general_manager.gd scripts/unit.gd tests/test_net_phase1_commands.gd PVP_PHASE1_IMPLEMENTATION.md
git diff --cached --check
git diff --cached --stat
git diff --cached
git commit -m "Fix Phase 1 PvP command authority and replication"
git push origin pvp
```
