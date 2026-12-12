extends SceneTree

# Drag-select toggle test suite — the HUD master switch for what a drag that
# starts on EMPTY map ground does:
#   1. the toggle exists on the HUD, defaults to OFF, and its label flips
#   2. OFF: a mouse drag from empty ground pans the camera by the exact motion
#      delta, never draws the selection overlay, never changes the selection
#      and never issues a move order (a long drag is not a tap)
#   3. OFF: a drag starting ON a unit still box-selects (the existing gesture
#      is untouched in both states)
#   4. OFF: a touch drag from empty ground pans (mobile navigation preserved)
#   5. ON: a mouse drag from empty ground box-selects the player units inside
#      the rectangle and the camera never moves
#   6. ON: a touch drag from empty ground box-selects too (mouse/touch parity)
#   7. targeting modes still own the gesture and HUD zones still swallow presses
#   8. switching back to OFF restores the pan gesture (round trip)
#   9. the toggle label follows the active language (EN / AR)

const CLUSTER := [
        Vector2(560, 736), Vector2(600, 768), Vector2(640, 800),
        Vector2(560, 800), Vector2(600, 832), Vector2(700, 768)
]
const FAR_POS := Vector2(900, 1000)
const ENEMY_POS := Vector2(620, 790)

var game: Node = null
var cluster: Array[Node2D] = []
var far_unit: Node2D = null
var failed := false

func fail(message: String) -> void:
        if failed:
                return
        failed = true
        push_error("Drag select toggle test failed: " + message)
        quit(1)

func check(cond: bool, message: String) -> void:
        if not cond:
                fail(message)

func make(team: int, pos: Vector2) -> Node2D:
        var unit: Node2D = load("res://scenes/unit.tscn").instantiate()
        game.add_child(unit)
        unit.set_team(team)
        unit.apply_soldier_data(game.SPEARMAN_DATA)
        game.units.append(unit)
        unit.position = pos
        return unit

func w2s(world: Vector2) -> Vector2:
        return world * game.zoom_level + game.camera_offset

func empty_ground() -> Vector2:
        for candidate in [Vector2(850, 950), Vector2(820, 1080), Vector2(760, 940), Vector2(900, 860), Vector2(700, 980)]:
                if game.find_player_unit_at(candidate) == null and game.find_town_center_at(candidate) == null \
                                and game.find_player_building_at(candidate) == null and game.find_resource_node_at(candidate) == null:
                        return candidate
        return Vector2(900, 860)

func mouse_press(pos: Vector2, shift := false) -> void:
        var ev := InputEventMouseButton.new()
        ev.button_index = MOUSE_BUTTON_LEFT
        ev.pressed = true
        ev.position = pos
        ev.shift_pressed = shift
        game._input(ev)

func mouse_move(pos: Vector2, relative := Vector2.ZERO) -> void:
        var ev := InputEventMouseMotion.new()
        ev.position = pos
        ev.relative = relative
        game._input(ev)

func mouse_release(pos: Vector2, shift := false) -> void:
        var ev := InputEventMouseButton.new()
        ev.button_index = MOUSE_BUTTON_LEFT
        ev.pressed = false
        ev.position = pos
        ev.shift_pressed = shift
        game._input(ev)

func touch_press(pos: Vector2) -> void:
        var ev := InputEventScreenTouch.new()
        ev.pressed = true
        ev.position = pos
        game._input(ev)

func touch_drag(pos: Vector2, relative: Vector2) -> void:
        var ev := InputEventScreenDrag.new()
        ev.position = pos
        ev.relative = relative
        game._input(ev)

func touch_release(pos: Vector2) -> void:
        var ev := InputEventScreenTouch.new()
        ev.pressed = false
        ev.position = pos
        game._input(ev)

func tap_select(unit: Node2D) -> void:
        game.sim_time += 1.0
        var screen := w2s(unit.position)
        mouse_press(screen)
        mouse_release(screen)

func drag_mouse_box(from_world: Vector2, to_world: Vector2) -> void:
        mouse_press(w2s(from_world))
        mouse_move(w2s(to_world), w2s(to_world) - w2s(from_world))
        mouse_release(w2s(to_world))

