# PvP Full Technical Audit

## 1. Executive Summary

**Audit complete (static inspection).** The report records 24 findings: 10 high, 12 medium, and 2 low severity. “Confirmed” findings demonstrate source-level behavior; they were not runtime-reproduced. No engine tests were run.

- Repository: `/workspaces/Medieval-RTS-Test`; branch: `pvp`.
- Baseline commit: `b86adeb52e7b328870514788de0bc9ca37fbe23f`.
- Initial tracked/untracked Git status: clean. The requested report did not exist and was created as the sole authorized output.
- Baseline SHA-256 of sorted tracked paths and contents (excluding this report): `7e3c25764ad29b61bfd88b6515a4b01ac0960f1389d31a2b6d7629e4d86ba736`.
- Inventory: 56 production GDScripts (22,818 lines), 84 test/support GDScripts (12,011 lines), four tooling GDScripts (388 lines).
- No `godot` or `godot4` executable was found on PATH. No engine tests have been executed. Engine parsing, actual multiplayer behavior, rendering, and device input cannot presently be verified dynamically.
- Scope constraint: only this Markdown file was written. No imports, generated files, workflow runs, installations, commits, or game-code fixes were made.

### Evidence standard

**Confirmed** means a defect is demonstrated by source-level control/data flow, not that it has been reproduced in a running engine. **Potential Risk** means an outcome depends on unverified engine behavior, runtime conditions, or a design requirement. Suggested regression tests are proposals, not executed tests. Each finding records the source locations, cause, trigger, impact, correction, dependencies, and test proposal.

### Outcome

The highest-priority findings concern host request validation (PVP-003/004), team-context leakage (PVP-013–015), client actions bypassing authority (PVP-001/002), and match/session lifecycle (PVP-017–019). Of the 24 findings, 22 are source-demonstrated defects and two are potential risks (restart behavior and mobile layout). No critical-severity finding was established. Section 9 records the review coverage and its limits; this report does not establish runtime correctness or exhaustive test-body coverage.

### Recovery of the previous audit

The previous audit's findings remain available in the conversation: the retained record contains report patches, source-read results, and the final verification command/output. At the start of this recovery request, a fresh read of `/workspaces/Medieval-RTS-Test/PVP_FULL_TECHNICAL_AUDIT.md` found all 24 detailed findings already on disk, with a size of 53,784 bytes and 407 lines. The reported almost-empty-file condition was not observed at this path. The findings below have been preserved; this recovery adds explicit provenance and execution records directly to this same file.

The retained final verification reported the same baseline commit and tracked-content digest as the fresh recovery check. Findings have therefore not been reconstructed from assumptions or applied to a different source revision. The coverage ledger distinguishes source inspection from inventory and tests that were merely configured in CI. Where the oldest raw tool output is available only through the conversation checkpoint summary, that limitation is recorded in Section 9.

| Severity | Total findings | Confirmed by static source analysis | Potential risks |
|---|---:|---:|---:|
| Critical | 0 | 0 | 0 |
| High | 10 | 9 | 1 |
| Medium | 12 | 12 | 0 |
| Low | 2 | 1 | 1 |
| **Total** | **24** | **22** | **2** |

No finding has been reproduced in Godot during either the previous audit or this recovery. Each “Reproduction” and “Regression test” entry below describes a proposed validation procedure, not a procedure that was executed.

## 2. Project Architecture Findings

### System shape and boundaries

- `project.godot` targets Godot 4.3, a 1280×720 canvas-items viewport, Web as the primary export and Android as a later LAN target. The main scene is a single `Node2D` scripted by `scripts/game.gd`; `Net` and `DebugMode` are autoloads.
- `game.gd` is the main integration hotspot (10,805 lines): world setup, input/HUD, economy, AI coordination, multiplayer command routing and replication, tactics, saving, and match lifecycle coexist in one script. `unit.gd` (2,104 lines), `enemy_orders.gd` (1,062), `building.gd` (875), and `net_session.gd` (925) are other large stateful components. This is a maintenance and regression-localization risk, rather than a defect by itself.
- Some systems have clearer seams: `ModifierManager`, `TacticManager`, `TacticRequirementValidator`, `FormationLayouts`, `FogOfWar`, `Minimap`, `AlertCenter`, `AudioMgr`, `SaveSystem`, and `GeneralLeadership` own distinct data or services. `game.gd` still coordinates these through shared mutable fields, callbacks, and team-selection context; PVP-013 and PVP-020 demonstrate concrete cross-context interference.
- World authority is host-driven in `NetSession`; clients render replicas and send operation dictionaries. Entity identity, ownership resolution, request validation, and snapshot filtering therefore form a trust boundary. PVP-003/004 identify gaps between the stated command-validation boundary and individual handlers.
- Team identity and local-player perspective are separate concepts in fog/minimap/controller code, but many gameplay helpers still depend on mutable `_tactical_team`, current selection, or global UI state. Findings PVP-005, PVP-009, PVP-013–017 and PVP-020 show where that distinction is not consistently maintained.
- Resources are data-driven for soldiers and generals. Static inventory found 14 soldier definitions and eight general definitions; each file declares a nonempty matching ID. There is a dynamic soldier-resource path in the skirmish helper (`resources/soldiers/%s.tres`); all tactic composition IDs are expected to resolve through those definitions. This was checked by source/path inventory only, not Godot resource import.
- Four scenes were inspected: `main.tscn`, `unit.tscn`, `defend_zone_overlay.tscn`, and `selection_overlay.tscn`. The repository has three workflow files, four tooling GDScripts, and `generate_ci_workflow.py`. No `AGENTS.md` instructions were present. The report baseline and exact permitted-file constraint are recorded above.

### Architecture conclusion

The central design risk is shared state across a large game coordinator, not lack of reusable modules. Refactors should first move simulation operations to explicit team/authority arguments and make UI refresh/read paths side-effect free; splitting files without addressing ownership would preserve the current coupling.

## 3. Critical and High Severity Bugs

### PVP-001 — Generals Hall UI bypasses client command routing
- **Severity / status:** High / Confirmed (static).
- **Location:** `scripts/game.gd:5967–6000` (`recruit_general`), `6053–6089` (`populate_generals_hall`), `8662–8679` (`mp_spawn_unit_replica`).
- **Explanation / root cause:** The UI binds `hall_team` as the third recruitment argument. The network gate only runs when `team < 0`; an explicit team therefore executes authoritative recruitment in the client world. General replicas also do not transition the client's GeneralManager pool to recruited/dead.
- **Reproduction:** Client opens its completed Generals Hall with available population and presses Recruit. The bound nonnegative team bypasses `mp_client_command`.
- **Impact:** Client-only general, local population/pool mutation, no authoritative general; subsequent replication can contradict the UI. Host-side recruitment calls also open/close the host's action panel.
- **Recommended correction:** Gate all client entry paths irrespective of explicit team; keep a separate host-only recruitment core and replicate roster lifecycle state.
- **Related systems:** Hall UI, GeneralManager, population, leadership, unit replicas.
- **Regression test:** Activate the real client Hall button; assert exactly one host general and one net-ID replica, identical population, disabled recruited entry, and consistent death state.

