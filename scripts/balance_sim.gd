extends SceneTree

# D4 (phase 13): the automated balance simulator - a CLI batch runner over full
# bot-vs-bot matches. NOT part of the CI suite (the workflow lists its tests
# explicitly); run it locally with scripts/run_balance_sim.sh. Each match is a
# fresh scene with its own seed, exactly like the matrix step; the A1 match-end
# hook makes a fallen Town Center a natural, recorded end of match.
#
# Environment knobs:
#   BAL_MATCHES     how many matches to run (default 8)
#   BAL_SEED_BASE   first seed, subsequent seeds are base+index (default 90000)
#   BAL_MAX_SECONDS sim-time cap per match (default 600)
#
# Output: a summary table on stdout plus user://balance_report.csv
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tests/balance_sim.gd

const FIXED_FPS := 60.0
const TIME_SCALE := 10.0
const SIM_SECONDS_PER_FRAME := TIME_SCALE / FIXED_FPS
const BOT_EVERY := 5.0
const SANITY_EVERY := 2.0
const MAX_WALL_MS_PER_MATCH := 240000

func _initialize() -> void:
        var match_count := int(OS.get_environment("BAL_MATCHES")) if OS.get_environment("BAL_MATCHES") != "" else 8
        var seed_base := int(OS.get_environment("BAL_SEED_BASE")) if OS.get_environment("BAL_SEED_BASE") != "" else 90000
        var max_seconds := float(OS.get_environment("BAL_MAX_SECONDS")) if OS.get_environment("BAL_MAX_SECONDS") != "" else 600.0
        var rows: Array = []
        for index in range(match_count):
                var seed_value := seed_base + index
                var row := await run_match(index, seed_value, max_seconds)
                rows.append(row)
                print("  match %d seed %d -> %s (%.0fs sim, P b=%d s=%d | E b=%d s=%d | violations=%d)" % [
                        index, seed_value, row["result"], row["sim_seconds"],
                        row["player_buildings"], row["player_soldiers"],
                        row["enemy_buildings"], row["enemy_soldiers"], row["violations"]])
        _write_csv(rows)
        var player_wins := 0
        var enemy_wins := 0
        var draws := 0
        for row in rows:
                if row["result"].begins_with("victory"): player_wins += 1
                elif row["result"].begins_with("defeat"): enemy_wins += 1
                else: draws += 1
        print("BALANCE SUMMARY: matches=%d player_wins=%d enemy_wins=%d unfinished=%d" % [match_count, player_wins, enemy_wins, draws])
        print("CSV written to user://balance_report.csv")
        quit(0)

func run_match(index: int, seed_value: int, max_sim_seconds: float) -> Dictionary:
        seed(seed_value)
        var game: Node = load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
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
        var violations: int = 0
        var result := "time limit reached"
        while true:
                await process_frame
                sim_time += SIM_SECONDS_PER_FRAME
                if Time.get_ticks_msec() - wall_start > MAX_WALL_MS_PER_MATCH:
                        result = "wall-clock timeout"
                        break
                if sim_time >= next_sanity:
                        violations += monitor.step(game, next_sanity).size()
                        next_sanity += SANITY_EVERY
                if sim_time >= next_bot:
                        bot.step(game, BOT_EVERY)
                        next_bot += BOT_EVERY
                if game.match_over:
                        result = "victory (enemy TC destroyed)" if game.match_result == "victory" else "defeat (player TC destroyed)"
                        break
                var player_alive := false
                for b in game.buildings:
                        if is_instance_valid(b) and b.health > 0: player_alive = true; break
                for u in game.units:
                        if is_instance_valid(u) and u.team == 0 and u.health > 0: player_alive = true; break
                var enemy_alive := false
                for b in game.enemy_buildings:
                        if is_instance_valid(b) and b.health > 0: enemy_alive = true; break
                for u in game.units:
                        if is_instance_valid(u) and u.team == 1 and u.health > 0: enemy_alive = true; break
                if not player_alive:
                        result = "defeat (player eliminated)"; break
                if not enemy_alive:
                        result = "victory (enemy eliminated)"; break
                if sim_time >= max_sim_seconds:
                        result = "time limit reached"; break
        var match_archetype := str(game.enemy_archetype)
        var player_buildings := 0
        var player_soldiers := 0
        var enemy_buildings := 0
        var enemy_soldiers := 0
        for b in game.buildings:
                if is_instance_valid(b) and b.health > 0: player_buildings += 1
        for b in game.enemy_buildings:
                if is_instance_valid(b) and b.health > 0: enemy_buildings += 1
        for u in game.units:
                if not is_instance_valid(u) or u.health <= 0: continue
                if u.team == 0:
                        if u.soldier_data != null: player_soldiers += 1
                else:
                        if u.soldier_data != null: enemy_soldiers += 1
        game.queue_free()
        await process_frame
        return {
                "index": index, "seed": seed_value, "result": result,
                "sim_seconds": snappedf(sim_time, 0.1),
                "archetype": match_archetype,
                "player_buildings": player_buildings, "player_soldiers": player_soldiers,
                "enemy_buildings": enemy_buildings, "enemy_soldiers": enemy_soldiers,
                "violations": violations
        }

func _write_csv(rows: Array) -> void:
        var file := FileAccess.open("user://balance_report.csv", FileAccess.WRITE)
        if file == null:
                print("CSV open failed")
                return
        file.store_line("index,seed,result,sim_seconds,archetype,player_buildings,player_soldiers,enemy_buildings,enemy_soldiers,violations")
        for row in rows:
                file.store_line("%d,%d,%s,%.1f,%s,%d,%d,%d,%d,%d" % [
                        row["index"], row["seed"], row["result"], row["sim_seconds"], row["archetype"],
                        row["player_buildings"], row["player_soldiers"],
                        row["enemy_buildings"], row["enemy_soldiers"], row["violations"]])
        file.close()
