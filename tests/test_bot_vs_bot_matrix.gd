extends SceneTree

# Bot vs Bot matrix test — Phase 3 of the automated bug-hunting system.
#
# Runs five INDEPENDENT full matches inside one CI step: every match gets a fresh
# game scene, its own fixed RNG seed and its own match length, so different seeds
# explore different battle paths while everything stays reproducible. Team 0 is
# driven by scripts/player_bot.gd, team 1 by scripts/enemy_ai.gd through the game
# itself; scripts/sanity_monitor.gd sweeps every simulated second. Acceleration is
# identical to the single-match soak test: --fixed-fps 60 plus Engine.time_scale=10.
#
# The step FAILS (exit code 1) if ANY match records a sanity violation, fails a
# per-match liveness gate (the bots must build, train and the enemy must fight) or
# if no match in the whole matrix ever exercised the player attack path. A
# wall-clock timeout per match is recorded as a result, not a failure, so a slow
# CI machine never turns this red on its own; script errors in the log are caught
# by the workflow step's grep, same as the soak test. A collapsed economy (all
# workers/soldiers dead when the time limit ends the match) is a legitimate battle
# outcome, so it is printed as an OBSERVATION, not a failure.
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tests/test_bot_vs_bot_matrix.gd

const FIXED_FPS := 60.0                 # must match the --fixed-fps CLI argument
const TIME_SCALE := 10.0
const SIM_SECONDS_PER_FRAME := TIME_SCALE / FIXED_FPS
const SANITY_EVERY := 1.0               # sim seconds between sanity sweeps
const BOT_EVERY := 5.0                  # sim seconds between player-bot ticks
const MAX_WALL_MS_PER_MATCH := 240000   # per-match real-time safety net (4 minutes)
const MAX_VIOLATIONS_PER_MATCH := 300
const PLAYER_TEAM := 0
const ENEMY_TEAM := 1

# Five independent matches: [seed, max_sim_seconds]. Different seeds explore
# different battle paths; varied lengths keep the step fast while still covering
# early-game, mid-game and full-length runs.
const MATCH_PLAN := [
        [1337, 900.0],
        [2024, 300.0],
        [42, 600.0],
        [777, 450.0],
        [31415, 900.0],
]

func alive_side(game: Node, team: int) -> bool:
        var buildings: Array = game.buildings if team == PLAYER_TEAM else game.enemy_buildings
        for b in buildings:
                if is_instance_valid(b) and b.health > 0: return true
        for u in game.units:
                if is_instance_valid(u) and u.team == team and u.health > 0: return true
        return false

func side_stats(game: Node, team: int) -> Dictionary:
        var buildings: Array = game.buildings if team == PLAYER_TEAM else game.enemy_buildings
        var stats := {"buildings": 0, "workers": 0, "soldiers": 0}
        for b in buildings:
                if is_instance_valid(b) and b.health > 0: stats["buildings"] += 1
        for u in game.units:
                if is_instance_valid(u) and u.team == team and u.health > 0:
                        if u.soldier_data == null: stats["workers"] += 1
                        else: stats["soldiers"] += 1
        return stats