### PVP-002 — Resource taps issue local-only client orders
- **Severity / status:** High / Confirmed (static).
- **Location:** `scripts/game.gd:1575–1604` (`touch_tap` resource branch), `4647–4685` (`attack_or_move`).
- **Explanation / root cause:** The earlier resource-hit branch calls `harvest_target`/`move_to` directly and clears selection, returning before the network-gated `attack_or_move` path.
- **Reproduction:** Select client workers or soldiers and tap a replicated resource deposit.
- **Impact:** Host receives no gather/move order; authoritative movement/economy remains unchanged while the client announces success.
- **Recommended correction:** Route this branch through a validated host command before changing replica order fields or clearing selection.
- **Related systems:** Touch/mouse selection, harvesting, movement, economy, replica authority.
- **Regression test:** Invoke client `touch_tap` on a deposit and assert the host worker gains that harvest target and delivers resources; test mixed worker/soldier selection.

### PVP-003 — Market requests bypass building prerequisites and use host selection for rates
- **Severity / status:** High / Confirmed (static).
- **Location:** `scripts/game.gd:8280–8283`, `10014–10018`, `10033–10063` (`market_exchange_for_team`, `market_received_amount`).
- **Explanation / root cause:** Remote exchange has no owned/completed/live Market validation and transmits no Market ID. Pricing consults global `selected_building`, which remains the host's selection. Resource names are indexed in `MARKET_PRICES` without a whitelist (an invalid buy key reaches that lookup with an otherwise funded sale).
- **Reproduction:** Send a market request before constructing a Market; compare the same client trade while the host selects an L2 Market versus another building. Send an unknown buy resource with amount >=10 and sufficient sell stock.
- **Impact:** Prerequisite bypass, host-dependent economic advantage, and an invalid-key script error path from remote input.
- **Recommended correction:** Resolve an owned live completed Market from the request; validate both resource keys and bounded amount; derive rate exclusively from that Market.
- **Related systems:** RPC validation, market UI, storage, economy ledger, upgrades.
- **Regression test:** Reject no-Market/foreign/unfinished/dead-Market requests and malformed resources without state changes; verify L1/L2 prices independent of host selection.

### PVP-004 — Server ownership resolver accepts buildings as selected units
- **Severity / status:** High / Confirmed (static).
- **Location:** `scripts/net/net_session.gd:329–342`, `415–444`; `scripts/game.gd:8388–8402`, `8411–8425`.
- **Explanation / root cause:** `resolve_ownership` resolves IDs from units, buildings, landmarks and resources but validates only team. A client-owned building passes into `selected`; Stop then reads/writes unit-only fields and calls `move_to` on a building. Duplicates and dead nodes are not explicitly rejected either.
- **Reproduction:** Send `stop` with an owned building net ID in `units`.
- **Impact:** Remote input reaches invalid property/method operations on the authoritative host; a script error can interrupt command-context restoration. Exact engine error recovery remains unverified.
- **Recommended correction:** Resolve only live unit IDs, validate type and each ID's scalar type, reject duplicates/oversized selections, and guarantee context restoration on every exit.
- **Related systems:** Entity registry, RPC boundary, selection, command context, host stability.
- **Regression test:** Send owned-building/resource/landmark IDs, dead IDs, duplicates and malformed entries to every unit command; assert rejection and unchanged host team/selection/tactical context.

## 4. Medium and Low Severity Bugs

### PVP-005 — Recall Workers and Motivation requests lack required building context
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:1763–1772`, `8289–8301`, `8388–8402`, `9363–9385`.
- **Explanation / root cause:** Both client requests contain empty parameters. Their handlers begin a command context without a building, preserving the host's `selected_building`. Recall requires that selection to be the acting team's TC; Motivation requires it to equal the acting team's Motivation Center.
- **Reproduction:** Client selects its TC or Motivation Center and presses the respective action while host has its own selection.
- **Impact:** Valid client actions silently fail; behavior depends on another player's UI state. `workers_recalled` is additionally one global flag.
- **Recommended correction:** Include/validate the building ID and use explicit team/building state; make recall state per building/team.
- **Related systems:** Shelter, worker order restoration, motivation economy, UI context.
- **Regression test:** Exercise both client buttons with arbitrary host selection; assert authoritative activation/release, correct costs and independent recall state.

### PVP-006 — Healing Center release mutates client replicas without a command
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:9438–9439`, `9540–9549`; remote command dispatch `8185–8377`.
- **Explanation / root cause:** Release Soldiers calls `release_healing_center_units` directly; that method has no client gate and the dispatcher has no matching release operation.
- **Reproduction:** Client presses Release Soldiers with sheltered patients.
- **Impact:** Local visibility/position/shelter flags diverge until overwritten; host patients remain sheltered.
- **Recommended correction:** Add an owned Healing Center release request and host-only mutation core.
- **Related systems:** Healing, shelter, interpolation, action UI.
- **Regression test:** Release via real client button and compare host/replica shelter state and positions after several snapshots.

### PVP-007 — Blacksmith specialization is local-only and not enforced on first host purchase
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:5806–5846`, `5877–5894`, `8284–8288`; economy schema `scripts/net/net_session.gd:683–696`.
- **Explanation / root cause:** Path choice writes the local dictionary via a UI lambda, without a network request. Purchase rejects an off-path key only when an authoritative path already exists; it does not lock an empty path. Path and purchased tiers are absent from replication.
- **Reproduction:** Client picks Attack, purchases an attack tier, then sends a defense-tier request while the host's Team 1 path remains empty.
- **Impact:** The documented permanent specialization rule is bypassed and client tier/path displays remain inconsistent with authority.
- **Recommended correction:** Validate known upgrade keys and atomically lock the authoritative path; replicate path/tiers and derive UI from accepted state.
- **Related systems:** Blacksmith modifiers, recruitment bonuses, economy, client HUD.
- **Regression test:** First client purchase locks one path; opposite-path purchase is rejected with no cost; reopened UI matches host tiers.

### PVP-008 — Ruin income stops when a team owns more than one Ruin
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:1223–1237` (`on_landmark_trickle`).
- **Explanation / root cause:** The intended first-Ruin cap returns whenever any other owned Ruin is found. With two owned Ruins, each finds the other and neither pays.
- **Reproduction:** Capture two Ruins for one team and allow their trickle timers to elapse.
- **Impact:** Capturing another objective removes all Ruin income instead of retaining one income stream.
- **Recommended correction:** Choose one stable canonical owned Ruin and pay only its callback, or manage capped income per team.
- **Related systems:** Landmark capture, economy ledger, objective balance.
- **Regression test:** Compare income with zero, one, two and four Ruins; expect exactly one capped stream whenever ownership is nonzero; test losing the canonical Ruin.

