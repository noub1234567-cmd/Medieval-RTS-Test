extends Node

# Debug Mode (Phase 2 of the automated bug-hunting system).
#
# An in-game panel that makes the match play itself: team 0 is driven by
# scripts/player_bot.gd against team 1 (scripts/enemy_ai.gd, already run by the game
# itself) at x1/x5/x10 speed, while scripts/sanity_monitor.gd sweeps the game every
# simulated second and streams every violation it finds into a live warnings list —
# the same sweep the CI soak test runs, but visible while the match happens.
#
# Registered as an autoload ("DebugMode" in project.godot), so it adds one small
# "Debug" button right under the game's Pause button without touching game.gd.
# When the panel is closed and no auto match is running the node is fully passive:
# no ticks, no time_scale changes, no input capture.

signal match_ended(result: String)
signal warning_added(text: String)

const BotScript := preload("res://scripts/player_bot.gd")
const MonitorScript := preload("res://scripts/sanity_monitor.gd")

const PANEL_LAYER := 100          # above the game's HUD CanvasLayer (layer 1)
const SPEED_OPTIONS := [1.0, 5.0, 10.0]
const DEFAULT_MAX_PHYSICS_STEPS := 8
const BOOSTED_MAX_PHYSICS_STEPS := 64
const BOT_EVERY := 5.0            # sim seconds between player-bot ticks (same as the soak test)
const SANITY_EVERY := 1.0         # sim seconds between sanity sweeps
const MAX_SIM_SECONDS := 900.0    # 15 simulated minutes, same cap as the soak test
const MAX_VIOLATIONS := 300       # auto-stop threshold, same as the soak test
const MAX_SHOWN_WARNINGS := 60
const MAX_WARNING_CHARS := 68     # display length; the full text stays in the tooltip
const GAME_SCRIPT_SUFFIX := "scripts/game.gd"

var running := false
var sim_time := 0.0
var speed_scale := 1.0
var violation_count := 0
var result_text := ""

var _game: Node = null
var _bot: RefCounted = null
var _monitor: RefCounted = null
var _next_bot := 0.0
var _next_sanity := 0.0
var _status_accum := 0.0
var _pause_shown := false

var debug_layer: CanvasLayer
var debug_button: Button
var panel: PanelContainer
var start_button: Button
var stop_button: Button
var status_label: Label
var stats_label: Label
var warnings_header: Label
var warnings_list: VBoxContainer
var _speed_buttons: Array = []

func _ready() -> void:
        # Keep the panel usable while the game is paused (the game's HUD does the same).
        process_mode = Node.PROCESS_MODE_ALWAYS
        _build_ui()

# --- UI construction (all in code; no scene files) ---

func _build_ui() -> void:
        debug_layer = CanvasLayer.new()
        debug_layer.layer = PANEL_LAYER
        add_child(debug_layer)
        var overlay := Control.new()
        overlay.name = "DebugOverlay"
        overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
        overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
        debug_layer.add_child(overlay)

        # Sits directly under the game's Pause button (top-right, y 8..48), so the
        # two never overlap.
        debug_button = Button.new()
        debug_button.text = "Debug"
        debug_button.toggle_mode = true
        debug_button.focus_mode = Control.FOCUS_NONE
        debug_button.custom_minimum_size = Vector2(96, 40)
        debug_button.anchor_left = 1.0
        debug_button.anchor_right = 1.0
        debug_button.offset_left = -104.0
        debug_button.offset_right = -8.0
        # Below the redesigned selection panel (the top bar now hosts Pause).
        debug_button.offset_top = 118.0
        debug_button.offset_bottom = 152.0
        debug_button.z_index = 100
        debug_button.toggled.connect(_on_debug_toggled)
        overlay.add_child(debug_button)

        # Panel between the Debug button (y 96) and the tactic button rows that start
        # around y 542 on the right edge.
        panel = PanelContainer.new()
        panel.visible = false
        panel.anchor_left = 1.0
        panel.anchor_right = 1.0
        panel.offset_left = -448.0
        panel.offset_right = -8.0
        panel.offset_top = 104.0
        panel.offset_bottom = 536.0
        panel.z_index = 100
        overlay.add_child(panel)

        var margin := MarginContainer.new()
        margin.add_theme_constant_override("margin_left", 8)
        margin.add_theme_constant_override("margin_top", 8)
        margin.add_theme_constant_override("margin_right", 8)
        margin.add_theme_constant_override("margin_bottom", 8)
        panel.add_child(margin)

        var column := VBoxContainer.new()
        column.size_flags_vertical = Control.SIZE_EXPAND_FILL
        margin.add_child(column)

        var title := Label.new()
        title.text = "Debug: Bot vs Bot (auto play)"
        title.add_theme_font_size_override("font_size", 15)
        column.add_child(title)

        var actions := HBoxContainer.new()
        start_button = Button.new()
        start_button.text = "Start"
        start_button.custom_minimum_size = Vector2(96, 34)
        start_button.focus_mode = Control.FOCUS_NONE
        start_button.pressed.connect(_on_start_pressed)
        actions.add_child(start_button)
        stop_button = Button.new()
        stop_button.text = "Stop"
        stop_button.custom_minimum_size = Vector2(96, 34)
        stop_button.focus_mode = Control.FOCUS_NONE
        stop_button.disabled = true
        stop_button.pressed.connect(_on_stop_pressed)
        actions.add_child(stop_button)
        column.add_child(actions)

        var speed_row := HBoxContainer.new()
        var speed_caption := Label.new()
        speed_caption.text = "Speed"
        speed_caption.add_theme_font_size_override("font_size", 13)
        speed_row.add_child(speed_caption)
        var group := ButtonGroup.new()
        for i in range(SPEED_OPTIONS.size()):
                var speed_button := Button.new()
                speed_button.text = "x%s" % _speed_text(SPEED_OPTIONS[i])
                speed_button.toggle_mode = true
                speed_button.focus_mode = Control.FOCUS_NONE
                speed_button.button_group = group
                speed_button.custom_minimum_size = Vector2(56, 30)
                speed_button.pressed.connect(_on_speed_pressed.bind(i))
                speed_row.add_child(speed_button)
                _speed_buttons.append(speed_button)
        column.add_child(speed_row)

        status_label = Label.new()
        status_label.text = "Idle - press Start to let the bots play this match."
        status_label.add_theme_font_size_override("font_size", 13)
        status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        column.add_child(status_label)

        stats_label = Label.new()
        stats_label.text = "player: -\nenemy: -"
        stats_label.add_theme_font_size_override("font_size", 12)
        column.add_child(stats_label)

        warnings_header = Label.new()
        warnings_header.text = "Warnings: 0"
        warnings_header.add_theme_font_size_override("font_size", 13)
        column.add_child(warnings_header)

        var scroll := ScrollContainer.new()
        scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
        scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
        column.add_child(scroll)
        warnings_list = VBoxContainer.new()
        warnings_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        scroll.add_child(warnings_list)

        _refresh_speed_buttons()

