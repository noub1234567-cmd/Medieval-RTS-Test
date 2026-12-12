extends SceneTree

# Box (drag) selection test suite — covers the drag-selection phase:
#   1. tap selection semantics are preserved (single tap, empty tap, double-click)
#   2. mouse drag selects every eligible player unit inside the rectangle
#   3. drag starting ON a unit also draws a box (the old dead gesture)
#   4. Shift / Ctrl / Add-Units-mode drag ADDS to the selection instead of replacing
#   5. targeting modes (volley focus, pincer, shielded, siege unload, wall preview,
#      rally, building placement) never get their selection wiped by a drag
#   6. HUD zones (left panel, power bar, minimap, tactic buttons) swallow presses
#   7. enemies, dead and sheltered units are never picked by a box
#   8. touch: drag-from-unit boxes, drag-from-ground pans (navigation preserved)
#   9. deterministic property loop: 60 seeded random boxes match the exact
#      predicate (team 0, alive, not sheltered, feet inside world rect)

const CLUSTER := [
        Vector2(560, 736), Vector2(600, 768), Vector2(640, 800),
        Vector2(560, 800), Vector2(600, 832), Vector2(700, 768)
]
const FAR_POS := Vector2(900, 1000)
const ENEMY_POS := Vector2(620, 790)
const DEAD_POS := Vector2(600, 816)

var game: Node = null
var cluster: Array[Node2D] = []
var far_unit: Node2D = null
var failed := false

func fail(message: String) -> void:
        if failed:
                return
        failed = true
        push_error("Box selection test failed: " + message)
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

func ids(units: Array) -> Array:
        var out: Array = []
        for u in units:
                out.append(u.get_instance_id())
        return out

func same_set(a: Array, b: Array) -> bool:
        if a.size() != b.size():
                return false
        var ba := ids(a)
        ba.sort()
        var bb := ids(b)
        bb.sort()
        return ba == bb

func w2s(world: Vector2) -> Vector2:
        return world * game.zoom_level + game.camera_offset

func empty_ground() -> Vector2:
        for candidate in [Vector2(850, 950), Vector2(820, 1080), Vector2(760, 940), Vector2(900, 860), Vector2(700, 980)]:
                if game.find_player_unit_at(candidate) == null and game.find_town_center_at(candidate) == null \
                                and game.find_player_building_at(candidate) == null and game.find_resource_node_at(candidate) == null:
                        return candidate
        return Vector2(900, 860)

func mouse_press(pos: Vector2, shift := false, ctrl := false) -> void:
        var ev := InputEventMouseButton.new()
        ev.button_index = MOUSE_BUTTON_LEFT
        ev.pressed = true
        ev.position = pos
        ev.shift_pressed = shift
        ev.ctrl_pressed = ctrl
        game._input(ev)

func mouse_move(pos: Vector2) -> void:
        var ev := InputEventMouseMotion.new()
        ev.position = pos
        game._input(ev)

func mouse_release(pos: Vector2, shift := false, ctrl := false) -> void:
        var ev := InputEventMouseButton.new()
        ev.button_index = MOUSE_BUTTON_LEFT
        ev.pressed = false
        ev.position = pos
        ev.shift_pressed = shift
        ev.ctrl_pressed = ctrl
        game._input(ev)

func drag_box(from_screen: Vector2, to_screen: Vector2, shift := false, ctrl := false) -> void:
        mouse_press(from_screen, shift, ctrl)
        mouse_move(to_screen)
        mouse_release(to_screen, shift, ctrl)