## 5. Multiplayer and PvP Team Parity

### PVP-009 — Team 1 sustained Volley Focus omits hostile structures and fails formal tactic registration
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:2082–2087`, `2136`, `2175`, `2203–2222`, `2233–2242`; `scripts/tactic_manager.gd:39–49`, `108–111`.
- **Explanation / root cause:** The per-team processor correctly advances both teams, but opening/refresh calls hardcode team 0. TacticManager rejects Team 1 participants against that team, preventing reservation and leadership notification. The direct per-unit effect window still opens; this is not a total loss of the basic damage/range bonus. Sustained targeting scans `[units, enemy_buildings]`; the latter is the Team 1 roster, so Team 1 never considers Team 0 buildings.
- **Reproduction:** Give Team 1 six archers, an in-range Team 0 structure and no hostile units; advance an accepted volley into sustained mode. Compare target acquisition, formal active tactic and linked-general leadership with Team 0.
- **Impact:** Team 1 stops after the opening shot against structures and loses formal tactic/leadership integration; team-dependent combat behavior persists despite independent tactical dictionaries.
- **Recommended correction:** Derive registration team from the participants/owning tactical state and collect `team_buildings(1 - unit.team)` for sustained targets.
- **Related systems:** Volley placement, ranged combat, TacticManager reservations, GeneralLeadership, per-team tactical state.
- **Regression test:** Run both teams through moving, opening, sustained and cleanup phases against hostile units and buildings; compare target selection, reservations, leadership and effect expiry. `test_volley_focus.gd` tests formation helpers only; `test_tactical_team_separation.gd:143–173` verifies pending dictionaries/one processor call, not these firing phases.

### PVP-010 — Rally-point taps bypass authority and remote orders can consume the host's rally mode
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:1534–1536`, `4341–4351`, `4647–4651`, `8160–8163`, `8186–8194`, `8388–8409`.
- **Explanation / root cause:** `touch_tap` calls `finish_setting_rally_point` directly; it changes the client building without an RPC. The order dispatcher supports a rally ID, but command context neither clears nor saves/restores `rally_setting_building`. With no rally ID it inherits the host's pending rally building.
- **Reproduction:** Client sets a rally point using a map tap; train another unit. Separately, have the host enter rally targeting and send an ordinary client movement order.
- **Impact:** Client rally remains nonauthoritative; in the second case the client's movement is swallowed and sets the host building's rally point instead.
- **Recommended correction:** Use a dedicated validated rally command; keep local targeting state outside simulation execution and replicate the accepted rally state.
- **Related systems:** Input dispatch, production, rally orders, host selection context, building replication.
- **Regression test:** Exercise both real UI paths; verify authoritative spawn movement and that another team's order cannot consume a pending host rally action.

### PVP-011 — Team 1 cannot place a bridge over its own isolated trench
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:6368–6396`.
- **Explanation / root cause:** Bridge validation looks for a nearby Trench only in `buildings` (Team 0), although collision checks cover both rosters and construction supports either team.
- **Reproduction:** Team 1 builds a Trench away from Team 0 trenches and tries to place a Bridge across it. Compare Team 0 at the corresponding layout.
- **Impact:** Team 1's terrain-work progression is blocked; availability depends on Team 0 structures.
- **Recommended correction:** Resolve the intended trench using both rosters and an explicit ownership/design rule.
- **Related systems:** Placement validation, trenches, bridges, pathfinding, team building rosters.
- **Regression test:** Validate/place bridges over each team's trench with mirrored geometry; include hostile, destroyed and missing trenches.

### PVP-012 — Wall and gate orientation is absent from replication
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:6956–6967`, `7165–7178`, `8681–8716`; `scripts/net/net_session.gd:557–583`, `653–670`.
- **Explanation / root cause:** Wall construction stores arbitrary `rotation`; neither spawn descriptors nor periodic building rows transmit it. Client creation uses an unrotated generic building.
- **Reproduction:** Build a diagonal/vertical wall, then convert one segment to a gate; compare host/client geometry.
- **Impact:** Client wall/gate rendering and geometry-dependent queries disagree with authoritative barriers; connection visuals and placement previews become misleading.
- **Recommended correction:** Include authoritative orientation in building creation descriptors and apply it before geometry-dependent presentation; synchronize later orientation changes if supported.
- **Related systems:** Wall batches, gate conversion, obstacle geometry, selection, attachment rendering.
- **Regression test:** Replicate walls/gates at several angles and compare rotation, endpoints and client placement feedback.

### PVP-013 — HUD refresh changes tactical context inside a per-team processor
- **Severity / status:** High / Confirmed (static).
- **Location:** `scripts/game.gd:164–165`, `3095–3096`, `3310–3363` (particularly `3337–3339`); analogous refresh entry points at `1982`, `2315`, `2603`, `2806`, `3067`.
- **Explanation / root cause:** Team processors select `_tactical_team`, but refresh functions pin that same mutable selector to `local_player_team` without restoring it. Pincer processing calls `refresh_pincer_flank_button` after updating Team 1 pending state and then reads `active_pincer_flank` and its monitor under Team 0. The per-team dictionaries do not make their mutable view selector reentrant.
- **Reproduction:** On a Team 0 host, advance a Team 1 pending pincer to arrival while Team 0 also has an active pincer. Trace the selector before/after line 3337 and the roster processed afterward.
- **Impact:** The remainder of Team 1's iteration processes Team 0 state; Team 0 may advance twice while Team 1 skips a phase. Other nested refresh paths require runtime coverage.
- **Recommended correction:** Pass team/state explicitly to simulation functions; make HUD refresh read-only with respect to simulation context, or restore every temporary selector.
- **Related systems:** Pincer monitor/timers, tactical property views, overlays, remote command scopes.
- **Regression test:** Advance simultaneous pending/active formations under both host perspectives; assert selector preservation around every refresh and exactly one state advancement per team.