func _speed_text(value: float) -> String:
        if is_equal_approx(value, roundf(value)): return str(int(roundf(value)))
        return str(value)

# --- Per-frame driver: sim clock, sanity sweeps, bot ticks, end conditions ---

func _process(delta: float) -> void:
        if _game == null or not is_instance_valid(_game):
                _game = _find_game()
                if _game == null: return
        if not running: return
        # The game pauses the whole SceneTree with get_tree().paused; keep the clock
        # frozen while it is so timers do not drift against the paused match.
        if get_tree().paused:
                if not _pause_shown:
                        _pause_shown = true
                        _set_status("Auto match frozen - the game is paused (press Resume).")
                return
        _pause_shown = false
        # delta already includes Engine.time_scale, so this is simulated time.
        sim_time += delta
        if sim_time >= _next_sanity:
                _next_sanity += SANITY_EVERY
                for violation in _monitor.step(_game, sim_time):
                        violation_count += 1
                        _add_warning(violation)
                        emit_signal("warning_added", violation)
        if sim_time >= _next_bot:
                _next_bot += BOT_EVERY
                _bot.step(_game, BOT_EVERY)
        _status_accum += delta
        if _status_accum >= 0.5:
                _status_accum = 0.0
                _refresh_status()
                _refresh_stats()
        _check_match_end()

# --- Match control (public API; also used by tests/test_debug_mode.gd) ---

func is_running() -> bool:
        return running

func start_match() -> bool:
        if running: return false
        if _game == null or not is_instance_valid(_game):
                _game = _find_game()
        if _game == null or not is_instance_valid(_game):
                _set_status("No game scene found - open the game first.")
                return false
        _bot = BotScript.new()
        _monitor = MonitorScript.new()
        _monitor.reset()
        sim_time = 0.0
        violation_count = 0
        result_text = ""
        _next_bot = 0.0
        _next_sanity = 0.0
        _status_accum = 0.0
        _pause_shown = false
        # A self-playing match needs both sides live, even if they were switched off
        # in the HUD ("Enemy: OFF" / "Auto-Attack: OFF").
        _game.enemy_enabled = true
        _game.player_auto_attack = true
        set_speed(speed_scale)
        _clear_warnings()
        running = true
        start_button.disabled = true
        stop_button.disabled = false
        _refresh_status()
        _refresh_stats()
        return true

func stop_match() -> void:
        if not running: return
        running = false
        if result_text == "":
                result_text = "stopped by user"
        _restore_speed()
        start_button.disabled = false
        stop_button.disabled = true
        _set_status("%s  |  sim %.0fs  |  warnings: %d" % [result_text, sim_time, violation_count])

func set_speed(scale: float) -> void:
        var chosen := 1.0
        for option in SPEED_OPTIONS:
                if absf(float(option) - scale) < 0.001: chosen = float(option)
        speed_scale = chosen
        Engine.time_scale = speed_scale
        # Allow enough physics catch-up steps per frame at high speed.
        Engine.max_physics_steps_per_frame = BOOSTED_MAX_PHYSICS_STEPS if speed_scale > 1.0 else DEFAULT_MAX_PHYSICS_STEPS
        _refresh_speed_buttons()