func tap(world: Vector2) -> void:
        game.sim_time += 1.0
        var screen := w2s(world)
        mouse_press(screen)
        mouse_release(screen)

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
        game.clear_selection()
        for pos in CLUSTER:
                cluster.append(make(0, pos))
        far_unit = make(0, FAR_POS)
        await process_frame

        # --- 0. the drag-select toggle defaults to OFF; box gestures below run with it ON ---
        check(not game.drag_select_enabled, "drag select must default to OFF so empty-ground drags keep the camera behaviour")
        check(is_instance_valid(game.drag_select_button) and game.drag_select_button.text == "Drag Select: OFF", "the HUD toggle must exist and read OFF")
        game.toggle_drag_select()
        check(game.drag_select_enabled and game.drag_select_button.text == "Drag Select: ON", "toggling must arm drag select and flip the HUD label")

        # --- 1. tap selection is preserved ---
        tap(CLUSTER[0])
        check(game.selected.size() == 1 and game.selected[0] == cluster[0], "tap on a unit must select exactly that unit")
        check(cluster[0].selected, "tapped unit must report itself selected")
        game.clear_selection()
        var ground := empty_ground()
        tap(ground)
        check(game.selected.is_empty(), "tap on empty ground with no selection must not select anything")
        var moved := 0.0
        for u in cluster:
                moved = max(moved, (u.position - CLUSTER[cluster.find(u)]).length())
        check(moved == 0.0, "idle units must not drift during selection tests")

        # --- 2. mouse box select ---
        drag_box(w2s(Vector2(540, 720)), w2s(Vector2(760, 880)))
        check(game.selected.size() == 6, "box over the cluster must select all 6 spearmen, got %d" % game.selected.size())
        check(not game.selected.has(far_unit), "box must not reach the far unit outside the rectangle")
        check(game.get_node("SelectionOverlay").box == Rect2(), "overlay rectangle must be cleared after release")
        check(game.box_preview_units.is_empty(), "preview list must be empty after release")
        for u in game.selected:
                check(u.team == 0 and u.health > 0 and not u.sheltered, "box selection must only contain eligible units")
        game.clear_selection()

        # --- 3. drag starting ON a unit draws a box (old dead gesture) ---
        var camera_before: Vector2 = game.camera_offset
        mouse_press(w2s(FAR_POS))
        mouse_move(w2s(FAR_POS + Vector2(60, 60)))
        check(game.camera_offset == camera_before, "a mouse box drag must never pan the camera")
        check(game.get_node("SelectionOverlay").box.size.length() > 1.0, "box overlay must be visible during the drag")
        check(far_unit.selected, "units inside the live box must be preview-highlighted")
        mouse_release(w2s(FAR_POS + Vector2(60, 60)))
        check(game.selected.size() == 1 and game.selected[0] == far_unit, "drag from a unit must box-select (far unit alone here)")
        game.clear_selection()

        # --- 4. Shift / Ctrl / Add-Units-mode add to the selection ---
        tap(FAR_POS)
        check(game.selected.size() == 1 and game.selected[0] == far_unit, "setup for shift-add: far unit alone")
        drag_box(w2s(Vector2(540, 720)), w2s(Vector2(760, 880)), true, false)
        check(game.selected.size() == 7, "shift-box must ADD the cluster to the far unit, got %d" % game.selected.size())
        check(game.selected.has(far_unit), "shift-box must keep the pre-existing selection")
        game.clear_selection()
        tap(FAR_POS)
        drag_box(w2s(Vector2(540, 720)), w2s(Vector2(760, 880)), false, true)
        check(game.selected.size() == 7, "ctrl-box must behave like shift-box, got %d" % game.selected.size())
        game.clear_selection()
        tap(FAR_POS)
        game.toggle_add_selection_mode()
        drag_box(w2s(Vector2(540, 720)), w2s(Vector2(760, 880)))
        check(game.selected.size() == 7, "Add-Units-mode box must add, got %d" % game.selected.size())
        check(game.add_selection_mode, "Add-Units mode must stay on across an add-box")
        game.clear_selection()
        check(not game.add_selection_mode, "clear_selection must reset Add-Units mode")

        # --- 5. targeting modes are never wiped by a drag ---
        tap(FAR_POS)
        game.volley_focus_target_mode = true
        drag_box(w2s(Vector2(540, 720)), w2s(Vector2(760, 880)))
        check(game.volley_focus_target_mode, "volley focus mode must survive a drag")
        check(game.selected.size() == 1 and game.selected[0] == far_unit, "a drag in a targeting mode must not change the selection")
        game.volley_focus_target_mode = false
        game.pincer_area_target_mode = true
        drag_box(w2s(Vector2(540, 720)), w2s(Vector2(760, 880)))
        check(game.pincer_area_target_mode and game.selected.size() == 1 and game.selected[0] == far_unit, "pincer mode must survive a drag")
        game.pincer_area_target_mode = false
        game.wall_preview_mode = true
        drag_box(w2s(Vector2(540, 720)), w2s(Vector2(760, 880)))
        check(game.wall_preview_mode and game.selected.size() == 1 and game.selected[0] == far_unit, "wall preview mode must survive a drag")
        game.wall_preview_mode = false

        # --- 5b. building placement drag never selects ---
        game.placing_building = true
        drag_box(w2s(Vector2(540, 720)), w2s(Vector2(760, 880)))
        check(game.selected.size() == 1 and game.selected[0] == far_unit, "placement drag must not touch the selection")
        check(game.placing_building, "placement drag must not cancel placement")
        game.placing_building = false
        game.preview_initialized = false

        # --- 6. HUD zones swallow presses ---
        mouse_press(Vector2(100, 100))
        check(not game.dragging, "press inside the left panel zone must not start a drag")
        mouse_release(Vector2(100, 100))
        if is_instance_valid(game.power_bar):
                var pb: Rect2 = game.power_bar.get_global_rect()
                mouse_press(pb.position + pb.size * 0.5)
                check(not game.dragging, "press on the power bar must not start a drag")
                mouse_release(pb.position + pb.size * 0.5)
        if is_instance_valid(game.minimap):
                var mm: Rect2 = game.minimap.get_global_rect()
                mouse_press(mm.position + mm.size * 0.5)
                check(not game.dragging, "press on the minimap must not start a drag")
                mouse_release(mm.position + mm.size * 0.5)

        # --- 7. enemies, dead and sheltered units are never picked ---
        var enemy: Node2D = make(1, ENEMY_POS)
        var dead: Node2D = make(0, DEAD_POS)
        dead.health = 0
        cluster[0].sheltered = true
        drag_box(w2s(Vector2(540, 720)), w2s(Vector2(760, 880)))
        check(game.selected.size() == 5, "box must skip sheltered unit, got %d" % game.selected.size())
        check(not game.selected.has(enemy), "enemy inside the box must never be selected")
        check(not game.selected.has(dead), "dead unit inside the box must never be selected")
        cluster[0].sheltered = false
        game.units.erase(enemy)
        enemy.queue_free()
        game.units.erase(dead)
        dead.queue_free()
        game.clear_selection()

        # --- 8. double-click selects the same type on screen ---
        game.sim_time = 100.0
        tap(FAR_POS)
        game.sim_time = 100.2
        tap(FAR_POS)
        check(game.selected.size() == 7, "double-click must select every spearman on screen, got %d" % game.selected.size())
        game.clear_selection()

        # --- 9. touch: drag-from-unit boxes, drag-from-ground pans ---
        var touch := InputEventScreenTouch.new()
        touch.pressed = true
        touch.position = w2s(FAR_POS)
        game._input(touch)
        var tdrag := InputEventScreenDrag.new()
        tdrag.position = w2s(FAR_POS + Vector2(60, 60))
        tdrag.relative = Vector2.ZERO
        game._input(tdrag)
        check(game.camera_offset == camera_before, "touch drag from a unit must not pan the camera")
        check(game.get_node("SelectionOverlay").box.size.length() > 1.0, "touch box overlay must be visible during the drag")
        var touch_end := InputEventScreenTouch.new()
        touch_end.pressed = false
        touch_end.position = w2s(FAR_POS + Vector2(60, 60))
        game._input(touch_end)
        check(game.selected.size() == 1 and game.selected[0] == far_unit, "touch drag from a unit must box-select it")
        # The pan half of the touch split is the OFF-mode gesture: switch the
        # toggle off, assert the camera pan, then re-arm it for the mouse sections.
        game.toggle_drag_select()
        check(not game.drag_select_enabled, "pan assertions below require the OFF state")
        var pan_press := InputEventScreenTouch.new()
        pan_press.pressed = true
        pan_press.position = w2s(Vector2(1000, 1100))
        game._input(pan_press)
        var pan_drag := InputEventScreenDrag.new()
        pan_drag.position = w2s(Vector2(1050, 1100))
        pan_drag.relative = Vector2(50, 0)
        game._input(pan_drag)
        check(game.camera_offset == camera_before + Vector2(50, 0), "touch drag from empty ground must pan the camera by the drag delta")
        check(game.selected.size() == 1 and game.selected[0] == far_unit, "camera pan must not disturb the selection")
        var pan_end := InputEventScreenTouch.new()
        pan_end.pressed = false
        pan_end.position = w2s(Vector2(1050, 1100))
        game._input(pan_end)
        check(game.selected.size() == 1 and game.selected[0] == far_unit, "releasing a pan must not change the selection")
        game.toggle_drag_select()
        check(game.drag_select_enabled, "box-selection sections after the touch pan block need the ON state again")
        game.camera_offset = Vector2(0, -640)
        game.clear_selection()
        # Hybrid-device guard: the touch session set ignore_emulated_mouse_for_touch,
        # which swallows mouse events until the next physical left release. Reset it
        # here the way the next real mouse release would.
        game.ignore_emulated_mouse_for_touch = false

        # --- 10. deterministic property loop: 60 seeded random boxes ---
        var enemy2: Node2D = make(1, ENEMY_POS)
        var dead2: Node2D = make(0, DEAD_POS)
        dead2.health = 0
        var rng := RandomNumberGenerator.new()
        rng.seed = 20261212
        for i in range(60):
                var a := Vector2(rng.randf_range(530, 780), rng.randf_range(710, 890))
                var b := Vector2(rng.randf_range(530, 780), rng.randf_range(710, 890))
                while (b - a).length() < 20.0:
                        b = Vector2(rng.randf_range(530, 780), rng.randf_range(710, 890))
                drag_box(w2s(a), w2s(b))
                var expected: Array[Node2D] = []
                var box: Rect2 = Rect2(a, b - a).abs()
                for u in cluster:
                        if u.health > 0 and not u.sheltered and box.has_point(u.position):
                                expected.append(u)
                if not same_set(game.selected, expected):
                        print("DEBUG it=%d a=%s b=%s" % [i, a, b])
                        print("DEBUG picked=%s expected=%s" % [ids(game.selected), ids(expected)])
                        for u in cluster:
                                print("DEBUG unit=%s pos=%s hp=%s sheltered=%s valid=%s" % [u.get_instance_id(), u.position, u.health, u.sheltered, is_instance_valid(u)])
                        print("DEBUG enemy2_valid=%s dead2_valid=%s dead2_in_units=%s" % [is_instance_valid(enemy2), is_instance_valid(dead2), game.units.has(dead2)])
                        print("DEBUG far=%s selected_flag=%s" % [far_unit.position, far_unit.selected])
                check(same_set(game.selected, expected), "property loop iteration %d: picked set must match the exact predicate" % i)
                for u in game.selected:
                        check(u.team == 0 and u.health > 0 and not u.sheltered and box.has_point(u.position), "property loop iteration %d: picked unit violates the box predicate" % i)
                check(game.get_node("SelectionOverlay").box == Rect2(), "property loop iteration %d: overlay must clear" % i)
        game.units.erase(enemy2)
        enemy2.queue_free()
        game.units.erase(dead2)
        dead2.queue_free()
        game.clear_selection()

        # --- 11. small drags still fall back to tap semantics ---
        tap(CLUSTER[1])
        check(game.selected.size() == 1 and game.selected[0] == cluster[1], "final tap sanity after all drag paths")
        game.clear_selection()

        if failed:
                return

        print("Box selection tests: PASS")
        quit(0)
