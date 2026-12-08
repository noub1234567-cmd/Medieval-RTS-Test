extends SceneTree

# Debug Mode UI test (Phase 2 of the automated bug-hunting system).
#
# Verifies the in-game debug panel end to end, headless:
#   1. the autoload node builds its UI and finds the running game scene on its own;
#   2. the speed buttons really change Engine.time_scale;
#   3. Start runs a real bot-vs-bot auto match: the player bot builds and trains,
#      the sanity monitor sweeps without violations and the panel labels update;
#   4. Stop restores Engine.time_scale to 1.0 and re-enables Start;
#   5. finishing a match emits match_ended with the result text.
#
# MUST be run with: godot --headless --path . --fixed-fps 60 --script tests/test_debug_mode.gd

const DEBUG_MODE_SCRIPT := "res://scripts/debug_mode.gd"
const MAIN_SCENE := "res://scenes/main.tscn"
const TARGET_SIM_SECONDS := 62.0   # first build attempts land at 20/40/60 sim-seconds
const MAX_FRAMES := 1500           # safety net; ~380 frames are needed at fixed-fps 60
const SEED_VALUE := 2024

var failures := 0

func check(condition: bool, message: String) -> void:
        if condition:
                print("  OK: " + message)
        else:
                failures += 1
                push_error("DEBUG MODE TEST FAILURE: " + message)

func _initialize() -> void:
        seed(SEED_VALUE)
        var game: Node = load(MAIN_SCENE).instantiate()
        root.add_child(game)
        await process_frame
        await process_frame

        var dbg: Node = load(DEBUG_MODE_SCRIPT).new()
        root.add_child(dbg)
        await process_frame
        await process_frame

        print("DEBUG MODE TEST")

        # 1) UI was built and the game scene was found automatically.
        check(dbg.debug_button != null, "Debug button exists")
        check(dbg.panel != null, "Debug panel exists")
        check(not dbg.panel.visible, "panel is hidden until the Debug button is toggled")
        check(dbg._game == game, "debug mode found the game scene automatically")

        # 2) Speed control really drives Engine.time_scale.
        dbg.set_speed(10.0)
        check(Engine.time_scale == 10.0, "set_speed(10) sets Engine.time_scale to 10")
        check(dbg._speed_buttons[2].button_pressed, "x10 speed button becomes the active one")
        dbg._on_debug_toggled(true)
        check(dbg.panel.visible, "panel opens via the Debug toggle")
        check(dbg.start_button.disabled == false, "Start enabled while idle")

        # 3) Start runs a real auto match at the selected speed.
        if not dbg.start_match():
                push_error("DEBUG MODE TEST FAILURE: start_match returned false on a live game scene")
                print("DEBUG MODE TEST: FAIL")
                quit(1)
                return
        check(dbg.is_running(), "auto match is running")
        check(dbg.start_button.disabled and not dbg.stop_button.disabled, "Start/Stop buttons follow the running state")
        check(Engine.time_scale == 10.0, "match keeps the selected x10 speed")

        var frames := 0
        while dbg.sim_time < TARGET_SIM_SECONDS and frames < MAX_FRAMES:
                await process_frame
                frames += 1
        check(dbg.sim_time >= TARGET_SIM_SECONDS, "simulation advanced to %.0f sim-seconds (%d frames)" % [dbg.sim_time, frames])
        check(dbg._bot != null, "player bot instance exists")
        check(dbg._bot.buildings_built >= 1, "player bot built at least one building (%d so far)" % dbg._bot.buildings_built)
        check(dbg._side_stats(0)["workers"] >= 1, "player side has trained workers")
        check(dbg._alive_side(1), "enemy side is alive and playing")
        check(dbg.violation_count == 0, "no sanity violations in a short healthy run (%d)" % dbg.violation_count)
        check(dbg.status_label.text != "", "status label shows live text")
        check(dbg.warnings_header.text.begins_with("Warnings:"), "warnings header present")
        check(dbg.stats_label.text.contains("player:"), "stats label shows side stats")

        # 4) Stopping restores real-time speed and the buttons.
        dbg.set_speed(1.0)
        check(Engine.time_scale == 1.0, "set_speed(1) restores normal speed")
        dbg.stop_match()
        check(not dbg.is_running(), "stop_match halts the auto match")
        check(Engine.time_scale == 1.0, "time scale restored after stop")
        check(dbg.start_button.disabled == false, "Start re-enabled after stop")

        # 5) Match-end path emits match_ended with the result.
        var ended_results: Array = []
        dbg.match_ended.connect(func(result: String) -> void: ended_results.append(result))
        check(dbg.start_match(), "second start on the same scene works")
        dbg._finish("test-finish")
        check(not dbg.is_running(), "finish halts the auto match")
        check(ended_results.size() == 1 and ended_results[0] == "test-finish", "match_ended signal carries the result")
        check(dbg.result_text == "test-finish", "result text is kept for the panel")
        check(Engine.time_scale == 1.0, "time scale restored after finish")

        if failures > 0:
                print("DEBUG MODE TEST: FAIL (%d checks)" % failures)
                quit(1)
                return
        print("DEBUG MODE TEST: PASS")
        quit(0)