func _restore_speed() -> void:
        Engine.time_scale = 1.0
        Engine.max_physics_steps_per_frame = DEFAULT_MAX_PHYSICS_STEPS

# --- End conditions (mirrors the CI soak test) ---

func _check_match_end() -> void:
        if violation_count >= MAX_VIOLATIONS:
                _finish("stopped: %d sanity violations" % violation_count)
        elif not _alive_side(0):
                _finish("enemy wins (player eliminated)")
        elif not _alive_side(1):
                _finish("player bot wins (enemy eliminated)")
        elif sim_time >= MAX_SIM_SECONDS:
                _finish("time limit reached (%d sim-seconds)" % int(MAX_SIM_SECONDS))

func _finish(result: String) -> void:
        if not running: return
        result_text = result
        stop_match()
        emit_signal("match_ended", result)

func _alive_side(team: int) -> bool:
        var buildings: Array = _game.buildings if team == 0 else _game.enemy_buildings
        for b in buildings:
                if is_instance_valid(b) and b.health > 0: return true
        for u in _game.units:
                if is_instance_valid(u) and u.team == team and u.health > 0: return true
        return false

# --- Status and stats ---

func _refresh_status() -> void:
        if result_text != "":
                _set_status("%s  |  sim %.0fs  |  warnings: %d" % [result_text, sim_time, violation_count])
        else:
                _set_status("Running at x%s  |  sim %.0fs / %d  |  warnings: %d" % [_speed_text(speed_scale), sim_time, int(MAX_SIM_SECONDS), violation_count])

func _refresh_stats() -> void:
        var player := _side_stats(0)
        var enemy := _side_stats(1)
        var lines: Array = []
        lines.append("player: %d buildings, %d workers, %d soldiers" % [player["buildings"], player["workers"], player["soldiers"]])
        lines.append("enemy: %d buildings, %d workers, %d soldiers" % [enemy["buildings"], enemy["workers"], enemy["soldiers"]])
        if _bot != null:
                lines.append("player bot: %d built, %d recruited, %d attacks (level %d)" % [_bot.buildings_built, _bot.soldiers_recruited, _bot.attacks_launched, _bot.attack_level])
        lines.append("enemy attack level: %d  |  scene nodes: %d" % [_game.enemy_attack_level, _game.get_child_count()])
        stats_label.text = "\n".join(lines)

func _side_stats(team: int) -> Dictionary:
        var buildings: Array = _game.buildings if team == 0 else _game.enemy_buildings
        var stats := {"buildings": 0, "workers": 0, "soldiers": 0}
        for b in buildings:
                if is_instance_valid(b) and b.health > 0: stats["buildings"] += 1
        for u in _game.units:
                if is_instance_valid(u) and u.team == team and u.health > 0:
                        if u.soldier_data == null: stats["workers"] += 1
                        else: stats["soldiers"] += 1
        return stats

func _add_warning(text: String) -> void:
        var full := "- " + text
        var row := Label.new()
        row.text = full.substr(0, MAX_WARNING_CHARS)
        row.tooltip_text = full
        row.add_theme_font_size_override("font_size", 12)
        row.modulate = Color(1.0, 0.45, 0.45)
        row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
        warnings_list.add_child(row)
        warnings_list.move_child(row, 0)  # newest first, no auto-scroll needed
        while warnings_list.get_child_count() > MAX_SHOWN_WARNINGS:
                var oldest: Node = warnings_list.get_child(warnings_list.get_child_count() - 1)
                warnings_list.remove_child(oldest)
                oldest.queue_free()
        warnings_header.text = "Warnings: %d (latest first)" % violation_count

func _clear_warnings() -> void:
        for child in warnings_list.get_children():
                warnings_list.remove_child(child)
                child.queue_free()
        warnings_header.text = "Warnings: 0"

func _set_status(text: String) -> void:
        status_label.text = text

func _refresh_speed_buttons() -> void:
        for i in range(_speed_buttons.size()):
                _speed_buttons[i].set_pressed_no_signal(absf(float(SPEED_OPTIONS[i]) - speed_scale) < 0.001)

# --- Game scene discovery (no hard reference to game.gd needed) ---

func _find_game() -> Node:
        var tree := get_tree()
        if tree == null: return null
        var scene := tree.current_scene
        if scene != null and _looks_like_game(scene): return scene
        for child in tree.root.get_children():
                if child == self: continue
                if _looks_like_game(child): return child
        return null

func _looks_like_game(node: Node) -> bool:
        var script: Script = node.get_script()
        if script == null: return false
        return script.resource_path.ends_with(GAME_SCRIPT_SUFFIX)

# --- Button callbacks ---

func _on_debug_toggled(pressed: bool) -> void:
        panel.visible = pressed

func _on_start_pressed() -> void:
        start_match()

func _on_stop_pressed() -> void:
        stop_match()

func _on_speed_pressed(index: int) -> void:
        set_speed(float(SPEED_OPTIONS[index]))