# One full self-playing match on a fresh scene; returns its report.
func run_match(index: int, seed_value: int, max_sim_seconds: float) -> Dictionary:
        seed(seed_value)
        var game: Node = load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        # Phase 13: the seed also drives the map layout + enemy archetype.
        game.match_seed = seed_value
        await process_frame
        await process_frame
        game.enemy_enabled = true
        game.player_auto_attack = true
        var bot: RefCounted = load("res://scripts/player_bot.gd").new()
        var monitor: RefCounted = load("res://scripts/sanity_monitor.gd").new()

        var wall_start: int = Time.get_ticks_msec()
        var sim_time := 0.0
        var next_sanity := SANITY_EVERY
        var next_bot := BOT_EVERY
        var violations: Array = []
        var result := ""

        while true:
                await process_frame
                sim_time += SIM_SECONDS_PER_FRAME
                if Time.get_ticks_msec() - wall_start > MAX_WALL_MS_PER_MATCH:
                        result = "wall-clock timeout (match ran out of its real-time budget)"
                        break
                if sim_time >= next_sanity:
                        for v in monitor.step(game, next_sanity):
                                violations.append(v)
                                print("  VIOLATION (match %d seed %d) @ %.0fs: %s" % [index, seed_value, next_sanity, v])
                        next_sanity += SANITY_EVERY
                if violations.size() >= MAX_VIOLATIONS_PER_MATCH:
                        result = "sanity violations exceeded the limit (%d) - match aborted" % violations.size()
                        break
                if sim_time >= next_bot:
                        bot.step(game, BOT_EVERY)
                        next_bot += BOT_EVERY
                if game.match_over:
                        # Phase 13 (A1): the Town Center fell - the match ended
                        # inside the game itself with a recorded result.
                        result = "victory via Town Center destruction" if game.match_result == "victory" else "defeat via Town Center destruction"
                        break
                if not alive_side(game, PLAYER_TEAM):
                        result = "enemy wins (player eliminated)"
                        break
                if not alive_side(game, ENEMY_TEAM):
                        result = "player bot wins (enemy eliminated)"
                        break
                if sim_time >= max_sim_seconds:
                        result = "time limit reached"
                        break

        var wall_seconds: float = float(Time.get_ticks_msec() - wall_start) / 1000.0
        var player_stats := side_stats(game, PLAYER_TEAM)
        var enemy_stats := side_stats(game, ENEMY_TEAM)

        # --- per-match liveness: the bots must actually play (system health, not skill) ---
        var liveness: Array = []
        if bot.buildings_built < 1:
                liveness.append("player bot never built a building")
        if bot.soldiers_recruited < 1:
                liveness.append("player bot never recruited a soldier")
        if sim_time >= 120.0 and int(game.enemy_attack_level) < 1:
                liveness.append("enemy never entered the attack cycle after 120 sim-seconds")
        var collapsed: bool = result.begins_with("time limit") and int(player_stats["workers"]) == 0 and int(player_stats["soldiers"]) == 0

        var failed: bool = violations.size() > 0 or liveness.size() > 0
        print("  match %d/%d: seed=%d cap=%.0fs | result=%s | sim=%.0f wall=%.1fs | violations=%d | player %db/%dw/%ds | enemy %db/%dw/%ds | bot: %d built, %d recruited, %d attacks, enemy level %d" % [
                index, MATCH_PLAN.size(), seed_value, max_sim_seconds, result, sim_time, wall_seconds,
                violations.size(), player_stats["buildings"], player_stats["workers"], player_stats["soldiers"],
                enemy_stats["buildings"], enemy_stats["workers"], enemy_stats["soldiers"],
                bot.buildings_built, bot.soldiers_recruited, bot.attacks_launched, int(game.enemy_attack_level)])

        # Teardown before the next match: a fresh scene keeps matches independent.
        root.remove_child(game)
        game.free()
        await process_frame

        return {
                "seed": seed_value,
                "cap": max_sim_seconds,
                "result": result,
                "sim": sim_time,
                "wall": wall_seconds,
                "violations": violations.size(),
                "liveness": liveness,
                "collapsed": collapsed,
                "attacks": bot.attacks_launched,
                "failed": failed,
        }

func _initialize() -> void:
        Engine.time_scale = TIME_SCALE
        var reports: Array = []
        var failed_count := 0

        print("BOT VS BOT MATRIX: %d matches (fresh scene + fixed seed each)" % MATCH_PLAN.size())
        for i in range(MATCH_PLAN.size()):
                var plan: Array = MATCH_PLAN[i]
                var report: Dictionary = await run_match(i + 1, int(plan[0]), float(plan[1]))
                reports.append(report)
                if bool(report["failed"]):
                        failed_count += 1
                        for item in report["liveness"]:
                                print("  LIVENESS (match %d seed %d): %s" % [i + 1, int(plan[0]), item])
                if bool(report["collapsed"]):
                        print("  OBSERVATION (match %d seed %d): player economy collapsed - all workers and soldiers died before the time limit ended the match" % [i + 1, int(plan[0])])
        Engine.time_scale = 1.0

        var total_wall := 0.0
        var total_sim := 0.0
        var total_violations := 0
        var total_attacks := 0
        for r in reports:
                total_wall += float(r["wall"])
                total_sim += float(r["sim"])
                total_violations += int(r["violations"])
                total_attacks += int(r["attacks"])
        print("BOT VS BOT MATRIX REPORT")
        print("  matches=%d failed=%d | sim total=%.0fs wall total=%.1fs | violations total=%d | player attacks total=%d" % [MATCH_PLAN.size(), failed_count, total_sim, total_wall, total_violations, total_attacks])
        for r in reports:
                print("  seed %d cap %.0fs -> %s" % [int(r["seed"]), float(r["cap"]), str(r["result"])])

        if failed_count > 0:
                print("BOT VS BOT MATRIX: FAIL (%d of %d matches)" % [failed_count, MATCH_PLAN.size()])
                quit(1)
                return
        if total_attacks < 1:
                print("BOT VS BOT MATRIX: FAIL (no match ever exercised the player attack path)")
                quit(1)
                return
        print("BOT VS BOT MATRIX: PASS")
        quit(0)