### PVP-014 — Additional manual tactics retain single shared lifecycle state
- **Severity / status:** High / Confirmed (static).
- **Location:** `scripts/game.gd:94–117`, `3562–3589`, `3698–3727`, `3915–3964`, `3977–4038`, `4073–4078`.
- **Explanation / root cause:** `phalanx_units`, `fighting_retreat_shields`, `siege_escort_unit/slots` and `arranged_tactic_units[tactic_id]` are global rather than keyed by team. Team 1 can start its formal tactic via command context, but frame cleanup queries the restored local host team. An active Team 0 phalanx also makes Team 1 activation return immediately.
- **Reproduction:** Start Team 1 phalanx/retreat/escort without the corresponding Team 0 tactic; advance the host frame. Also start phalanx simultaneously for both teams.
- **Impact:** Team 1 hold discipline is released early, escorts stop following, and one team's activation overwrites or blocks the other team's lifecycle state. Formal modifiers can remain active while movement behavior is lost.
- **Recommended correction:** Store all auxiliary tactic state and formation cleanup keys per team; process each using that team's tactic activity.
- **Related systems:** TacticManager, formation maintenance, manual formations, hold position, general leadership.
- **Regression test:** Start each tactic independently and concurrently for both teams; verify follower motion, hold flags, reservations and expiry without cross-team changes.