func _initialize() -> void:
        game = load("res://scenes/main.tscn").instantiate()
        root.add_child(game)
        await process_frame
        game.enemy_enabled = false
        for existing in game.units.duplicate():
                if is_instance_valid(existing):
                        game.units.erase(existing)
                        existing.queue_free()
        await process_frame
        for pos in CLUSTER:
                cluster.append(make(0, pos))
        far_unit = make(0, FAR_POS)
        await process_frame

        # --- 1. the toggle exists, defaults to OFF, and its label flips ---
        check(not game.drag_select_enabled, "drag select must default to OFF")
        check(is_instance_valid(game.drag_select_button), "the HUD drag-select button must exist")
        check(game.drag_select_button.text == "Drag Select: OFF", "the initial label must read OFF")
        game.toggle_drag_select()
        check(game.drag_select_enabled and game.drag_select_button.text == "Drag Select: ON", "toggling must arm the feature and flip the label")
        game.toggle_drag_select()
        check(not game.drag_select_enabled and game.drag_select_button.text == "Drag Select: OFF", "a second toggle must return to OFF")

        # --- 2. OFF: a mouse drag from empty ground pans and never selects ---
        var ground := empty_ground()
        var camera_before: Vector2 = game.camera_offset
        mouse_press(w2s(ground))
        mouse_move(w2s(ground) + Vector2(120, 0), Vector2(120, 0))
        check(game.camera_offset == camera_before + Vector2(120, 0), "an OFF empty-ground mouse drag must pan the camera by the motion delta")
        check(game.get_node("SelectionOverlay").box == Rect2(), "an OFF pan must never draw the selection overlay")
        mouse_move(w2s(ground) + Vector2(220, 40), Vector2(100, 40))
        check(game.camera_offset == camera_before + Vector2(220, 40), "each motion event keeps panning while OFF")
        mouse_release(w2s(ground) + Vector2(220, 40))
        check(game.selected.is_empty(), "an OFF pan must not select anything")
        check(game.get_node("SelectionOverlay").box == Rect2(), "the overlay must stay clear across the OFF pan")
        game.camera_offset = camera_before

        # --- 2b. OFF: a long empty-ground drag is a pan, never a tap/move order ---
        game.clear_selection()
        tap_select(far_unit)
        check(game.selected.size() == 1 and game.selected[0] == far_unit, "setup: far unit selected")
        var dest_before: Vector2 = far_unit.destination
        mouse_press(w2s(ground))
        mouse_move(w2s(ground) + Vector2(90, 90), Vector2(90, 90))
        mouse_release(w2s(ground) + Vector2(90, 90))
        check(far_unit.destination == dest_before and not far_unit.moving, "an OFF long drag must never issue a move order")
        check(game.selected.size() == 1 and game.selected[0] == far_unit, "an OFF long drag must keep the selection")
        game.clear_selection()
        game.camera_offset = camera_before

        # --- 3. OFF: a drag starting ON a unit still box-selects ---
        mouse_press(w2s(FAR_POS))
        mouse_move(w2s(FAR_POS + Vector2(60, 60)), Vector2(60, 60))
        check(game.camera_offset == camera_before, "a drag from a unit must never pan the camera, even while OFF")
        check(game.get_node("SelectionOverlay").box.size.length() > 1.0, "the unit-started box must still draw its overlay while OFF")
        mouse_release(w2s(FAR_POS + Vector2(60, 60)))
        check(game.selected.size() == 1 and game.selected[0] == far_unit, "drag-from-unit box selection must survive in OFF mode")
        game.clear_selection()

        # --- 4. OFF: a touch drag from empty ground pans (existing navigation) ---
        touch_press(w2s(Vector2(1000, 1100)))
        touch_drag(w2s(Vector2(1050, 1100)), Vector2(50, 0))
        check(game.camera_offset == camera_before + Vector2(50, 0), "an OFF touch empty-ground drag must pan the camera")
        touch_release(w2s(Vector2(1050, 1100)))
        check(game.selected.is_empty(), "an OFF touch pan must not change the selection")
        game.camera_offset = camera_before
        game.ignore_emulated_mouse_for_touch = false

        # --- 5. ON: a mouse drag from empty ground box-selects, camera frozen ---
        game.toggle_drag_select()
        check(game.drag_select_enabled, "arming the toggle for the ON sections")
        var enemy: Node2D = make(1, ENEMY_POS)
        drag_mouse_box(Vector2(540, 720), Vector2(760, 880))
        check(game.camera_offset == camera_before, "an ON box drag must never pan the camera")
        check(game.selected.size() == 6, "an ON empty-ground box must select the 6 spearmen, got %d" % game.selected.size())
        check(not game.selected.has(enemy), "an enemy inside the rectangle must never be selected")
        check(not game.selected.has(far_unit), "units outside the rectangle stay out of the selection")
        check(game.get_node("SelectionOverlay").box == Rect2(), "the overlay must clear after an ON box release")
        game.units.erase(enemy)
        enemy.queue_free()
        game.clear_selection()

        # --- 6. ON: a touch drag from empty ground box-selects (touch parity) ---
        touch_press(w2s(Vector2(540, 720)))
        touch_drag(w2s(Vector2(760, 880)), Vector2(220, 160))
        check(game.camera_offset == camera_before, "an ON touch box drag must not pan the camera either")
        check(game.get_node("SelectionOverlay").box.size.length() > 1.0, "an ON touch box must show its overlay while dragging")
        touch_release(w2s(Vector2(760, 880)))
        check(game.selected.size() == 6, "an ON touch box must select the same cluster, got %d" % game.selected.size())
        game.clear_selection()
        game.ignore_emulated_mouse_for_touch = false

        # --- 7. targeting modes own the gesture; HUD zones swallow presses ---
        tap_select(far_unit)
        game.volley_focus_target_mode = true
        mouse_press(w2s(ground))
        mouse_move(w2s(ground) + Vector2(80, 0), Vector2(80, 0))
        check(game.camera_offset == camera_before, "a mouse drag inside a targeting mode must not pan")
        check(game.get_node("SelectionOverlay").box == Rect2(), "a mouse drag inside a targeting mode must not draw the box")
        mouse_release(w2s(ground) + Vector2(80, 0))
        check(game.volley_focus_target_mode and game.selected.size() == 1 and game.selected[0] == far_unit, "a targeting mode must survive an empty-ground drag in either toggle state")
        game.volley_focus_target_mode = false
        game.clear_selection()
        var btn: Control = game.drag_select_button
        var btn_rect: Rect2 = Rect2(btn.global_position, btn.size)
        var toggle_before_press: bool = game.drag_select_enabled
        mouse_press(btn_rect.position + btn_rect.size * 0.5)
        check(not game.dragging, "a press on the drag-select HUD button must never start a battlefield drag")
        mouse_release(btn_rect.position + btn_rect.size * 0.5)
        check(game.drag_select_enabled == toggle_before_press, "a raw _input press must not flip the toggle (the Button control owns its own signal)")

        # --- 8. back to OFF: the pan gesture returns (round trip) ---
        game.toggle_drag_select()
        check(not game.drag_select_enabled, "the toggle must return to OFF for the final pan check")
        mouse_press(w2s(ground))
        mouse_move(w2s(ground) + Vector2(60, 0), Vector2(60, 0))
        check(game.camera_offset == camera_before + Vector2(60, 0), "after switching back to OFF the empty-ground drag pans again")
        mouse_release(w2s(ground) + Vector2(60, 0))
        game.camera_offset = camera_before
        game.clear_selection()

        # --- 9. the toggle label follows the active language ---
        var i18n: Script = load("res://scripts/i18n.gd")
        i18n.lang = "ar"
        game.toggle_drag_select()
        check(game.drag_select_enabled and game.drag_select_button.text == "التحديد بالسحب: مفعّل", "the ON label must be translated in Arabic")
        game.toggle_drag_select()
        check(not game.drag_select_enabled and game.drag_select_button.text == "التحديد بالسحب: متوقف", "the OFF label must be translated in Arabic")
        i18n.lang = "en"
        game.toggle_drag_select()
        check(game.drag_select_enabled and game.drag_select_button.text == "Drag Select: ON", "the labels return to English")

        if failed:
                return
        print("Drag select toggle tests: PASS")
        quit(0)