### PVP-015 — PvP disables the only Team 1 automatic-tactic evaluation path
- **Severity / status:** High / Confirmed (static).
- **Location:** `scripts/game.gd:3432–3544`, `3730–3910`, `4053–4071`, `7853–7869`, `8036–8047`.
- **Explanation / root cause:** PvP configuration disables the AI. `_process` calls `process_enemy_tactics` only when `enemy_enabled`; that function contains the mirrored Team 1 automatic detectors. Remaining automatic processors evaluate Team 0 or `local_player_team` (the host's Team 0), rather than both human teams.
- **Reproduction:** In a PvP host world satisfy identical Deep Raid, tower-defense, gate-defense or ambush conditions for both teams; advance detection timers.
- **Impact:** Team 0 obtains automatic tactics and linked-general bonuses that Team 1 cannot trigger through the disabled detector path. Fixing manual command ownership alone does not restore tactical parity.
- **Recommended correction:** Separate team-generic battlefield detection from AI decision/order generation; evaluate automatic human-team effects for both active teams.
- **Related systems:** Controller configuration, AI orders, automatic tactic detectors, combat modifiers, generals.
- **Regression test:** Disable AI as in a real PvP match, construct mirrored prerequisites for every automatic tactic, and compare activations/effects for both teams.

### PVP-016 — Pincer area queue excludes the active formations it needs to advance
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:3178–3221`, `3331–3335`, `7851–7852`.
- **Explanation / root cause:** `process_pincer_area_queue` iterates only teams with nonempty *pending* pincer state. Its worker requires *active* state. Promotion to active clears pending; the next frame therefore skips the owning team's queued targets.
- **Reproduction:** Assemble a pincer, select an area containing multiple hostile soldiers, let the first target die and wait for queue advancement.
- **Impact:** Automatic sequential area engagement stalls; the same pending/active mismatch affects either team.
- **Recommended correction:** Iterate teams with active formations/queued targets, independent of the assembly dictionary.
- **Related systems:** Pincer targeting, first-hit monitor, tactic reservations, per-frame processing.
- **Regression test:** Fully assemble a pincer, queue three targets, kill/complete each engagement and assert automatic progression and final overlay cleanup for both teams.

## 6. Gameplay Systems Findings

### PVP-017 — Offline simulation controls remain active during LAN play
- **Severity / status:** High / Confirmed (static).
- **Location:** `scripts/game.gd:5033–5062`, `5120–5146`, `699–719`, `7730–7788`, `10462–10504`, `10784–10793`; replication schemas `scripts/net/net_session.gd:645–696`.
- **Explanation / root cause:** Live LAN HUD exposes local-only pause, speed, day/night, fog, enemy/AI and controller switches. Settings can change the host's local team to 1 or attach the AI to the remote human's team. Enemy toggling can clear Team 1 orders. Day/night and speed evolve locally without periodic authoritative clock/config replication. Replay, unlike Save/Load, has no session guard and replaces resources/landmarks in the current world.
- **Reproduction:** During LAN play switch Team 1 controller from the host settings; toggle Enemy twice; change client day/night/speed; press Replay with an existing last-match record.
- **Impact:** Host UI can control the remote army or let AI commandeer it; client fog/tint/timing diverges; replay mutates the ongoing authoritative or replica world. A client pause affects its own tree rather than negotiating a match pause.
- **Recommended correction:** Define LAN-allowed controls explicitly, bind local identity to the session registry, keep offline controller/debug/replay mutations out of active LAN matches, and replicate any supported authoritative pause/time/config changes.
- **Related systems:** HUD, controller layer, AI, fog privacy, simulation clocks, seed generation, resource/landmark replication.
- **Regression test:** Activate every visible top-bar/settings/minimap control in a real LAN session on both peers; assert identity/controller invariants and synchronized clocks/world state. Verify Save/Load remains refused as already implemented.

### PVP-018 — Restart reloads one peer without resetting the session generation
- **Severity / status:** High / Potential Risk (network/scene timing unverified).
- **Location:** `scripts/game.gd:10267–10286`, `7997–8027`, `8055–8117`; `scripts/net/net_session.gd:295–306`, `502–628`, `698–706`.
- **Explanation / root cause:** Result Restart calls `reload_current_scene` locally. Session roles, peer connection, `sent_*` registries and `next_net_id` remain in the autoload. Initial-world replay runs only during the ready handshake, not a post-match restart. A fresh client has an empty replica map while the host still believes entities were sent; a fresh host creates a different world without a negotiated generation or coordinated client restart.
- **Reproduction:** Finish a LAN match; press Restart on the client alone, then in a separate run on the host alone; observe attachment, entity IDs and initial snapshots.
- **Impact:** Missing replicas, stale entities or mismatched worlds after restart; exact symptoms depend on deferred scene reload and attachment timing.
- **Recommended correction:** Implement a coordinated session restart with generation IDs, acknowledged world reset and a full authoritative resnapshot, or terminate the LAN session before local scene reload.
- **Related systems:** Autoload lifetime, scene reload, handshake, entity registries, match result UI.
- **Regression test:** Restart from each peer, simultaneous restart, reconnect after restart, and delayed old-generation packets; assert one coherent world with no stale IDs.

### PVP-019 — Match end does not freeze child simulations or reject later commands
- **Severity / status:** High / Confirmed (static).
- **Location:** `scripts/game.gd:7819–7827`, `8166–8185`, `10202–10216`; `scripts/unit.gd:1415–1473`, `1480–1613`; `scripts/building.gd:550–564`; `scripts/projectile.gd:45–74`; `scripts/net/net_session.gd:368–380`.
- **Explanation / root cause:** `match_over` only early-returns the main game loop and blocks selected UI paths. Child unit/building/projectile `_process` functions have no match-end gate; `end_match` neither pauses their processing nor disables the network command receiver. Session stays IN_MATCH, so remote production/economy requests still reach handlers.
- **Reproduction:** End a battle with surviving workers, towers and airborne projectiles; wait. Send a recruit/market request afterward.
- **Impact:** Authoritative health, cargo, structures and resources can continue changing after the result/log snapshot; normal replication has stopped with the main loop, leaving the client frozen on stale state.
- **Recommended correction:** Transition authority to a terminal match state that atomically stops all simulation systems and rejects gameplay requests while preserving result UI/session controls.
- **Related systems:** Victory handling, child processing, RPC lifecycle, decision logs, economy, projectile pool.
- **Regression test:** Capture a state digest at match end, advance multiple seconds and send every gameplay op; assert no simulation changes or new entities while result UI remains responsive.

### PVP-020 — Remote construction overwrites host placement UI state
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:6325–6363`, `6777–6828`, `7193–7218`, `8436–8486`.
- **Explanation / root cause:** Remote place/wall helpers write global `pending_building`, `pending_building_team`, `placing_building` and wall-preview fields, then call UI-coupled construction routines. Success frees shared ghost/preview/confirm/cancel nodes; the helpers do not save/restore the host's existing preview. Per-team wall batches do not isolate the preview UI.
- **Reproduction:** Host previews a House or wall without confirming; client confirms a building/wall. Inspect host ghost, buttons, pending type and pending team.
- **Impact:** One player's construction cancels or corrupts another player's local placement workflow; pending ownership/type may change unexpectedly.
- **Recommended correction:** Execute validated construction through explicit team/type/geometry simulation parameters and update only the issuing peer's UI; isolate preview state from construction batches.
- **Related systems:** Placement UI, wall previews, construction charging, worker assignment, per-team batches.
- **Regression test:** Interleave host/client building and wall previews with accepted and rejected remote placements; assert host preview and control state are preserved.

### PVP-021 — Save/load omits persistent building, objective and fog state
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/save_system.gd:38–104`, `127–201`, `209–240`, `267–307`; `scripts/game.gd:10769–10793`.
- **Explanation / root cause:** Save records generic building level but omits `town_center_level`, orientation, construction/upgrade progress, bridge extension, Keep fortification and rally points. Landmarks, per-team exploration and `daynight_time` are absent. Load creates generic defaults and leaves existing landmarks/fog/day-night clock in place; `_wipe_state` also leaves several tactical dictionaries and pending training channels intact. These are persistent progression/state losses beyond the explicitly documented reset of active combat orders.
- **Reproduction:** Save after TC upgrade, diagonal gate construction, objective capture and exploration; change these states, then load. Also load over active pending formations/training.
- **Impact:** TC technology/geometry diverges from saved progression, objectives and explored knowledge belong to the later world, and pending timers/orders can reference replaced nodes. Offline-only UI guards correctly prevent normal Save/Load in LAN.
- **Recommended correction:** Version a complete persistent-state schema and reconstruct derived caches/managers after a comprehensive transient-state reset; explicitly document any intentionally excluded state.
- **Related systems:** Technology prerequisites, walls/gates, fog, landmarks, formation managers, worker training, save compatibility.
- **Regression test:** Round-trip all building/objective/fog progression into both a fresh and an already-active world; compare persistent-state digests and verify no freed references or retained training jobs.

### PVP-022 — Replay changes the seed on the existing battle rather than restarting it
- **Severity / status:** Medium / Confirmed (static).
- **Location:** `scripts/game.gd:10408–10417`, `10784–10793`; `scripts/save_system.gd:337–363`.
- **Explanation / root cause:** Replay loads only seed/difficulty/day-night and calls `apply_match_seed`, which replaces deposits and landmarks. It does not reset buildings, units, economy, RNG/spawn counters, timers, results or issue a recorded command stream. Recorded metadata does not contain the player's input history.
- **Reproduction:** Play, spend resources and lose units, then press Replay. Compare roster/economy/time with a fresh match of the recorded seed.
- **Impact:** The action cannot reproduce the previous battle or even guarantee a fresh same-seed start; active workers can retain references to replaced deposits.
- **Recommended correction:** Specify same-seed restart versus input replay, reset the entire match accordingly, and record deterministic input/configuration if actual replay is required.
- **Related systems:** Seed generation, save metadata, input logging, deterministic simulation, entity references.
- **Regression test:** Compare fresh seeded startup digests with replay startup after an arbitrarily progressed battle; for actual replay verify the full command stream and final digest.

### PVP-023 — Language toggle leaves much of the HUD and settings in English
- **Severity / status:** Low / Confirmed (static).
- **Location:** `scripts/i18n.gd:4–9`, `191–203`; `scripts/game.gd:5003–5014`, `5093–5096`, `10466–10480`, `10506–10529`.
- **Explanation / root cause:** The translation layer explicitly limits itself to migrated strings; the top-bar recruitment labels, help strip, controller selector and other legacy UI strings remain hard-coded. `refresh_phase13_texts()` refreshes selected controls, not the whole interface.
- **Reproduction:** Toggle to Arabic and inspect the worker/scout buttons, controller settings and non-migrated action labels.
- **Impact:** A language toggle gives a mixed-language interface, reducing comprehension for Arabic users.
- **Recommended correction:** Move remaining user-facing strings into the translation registry and refresh/rebuild every open UI surface on language changes.
- **Related systems:** HUD, settings, contextual action panels, alert text, Arabic layout.
- **Regression test:** Open each HUD/settings/action surface in both languages; assert all user-facing labels are translated and still fit their controls.

### PVP-024 — Phone-sized HUD usability and safe-area behavior are unverified
- **Severity / status:** Low / Potential Risk (device rendering unverified).
- **Location:** `project.godot:13–18`; `export_presets.cfg:26–72`; `scripts/game.gd:4980–5075`, `5099+`; `tests/test_drag_select_toggle.gd:3–17`.
- **Explanation / root cause:** The game uses a fixed 1280×720 canvas-items layout and a dense top bar with several 32–98×34-pixel controls and small 9–12-pixel labels. Android export enables immersive mode and small-screen support, but no safe-area adaptation or physical-device layout test was found. Existing touch coverage synthesizes input in the default test viewport; it does not establish handset scaling, notch insets, or simultaneous touch behavior on devices.
- **Reproduction:** Export to representative narrow Android devices and use landscape/portrait, safe-area cutouts, and touch interactions at the intended UI scale.
- **Impact:** Controls may become difficult to read or accurately target, or be obscured at supported screen sizes. This is not established as a runtime failure by source inspection.
- **Recommended correction:** Validate the product's supported orientation and minimum viewport/DPI, then adapt HUD layout, safe insets, and touch targets to that supported device matrix.
- **Related systems:** Canvas scaling, HUD layout, touch input, minimap, Android export.
- **Regression test:** Add a documented device/viewport matrix for layout bounds, target sizes, safe areas and the main touch gestures; retain physical-device checks for behavior not represented by viewport tests.

## 7. UI and Mobile Findings

### Confirmed

- **PVP-023:** The English/Arabic toggle only migrates selected interface text. Recruitment controls, the help strip, controller settings and legacy contextual labels retain English literals. `test_drag_select_toggle.gd` checks the drag-toggle label's language behavior, not full-HUD translation.
- `create_hud()` builds a compact top bar, help strip, command panels, minimap and contextual controls in code. Several buttons use fixed pixel minimum dimensions and small font overrides. Layout clipping at desktop sizes was not established in static inspection.

### Potential risk / validation gap

- **PVP-024:** Android is configured as an export target with immersive mode and small-screen support, but device-specific safe-area and touch-target behavior is unverified. The touch regression suite covers synthetic mouse/touch gesture paths, targeting modes and HUD zones; it does not prove behavior on physical devices, different DPI settings, cutouts, or multitouch.
- Input handling centralizes mouse and touch paths in `game.gd`; minimap input is handled separately in `minimap.gd`. Client authority defects involving touch/resource/rally paths are recorded in PVP-002 and PVP-010.
- English/Arabic translation is partial rather than a complete localization pass. Arabic layout direction, text expansion, font coverage and visual fit remain unverified.

No runtime rendering or mobile-device test was performed because Godot and physical test devices were unavailable.

## 8. Performance and Stability

### Existing safeguards

- `fog_of_war.gd` batches its grid into a reusable mesh, checks visibility at 0.3-second intervals and avoids rebuilding unchanged meshes. Its default grid is 40×40; the game supplies its actual 120×120 grid in `game.gd:885`. `tests/test_fog_performance.gd` covers team independence, mesh invalidation and a 120-unit update budget.
- `unit.gd` contains spatial-neighbor movement/separation logic; comments describe extracting neighbor steering to avoid the previous whole-roster scan. Projectile nodes and audio players are pooled. `AlertCenter` explicitly bounds toast nodes to four.
- `test_performance_benchmark_1000.gd` measures fixed-step simulation for two 500-unit groups with average and p95 wall-clock budgets. `sanity_monitor.gd` checks invalid/freed references, dead/stuck units, non-finite values, population/resources, and node growth during test runs.
- Determinism and balance tooling exists: a fixed-step fingerprint with checked-in baselines, a seeded Monte Carlo formation matrix, and a skirmish helper. Their measured output is not evidence of current runtime performance because none was run in this audit.

### Remaining risks

- Main-thread gameplay, scene-tree processing, fog/minimap rendering, and network snapshots are not represented together by the headless 1,000-unit benchmark. Web/mobile GPU and frame pacing are also outside its evidence.
- The debug auto-match can raise `Engine.time_scale` to 5×/10× and `Engine.max_physics_steps_per_frame` to 64; normal completion restores defaults, but interruption/scene lifecycle behavior was not exercised here.
- PVP-004 may pass non-unit entities to unit-only operations; PVP-019 permits child simulations to continue after the main game loop returns on match end. Both have stability implications beyond their direct gameplay symptoms.
- No current measured regression, leak, or frame-rate failure is asserted. Runtime stability remains unverified in this environment.

## 9. Existing Test Results

**Execution status:** No Godot test, project import, export, network session, or benchmark was run. Neither `godot` nor `godot4` is available on PATH. The results below describe repository test wiring and source inspection, not passes.

**Static inventory and CI wiring:** 83 `tests/test_*.gd` files are present, plus `tests/balance_sim.gd` and `tests/fingerprint_baseline.json`. A read-only comparison found exactly one generated workflow step for each of the 83 test files. `modifier-manager-tests.yml` installs Godot 4.3, imports the project and runs each test; `enemy-ai-tests.yml` runs six overlapping enemy/debug tests with timeouts; `deploy.yml` imports, runs ten tactic-focused scripts, exports Web and deploys Pages on `main`. Workflow run status was not inspected.

**Tests inspected in detail:** resource/general/role foundations; blacksmith modifiers; PvP equal starts and team controller parity; client authority/feedback; replication completeness; drag-select/touch behavior; minimap; tactic-button layout; power-bar/alerts; fog performance; 1,000-unit benchmark; debug mode; behavioral fingerprint. The broader test directory also contains combat, economy, tactics, enemy parity, formations, buildings, LAN commands/replication/fog, determinism, chaos, Monte Carlo smoke, and bot-vs-bot suites (inventory-level review where not named above).

**Operational caution from source:** `tools/fingerprint_runner.gd` defaults to baseline-generation mode, which writes `tests/fingerprint_baseline.json`; `tools/monte_carlo_balance.gd` writes `tools/monte_carlo_matrix.csv`. Neither was invoked. The CI fingerprint test uses the read-only test harness and checked-in baseline.

### Coverage ledger

| Area | Static review performed | Evidence limit |
|---|---|---|
| Production inventory | All 56 `scripts/**/*.gd` files inventoried (22,818 lines). | File inventory is not a claim that every line or reachable path was verified. |
| Core integration | Traced `game.gd`, `unit.gd`, `building.gd`, `net/net_session.gd`, `net/net_globals.gd`, and `save_system.gd` across input, authority, economy, combat, replication, persistence and lifecycle. | Focused control/data-flow inspection; Godot parsing and execution unavailable. |
| Tactics and formations | Reviewed definitions, requirement validation, modifiers, manager/leadership, formation layouts, pincer/volley/shield helpers, detector modules and their game-loop integration. | Simultaneous team behavior was traced statically, not simulated. |
| AI and diagnostics | Reviewed `enemy_ai.gd`, `enemy_orders.gd`, `player_bot.gd`, `debug_mode.gd`, `sanity_monitor.gd`, and battle-flow monitoring. | No AI balance, soak, determinism or runtime diagnostic results were produced. |
| Presentation and world services | Reviewed fog/minimap, overlays, terrain, projectiles/oil, resource nodes/landmarks, audio, alerts, power bar, localization, and soldier/general data and managers. | No visual, audio, input-device or resource-import validation. |
| Tests | Inventoried all 84 test/support GDScripts; inspected the focused suites named above and tests cited in individual findings. Checked all 83 test scripts against workflow invocations. | Remaining suites received inventory/wiring review; not every test body was reviewed. No tests were executed. |
| Tools and CI | Reviewed all four tooling GDScripts, the Python workflow generator, and all three workflows; identified baseline/CSV output paths. | Existing CSV/baseline artifacts are historical fixtures, not current measured results. No CI runs were inspected or triggered. |
| Scenes/configuration/resources | Inspected all four scenes, `project.godot`, Web/Android export presets, and the 14 soldier/eight general definition resources. | Static structure and IDs only; no export or device validation. |

Read-only consistency checks verified the inventory totals, sequential section/finding IDs, workflow test coverage, branch/commit, and tracked-content digest. These checks are distinct from Godot test results.

### Recoverable inspection evidence

The retained conversation contains direct tool-result excerpts for the following files. A listed excerpt establishes inspection of that content, not a complete line-by-line review of the entire file:

- **Gameplay and authority:** `scripts/game.gd` (including landmark income, tactic processing, HUD/menu integration, orders, the main frame loop and network replication integration), `scripts/net/net_session.gd` (session setup, command ownership and reception, visibility filtering, spawn/state/economy schemas and client reception), and `scripts/projectile.gd`. This recovery also directly reread general recruitment/Hall UI (`game.gd:5967–6091`), Market pricing/exchange (`game.gd:10000–10069`), and ownership/command/ID-map code (`net_session.gd:315–449`). These reads substantiate examples PVP-001, PVP-003 and PVP-004 without relying solely on recovered report prose.
- **Tactics and supporting services:** `scripts/ambush_cover.gd`, `bait_flank_hammer.gd`, `breach_storm.gd`, `citadel_bastion.gd`, `deep_raid.gd`, `double_front_pressure.gd`, `fighting_retreat.gd`, `heavy_lancers.gd`, `last_stand.gd`, `siege_escort.gd`, `tower_support.gd`, `unbreakable_phalanx.gd`, `vanguard_perimeter_hold.gd`, `formation_layouts.gd`, `pincer_flank_formation.gd`, `pincer_flank_monitor.gd`, `shielded_advance_formation.gd`, `volley_focus_formation.gd`, `tactic_definitions.gd`, `tactic_requirement_validator.gd`, `tactic_manager.gd`, `modifier_manager.gd`, `general_manager.gd`, and `general_leadership.gd`.
- **World and presentation:** `scripts/defend_zone_overlay.gd`, `formation_overlay.gd`, `patrol_route_overlay.gd`, `pincer_attack_area.gd`, `pincer_attack_area_overlay.gd`, `selection_overlay.gd`, `volley_focus_area_overlay.gd`, `terrain_chunk.gd`, `net/net_globals.gd`, `resource_node.gd`, `landmark.gd`, `oil_pool.gd`, `fog_of_war.gd`, `minimap.gd`, `audio_manager.gd`, `alert_center.gd`, `battle_flow_monitor.gd`, and `power_bar.gd`; a shell read also printed the soldier/general `.tres` definitions.
- **Test source:** direct reads/excerpts survive for `tests/test_debug_mode.gd`, `test_blacksmith_modifier_integration.gd`, `test_general_foundation.gd`, `test_soldier_role_ids.gd`, `test_behavioral_fingerprint.gd`, and `test_formation_layouts.gd`; a retained content search also shows the Ruin assertions in `test_landmarks.gd` and layout assertions in `test_map_expansion.gd`. None of these scripts was executed.
- **Configuration and workflows:** direct reads survive for `project.godot`, `export_presets.cfg`, and `.github/workflows/deploy.yml`; retained Python output independently enumerates all three workflows and checks that `modifier-manager-tests.yml` invokes each of the 83 test scripts exactly once.

The earlier checkpoint summary and recovered coverage ledger additionally record inspection of `unit.gd`, `building.gd`, `save_system.gd`, `enemy_ai.gd`, `enemy_orders.gd`, `player_bot.gd`, `debug_mode.gd`, `sanity_monitor.gd`, the other focused tests described above, all four scenes, the four tooling GDScripts and the Python workflow generator. The complete original raw reads for those items are not all retained in the visible record. Their earlier scope is recoverable from those records and the saved findings, but this recovery does not claim to have reread every such file or every test body. Source locations and reasoning for the recovered findings remain recorded individually in Sections 3–6.

### Commands actually executed and tests not executed

The retained tool outputs establish the following read-only commands/checks from the previous audit, rather than inferred executions:

| Command or operation | Observed result |
|---|---|
| Dedicated file reads, glob inventories and content searches; Python source excerpt printing with `Path.read_text()` | Source/configuration/test contents and file inventories were returned. These operations did not execute game or test code. |
| `git status --short` and `git status --porcelain --untracked-files=all` | Only `?? PVP_FULL_TECHNICAL_AUDIT.md` was reported. |
| `git diff --exit-code -- . ':!PVP_FULL_TECHNICAL_AUDIT.md'`, `git diff --quiet`, and `git diff --cached --quiet` | No tracked working-tree or staged changes were found. |
| `git branch --show-current` and `git rev-parse HEAD` | Branch `pvp`; commit `b86adeb52e7b328870514788de0bc9ca37fbe23f`. |
| Python `shutil.which()` for `godot` and `godot4` | Both returned `None`; neither executable was available on PATH. |
| Python path/line inventory and workflow regex comparison | 56 production, 84 test/support and four tooling GDScripts; exactly one workflow invocation per each of 83 test scripts. Workflow script invocation counts: 83, six and ten. |
| `git ls-files -z` plus Python SHA-256 over sorted `path + NUL + file bytes + NUL`, excluding this report | Digest matched the baseline `7e3c25764ad29b61bfd88b6515a4b01ac0960f1389d31a2b6d7629e4d86ba736`. |
| Python assertions over the report and repository | All 12 numbered sections, sequential PVP-001–024 IDs, required finding fields, cited source path/line bounds, severity totals, sole-untracked-file status and baseline branch/commit were checked successfully. |

During recovery, the report was read from the absolute requested path; source excerpts and the test inventory above were reread; Git status, branch/commit, PATH availability and the baseline digest were checked again. After the recovery text was written, the final checks read the report back, counted its finding blocks by severity, measured its exact byte size, checked its structure, and checked repository integrity again.

**Executed engine tests: zero.** No Godot parsing/import, unit/integration suite, headless benchmark, fingerprint run, Monte Carlo simulation, export, live LAN match, browser or physical-device validation was executed. Commands shown inside test comments, workflow files or proposed regression steps are not execution evidence. No CI workflow was triggered or its run history inspected. Python checks passing establishes report/repository consistency only.

## 10. Missing Regression Tests

The focused suites give substantial coverage of isolated mechanics and several PvP repair areas. The following cases remain absent or are not demonstrated by the inspected tests; the proposals already attached to PVP-001–024 give the per-finding assertions.

1. **Authoritative end-to-end client UI coverage:** real client buttons and touch paths for general recruitment, resource harvesting, market trades, recall/motivation, Healing Center release, blacksmith path selection, rally points, and building/wall previews, including arbitrary host selection state. This addresses PVP-001–007 and PVP-010/PVP-020.
2. **Malformed/hostile command coverage:** non-unit/dead/duplicate entity IDs, unknown resource keys, missing/foreign/unfinished Market IDs, invalid amounts, oversized arrays and commands issued after match end; assert rejection without mutation or script errors. This addresses PVP-003/004/019.
3. **Full two-team simulation parity:** independent concurrent pincer/tactic states while HUD refreshes occur; automatic tactics with AI disabled; sustained Volley Focus against hostile structures; per-team phalanx/retreat/escort cleanup; and multiple simultaneous Ruins. Existing tactical separation tests cover state isolation helpers, not all firing/cleanup/economic outcomes.
4. **Multiplayer lifecycle and presentation:** restart from either peer, coordinated restart/reconnect, old-generation packets, clock/pause/speed configuration, wall rotation, resource depletion, roster lifecycle and match-end snapshots. Existing replication tests do not establish every lifecycle transition.
5. **Persistence/replay state round trips:** upgraded Town Centers, wall/gate rotation, objectives, per-team fog, day/night, construction/upgrade progress, bridges, rally points, training queues and pending tactic state; compare fresh-world and in-place loads.
6. **Localization/mobile acceptance:** full interface coverage in English and Arabic; physical device or representative viewport checks for Arabic direction/text expansion, safe areas, control bounds/touch target sizes, and concurrent touch. Current automated tests cover only selected labels and gesture logic.
7. **Integrated performance checks:** measure rendering, networking, fog, minimap, projectiles and HUD together at representative Web/mobile resolutions and unit counts. Existing tests isolate fog and headless simulation.

These are proposed test gaps based on source inspection, not failed existing test results.

## 11. Cross-System Dependencies

| Boundary | Shared state / contract | Audit impact |
|---|---|---|
| `NetSession` ↔ `game.gd` | Roles, team registry, command dictionaries, net IDs, snapshots and local perspective | Request validation and host/client UI state must not be conflated (PVP-001–007, PVP-010, PVP-017–020). |
| Game input/HUD ↔ simulation | Selection, placement modes, rally targeting, `_tactical_team`, `selected_building` and refresh callbacks | Input-specific authority gaps and view-state leakage (PVP-002, PVP-005/006, PVP-010, PVP-013, PVP-020). |
| Team rosters ↔ tactic/formation managers | Team-keyed active tactics alongside legacy shared arrays and temporary modifiers | Per-team parity requires both registry state and movement/lifecycle state (PVP-009, PVP-013–016). |
| Units ↔ buildings/resources/economy | Worker assignments, cargo, production, upgrades, resource depletion and team ledgers | Save/load and replicated snapshots must preserve references and ownership (PVP-003, PVP-005–007, PVP-021/022). |
| Fog ↔ replication/minimap | Team-specific explored/visible arrays, visibility-filtered enemies/resources and client perspective | Fog privacy and UI presentation depend on each roster and clock/config source; covered in network fog/replication suites but not all restarts (PVP-017/018). |
| Match lifecycle ↔ child nodes/network | `match_over`, child `_process`, command reception, snapshot scheduling and reload | Main-loop termination does not automatically terminate children or network authority (PVP-018/019). |
| Save/replay ↔ procedural map and transient systems | Seed, resource deposits, landmarks, RNG, unit/building references, orders and timers | Replacing map resources without rebuilding the whole match produces cross-system stale state (PVP-021/022). |
| Language/UI ↔ controls/layout | Static registry, hard-coded labels, fixed dimensions and Arabic text direction | Partial migration plus platform-specific fit (PVP-023/024). |
| CI/tools ↔ repository state | Workflow generation, fingerprint baseline, Monte Carlo CSV and export output | Some utilities write checked-in or build outputs; avoid invoking without an explicit output plan. |

Highest leverage correction is to make simulation commands explicit, validated data operations with `team_id`/entity IDs, then have UI and replication consume accepted authoritative state. This also reduces dependence on mutable selection, perspective, and presentation state.

## 12. Prioritized Correction Plan

No corrections are implemented as part of this audit. Recommended sequence:

### P0 — Protect authoritative state and session integrity

1. **PVP-003 and PVP-004:** Validate every remote request at the host boundary: type-specific owned entities, live ownership, known operations/resource keys, bounded values and selection size. Reject malformed requests before entering mutable command context; restore context on all paths.
2. **PVP-019:** Add a terminal match/session transition that freezes all gameplay child processing and rejects every simulation-changing RPC while keeping result/session UI available.
3. **PVP-013:** Remove simulation mutation from HUD refresh and replace mutable implicit tactical-team selection with explicit team arguments.
4. **PVP-001:** Route general recruitment through host authority and replicate GeneralManager lifecycle state.

### P1 — Restore PvP command and team parity

1. **PVP-002, PVP-005–007, PVP-009, PVP-010, PVP-020:** Route all client UI actions through typed host commands and keep UI/preview state local to the issuing peer.
2. **PVP-014–016:** Isolate tactic lifecycle state by team, run automatic battlefield evaluators for both human teams, and correct the active/pending queue iteration.
3. **PVP-017/018:** Restrict offline controls during LAN play and define coordinated restart plus session-generation/resnapshot semantics.
4. **PVP-012:** Include authoritative building orientation in spawn and update replication.

### P2 — Correct gameplay, persistence and match reproducibility

1. **PVP-008 and PVP-011:** Fix multi-Ruin income selection and apply bridge/trench rules symmetrically by team.
2. **PVP-021/022:** Specify persistence versus transient state, implement complete versioned save/load reconstruction, and define replay as either a clean same-seed restart or recorded-input playback.
3. Add the regression cases in Section 10 before merging each relevant change; do not treat source-level fixes as validated until Godot 4.3 CI and the relevant LAN suite pass.

### P3 — Improve usability and platform evidence

1. **PVP-023:** Complete translation migration and validate full surfaces in both supported languages.
2. **PVP-024:** Establish supported mobile orientations/viewports, safe-area behavior and touch-target requirements; add viewport/device coverage.
3. Extend integrated render/network performance validation beyond the existing headless/fog-isolated budgets.

### Completion and integrity checklist

- The report contains all 12 required sections and findings PVP-001–024. Severity ordering is a prioritization, not evidence of runtime reproduction.
- Godot parsing, tests, export, live multiplayer and device behavior remain unverified because the engine is absent from PATH.
- Final integrity check: baseline tracked-content SHA-256 excluding this report still matches `7e3c25764ad29b61bfd88b6515a4b01ac0960f1389d31a2b6d7629e4d86ba736`; tracked diff is empty; Git reports only this report as untracked. Final path and size are recorded in the completion response.
